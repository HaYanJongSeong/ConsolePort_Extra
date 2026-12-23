-- Offline host-stub harness for ConsolePort_FishAssist.
-- Run from anywhere:  luajit tests/fish-assist.lua
--
-- No game, no ConsolePort install, no bindings writes against a real client:
-- every WoW API the addon touches is stubbed and recorded (CVars, camera
-- calls, override-binding calls, loot calls, secure frames, C_Timer queue,
-- secret values). Scenarios drive the events frame and the slash command
-- exactly as the client would, then assert on recorded calls + state + the
-- addon's own diagnostic log.

local realPrint = print

local src = debug.getinfo and debug.getinfo(1, 'S').source or nil
local file = (src and src:match('^@(.+)$')) or 'tests/fish-assist.lua'
local testsDir = file:match('^(.*)/[^/]*$') or '.'
local root = testsDir:match('^(.*)/[^/]*$') or '.'
local ADDON_FILE = root .. '/FishAssist.lua'

local fh = io.open(ADDON_FILE, 'r')
if not fh then error('cannot open addon source: ' .. ADDON_FILE) end
local SOURCE = fh:read('*a')
fh:close()

local loadchunk = load or loadstring

local passed, failed = 0, 0
local function check(cond, msg)
	if cond then
		passed = passed + 1
	else
		failed = failed + 1
		realPrint('FAIL: ' .. msg)
	end
end

local G = _G
local ALL = {}
local SECRET = {} -- unique sentinel standing in for a secret spellID value

local GLOBALS_TO_CLEAR = {
	'ConsolePort_FishAssistDB',
	'ConsolePortFishAssistFrame', 'ConsolePortFishAssistOwner',
	'ConsolePortFishAssistCast', 'ConsolePortFishAssistInteract',
	'SLASH_CPFISH1', 'SlashCmdList', 'UIParent', 'print',
	'CreateFrame', 'InCombatLockdown', 'GetTime',
	'GetCVar', 'SetCVar',
	'UnitChannelInfo', 'IsCurrentSpell', 'UnitGUID', 'UnitPosition',
	'GetPlayerFacing', 'FlipCameraYaw', 'CameraZoomIn', 'CameraZoomOut', 'GetCameraZoom',
	'RegisterStateDriver', 'UnregisterStateDriver',
	'SetOverrideBindingClick', 'SetOverrideBinding', 'ClearOverrideBindings', 'SecureHandlerWrapScript',
	'GetSpellInfo', 'C_Spell', 'CastSpellByID', 'PROFESSIONS_FISHING', 'IsPlayerSpell',
	'UnitHasLootInteraction', 'UnitIsInInteractRange', 'UnitIsGameObject',
	'ConsolePort', 'CPAPI', 'ConsolePortSettings', 'INTERFACE_LABEL',
	'IsFishingLoot', 'GetNumLootItems', 'GetLootSlotInfo', 'LootSlot', 'CloseLoot',
	'C_Item', 'GetItemInfoInstant',
	'C_Timer', 'issecretvalue', 'canaccessvalue', 'self', 'GetInventoryItemID', 'C_Sound', 'IsSwimming', 'IsUsableSpell', 'UnitExists', 'UnitIsInteractable',
}

local ALLOWED_NEW_GLOBALS = {
	['ConsolePort_FishAssistDB'] = true,
	['ConsolePortFishAssistFrame'] = true,
	['ConsolePortFishAssistOwner'] = true,
	['ConsolePortFishAssistCast'] = true,
	['ConsolePortFishAssistInteract'] = true,
	['SLASH_CPFISH1'] = true,
}

local SPELL_NAMES = {
	[131476] = 'Fishing', [131474] = 'Fishing', [131490] = 'Fishing',
	[377895] = 'Make Fishing Pole', [1224771] = '공허 구멍 낚시',
	[999002] = 'Fishing', -- unknown ID learnable only via spell-info name (P-b2)
	[888001] = 'Cooking', -- unknown non-fishing ID (P-c)
}

local function goGUID(entry, uniq)
	return 'GameObject-0-1000-0-0-' .. tostring(uniq or '0001') .. '-' .. tostring(entry)
end

local function loadMod(opts)
	opts = opts or {}
	for _, k in ipairs(GLOBALS_TO_CLEAR) do G[k] = nil end

	local T = {
		combat = opts.combat or false,
		now = 100, prints = {}, events = {}, unitEvents = {},
		frames = {}, createdList = {}, clicks = {}, clickLog = {},
		setCVarCalls = {}, flips = {}, zoomIn = {}, zoomOut = {},
		zoomValue = opts.zoomStart or 10, zoomReads = 0,
		bindingClicks = {}, clearBindings = 0, stateDrivers = {}, overrideBindings = {},
		cvars = { Sound_SFXVolume = '0.4', Sound_MasterVolume = '0.5' },
		channel = nil, softGUID = nil, facing = 0,
		positions = {
			player = { 0, 0, 0, 1000 },
			softinteract = { 10, 0, 0, 1000 },
		},
		isFishingLoot = opts.isFishingLoot ~= false, poleItem = 6256,
		lootSlots = opts.lootSlots or { { link = 'item:1' }, { link = nil }, { link = 'item:2' } },
		looted = {}, closeLoot = 0,
		timers = {}, tickerFn = nil, tickerCancelled = false, tickers = {},
		secrets = {}, leakList = {},
		setCVarReturn = opts.setCVarReturn, flipThrow = opts.flipThrow,
		clickStartsChannel = opts.clickStartsChannel or false,
		clickStartsChannelOnAttempt = opts.clickStartsChannelOnAttempt,
		castClickCount = 0,
		apiStartsChannel = opts.apiStartsChannel or false,
		apiStartsChannelOnAttempt = opts.apiStartsChannelOnAttempt,
		apiCalls = {}, apiCallCount = 0,
		frameBindingClicks = 0, frameClears = 0,
	}
	if opts.cvars then for k, v in pairs(opts.cvars) do T.cvars[k] = v end end
	if opts.secretSpell then T.secrets[SECRET] = true end
	if opts.channelAtLogin then T.channel = opts.channelAtLogin end
	ALL[#ALL + 1] = T

	G.UIParent = { GetName = function() return 'UIParent' end }
	G.print = function(...)
		local parts = {}
		for i = 1, select('#', ...) do parts[i] = tostring((select(i, ...))) end
		T.prints[#T.prints + 1] = table.concat(parts, '\t')
	end
	G.GetTime = function() return T.now end
	G.InCombatLockdown = function() return T.combat end
	G.GetCVar = function(name) return T.cvars[name] end
	G.SetCVar = function(name, value)
		T.setCVarCalls[#T.setCVarCalls + 1] = { name = name, value = tostring(value) }
		if T.setCVarReturn == false then return false end
		T.cvars[name] = tostring(value)
		return true
	end
	if not opts.noStateDriver then
		G.RegisterStateDriver = function(frame, state, conditions)
			T.stateDrivers[#T.stateDrivers + 1] = { frame = frame, state = state, conditions = conditions }
		end
	end
	G.UnregisterStateDriver = function() end
	G.SetOverrideBindingClick = function(owner, prio, key, btn, mouse)
		T.bindingClicks[#T.bindingClicks + 1] =
			{ owner = owner, prio = prio, key = key, button = btn, mouse = mouse }
		return true
	end
	G.SetOverrideBinding = function(owner, prio, key, command)
		T.overrideBindings[#T.overrideBindings + 1] =
			{ owner = owner, prio = prio, key = key, command = command }
		return true
	end
	G.ClearOverrideBindings = function(owner)
		T.clearBindings = T.clearBindings + 1
		T.lastClearOwner = owner
		return true
	end
	G.SecureHandlerWrapScript = function(frame, script, header, body)
		T.wrapped = { frame = frame, script = script, header = header, body = body }
	end
	G.UnitChannelInfo = function(unit)
		if unit == 'player' and T.channel then
			return T.channel.name, nil, nil, 0, 0, false, false, T.channel.spellID, false, 0, 77
		end
		return nil
	end
	G.IsCurrentSpell = function(x)
		if T.channel and (x == T.channel.spellID or x == T.channel.name) then return true end
		return nil
	end
	G.UnitGUID = function(unit)
		if unit == 'softinteract' then return T.softGUID end
		if unit == 'softfriend' then return T.softFriendGUID end
		if unit == 'target' then return T.targetGUID end
		if unit == 'player' then return 'Player-1-ABC' end
		return nil
	end
	G.UnitExists = function(unit)
		if T.existsUnits and T.existsUnits[unit] ~= nil then return T.existsUnits[unit] end
		if unit == 'softinteract' then return T.softGUID ~= nil end
		if unit == 'softfriend' then return T.softFriendGUID ~= nil end
		if unit == 'target' then return T.targetGUID ~= nil end
		return false
	end
	G.UnitIsInteractable = function(unit)
		if unit == 'target' then return T.targetInteractable or false end
		return false
	end
	G.UnitPosition = function(unit)
		local p = T.positions[unit]
		if p then return p[1], p[2], p[3], p[4] end
		return nil
	end
	G.GetPlayerFacing = function() return T.facing end
	G.FlipCameraYaw = function(delta)
		T.flips[#T.flips + 1] = delta
		if T.flipThrow then error('FlipCameraYaw boom') end
		return true
	end
	-- Distance semantics (live-proven): getter = yards; ZoomIn(x) moves
	-- closer (distance -= x, clamped at 0), ZoomOut(x) moves away (+= x).
	G.CameraZoomIn = function(amount)
		T.zoomIn[#T.zoomIn + 1] = amount or 1
		T.zoomValue = math.max(0, T.zoomValue - (tonumber(amount) or 1))
		return true
	end
	G.CameraZoomOut = function(amount)
		T.zoomOut[#T.zoomOut + 1] = amount or 1
		T.zoomValue = T.zoomValue + (tonumber(amount) or 1)
		return true
	end
	if not opts.noCameraZoomGetter then
		G.GetCameraZoom = function() T.zoomReads = T.zoomReads + 1; return T.zoomValue end
	end
	G.UnitHasLootInteraction = function() return T.softHasLoot or false end
	G.UnitIsInInteractRange = function() return T.softInRange or false end
	G.UnitIsGameObject = function() return T.softIsGO ~= false end
	G.IsFishingLoot = function() return T.isFishingLoot end
	if not opts.noPoleAPI then
		G.GetInventoryItemID = function(_, slot)
			if slot == 28 then return T.poleItem end
			if slot == 16 then return T.mainHand end
			if slot == 17 then return T.offHand end
		end
	end
	G.GetNumLootItems = function() return opts.lootCount or #T.lootSlots end
	G.GetLootSlotInfo = function(i)
		local s = T.lootSlots[i]
		if not s or not s.link then return nil, nil, 0, 1, false, false, nil, true, false, 0 end
		return 'item', s.link, s.qty or 1, 1, false, false, nil, true, false, 0
	end
	G.LootSlot = function(i)
		T.looted[#T.looted + 1] = i
		return true
	end
	G.CloseLoot = function()
		T.closeLoot = T.closeLoot + 1
		return true
	end
	if not opts.noSound then
		G.C_Sound = { PlaySound = function(...)
			T.reelPlays = T.reelPlays or {}
			T.reelPlayCount = (T.reelPlayCount or 0) + 1
			T.reelPlays[T.reelPlayCount] = { ... }
			return true, 1
		end }
	end
	G.GetSpellInfo = function(x)
		if type(x) == 'number' then return SPELL_NAMES[x] end
		return x, nil, nil, nil, nil, nil, nil
	end
	if not opts.noSwimAPI then
		G.IsSwimming = function() return T.isSwimming or false end
	end
	G.C_Spell = {
		IsSpellUsable = not opts.noUsableAPI and function(id)
			local u = T.usableById and T.usableById[id]
			if u == nil then u = T.usableSpell end
			local pw = T.usablePowerById and T.usablePowerById[id]
			if pw == nil then pw = (u == false) end
			return u, pw
		end or nil,
		GetSpellInfo = function(x)
			if type(x) == 'number' then
				if SPELL_NAMES[x] then return { name = SPELL_NAMES[x], spellID = x } end
				return nil
			end
			return { name = x }
		end,
		GetSpellName = function(id) return SPELL_NAMES[id] end,
	}
	-- Direct cast API mocks (v0.1.4): channel starts only when the mock is
	-- told to succeed (bool, or from the Nth API call on). apiGlobalOnly
	-- omits the C_Spell member; noCastAPI omits both.
	local function apiCast(spell, fnName)
		T.apiCalls[#T.apiCalls + 1] = { spell = spell, fn = fnName }
		T.apiCallCount = T.apiCallCount + 1
		if T.apiStartsChannel
			or (T.apiStartsChannelOnAttempt and T.apiCallCount >= T.apiStartsChannelOnAttempt) then
			T.channel = { name = 'Fishing', spellID = 131476 }
		end
		return true
	end
	if not opts.noCastAPI and not opts.apiGlobalOnly then
		G.C_Spell.CastSpellByID = function(spell) return apiCast(spell, 'C_Spell.CastSpellByID') end
	end
	if not opts.noCastAPI then
		G.CastSpellByID = function(spell) return apiCast(spell, 'global') end
	end
	G.PROFESSIONS_FISHING = 'Fishing'
	G.issecretvalue = function(v) return T.secrets[v] == true end
	G.canaccessvalue = function(v) return T.secrets[v] ~= true end
	G.SlashCmdList = {}

	G.C_Timer = {
		After = function(delay, fn)
			T.timers[#T.timers + 1] = { delay = delay, fn = fn }
			return { Cancel = function() end }
		end,
		NewTicker = function(interval, fn)
			T.tickerInterval = interval
			T.tickerFn = fn
			local h = { fn = fn, interval = interval, cancelled = false }
			function h:Cancel()
				self.cancelled = true
				T.tickerCancelled = true
				if T.tickerFn == fn then T.tickerFn = nil end
			end
			T.tickers[#T.tickers + 1] = h
			T.tickerHandle = h
			return h
		end,
	}

	G.INTERFACE_LABEL = 'Interface'
	if opts.cp then
		-- Mock ConsolePort native-settings registry: AddVariables captures
		-- the payload, the db callable reads saved-or-default and writes
		-- dispatch RegisterSafeCallback handlers with (owner, value).
		T.cpStore = opts.cpStoreShared or {}
		if opts.cpSaved then
			for k, v in pairs(opts.cpSaved) do T.cpStore[k] = v end
		end
		T.cpDefaults, T.cpCallbacks, T.cpWrites = {}, {}, {}
		local DataMock = {
			Bool = function(v)
				return { ctor = 'Bool', val = v, Get = function(self) return self.val end }
			end,
			Range = function(v, step, min, max)
				return { ctor = 'Range', val = v, step = step, min = min, max = max,
					Get = function(self) return self.val end }
			end,
		}
		local cpHead, cpMain, cpSort = '', '', 0
		local function DefineMock(v1, v2, startIndex)
			if type(v1) == 'string' then
				cpHead, cpMain, cpSort = v1, v2, startIndex or 0
				return nil
			end
			cpSort = cpSort + 1
			v1.sort, v1.head, v1.main = cpSort, cpHead, cpMain
			return v1
		end
		local cpdb = setmetatable({ Data = DataMock }, { __call = function(self, path, val)
			if type(path) ~= 'string' then return nil end
			local key = path:match('^Settings/(.+)$')
			if not key then return nil end
			if val ~= nil then
				T.cpStore[key] = val
				T.cpWrites[#T.cpWrites + 1] = { key = key, value = val }
				for _, cb in ipairs(T.cpCallbacks['Settings/' .. key] or {}) do
					pcall(cb.fn, cb.owner, val)
				end
				return val
			end
			if T.cpStore[key] ~= nil then return T.cpStore[key] end
			return T.cpDefaults[key]
		end })
		function cpdb:RegisterSafeCallback(event, fn, owner)
			T.cpCallbacks[event] = T.cpCallbacks[event] or {}
			T.cpCallbacks[event][#T.cpCallbacks[event] + 1] = { fn = fn, owner = owner }
		end
		G.ConsolePort = {
			AddVariables = function(self, vars)
				T.cpVars = vars
				for k, entry in pairs(vars) do T.cpDefaults[k] = entry[1]:Get() end
			end,
			GetData = function(self) return cpdb end,
		}
		G.ConsolePortSettings = T.cpStore
		if not opts.cpNoAPI then
			G.CPAPI = {
				LinkEnv = function(name, env)
					env = env or {}
					env.db = cpdb
					return DefineMock, DataMock, env, cpdb, name, nil
				end,
			}
		end
		T.cpdb = cpdb
		T.cpWrite = function(key, val) return cpdb('Settings/' .. key, val) end
	end

	G.CreateFrame = function(kind, name, parent, template)
		local fr = {
			kind = kind, name = name, parent = parent, template = template,
			attrs = {}, _events = {}, _scripts = {},
		}
		function fr:RegisterEvent(e)
			self._events[e] = true; T.events[e] = true
		end
		function fr:RegisterUnitEvent(e, unit)
			self._events[e] = true; T.events[e] = true; T.unitEvents[e] = unit
		end
		function fr:UnregisterEvent(e) self._events[e] = nil end
		function fr:SetScript(k, fn) self._scripts[k] = fn end
		function fr:GetScript(k) return self._scripts[k] end
		function fr:SetAttribute(k, v)
			if v == nil then self.attrs[k] = nil else self.attrs[k] = v end
		end
		function fr:GetAttribute(k) return self.attrs[k] end
		function fr:GetName() return self.name end
		function fr:RegisterForClicks(...) self.clicks = { ... } end
		function fr:SetBindingClick() T.frameBindingClicks = T.frameBindingClicks + 1 end
		function fr:ClearBindings() T.frameClears = T.frameClears + 1 end
		function fr:Show() self._shown = true end
		function fr:Hide() self._shown = false end
		function fr:IsShown() return self._shown ~= false end
		function fr:Click()
			T.clicks[self.name] = (T.clicks[self.name] or 0) + 1
			T.clickLog[#T.clickLog + 1] = self.name
			if self.name == 'ConsolePortFishAssistCast' then
				T.castClickCount = T.castClickCount + 1
				-- Macro execution model (live regression): only a
				-- type=macro button whose macrotext is '/cast <name>'
				-- actually casts. A type=spell button click records the
				-- press (PostClick still fires) but starts NO channel —
				-- exactly the v0.1.7 live failure.
				local mt = self.attrs.macrotext
				T.macroExecOk = self.attrs.type == 'macro'
					and type(mt) == 'string' and mt:sub(1, 6) == '/cast '
				T.lastMacro = mt
				if T.macroExecOk and not opts.macroNoChannel then
					T.channel = { name = 'Fishing', spellID = 131476 }
				end
			end
			local post = self._scripts.PostClick
			if post then post(self) end
			return true
		end
		T.createdList[#T.createdList + 1] = fr
		if name then
			T.frames[name] = fr
			G[name] = fr
		end
		if name == 'ConsolePortFishAssistFrame' then T.eventsFrame = fr end
		return fr
	end

	T.fireEvent = function(event, ...)
		local ef = T.eventsFrame
		if not ef or not ef._scripts.OnEvent then return 0 end
		ef._scripts.OnEvent(ef, event, ...)
		return 1
	end
	T.runTimers = function()
		local runs = 0
		while #T.timers > 0 and runs < 20 do
			runs = runs + 1
			local t = table.remove(T.timers, 1)
			t.fn()
		end
		return runs
	end
	T.tick = function()
		local snap = {}
		for i, h in ipairs(T.tickers) do snap[i] = h end
		for _, h in ipairs(snap) do
			if not h.cancelled then h.fn() end
		end
	end
	T.fireSlash = function(msg)
		G.SlashCmdList.CPFISH(msg)
	end
	T.printsText = function()
		return table.concat(T.prints, '\n')
	end

	-- Global-leak snapshot after stubs, before the addon chunk runs.
	local before = {}
	for k in pairs(G) do before[k] = true end

	local chunk, err = loadchunk(SOURCE, ADDON_FILE)
	if not chunk then error('addon load error: ' .. tostring(err)) end
	local M = chunk('ConsolePort_SmartExtraButton') -- merged addon name (0.12.0)
	T.M = M

	if opts.dbSeed then G.ConsolePort_FishAssistDB = opts.dbSeed end
	T.fireEvent('ADDON_LOADED', 'ConsolePort_SmartExtraButton')

	local leaks = {}
	for k in pairs(G) do
		if not before[k] and not ALLOWED_NEW_GLOBALS[k] then
			leaks[#leaks + 1] = tostring(k)
		end
	end
	table.sort(leaks)
	T.leakList = leaks
	return T, M
end

local function logHas(T, sub)
	for _, e in ipairs(T.M.GetLog()) do
		if e.msg and e.msg:find(sub, 1, true) then return true end
	end
	return false
end

local function lastBinding(T)
	return T.bindingClicks[#T.bindingClicks]
end

local function bindingTo(T, btn)
	for _, b in ipairs(T.bindingClicks) do
		if b.button == btn and b.key == 'PAD3' then return true end
	end
	return false
end

local function startFishing(T, spellID)
	T.channel = { name = 'Fishing', spellID = spellID or 131474 }
	T.fireEvent('UNIT_SPELLCAST_CHANNEL_START', 'player', 77, spellID or 131474)
end

-- Simulate the physical PAD3 press while the cast window is open: the
-- bound secure cast button clicks, then the client channel event fires.
local function pressCast(T, spellID)
	local btn = T.frames.ConsolePortFishAssistCast
	if btn then btn:Click() end
	-- Client response to a successful cast press. (If the macro did not
	-- execute, T.macroExecOk stays false and T.channel stays unset —
	-- tests assert macroExecOk directly to keep the regression honest.)
	T.fireEvent('UNIT_SPELLCAST_CHANNEL_START', 'player', 95, spellID or 131476)
end

--------------------------------------------------------------------------
-- A: creation, templates, attributes, driver, slash, defaults, leaks
--------------------------------------------------------------------------
do
	local T, M = loadMod()
	local owner = T.frames.ConsolePortFishAssistOwner
	local cast = T.frames.ConsolePortFishAssistCast
	check(owner ~= nil and owner.template == 'SecureHandlerStateTemplate', 'A: owner SecureHandlerStateTemplate')
	check(cast ~= nil and cast.template == 'SecureActionButtonTemplate', 'A: cast SecureActionButtonTemplate')
	check(cast and cast.attrs.type == 'macro'
		and cast.attrs.macrotext == '/cast Fishing'
		and cast.attrs.spell == nil, 'A: cast type=macro plain /cast Fishing (no spell attr)')
	check(T.frames.ConsolePortFishAssistInteract == nil,
		'A: no interact macro button (native INTERACTTARGET snippet instead)')
	check(cast and cast.clicks and cast.clicks[1] == 'AnyDown'
		and cast.attrs.useOnKeyDown == true, 'A: cast AnyDown + useOnKeyDown (FishNChill parity)')
	local onstate = owner and owner.attrs['_onstate-fishstate'] or ''
	check(onstate:find('ClearBindings', 1, true) ~= nil, 'A: _onstate clears bindings (fallback)')
	check(onstate:find("SetBinding(true, key, 'INTERACTTARGET')", 1, true) ~= nil,
		'A: _onstate reel binds native INTERACTTARGET')
	check(onstate:find("newstate == 'lockdown'", 1, true) ~= nil,
		'A: _onstate has lockdown branch')
	check(onstate:find("GetAttribute('fisharmed') == '1'", 1, true) ~= nil
		and onstate:find("SetBindingClick(true, key, 'ConsolePortFishAssistCast', 'LeftButton')", 1, true) ~= nil,
		'A: _onstate idle+fisharmed binds cast button (window only)')
	check(onstate:find('ConsolePortFishAssistInteract', 1, true) == nil,
		'A: _onstate does not reference an interact button')
	check(owner.attrs.fisharmed == '0' and owner.attrs.fishkey == 'PAD3',
		'A: owner defaults fisharmed=0 fishkey=PAD3')
	check(logHas(T, 'cast-attrs-init') and logHas(T, 'cast-macrotext')
		and logHas(T, 'verify=ok') and logHas(T, 'macrotext=/cast Fishing'),
		'A: cast macro set at creation + init verify logged (no preset skip)')
	check(#T.stateDrivers == 1 and T.stateDrivers[1].frame == owner
		and T.stateDrivers[1].state == 'fishstate'
		and T.stateDrivers[1].conditions:find('[channeling:Fishing] reel;', 1, true) ~= nil
		and T.stateDrivers[1].conditions:find('[combat] lockdown;', 1, true) ~= nil
		and T.stateDrivers[1].conditions:sub(-4) == 'idle',
		'A: state driver reel; [combat] lockdown; idle')
	check(T.events.ADDON_LOADED and T.events.PLAYER_LOGIN
		and T.events.UNIT_SPELLCAST_CHANNEL_START and T.events.UNIT_SPELLCAST_CHANNEL_STOP
		and T.events.PLAYER_SOFT_INTERACT_CHANGED and T.events.LOOT_OPENED
		and T.events.LOOT_CLOSED and T.events.PLAYER_REGEN_DISABLED
		and T.events.PLAYER_REGEN_ENABLED, 'A: all events registered')
	check(not T.events.PLAYER_SOFT_TARGET_CHANGED and not T.events.PLAYER_SOFT_FRIEND_CHANGED
		and not T.events.PLAYER_TARGET_CHANGED, 'A: skip unused target events')
	check(G.SLASH_CPFISH1 == '/cpfish' and G.SlashCmdList.CPFISH ~= nil, 'A: /cpfish registered')
	local db = M.GetDB()
	check(db.enabled == true and db.sound == true and db.camera == true
		and db.recast == true and db.zoomSteps == nil and type(db.log) == 'table',
		'A: 기본 낚시 설정에 줌 없음')
	check(#T.bindingClicks == 0 and T.clearBindings == 0 and #T.setCVarCalls == 0,
		'A: no binding/sound writes at load')
	check(T.wrapped == nil, 'A: no SecureHandlerWrapScript needed')
	check(M.Version == '0.2.3', 'A: version bumped to 0.2.3')
	check(M.IsFishingSpellID(131476) and M.IsFishingSpellID(131474) and M.IsFishingSpellID(131490)
		and M.IsFishingSpellID(377895) and M.IsFishingSpellID(1224771)
		and not M.IsFishingSpellID(12345), 'A: IsFishingSpellID set membership incl. 131476')
end

--------------------------------------------------------------------------
-- B: fishing detection by ID (sound lease + reel routing + baseline)
--------------------------------------------------------------------------
do
	local T, M = loadMod()
	T.softGUID = goGUID(9999, 'base')
	startFishing(T, 131474)
	local st = M.GetState()
	check(st.channeling and st.session, 'B: session+channeling by spellID')
	check(st.baselineGUID == goGUID(9999, 'base'), 'B: pre-cast baseline recorded')
	check(T.cvars.Sound_SFXVolume == '1' and T.cvars.Sound_MasterVolume == '1',
		'B: sound raised to 1.0')
	check(st.soundActive and st.soundLease.Sound_SFXVolume.o == '0.4'
		and st.soundLease.Sound_MasterVolume.o == '0.5', 'B: sound backups recorded')
	check(#T.bindingClicks == 0 and not bindingTo(T, 'ConsolePortFishAssistInteract'),
		'B: Lua does not override PAD3 to any button while reel (secure snippet owns it)')
	check(st.routing == 'reel' and logHas(T, 'owner=secure-snippet'),
		'B: routing state reel logged as secure-snippet owned')
	check(T.tickerFn ~= nil, 'B: poll ticker started while channeling')
	check(logHas(T, 'channel-start'), 'B: channel-start logged')
	-- Non-player and non-fishing starts are ignored on a fresh load.
	local T2, M2 = loadMod()
	T2.fireEvent('UNIT_SPELLCAST_CHANNEL_START', 'party1', 77, 131474)
	check(not M2.GetState().channeling, 'B: party unit channel ignored')
	T2.channel = { name = 'Cooking', spellID = 12345 }
	T2.fireEvent('UNIT_SPELLCAST_CHANNEL_START', 'player', 77, 12345)
	check(not M2.GetState().channeling, 'B: non-fishing spell ignored')
	check(logHas(T2, 'channel-start-ignore'), 'B: ignore logged')
end

--------------------------------------------------------------------------
-- C: secret spellID fallback to channel name; reload mid-channel at login
--------------------------------------------------------------------------
do
	local T, M = loadMod({ secretSpell = true })
	T.channel = { name = 'Fishing', spellID = SECRET }
	T.fireEvent('UNIT_SPELLCAST_CHANNEL_START', 'player', 77, SECRET)
	check(M.GetState().channeling and M.GetState().session,
		'C: secret spellID falls back to UnitChannelInfo name')
	check(M.GetState().learnedSpellID == 131476, 'C: secret ID not learned as spellID (stays default)')

	local bobber = goGUID(35591, 'login')
	local T2, M2 = loadMod({ channelAtLogin = { name = 'Fishing', spellID = 131474 } })
	T2.softGUID = bobber
	T2.fireEvent('PLAYER_LOGIN')
	local st2 = M2.GetState()
	check(st2.channeling and st2.session, 'C: PLAYER_LOGIN mid-channel starts session')
	check(st2.bobberGUID == bobber and st2.bobberEntry == 35591,
		'C: login mid-channel locks existing bobber (no baseline exclusion)')
end

--------------------------------------------------------------------------
-- D: bobber lock-on (baseline excluded, second GUID ignored, entry parse,
--    poll path, Retail entry accepted regardless)
--------------------------------------------------------------------------
do
	check(loadMod().M.ParseGameObjectEntry(goGUID(35591)) == 35591, 'D: entry parse 35591')
	check(loadMod({}).M.ParseGameObjectEntry('GameObject-0-1-2-3-987654') == 987654,
		'D: entry parse retail-ish 987654')
	check(loadMod({}).M.ParseGameObjectEntry('junk') == nil, 'D: entry parse garbage nil')
	check(loadMod({}).M.ParseGameObjectEntry(nil) == nil, 'D: entry parse nil')

	local base = goGUID(9999, 'base')
	local own = goGUID(35591, 'own1')
	local other = goGUID(35591, 'othr')
	local T, M = loadMod()
	T.softGUID = base
	startFishing(T)
	T.fireEvent('PLAYER_SOFT_INTERACT_CHANGED', 'softinteract', base)
	check(M.GetState().bobberGUID == nil, 'D: baseline GUID not locked')
	check(logHas(T, 'bobber-baseline-skip'), 'D: baseline skip logged')
	T.softGUID = own; T.softHasLoot = true; T.softInRange = true
	T.fireEvent('PLAYER_SOFT_INTERACT_CHANGED', 'softinteract', own)
	local st = M.GetState()
	check(st.bobberGUID == own and st.bobberEntry == 35591, 'D: first new GUID locked, entry 35591')
	check(logHas(T, 'bobber-lock') and logHas(T, 'entry=35591')
		and logHas(T, 'hasLootInteraction=true') and logHas(T, 'inInteractRange=true')
		and logHas(T, 'isGameObject=true'), 'D: lock log carries sampled diagnostics')
	T.softGUID = other
	T.fireEvent('PLAYER_SOFT_INTERACT_CHANGED', 'softinteract', other)
	check(M.GetState().bobberGUID == own, 'D: second GUID ignored once locked')

	local T2, M2 = loadMod()
	startFishing(T2)
	T2.softGUID = goGUID(777001, 'poll')
	T2.tick()
	check(M2.GetState().bobberGUID == goGUID(777001, 'poll')
		and M2.GetState().bobberEntry == 777001,
		'D: poll locks bobber, unknown entry accepted and logged')
	check(logHas(T2, 'entry=777001'), 'D: unknown entry in log for in-game verification')
end

--------------------------------------------------------------------------
-- E: camera yaw math (pure) + integration + map mismatch
--------------------------------------------------------------------------
do
	local _, M = loadMod()
	local function near(a, b) return a ~= nil and math.abs(a - b) < 0.001 end
	check(near(M.ComputeYawDelta(0, 0, 0, 0, 10), 0), 'E: north delta 0')
	check(near(M.ComputeYawDelta(0, 0, 0, 10, 0), 90), 'E: east delta 90')
	check(near(M.ComputeYawDelta(0, 0, 0, -10, 0), -90), 'E: west delta -90')
	check(near(math.abs(M.ComputeYawDelta(0, 0, 0, 0, -10)), 180), 'E: south delta |180|')
	local b10x, b10y = math.sin(math.rad(10)) * 10, math.cos(math.rad(10)) * 10
	local b350x, b350y = math.sin(math.rad(350)) * 10, math.cos(math.rad(350)) * 10
	check(near(M.ComputeYawDelta(math.rad(350), 0, 0, b10x, b10y), 20), 'E: wrap 350->10 = +20')
	check(near(M.ComputeYawDelta(math.rad(10), 0, 0, b350x, b350y), -20), 'E: wrap 10->350 = -20')
	check(M.ComputeYawDelta(nil, 0, 0, 1, 1) == nil, 'E: bad facing nil')

	local T, M2 = loadMod()
	startFishing(T)
	T.softGUID = goGUID(35591, 'cam1')
	T.fireEvent('PLAYER_SOFT_INTERACT_CHANGED', 'softinteract', T.softGUID)
	check(#T.flips == 1 and near(T.flips[1], 90), 'E: FlipCameraYaw(+90) toward east bobber')
	T.tick()
	check(#T.zoomIn == 0 and #T.zoomOut == 0 and T.zoomValue == 10, 'E: 회전 시 거리 고정')
	check(M2.GetState().cameraApplied and near(M2.GetState().appliedYaw, 90),
		'E: applied yaw recorded')

	local T3 = loadMod({
		setup = nil,
	})
	T3.positions.player = { 0, 0, 0, 1000 }
	T3.positions.softinteract = { 10, 0, 0, 999 }
	startFishing(T3)
	T3.softGUID = goGUID(35591, 'cam2')
	T3.fireEvent('PLAYER_SOFT_INTERACT_CHANGED', 'softinteract', T3.softGUID)
	check(T3.M.GetState().bobberGUID ~= nil, 'E: bobber still locks on map mismatch')
	check(#T3.flips == 0 and #T3.zoomIn == 0, 'E: map mismatch skips camera')
	check(logHas(T3, 'camera-skip-map-mismatch'), 'E: map mismatch logged')
end

--------------------------------------------------------------------------
-- F: sound lease restore-only-if-ours; SetCVar failure; toggles
--------------------------------------------------------------------------
do
	local T, M = loadMod()
	startFishing(T)
	T.cvars.Sound_SFXVolume = '0.7' -- user changed it behind our back
	T.fireEvent('UNIT_SPELLCAST_CHANNEL_STOP', 'player', 77, 131474, true)
	check(T.cvars.Sound_SFXVolume == '0.7', 'F: user-changed SFX not overwritten on restore')
	check(T.cvars.Sound_MasterVolume == '0.5', 'F: untouched Master restored to backup')
	check(not M.GetState().session and not M.GetState().channeling,
		'F: interrupted stop ends session')
	check(logHas(T, 'sound-restore') and logHas(T, 'skip-not-ours'), 'F: skip-not-ours logged')
	check(T.clearBindings >= 1, 'F: routing cleared at session end')

	local T2, M2 = loadMod()
	startFishing(T2)
	T2.fireEvent('UNIT_SPELLCAST_CHANNEL_STOP', 'player', 77, 131474, true)
	check(T2.cvars.Sound_SFXVolume == '0.4' and T2.cvars.Sound_MasterVolume == '0.5',
		'F: clean restore to backups')
	check(not M2.GetState().soundActive, 'F: lease cleared after restore')

	local T3, M3 = loadMod({ setCVarReturn = false })
	startFishing(T3)
	check(not M3.GetState().soundActive, 'F: SetCVar false -> no lease recorded')
	check(T3.cvars.Sound_SFXVolume == '0.4', 'F: failed SetCVar leaves value')
	check(logHas(T3, 'sound-apply-failed'), 'F: apply failure logged')
	local callsBefore = #T3.setCVarCalls
	T3.fireEvent('UNIT_SPELLCAST_CHANNEL_STOP', 'player', 77, 131474, true)
	check(#T3.setCVarCalls == callsBefore, 'F: no restore calls without a lease')

	local T4, M4 = loadMod()
	startFishing(T4)
	T4.fireSlash('sound off')
	check(T4.cvars.Sound_SFXVolume == '0.4' and not M4.GetState().soundActive,
		'F: sound off restores lease mid-session')
	T4.fireSlash('sound on')
	check(T4.cvars.Sound_SFXVolume == '1' and M4.GetState().soundActive,
		'F: sound on re-leases while channeling')
end

--------------------------------------------------------------------------
-- G: press routing states across the session lifecycle
--------------------------------------------------------------------------
do
	local T, M = loadMod()
	check(M.GetState().routing == 'default', 'G: idle routing default')
	startFishing(T)
	check(M.GetState().routing == 'reel', 'G: channeling routing reel')
	T.fireEvent('UNIT_SPELLCAST_CHANNEL_STOP', 'player', 77, 131474, false)
	check(not M.GetState().session and not M.GetState().channeling
		and M.GetState().routing == 'window' and M.GetState().castWindowOpen,
		'G: normal stop ends session AND opens recast window')
	check(T.cvars.Sound_SFXVolume == '0.4' and T.cvars.Sound_MasterVolume == '0.5',
		'G: sound lease restored at normal stop')
	check(logHas(T, 'channel-stop') and logHas(T, 'session-end')
		and logHas(T, 'reason=channel-stop-normal'), 'G: normal stop session-end logged')
	-- Combat: Lua makes NO binding calls (secure snippet owns reel in
	-- combat); regen refreshes deferred routing for a live channel.
	startFishing(T) -- recast-style second channel (channel flag already set)
	T.combat = true
	local clearsBefore = T.clearBindings
	local clicksBefore = #T.bindingClicks
	T.fireEvent('PLAYER_REGEN_DISABLED')
	check(T.clearBindings == clearsBefore and #T.bindingClicks == clicksBefore,
		'G: REGEN_DISABLED makes no Lua binding calls (secure snippet owns reel)')
	check(logHas(T, 'combat-start'), 'G: combat start logged')
	T.combat = false
	T.fireEvent('PLAYER_REGEN_ENABLED')
	check(M.GetState().routing == 'reel', 'G: REGEN_ENABLED re-arms reel while channeling')
	check(not bindingTo(T, 'ConsolePortFishAssistInteract'),
		'G: reel never Lua-bound to an interact button')
end

--------------------------------------------------------------------------
-- H: loot opened (take non-empty slots, close, camera restore) + false guard
--------------------------------------------------------------------------
do
	local T, M = loadMod()
	startFishing(T)
	T.softGUID = goGUID(35591, 'loot')
	T.fireEvent('PLAYER_SOFT_INTERACT_CHANGED', 'softinteract', T.softGUID)
	check(#T.flips == 1 and T.zoomValue == 10, 'H: 찌를 향해 수평 회전만 적용')
	T.zoomValue = 15
	T.fireEvent('UNIT_SPELLCAST_CHANNEL_STOP', 'player', 77, 131474, false)
	T.fireEvent('LOOT_OPENED', false)
	check(#T.looted == 2 and T.looted[1] == 1 and T.looted[2] == 3,
		'H: only non-empty slots looted (1 and 3)')
	check(T.closeLoot == 1, 'H: CloseLoot called once')
	check(#T.flips == 1 and T.zoomValue == 15, 'H: 전리품 획득 시 수동 거리와 회전 유지')
	T.now = T.now + 61
	T.runTimers()
	T.tick()
	check(#T.flips == 2 and T.flips[2] == -90,
		'H: yaw restored at window expiry')
	check(T.zoomValue == 15, 'H: 재투척 창 만료 시 수동 줌 유지')
	check(not M.GetState().cameraApplied, 'H: camera session cleared after expiry restore')
	check(logHas(T, 'loot-take') and logHas(T, 'loot-opened'), 'H: loot events logged')

	local T2 = loadMod({ isFishingLoot = false })
	startFishing(T2)
	T2.fireEvent('UNIT_SPELLCAST_CHANNEL_STOP', 'player', 77, 131474, false)
	T2.fireEvent('LOOT_OPENED', false)
	check(#T2.looted == 0 and T2.closeLoot == 0, 'H: IsFishingLoot=false -> loot untouched')
	check(logHas(T2, 'loot-ignore'), 'H: non-fishing loot logged')

	-- Dormant (session ended at stop, or never started): confirmed
	-- fishing loot is still taken; non-fishing loot is not (T2 above).
	local T3, M3 = loadMod()
	check(not M3.GetState().session, 'H: dormant precondition')
	T3.fireEvent('LOOT_OPENED', false)
	check(#T3.looted == 2 and logHas(T3, 'loot-take'),
		'H: dormant fishing loot still taken (IsFishingLoot gate only)')
end

--------------------------------------------------------------------------
-- I: window opens at normal channel-stop; loot dedupes it; one physical
--    press casts (cast-press + consumed), lease re-acquired
--------------------------------------------------------------------------
do
	local T, M = loadMod({ clickStartsChannel = true })
	startFishing(T)
	T.fireEvent('UNIT_SPELLCAST_CHANNEL_STOP', 'player', 77, 131474, false)
	check(not M.GetState().session, 'I: dormant after stop')
	check(M.GetState().castWindowOpen
		and T.frames.ConsolePortFishAssistOwner.attrs.fisharmed == '1',
		'I: recast window already open at channel-stop (before loot)')
	check(bindingTo(T, 'ConsolePortFishAssistCast'),
		'I: PAD3 bound to cast from stop onward (no loot race)')
	T.fireEvent('LOOT_OPENED', false)
	T.channel = nil -- first channel has ended; only a new cast may revive it
	T.fireEvent('LOOT_CLOSED')
	check(T.apiCallCount == 0 and T.castClickCount == 0,
		'I: NO automatic cast attempts (press-to-cast only)')
	check(logHas(T, 'reason=already-open'),
		'I: LOOT_CLOSED dedupes against stop-opened window')
	pressCast(T, 131476)
	check(T.macroExecOk == true and T.lastMacro == '/cast Fishing',
		'I: press executed macro button (type=macro /cast) — spell buttons fail this')
	check(logHas(T, 'cast-press'), 'I: physical press reached cast button (cast-press)')
	check(logHas(T, 'cast-bind-consumed'), 'I: press consumed by channel-start')
	check(T.frames.ConsolePortFishAssistOwner.attrs.fisharmed == '0'
		and not M.GetState().castWindowOpen, 'I: window closed on consumed press')
	local st = M.GetState()
	check(st.session and st.channeling, 'I: new session reopened after press-cast')
	check(st.soundLease and st.soundLease.Sound_SFXVolume.o == '0.4',
		'I: lease re-acquired at new channel-start with restored backups')
	check(T.cvars.Sound_SFXVolume == '1', 'I: lease applied again in new session')
	T.fireEvent('UNIT_SPELLCAST_CHANNEL_START', 'player', 78, 131476)
	check(logHas(T, 'channel-start-dup'), 'I: real CHANNEL_START deduped after press')
end

--------------------------------------------------------------------------
-- J: recast window (opened at stop) expires after 10s -> released,
--    dormant; a later manual cast reopens the session normally
--------------------------------------------------------------------------
do
	local T, M = loadMod({ clickStartsChannel = false })
	startFishing(T)
	T.fireEvent('UNIT_SPELLCAST_CHANNEL_STOP', 'player', 77, 131474, false)
	check(M.GetState().castWindowOpen, 'J: window open at stop')
	T.fireEvent('LOOT_CLOSED') -- dedupe: already open
	local clearsBefore = T.clearBindings
	T.now = T.now + 61 -- past RECENT_WINDOW (60s)
	T.runTimers()
	check(T.frames.ConsolePortFishAssistOwner.attrs.fisharmed == '0'
		and not M.GetState().castWindowOpen, 'J: window expired -> fisharmed=0')
	check(logHas(T, 'cast-bind-release') and logHas(T, 'reason=window-timeout'),
		'J: cast-bind-release reason=window-timeout logged')
	check(T.clearBindings > clearsBefore, 'J: bindings cleared at expiry')
	check(not M.GetState().session and M.GetState().routing == 'default',
		'J: dormant + default routing after expiry')
	check(T.apiCallCount == 0 and T.castClickCount == 0,
		'J: zero automatic attempts across the whole cycle')
	T.channel = { name = 'Fishing', spellID = 131476 }
	T.fireEvent('UNIT_SPELLCAST_CHANNEL_START', 'player', 79, 131476)
	check(M.GetState().channeling and M.GetState().session
		and M.GetState().routing == 'reel',
		'J: manual cast after expiry reopens session + reel')
	check(logHas(T, 'channel-start'), 'J: manual channel-start logged')
end

--------------------------------------------------------------------------
-- K: combat lockdown gating (no binding/camera/sound changes attempted),
--    then REGEN_ENABLED applies the deferred work
--------------------------------------------------------------------------
do
	local T, M = loadMod()
	T.combat = true
	T.softGUID = goGUID(9999, 'base')
	startFishing(T)
	check(#T.setCVarCalls == 0, 'K: no sound changes attempted in combat')
	check(#T.bindingClicks == 0, 'K: no binding changes attempted in combat')
	check(M.GetState().channeling, 'K: channel still detected in combat')
	T.softGUID = goGUID(35591, 'cbob')
	T.fireEvent('PLAYER_SOFT_INTERACT_CHANGED', 'softinteract', T.softGUID)
	check(M.GetState().bobberGUID == goGUID(35591, 'cbob'), 'K: bobber locks in combat')
	check(#T.flips == 0 and #T.zoomIn == 0, 'K: no camera changes attempted in combat')
	T.combat = false
	T.fireEvent('PLAYER_REGEN_ENABLED')
	check(T.cvars.Sound_SFXVolume == '1', 'K: sound applied on REGEN_ENABLED')
	check(M.GetState().routing == 'reel' and #T.bindingClicks == 0,
		'K: reel is secure-snippet owned on REGEN_ENABLED (no Lua button override)')
	T.tick()
	check(#T.flips == 1 and T.zoomValue == 10, 'K: 전투 종료 시 밀린 회전만 적용')

	-- Window opened at stop (out of combat) survives a combat loot-closed
	-- (dedupe); a stop IN combat defers armed/bind until regen.
	local T2, M2 = loadMod({ clickStartsChannel = true })
	startFishing(T2)
	T2.fireEvent('UNIT_SPELLCAST_CHANNEL_STOP', 'player', 77, 131474, false)
	check(M2.GetState().castWindowOpen
		and T2.frames.ConsolePortFishAssistOwner.attrs.fisharmed == '1'
		and bindingTo(T2, 'ConsolePortFishAssistCast'),
		'K: window armed+bound at stop (pre-combat)')
	T2.fireEvent('LOOT_OPENED', false)
	T2.combat = true
	T2.fireEvent('LOOT_CLOSED')
	check((T2.clicks.ConsolePortFishAssistCast or 0) == 0 and T2.apiCallCount == 0,
		'K: no cast attempt (API or click) in combat')
	check(logHas(T2, 'reason=combat') and M2.GetState().castWindowOpen,
		'K: combat loot-closed refused while in combat (skip reason=combat)')
	T2.combat = false
	T2.fireEvent('PLAYER_REGEN_ENABLED')
	check(T2.apiCallCount == 0 and T2.castClickCount == 0,
		'K: still zero automatic attempts after regen (press-only)')
	check(T2.frames.ConsolePortFishAssistOwner.attrs.fisharmed == '1'
		and M2.GetState().castWindowOpen and not M2.GetState().session,
		'K: window still armed+pending press after regen while dormant')

	local T3, M3 = loadMod()
	startFishing(T3)
	T3.combat = true
	T3.fireEvent('UNIT_SPELLCAST_CHANNEL_STOP', 'player', 77, 131474, false)
	check(not M3.GetState().castWindowOpen
		and T3.frames.ConsolePortFishAssistOwner.attrs.fisharmed == '0'
		and not bindingTo(T3, 'ConsolePortFishAssistCast'),
		'K: stop in combat does NOT open window (0.13.10 combat refusal)')
	T3.combat = false
	T3.fireEvent('PLAYER_REGEN_ENABLED')
	check(T3.frames.ConsolePortFishAssistOwner.attrs.fisharmed == '0'
		and not M3.GetState().castWindowOpen,
		'K: no deferred window appears on regen after combat refusal')
end

--------------------------------------------------------------------------
-- L: session == channeling lifetime (v0.1.5): normal stop ends the
--    session immediately (no watchdog, nothing armed between casts);
--    a pending recast after stop may reopen it; interrupted likewise.
--------------------------------------------------------------------------
do
	local T, M = loadMod()
	startFishing(T)
	T.softGUID = goGUID(35591, 'tout')
	T.fireEvent('PLAYER_SOFT_INTERACT_CHANGED', 'softinteract', T.softGUID)
	T.fireEvent('UNIT_SPELLCAST_CHANNEL_STOP', 'player', 77, 131474, false)
	check(not M.GetState().session and not M.GetState().channeling,
		'L: normal stop ends session immediately (no timers needed)')
	check(T.cvars.Sound_SFXVolume == '0.4',
		'L: sound lease restored at stop')
	check(logHas(T, 'session-end') and logHas(T, 'reason=channel-stop-normal'),
		'L: session-end(reason=channel-stop-normal) logged')
	check(not logHas(T, 'loot-window-timeout'), 'L: no watchdog machinery any more')
	T.now = T.now + 30
	T.runTimers()
	check(not M.GetState().session, 'L: still dormant long after stop')

	-- Press-to-recast window opens AT stop: one press reopens the session.
	local T2, M2 = loadMod({ clickStartsChannel = true })
	startFishing(T2)
	T2.fireEvent('UNIT_SPELLCAST_CHANNEL_STOP', 'player', 77, 131474, false)
	T2.channel = nil
	check(M2.GetState().castWindowOpen and not M2.GetState().session,
		'L: cast window already open at stop while dormant')
	pressCast(T2, 131476)
	check(M2.GetState().session and M2.GetState().channeling,
		'L: window press casts and reopens session')

	-- Interrupted stop: immediate dormant + restores (camera applied here).
	local T3, M3 = loadMod()
	local pre3 = T3.zoomValue
	startFishing(T3)
	T3.softGUID = goGUID(35591, 'intr')
	T3.fireEvent('PLAYER_SOFT_INTERACT_CHANGED', 'softinteract', T3.softGUID)
	check(T3.zoomValue == pre3 and #T3.flips == 1, 'L: 채널 중 회전만 적용')
	T3.zoomValue = 7
	T3.fireEvent('UNIT_SPELLCAST_CHANNEL_STOP', 'player', 77, 131474, true)
	T3.tick()
	check(not M3.GetState().session and T3.zoomValue == 7 and T3.flips[2] == -90
		and T3.cvars.Sound_SFXVolume == '0.4',
		'L: 중단 시 수동 줌을 건드리지 않고 회전과 소리만 복원')
	check(logHas(T3, 'reason=channel-stop-interrupted'),
		'L: session-end reason=channel-stop-interrupted logged')
end

--------------------------------------------------------------------------
-- M: slash commands (status contents, toggles, recast/camera off, usage)
--------------------------------------------------------------------------
do
	local T, M = loadMod()
	startFishing(T)
	T.softGUID = goGUID(35591, 'slash')
	T.fireEvent('PLAYER_SOFT_INTERACT_CHANGED', 'softinteract', T.softGUID)
	T.fireSlash('')
	local txt = T.printsText()
	check(txt:find('ConsolePort_FishAssist', 1, true) ~= nil, 'M: status header')
	check(txt:find('channeling=true', 1, true) ~= nil, 'M: status channeling')
	check(txt:find('bobberEntry=35591', 1, true) ~= nil, 'M: status bobber entry')
	check(txt:find('bobber-lock', 1, true) ~= nil, 'M: status shows recent log events')

	T.fireEvent('UNIT_SPELLCAST_CHANNEL_STOP', 'player', 77, 131474, false)
	T.fireEvent('LOOT_OPENED', false)
	T.fireSlash('recast off')
	T.fireEvent('LOOT_CLOSED')
	check((T.clicks.ConsolePortFishAssistCast or 0) == 0 and T.apiCallCount == 0,
		'M: recast off -> no cast attempt (API or click) on LOOT_CLOSED')
	check(not M.GetState().castWindowOpen
		and T.frames.ConsolePortFishAssistOwner.attrs.fisharmed == '0',
		'M: recast off -> window does not open, fisharmed stays 0')

	T.fireSlash('camera off')
	local flipsBefore = #T.flips
	T.fireEvent('UNIT_SPELLCAST_CHANNEL_START', 'player', 80, 131474)
	T.softGUID = goGUID(35591, 'camoff')
	T.fireEvent('PLAYER_SOFT_INTERACT_CHANGED', 'softinteract', T.softGUID)
	check(#T.flips == flipsBefore, 'M: camera off -> no flips on bobber lock')

	T.fireSlash('bogus')
	check(T.printsText():find('Usage: /cpfish', 1, true) ~= nil, 'M: unknown arg prints usage')

	-- Toggle off ends the session and restores leases.
	local T2, M2 = loadMod()
	startFishing(T2)
	T2.softGUID = goGUID(35591, 'toff')
	T2.fireEvent('PLAYER_SOFT_INTERACT_CHANGED', 'softinteract', T2.softGUID)
	T2.fireSlash('off')
	check(not M2.GetState().session, 'M: /cpfish off ends session')
	check(T2.cvars.Sound_SFXVolume == '0.4', 'M: /cpfish off restores sound')
	check(M2.GetDB().enabled == false, 'M: /cpfish off persists enabled=false')
	check(#T2.flips == 2, 'M: /cpfish off restores camera yaw')
	T2.fireSlash('on')
	check(M2.GetDB().enabled == true, 'M: /cpfish on re-enables')
end

--------------------------------------------------------------------------
-- N: camera failure resilience (hook error contained, session survives)
--------------------------------------------------------------------------
do
	local T, M = loadMod({ flipThrow = true })
	startFishing(T)
	T.softGUID = goGUID(35591, 'boom')
	local ok = pcall(function()
		T.fireEvent('PLAYER_SOFT_INTERACT_CHANGED', 'softinteract', T.softGUID)
	end)
	check(ok, 'N: FlipCameraYaw error does not escape the event handler')
	check(logHas(T, 'camera-error'), 'N: camera error logged')
	check(M.GetState().session and M.GetState().channeling, 'N: session survives camera error')
	check(#T.zoomIn == 0 and #T.zoomOut == 0 and not M.GetState().cameraApplied, 'N: 회전 실패 시 줌 대체 없음')
end

--------------------------------------------------------------------------
-- O: diagnostic log bound (last 120) + DB seed adoption
--------------------------------------------------------------------------
do
	local T, M = loadMod()
	for i = 1, 130 do
		if i % 2 == 0 then T.fireSlash('sound off') else T.fireSlash('sound on') end
	end
	check(#M.GetLog() <= 120, 'O: log bounded at 120 events')
	check(#M.GetLog() == 120, 'O: log keeps the most recent 120')

	local seed = { enabled = true, sound = false, camera = false, recast = true, log = {} }
	local T2, M2 = loadMod({ dbSeed = seed })
	check(M2.GetDB().sound == false and M2.GetDB().camera == false,
		'O: SavedVariables seed adopted on ADDON_LOADED')
	check(G.ConsolePort_FishAssistDB == seed, 'O: SV global restored to adopted table')
	startFishing(T2)
	check(#T2.setCVarCalls == 0, 'O: seeded sound=off -> no sound lease at channel start')
end

--------------------------------------------------------------------------
-- P: v1.1 regressions — real ID 131476, dynamic ID learning by name, native
--    INTERACTTARGET snippet, Lua never overrides PAD3 to a button for reel
--------------------------------------------------------------------------
do
	-- (a) Real Retail ID 131476 starts a session (live failure: silently ignored).
	local T, M = loadMod()
	startFishing(T, 131476)
	check(M.GetState().channeling and M.GetState().session, 'P-a: spellID 131476 starts session')
	check(T.cvars.Sound_SFXVolume == '1' and M.GetState().soundActive,
		'P-a: sound lease applied for 131476')

	-- (b1) Unknown ID learned via UnitChannelInfo fishing name (999001 has
	--      no spell-info name in the stub table).
	local T2, M2 = loadMod()
	T2.channel = { name = 'Fishing', spellID = 999001 }
	T2.fireEvent('UNIT_SPELLCAST_CHANNEL_START', 'player', 77, 999001)
	check(M2.GetState().channeling and M2.GetState().session,
		'P-b1: unknown ID starts session via channel-info name')
	check(logHas(T2, 'detect-learn') and logHas(T2, 'spellID=999001'),
		'P-b1: detect-learn logged for 999001')
	check((M2.GetDB().learnedIDs or {})[999001] == true and M2.IsFishingSpellID(999001),
		'P-b1: 999001 persisted in learnedIDs + recognized afterwards')

	-- (b2) Unknown ID learned via spell-info name for the event ID (no
	--      UnitChannelInfo at all: 999002 = 'Fishing' in SPELL_NAMES only).
	local T3, M3 = loadMod()
	T3.channel = nil
	T3.fireEvent('UNIT_SPELLCAST_CHANNEL_START', 'player', 77, 999002)
	check(M3.GetState().channeling and M3.GetState().session,
		'P-b2: unknown ID starts session via spell-info name')
	check(logHas(T3, 'detect-learn') and logHas(T3, 'spellID=999002')
		and logHas(T3, 'event-spellinfo-name'), 'P-b2: detect-learn (spellinfo) logged')

	-- (b3) SV-persisted learned ID recognized with no name source at all.
	local T4, M4 = loadMod({ dbSeed = { learnedIDs = { [999003] = true } } })
	T4.channel = nil
	T4.fireEvent('UNIT_SPELLCAST_CHANNEL_START', 'player', 77, 999003)
	check(M4.GetState().channeling and M4.GetState().session,
		'P-b3: persisted learned ID 999003 starts session')
	check((M4.GetDB().learnedIDs or {})[999003] == true, 'P-b3: learnedIDs survives adoption')

	-- (c) A non-fishing unknown channel is still ignored and NOT learned.
	local T5, M5 = loadMod()
	T5.channel = { name = 'Cooking', spellID = 888001 }
	T5.fireEvent('UNIT_SPELLCAST_CHANNEL_START', 'player', 77, 888001)
	check(not M5.GetState().channeling, 'P-c: non-fishing unknown ID ignored')
	check(logHas(T5, 'channel-start-ignore'), 'P-c: ignore logged')
	check(not M5.IsFishingSpellID(888001) and (M5.GetDB().learnedIDs or {})[888001] == nil,
		'P-c: 888001 not learned')

	-- (d)+(e) Snippet binds native INTERACTTARGET; Lua makes no reel override.
	local T6, M6 = loadMod()
	local onstate = T6.frames.ConsolePortFishAssistOwner.attrs['_onstate-fishstate'] or ''
	check(onstate:find("SetBinding(true, key, 'INTERACTTARGET')", 1, true) ~= nil,
		'P-d: snippet reel = SetBinding INTERACTTARGET')
	check(onstate:find("GetAttribute('fisharmed') == '1'", 1, true) ~= nil
		and onstate:find("SetBindingClick(true, key, 'ConsolePortFishAssistCast', 'LeftButton')", 1, true) ~= nil,
		'P-d: snippet idle+fisharmed binds cast (window only)')
	startFishing(T6, 131476)
	check(#T6.bindingClicks == 0 and not bindingTo(T6, 'ConsolePortFishAssistInteract'),
		'P-e: refreshRouting reel makes zero Lua button overrides')
	check(M6.GetState().routing == 'reel' and logHas(T6, 'owner=secure-snippet'),
		'P-e: reel state logged as secure-snippet owned')
	check(T6.frames.ConsolePortFishAssistInteract == nil, 'P-e: interact button frame removed')
end

--------------------------------------------------------------------------
-- Q: recast window — press-to-cast at LOOT_CLOSED, expiry, double-closed
--    dedupe, LOOT_CLOSED-without-OPENED chain, unreadable coordinates
--------------------------------------------------------------------------
do
	-- (a) Window opens at stop; one physical press casts and is consumed.
	local T, M = loadMod({ clickStartsChannel = true })
	startFishing(T, 131476)
	T.fireEvent('UNIT_SPELLCAST_CHANNEL_STOP', 'player', 77, 131476, false)
	T.channel = nil
	check(M.GetState().castWindowOpen
		and T.frames.ConsolePortFishAssistOwner.attrs.fisharmed == '1'
		and bindingTo(T, 'ConsolePortFishAssistCast'),
		'Q-a: window open + PAD3 bound to cast right at stop')
	check(T.apiCallCount == 0 and T.castClickCount == 0,
		'Q-a: no automatic attempts at stop (window only)')
	pressCast(T, 131476)
	check(T.macroExecOk == true, 'Q-a: macro button executed on press')
	check(logHas(T, 'cast-press') and logHas(T, 'cast-bind-consumed'),
		'Q-a: press reached button and was consumed')
	check(M.GetState().channeling and M.GetState().session
		and not M.GetState().castWindowOpen, 'Q-a: channeling, window closed')
	check(T.apiCallCount == 0, 'Q-a: direct API never called')

	-- (b) Window expiry -> dormant; manual cast reopens normally.
	local T2, M2 = loadMod({ clickStartsChannel = false })
	startFishing(T2, 131476)
	T2.fireEvent('UNIT_SPELLCAST_CHANNEL_STOP', 'player', 77, 131476, false)
	check(not M2.GetState().session and M2.GetState().castWindowOpen,
		'Q-b: dormant session with window open at stop')
	T2.channel = nil
	T2.now = T2.now + 61
	T2.runTimers()
	check(logHas(T2, 'cast-bind-release') and logHas(T2, 'reason=window-timeout'),
		'Q-b: window-timeout release logged')
	check(T2.frames.ConsolePortFishAssistOwner.attrs.fisharmed == '0'
		and not M2.GetState().castWindowOpen and not M2.GetState().session,
		'Q-b: expired + dormant (PAD3 default again)')
	check(T2.apiCallCount == 0 and T2.castClickCount == 0,
		'Q-b: zero automatic attempts across expiry')
	T2.channel = { name = 'Fishing', spellID = 131476 }
	T2.fireEvent('UNIT_SPELLCAST_CHANNEL_START', 'player', 90, 131476)
	check(M2.GetState().channeling and M2.GetState().session
		and M2.GetState().routing == 'reel',
		'Q-b: manual cast reopens session + reel')

	-- (c) Double LOOT_CLOSED (client can emit it twice) -> window opens once.
	local T3, M3 = loadMod({ clickStartsChannel = true })
	startFishing(T3, 131476)
	T3.fireEvent('UNIT_SPELLCAST_CHANNEL_STOP', 'player', 77, 131476, false)
	T3.channel = nil
	T3.fireEvent('LOOT_OPENED', false)
	T3.fireEvent('LOOT_CLOSED')
	T3.fireEvent('LOOT_CLOSED')
	check(T3.apiCallCount == 0 and T3.castClickCount == 0,
		'Q-c: double LOOT_CLOSED makes no automatic attempts')
	check(logHas(T3, 'reason=already-open'),
		'Q-c: second LOOT_CLOSED deduped (already-open)')
	local opens3 = 0
	for _, e in ipairs(M3.GetLog()) do
		if e.msg and e.msg:find('cast-window-open reason=', 1, true) then opens3 = opens3 + 1 end
	end
	check(opens3 == 1, 'Q-c: cast window opened exactly once')
	pressCast(T3, 131476)
	check(logHas(T3, 'cast-bind-consumed') and M3.GetState().channeling,
		'Q-c: single window press casts')

	-- (d) LOOT_CLOSED with no preceding LOOT_OPENED: branch logged, window
	--     already open from stop (post-fishing-stop context); no slot taking
	--     happens without fishing-loot confirmation.
	local T4, M4 = loadMod({ clickStartsChannel = true })
	startFishing(T4, 131476)
	T4.fireEvent('UNIT_SPELLCAST_CHANNEL_STOP', 'player', 77, 131476, false)
	T4.channel = nil
	check(not logHas(T4, 'loot-opened'), 'Q-d: precondition - no loot-opened logged')
	check(logHas(T4, 'ctx=post-fishing-stop'), 'Q-d: window ctx post-fishing-stop logged')
	T4.fireEvent('LOOT_CLOSED')
	check(logHas(T4, 'branch=without-opened'), 'Q-d: without-opened branch logged')
	check(M4.GetState().castWindowOpen, 'Q-d: window open without LOOT_OPENED')
	check(not logHas(T4, 'loot-take'), 'Q-d: no slot taking without fishing-loot confirmation')
	pressCast(T4, 131476)
	check(logHas(T4, 'cast-bind-consumed') and M4.GetState().channeling,
		'Q-d: press-to-cast works via LOOT_CLOSED-only chain')


	-- (e) 실클라이언트에서 softinteract 좌표가 비어도 찌 감지와 전리품은 계속 처리한다.
	local T5, M5 = loadMod()
	T5.positions.softinteract = nil
	startFishing(T5, 131476)
	T5.softGUID = goGUID(35591, 'camfb')
	T5.fireEvent('PLAYER_SOFT_INTERACT_CHANGED', 'softinteract', T5.softGUID)
	check(M5.GetState().bobberGUID == T5.softGUID, 'Q-e: 좌표를 몰라도 찌 감지')
	T5.tick()
	check(#T5.flips == 0 and not M5.GetState().cameraApplied, 'Q-e: 좌표가 없으면 회전하지 않음')
	check(logHas(T5, 'camera-skip') and logHas(T5, 'softinteract=(nil'), 'Q-e: 좌표 누락 기록')
	T5.zoomValue = 14
	T5.fireEvent('UNIT_SPELLCAST_CHANNEL_STOP', 'player', 77, 131476, false)
	T5.fireEvent('LOOT_OPENED', false)
	check(M5.GetState().castWindowOpen and #T5.looted == 2, 'Q-e: 일반 재투척과 전리품 유지')
	T5.now = T5.now + 61
	T5.runTimers()
	T5.tick()
	check(T5.zoomValue == 14 and #T5.zoomIn == 0 and #T5.zoomOut == 0, 'Q-e: 대체 확대 및 복원 없음')
	check(not logHas(T5, 'camera-restore'), 'Q-e: 적용하지 않은 회전은 복원하지 않음')
end

--------------------------------------------------------------------------
-- R: v0.1.7 — snippet state table executed for real (reel/lockdown/
--    idle+armed/idle+unarmed), fisharmed window lifecycle, driverless
--    window bind (Lua bind in both modes; snippet covers transitions)
--------------------------------------------------------------------------
do
	-- Simulated state table: run the actual _onstate source against a fake
	-- owner recording SetBinding/SetBindingClick/ClearBindings per state.
	local function runSnippet(src, st, armed)
		local calls = {}
		local fake = { attrs = { fishkey = 'PAD3', fisharmed = armed } }
		function fake:GetAttribute(k) return self.attrs[k] end
		function fake:SetAttribute(k, v) self.attrs[k] = v end
		function fake:SetBinding(prio, key, cmd) calls[#calls + 1] = 'binding:' .. tostring(cmd) end
		function fake:SetBindingClick(prio, key, btn, mouse)
			calls[#calls + 1] = 'click:' .. tostring(btn) .. ':' .. tostring(mouse)
		end
		function fake:ClearBindings() calls[#calls + 1] = 'clear' end
		local fn, err = loadchunk('local self, newstate = ...\n' .. src)
		if not fn then error('snippet compile: ' .. tostring(err)) end
		fn(fake, st)
		if st == 'lockdown' then
			check(fake.attrs.fisharmed == '0', 'R-state: lockdown disarms before return to idle')
		end
		return calls
	end
	local T0 = loadMod()
	local src = T0.frames.ConsolePortFishAssistOwner.attrs['_onstate-fishstate']
	local function expect(st, armed, want, label)
		local calls = runSnippet(src, st, armed)
		check(#calls == 1 and calls[1] == want, 'R-state: ' .. label)
	end
	expect('reel', '0', 'binding:INTERACTTARGET', 'reel+unarmed -> INTERACTTARGET')
	expect('reel', '1', 'binding:INTERACTTARGET', 'reel+armed -> INTERACTTARGET (reel wins)')
	expect('lockdown', '1', 'clear', 'lockdown+armed -> cleared')
	expect('lockdown', '0', 'clear', 'lockdown+unarmed -> cleared')
	expect('idle', '1', 'click:ConsolePortFishAssistCast:LeftButton',
		'idle+armed -> cast click binding (window)')
	expect('idle', '0', 'clear', 'idle+unarmed -> cleared')

	-- Lifecycle: fisharmed='0' for the whole channel; normal stop ends the
	-- session dormant AND opens the recast window in the same beat.
	local T, M = loadMod()
	local owner = T.frames.ConsolePortFishAssistOwner
	check(owner.attrs.fisharmed == '0', 'R: fisharmed defaults 0 at creation')
	startFishing(T, 131476)
	check(owner.attrs.fisharmed == '0' and M.GetState().session
		and M.GetState().channeling, 'R: channeling session, fisharmed still 0')
	T.fireEvent('UNIT_SPELLCAST_CHANNEL_STOP', 'player', 77, 131476, false)
	check(not M.GetState().session and M.GetState().routing == 'window'
		and owner.attrs.fisharmed == '1' and M.GetState().castWindowOpen,
		'R: normal stop -> dormant session + window open (fisharmed=1)')
	check(T.cvars.Sound_SFXVolume == '0.4', 'R: sound restored at stop')
	check(logHas(T, 'session-end') and logHas(T, 'reason=channel-stop-normal'),
		'R: session-end reason=channel-stop-normal logged')
	check(logHas(T, 'cast-window-open'), 'R: window-open logged at stop')
	-- Window open from stop, then combat lockdown FULLY closes it (0.13.10;
	-- was a suspend in 0.13.3 which let casts bleed into post-combat X).
	local T2, M2 = loadMod()
	local owner2 = T2.frames.ConsolePortFishAssistOwner
	startFishing(T2, 131476)
	T2.fireEvent('UNIT_SPELLCAST_CHANNEL_STOP', 'player', 77, 131476, false)
	check(owner2.attrs.fisharmed == '1', 'R2: window armed after stop')
	T2.combat = true
	T2.fireEvent('PLAYER_REGEN_DISABLED')
	check(not M2.GetState().castWindowOpen
		and logHas(T2, 'reason=combat-lockdown'),
		'R2: combat lockdown fully closes window (release logged)')
	check(owner2.attrs.fisharmed == '1' and M2.GetState().pendingArmClear == true,
		'R2: attr clear pending in combat (still 1, pendingArmClear set)')
	T2.combat = false
	local clearsR2 = T2.clearBindings
	T2.fireEvent('PLAYER_REGEN_ENABLED')
	check(owner2.attrs.fisharmed == '0' and M2.GetState().routing == 'default'
		and T2.clearBindings > clearsR2,
		'R2: regen retries clear, routing default (no rebind ever after combat-close)')
	check(not M2.GetState().session, 'R2: dormant after regen')

	-- Channel starts in combat: detected normally, fisharmed untouched.
	local T3, M3 = loadMod()
	T3.combat = true
	startFishing(T3, 131476)
	check(M3.GetState().channeling
		and T3.frames.ConsolePortFishAssistOwner.attrs.fisharmed == '0',
		'R3: combat channel-start detected, fisharmed stays 0')
	T3.combat = false
	T3.fireEvent('PLAYER_REGEN_ENABLED')
	check(M3.GetState().routing == 'reel' and T3.cvars.Sound_SFXVolume == '1',
		'R3: reel + sound applied on regen')

	-- Driverless mode (no RegisterStateDriver): Lua binds reel
	-- INTERACTTARGET and the window cast click; NO other overrides.
	local T4, M4 = loadMod({ noStateDriver = true })
	check(#T4.stateDrivers == 0 and logHas(T4, 'driver-skip'),
		'R4: no driver registered in driverless mode')
	startFishing(T4, 131476)
	check(#T4.overrideBindings >= 1
		and T4.overrideBindings[#T4.overrideBindings].command == 'INTERACTTARGET'
		and T4.overrideBindings[#T4.overrideBindings].key == 'PAD3',
		'R4: driverless reel hedge binds INTERACTTARGET via Lua')
	local clears4 = T4.clearBindings
	T4.fireEvent('UNIT_SPELLCAST_CHANNEL_STOP', 'player', 77, 131476, false)
	check(not M4.GetState().session and T4.clearBindings > clears4,
		'R4: stop ends session + clears driverless hedge override')
	check(bindingTo(T4, 'ConsolePortFishAssistCast')
		and T4.frames.ConsolePortFishAssistOwner.attrs.fisharmed == '1',
		'R4: driverless window (opened at stop) binds cast via Lua')
	T4.now = T4.now + 61
	T4.runTimers()
	check(logHas(T4, 'reason=window-timeout')
		and T4.frames.ConsolePortFishAssistOwner.attrs.fisharmed == '0',
		'R4: driverless window expires and releases')
	T4.channel = { name = 'Fishing', spellID = 131476 }
	T4.fireEvent('UNIT_SPELLCAST_CHANNEL_START', 'player', 92, 131476)
	check(M4.GetState().channeling
		and T4.overrideBindings[#T4.overrideBindings].command == 'INTERACTTARGET',
		'R4: manual cast reopens session + driverless reel hedge')
	check(T4.apiCallCount == 0, 'R4: driverless mode made zero direct-API attempts')
end

--------------------------------------------------------------------------
-- S: v0.1.6 — no-press recast machinery is GONE (proven dead in 12.1.7:
--    direct API and programmatic clicks silently blocked live). Source
--    absence asserted; a full cycle makes zero API/click attempts.
--------------------------------------------------------------------------
do
	check(SOURCE:find('CastSpellByID', 1, true) == nil,
		'S-f: addon source contains no direct cast API call')
	check(SOURCE:find('tryRecast', 1, true) == nil,
		'S-f: addon source contains no recast attempt function')
	check(SOURCE:find('recast-api', 1, true) == nil
		and SOURCE:find('recast-click', 1, true) == nil,
		'S-f: addon source contains no recast attempt logging')
	local T, M = loadMod({ apiStartsChannel = true, clickStartsChannel = true })
	startFishing(T, 131476)
	T.fireEvent('UNIT_SPELLCAST_CHANNEL_STOP', 'player', 77, 131476, false)
	T.channel = nil
	T.fireEvent('LOOT_OPENED', false)
	T.fireEvent('LOOT_CLOSED')
	T.now = T.now + 2
	T.runTimers() -- any lingering timers must not produce attempts
	check(T.apiCallCount == 0 and T.castClickCount == 0,
		'S-f: full loot cycle made zero API/click attempts')
	check(not logHas(T, 'recast-api') and not logHas(T, 'recast-click'),
		'S-f: no attempt events in the cycle log')
	check(M.GetState().castWindowOpen,
		'S-f: window is the only recast mechanism (awaiting press)')
	pressCast(T, 131476)
	check(T.castClickCount == 1 and T.apiCallCount == 0,
		'S-f: the physical press clicks the button exactly once, no API')
	check(logHas(T, 'cast-bind-consumed') and M.GetState().channeling,
		'S-f: press cast consumed -> channeling')
end

--------------------------------------------------------------------------
-- T: 줌 API가 있든 없든, 이전 설정이 남아 있어도 거리 제어는 사용자 몫이다.
--------------------------------------------------------------------------
for _, noGetter in ipairs({ false, true }) do
	for _, mode in ipairs({ 'expiry', 'interrupt', 'off', 'camera-off', 'combat', 'recast', 'void' }) do
		local seed = { zoomSteps = 2, log = {} }
		local T, M = loadMod({ noCameraZoomGetter = noGetter, dbSeed = seed, zoomStart = 12.8 })
		local label = 'T: ' .. mode .. ' noGetter=' .. tostring(noGetter)
		local id = mode == 'void' and 1224771 or 131476
		if noGetter then T.positions.softinteract = nil end
		startFishing(T, id)
		T.softGUID = goGUID(35591, 'manual1')
		T.fireEvent('PLAYER_SOFT_INTERACT_CHANGED', 'softinteract', T.softGUID)
		T.tick()
		check(M.GetState().bobberGUID == T.softGUID and T.zoomValue == 12.8, label .. ' 찌 포착 시 거리 유지')
		check(M.GetState().cameraApplied == (not noGetter), label .. ' 좌표가 있을 때만 수평 회전')
		local manual = mode == 'interrupt' and 0 or 18.5
		T.zoomValue = manual
		if mode == 'off' then
			T.fireSlash('off')
		elseif mode == 'camera-off' then
			T.fireSlash('camera off')
		elseif mode == 'combat' then
			T.combat = true
			T.fireEvent('PLAYER_REGEN_DISABLED')
		end
		local by = (mode == 'interrupt' or mode == 'combat') and 'Player-1-ABC' or nil
		T.channel = nil
		T.fireEvent('UNIT_SPELLCAST_CHANNEL_STOP', 'player', 'Cast-1', id, by, 77)
		T.fireEvent('LOOT_CLOSED')
		if mode == 'combat' then
			T.combat = false
			T.fireEvent('PLAYER_REGEN_ENABLED')
		elseif mode == 'recast' then
			check(M.GetState().castWindowOpen, label .. ' 일반 재투척 창 열림')
			pressCast(T)
			T.softGUID = goGUID(35591, 'manual2')
			T.fireEvent('PLAYER_SOFT_INTERACT_CHANGED', 'softinteract', T.softGUID)
			check(M.GetState().bobberGUID == T.softGUID and T.zoomValue == manual, label .. ' 재투척 후 수동 거리 유지')
			T.fireEvent('UNIT_SPELLCAST_CHANNEL_STOP', 'player', 'Cast-2', id, nil, 78)
		end
		T.now = T.now + 61
		T.runTimers()
		T.tick()
		check(not M.GetState().cameraApplied and not M.GetState().castWindowOpen, label .. ' 회전과 재투척 종료')
		check(T.zoomReads == 0 and #T.zoomIn == 0 and #T.zoomOut == 0 and T.zoomValue == manual,
			label .. ' 자동 확대·축소·거리 조회나 복원 없음')
		check(seed.zoomSteps == 2 and seed.zoomMigrated46 == nil, label .. ' 예전 설정 무시')
	end
end

--------------------------------------------------------------------------
-- U: 재투척 창의 수명과 설정 명령
--------------------------------------------------------------------------
do
	-- (a) Window opens AT channel-stop normal, before any loot event:
	--     an immediate press after looting lands on the cast binding.
	local T, M = loadMod()
	startFishing(T, 131476)
	T.softGUID = goGUID(35591, 'win1')
	T.fireEvent('PLAYER_SOFT_INTERACT_CHANGED', 'softinteract', T.softGUID)
	check(not M.GetState().castWindowOpen
		and T.frames.ConsolePortFishAssistOwner.attrs.fisharmed == '0',
		'U-a: no window during channel (fisharmed=0)')
	T.fireEvent('UNIT_SPELLCAST_CHANNEL_STOP', 'player', 77, 131476, false)
	check(not M.GetState().session and M.GetState().castWindowOpen
		and T.frames.ConsolePortFishAssistOwner.attrs.fisharmed == '1',
		'U-a: window open right at stop while dormant')
	check(bindingTo(T, 'ConsolePortFishAssistCast')
		and M.GetState().routing == 'window',
		'U-a: PAD3 bound to cast while window open')
	check(logHas(T, 'cast-window-open') and logHas(T, 'reason=channel-stop'),
		'U-a: window-open logged at stop')

	-- (b) Window expiry: advance past 10s -> released, PAD3 default again.
	T.now = T.now + 61
	T.runTimers()
	check(not M.GetState().castWindowOpen
		and T.frames.ConsolePortFishAssistOwner.attrs.fisharmed == '0',
		'U-b: window expired -> fisharmed=0')
	check(logHas(T, 'cast-bind-release') and logHas(T, 'reason=window-timeout'),
		'U-b: release reason=window-timeout logged')
	check(not M.GetState().session and M.GetState().routing == 'default',
		'U-b: dormant + default routing after expiry')

	-- (c) 0.13.16: soft-interact to ANOTHER object no longer releases the window.
	local T2, M2 = loadMod()
	startFishing(T2, 131476)
	T2.softGUID = goGUID(35591, 'win2')
	T2.fireEvent('PLAYER_SOFT_INTERACT_CHANGED', 'softinteract', T2.softGUID)
	T2.fireEvent('UNIT_SPELLCAST_CHANNEL_STOP', 'player', 77, 131476, false)
	check(M2.GetState().castWindowOpen, 'U-c: window open before soft-change')
	local other = goGUID(424242, 'npc1')
	T2.softGUID = other
	T2.fireEvent('PLAYER_SOFT_INTERACT_CHANGED', 'softinteract', other)
	check(M2.GetState().castWindowOpen
		and T2.frames.ConsolePortFishAssistOwner.attrs.fisharmed == '1'
		and not logHas(T2, 'cast-bind-release'),
		'U-c: softinteract-other keeps window open (0.13.16)')
	check(not M2.GetState().session, 'U-c: session dormant (unchanged)')

	-- (d) Soft change to SAME bobber GUID or nil does NOT release; press casts.
	local T3, M3 = loadMod()
	startFishing(T3, 131476)
	local bob = goGUID(35591, 'win3')
	T3.softGUID = bob
	T3.fireEvent('PLAYER_SOFT_INTERACT_CHANGED', 'softinteract', bob)
	T3.fireEvent('UNIT_SPELLCAST_CHANNEL_STOP', 'player', 77, 131476, false)
	check(M3.GetState().castWindowOpen, 'U-d: window open at stop')
	T3.fireEvent('PLAYER_SOFT_INTERACT_CHANGED', 'softinteract', bob)
	check(M3.GetState().castWindowOpen, 'U-d: same-GUID soft change keeps window')
	T3.softGUID = nil
	T3.fireEvent('PLAYER_SOFT_INTERACT_CHANGED', 'softinteract')
	check(M3.GetState().castWindowOpen, 'U-d: nil soft change keeps window')
	pressCast(T3, 131476)
	check(T3.macroExecOk == true and logHas(T3, 'cast-press')
		and logHas(T3, 'cast-bind-consumed') and M3.GetState().channeling,
		'U-d: press inside window casts via macro (consumed)')

	-- (e) 삭제된 명령은 설정을 만들지 않고 도움말과 상태에도 노출되지 않는다.
	local T4, M4 = loadMod()
	T4.fireSlash('zoom 7')
	T4.fireSlash('')
	check(M4.GetDB().zoomSteps == nil and not logHas(T4, 'slash-zoom'), 'U-e: 줌 설정 없음')
	check(not T4.printsText():find('zoom', 1, true) and T4.printsText():find('/cpfish camera', 1, true),
		'U-e: 카메라 방향 설정만 안내')
end

--------------------------------------------------------------------------
-- V: 0.13.2 -- FishAssist CP registration removed (panel keeps Smart +
-- BugFix only); settings seed from legacy SV keys present else defaults,
-- slash toggles persist back to own SV.
do
	local seed = { zoomSteps = 7, sound = false, log = {} }
	local T, M = loadMod({ cp = true, dbSeed = seed })
	check(T.cpVars ~= nil and T.cpVars.FishReelVolume ~= nil
		and T.cpVars.FishEnabled == nil and T.cpVars.FishZoomSteps == nil,
		'V-a: exactly one Fish CP var registered (FishReelVolume only; panel cleanup stands)')
	check(T.cpVars.FishReelVolume.head == '스마트' and T.cpVars.FishReelVolume.main == 'Interface',
		'V-a: FishReelVolume registers inside the Smart (스마트) group, no FishAssist group')
	check(T.cpVars.FishAutoArm ~= nil and T.cpVars.FishAutoArm.head == '스마트'
		and T.cpVars.FishAutoArm.main == 'Interface'
		and T.cpVars.FishAutoArm[1].ctor == 'Bool' and T.cpVars.FishAutoArm[1].val == false,
		'V-a: FishAutoArm Bool(false) also inside Smart group (default OFF)')
	check(M.GetDB().sound == false and seed.sound == false, 'V-a: 소리 설정 불러오기')
	T.fireSlash('zoom 6')
	check(seed.zoomSteps == 7, 'V-a: 사용하지 않는 예전 줌 설정을 변경하지 않음')
	T.fireSlash('sound on')
	check(seed.sound == true and M.GetDB().sound == true, 'V-a: 소리 설정 저장')
	T.fireSlash('camera off')
	check(seed.camera == false and M.GetDB().camera == false, 'V-a: 수평 회전 설정 저장')
	local T0, M0 = loadMod({ cp = true })
	check(T0.cpVars ~= nil and T0.cpVars.FishReelVolume ~= nil
		and M0.GetDB().camera == true and M0.GetDB().sound == true and M0.GetDB().zoomSteps == nil,
		'V-a: 신규 설정에는 줌 항목 없음')
	check(M0.GetDB().reelVolume == 2.0, 'V-a: reelVolume defaults to 2.0 cleanup')
end

-- W: reel-boost (0.13.2) -- LOOT_READY/-CLOSED trigger, dedupe, volume paths.
-- NOTE: keep all operations on one loadMod T contiguous (fireSlash/cpWrite
-- act on the most recently loaded module instance via globals).
do
	local function playCount(T) return T.reelPlayCount or 0 end
	local function stopNormal(T)
		T.fireEvent('UNIT_SPELLCAST_CHANNEL_STOP', 'player', 77, 131476, false)
	end
	-- fishing LOOT_READY plays once at default 2.0; duplicate READY same cycle deduped
	local T, M = loadMod({ cp = true })
	startFishing(T, 131476)
	stopNormal(T)
	T.isFishingLoot = true
	T.fireEvent('LOOT_READY')
	check(playCount(T) == 1 and T.reelPlays[1][1] == 3407 and T.reelPlays[1][6] == 2.0,
		'W: fishing LOOT_READY plays reel kit 3407 at vol 2.0 once')
	check(logHas(T, 'reel-boost'), 'W: reel-boost logged')
	T.fireEvent('LOOT_READY')
	check(playCount(T) == 1, 'W: duplicate LOOT_READY same cycle deduped')
	-- panel callback volume is used by next cycle + persisted to SV
	T.cpWrite('FishReelVolume', 2.5)
	check(M.GetDB().reelVolume == 2.5, 'W: panel callback updates reelVolume cache')
	startFishing(T, 131476)
	stopNormal(T)
	T.isFishingLoot = true
	T.fireEvent('LOOT_READY')
	check(playCount(T) == 2 and T.reelPlays[2][6] == 2.5,
		'W: next cycle reel boost uses panel-set volume 2.5')
	-- slash: clamp + persist SV + registry spy; junk rejected
	T.fireSlash('reelvol 3')
	check(M.GetDB().reelVolume == 3 and T.cpStore.FishReelVolume == 3,
		'W: slash reelvol writes cache + SV + registry')
	local lastW = T.cpWrites[#T.cpWrites]
	check(lastW ~= nil and lastW.key == 'FishReelVolume' and lastW.value == 3,
		'W: slash reelvol registry write recorded (spy)')
	T.fireSlash('reelvol 9')
	check(M.GetDB().reelVolume == 3, 'W: reelvol 9 clamps to 3')
	T.fireSlash('reelvol -1')
	check(M.GetDB().reelVolume == 0, 'W: reelvol -1 clamps to 0')
	T.fireSlash('reelvol abc')
	check(M.GetDB().reelVolume == 0 and logHas(T, 'slash-reelvol-invalid'),
		'W: reelvol non-numeric rejected without change')
	-- no READY -> LOOT_CLOSED late fallback once (post-stop context)
	local T2, M2 = loadMod({ cp = true })
	startFishing(T2, 131476)
	stopNormal(T2)
	T2.isFishingLoot = false -- loot already gone at close; stop context carries it
	T2.fireEvent('LOOT_CLOSED')
	check(playCount(T2) == 1 and logHas(T2, 'reel-boost'),
		'W: without-opened LOOT_CLOSED plays late reel boost once (post-stop context)')
	-- non-fishing loot, no fishing context -> never plays
	local T3, M3 = loadMod({ cp = true })
	T3.isFishingLoot = false
	T3.fireEvent('LOOT_READY')
	check(playCount(T3) == 0, 'W: non-fishing LOOT_READY never plays')
	check(logHas(T3, 'reel-boost-skip'), 'W: non-fishing skip logged')
	-- SV seed: reelVolume in legacy SV seeds registry once; saved registry wins
	local seedR = { reelVolume = 2.5, log = {} }
	local T4, M4 = loadMod({ cp = true, dbSeed = seedR })
	check(T4.cpStore.FishReelVolume == 2.5 and M4.GetDB().reelVolume == 2.5,
		'W: legacy SV reelVolume seeds registry once')
	local T5, M5 = loadMod({ cp = true, cpSaved = { FishReelVolume = 1.5 },
		dbSeed = { reelVolume = 2.5, log = {} } })
	check(M5.GetDB().reelVolume == 1.5, 'W: saved registry reelVolume wins over SV seed on reload')
	-- PlaySound absent -> skip logged, no error
	local T6, M6 = loadMod({ cp = true, noSound = true })
	startFishing(T6, 131476)
	stopNormal(T6)
	T6.isFishingLoot = true
	T6.fireEvent('LOOT_READY')
	check(logHas(T6, 'reel-boost-skip'), 'W: missing C_Sound skips cleanly (no error)')
end

-- X: 낚시를 새로 시작하거나 재투척 대기 중 기능을 꺼도 수동 줌은 유지된다.
do
	local T, M = loadMod({ zoomStart = 0 })
	for i, distance in ipairs({ 0, 20 }) do
		T.zoomValue = distance
		startFishing(T, 131476)
		T.softGUID = goGUID(35591, 'session' .. i)
		T.fireEvent('PLAYER_SOFT_INTERACT_CHANGED', 'softinteract', T.softGUID)
		T.fireEvent('UNIT_SPELLCAST_CHANNEL_STOP', 'player', 77, 131476, false)
		check(M.GetState().castWindowOpen and M.GetState().cameraApplied and T.zoomValue == distance,
			'X: 창이 열린 동안 수평 회전만 유지 ' .. i)
		if i == 1 then
			T.now = T.now + 61
			T.runTimers()
		else
			T.fireSlash('off')
		end
		T.tick()
		check(not M.GetState().cameraApplied and #T.flips == i * 2 and T.flips[i * 2] == -90,
			'X: 수평 회전 한 번만 복원 ' .. i)
		check(T.zoomValue == distance and T.zoomReads == 0 and #T.zoomIn == 0 and #T.zoomOut == 0,
			'X: 1인칭과 수동 거리 보존 ' .. i)
	end
end

-- Y: window expiry deadline state machine (0.13.3 Part A) + auto-arm (Part B)
do
	local function stopNormal(T)
		T.fireEvent('UNIT_SPELLCAST_CHANNEL_STOP', 'player', 77, 131476, false)
	end
	local function lockBobber(T, guid)
		T.softGUID = guid
		T.fireEvent('PLAYER_SOFT_INTERACT_CHANGED', 'softinteract', guid)
	end
	-- (a) expiry passes DURING combat; regen retries the deferred clear first,
	--     no resurrection bind afterwards.
	local TA, MA = loadMod({ cp = true })
	startFishing(TA, 131476)
	lockBobber(TA, goGUID(35591, 'wa'))
	stopNormal(TA)
	local deadlineA = MA.GetState().castWindowDeadline
	check(deadlineA ~= nil and TA.frames.ConsolePortFishAssistOwner.attrs.fisharmed == '1',
		'Y-a: window open with stored deadline after stop')
	TA.now = deadlineA - 7 -- t+3ish into the window
	TA.combat = true
	TA.fireEvent('PLAYER_REGEN_DISABLED') -- suspend
	TA.now = deadlineA + 5
	TA.runTimers() -- expiry tick fires in combat -> close attempts clear -> pending
	check(not MA.GetState().castWindowOpen and MA.GetState().pendingArmClear == true,
		'Y-a: in-combat expiry closed window + pendingArmClear set')
	TA.combat = false
	local clearsA = TA.clearBindings
	TA.fireEvent('PLAYER_REGEN_ENABLED')
	check(TA.frames.ConsolePortFishAssistOwner.attrs.fisharmed == '0',
		'Y-a: regen retry cleared fisharmed attr')
	-- bindingTo() is history-based; assert live routing + a fresh clear instead.
	check(not MA.GetState().pendingArmClear
		and MA.GetState().routing == 'default' and TA.clearBindings > clearsA,
		'Y-a: no resurrection bind after regen (routing default, cleared, pending cleared)')
	check(logHas(TA, 'reason=regen-retry'), 'Y-a: regen-retry clear logged')
	-- (a2) regen AFTER deadline without timers having run: deadline gate closes.
	local TA2, MA2 = loadMod({ cp = true })
	startFishing(TA2, 131476)
	lockBobber(TA2, goGUID(35591, 'wa2'))
	stopNormal(TA2)
	local deadlineA2 = MA2.GetState().castWindowDeadline
	TA2.combat = true
	TA2.fireEvent('PLAYER_REGEN_DISABLED')
	TA2.now = deadlineA2 + 5
	TA2.combat = false
	local clearsA2 = TA2.clearBindings
	TA2.fireEvent('PLAYER_REGEN_ENABLED') -- no runTimers: gate must close it
	check(TA2.frames.ConsolePortFishAssistOwner.attrs.fisharmed == '0'
		and not MA2.GetState().castWindowOpen
		and MA2.GetState().routing == 'default' and TA2.clearBindings > clearsA2,
		'Y-a2: regen past deadline closes window instead of rebinding')
	-- (c) duplicate LOOT_CLOSED at t+8 does not move the t+10 deadline.
	local TC, MC = loadMod({ cp = true })
	startFishing(TC, 131476)
	lockBobber(TC, goGUID(35591, 'wc'))
	stopNormal(TC)
	local deadlineC = MC.GetState().castWindowDeadline
	TC.now = deadlineC - 2
	TC.fireEvent('LOOT_CLOSED')
	check(MC.GetState().castWindowDeadline == deadlineC,
		'Y-c: duplicate loot-closed at t+8 keeps original deadline')
	TC.now = deadlineC + 1
	TC.runTimers()
	check(not MC.GetState().castWindowOpen and logHas(TC, 'reason=window-timeout'),
		'Y-c: expires at original deadline (not extended)')
	-- (d) press at deadline-1 is consumed.
	local TD, MD = loadMod({ cp = true })
	startFishing(TD, 131476)
	lockBobber(TD, goGUID(35591, 'wd'))
	stopNormal(TD)
	TD.now = MD.GetState().castWindowDeadline - 1
	pressCast(TD, 131476)
	check(TD.macroExecOk == true and MD.GetState().channeling,
		'Y-d: press at deadline-1 consumed (channeling)')
	-- (e) is covered by (a): pendingArmClear retry success path asserted there.

	-- Auto-arm: spot record/dedupe/cap (recorded on every successful lock).
	local TS, MS = loadMod({ cp = true })
	TS.positions.player = { 100, 200, 0, 1000 }
	startFishing(TS, 131476)
	lockBobber(TS, goGUID(35591, 'sp1'))
	local spots = MS.GetDB().spots
	check(#spots == 1 and spots[1].x == 100 and spots[1].y == 200 and spots[1].mapID == 1000,
		'Y-B: spot recorded at bobber lock (player pos, same-map)')
	stopNormal(TS)
	startFishing(TS, 131476)
	lockBobber(TS, goGUID(35591, 'sp2'))
	check(#MS.GetDB().spots == 1, 'Y-B: same-position lock deduped')
	TS.positions.player = { 103, 204, 0, 1000 }
	stopNormal(TS)
	startFishing(TS, 131476)
	lockBobber(TS, goGUID(35591, 'sp3'))
	check(#MS.GetDB().spots == 1, 'Y-B: within-5yd lock deduped (distSq 25)')
	TS.positions.player = { 130, 200, 0, 1000 }
	stopNormal(TS)
	startFishing(TS, 131476)
	lockBobber(TS, goGUID(35591, 'sp4'))
	check(#MS.GetDB().spots == 2, 'Y-B: far lock records a second spot')
	for i = 5, 27 do
		stopNormal(TS)
		TS.positions.player = { 100 + i * 10, 200, 0, 1000 }
		startFishing(TS, 131476)
		lockBobber(TS, goGUID(35591, 'sp' .. i))
	end
	local capped = MS.GetDB().spots
	check(#capped == 24 and capped[1].x == 130,
		'Y-B: spots capped at 24 FIFO (oldest evicted)')

	-- Auto-arm lifecycle on a fresh module with one recorded spot.
	local TB, MB = loadMod({ cp = true })
	TB.positions.player = { 500, 500, 0, 1000 }
	startFishing(TB, 131476)
	lockBobber(TB, goGUID(35591, 'ab1'))
	stopNormal(TB)
	check(MB.GetState().autoArmed == false, 'Y-B: not armed before enabling')
	TB.fireSlash('autoarm on')
	check(MB.GetDB().autoArm == true and TB.cpStore.FishAutoArm == true,
		'Y-B: slash autoarm on persists SV + registry write-through')
	TB.tick()
	check(MB.GetState().autoArmed == true and logHas(TB, 'autoarm-on'),
		'Y-B: arms within 15yd at spot with pole (OOC)')
	check(TB.cvars.Sound_SFXVolume == '1', 'Y-B: autoarm applies sound lease (pre-arm)')
	-- hysteresis: 18yd keeps, 21yd disarms + restores once
	TB.positions.player = { 518, 500, 0, 1000 }
	TB.tick()
	check(MB.GetState().autoArmed == true, 'Y-B: hysteresis holds arm at 18yd')
	TB.positions.player = { 521, 500, 0, 1000 }
	TB.tick()
	check(MB.GetState().autoArmed == false and logHas(TB, 'autoarm-off')
		and logHas(TB, 'reason=left-spot'), 'Y-B: disarms past 20yd (left-spot)')
	check(TB.cvars.Sound_SFXVolume == '0.4', 'Y-B: lease restored once after disarm')
	-- pole gone disarms; combat disarms; toggle off disarms + cancels ticker
	TB.positions.player = { 500, 500, 0, 1000 }
	TB.tick()
	check(MB.GetState().autoArmed == true, 'Y-B: re-arms back at spot')
	TB.poleItem = nil
	TB.tick()
	check(MB.GetState().autoArmed == false and logHas(TB, 'reason=pole-gone'),
		'Y-B: pole gone disarms')
	TB.poleItem = 6256
	TB.tick()
	check(MB.GetState().autoArmed == true, 'Y-B: re-arms when pole back')
	TB.combat = true
	TB.tick()
	check(MB.GetState().autoArmed == false and logHas(TB, 'reason=combat'),
		'Y-B: combat disarms (no arm while fighting)')
	TB.combat = false
	TB.tick()
	check(MB.GetState().autoArmed == true, 'Y-B: re-arms after combat ends at spot')
	TB.fireSlash('autoarm off')
	check(MB.GetState().autoArmed == false and MB.GetDB().autoArm == false
		and TB.cpStore.FishAutoArm == false,
		'Y-B: toggle off disarms + persists SV/registry')
	check(TB.cvars.Sound_SFXVolume == '0.4', 'Y-B: toggle off restores lease (sole source)')
	TB.tick()
	check(MB.GetState().autoArmed == false, 'Y-B: ticker cancelled after toggle off (no re-arm)')

	-- Lease transfer: autoarm -> session -> stop at spot keeps lease (no restore).
	local TT, MT = loadMod({ cp = true })
	TT.positions.player = { 700, 700, 0, 1000 }
	startFishing(TT, 131476)
	lockBobber(TT, goGUID(35591, 'tr1'))
	stopNormal(TT)
	TT.now = TT.now + 61
	TT.runTimers() -- window expiry: session lease restored, dormant
	check(TT.cvars.Sound_SFXVolume == '0.4', 'Y-B: lease restored after first cast expiry')
	TT.fireSlash('autoarm on')
	TT.tick()
	check(MT.GetState().autoArmed == true and TT.cvars.Sound_SFXVolume == '1',
		'Y-B: autoarm pre-arms lease at spot')
	local function countEvent(Mx, ev)
		local n = 0
		for _, e in ipairs(Mx.GetLog()) do if e.event == ev then n = n + 1 end end
		return n
	end
	local appliesBefore = countEvent(MT, 'sound-apply')
	startFishing(TT, 131476) -- session adopts existing lease (no double backup)
	lockBobber(TT, goGUID(35591, 'tr2'))
	check(countEvent(MT, 'sound-apply') == appliesBefore,
		'Y-B: channel-start adopts lease without a second backup')
	stopNormal(TT)
	check(TT.cvars.Sound_SFXVolume == '1',
		'Y-B: lease STAYS after stop at spot (autoarm source still held)')
	check(countEvent(MT, 'sound-restore') == 1,
		'Y-B: exactly one restore so far (the earlier expiry), none at this stop')
	TT.positions.player = { 760, 700, 0, 1000 }
	TT.tick()
	check(TT.cvars.Sound_SFXVolume == '0.4' and countEvent(MT, 'sound-restore') == 2,
		'Y-B: leaving spot restores lease exactly once')
end

-- Y2: swimming auto-arm source + usable probe (0.13.4)
do
	local function countEvent(Mx, ev)
		local n = 0
		for _, e in ipairs(Mx.GetLog()) do if e.event == ev then n = n + 1 end end
		return n
	end
	local function stopNormal(T)
		T.fireEvent('UNIT_SPELLCAST_CHANNEL_STOP', 'player', 77, 131476, false)
	end
	local function lockBobber(T, guid)
		T.softGUID = guid
		T.fireEvent('PLAYER_SOFT_INTERACT_CHANGED', 'softinteract', guid)
	end
	-- (a) swimming arms at unknown location (pole+OOC), exits water disarms.
	local T, M = loadMod({ cp = true })
	T.fireSlash('autoarm on')
	T.isSwimming = true
	T.usableSpell = true
	T.tick()
	check(M.GetState().autoArmed == true and logHas(T, 'reason=swimming'),
		'Y2-a: swimming arms at unknown location')
	check(T.cvars.Sound_SFXVolume == '1', 'Y2-a: swim arm pre-applies sound lease')
	check(countEvent(M, 'autoarm-probe') == 1 and logHas(T, 'id131474=true') and logHas(T, 'id131476=true'),
		'Y2-c: usable flip to true logged once (autoarm-probe, both IDs)')
	T.tick()
	check(countEvent(M, 'autoarm-probe') == 1, 'Y2-c: steady usable value does not re-log')
	T.usableSpell = false
	T.tick()
	check(countEvent(M, 'autoarm-probe') == 2 and logHas(T, 'id131474=false'),
		'Y2-c: usable flip to false logged once more')
	T.isSwimming = false
	T.tick()
	check(M.GetState().autoArmed == false and logHas(T, 'reason=left-water'),
		'Y2-a: exiting water disarms (left-water)')
	check(T.cvars.Sound_SFXVolume == '0.4', 'Y2-a: lease restored after leaving water')
	-- (d) usable-at-lock logged on bobber lock (known-fishable moment)
	local T2, M2 = loadMod({ cp = true })
	T2.usableSpell = true
	startFishing(T2, 131476)
	lockBobber(T2, goGUID(35591, 'lk1'))
	check(logHas(T2, 'usable-at-lock') and logHas(T2, 'id131476=true/false'),
		'Y2-d: usable-at-lock logged at bobber lock (both IDs)')
	-- (e) IsSwimming absent: spot path unaffected, swim source inert.
	local T3, M3 = loadMod({ cp = true, noSwimAPI = true })
	T3.positions.player = { 300, 300, 0, 1000 }
	startFishing(T3, 131476)
	lockBobber(T3, goGUID(35591, 'lk2')) -- records spot at player pos
	stopNormal(T3)
	T3.fireSlash('autoarm on')
	T3.tick()
	check(M3.GetState().autoArmed == true,
		'Y2-e: spot arm still works with IsSwimming absent')
	T3.positions.player = { 340, 300, 0, 1000 }
	T3.tick()
	check(M3.GetState().autoArmed == false and logHas(T3, 'reason=left-spot'),
		'Y2-e: absent swim API disarms via left-spot, no crash/no swim arm')
	-- (b) spot arm with swimming false (remembered-spot source still works).
	local T4, M4 = loadMod({ cp = true })
	T4.positions.player = { 400, 400, 0, 1000 }
	startFishing(T4, 131476)
	lockBobber(T4, goGUID(35591, 'lk3'))
	stopNormal(T4)
	T4.isSwimming = false
	T4.fireSlash('autoarm on')
	T4.tick()
	check(M4.GetState().autoArmed == true and logHas(T4, 'reason=in-spot'),
		'Y2-b: remembered-spot arm still works with swimming=false')
end

-- Y3: dual-ID usable probe (0.13.5) -- both IDs sampled, power captured,
-- flip in either usable logs once, steady silent, secret samples as nil.
do
	local function countEvent(Mx, ev)
		local n = 0
		for _, e in ipairs(Mx.GetLog()) do if e.event == ev then n = n + 1 end end
		return n
	end
	local T, M = loadMod({ cp = true })
	T.usableById = { [131474] = true, [131476] = false }
	T.usablePowerById = { [131474] = false, [131476] = true }
	startFishing(T, 131476)
	T.softGUID = goGUID(35591, 'dp1')
	T.fireEvent('PLAYER_SOFT_INTERACT_CHANGED', 'softinteract', T.softGUID)
	check(logHas(T, 'usable-at-lock') and logHas(T, 'id131474=true/false')
		and logHas(T, 'id131476=false/true'),
		'Y3: lock log shows both IDs usable/power (131474=true/false, 131476=false/true)')
	T.fireSlash('autoarm on')
	T.tick()
	check(countEvent(M, 'autoarm-probe') == 0,
		'Y3: lock baseline adopted, steady tick does not re-log')
	T.usableById[131474] = false
	T.usablePowerById[131474] = true
	T.tick()
	check(countEvent(M, 'autoarm-probe') == 1 and logHas(T, 'id131474=false/true'),
		'Y3: 131474-only flip logs once with its power value')
	T.tick()
	check(countEvent(M, 'autoarm-probe') == 1, 'Y3: steady values do not re-log')
	T.secrets[SECRET] = true
	T.usableById[131476] = SECRET
	T.tick()
	check(countEvent(M, 'autoarm-probe') == 2 and logHas(T, 'id131476=nil/'),
		'Y3: secret usable value samples as nil and logs the flip')
end

-- Y4: window release policy (0.13.16) -- release ONLY combat / 1 minute /
-- pole gone. softinteract / softfriend / target / secret events no longer
-- release the recast window.
do
	local function stopNormal(T)
		T.fireEvent('UNIT_SPELLCAST_CHANNEL_STOP', 'player', 77, 131476, false)
	end
	local function lockBobber(T, guid)
		T.softGUID = guid
		T.fireEvent('PLAYER_SOFT_INTERACT_CHANGED', 'softinteract', guid)
	end
	local function windowPollTicker(T)
		for _, h in ipairs(T.tickers) do
			if h.interval == 0.25 then return h end
		end
		return nil
	end
	local function countEvent(Mx, ev)
		local n = 0
		for _, e in ipairs(Mx.GetLog()) do if e.event == ev then n = n + 1 end end
		return n
	end
	-- (a) interaction targets no longer release the window
	local T, M = loadMod({ cp = true })
	local bob = goGUID(35591, 'wp1')
	startFishing(T, 131476)
	lockBobber(T, bob)
	stopNormal(T)
	check(M.GetState().castWindowOpen and bindingTo(T, 'ConsolePortFishAssistCast'),
		'Y4-a: window bound to cast after stop')
	T.softFriendGUID = goGUID(11, 'npc1')
	T.softGUID = goGUID(35591, 'other-object')
	T.targetGUID, T.targetInteractable = goGUID(12, 'npct'), true
	T.tick()
	check(M.GetState().castWindowOpen, 'Y4-a: softfriend/other/target do NOT release (0.13.16)')
	T.fireEvent('PLAYER_SOFT_TARGET_CHANGED')
	T.fireEvent('PLAYER_SOFT_FRIEND_CHANGED')
	T.fireEvent('PLAYER_TARGET_CHANGED')
	T.fireEvent('PLAYER_SOFT_INTERACT_CHANGED', 'softinteract', T.softGUID)
	check(M.GetState().castWindowOpen, 'Y4-a2: fast-path events / softinteract change do NOT release')
	-- (e) secret softinteract GUID: no release, no error
	T.secrets[SECRET] = true
	T.softGUID = SECRET
	T.fireEvent('PLAYER_SOFT_INTERACT_CHANGED', 'softinteract', SECRET)
	check(M.GetState().castWindowOpen and countEvent(M, 'error') == 0,
		'Y4-e: secret softinteract does not release and does not error')
	T.secrets[SECRET] = nil
	T.softGUID = bob
	-- (c) window still casts on press
	pressCast(T, 131476)
	check(T.macroExecOk and M.GetState().channeling, 'Y4-c: press still casts inside the 1-minute window')
	-- (d) pole gone closes the window via ticker; ticker cancelled
	local T2, M2 = loadMod({ cp = true })
	startFishing(T2, 131476)
	lockBobber(T2, goGUID(35591, 'wp5'))
	stopNormal(T2)
	check(M2.GetState().castWindowOpen, 'Y4-d: window open with pole')
	T2.poleItem = nil
	T2.tick()
	check(not M2.GetState().castWindowOpen and logHas(T2, 'reason=pole-gone'),
		'Y4-d: pole gone closes the window')
	local pollH = windowPollTicker(T2)
	check(pollH ~= nil and pollH.cancelled == true, 'Y4-f: window poll ticker cancelled on close')
	local releasesBefore = countEvent(M2, 'cast-bind-release')
	T2.tick()
	check(countEvent(M2, 'cast-bind-release') == releasesBefore,
		'Y4-f: no further release checks after close (ticker stopped)')
	-- (f) window open skipped when no pole equipped
	local T3, M3 = loadMod({ cp = true })
	T3.poleItem = nil
	startFishing(T3, 131476)
	lockBobber(T3, goGUID(35591, 'wp6'))
	stopNormal(T3)
	check(not M3.GetState().castWindowOpen and logHas(T3, 'reason=pole-gone'),
		'Y4-e: window skip pole-gone when pole not equipped')
	-- (g) 1 minute window: still open at 59s, closed after 61s
	local T4, M4 = loadMod({ cp = true })
	startFishing(T4, 131476)
	lockBobber(T4, goGUID(35591, 'wp7'))
	stopNormal(T4)
	T4.now = T4.now + 59
	T4.runTimers()
	check(M4.GetState().castWindowOpen, 'Y4-g: window still open at 59s')
	T4.now = T4.now + 2
	T4.runTimers()
	check(not M4.GetState().castWindowOpen and logHas(T4, 'reason=window-timeout'),
		'Y4-g: window closes after 1 minute')

	-- 전용 슬롯이 비면 손에 든 장비를 조회한다. 분류명과 숫자 ID를 모두 반환한다.
	local function itemInfo(id)
		if id == 25 then return id, '무기', '한손 도검', 'INVTYPE_WEAPON', 135274, 2, 7 end
		if id == 2362 then return id, '방어구', '방패', 'INVTYPE_SHIELD', 134955, 4, 6 end
		if id == 6256 then return id, '무기', '낚싯대', 'INVTYPE_2HWEAPON', 132932, 2, 20 end
	end
	for _, gear in ipairs({
		{ name = '주장비 도검', main = 25 },
		{ name = '보조장비 방패', off = 2362 },
		{ name = '도검과 방패', main = 25, off = 2362, legacy = true },
		{ name = '주장비 낚싯대', main = 6256, pole = true },
		{ name = '구 API 보조장비 낚싯대', off = 6256, pole = true, legacy = true },
	}) do
		local T, M = loadMod({ cp = true })
		T.poleItem, T.mainHand, T.offHand = nil, gear.main, gear.off
		if gear.legacy then G.GetItemInfoInstant = itemInfo
		else G.C_Item = { GetItemInfoInstant = itemInfo } end
		startFishing(T, 131476)
		T.channel = nil
		stopNormal(T)
		local owner = T.frames.ConsolePortFishAssistOwner
		if gear.pole then
			check(M.GetState().castWindowOpen and owner.attrs.fisharmed == '1'
				and bindingTo(T, 'ConsolePortFishAssistCast'), gear.name .. ': X 재투척 허용')
			T.mainHand, T.offHand = 25, 2362
			T.tick()
		else
			check(#T.bindingClicks == 0, gear.name .. ': X에 재투척을 연결하지 않음')
		end
		local state = M.GetState()
		check(not state.castWindowOpen and state.routing == 'default'
			and owner.attrs.fisharmed == '0' and logHas(T, 'reason=pole-gone'),
			gear.name .. ': 낚싯대 미착용 시 X 기본 상호작용')
		T.fireSlash('autoarm on')
		T.isSwimming = true
		T.tick()
		check(not M.GetState().autoArmed, gear.name .. ': 일반 장비로 수영 중 자동 준비 안 함')
	end
end

-- Z2: release is terminal, including a hardware click that fails to cast.
for _, reason in ipairs({'combat', 'timeout', 'pole-gone', 'failed-click'}) do
	local T, M = loadMod({ cp = true, macroNoChannel = true })
	startFishing(T, 131476)
	T.softGUID = goGUID(35591, 'z2')
	T.fireEvent('PLAYER_SOFT_INTERACT_CHANGED', 'softinteract', T.softGUID)
	T.fireEvent('UNIT_SPELLCAST_CHANNEL_STOP', 'player', 77, 131476, false)
	local owner = T.frames.ConsolePortFishAssistOwner
	local function released()
		return not M.GetState().castWindowOpen and M.GetState().routing == 'default'
			and owner.attrs.fisharmed == '0'
	end
	check(M.GetState().castWindowOpen and owner.attrs.fisharmed == '1',
		'Z2: armed before ' .. reason)
	if reason == 'combat' then
		T.combat = true
		T.fireEvent('PLAYER_REGEN_DISABLED')
		T.combat = false
		T.fireEvent('PLAYER_REGEN_ENABLED')
	elseif reason == 'timeout' then
		T.now = T.now + 61
		T.runTimers()
	elseif reason == 'pole-gone' then
		T.poleItem = nil
		T.tick()
	else
		T.channel = nil
		T.frames.ConsolePortFishAssistCast:Click()
		check(T.castClickCount == 1 and T.macroExecOk and not T.channel,
			'Z2: one physical click executes macro but starts no channel')
	end
	check(released(), 'Z2: immediately released after ' .. reason)
	T.softGUID = nil
	T.fireEvent('LOOT_CLOSED')
	check(released(), 'Z2: unrelated LOOT_CLOSED cannot rearm after ' .. reason)
end

-- 일반 낚시와 달리 대양의 소용돌이는 다음 X도 기본 상호작용이어야 한다.
for _, mode in ipairs({ 'normal', 'interrupted', 'no-driver', 'login', 'secret-stop', 'secret-start',
	'name-only', 'without-opened', 'with-auto' }) do
	local T, M = loadMod({ noStateDriver = mode == 'no-driver', secretSpell = true })
	local owner = T.frames.ConsolePortFishAssistOwner
	T.channel = { name = '공허 구멍 낚시', spellID = mode == 'name-only' and SECRET or 1224771 }
	if mode == 'login' then
		T.fireEvent('PLAYER_LOGIN')
	else
		local id = (mode == 'secret-start' or mode == 'name-only') and SECRET or 1224771
		T.fireEvent('UNIT_SPELLCAST_CHANNEL_START', 'player', 'Cast-1', id, 77)
	end
	check(M.GetState().channeling and M.GetState().soundActive,
		'소용돌이: 채널과 소리 보조 유지 ' .. mode)
	-- 스팀덱 로그: 공통 찌 35591을 폴링으로 감지했지만 softinteract 좌표는 없었다.
	if mode == 'without-opened' or mode == 'with-auto' then
		T.positions.softinteract = nil
		T.softGUID = goGUID(35591, 'vortex')
		T.tick()
		check(M.GetState().bobberEntry == 35591 and T.zoomReads == 0 and #T.zoomIn == 0,
			'소용돌이: 찌 감지 시 자동 확대 없음 ' .. mode)
	end
	T.channel = nil
	local stopID = (mode == 'secret-stop' or mode == 'name-only' or mode == 'login') and SECRET or 1224771
	local by = mode == 'interrupted' and 'Player-1-ABC' or nil
	T.fireEvent('UNIT_SPELLCAST_CHANNEL_STOP', 'player', 'Cast-1', stopID, by, 77)
	check(not M.GetState().session and not M.GetState().soundActive,
		'소용돌이: 정상적으로 세션 종료 ' .. mode)
	check(not M.GetState().castWindowOpen and owner.attrs.fisharmed == '0' and #T.bindingClicks == 0,
		'소용돌이: 종료 직후 일반 낚시 버튼을 X에 연결하지 않음 ' .. mode)
	T.fireEvent('LOOT_READY')
	if mode == 'with-auto' then
		T.fireEvent('LOOT_OPENED', true)
		T.fireEvent('LOOT_READY')
	elseif mode ~= 'interrupted' and mode ~= 'without-opened' then
		T.fireEvent('LOOT_OPENED', mode == 'login')
	end
	T.fireEvent('LOOT_CLOSED')
	T.fireEvent('LOOT_CLOSED')
	check(M.GetState().routing == 'default' and owner.attrs.fisharmed == '0'
		and #T.bindingClicks == 0 and T.castClickCount == 0 and T.apiCallCount == 0,
		'소용돌이: 늦거나 중복된 전리품 종료 뒤에도 X는 원래 상호작용 ' .. mode)
	check(not logHas(T, 'cast-window-open') and not logHas(T, 'error '),
		'소용돌이: 오류나 일시적인 재투척 창 없음 ' .. mode)
	-- 같은 세션에서 일반 물가로 돌아가면 기존 1회 재투척이 가능해야 한다.
	startFishing(T, 131476)
	T.channel = nil
	T.fireEvent('UNIT_SPELLCAST_CHANNEL_STOP', 'player', 78, 131476, false)
	check(M.GetState().castWindowOpen and owner.attrs.fisharmed == '1'
		and bindingTo(T, 'ConsolePortFishAssistCast'), '일반 낚시: 소용돌이 이후 재투척 가능 ' .. mode)
	pressCast(T)
	check(T.lastMacro == '/cast Fishing' and T.castClickCount == 1 and M.GetState().channeling,
		'일반 낚시: 다음 X 한 번으로 시전 ' .. mode)
end

-- 시작을 놓쳐도 소용돌이 종료가 확인되면 전리품으로 일반 재투척을 열지 않는다.
for _, previous in ipairs({ false, true }) do
	local T, M = loadMod()
	if previous then
		startFishing(T, 131476)
		T.fireEvent('UNIT_SPELLCAST_CHANNEL_STOP', 'player', 'Cast-1', 131476, nil, 76)
		check(M.GetState().castWindowOpen, '일반 낚시: 기존 재투척 창 열림')
	end
	T.fireEvent('UNIT_SPELLCAST_CHANNEL_STOP', 'player', 'Cast-2', 1224771, nil, 77)
	T.fireEvent('LOOT_OPENED', true)
	T.fireEvent('LOOT_CLOSED')
	check(not M.GetState().castWindowOpen and T.frames.ConsolePortFishAssistOwner.attrs.fisharmed == '0',
		'소용돌이: 시작 누락 시에도 종료 후 X는 상호작용 ' .. tostring(previous))
end

-- 소용돌이 주문을 일반 낚시로 학습하면 ID가 가려진 다음 낚시의 장비 검사도 틀린다.
do
	local T, M = loadMod({ secretSpell = true })
	G.PROFESSIONS_FISHING = '낚시'
	T.fireSlash('off')
	T.channel = { name = '공허 구멍 낚시', spellID = 1224771 }
	T.fireSlash('on')
	T.fireEvent('LOOT_OPENED', false)
	T.fireEvent('LOOT_CLOSED')
	check(M.GetState().channeling and not M.GetState().castWindowOpen and #T.looted == 2,
		'소용돌이: 채널 중 다시 켜도 전리품 처리, 재투척 없음')
	T.channel = nil
	T.fireEvent('UNIT_SPELLCAST_CHANNEL_STOP', 'player', 'Cast-1', SECRET, nil, 76)
	check(not M.GetState().castWindowOpen and #T.bindingClicks == 0,
		'소용돌이: 전리품이 먼저 끝나도 일반 시전 없음')
	G.GetInventoryItemID = nil
	G.IsPlayerSpell = function(id) return id == 131476 end
	T.channel = { name = '낚시', spellID = SECRET }
	T.fireEvent('UNIT_SPELLCAST_CHANNEL_START', 'player', 'Cast-2', SECRET, 77)
	T.channel = nil
	T.fireEvent('UNIT_SPELLCAST_CHANNEL_STOP', 'player', 'Cast-2', SECRET, nil, 77)
	check(M.GetState().castWindowOpen and M.GetState().learnedSpellID == 131476,
		'일반 낚시: 장비 API와 주문 ID를 읽지 못해도 기존 일반 낚시 ID로 검사')
	check(T.frames.ConsolePortFishAssistCast.attrs.macrotext == '/cast 낚시',
		'일반 낚시: 한국어 매크로에 소용돌이 주문명은 사용하지 않음')
end

-- Z: no stray globals in any scenario
--------------------------------------------------------------------------
do
	local bad = {}
	for idx, T in ipairs(ALL) do
		for _, name in ipairs(T.leakList) do
			bad[#bad + 1] = 'scenario#' .. idx .. ':' .. name
		end
	end
	check(#bad == 0, 'Z: no global leaks beyond DB/frame names/slash (got: '
		.. table.concat(bad, ',') .. ')')
end

realPrint(('RESULT passed=%d failed=%d scenarios=%d'):format(passed, failed, #ALL))
if failed > 0 then os.exit(1) end
