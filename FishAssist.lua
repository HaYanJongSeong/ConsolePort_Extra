-- ConsolePort_FishAssist v0.2.0 (staging, not installed by this build).
--
-- Flow (all initiated by the user, never unattended):
--   1. The user casts Fishing manually the first time. This addon detects its
--      own fishing channel (UNIT_SPELLCAST_CHANNEL_START, or UnitChannelInfo
--      on PLAYER_LOGIN for a reload mid-channel) and stays armed for the
--      session.
--   2. On session start it leases louder sound: Sound_SFXVolume and
--      Sound_MasterVolume are backed up with GetCVar, raised toward 1.0 with
--      SetCVar (return values checked), and restored on session end only if
--      the current values are still the ones we set.
--   3. It identifies the user's own bobber: the pre-cast soft-interact GUID is
--      the baseline, and the first different GUID seen afterwards
--      (PLAYER_SOFT_INTERACT_CHANGED, or a light poll while channeling) is
--      locked on. The GameObject entry (last GUID segment) is logged for
--      diagnosis; any entry is accepted (Retail's is unverified in-game).
--   4. Once per cast, when the bobber locks on and out of combat, it turns the
--      camera toward the bobber (FlipCameraYaw of the normalized bearing
--      delta, only when positions are readable) and zooms to the absolute
--      DISTANCE baseline-zoomSteps via a per-frame ticker (Blizzard
--      TargetLogic pattern: small CameraZoomIn/Out increments spread
--      across frames, getter re-read each tick; ZoomIn decreases the
--      distance value, ZoomOut increases it; legacy step balance when
--      no getter).
--      Yaw and zoom
--      are restored to this cast's baseline net-zero at channel stop
--      (any kind) / LOOT_CLOSED, whichever comes first.
--   5. Session == channeling lifetime: the addon is active ONLY between
--      the user's manual fishing cast and that channel ending. The state
--      driver "[channeling:<tok>] reel; [combat] lockdown; idle" plus
--      the _onstate snippet bind PAD3 to the NATIVE INTERACTTARGET
--      command (real soft-interact) in reel, clear in lockdown, and bind
--      PAD3 to the secure cast button ONLY in idle while the short
--      recast window is open (fisharmed='1', cast button is the proven
--      type=macro "/cast <name>" form — spell-attr buttons logged
--      cast-press live yet never cast); idle otherwise clears to
--      the untouched default. Between casts outside the window PAD3 is
--      never hijacked. The user presses PAD3 once at the splash and, if
--      they want an auto-recast, once more while the window is open;
--      this addon never synthesizes a press (no-press recast via direct
--      cast API or programmatic button clicks is silently blocked in
--      12.1.7 — live-proven). Driverless clients fall back to Lua
--      window/reel hedge overrides with the same release rules.
--   6. LOOT_OPENED for fishing loot takes every non-empty slot and closes the
--      loot window (auto-loot arg=true: client already took them; the
--      opened event may not fire at all under auto-loot). The recast
--      window opens at the FIRST of normal channel stop or LOOT_CLOSED
--      after fishing loot (RECENT_WINDOW=10s), so an immediate press
--      after looting lands on the cast binding:
--      fisharmed='1' so one physical PAD3 press clicks the secure cast
--      button and recasts. The window closes on the first of channel
--      start (press consumed), timeout, soft-interact to something that
--      is not our bobber, combat lockdown, or session end / toggle off.
--      Session/sound/camera all end at channel stop (any kind); the
--      window binding is independent of session state.
--
-- Settings (/cpfish): on|off, sound on|off, camera on|off, recast on|off,
-- zoom <1-8> (zoomSteps for the next cast; default 4).
-- SavedVariables ConsolePort_FishAssistDB {enabled, sound, camera, recast,
-- zoomSteps, zoomMigrated46, log}; the log keeps the last 120 events.
--
-- All protected/legacy calls are pcall-wrapped and log failures; this file
-- must never raise out of an event handler.

local ADDON_NAME_ARG, ADDON_ENV_ARG = ...
local ADDON_NAME = ADDON_NAME_ARG or 'ConsolePort_SmartExtraButton' -- merged addon folder (0.12.0)
local VERSION = '0.2.0'
local OWNER_NAME = 'ConsolePortFishAssistOwner'
local CAST_NAME = 'ConsolePortFishAssistCast'
local FRAME_NAME = 'ConsolePortFishAssistFrame'
local PAD_KEY = 'PAD3'
local RECENT_WINDOW = 10 -- seconds the recast cast-binding window stays open
local DEFAULT_SPELL_ID = 131476 -- real Retail Fishing (live-verified 19:26)
local LOG_MAX = 120
local SFX_CVAR = 'Sound_SFXVolume'
local MASTER_CVAR = 'Sound_MasterVolume'

-- Known fishing spell IDs. Runtime-learned IDs (matched by fishing name at
-- channel start) join this set and are persisted in db.learnedIDs; see
-- learnFishingID / adoptDB.
local FISHING_IDS = {
	[131476] = true, -- Fishing (Retail, live-verified)
	[131474] = true, -- Fishing
	[131490] = true, -- Fishing (variant)
	[377895] = true, -- Make Fishing Pole / carried-pole cast
	[1224771] = true, -- newer Retail Fishing
}

-- Secure state snippet for the owner frame (FishNChill Key.lua pattern,
-- adapted): the state driver owns PAD3 in every state.
--   reel     (channeling fishing): PAD3 = native INTERACTTARGET command
--            (real soft-interact; a "/interact" macro does not do this)
--   lockdown (in combat, not channeling): cleared
--   idle     : only while the short recast window is open
--            (fisharmed='1', set by Lua at LOOT_CLOSED) PAD3 clicks the
--            secure cast button (proven physical-press path); otherwise
--            cleared to the untouched default binding. Outside the
--            window PAD3 is never hijacked between casts.
local ONSTATE_SRC = [[
local key = self:GetAttribute('fishkey') or 'PAD3'
if newstate == 'reel' then
	self:SetBinding(true, key, 'INTERACTTARGET')
elseif newstate == 'lockdown' then
	self:ClearBindings()
elseif self:GetAttribute('fisharmed') == '1' then
	self:SetBindingClick(true, key, 'ConsolePortFishAssistCast', 'LeftButton')
else
	self:ClearBindings()
end
]]

local M = {}

--------------------------------------------------------------------------
-- Small utilities (every host call is looked up fresh and pcall-wrapped)
--------------------------------------------------------------------------

local function globalFn(name)
	local f = rawget(_G, name)
	if type(f) == 'function' then return f end
	return nil
end

local function isSecret(v)
	local f = globalFn('issecretvalue')
	if not f then return false end
	local ok, r = pcall(f, v)
	return ok and r == true
end

local function readable(v)
	if v == nil then return false end
	if isSecret(v) then return false end
	local f = globalFn('canaccessvalue')
	if f then
		local ok, r = pcall(f, v)
		if ok and r == false then return false end
	end
	return true
end

local function num(v)
	if not readable(v) then return nil end
	return tonumber(v)
end

local function fmtV(v)
	if v == nil then return 'nil' end
	if not readable(v) then return '<secret>' end
	return tostring(v)
end

local function nowT()
	local f = globalFn('GetTime')
	if f then
		local ok, v = pcall(f)
		if ok and readable(v) then return tonumber(v) or 0 end
	end
	return 0
end

local function closeNum(a, b)
	a, b = tonumber(a), tonumber(b)
	return a ~= nil and b ~= nil and math.abs(a - b) < 0.001
end

local function inCombat()
	local f = globalFn('InCombatLockdown')
	if not f then return false end
	local ok, v = pcall(f)
	return ok and v == true
end

local function frameCall(obj, method, ...)
	if obj == nil then return false end
	local m = obj[method]
	if type(m) ~= 'function' then return false end
	return pcall(m, obj, ...)
end

--------------------------------------------------------------------------
-- SavedVariables + diagnostic log (bounded to the last LOG_MAX events)
--------------------------------------------------------------------------

-- Own SavedVariables table: ONLY non-settings data lives here now
-- (log, learnedIDs, zoomMigrated46, cpSettingsSeeded). Settings proper
-- live in the cache below, mirrored from the ConsolePort registry when
-- CP is present (source of truth), else from defaults/legacy SV values.
local db = { log = {} }
local settings = { enabled = true, sound = true, camera = true, recast = true, zoomSteps = 4 }
local legacySettings = {}
local legacyCapturedFor = nil

local logEvent -- forward declaration (defined below)
local function adoptDB()
	local existing = rawget(_G, 'ConsolePort_FishAssistDB')
	if type(existing) == 'table' then db = existing end
	if legacyCapturedFor ~= db then
		-- First adoption of this SV table: extract legacy setting values
		-- into the cache (and remember them for one-time CP seeding), then
		-- strip the setting keys from the own-SV table for good.
		legacyCapturedFor = db
		legacySettings = {}
		for _, f in ipairs({ 'enabled', 'sound', 'camera', 'recast' }) do
			local v = db[f]
			if type(v) == 'boolean' then
				legacySettings[f] = v
				settings[f] = v
			end
		end
		local zs = tonumber(db['zoomSteps'])
		if zs ~= nil then
			legacySettings.zoomSteps = zs
			settings.zoomSteps = math.floor(zs)
		end
		local z = settings.zoomSteps
		if z < 1 then z = 1 end
		if z > 8 then z = 8 end
		settings.zoomSteps = z
		-- One-time migration (v0.1.7): saved zoomSteps==2 from the old
		-- default becomes 4. Explicit /cpfish zoom choices persist.
		if settings.zoomSteps == 2 and not db.zoomMigrated46 then
			settings.zoomSteps = 4
			db.zoomMigrated46 = true
			logEvent('zoom-migrated', 'from=2 to=4')
		end
	end
	db['enabled'] = nil
	db['sound'] = nil
	db['camera'] = nil
	db['recast'] = nil
	db['zoomSteps'] = nil
	if type(db.log) ~= 'table' then db.log = {} end
	while #db.log > LOG_MAX do table.remove(db.log, 1) end
	-- Persisted learned fishing IDs (db.learnedIDs[spellID] = true): normalize
	-- keys and fold them into the runtime set used for detection.
	if type(db.learnedIDs) ~= 'table' then db.learnedIDs = {} end
	local clean = {}
	for k in pairs(db.learnedIDs) do
		local n = num(k)
		if n then
			n = math.floor(n)
			clean[n] = true
			FISHING_IDS[n] = true
		end
	end
	db.learnedIDs = clean
	_G.ConsolePort_FishAssistDB = db
end

logEvent = function(event, detail)
	local entry = { t = nowT(), event = event }
	if detail ~= nil then entry.detail = detail end
	entry.msg = detail ~= nil and (event .. ' ' .. detail) or event
	db.log[#db.log + 1] = entry
	while #db.log > LOG_MAX do table.remove(db.log, 1) end
end

--------------------------------------------------------------------------
-- Session state
--------------------------------------------------------------------------

local frames = {}

local S = {
	channeling = false, session = false,
	baselineGUID = nil, bobberGUID = nil, bobberEntry = nil,
	learnedSpellID = DEFAULT_SPELL_ID, learnedSpellName = nil,
	soundLease = nil, soundPending = false, soundRestorePending = false,
	cameraApplied = false, appliedYaw = nil, appliedZoom = 0,
	cameraPending = false, cameraRestorePending = false,
	routing = 'default', routingPending = false,
	lootSeenSinceStop = false,
	fishArmedAttr = '0', armedAttrPending = false, armedPendingValue = false,
	castWindowOpen = false, castWindowGen = 0,
	fishingLootSeen = false, lastFishingStopAt = nil,
	cameraFallback = false, cameraRestoredThisCast = false, zoomBaseline = nil,
	zoomTicker = nil, zoomTickerGen = 0, zoomPendingTarget = nil, zoomPendingPhase = nil,
	castPath = nil, castClickAt = nil, lastCastMacro = nil,
	macroAttrPending = false, driverRegistered = false, pollHandle = nil,
	cpReady = false, cpRegistered = false, cpCallbacksRegistered = false,
	cpDB = nil, cpData = nil, cpDefine = nil,
}

--------------------------------------------------------------------------
-- Fishing spell identification
--------------------------------------------------------------------------

local function spellInfoByID(id)
	local cs = rawget(_G, 'C_Spell')
	if type(cs) == 'table' and type(cs.GetSpellInfo) == 'function' then
		local ok, t = pcall(cs.GetSpellInfo, id)
		if ok and type(t) == 'table' then
			local nm, sid = t.name, t.spellID
			if readable(nm) and type(nm) == 'string' then
				return nm, readable(sid) and tonumber(sid) or nil
			end
		end
	end
	local f = globalFn('GetSpellInfo')
	if f then
		local ok, nm, _, _, _, _, sid = pcall(f, id)
		if ok and readable(nm) and type(nm) == 'string' then
			return nm, readable(sid) and tonumber(sid) or nil
		end
	end
	return nil, nil
end

local function isFishingID(id)
	local n = num(id)
	return n ~= nil and FISHING_IDS[math.floor(n)] == true
end

-- Record a newly discovered fishing spell ID in memory + SavedVariables.
-- Logs 'detect-learn' once per new ID.
local function learnFishingID(id, source)
	local n = num(id)
	if not n then return false end
	n = math.floor(n)
	if FISHING_IDS[n] then return false end
	FISHING_IDS[n] = true
	if type(db.learnedIDs) ~= 'table' then db.learnedIDs = {} end
	db.learnedIDs[n] = true
	logEvent('detect-learn', 'spellID=' .. n .. ' source=' .. tostring(source))
	return true
end

local function resolveFishingName()
	local pf = rawget(_G, 'PROFESSIONS_FISHING')
	if readable(pf) and type(pf) == 'string' and pf ~= '' then
		S.learnedSpellName = pf
		return pf
	end
	for _, id in ipairs({ 131476, 131474, 131490, 1224771 }) do
		local nm = spellInfoByID(id)
		if nm then
			S.learnedSpellName = nm
			return nm
		end
	end
	return S.learnedSpellName
end

-- The fishing name set: PROFESSIONS_FISHING plus the spell name of EVERY
-- known/learned ID. Rebuilt per call so a learned ID's name participates
-- immediately and a single stale cached name cannot veto a real match.
local function collectFishingNames()
	local set = {}
	local pf = rawget(_G, 'PROFESSIONS_FISHING')
	if readable(pf) and type(pf) == 'string' and pf ~= '' then set[pf] = true end
	if readable(S.learnedSpellName) and type(S.learnedSpellName) == 'string' then
		set[S.learnedSpellName] = true
	end
	for id in pairs(FISHING_IDS) do
		local nm = spellInfoByID(id)
		if readable(nm) and type(nm) == 'string' then set[nm] = true end
	end
	return set
end

local function isFishingName(name)
	if not readable(name) or type(name) ~= 'string' then return false end
	return collectFishingNames()[name] == true
end

-- True (and learns the ID) when this spell ID's readable spell-info name is
-- a fishing name. Covers a readable-but-unknown event spellID, which must
-- NOT short-circuit detection (the 131476 live failure).
local function learnIfFishingName(idNum, source)
	if not idNum then return false end
	if isFishingID(idNum) then return true end
	local nm = spellInfoByID(idNum)
	if isFishingName(nm) then
		learnFishingID(idNum, source)
		return true
	end
	return false
end

local function channelInfoFishing()
	local f = globalFn('UnitChannelInfo')
	if not f then return false end
	-- pcall prepends ok: UnitChannelInfo returns 10 values, spellID is the
	-- 10th return (8 fields between name and spellID).
	local ok, name, _, _, _, _, _, _, _, _, spellID = pcall(f, 'player')
	if not ok then return false end
	local sidNum = num(spellID)
	if sidNum and FISHING_IDS[math.floor(sidNum)] then
		return true, math.floor(sidNum), name
	end
	if isFishingName(name) then
		if sidNum then learnFishingID(sidNum, 'channelinfo-name') end
		return true, sidNum and math.floor(sidNum) or nil, name
	end
	if sidNum and learnIfFishingName(sidNum, 'channelinfo-spellinfo') then
		return true, math.floor(sidNum), name
	end
	return false
end

local function isCurrentFishing()
	local f = globalFn('IsCurrentSpell')
	if not f then return false end
	if S.learnedSpellID then
		local ok, r = pcall(f, S.learnedSpellID)
		if ok and r == true then return true end
	end
	local nm = resolveFishingName()
	if nm then
		local ok, r = pcall(f, nm)
		if ok and r == true then return true end
	end
	return false
end

--------------------------------------------------------------------------
-- Sound lease: back up, raise toward 1.0, restore only if still ours
--------------------------------------------------------------------------

local CVARS = { SFX_CVAR, MASTER_CVAR }

local function leaseText(lease)
	local parts = {}
	for _, cvar in ipairs(CVARS) do
		local e = lease[cvar]
		if e then parts[#parts + 1] = cvar .. ':' .. e.o .. '->' .. e.s end
	end
	return table.concat(parts, ',')
end

local function applySound(reason)
	if not settings.enabled or not settings.sound then
		logEvent('sound-skip', 'reason=' .. tostring(reason) .. ' db-off')
		return false
	end
	if S.soundLease then return true end -- keep original backups across the session
	if inCombat() then
		S.soundPending = true
		logEvent('sound-defer-combat', 'reason=' .. tostring(reason))
		return false
	end
	local getF, setF = globalFn('GetCVar'), globalFn('SetCVar')
	if not getF or not setF then
		logEvent('sound-skip', 'reason=no-cvar-api')
		return false
	end
	local lease = {}
	for _, cvar in ipairs(CVARS) do
		local ok, cur = pcall(getF, cvar)
		local n = ok and readable(cur) and tonumber(cur) or nil
		if n == nil then
			logEvent('sound-read-failed', 'cvar=' .. cvar .. ' cur=' .. fmtV(cur))
		elseif n > 0 and n < 1 then
			local want = '1'
			local ok2, r2 = pcall(setF, cvar, want)
			if ok2 and r2 ~= false then
				lease[cvar] = { o = tostring(cur), s = want }
			else
				logEvent('sound-apply-failed',
					'cvar=' .. cvar .. ' cur=' .. tostring(cur) .. ' want=' .. want
					.. ' ret=' .. fmtV(r2))
			end
		else
			-- Already loud enough, or 0 (the player's own mute choice): leave it.
			logEvent('sound-nochange', 'cvar=' .. cvar .. ' cur=' .. tostring(cur))
		end
	end
	if next(lease) then
		S.soundLease = lease
		S.soundPending = false
		S.soundRestorePending = false
		logEvent('sound-apply', 'reason=' .. tostring(reason) .. ' ' .. leaseText(lease))
		return true
	end
	logEvent('sound-apply-empty', 'reason=' .. tostring(reason))
	return false
end

local function restoreSound(reason)
	if not S.soundLease then return false end
	if inCombat() then
		S.soundRestorePending = true
		logEvent('sound-restore-defer-combat', 'reason=' .. tostring(reason))
		return false
	end
	local lease = S.soundLease
	S.soundLease = nil
	S.soundRestorePending = false
	local getF, setF = globalFn('GetCVar'), globalFn('SetCVar')
	local parts = {}
	for _, cvar in ipairs(CVARS) do
		local e = lease[cvar]
		if e then
			local cur
			if getF then
				local ok, v = pcall(getF, cvar)
				if ok then cur = v end
			end
			if cur ~= nil and readable(cur)
				and (tostring(cur) == e.s or closeNum(cur, e.s)) then
				local ok2, r2 = pcall(setF, cvar, e.o)
				if ok2 and r2 ~= false then
					parts[#parts + 1] = cvar .. ':restored ' .. e.s .. '->' .. e.o
				else
					logEvent('sound-restore-failed',
						'cvar=' .. cvar .. ' ret=' .. fmtV(r2))
					parts[#parts + 1] = cvar .. ':restore-failed'
				end
			else
				parts[#parts + 1] = cvar .. ':skip-not-ours cur=' .. fmtV(cur)
					.. ' ours=' .. e.s
			end
		end
	end
	logEvent('sound-restore', 'reason=' .. tostring(reason) .. ' ' .. table.concat(parts, ','))
	return true
end

--------------------------------------------------------------------------
-- Camera: yaw toward the bobber + zoom in, once per cast, out of combat
--------------------------------------------------------------------------

local function computeYawDelta(facingRad, px, py, bx, by)
	local fx, ax, ay, cx, cy = num(facingRad), num(px), num(py), num(bx), num(by)
	if not fx or not ax or not ay or not cx or not cy then return nil end
	local dx, dy = cx - ax, cy - ay
	if dx == 0 and dy == 0 then return 0 end
	local delta = math.deg(math.atan2(dx, dy)) - math.deg(fx)
	delta = ((delta + 180) % 360 + 360) % 360 - 180
	if delta == -180 then delta = 180 end
	return delta
end

-- Absolute-zoom probe for diagnosis only (no target mapping yet): when
-- the client exposes GetCameraZoom, log its value around apply/restore so
-- the applied/restored step balance (and a future absolute framing) can be
-- verified from the SavedVariables log alone. Secret-safe via fmtV.
local function probeCameraZoom(phase)
	local f = globalFn('GetCameraZoom')
	if not f then return end
	local ok, v = pcall(f)
	logEvent('camera-zoom-val', 'phase=' .. tostring(phase) .. ' value=' .. fmtV(v))
end

local function readZoom()
	local f = globalFn('GetCameraZoom')
	if not f then return nil end
	local ok, v = pcall(f)
	if not ok or not readable(v) then return nil end
	return tonumber(v)
end

-- Absolute zoom via per-frame ticker, following Blizzard's proven
-- pattern (Interface/AddOns/Blizzard_GamepadTargeting/TargetLogic.lua:78-84
-- UpdateCameraZoom: CameraZoomIn/Out(speed*mag*elapsed) called every
-- OnUpdate frame while the modifier is held, L195 RegisterForOnUpdate;
-- speed from the cameraZoomSpeed CVar, L204). Single calls had unreliable
-- getter effect live (deferred application), while repeated small calls
-- accumulate — so we step a fixed 0.5 toward the target DISTANCE every
-- tick, re-reading GetCameraZoom each tick (absorbs deferred effect),
-- until within 0.05 of target or ~2.5s elapsed. The held-key
-- MoveViewInStart path (Bindings_Standard.xml:1509) is not used: it
-- needs a matched Stop and offers no proportional control.
-- Mock-model derivation for tests: Blizzard accumulates each per-frame
-- argument in full, so the mock applies ZoomIn(x)/ZoomOut(x) argument x
-- immediately (distance -x/+x with clamp at 0); the ticker's re-reads
-- between calls make convergence identical for deferred clients.
local function stopZoomTicker(reason, quiet)
	S.zoomTickerGen = S.zoomTickerGen + 1
	if S.zoomTicker then
		local h = S.zoomTicker
		S.zoomTicker = nil
		if type(h.Cancel) == 'function' then pcall(h.Cancel, h) end
		if not quiet then
			logEvent('camera-zoom-tick-cancelled', 'reason=' .. tostring(reason))
		end
	end
end

local ZOOM_TICK_SECS = 0.05
local ZOOM_TIMEOUT_SECS = 2.5

-- Distance semantics (live-proven v0.1.5-v0.1.7): GetCameraZoom returns
-- camera DISTANCE in yards. CameraZoomIn(x) DECREASES it, CameraZoomOut(x)
-- INCREASES it (v0.1.7 baseline=0: ZoomIn calls correctly did nothing
-- wrong-direction target=baseline+4 was the bug; v0.1.5 restore reading
-- 10.799 was probe-lag on deferred ZoomIn effect). The ticker therefore
-- steps a fixed 0.5 toward the target distance, re-reading the getter
-- every tick (absorbs deferred application), settling within 0.05.
-- Pattern source: Blizzard_GamepadTargeting/TargetLogic.lua:78-84
-- (per-OnUpdate-frame CameraZoomIn/Out(speed*mag*elapsed), registered at
-- L195, speed from the cameraZoomSpeed CVar at L204). The held-key
-- MoveViewInStart path (Bindings_Standard.xml:1509) is not used: it
-- needs a matched Stop and offers no proportional control.
local function setZoomAbsolute(target, phase)
	stopZoomTicker('superseded', true)
	local gen = S.zoomTickerGen
	local cur = readZoom()
	if cur == nil then return nil end
	local baseline = cur
	local startedAt = nowT()
	local ticks = 0
	S.zoomPendingTarget = target
	S.zoomPendingPhase = phase
	local tickFn
	local function settle(reached, final)
		S.zoomPendingTarget = nil
		S.zoomPendingPhase = nil
		stopZoomTicker(reached and 'reached' or 'timeout', true)
		logEvent('camera-zoom-tick', 'phase=' .. tostring(phase)
			.. ' target=' .. fmtV(target) .. ' reached=' .. tostring(reached)
			.. ' ticks=' .. ticks .. ' final=' .. fmtV(final)
			.. ' baseline=' .. fmtV(baseline))
	end
	tickFn = function()
		if gen ~= S.zoomTickerGen then return end
		local curNow = readZoom()
		if curNow == nil then settle(false, nil) return end
		local remaining = target - curNow
		if math.abs(remaining) < 0.05 then
			settle(true, curNow)
			return
		end
		if nowT() - startedAt >= ZOOM_TIMEOUT_SECS then
			settle(false, curNow)
			return
		end
		local fn = curNow > target and globalFn('CameraZoomIn') or globalFn('CameraZoomOut')
		if fn then
			local ok, r = pcall(fn, 0.5)
			if not (ok and r ~= false) then
				logEvent('camera-error', 'zoom-tick phase=' .. tostring(phase)
					.. ' ret=' .. fmtV(r))
				settle(false, curNow)
				return
		end
		end
		ticks = ticks + 1
	end
	-- First step synchronously (immediate response), then per-frame.
	tickFn()
	if S.zoomPendingTarget ~= nil and gen == S.zoomTickerGen then
		local timer = rawget(_G, 'C_Timer')
		if type(timer) == 'table' and type(timer.NewTicker) == 'function' then
			local ok, h = pcall(timer.NewTicker, ZOOM_TICK_SECS, tickFn)
			if ok then S.zoomTicker = h end
		end
	end
	logEvent('camera-zoom-set', 'phase=' .. tostring(phase)
		.. ' baseline=' .. fmtV(baseline) .. ' target=' .. fmtV(target)
		.. ' before=' .. fmtV(baseline) .. ' after=' .. fmtV(readZoom())
		.. ' pending=' .. tostring(S.zoomPendingTarget ~= nil))
	return baseline
end

-- Apply this cast's zoom: absolute (baseline + zoomSteps) when the getter
-- works, else the legacy per-step balance. Records S.zoomBaseline.
local function applyZoom(phase)
	local base = readZoom()
	if base ~= nil then
		S.zoomBaseline = base
		local tgt = base - settings.zoomSteps
		if tgt < 0 then tgt = 0 end
		if tgt > base then tgt = base end
		setZoomAbsolute(tgt, phase)
		return settings.zoomSteps
	end
	S.zoomBaseline = nil
	logEvent('camera-zoom-fallback-steps', 'phase=' .. tostring(phase) .. ' reason=no-getter')
	local zoomDone = 0
	local zin = globalFn('CameraZoomIn')
	if zin then
		for i = 1, settings.zoomSteps do
			local okz, rz = pcall(zin, 1.0)
			if okz and rz ~= false then
				zoomDone = zoomDone + 1
			else
				logEvent('camera-error', 'CameraZoomIn step=' .. i .. ' ret=' .. fmtV(rz))
				break
			end
		end
	end
	return zoomDone
end

local function applyCamera(reason)
	if S.cameraApplied then return true end
	if not settings.enabled or not settings.camera then
		logEvent('camera-skip', 'reason=' .. tostring(reason) .. ' db-off')
		return false
	end
	if inCombat() then
		S.cameraPending = true
		logEvent('camera-defer-combat', 'reason=' .. tostring(reason))
		return false
	end
	local upos = globalFn('UnitPosition')
	local gpf = globalFn('GetPlayerFacing')
	local px, py, pmap, bx, by, bmap, facing
	local ok1, ok2, okf = false, false, false
	if upos then
		ok1, px, py, _, pmap = pcall(upos, 'player')
		ok2, bx, by, _, bmap = pcall(upos, 'softinteract')
	end
	if gpf then okf, facing = pcall(gpf) end
	local detail = 'player=(' .. fmtV(px) .. ',' .. fmtV(py) .. ',' .. fmtV(pmap) .. ')'
		.. ' softinteract=(' .. fmtV(bx) .. ',' .. fmtV(by) .. ',' .. fmtV(bmap) .. ')'
		.. ' facing=' .. fmtV(facing)
		.. ' posOk=' .. tostring(ok1) .. '/' .. tostring(ok2) .. '/' .. tostring(okf)
	if readable(pmap) and readable(bmap) and pmap ~= bmap then
		logEvent('camera-skip-map-mismatch',
			'reason=' .. tostring(reason) .. ' ' .. detail)
		return false
	end
	local delta = computeYawDelta(facing, px, py, bx, by)
	if delta == nil then
		-- Positions/facing unreadable (live 12.x: softinteract position
		-- may be nil/secret). The bobber is cast in front of the player,
		-- so zoom only; never guess a yaw sign without real positions.
		probeCameraZoom('apply-before')
		local zoomDone = applyZoom('apply')
		S.cameraApplied = true
		S.appliedYaw = nil
		S.appliedZoom = zoomDone
		S.cameraFallback = true
		S.cameraRestoredThisCast = false
		S.cameraPending = false
		probeCameraZoom('apply-after')
		logEvent('camera-fallback-zoom', 'reason=' .. tostring(reason)
			.. ' zoom=' .. zoomDone .. ' appliedSteps=' .. zoomDone .. ' ' .. detail)
		return zoomDone > 0
	end
	probeCameraZoom('apply-before')
	local flipped = false
	local flip = globalFn('FlipCameraYaw')
	if flip then
		local ok2, r = pcall(flip, delta)
		if ok2 and r ~= false then
			flipped = true
		else
			logEvent('camera-error', 'FlipCameraYaw delta=' .. string.format('%.2f', delta)
				.. ' ret=' .. fmtV(r))
		end
	else
		logEvent('camera-error', 'FlipCameraYaw missing delta=' .. string.format('%.2f', delta))
	end
	local zoomDone = applyZoom('apply')
	S.cameraApplied = true
	S.appliedYaw = flipped and delta or nil
	S.appliedZoom = zoomDone
	S.cameraFallback = false
	S.cameraRestoredThisCast = false
	S.cameraPending = false
	probeCameraZoom('apply-after')
	logEvent('camera-apply', 'delta=' .. string.format('%.2f', delta)
		.. ' facingDeg=' .. string.format('%.1f', math.deg(num(facing) or 0))
		.. ' zoom=' .. zoomDone .. ' appliedSteps=' .. zoomDone
		.. ' flip=' .. tostring(flipped)
		.. ' reason=' .. tostring(reason) .. ' ' .. detail)
	return flipped or zoomDone > 0
end

-- Restore is net-zero per cast and idempotent: the FIRST trigger (channel
-- stop of any kind, LOOT_CLOSED, loot opened, session end) restores
-- exactly the steps/yaw this cast applied; later triggers log a skip.
local function restoreCamera(reason)
	if not S.cameraApplied and S.appliedYaw == nil and S.appliedZoom == 0 then
		if S.cameraRestoredThisCast then
			S.cameraRestoredThisCast = false
			logEvent('camera-restore-skip', 'reason=already-restored')
		end
		return false
	end
	if inCombat() then
		S.cameraRestorePending = true
		logEvent('camera-restore-defer-combat', 'reason=' .. tostring(reason))
		return false
	end
	local yaw, zoom, fb = S.appliedYaw, S.appliedZoom, S.cameraFallback
	local zb = S.zoomBaseline
	if yaw ~= nil and yaw ~= 0 then
		local flip = globalFn('FlipCameraYaw')
		if flip then
			local ok, r = pcall(flip, -yaw)
			if not (ok and r ~= false) then
				logEvent('camera-error', 'FlipCameraYaw restore yaw=' .. tostring(yaw)
					.. ' ret=' .. fmtV(r))
			end
		end
	end
	if zb ~= nil and readZoom() ~= nil then
		-- Absolute restore to this cast's recorded baseline (correction
		-- loop inside handles a dropped first call).
		setZoomAbsolute(zb, 'restore')
	elseif zoom > 0 then
		if zb ~= nil then
			logEvent('camera-zoom-fallback-steps', 'phase=restore reason=no-getter')
		end
		local zout = globalFn('CameraZoomOut')
		if zout then
			for i = 1, zoom do
				local ok, r = pcall(zout, 1.0)
				if not (ok and r ~= false) then
					logEvent('camera-error', 'CameraZoomOut step=' .. i .. ' ret=' .. fmtV(r))
					break
				end
			end
		end
	end
	probeCameraZoom('restore')
	S.cameraApplied = false
	S.appliedYaw = nil
	S.appliedZoom = 0
	S.zoomBaseline = nil
	S.cameraFallback = false
	S.cameraRestoredThisCast = true
	S.cameraPending = false
	S.cameraRestorePending = false
	logEvent('camera-restore', 'yaw=' .. fmtV(yaw) .. ' zoom=' .. zoom
		.. ' restoredSteps=' .. zoom .. ' zoomBaseline=' .. fmtV(zb)
		.. ' fallback=' .. tostring(fb) .. ' reason=' .. tostring(reason))
	return true
end

--------------------------------------------------------------------------
-- Bobber identification (first new soft-interact GUID after the baseline)
--------------------------------------------------------------------------

local function parseEntry(guid)
	if type(guid) ~= 'string' then return nil end
	local segs = {}
	for s in guid:gmatch('[^-]+') do segs[#segs + 1] = s end
	if #segs == 0 then return nil end
	local n = tonumber(segs[#segs])
	if n then return math.floor(n) end
	if #segs >= 2 then
		n = tonumber(segs[#segs - 1])
		if n then return math.floor(n) end
	end
	return nil
end

local function currentSoftGUID()
	local f = globalFn('UnitGUID')
	if not f then return nil end
	local ok, g = pcall(f, 'softinteract')
	if ok and readable(g) and type(g) == 'string' then return g end
	return nil
end

local function softSample()
	local function sample(name)
		local f = globalFn(name)
		if not f then return 'no-api' end
		local ok, v = pcall(f, 'softinteract')
		if not ok then return 'err' end
		return fmtV(v)
	end
	return 'hasLootInteraction=' .. sample('UnitHasLootInteraction')
		.. ' inInteractRange=' .. sample('UnitIsInInteractRange')
		.. ' isGameObject=' .. sample('UnitIsGameObject')
end

local function considerBobber(source, guidOverride)
	if not S.channeling or not S.session then return false end
	if S.bobberGUID then return false end -- already locked this cast; later GUIDs ignored
	local guid = guidOverride
	if not (readable(guid) and type(guid) == 'string') then
		guid = currentSoftGUID()
	end
	if not guid then return false end
	if guid == S.baselineGUID then
		logEvent('bobber-baseline-skip', 'source=' .. tostring(source) .. ' guid=' .. guid)
		return false
	end
	local entry = parseEntry(guid)
	S.bobberGUID = guid
	S.bobberEntry = entry
	logEvent('bobber-lock', 'entry=' .. fmtV(entry) .. ' guid=' .. guid
		.. ' source=' .. tostring(source) .. ' ' .. softSample())
	applyCamera('bobber-lock')
	return true
end

local function stopPoll()
	if S.pollHandle then
		local h = S.pollHandle
		S.pollHandle = nil
		if type(h.Cancel) == 'function' then pcall(h.Cancel, h) end
	end
end

local function startPoll()
	if S.pollHandle then return end
	local timer = rawget(_G, 'C_Timer')
	if type(timer) ~= 'table' or type(timer.NewTicker) ~= 'function' then return end
	local ok, h = pcall(timer.NewTicker, 0.5, function() considerBobber('poll') end)
	if ok then S.pollHandle = h end
end

--------------------------------------------------------------------------
--------------------------------------------------------------------------
-- Secure routing. PRIMARY (FishNChill pattern): the state driver
-- "[channeling:<tok>] reel; [combat] lockdown; idle" plus the _onstate
-- snippet own PAD3 in reel/lockdown. The recast window is the one place
-- Lua must also bind out of combat: flipping the fisharmed attribute
-- while already idle does not re-run the snippet (it fires on state
-- transitions), so openCastWindow binds the cast button via
-- SetOverrideBindingClick out of combat and the snippet covers
-- in-combat transitions into idle+armed. Driverless clients use the
-- same Lua binds (reel INTERACTTARGET, window cast click) — there is no
-- other override anywhere. Binding writes happen out of combat only.
--------------------------------------------------------------------------

-- Set/clear the owner fisharmed attribute. Out of combat only; in combat
-- the desired value is deferred to PLAYER_REGEN_ENABLED.
local function setFishArmed(armed, reason)
	local want = armed and '1' or '0'
	local owner = frames.owner
	if not owner then
		logEvent('fisharmed-skip', 'reason=no-owner value=' .. want)
		return false
	end
	if S.fishArmedAttr == want and not S.armedAttrPending then return true end
	if inCombat() then
		S.armedAttrPending = true
		S.armedPendingValue = armed and true or false
		if armed then
			logEvent('armed-set-deferred', 'value=' .. want .. ' reason=' .. tostring(reason))
		else
			logEvent('armed-clear-deferred', 'value=' .. want .. ' reason=' .. tostring(reason))
		end
		return false
	end
	local ok = frameCall(owner, 'SetAttribute', 'fisharmed', want)
	if ok then
		S.fishArmedAttr = want
		S.armedAttrPending = false
		logEvent('fisharmed', 'value=' .. want .. ' reason=' .. tostring(reason))
		return true
	end
	logEvent('fisharmed-error', 'value=' .. want .. ' reason=' .. tostring(reason))
	return false
end

-- Recast window: fisharmed='1' exists ONLY here. Opens at LOOT_CLOSED
-- after fishing loot; closes on the first of channel-start (press
-- consumed), RECENT_WINDOW timeout, soft-interact to something that is
-- not our bobber, combat lockdown, or session end / toggle off. Closing
-- sets fisharmed='0' and clears bindings out of combat. Session, sound
-- lease and camera lifecycle are independent (channel lifetime).
local function closeCastWindow(reason, detail)
	if not S.castWindowOpen then return false end
	S.castWindowOpen = false
	S.castWindowGen = S.castWindowGen + 1
	local cleared = setFishArmed(false, 'window-close-' .. tostring(reason))
	local clearOk = false
	if cleared then
		local clearF = globalFn('ClearOverrideBindings')
		if clearF and frames.owner then
			local ok, r = pcall(clearF, frames.owner)
			clearOk = ok and r ~= false
			logEvent('cast-bind-clear', 'ok=' .. tostring(ok) .. ' ret=' .. fmtV(r)
				.. ' reason=' .. tostring(reason))
		end
	end
	S.routing = 'default'
	if reason == 'channel-start' then
		logEvent('cast-bind-consumed', 'reason=channel-start clearOk=' .. tostring(clearOk))
	else
		logEvent('cast-bind-release', 'reason=' .. tostring(reason)
			.. (detail and (' ' .. detail) or '')
			.. ' clearOk=' .. tostring(clearOk))
	end
	return true
end

-- Cast button macro maintenance (FishNChill Key.lua:72-87 pattern: the
-- cast button is type=macro with macrotext "/cast <Fishing name>",
-- rebuilt whenever the resolved name changes; live-proven: a type=spell
-- button clicked via the physical press logged cast-press yet never
-- started a channel in 12.1.7, while macro buttons are the shipped
-- addons' proven form). Plain "/cast <name>" with NO conditionals, so
-- nothing blocks a legitimate recast at the user's spot.
local function updateCastButtonMacro()
	local cast = frames.cast
	if not cast then return false end
	local nm = resolveFishingName()
	local desired = '/cast ' .. (nm or 'Fishing')
	if S.lastCastMacro == desired and not S.macroAttrPending then return true end
	if inCombat() then
		S.macroAttrPending = true
		logEvent('cast-macro-defer-combat', 'macrotext=' .. desired)
		return false
	end
	local ok = frameCall(cast, 'SetAttribute', 'type', 'macro')
		and frameCall(cast, 'SetAttribute', 'macrotext', desired)
	if ok then
		-- Readback-verify like the old spell path: a silent no-op
		-- SetAttribute must surface in the log, not as a dead press.
		local okT, gotT = frameCall(cast, 'GetAttribute', 'type')
		local okM, gotM = frameCall(cast, 'GetAttribute', 'macrotext')
		if okT and okM and gotT == 'macro' and gotM == desired then
			S.lastCastMacro = desired
			S.macroAttrPending = false
			logEvent('cast-macrotext', 'macrotext=' .. desired .. ' verify=ok')
			return true
		end
		logEvent('cast-macro-error', 'macrotext=' .. desired .. ' verify=mismatch'
			.. ' type=' .. fmtV(gotT) .. ' got=' .. fmtV(gotM))
		return false
	end
	logEvent('cast-macro-error', 'macrotext=' .. desired)
	return false
end

local function ensureDriver()
	if S.driverRegistered or not frames.owner then return false end
	local reg = globalFn('RegisterStateDriver')
	if not reg then
		logEvent('driver-skip', 'reason=no-register-api')
		return false
	end
	local token
	local nm = resolveFishingName()
	if nm and not nm:find('%s') then token = nm else token = tostring(S.learnedSpellID or DEFAULT_SPELL_ID) end
	local cond = '[channeling:' .. token .. '] reel; [combat] lockdown; idle'
	local ok, r = pcall(reg, frames.owner, 'fishstate', cond)
	if ok then
		S.driverRegistered = true
		logEvent('driver', 'cond=' .. cond)
		return true
	end
	logEvent('driver-error', 'cond=' .. cond .. ' ret=' .. fmtV(r))
	return false
end

local function refreshRouting(reason, force)
	local desired = 'default'
	if S.session and S.channeling then
		desired = 'reel'
	elseif S.castWindowOpen then
		desired = 'window'
	end
	-- Session == channeling lifetime; the window is the ONLY non-reel
	-- state where PAD3 is bound (to the cast button), for RECENT_WINDOW
	-- seconds after loot. Everywhere else PAD3 stays the default.
	if not force and desired == S.routing and not S.routingPending then
		return true
	end
	if inCombat() then
		S.routingPending = true
		logEvent('routing-defer-combat', 'want=' .. desired .. ' reason=' .. tostring(reason))
		return false
	end
	S.routingPending = false
	local owner = frames.owner
	if desired == 'window' then
		-- Lua bind at window open (out of combat; the generic combat
		-- defer above covers lockdown). Flipping fisharmed while idle
		-- does not re-run the snippet, so this bind is what actually
		-- applies in idle; the snippet armed branch covers transitions
		-- into idle while armed. Same release rules in both modes.
		local setF = globalFn('SetOverrideBindingClick')
		if setF and owner then
			local ok, r = pcall(setF, owner, true, PAD_KEY, CAST_NAME, 'LeftButton')
			if ok and r ~= false then
				S.routing = desired
				logEvent('routing', 'state=window owner=lua-window-bind key=' .. PAD_KEY
					.. ' button=' .. CAST_NAME .. ' reason=' .. tostring(reason))
				return true
			end
			logEvent('routing-error', 'state=window button=' .. CAST_NAME
				.. ' ret=' .. fmtV(r) .. ' ok=' .. tostring(ok))
			return false
		end
		logEvent('routing-skip', 'state=window reason=no-api')
		S.routing = desired
		return false
	end
	if S.driverRegistered then
		-- PRIMARY path: snippet owns PAD3 in reel/lockdown/armed/idle.
		-- Lua makes no binding calls here (the session-end clear in
		-- endSession is the one legitimate Lua clear).
		if S.routing ~= desired then
			logEvent('routing', 'state=' .. desired
				.. ' owner=secure-snippet path=primary reason=' .. tostring(reason))
		end
		S.routing = desired
		return true
	end
	-- SECONDARY hedge (driver registration failed / unsupported): Lua owns
	-- PAD3 via override bindings, out of combat only.
	if desired == 'reel' then
		local setB = globalFn('SetOverrideBinding')
		if setB and owner then
			local ok, r = pcall(setB, owner, true, PAD_KEY, 'INTERACTTARGET')
			if ok and r ~= false then
				S.routing = desired
				logEvent('routing', 'state=reel owner=lua-hedge key=' .. PAD_KEY
					.. ' command=INTERACTTARGET reason=' .. tostring(reason))
				return true
			end
			logEvent('routing-error', 'state=reel ret=' .. fmtV(r) .. ' ok=' .. tostring(ok))
			return false
		end
		logEvent('routing-skip', 'state=reel reason=no-api')
		S.routing = desired
		return false
	end
	-- default (driverless): clear Lua hedge overrides.
	local clearF = globalFn('ClearOverrideBindings')
	if clearF and owner then
		local ok, r = pcall(clearF, owner)
		if not ok or r == false then
			logEvent('routing-error', 'clear ret=' .. fmtV(r) .. ' ok=' .. tostring(ok))
		end
	end
	if S.routing ~= 'default' then
		logEvent('routing', 'state=default owner=lua-hedge reason=' .. tostring(reason))
	end
	S.routing = 'default'
	return true
end

local function openCastWindow(reason)
	S.castWindowOpen = true
	S.castWindowGen = S.castWindowGen + 1
	local gen = S.castWindowGen
	local openedAt = nowT()
	setFishArmed(true, reason)
	logEvent('cast-window-open', 'reason=' .. tostring(reason) .. ' secs=' .. RECENT_WINDOW)
	refreshRouting('cast-window-open')
	local timer = rawget(_G, 'C_Timer')
	if type(timer) ~= 'table' or type(timer.After) ~= 'function' then return end
	local tick
	tick = function()
		if gen ~= S.castWindowGen or not S.castWindowOpen then return end
		local elapsed = nowT() - openedAt
		if elapsed < RECENT_WINDOW then
			pcall(timer.After, RECENT_WINDOW - elapsed, tick)
			return
		end
		if S.channeling then
			closeCastWindow('channel-start')
			return
		end
		closeCastWindow('window-timeout')
	end
	pcall(timer.After, RECENT_WINDOW, tick)
end

--------------------------------------------------------------------------
-- Session start / end
--------------------------------------------------------------------------

local function startSession(reason, opts)
	opts = opts or {}
	if not settings.enabled then
		logEvent('session-skip-disabled', 'reason=' .. tostring(reason))
		return false
	end
	S.session = true
	S.channeling = true
	S.bobberGUID = nil
	S.bobberEntry = nil
	-- Net-zero guarantee: never discard a previous cast's applied
	-- zoom/yaw by resetting counters (the cumulative-zoom bug). Restore
	-- any leftover first; stop/closed triggers normally already did.
	if S.cameraApplied or S.appliedZoom > 0 or S.appliedYaw ~= nil then
		restoreCamera('cast-start')
	end
	S.cameraApplied = false
	S.appliedYaw = nil
	S.appliedZoom = 0
	S.zoomBaseline = nil
	S.cameraFallback = false
	S.cameraRestoredThisCast = false
	S.cameraPending = false
	S.cameraRestorePending = false
	if opts.skipBaseline then
		S.baselineGUID = nil
	else
		S.baselineGUID = currentSoftGUID()
	end
	S.lootSeenSinceStop = false
	S.fishingLootSeen = false
	S.lastFishingStopAt = nil
	-- A new channel consumes any open recast window (reel takes over).
	closeCastWindow('channel-start')
	logEvent('channel-start', 'reason=' .. tostring(reason)
		.. ' spellID=' .. fmtV(S.learnedSpellID)
		.. ' baseline=' .. tostring(S.baselineGUID))
	applySound(reason)
	updateCastButtonMacro()
	ensureDriver()
	refreshRouting(reason)
	startPoll()
	if opts.skipBaseline then considerBobber(tostring(reason)) end
	return true
end

local function endSession(reason)
	local had = S.session or S.channeling or S.soundLease ~= nil or S.cameraApplied
	stopPoll()
	S.channeling = false
	if S.castWindowOpen then closeCastWindow('session-end') end
	-- Session-end safety clear (out of combat): drops any driverless
	-- hedge override; in snippet-owned mode the reel->idle/lockdown
	-- transition already cleared. In combat the lockdown branch covers
	-- it and the regen refresh re-evaluates. Logged either way.
	if not inCombat() then
		local clearF = globalFn('ClearOverrideBindings')
		if clearF and frames.owner then
			local ok, r = pcall(clearF, frames.owner)
			logEvent('routing-clear-session-end', 'ok=' .. tostring(ok)
				.. ' ret=' .. fmtV(r) .. ' reason=' .. tostring(reason))
		end
	else
		logEvent('routing-clear-deferred-combat', 'reason=' .. tostring(reason))
	end
	stopZoomTicker('session-end')
	restoreCamera(reason)
	restoreSound(reason)
	S.session = false
	-- bobberGUID/bobberEntry intentionally survive the stop: the
	-- softinteract-other window release compares against them.
	S.baselineGUID = nil
	S.cameraFallback = false
	refreshRouting(reason)
	logEvent('session-end', 'reason=' .. tostring(reason) .. ' had=' .. tostring(had))
end

--------------------------------------------------------------------------
-- Loot chain. Session == channeling lifetime: the session has already
-- ended by the time LOOT_CLOSED fires. Slot-taking stays gated on
-- confirmed fishing loot; the recast window (press-to-cast) opens from
-- LOOT_CLOSED via maybeOpenCastWindow below.
--------------------------------------------------------------------------

-- Recast window opener (single call site: LOOT_CLOSED). No-press recast
-- is proven impossible in 12.1.7 (direct API and programmatic button
-- clicks from insecure handlers are silently blocked; every shipped
-- addon requires a physical press), so the only recast path is the
-- user's own PAD3 press while this short window is open: the snippet
-- (idle+fisharmed) or the Lua window bind clicks the secure cast button
-- on that press. Opens only after fishing loot (confirmed at
-- LOOT_OPENED, or the post-fishing-stop context when auto-loot
-- suppressed the opened event).
local function maybeOpenCastWindow(reason)
	if not settings.enabled or not settings.recast then
		logEvent('cast-window-skip', 'reason=db-off ' .. tostring(reason))
		return false
	end
	if S.channeling then
		logEvent('cast-window-skip', 'reason=channeling ' .. tostring(reason))
		return false
	end
	if S.castWindowOpen then
		logEvent('cast-window-skip', 'reason=already-open ' .. tostring(reason))
		return false
	end
	local ctx = nil
	if S.fishingLootSeen then
		ctx = 'fishing-loot-opened'
	elseif S.lastFishingStopAt ~= nil then
		ctx = 'post-fishing-stop'
	end
	if not ctx then
		logEvent('cast-window-skip', 'reason=no-fishing-loot ' .. tostring(reason))
		return false
	end
	openCastWindow('loot-closed')
	logEvent('cast-window-ctx', 'ctx=' .. ctx)
	return true
end

local function onLootOpened(autoLoot)
	-- Fires while dormant (session already ended at channel stop):
	-- slot-taking stays gated solely on confirmed fishing loot.
	logEvent('loot-opened', 'auto=' .. tostring(autoLoot)
		.. ' session=' .. tostring(S.session))
	S.lootSeenSinceStop = true
	restoreCamera('loot-opened')
	if autoLoot == true then
		-- Client auto-loot already took the slots (and may suppress this
		-- event entirely in some flows; LOOT_CLOSED carries the chain).
		-- Still record whether this was fishing loot for the window gate.
		local af = globalFn('IsFishingLoot')
		local aok, ar = false, nil
		if af then aok, ar = pcall(af) end
		S.fishingLootSeen = (aok and ar == true)
		logEvent('loot-autoloot', 'arg=true client already took slots; skip taking'
			.. ' fishing=' .. tostring(S.fishingLootSeen))
		return
	end
	local isFish = false
	local f = globalFn('IsFishingLoot')
	if f then
		local ok, r = pcall(f)
		if ok and r == true then
			isFish = true
		else
			logEvent('loot-check', 'IsFishingLoot ok=' .. tostring(ok) .. ' ret=' .. fmtV(r))
		end
	else
		logEvent('loot-check', 'IsFishingLoot missing')
	end
	S.fishingLootSeen = isFish
	if not isFish then
		logEvent('loot-ignore', 'reason=not-fishing-loot')
		return
	end
	local n = 0
	local gn = globalFn('GetNumLootItems')
	if gn then
		local ok, r = pcall(gn)
		local rn = ok and num(r) or nil
		if rn then n = math.floor(rn) end
	end
	local looted = 0
	for i = 1, n do
		local link = nil
		local ginfo = globalFn('GetLootSlotInfo')
		if ginfo then
			local ok, _, lk = pcall(ginfo, i)
			if ok then link = lk end
		end
		if readable(link) and type(link) == 'string' and link ~= '' then
			local fn = globalFn('LootSlot')
			if fn then
				local ok, r = pcall(fn, i)
				if ok then
					looted = looted + 1
				else
					logEvent('loot-slot-error', 'slot=' .. i .. ' ret=' .. fmtV(r))
				end
			end
		else
			logEvent('loot-slot-skip', 'slot=' .. i .. ' empty')
		end
	end
	logEvent('loot-take', 'slots=' .. looted .. '/' .. n)
	if not inCombat() then
		local cl = globalFn('CloseLoot')
		if cl then
			local ok, r = pcall(cl)
			logEvent('loot-close-call', 'ok=' .. tostring(ok) .. ' ret=' .. fmtV(r))
		end
	else
		logEvent('loot-close-skip', 'reason=combat')
	end
end

local function onLootClosed()
	-- The recast chain keys off LOOT_CLOSED alone: with auto-loot the
	-- client may never emit LOOT_OPENED (live v0.1.1), yet loot was taken
	-- and this event fired (twice). Log the branch taken for diagnosis.
	local branch = S.lootSeenSinceStop and 'with-opened' or 'without-opened'
	logEvent('loot-closed', 'branch=' .. branch
		.. ' session=' .. tostring(S.session)
		.. ' channeling=' .. tostring(S.channeling))
	-- Camera net-zero safety trigger (works when LOOT_OPENED never fires
	-- and if a stop event was missed): normally a skip after stop-restore.
	restoreCamera('loot-closed')
	maybeOpenCastWindow('loot-closed')
end

--------------------------------------------------------------------------
-- ConsolePort settings integration (v0.2.0 pilot). Idioms follow the
-- installed CP sources: AddVariables + Define/Data datapoints
-- (ConsolePort/API.lua, ConsolePort_Cursor/Database.lua),
-- CPAPI.LinkEnv (ConsolePort/Utils/Utils.lua), the db callable
-- accessor db('Settings/<var>') with the saved/default Proxy backed by
-- the ConsolePortSettings SavedVariables table
-- (ConsolePort/Model/Data/Data.lua UpdateDataSource), and
-- db:RegisterSafeCallback('Settings/<var>', fn, owner, ...) handlers
-- receiving (owner, value) or re-reading the accessor (consumers in
-- ConsolePort/Controller/*, ConsolePort_Rings/Controller/Auto.lua).
-- Guarded: with no ConsolePort/AddVariables the addon behaves exactly
-- as before from its own defaults (OptionalDeps).
--------------------------------------------------------------------------

local CP_VARS = {
	{ field = 'enabled', key = 'FishEnabled' },
	{ field = 'sound', key = 'FishSound' },
	{ field = 'camera', key = 'FishCamera' },
	{ field = 'recast', key = 'FishRecast' },
	{ field = 'zoomSteps', key = 'FishZoomSteps' },
}
local CP_KEY = {}
for _, v in ipairs(CP_VARS) do CP_KEY[v.field] = v.key end

-- Resolve the CP db object + datapoint constructors (LinkEnv idiom
-- first, GetData fallback for CP versions without CPAPI.LinkEnv).
local function cpInit()
	if S.cpReady then return true end
	local cp = rawget(_G, 'ConsolePort')
	if type(cp) ~= 'table' or type(cp.AddVariables) ~= 'function' then
		return false
	end
	local cpdb, Data, Define
	local cpapi = rawget(_G, 'CPAPI')
	if type(cpapi) == 'table' and type(cpapi.LinkEnv) == 'function' then
		local ok, def, dat, _env, d = pcall(cpapi.LinkEnv, ADDON_NAME_ARG, ADDON_ENV_ARG or {})
		if ok and type(dat) == 'table' then
			Define, Data, cpdb = def, dat, d
		end
	end
	if type(cpdb) ~= 'table' and type(cp.GetData) == 'function' then
		local ok, d = pcall(function() return cp:GetData() end)
		if ok then cpdb = d end
	end
	if type(cpdb) ~= 'table' then return false end
	if type(Data) ~= 'table' and type(cpdb.Data) == 'table' then Data = cpdb.Data end
	if type(Data) ~= 'table' then return false end
	S.cpDB, S.cpData, S.cpDefine = cpdb, Data, Define
	S.cpReady = true
	return true
end

-- Local Define fallback mirroring CPAPI.Define semantics (head/main/sort
-- stamping) for CP builds where LinkEnv is unavailable.
local cpHead, cpMain, cpSort = '', '', 0
local function cpLocalDefine(v1, v2, startIndex)
	if type(v1) == 'string' then
		cpHead, cpMain, cpSort = v1, v2, startIndex or 0
		return nil
	end
	cpSort = cpSort + 1
	v1.sort = cpSort
	v1.head = cpHead
	v1.main = cpMain
	return v1
end

local function registerCPVariables()
	if S.cpRegistered or not S.cpReady then return false end
	local cp = rawget(_G, 'ConsolePort')
	local Data = S.cpData
	if not cp or not Data then return false end
	local define = S.cpDefine or cpLocalDefine
	local mainLabel = rawget(_G, 'INTERFACE_LABEL')
	if type(mainLabel) ~= 'string' then mainLabel = 'Interface' end
	define('FishAssist', mainLabel, 2)
	local vars = {
		FishEnabled = define({ Data.Bool(true);
			name = 'Enable FishAssist';
			desc = 'Master toggle. The session lasts only while a fishing channel you cast is active.';
		});
		FishSound = define({ Data.Bool(true);
			name = 'Louder Splash Sound';
			desc = 'Raise master/SFX volume while fishing so the bobber splash is loud. Restored at channel stop.';
		});
		FishCamera = define({ Data.Bool(true);
			name = 'Camera Framing';
			desc = 'Turn and zoom the camera toward your bobber for this cast (absolute zoom, restored at stop).';
		});
		FishRecast = define({ Data.Bool(true);
			name = 'Recast Window';
			desc = 'After looting, bind PAD3 to the cast button for 10 seconds so one press recasts. Released on timeout, soft-interacting something else, combat, or toggle off.';
		});
		FishZoomSteps = define({ Data.Range(4, 1, 1, 8);
			name = 'Zoom Steps';
			desc = 'Camera distance steps in from the per-cast baseline (1-8). Applied on the next cast.';
		});
	}
	local ok, r = pcall(cp.AddVariables, cp, vars)
	if ok then
		S.cpRegistered = true
		logEvent('cp-registered', 'vars=5 head=FishAssist')
		return true
	end
	logEvent('cp-register-error', 'ret=' .. fmtV(r))
	return false
end

-- Single apply path for a setting change (slash, CP callback, seeding
-- sync): updates the cache and runs side effects through the existing
-- session/sound/camera/window paths (combat deferral happens inside
-- those paths). Equal values are a no-op, which also dedupes the
-- callback echo of a slash write-through.
local function applySettingValue(field, value, source)
	if field == 'zoomSteps' then
		local n = num(value)
		if not n then return false end
		n = math.floor(n)
		if n < 1 then n = 1 end
		if n > 8 then n = 8 end
		if settings.zoomSteps == n then return true end
		settings.zoomSteps = n
		logEvent('setting', 'zoomSteps=' .. n .. ' source=' .. tostring(source))
		return true
	end
	if type(value) ~= 'boolean' then return false end
	if settings[field] == value then return true end
	settings[field] = value
	logEvent('setting', field .. '=' .. tostring(value) .. ' source=' .. tostring(source))
	if field == 'enabled' and not value then
		endSession(source == 'slash' and 'slash-off' or 'setting-off')
	elseif field == 'sound' then
		if not value then
			restoreSound('setting-sound-off')
		elseif S.session and S.channeling then
			applySound('setting-sound-on')
		end
	elseif field == 'camera' then
		if not value then
			restoreCamera('setting-camera-off')
		elseif S.session and S.channeling and S.bobberGUID and not S.cameraApplied then
			applyCamera('setting-camera-on')
		end
	elseif field == 'recast' and not value then
		closeCastWindow('recast-off')
	end
	return true
end

local function writeCPSetting(field, value)
	if not S.cpReady or not S.cpDB then return false end
	local key = CP_KEY[field]
	if not key then return false end
	local ok, r = pcall(S.cpDB, 'Settings/' .. key, value)
	if not ok then
		logEvent('cp-write-error', 'var=' .. key .. ' ret=' .. fmtV(r))
		return false
	end
	return true
end

local function cpHandlerFor(field)
	return function(owner, value)
		local v = value
		if not readable(v) and S.cpDB then
			local ok, rv = pcall(S.cpDB, 'Settings/' .. CP_KEY[field])
			if ok then v = rv end
		end
		applySettingValue(field, v, 'cp-callback')
	end
end

local function registerCPCallbacks()
	if S.cpCallbacksRegistered or not S.cpReady then return false end
	local cpdb = S.cpDB
	local reg = nil
	if type(cpdb.RegisterSafeCallback) == 'function' then
		reg = 'RegisterSafeCallback'
	elseif type(cpdb.RegisterCallback) == 'function' then
		reg = 'RegisterCallback'
	end
	if not reg then
		logEvent('cp-callback-skip', 'reason=no-register-api')
		return false
	end
	for _, v in ipairs(CP_VARS) do
		local ok, r = pcall(cpdb[reg], cpdb, 'Settings/' .. v.key, cpHandlerFor(v.field), S)
		if not ok then
			logEvent('cp-callback-error', 'var=' .. v.key .. ' ret=' .. fmtV(r))
		end
	end
	S.cpCallbacksRegistered = true
	logEvent('cp-callbacks', 'count=' .. #CP_VARS .. ' via=' .. reg)
	return true
end

-- One-time integration: register vars + callbacks, seed legacy own-SV
-- values into the registry where CP has no saved value yet (saved
-- presence = raw ConsolePortSettings table lookup, the Proxy backing
-- store in Data.lua UpdateDataSource), then sync the cache FROM the
-- registry (CP is the source of truth when present). Never reseeds.
local function initCPIntegration(reason)
	if not cpInit() then return false end
	registerCPVariables()
	registerCPCallbacks()
	if not db.cpSettingsSeeded then
		local raw = rawget(_G, 'ConsolePortSettings')
		local seeded = 0
		for _, v in ipairs(CP_VARS) do
			local legacy = legacySettings[v.field]
			if legacy ~= nil then
				local saved = (type(raw) == 'table') and raw[v.key] or nil
				if saved == nil then
					local val = nil
					if v.field == 'zoomSteps' then
						local n = num(legacy)
						if n then
							val = math.floor(n)
							if val < 1 then val = 1 end
							if val > 8 then val = 8 end
						end
					elseif type(legacy) == 'boolean' then
						val = legacy
					end
					if val ~= nil and writeCPSetting(v.field, val) then
						seeded = seeded + 1
					end
				end
			end
		end
		db.cpSettingsSeeded = true
		logEvent('cp-seeded', 'count=' .. seeded .. ' reason=' .. tostring(reason))
	end
	for _, v in ipairs(CP_VARS) do
		local ok, val = pcall(S.cpDB, 'Settings/' .. v.key)
		if ok and readable(val) then
			if v.field == 'zoomSteps' then
				local n = num(val)
				if n then
					n = math.floor(n)
					if n < 1 then n = 1 end
					if n > 8 then n = 8 end
					settings.zoomSteps = n
				end
			elseif type(val) == 'boolean' then
				settings[v.field] = val
			end
		end
	end
	logEvent('cp-synced', 'reason=' .. tostring(reason))
	return true
end

--------------------------------------------------------------------------
-- Event handling
--------------------------------------------------------------------------

local function channelEventSpell(args, n)
	-- Real signature: (unit, castID, spellID[, interrupted]). Tolerate the
	-- shorter (unit, spellID) shape as well.
	if n >= 3 then return args[3] end
	return args[2]
end

local function handleChannelStart(args, n)
	if args[1] ~= 'player' then return end
	local sid = channelEventSpell(args, n)
	local fishing, learnID = false, nil
	local sidNum = num(sid)
	if sidNum ~= nil and isFishingID(sidNum) then
		fishing, learnID = true, math.floor(sidNum)
	else
		-- Unknown readable ID, or secret/missing ID: match by fishing
		-- NAME, never trusting the raw ID alone. Order: spell-info name
		-- for the event ID, then UnitChannelInfo (name / its spellID).
		-- A name match learns the ID (detect-learn, persisted).
		if sidNum ~= nil and learnIfFishingName(math.floor(sidNum), 'event-spellinfo-name') then
			fishing, learnID = true, math.floor(sidNum)
		else
			local okc, cid, cname = channelInfoFishing()
			if okc then
				fishing, learnID = true, cid or sidNum
				if readable(cname) and type(cname) == 'string' then
					S.learnedSpellName = cname
				end
			end
		end
	end
	if not fishing then
		logEvent('channel-start-ignore', 'spellID=' .. fmtV(sid) .. ' unit=' .. tostring(args[1]))
		return
	end
	if learnID then S.learnedSpellID = learnID end
	if S.channeling then
		logEvent('channel-start-dup', 'spellID=' .. fmtV(learnID))
		return
	end
	startSession('channel-start')
end

local function handleChannelStop(args, n)
	if args[1] ~= 'player' then return end
	if not S.session and not S.channeling then return end
	local interrupted = nil
	for i = 2, n do
		if type(args[i]) == 'boolean' then interrupted = args[i] end
	end
	local sid = channelEventSpell(args, n)
	local sidNum = num(sid)
	if sidNum ~= nil and not isFishingID(sidNum)
		and not learnIfFishingName(math.floor(sidNum), 'stop-spellinfo-name') then
		logEvent('channel-stop-ignore', 'spellID=' .. fmtV(sid))
		return
	end
	S.channeling = false
	stopPoll()
	-- Session == channeling lifetime: ANY stop kind ends the session
	-- (sound lease + camera restored inside endSession, PAD3 back to
	-- the untouched default). Recast, if any, is a pending action
	-- started later by LOOT_CLOSED while dormant.
	if interrupted == true then
		logEvent('channel-stop', 'interrupted=true spellID=' .. fmtV(sid))
		endSession('channel-stop-interrupted')
	else
		logEvent('channel-stop', 'interrupted=' .. tostring(interrupted)
			.. ' spellID=' .. fmtV(sid))
		-- Post-fishing-stop context for the LOOT_CLOSED window gate
		-- (auto-loot may suppress LOOT_OPENED entirely).
		S.lastFishingStopAt = nowT()
		S.fishingLootSeen = false
		endSession('channel-stop-normal')
		-- Arm the recast window NOW (not only at LOOT_CLOSED) so a press
		-- immediately after loot lands on the cast binding; LOOT_CLOSED
		-- dedupes via already-open. Independent of the ended session.
		maybeOpenCastWindow('channel-stop')
	end
end

local function handleEvent(event, ...)
	local args = { ... }
	local n = select('#', ...)
	if event == 'ADDON_LOADED' then
		if args[1] ~= nil and args[1] ~= ADDON_NAME then return end
		adoptDB()
		initCPIntegration('addon-loaded')
		resolveFishingName()
		updateCastButtonMacro()
		ensureDriver()
	elseif event == 'PLAYER_LOGIN' then
		adoptDB()
		initCPIntegration('player-login')
		local okc, cid, cname = channelInfoFishing()
		if okc then
			if cid then S.learnedSpellID = cid end
			if readable(cname) and type(cname) == 'string' then
				S.learnedSpellName = cname
			end
			startSession('player-login', { skipBaseline = true })
		else
			logEvent('login', 'no-channel')
		end
	elseif event == 'UNIT_SPELLCAST_CHANNEL_START' then
		handleChannelStart(args, n)
	elseif event == 'UNIT_SPELLCAST_CHANNEL_STOP' then
		handleChannelStop(args, n)
	elseif event == 'PLAYER_SOFT_INTERACT_CHANGED' then
		local cand = nil
		for i = 1, n do
			local a = args[i]
			if type(a) == 'string' and a:find('-', 1, true) then cand = a break end
		end
		-- Soft-target release: while the cast window is open and we are
		-- not channeling, soft-interacting something that is not our
		-- bobber releases PAD3 immediately (one-way; a manual cast
		-- re-enters reel normally). Same GUID or nil changes nothing.
		if S.castWindowOpen and not S.channeling then
			local newGuid = cand
			if not (readable(newGuid) and type(newGuid) == 'string') then
				newGuid = currentSoftGUID()
			end
			if newGuid ~= nil and newGuid ~= S.bobberGUID then
				closeCastWindow('softinteract-other', 'guid=' .. newGuid)
			end
		end
		considerBobber('soft-interact-event', cand)
	elseif event == 'LOOT_OPENED' then
		onLootOpened(args[1])
	elseif event == 'LOOT_CLOSED' then
		onLootClosed()
	elseif event == 'PLAYER_REGEN_DISABLED' then
		-- No Lua binding calls in combat. The secure _onstate snippet
		-- (lockdown branch) owns bindings from here; Lua deferred work
		-- is refreshed on PLAYER_REGEN_ENABLED.
		logEvent('combat-start', 'routingPending=1')
		S.routingPending = true
		closeCastWindow('combat-lockdown')
		stopZoomTicker('combat')
	elseif event == 'PLAYER_REGEN_ENABLED' then
		logEvent('combat-end', '')
		if S.armedAttrPending then setFishArmed(S.armedPendingValue, 'regen-enabled') end
		if S.macroAttrPending then updateCastButtonMacro() end
		if S.soundRestorePending then restoreSound('regen-enabled') end
		if S.cameraRestorePending then restoreCamera('regen-enabled') end
		if S.zoomPendingTarget ~= nil then
			setZoomAbsolute(S.zoomPendingTarget, S.zoomPendingPhase)
		end
		if S.session and S.channeling then
			if S.soundPending then applySound('regen-enabled') end
			refreshRouting('regen-enabled', true)
			if S.cameraPending and S.bobberGUID then applyCamera('regen-enabled') end
		elseif S.castWindowOpen then
			refreshRouting('regen-enabled', true)
		elseif S.routingPending then
			refreshRouting('regen-enabled')
		end
	end
end

local function onEventDispatcher(_, event, ...)
	local ok, err = pcall(handleEvent, event, ...)
	if not ok then
		pcall(logEvent, 'error', 'event=' .. tostring(event) .. ' err=' .. fmtV(err))
	end
end

--------------------------------------------------------------------------
-- Slash command
--------------------------------------------------------------------------

local function slashStatus()
	local pf = globalFn('print')
	if not pf then return end
	local lease = S.soundLease and leaseText(S.soundLease) or 'none'
	pcall(pf, 'ConsolePort_FishAssist ' .. VERSION
		.. ' enabled=' .. tostring(settings.enabled)
		.. ' sound=' .. tostring(settings.sound)
		.. ' camera=' .. tostring(settings.camera)
		.. ' recast=' .. tostring(settings.recast)
		.. ' zoomSteps=' .. tostring(settings.zoomSteps))
	pcall(pf, 'state channeling=' .. tostring(S.channeling)
		.. ' session=' .. tostring(S.session)
		.. ' routing=' .. tostring(S.routing)
		.. ' castWindow=' .. tostring(S.castWindowOpen)
		.. ' fisharmed=' .. fmtV(S.fishArmedAttr)
		.. ' bobberEntry=' .. fmtV(S.bobberEntry)
		.. ' bobberGUID=' .. tostring(S.bobberGUID)
		.. ' baselineGUID=' .. tostring(S.baselineGUID))
	local learnedParts = {}
	for id in pairs(FISHING_IDS) do learnedParts[#learnedParts + 1] = tostring(id) end
	table.sort(learnedParts)
	pcall(pf, 'soundLease=' .. lease
		.. ' cameraFallback=' .. tostring(S.cameraFallback)
		.. ' cameraApplied=' .. tostring(S.cameraApplied)
		.. ' appliedYaw=' .. fmtV(S.appliedYaw)
		.. ' appliedZoom=' .. tostring(S.appliedZoom)
		.. ' learnedSpellID=' .. fmtV(S.learnedSpellID)
		.. ' learnedSpellName=' .. fmtV(S.learnedSpellName)
		.. ' fishingIDs=' .. table.concat(learnedParts, ','))
	local first = math.max(1, #db.log - 9)
	for i = first, #db.log do
		local e = db.log[i]
		pcall(pf, '  [' .. fmtV(e.t) .. '] ' .. tostring(e.msg))
	end
end

local function slash(msg)
	local low = type(msg) == 'string' and msg:lower() or ''
	low = low:match('^%s*(.-)%s*$') or ''
	if low == '' then
		slashStatus()
		return
	end
	local a, b = low:match('^(%S+)%s*(%S*)')
	if a == 'on' and b == '' then
		applySettingValue('enabled', true, 'slash')
		writeCPSetting('enabled', true)
		logEvent('slash-on', '')
		if not S.channeling then
			local okc, cid = channelInfoFishing()
			if okc then
				if cid then S.learnedSpellID = cid end
				startSession('slash-on')
			else
				refreshRouting('slash-on')
			end
		end
	elseif a == 'off' and b == '' then
		applySettingValue('enabled', false, 'slash')
		writeCPSetting('enabled', false)
		logEvent('slash-off', '')
	elseif a == 'sound' and (b == 'on' or b == 'off') then
		logEvent('slash-sound-' .. b, '')
		applySettingValue('sound', b == 'on', 'slash')
		writeCPSetting('sound', b == 'on')
	elseif a == 'camera' and (b == 'on' or b == 'off') then
		logEvent('slash-camera-' .. b, '')
		applySettingValue('camera', b == 'on', 'slash')
		writeCPSetting('camera', b == 'on')
	elseif a == 'recast' and (b == 'on' or b == 'off') then
		logEvent('slash-recast-' .. b, '')
		applySettingValue('recast', b == 'on', 'slash')
		writeCPSetting('recast', b == 'on')
	elseif a == 'zoom' then
		local n = tonumber(b)
		if b ~= '' and n and n == math.floor(n) and n >= 1 and n <= 8 then
			applySettingValue('zoomSteps', n, 'slash')
			writeCPSetting('zoomSteps', n)
			db.zoomMigrated46 = true -- explicit choice persists across migration
			logEvent('slash-zoom', 'steps=' .. n)
			local pf = globalFn('print')
			if pf then pcall(pf, 'zoomSteps=' .. n .. ' (applies next cast)') end
		else
			logEvent('slash-zoom-invalid', 'value=' .. b)
			local pf = globalFn('print')
			if pf then
				pcall(pf, 'Usage: /cpfish zoom <1-8> (current zoomSteps=' .. settings.zoomSteps .. ')')
			end
		end
	else
		local pf = globalFn('print')
		if pf then
			pcall(pf, 'Usage: /cpfish | /cpfish on|off | /cpfish sound on|off'
				.. ' | /cpfish camera on|off | /cpfish recast on|off | /cpfish zoom <1-8>')
		end
		slashStatus()
	end
end

--------------------------------------------------------------------------
-- Frame creation (secure templates) + event registration
--------------------------------------------------------------------------

local function makeFrame(kind, name, parent, template)
	local cf = globalFn('CreateFrame')
	if not cf then return nil end
	local ok, fr = pcall(cf, kind, name, parent, template)
	if ok then return fr end
	return nil
end

local function regEvent(fr, e)
	if fr == nil then return end
	local isChannel = e == 'UNIT_SPELLCAST_CHANNEL_START' or e == 'UNIT_SPELLCAST_CHANNEL_STOP'
	if isChannel and type(fr.RegisterUnitEvent) == 'function' then
		local ok = pcall(fr.RegisterUnitEvent, fr, e, 'player')
		if ok then return end
	end
	if type(fr.RegisterEvent) == 'function' then
		pcall(fr.RegisterEvent, fr, e)
	end
end

local function createFrames()
	if frames.events then return end
	local ui = rawget(_G, 'UIParent')
	frames.owner = makeFrame('Frame', OWNER_NAME, ui, 'SecureHandlerStateTemplate')
	if frames.owner then
		frameCall(frames.owner, 'SetAttribute', '_onstate-fishstate', ONSTATE_SRC)
		frameCall(frames.owner, 'SetAttribute', 'fishkey', PAD_KEY)
		frameCall(frames.owner, 'SetAttribute', 'fisharmed', '0')
		S.fishArmedAttr = '0'
	end
	frames.cast = makeFrame('Button', CAST_NAME, nil, 'SecureActionButtonTemplate')
	if frames.cast then
		-- FishNChill parity (Key.lua PressButton): a macro button acting
		-- on key-down. type=spell buttons logged cast-press live yet
		-- never cast in 12.1.7; macro buttons are the proven form.
		frameCall(frames.cast, 'RegisterForClicks', 'AnyDown')
		frameCall(frames.cast, 'SetAttribute', 'useOnKeyDown', true)
		frameCall(frames.cast, 'SetAttribute', 'type', 'macro')
		frameCall(frames.cast, 'SetAttribute', 'macrotext',
			'/cast ' .. (resolveFishingName() or 'Fishing'))
		-- Physical-press evidence: PostClick is read-only logging only.
		frameCall(frames.cast, 'SetScript', 'PostClick', function()
			local okM, gotM = frameCall(frames.cast, 'GetAttribute', 'macrotext')
			logEvent('cast-press', 'spell=' .. fmtV(S.learnedSpellID)
				.. ' macrotext=' .. fmtV(okM and gotM or nil))
		end)
		-- Deliberately do NOT preset S.lastCastMacro here: the init-time
		-- updateCastButtonMacro() must still execute SetAttribute and its
		-- readback-verify log (a preset silently skips ever setting them).
		local okT, gotT = frameCall(frames.cast, 'GetAttribute', 'type')
		local okM, gotM = frameCall(frames.cast, 'GetAttribute', 'macrotext')
		logEvent('cast-attrs-init', 'type=' .. fmtV(gotT) .. ' macrotext=' .. fmtV(gotM)
			.. ' ok=' .. tostring(okT and okM))
	end
	-- No interact button: the native INTERACTTARGET binding (secure
	-- snippet) performs soft-interact; a "/interact" macro button does not.
	frames.events = makeFrame('Frame', FRAME_NAME, ui)
	if frames.events then
		frameCall(frames.events, 'SetScript', 'OnEvent', onEventDispatcher)
		local evs = {
			'ADDON_LOADED', 'PLAYER_LOGIN',
			'UNIT_SPELLCAST_CHANNEL_START', 'UNIT_SPELLCAST_CHANNEL_STOP',
			'PLAYER_SOFT_INTERACT_CHANGED',
			'LOOT_OPENED', 'LOOT_CLOSED',
			'PLAYER_REGEN_DISABLED', 'PLAYER_REGEN_ENABLED',
		}
		for _, e in ipairs(evs) do regEvent(frames.events, e) end
	end
end

--------------------------------------------------------------------------
-- Init + exports
--------------------------------------------------------------------------

adoptDB()
createFrames()
resolveFishingName()
updateCastButtonMacro()
ensureDriver()

M.Version = VERSION
M.GetDB = function()
	local out = {}
	for k, v in pairs(db) do out[k] = v end
	out.enabled = settings.enabled
	out.sound = settings.sound
	out.camera = settings.camera
	out.recast = settings.recast
	out.zoomSteps = settings.zoomSteps
	return out
end
M.GetState = function()
	return {
		channeling = S.channeling, session = S.session,
		routing = S.routing,
		bobberGUID = S.bobberGUID, bobberEntry = S.bobberEntry,
		baselineGUID = S.baselineGUID,
		learnedSpellID = S.learnedSpellID, learnedSpellName = S.learnedSpellName,
		soundActive = S.soundLease ~= nil, soundLease = S.soundLease,
		cameraApplied = S.cameraApplied, appliedYaw = S.appliedYaw,
		appliedZoom = S.appliedZoom, castPath = S.castPath,
		cameraFallback = S.cameraFallback, castWindowOpen = S.castWindowOpen,
		fishArmedAttr = S.fishArmedAttr,
		learnedIDs = db.learnedIDs,
	}
end
M.GetLog = function()
	local out = {}
	for i, v in ipairs(db.log) do out[i] = v end
	return out
end
M.ComputeYawDelta = computeYawDelta
M.ParseGameObjectEntry = parseEntry
M.IsFishingSpellID = function(id)
	return isFishingID(id)
end
M.Slash = slash
M.Frames = frames

_G.SLASH_CPFISH1 = '/cpfish'
local slashList = rawget(_G, 'SlashCmdList')
if type(slashList) ~= 'table' then
	slashList = {}
	_G.SlashCmdList = slashList
end
slashList.CPFISH = function(msg)
	local ok, err = pcall(slash, msg)
	if not ok then pcall(logEvent, 'error', 'slash err=' .. fmtV(err)) end
end

return M
