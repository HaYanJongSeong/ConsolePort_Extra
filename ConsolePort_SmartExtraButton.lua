-- ConsolePort_SmartExtraButton
-- Standalone child addon. Owns ONE smart secure button bound to Y (PAD4).
-- Folder/file/toc title are ConsolePort_SmartExtraButton; the internal
-- descriptors stay CPEQ (CPEQ* globals, CPEQDB SavedVariables) so saved data and
-- the in-game command family keep working. The folder/file name is the addon
-- identity; CPEQ is only the internal prefix.
-- It replaces the default "Y = ExtraActionButton1" bind with a /click of OUR
-- OWN button, so the same press can do two-stage ground targeting:
--   press 1: /cast (or /use) the ability
--   press 2: /stopspelltarget + [@cursor] (default) -> casts instantly at the cursor
--
-- PRESS-1 CAST MODE (db.castmode, our own CPEQDB, default 'soft'):
--   'soft': press 1 auto-casts at the player's CURRENT target when it is a
--     hostile unit, otherwise at the game's SOFT target, otherwise at the soft
--     interact target. When no condition matches, the final bare
--     '/cast <spell>' line leaves the game in its own targeting mode, so the
--     second press still confirms at the crosshair. The manual target line
--     comes FIRST and no target-changing verb is ever emitted: if the manual
--     target is friendly or otherwise not harmful, [@target,harm,...] is false,
--     the line is skipped, and the manual target is left untouched.
--       /cast [@target,harm,exists,nodead] <spell>
--       /cast [@softenemy,exists,harm,nodead] <spell>
--       /cast [@softinteract,exists] <spell>
--       /cast <spell>
--     Item mode uses the same four-line order with /use. '/click' fallbacks
--     (ExtraQuestButton / ExtraActionButton1) are unchanged.
--   'aim': press 1 only starts targeting (previous behavior); press 2 casts.
--   Switch with /cpsmart castmode soft|aim. Ground-targeted spells that reject
--   @softenemy simply fall through to the bare /cast line -> normal aiming.
--
-- EXTRA ACTION (ExtraActionButton1) INTEGRATION:
--   Y alone is normally EXTRAACTIONBUTTON1, so the extra action must keep
--   working while the bar is up. We do NOT poll IsShown and we do NOT swap
--   protected attributes in combat. Instead press 1 carries the SECURE macro
--   conditional [extrabar], which the client evaluates at execution time, in
--   or out of combat:
--     /click [extrabar] ExtraActionButton1
--     /stopmacro [extrabar]
--     <normal press-1 command (targeting start)>
--   db.extra: 'auto' (default, the [extrabar] conditional), 'on' (always click
--   ExtraActionButton1 then stop), 'off' (no extra branch).
--
-- SECOND-PRESS ANCHOR (db.anchor, our own CPEQDB, default 'cursor'):
--   'cursor': /stopspelltarget .. /cast (or /use) [@cursor] <spell|item>
--   'target': /stopspelltarget .. /cast (or /use) [@target] <spell|item>
--   SoftTip draws the crosshair at CursorCenteredYPos, so the game cursor and
--   the crosshair coincide: [@cursor] is the default now. A stored 'target'
--   from an older build is migrated to 'cursor' once (db.anchorMigrated).
--   'target' remains a manual option for setups where the cursor is offset.
--   Switch with /cpeq anchor cursor|target. Neither anchor writes any
--   ConsolePort setting or CVar.
--
-- HARD RULE (user): never write/modify ConsolePort settings.
--   This file does NOT call ConsolePort / CPAPI APIs and does NOT touch
--   ConsolePort SavedVariables. It creates its own frames, its own
--   SavedVariablesPerCharacter (CPEQDB), and its own key override binding.
--
--   USER-APPROVED EXCEPTION -- exactly TWO game CVars are written (at load,
--   on PLAYER_LOGIN, and after combat) so the crosshair alignment survives a
--   full game restart:
--     GamePadCursorCenteredEmulation = '1'     (hide the game cursor)
--     CursorCenteredYPos             = '0.675' (crosshair at its original height)
--   Adjust with /cpeq y <0.01..0.99> if needed. NO other CVar is touched:
--   NOT GamePadCursorCentering, NOT mouseAlwaysCentered, and NOT any
--   ConsolePortSettings / ConsolePortSavedVariables value.
--
-- Why SecureHandlerWrapScript is REQUIRED (a bare '_onclick' does NOT work):
--   On 'SecureActionButtonTemplate,SecureHandlerBaseTemplate' the OnClick script
--   is SecureActionButton_OnClick -- the protected cast. Only
--   SecureHandlerClickTemplate wires OnClick to SecureHandler_OnClick, which is
--   the code that reads the '_onclick' attribute. We do NOT use that template,
--   so stamping '_onclick' would be dead. Wrapping OnClick with a
--   SecureHandlerBaseTemplate header runs PRE as a preBody BEFORE the protected
--   cast, so step N's macrotext is chosen and applied first, then consumed by
--   the cast. This is the same pattern used by ConsolePort_ForeverMod.
--
-- Why the step advances UNCONDITIONALLY 1 -> 2 -> 1:
--   SpellIsTargeting is NOT readable from the restricted/secure environment.
--   We therefore cannot branch on "are we currently targeting?" inside PRE.
--   We advance on every click deterministically instead, and we never call
--   SpellIsTargeting anywhere in this file. If the player cancels a targeting
--   phase (ESC / right-click), the next press simply resumes the cycle; press
--   twice in a row is the intended auto-cast-at-crosshair gesture.

local M = {}
_G.CPEQ = M
M.Version = '0.6.4'

-- The ONLY two game CVars this addon is allowed to write. Exact values were
-- verified in-game (see header comment). Do not add a third.
local WANT_CENTER_EMULATION = '1'
local WANT_CROSSHAIR_Y = '0.675'

local BUTTON_NAME = 'CPEQButton'

-- Shared crosshair state: ConsolePort_SoftTip owns the crosshair when installed.
-- Declared early so diagnostics resolve it as an upvalue.
local SHARE_KEY = 'ConsolePort_SmartExtraButton'
local usingShared = false
local sharedOwner = nil

local inCombatOverride = nil -- test-only override via M.SetInCombat
local button, header, events
-- Defined later (needs the rewrites and binding readers); called from the
-- macro stampers and the event handlers below.
local refreshDiag
local recordError
local wrapped, pending
local currentItem = nil
local currentSource = 'fallback'
local lastCVarWrites = {} -- what applyTargetingCVars wrote on its last run

-- PRES-1 extra-action branches (secure macro conditionals). [extrabar] is a
-- protected macro condition the client evaluates even during combat, so no
-- IsShown polling or in-combat attribute swap is needed.
local EXTRA_AUTO_PREFIX = '/click [extrabar] ExtraActionButton1\n/stopmacro [extrabar]\n'
local EXTRA_ON_PREFIX = '/click ExtraActionButton1\n/stopmacro\n'
local EXTRA_OFF_PREFIX = ''

-- Item fallbacks. '/click ExtraQuestButton' is only ever put into a macro when
-- the third-party addon reports loaded (see isAddonLoaded below); when it is
-- absent only the native ExtraActionButton1 click is used.
local FALLBACK_CLICK = '/click ExtraQuestButton'
local EXTRA_CLICK = '/click ExtraActionButton1'

-- PRE runs in the restricted environment with `self` = the wrapped button.
-- It must use only secure attributes (no secret-value reads, no protected API).
local PRE = table.concat({
	"local mode = self:GetAttribute('mode') or 'item'",
	"local s = self:GetAttribute('step') or 1",
	"local key = (mode == 'spell' and 'macroSpell' or 'macroItem') .. s",
	"local macro = self:GetAttribute(key)",
	"if mode == 'item' and self:GetAttribute('hasSecondary') then",
	"  local alt = self:GetAttribute('macroItemSecondary')",
	"  if alt then macro = macro .. '\\n' .. alt end",
	"end",
	"self:SetAttribute('macrotext', macro)",
	"self:SetAttribute('step', (s % 2) + 1)",
}, '\n')

local function inCombat()
	if inCombatOverride ~= nil then return inCombatOverride end
	return (InCombatLockdown and InCombatLockdown()) or false
end

-- Persist the two targeting CVars so a full game restart keeps the cursor
-- hidden and the cast point on the crosshair. Only these two keys are ever
-- written; a matching value is left untouched. OUT OF COMBAT only: in combat
-- we defer via `pending` and retry on PLAYER_REGEN_ENABLED.
local function applyTargetingCVars()
	if not (GetCVar and SetCVar) then return end
	if inCombat() then pending = true; return end
	local writes = {}
	if GetCVar('GamePadCursorCenteredEmulation') ~= WANT_CENTER_EMULATION then
		SetCVar('GamePadCursorCenteredEmulation', WANT_CENTER_EMULATION)
		writes[#writes + 1] = { name = 'GamePadCursorCenteredEmulation', value = WANT_CENTER_EMULATION }
	end
	if GetCVar('CursorCenteredYPos') ~= WANT_CROSSHAIR_Y then
		SetCVar('CursorCenteredYPos', WANT_CROSSHAIR_Y)
		writes[#writes + 1] = { name = 'CursorCenteredYPos', value = WANT_CROSSHAIR_Y }
	end
	lastCVarWrites = writes
end

local function say(...)
	if print then print(...) end
end

-- db is OUR OWN SavedVariablesPerCharacter. Never a ConsolePort db.
-- One-time migration from the previous name (CPSEBDB -> CPEQDB): inherit the
-- old table on first load, then drop the old global so only CPEQDB is saved.
local db = rawget(_G, 'CPEQDB')
if type(db) ~= 'table' then
	local legacy = rawget(_G, 'CPSEBDB')
	if type(legacy) == 'table' then
		db = legacy
	else
		db = {}
	end
	_G.CPEQDB = db
end
_G.CPSEBDB = nil

if db.mode == nil then db.mode = 'item' end
-- Press-1 cast mode: 'soft' (default, auto-cast at target/soft target) or
-- 'aim' (press 1 only starts targeting). Stored in OUR db only.
if db.castmode ~= 'soft' and db.castmode ~= 'aim' then
	db.castmode = 'soft'
end
-- Second-press cast anchor. SoftTip draws the crosshair at CursorCenteredYPos,
-- so the cursor and the crosshair line up and 'cursor' is the default.
-- A stored 'target' from an older build is migrated to 'cursor' exactly once
-- (db.anchorMigrated); after that '/cpeq anchor target' is kept as the user's
-- explicit manual choice.
local anchorWasMigrated = false
-- Where the current anchor value came from, for the diagnostic snapshot:
-- 'default' (fresh save), 'migrated' (old 'target' migrated on this load) or
-- 'saved' (already present in CPEQDB).
local anchorSource = 'saved'
if db.anchor == nil then
	anchorSource = 'default'
	db.anchor = 'cursor'
elseif db.anchor ~= 'cursor' and db.anchor ~= 'target' then
	db.anchor = 'cursor'
end
if not db.anchorMigrated then
	if db.anchor == 'target' then
		db.anchor = 'cursor'
		anchorWasMigrated = true
		anchorSource = 'migrated'
	end
	db.anchorMigrated = true
end

-- Read-only diagnostic snapshot, persisted in CPEQDB.diag so it can be read
-- from WTF/Account/<id>/SavedVariables/ConsolePort_SmartExtraButton.lua
-- without typing any in-game command. Only the newest values are kept (no
-- history array); errors keep at most the last 5 entries.
if type(db.diag) ~= 'table' then db.diag = {} end
if type(db.diag.errors) ~= 'table' then db.diag.errors = {} end
local DIAG_MAX_ERRORS = 5

local function epochSeconds()
	local f = rawget(_G, 'time')
	if type(f) ~= 'function' then return nil end
	local ok, v = pcall(f)
	if ok and type(v) == 'number' then return v end
	return nil
end

-- Session stamps. loadedAt is captured ONCE when this file runs, so the
-- SavedVariables file always shows which version loaded and when, even after a
-- later write refreshes at/savedAt. savedAt is the time of the last snapshot
-- write. Both are written by every snapshot (no value comparison), so a stale
-- file (old loadedVersion) is distinguishable from a fresh one.
local diagLoadedAt = epochSeconds()
if diagLoadedAt == nil then
	local gt = rawget(_G, 'GetTime')
	if type(gt) == 'function' then
		local ok, v = pcall(gt)
		if ok and type(v) == 'number' then diagLoadedAt = v end
	end
end

recordError = function(msg)
	local d = db.diag
	if type(d) ~= 'table' then return end
	local list = d.errors
	if type(list) ~= 'table' then list = {}; d.errors = list end
	local at = epochSeconds()
	if at == nil then
		local gt = rawget(_G, 'GetTime')
		if type(gt) == 'function' then
			local ok, v = pcall(gt)
			if ok and type(v) == 'number' then at = v end
		end
	end
	list[#list + 1] = { at = at, msg = tostring(msg) }
	while #list > DIAG_MAX_ERRORS do table.remove(list, 1) end
end

-- pcall reader for the diagnostic snapshot: a failing client API must never
-- abort the snapshot, and the failure is recorded in CPEQDB.diag.errors.
local function tryRead(fn, ...)
	if type(fn) ~= 'function' then return nil end
	local ok, v = pcall(fn, ...)
	if not ok then recordError(v); return nil end
	return v
end

-- ExtraActionButton1 branch: 'auto' | 'on' | 'off'. Stored in OUR db only.
if db.extra ~= 'on' and db.extra ~= 'off' and db.extra ~= 'auto' then
	db.extra = 'auto'
end
-- Key override mode: 'pad4' (default) | 'alt' (ALT-PAD4 = RB+Y) | 'off'.
-- db.bind stays as a boolean alias for old saves and /cpsmart bind on|off.
if db.bindMode ~= 'pad4' and db.bindMode ~= 'alt' and db.bindMode ~= 'off' then
	db.bindMode = (db.bind == false) and 'off' or 'pad4'
end
db.bind = (db.bindMode ~= 'off')
-- Crosshair on/off (merged child addon). Default ON; stored in OUR db only.
if db.xhair == nil then db.xhair = true end
-- Crossbar Y-slot icon overlay on/off. Default ON; stored in OUR db only.
if db.icon == nil then db.icon = true end

-- Build the second-press macro for either mode. Every stamp goes through here
-- so changing db.anchor re-stamps both the spell and the item macro.
local function secondCast(verb, subject)
	local anchor = (db.anchor == 'target') and '@target' or '@cursor'
	return '/stopspelltarget\n' .. verb .. ' [' .. anchor .. '] ' .. subject
end

-- Step-1 extra-action branch. Baked into the macro text so the [extrabar]
-- conditional is resolved by the client at execution time (works in combat).
local function extraPrefix()
	if db.extra == 'on' then return EXTRA_ON_PREFIX end
	if db.extra == 'off' then return EXTRA_OFF_PREFIX end
	return EXTRA_AUTO_PREFIX
end

-- Press-1 body for the current cast mode. 'aim' keeps the historical single
-- line that only starts targeting. 'soft' tries, in order:
--   1. the manual target, but ONLY when it is hostile/alive (harm) -- the line
--      is skipped otherwise, so a friendly manual target is never replaced;
--   2. the soft enemy target;
--   3. the soft interact target;
--   4. a bare cast, which makes the game enter its own targeting mode so the
--      second press still confirms at the crosshair.
-- No /target, /cleartarget, /targetenemy or /startattack is ever emitted here:
-- this addon never changes the player's target.
local function castModeName()
	return (db.castmode == 'aim') and 'aim' or 'soft'
end

local function pressOneBody(verb, subject)
	if castModeName() == 'aim' then
		return verb .. ' ' .. subject
	end
	return table.concat({
		verb .. ' [@target,harm,exists,nodead] ' .. subject,
		verb .. ' [@softenemy,exists,harm,nodead] ' .. subject,
		verb .. ' [@softinteract,exists] ' .. subject,
		verb .. ' ' .. subject,
	}, '\n')
end

local function pressOneMacro(verb, subject)
	return extraPrefix() .. pressOneBody(verb, subject)
end

-- Resolve a spell given a name or an ID. For an ID we prefer
-- C_Spell.GetSpellName (needed for the [@cursor] macro, which takes a name).
local function resolveSpell(input)
	local s = tostring(input or ''):match('^%s*(.-)%s*$') or ''
	local C_Spell = rawget(_G, 'C_Spell')
	local id = tonumber(s)
	local name
	if id then
		id = math.floor(id)
		if C_Spell and type(C_Spell.GetSpellName) == 'function' then
			name = C_Spell.GetSpellName(id)
		end
		if not name and C_Spell and type(C_Spell.GetSpellInfo) == 'function' then
			local info = C_Spell.GetSpellInfo(id)
			if type(info) == 'table' then
				name = info.name
				id = info.spellID or id
			elseif type(info) == 'string' then
				name = info
			end
		end
		if not name and rawget(_G, 'GetSpellInfo') then
			name = GetSpellInfo(id)
		end
		return id, name
	end

	name = s
	if C_Spell and type(C_Spell.GetSpellInfo) == 'function' then
		local info = C_Spell.GetSpellInfo(s)
		if type(info) == 'table' then
			id = info.spellID
			name = info.name or name
		elseif type(info) == 'string' then
			name = info
		end
	end
	if not id and rawget(_G, 'GetSpellInfo') then
		local resolvedName, _, _, _, _, _, spellID = GetSpellInfo(s)
		if resolvedName then name = resolvedName end
		id = spellID
	end
	return id, name
end

local function stampSpell(id, name)
	button:SetAttribute('macroSpell1', pressOneMacro('/cast', name))
	button:SetAttribute('macroSpell2', secondCast('/cast', name))
	if refreshDiag then refreshDiag() end
end

-- Read-only helpers for self-contained quest-item discovery. Nothing here
-- writes a setting, a binding, a CVar, or another addon's state.
local function readable(v)
	if v == nil then return false end
	local isSecret = rawget(_G, 'issecretvalue')
	local canAccess = rawget(_G, 'canaccessvalue')
	if type(isSecret) == 'function' and isSecret(v) then return false end
	if type(canAccess) == 'function' and not canAccess(v) then return false end
	return true
end

-- Fixed arity: only 0/1 argument calls are needed, avoids unpack() portability.
local function safeCall(fn, a, b)
	if type(fn) ~= 'function' then return nil end
	local ok, r1, r2, r3, r4, r5, r6 = pcall(fn, a, b)
	if not ok then return nil end
	return r1, r2, r3, r4, r5, r6
end

-- ExtraQuestButton is OPTIONAL. Detect whether it is loaded without touching
-- its state. C_AddOns.IsAddOnLoaded is preferred; the legacy global is a
-- fallback for older clients.
local function isAddonLoaded(name)
	local C_AddOns = rawget(_G, 'C_AddOns')
	if C_AddOns and type(C_AddOns.IsAddOnLoaded) == 'function' then
		local ok, loaded = pcall(C_AddOns.IsAddOnLoaded, name)
		if ok then return loaded and true or false end
	end
	local fn = rawget(_G, 'IsAddOnLoaded')
	if type(fn) == 'function' then
		local ok, loaded = pcall(fn, name)
		if ok then return loaded and true or false end
	end
	return false
end

local eqbLoaded = false

-- Scan the quest log ourself when ExtraQuestButton is absent/disabled.
-- Supports the retail (questID) and classic (index) signatures. Collect every
-- readable return first, then prefer an item link string over a bare number.
local function itemFromQuestLog()
	local values = {}
	local function collect(...)
		local n = select('#', ...)
		for i = 1, n do
			local v = select(i, ...)
			if readable(v) then values[#values + 1] = v end
		end
	end

	local C_QuestLog = rawget(_G, 'C_QuestLog')
	if C_QuestLog and type(C_QuestLog.GetNumQuestLogEntries) == 'function'
		and type(C_QuestLog.GetQuestLogSpecialItemInfo) == 'function' then
		local num = safeCall(C_QuestLog.GetNumQuestLogEntries)
		if type(num) == 'number' and num > 0 then
			for i = 1, num do
				local questID
				if type(C_QuestLog.GetInfo) == 'function' then
					local info = safeCall(C_QuestLog.GetInfo, i)
					if type(info) == 'table' then questID = info.questID end
				end
				if not questID and type(C_QuestLog.GetQuestIDForLogIndex) == 'function' then
					questID = safeCall(C_QuestLog.GetQuestIDForLogIndex, i)
				end
				if not questID and type(C_QuestLog.GetQuestIDForQuestLogIndex) == 'function' then
					questID = safeCall(C_QuestLog.GetQuestIDForQuestLogIndex, i)
				end
				if type(questID) == 'number' and questID > 0 then
					collect(safeCall(C_QuestLog.GetQuestLogSpecialItemInfo, questID))
				end
			end
		end
	end

	if type(GetNumQuestLogEntries) == 'function'
		and type(GetQuestLogSpecialItemInfo) == 'function' then
		local num = safeCall(GetNumQuestLogEntries)
		if type(num) == 'number' and num > 0 then
			for i = 1, num do
				collect(safeCall(GetQuestLogSpecialItemInfo, i))
			end
		end
	end

	for _, v in ipairs(values) do
		if type(v) ~= 'number' then
			local id = tostring(v):match('item:(%d+)')
			if id then return id end
		end
	end
	for _, v in ipairs(values) do
		if type(v) == 'number' and v > 0 and v == math.floor(v) then
			return tostring(v)
		end
	end
	return nil
end

-- OUT OF COMBAT only (the SECURE attributes are rewritten here). Resolution
-- priority, so the addon works with ExtraQuestButton absent:
--   1. our own read-only quest-log scan
--   2. ExtraQuestButton's 'item' attribute, only when it is loaded
--   3. '/click ExtraQuestButton' as the item fallback, only when loaded
--   4. '/click ExtraActionButton1' as the native fallback
-- Never writes a setting or another addon's state.
local function refreshItemMacro()
	if not button then return end
	if inCombat() then pending = true; return end
	-- ADDON_LOADED for ExtraQuestButton is authoritative; an addon that has
	-- loaded once stays loaded, so never flip this back to false here.
	if isAddonLoaded('ExtraQuestButton') then eqbLoaded = true end
	local prefix = extraPrefix()

	local resolved, source
	local id = itemFromQuestLog()
	if id then
		resolved = 'item:' .. id
		source = 'questlog'
	end
	if not resolved and eqbLoaded then
		local eqb = rawget(_G, 'ExtraQuestButton')
		if eqb and type(eqb.GetAttribute) == 'function' then
			local ok, attr = pcall(eqb.GetAttribute, eqb, 'item')
			if ok and readable(attr) and type(attr) == 'string' and attr ~= '' then
				resolved = attr
				source = 'eqb'
			end
		end
	end

	if resolved then
		button:SetAttribute('macroItem1', pressOneMacro('/use', resolved))
		button:SetAttribute('macroItem2', secondCast('/use', resolved))
		button:SetAttribute('macroItemSecondary', nil)
		button:SetAttribute('hasSecondary', false)
		currentItem, currentSource = resolved, source
	else
		local primary, secondary
		if eqbLoaded then
			primary = FALLBACK_CLICK
			secondary = EXTRA_CLICK
		else
			primary = EXTRA_CLICK
			secondary = nil
		end
		button:SetAttribute('macroItem1', prefix .. primary)
		button:SetAttribute('macroItem2', primary)
		button:SetAttribute('macroItemSecondary', secondary)
		button:SetAttribute('hasSecondary', secondary ~= nil)
		currentItem, currentSource = nil, 'fallback'
	end
	if refreshDiag then refreshDiag() end
end

--------------------------------------------------------------------------------
-- CROSSBAR Y-SLOT ICON OVERLAY                                                 --
--------------------------------------------------------------------------------
-- Shows what the Y (PAD4) press will actually run on the ConsolePort gamepad
-- bar slot. Slot discovery follows ConsolePort itself:
--   Model/Game/Actionbar.lua:52  Widget = 'ConsolePortGamepadBar%dSlot%d'
--   Controller/GamepadActions.lua CreateActionSlotHandler(bar, index) creates
--   the protected button with that name, and OnNewBindings sees the binding
--   table where the PAD4 set maps to a 'CLICK ConsolePortGamepadBar%dSlot%d...'
-- binding. We read that table READ-ONLY through the public
-- ConsolePort:GetCurrentBindings() and only ever inspect it.
-- If the gamepad bindings are unavailable we probe known frame names and, if
-- none exist, draw nothing and report iconSlot=missing. No guessing.
--
-- TOOLTIP EXCEPTION: the earlier "never create a GameTooltip" rule was about
-- SoftTip OWNERSHIP (ConsolePort already owns the soft-target tooltip). Here we
-- deliberately use BLIZZARD'S EXISTING GLOBAL GameTooltip for this overlay --
-- we never create a tooltip frame and only show/hide the shared one on hover.
-- This is intended and does not duplicate the SoftTip tooltip.
local ICON_SLOT_FALLBACKS = {
	'ConsolePortGamepadBar1Slot4',
	'ConsolePortGamepadBar2Slot4',
}
local iconOverlay, iconTexture, iconKeyText
local iconSlotName, iconSource, iconTextureID
local iconItemID, iconSpellID

local function slotNameFromConsolePort()
	local cp = rawget(_G, 'ConsolePort')
	if not cp then return nil end
	local getter = cp.GetCurrentBindings or cp.GetBindings
	if type(getter) ~= 'function' then return nil end
	local ok, bindings = pcall(getter, cp)
	if not ok or type(bindings) ~= 'table' then return nil end
	local set = bindings['PAD4']
	if type(set) ~= 'table' then return nil end
	for _, binding in pairs(set) do
		if type(binding) == 'string' then
			local bar, index = binding:match('ConsolePortGamepadBar(%d+)Slot(%d+)')
			if bar and index then
				return ('ConsolePortGamepadBar%sSlot%s'):format(bar, index)
			end
		end
	end
	return nil
end

local function findIconSlot()
	local name = slotNameFromConsolePort()
	if name and rawget(_G, name) then return name, rawget(_G, name) end
	for _, cand in ipairs(ICON_SLOT_FALLBACKS) do
		local f = rawget(_G, cand)
		if f then return cand, f end
	end
	return nil
end

local function hideIconTooltip()
	local tip = rawget(_G, 'GameTooltip')
	if tip and type(tip.Hide) == 'function' then pcall(tip.Hide, tip) end
end

local function showIconTooltip(owner)
	local tip = rawget(_G, 'GameTooltip')
	if not tip or type(tip.SetOwner) ~= 'function' then return end
	pcall(function()
		tip:SetOwner(owner, 'ANCHOR_RIGHT')
		if iconSource == 'item' and iconItemID then
			if type(tip.SetItemByID) == 'function' then
				tip:SetItemByID(iconItemID)
			end
		elseif iconSource == 'spell' and iconSpellID then
			if type(tip.SetSpellByID) == 'function' then
				tip:SetSpellByID(iconSpellID)
			end
		elseif iconSource == 'extra' and type(tip.SetText) == 'function' then
			tip:SetText('Extra Action')
		end
	end)
end

local function extraActionShown()
	local f = rawget(_G, 'ExtraActionButton1')
	if not f or type(f.IsShown) ~= 'function' then return false end
	local ok, shown = pcall(f.IsShown, f)
	if not ok or not readable(shown) then return false end
	return shown and true or false
end

local function extraActionTexture()
	local f = rawget(_G, 'ExtraActionButton1')
	if not f then return nil end
	if type(f.icon) == 'string' then return f.icon end
	if f.icon and type(f.icon.GetTexture) == 'function' then
		local ok, tex = pcall(f.icon.GetTexture, f.icon)
		if ok and tex then return tex end
	end
	return nil
end

local function itemTexture(item)
	local id = tonumber(tostring(item or ''):match('(%d+)'))
	if not id then return nil end
	local fn = rawget(_G, 'GetItemIcon') or rawget(_G, 'GetItemIconByID')
	if type(fn) == 'function' then
		local ok, tex = pcall(fn, id)
		if ok and tex then return tex end
	end
	local C_Item = rawget(_G, 'C_Item')
	if C_Item and type(C_Item.GetItemIconByID) == 'function' then
		local ok, tex = pcall(C_Item.GetItemIconByID, id)
		if ok and tex then return tex end
	end
	return nil
end

local function spellTexture(id)
	if type(id) ~= 'number' then return nil end
	local C_Spell = rawget(_G, 'C_Spell')
	if C_Spell and type(C_Spell.GetSpellTexture) == 'function' then
		local ok, tex = pcall(C_Spell.GetSpellTexture, id)
		if ok and tex then return tex end
	end
	local fn = rawget(_G, 'GetSpellTexture')
	if type(fn) == 'function' then
		local ok, tex = pcall(fn, id)
		if ok and tex then return tex end
	end
	return nil
end

local function ensureIconOverlay()
	if not db.icon then
		if iconOverlay then iconOverlay:Hide() end
		return false
	end
	if not iconOverlay then
		local name, slot = findIconSlot()
		if not slot then iconSlotName = nil; return false end
		iconSlotName = name
		if not CreateFrame then return false end
		iconOverlay = CreateFrame('Frame', 'CPEQIconOverlay', UIParent)
		iconOverlay:SetPoint('CENTER', slot, 'CENTER')
		iconOverlay:SetSize(32, 32)
		if iconOverlay.SetFrameStrata then iconOverlay:SetFrameStrata('MEDIUM') end
		if iconOverlay.EnableMouse then iconOverlay:EnableMouse(true) end
		if iconOverlay.CreateTexture then
			iconTexture = iconOverlay:CreateTexture(nil, 'ARTWORK')
			iconTexture:SetAllPoints(iconOverlay)
		end
		if iconOverlay.CreateFontString then
			iconKeyText = iconOverlay:CreateFontString(nil, 'OVERLAY')
			if iconKeyText then
				iconKeyText:SetPoint('BOTTOMRIGHT', iconOverlay, 'BOTTOMRIGHT', 2, -2)
				iconKeyText:SetText('Y')
			end
		end
		iconOverlay:SetScript('OnEnter', function(self) showIconTooltip(self) end)
		iconOverlay:SetScript('OnLeave', hideIconTooltip)
		iconOverlay:Show()
	end
	return true
end

-- Refresh the overlay texture + source. OUT OF COMBAT only: the overlay is an
-- insecure frame anchored to a secure ConsolePort slot, so we do not re-anchor
-- in combat. Icons therefore update after combat ends.
local function refreshIcon()
	if inCombat() then pending = true; return false end
	if not ensureIconOverlay() then
		iconSource, iconTextureID, iconItemID, iconSpellID = 'none', nil, nil, nil
		return false
	end

	local src, tex, itemID, spellID
	local useExtra = (db.extra == 'on')
		or (db.extra == 'auto' and extraActionShown())
	if useExtra then
		tex = extraActionTexture()
		if tex then src = 'extra' end
	end
	if not tex and db.mode == 'spell' and db.spell then
		spellID = tonumber(db.spell.id)
		tex = spellTexture(spellID)
		if tex then src = 'spell' end
	end
	if not tex and currentItem then
		itemID = tonumber(tostring(currentItem):match('(%d+)'))
		tex = itemTexture(currentItem)
		if tex then src = 'item' end
	end

	if tex then
		iconSource, iconTextureID = src or 'none', tex
		iconItemID, iconSpellID = itemID, spellID
		if iconTexture then iconTexture:SetTexture(tex) end
		iconOverlay:Show()
	else
		iconSource, iconTextureID, iconItemID, iconSpellID = 'none', nil, nil, nil
		if iconTexture then iconTexture:SetTexture(nil) end
		iconOverlay:Hide()
	end
	return true
end

-- The PAD4 override is OUR OWN. Clear anything our button owned before, then
-- bind only the configured key -- this removes the old ALT-PAD4 override when
-- the default PAD4 is used. '/cpsmart bind off' clears our overrides and does
-- not re-add any key, so the game's / ConsolePort's / ExtraQuestButton's own
-- bindings take over again (we never edit those bindings ourselves).
local function bindingKey()
	if db.bindMode == 'alt' then return 'ALT-PAD4' end
	return 'PAD4'
end
M.GetBindingKey = bindingKey

local function applyBinding()
	if not button then return false end
	if ClearOverrideBindings then pcall(ClearOverrideBindings, button) end
	if db.bindMode == 'off' then return true end
	if SetOverrideBindingClick then
		SetOverrideBindingClick(button, true, bindingKey(), BUTTON_NAME)
	end
	return true
end

-- ConsolePort rewrites gamepad bindings itself (Controller/Layers.lua calls
-- SetOverrideBindingClick on its own proxy) and watches the SetOverrideBinding*
-- family with hooksecurefunc (Controller/Input.lua). Either can overwrite or
-- reset our PAD4 override after we set it, so a hook schedules ONE deferred
-- re-apply. The flags are the recursion guard: our own SetOverrideBindingClick
-- fires the hook too, and without them the hook and apply would ping-pong.
local reapplyScheduled = false
local reapplyActive = false
local reapplyCount = 0
local lastReapplyAt = 0
local hookInstalled = false

local function nowSeconds()
	if type(GetTime) == 'function' then
		local ok, t = pcall(GetTime)
		if ok and type(t) == 'number' then return t end
	end
	return 0
end

local function runReapply()
	reapplyScheduled = false
	if reapplyActive then return end
	if not button then return end
	if inCombat() then pending = true; return end
	reapplyActive = true
	applyBinding()
	reapplyActive = false
	reapplyCount = reapplyCount + 1
	lastReapplyAt = nowSeconds()
end

local function scheduleReapply()
	if not button or db.bindMode == 'off' then return false end
	if reapplyActive or reapplyScheduled then return false end
	reapplyScheduled = true
	if C_Timer and C_Timer.After then
		C_Timer.After(0, runReapply)
	else
		runReapply()
	end
	return true
end
M.ReapplyBinding = function() return scheduleReapply() end

local function installBindingHook()
	if hookInstalled then return end
	if type(hooksecurefunc) ~= 'function' then return end
	hookInstalled = true
	for _, name in ipairs({ 'SetOverrideBindingClick', 'SetOverrideBinding' }) do
		pcall(hooksecurefunc, name, function()
			-- Guard: ignore the call we made ourselves.
			if reapplyActive or reapplyScheduled then return end
			scheduleReapply()
		end)
	end
end

-- READ-ONLY: what the client currently resolves for the bound key, whether that
-- is our button, and the last re-apply bookkeeping. Nothing here writes.
local function readBindingAction(key)
	local f = rawget(_G, 'GetBindingAction')
	if type(f) ~= 'function' then return nil end
	local ok, action = pcall(f, key)
	if not ok or action == nil then return nil end
	return tostring(action)
end

local function readBindingKey(action)
	local f = rawget(_G, 'GetBindingKey')
	if type(f) ~= 'function' then return nil end
	local ok, key = pcall(f, action)
	if not ok or key == nil then return nil end
	return tostring(key)
end

-- READ-ONLY diagnostic snapshot written to CPEQDB.diag. It records what the
-- addon currently intends to do and what the client reports; it never changes
-- the target, a binding, a macro, a CVar or a ConsolePort setting. Only the
-- latest values are kept (no history array). Every client read is pcall
-- guarded; a failure lands in CPEQDB.diag.errors (last 5) and never aborts the
-- snapshot.
refreshDiag = function()
	local d = db.diag
	if type(d) ~= 'table' then d = {}; db.diag = d end
	if type(d.errors) ~= 'table' then d.errors = {} end
	local mode = (db.mode == 'spell') and 'spell' or 'item'
	local key1 = (mode == 'spell') and 'macroSpell1' or 'macroItem1'
	local key2 = (mode == 'spell') and 'macroSpell2' or 'macroItem2'
	local function attr(key)
		if not button or type(button.GetAttribute) ~= 'function' then return nil end
		local ok, v = pcall(button.GetAttribute, button, key)
		if not ok then recordError(v); return nil end
		return v
	end
	local action = tryRead(rawget(_G, 'GetBindingAction'), 'PAD4')
	local altAction = tryRead(rawget(_G, 'GetBindingAction'), 'ALT-PAD4')
	local at = epochSeconds()
	if at == nil then at = nowSeconds() end
	local sp = db.spell
	d.version = M.Version
	-- Load stamps: loadedVersion/loadedAt identify the build that actually ran
	-- (they never change within a session); savedAt moves with every write.
	d.loadedVersion = M.Version
	d.loadedAt = diagLoadedAt
	d.savedAt = at
	d.at = at
	d.castmode = castModeName()
	d.anchor = db.anchor
	d.anchorSource = anchorSource
	d.step = attr('step')
	d.mode = mode
	d.macro1 = attr(key1)
	d.macro2 = attr(key2)
	d.item = currentItem
	d.spell = (type(sp) == 'table') and sp.name or nil
	d.bindingAction = action
	d.bindingMatch = (type(action) == 'string'
		and action:find(BUTTON_NAME, 1, true) ~= nil) or false
	d.bindingKeyAlt = altAction
	d.target = tryRead(rawget(_G, 'UnitExists'), 'target')
	d.targetHostile = tryRead(rawget(_G, 'UnitCanAttack'), 'player', 'target')
	d.softenemy = tryRead(rawget(_G, 'UnitExists'), 'softenemy')
	d.softinteract = tryRead(rawget(_G, 'UnitExists'), 'softinteract')
	d.mouseover = tryRead(rawget(_G, 'UnitExists'), 'mouseover')
	d.crosshairOwner = usingShared and 'shared(SoftTip)' or 'own'
	d.softTipFound = (rawget(_G, 'CPSoftTip') ~= nil)
	d.reapplies = reapplyCount
	d.lastReapply = lastReapplyAt
end

-- READ-ONLY mouse-hover snapshot. Records the frame under the cursor (and its
-- parent chain) so an unnamed button such as the follower-dungeon "dungeon
-- support" button can be identified from SavedVariables without typing any
-- command. Every read is pcall guarded and secret values are dropped; nothing
-- creates, moves, shows or hides a frame. Only string fields are compared and
-- written, so a value is re-stored only when its text actually changed.
local HOVER_FOCI_MAX = 5

local function hoverRead(fn, ...)
	if type(fn) ~= 'function' then return nil end
	local ok, a, b, c = pcall(fn, ...)
	if not ok then return nil end
	return a, b, c
end

local function hoverText(v)
	if type(v) ~= 'string' or v == '' then return nil end
	if not readable(v) then return nil end
	return v
end

local function frameLabel(f)
	if f == nil then return nil end
	local name = hoverText(hoverRead(f.GetName, f))
	if name then return name end
	local obj = hoverText(hoverRead(f.GetObjectType, f))
	return 'unnamed:' .. (obj or 'Frame')
end

local function hoverParentChain(f)
	local parts = {}
	local cur = f
	for _ = 1, 4 do -- the hovered frame plus three parent steps
		if cur == nil then break end
		local label = frameLabel(cur)
		local obj = hoverText(hoverRead(cur.GetObjectType, cur)) or 'Frame'
		parts[#parts + 1] = (label or 'unnamed:' .. obj) .. '(' .. obj .. ')'
		cur = hoverRead(cur.GetParent, cur)
	end
	if #parts == 0 then return nil end
	return table.concat(parts, '>')
end

local function hoverFociText()
	local getFoci = rawget(_G, 'GetMouseFoci')
	if type(getFoci) ~= 'function' then return nil end
	local list = hoverRead(getFoci)
	if type(list) ~= 'table' then return nil end
	local parts = {}
	for i = 1, math.min(#list, HOVER_FOCI_MAX) do
		local label = frameLabel(list[i])
		if label then parts[#parts + 1] = label end
	end
	if #parts == 0 then return nil end
	return table.concat(parts, ',')
end

local function hoverTooltipText()
	local tip = rawget(_G, 'GameTooltip')
	if tip == nil then return nil end
	if hoverRead(tip.IsShown, tip) ~= true then return nil end
	local fs = rawget(_G, 'GameTooltipTextLeft1')
	if fs == nil then return nil end
	return hoverText(hoverRead(fs.GetText, fs))
end

local function setDiagText(d, key, value)
	if d[key] ~= value then d[key] = value end
end

-- The four hover keys must exist in the SavedVariables file even when nothing
-- is hovered. Lua drops nil assignments, so "no frame / no tooltip" is stored
-- as `false`; a string means a real value was read. force=true writes all four
-- unconditionally (no comparison); the 0.25 s poll compares.
local function hoverField(v)
	if v == nil then return false end
	return v
end

local function refreshHoverDiag(force)
	local d = db.diag
	if type(d) ~= 'table' then d = {}; db.diag = d end
	if type(d.errors) ~= 'table' then d.errors = {} end
	local focus = hoverRead(rawget(_G, 'GetMouseFocus'))
	local frame = hoverField(frameLabel(focus))
	local foci = hoverField(hoverFociText())
	local chain = hoverField(hoverParentChain(focus))
	local tip = hoverField(hoverTooltipText())
	if force then
		d.hoverFrame = frame
		d.hoverFoci = foci
		d.hoverParentChain = chain
		d.hoverTooltip = tip
	else
		setDiagText(d, 'hoverFrame', frame)
		setDiagText(d, 'hoverFoci', foci)
		setDiagText(d, 'hoverParentChain', chain)
		setDiagText(d, 'hoverTooltip', tip)
	end
end

local function bindingDiag()
	local key = (db.bindMode == 'off') and 'PAD4' or bindingKey()
	local action = readBindingAction(key) or 'none'
	local match = 'unknown'
	if action ~= 'none' then
		match = action:find(BUTTON_NAME, 1, true) and 'yes' or 'no'
	end
	local shown, enabled = 'none', 'none'
	if button and type(button.IsShown) == 'function' then
		local ok, v = pcall(button.IsShown, button)
		if ok then shown = tostring(v == true) end
	end
	if button and type(button.IsEnabled) == 'function' then
		local ok, v = pcall(button.IsEnabled, button)
		if ok then enabled = tostring(v == true) end
	end
	local typeAttr = button and button:GetAttribute('type') or 'none'
	local stepAttr = button and button:GetAttribute('step') or 'none'
	local macro = button and button:GetAttribute('macrotext') or nil
	macro = macro and tostring(macro):gsub('\n', '|n') or 'none'
	if #macro > 60 then macro = macro:sub(1, 60) .. '...' end
	local age = 'none'
	if lastReapplyAt > 0 then
		local t = nowSeconds()
		age = ('%.1fs'):format((t > 0 and t or lastReapplyAt) - lastReapplyAt)
	end
	local hint
	if match == 'yes' then
		hint = 'our button is the PAD4 target'
	elseif match == 'no' then
		hint = 'another addon overwrote PAD4; try /cpsmart bind alt or report this line'
	else
		hint = 'cannot read the binding action on this client'
	end
	return table.concat({
		('CPEQ bind: mode=%s key=%s action=%s match=%s extraKey=%s'):format(
			tostring(db.bindMode), key, action, match,
			tostring(readBindingKey('EXTRAACTIONBUTTON1') or 'none')),
		('CPEQ bind: button=%s shown=%s enabled=%s type=%s step=%s macrotext=%s'):format(
			BUTTON_NAME, shown, enabled, tostring(typeAttr), tostring(stepAttr), macro),
		('CPEQ bind: reapplies=%d lastReapply=%s crosshair=%s'):format(
			reapplyCount, age, usingShared and 'shared(SoftTip)' or 'own'),
		'CPEQ bind: hint=' .. hint,
	}, '\n')
end
M.BindingDiag = bindingDiag

-- Factor the secure wiring so it can be re-applied on regen WITHOUT wrapping
-- twice (which would stack two PRE preBodies and corrupt the step sequence).
local function applyWiring()
	if not button then return end
	if not wrapped and SecureHandlerWrapScript then
		SecureHandlerWrapScript(button, 'OnClick', header, PRE)
		wrapped = true
	end
	applyBinding()
end

local function stampCurrent()
	if not button or inCombat() then return end
	refreshItemMacro()
	button:SetAttribute('mode', db.mode or 'item')
	if db.mode == 'spell' and db.spell then
		stampSpell(db.spell.id, db.spell.name)
	end
end

local function ensureButton()
	if button then return button end
	if inCombat() then pending = true; return nil end
	if not header then
		header = CreateFrame('Frame', 'CPEQHeader', nil, 'SecureHandlerBaseTemplate')
	end
	button = CreateFrame('Button', BUTTON_NAME, UIParent,
		'SecureActionButtonTemplate,SecureHandlerBaseTemplate')
	-- LeftButtonUp only: one click per press. Registering AnyUp (or both
	-- Down/Up) can deliver two clicks or none depending on the input path.
	button:RegisterForClicks('LeftButtonUp')
	-- The button is the override target, so it stays shown and enabled. A hidden
	-- protected button is not a reliable click target for override bindings.
	-- There is no texture/anchor, so "shown" costs nothing on screen; do NOT
	-- replace this with SetAlpha(0) + Hide.
	if button.Enable then pcall(button.Enable, button) end
	if button.Show then pcall(button.Show, button) end
	button:SetAttribute('type', 'macro')
	button:SetAttribute('step', 1)
	button:SetAttribute('mode', db.mode or 'item')
	applyWiring()
	stampCurrent()
	pending = false
	return button
end

local function setSpell(input)
	local id, name = resolveSpell(input)
	if not name or name == '' then
		say('CPEQ: unknown spell: ' .. tostring(input))
		return false
	end
	db.spell = { id = id, name = name }
	db.mode = 'spell'
	if button then
		if inCombat() then
			pending = true
		else
			button:SetAttribute('mode', 'spell')
			button:SetAttribute('step', 1)
			stampSpell(id, name)
			refreshIcon()
		end
	end
	say('CPEQ: spell mode -> ' .. name .. (id and (' (' .. id .. ')') or ''))
	return true
end

local function resetStep()
	if not button or inCombat() then return false end
	button:SetAttribute('step', 1)
	return true
end

-- Changing the anchor re-stamps secure attributes, so it is INSECURE: out of
-- combat only. In combat we persist the choice and set pending; the
-- PLAYER_REGEN_ENABLED handler re-stamps both modes from the new value.
local function setAnchor(value)
	local anchor = (value == 'target') and 'target' or 'cursor'
	db.anchor = anchor
	if button then
		if inCombat() then
			pending = true
		else
			stampCurrent()
		end
	end
	say('CPEQ: anchor -> ' .. anchor
		.. ((button and inCombat()) and ' (applies after combat)' or ''))
	return anchor
end

-- Changing the press-1 cast mode re-stamps macro1, so it is INSECURE like the
-- anchor: out of combat only; in combat persist + pending, re-stamp on regen.
local function setCastMode(value)
	local mode = (value == 'aim') and 'aim' or 'soft'
	db.castmode = mode
	if button then
		if inCombat() then
			pending = true
		else
			stampCurrent()
		end
	end
	say('CPEQ: castmode -> ' .. mode
		.. ((button and inCombat()) and ' (applies after combat)' or ''))
	return mode
end

-- READ-ONLY diagnostics. Nothing in this block sets a CVar or a setting.
local function numText(v)
	if type(v) ~= 'number' then return 'none' end
	return ('%.1f'):format(v)
end

local function cursorXY()
	local getter = rawget(_G, 'GetCursorPosition')
	if type(getter) ~= 'function' then return nil end
	local ok, x, y = pcall(function() return getter() end)
	if ok and type(x) == 'number' and type(y) == 'number' then return x, y end
	return nil
end

local function frameCenter(f)
	if not f then return nil end
	if type(f.GetCenter) == 'function' then
		local ok, x, y = pcall(function() return f:GetCenter() end)
		if ok and type(x) == 'number' and type(y) == 'number' then return x, y end
	end
	if type(f.GetLeft) == 'function' and type(f.GetRight) == 'function'
		and type(f.GetBottom) == 'function' and type(f.GetTop) == 'function' then
		local ok, l, r, b, t = pcall(function()
			return f:GetLeft(), f:GetRight(), f:GetBottom(), f:GetTop()
		end)
		if ok and l and r and b and t then return (l + r) / 2, (b + t) / 2 end
	end
	return nil
end

local function crosshairXY()
	local names = {
		'ConsolePort_CombatModeCrosshairFrame',
		'ConsolePortForeverModCrosshairFrame',
		'CPSoftTipFrame',
		'CPEQCrosshairFrame',
	}
	for _, name in ipairs(names) do
		local x, y = frameCenter(rawget(_G, name))
		if x then return x, y end
	end
	if M and M.CrosshairFrame then
		local x, y = frameCenter(M.CrosshairFrame)
		if x then return x, y end
	end
	return nil
end

local function cvarText(name)
	local getter = rawget(_G, 'GetCVar')
	if type(getter) ~= 'function' then return 'none' end
	local ok, v = pcall(function() return getter(name) end)
	if not ok or v == nil then return 'none' end
	return tostring(v)
end

local function diag()
	local cx, cy = cursorXY()
	local hx, hy = crosshairXY()
	local cur = cx and ('cur=' .. numText(cx) .. ',' .. numText(cy)) or 'cur=none'
	local xh = hx and ('xh=' .. numText(hx) .. ',' .. numText(hy)) or 'xh=none'
	local delta
	if cx and hx then
		delta = ('dx=%s dy=%s'):format(numText(cx - hx), numText(cy - hy))
	else
		delta = 'delta=none'
	end
	local settings = rawget(_G, 'ConsolePortSettings')
	local mac = 'mac=none'
	if type(settings) == 'table' and settings.mouseAlwaysCentered ~= nil then
		mac = 'mac=' .. tostring(settings.mouseAlwaysCentered)
	end
	local sp = db.spell or {}
	return table.concat({
		'CPEQ diag: ' .. cur .. ' ' .. xh .. ' ' .. delta,
		(' ctr=%s emu=%s ypos=%s %s'):format(
			cvarText('GamePadCursorCentering'),
			cvarText('GamePadCursorCenteredEmulation'),
			cvarText('CursorCenteredYPos'), mac),
		(' mode=%s castmode=%s step=%s item=%s spell=%s anchor=%s extra=%s xhair=%s crosshair=%s'):format(
			tostring(db.mode), castModeName(),
			button and tostring(button:GetAttribute('step')) or 'none',
			tostring(currentItem), tostring(sp.name), tostring(db.anchor),
			tostring(db.extra),
			db.xhair == false and 'off' or 'on',
			usingShared and 'shared(SoftTip)' or 'own'),
	}, '\n')
end

-- READ-ONLY unit probes for /cpsmart status. 'unknown' when the client API is
-- missing; these never change the target.
local function unitExistsText(unit)
	if type(UnitExists) ~= 'function' then return 'unknown' end
	local ok, v = pcall(UnitExists, unit)
	if not ok or type(v) ~= 'boolean' then return 'unknown' end
	return v and 'yes' or 'no'
end

local function unitHostileText(unit)
	local fn = rawget(_G, 'UnitCanAttack')
	if type(fn) == 'function' then
		local ok, v = pcall(fn, 'player', unit)
		if ok and type(v) == 'boolean' then return v and 'yes' or 'no' end
	end
	fn = rawget(_G, 'UnitIsEnemy')
	if type(fn) == 'function' then
		local ok, v = pcall(fn, 'player', unit)
		if ok and type(v) == 'boolean' then return v and 'yes' or 'no' end
	end
	return 'unknown'
end

-- First line of the stamped press-1 macro, for the status report.
local function macroHeadText()
	if not button then return 'none' end
	local key = (db.mode == 'spell') and 'macroSpell1' or 'macroItem1'
	local ok, text = pcall(button.GetAttribute, button, key)
	if not ok or type(text) ~= 'string' or text == '' then return 'none' end
	return (text:match('^[^\n]*') or 'none')
end

--------------------------------------------------------------------------------
-- CROSSHAIR (merged from ConsolePort_CombatModeCrosshair; local copy only)     --
--------------------------------------------------------------------------------
-- IMPORTANT: this section deliberately creates NO GameTooltip / tooltip frame.
-- ConsolePort already owns the soft-target tooltip; duplicating it here caused
-- two tooltips in-game. We ONLY draw the crosshair texture and recolor it from
-- the soft-target reaction events. Do not add a tooltip here.
local CROSSHAIR_SIZE = 64
local CROSSHAIR_ALPHA = 0.8
local STARTING_SCALE = 1
local ENDING_SCALE = 0.9
local SCALE_DURATION = 0.15
local CROSSHAIR_TEXTURE_BASE =
	'Interface\\AddOns\\ConsolePort_SmartExtraButton\\assets\\crosshairDefault'
local REACTION_COLORS = {
	hostile  = { 1, 0.2, 0.3, 1 },   -- red
	friendly = { 0, 1, 0.3, 0.8 },   -- green
	object   = { 1, 0.8, 0.2, 0.8 }, -- yellow
	base     = { 1, 1, 1, 0.5 },     -- white
}

local crosshairFrame, crosshairTexture, crosshairAnim, scaleAnim
local crosshairY = nil   -- cached Y fraction; set by InitCrosshair / y command
local crosshairScale = STARTING_SCALE

-- Same 0.6 fallback guard as the source addon: out-of-range / missing values
-- fall back instead of parking the crosshair off screen.
local function readCrosshairY()
	local v = safeCall(GetCVar, 'CursorCenteredYPos')
	local y = tonumber(v)
	if not y or y <= 0 or y > 1 then y = 0.6 end
	return y
end

local function getCrosshairYPos()
	local h = safeCall(GetScreenHeight)
	if type(h) ~= 'number' then h = 0 end
	return h * crosshairY
end

local function setCrosshairPosition(scale)
	if not crosshairFrame then return end
	crosshairFrame:SetPoint('CENTER', UIParent, 'BOTTOM', 0, getCrosshairYPos() / scale)
end

local function setCrosshairAppearance(state)
	if not crosshairTexture then return end
	local c = REACTION_COLORS[state] or REACTION_COLORS.base
	-- base -> default texture; hostile / friendly / object -> -hit texture.
	local textureToUse = CROSSHAIR_TEXTURE_BASE
		.. (state == 'base' and '' or '-hit') .. '.blp'
	local reverseAnimation = (state == 'base')
	if crosshairAnim then
		crosshairAnim:SetScript('OnFinished', function()
			local targetScale = (state == 'base') and STARTING_SCALE or ENDING_SCALE
			crosshairScale = targetScale
			if crosshairFrame then crosshairFrame:SetScale(targetScale) end
			setCrosshairPosition(targetScale)
		end)
	end
	crosshairTexture:SetTexture(textureToUse)
	crosshairTexture:SetVertexColor(c[1], c[2], c[3], c[4])
	if crosshairAnim then crosshairAnim:Play(reverseAnimation) end
	-- Set position immediately for base state to avoid animation delay.
	if state == 'base' then
		crosshairScale = STARTING_SCALE
		if crosshairFrame then crosshairFrame:SetScale(STARTING_SCALE) end
		setCrosshairPosition(STARTING_SCALE)
	end
end

local function handleCrosshairReaction(target)
	-- In shared mode ConsolePort_SoftTip owns the frame and recolors it from its
	-- own soft-target events. Do not duplicate that logic here.
	if usingShared then return end
	local exists = safeCall(UnitExists, target)
	local guid = safeCall(UnitGUID, target)
	local reaction = safeCall(UnitReaction, 'player', target)
	local isHostile = reaction and reaction <= 4
	local isFriendly = reaction and reaction >= 5
	local isObject = safeCall(UnitIsGameObject, target)
	local state = 'base'
	if exists and guid then
		state = isHostile and 'hostile' or (isFriendly and 'friendly' or 'base')
	elseif isObject then
		state = 'object'
	end
	setCrosshairAppearance(state)
end

-- Shared crosshair. When ConsolePort_SoftTip is installed it OWNS the crosshair;
-- this addon acquires the same frame instead of creating CPEQCrosshairFrame, so
-- two crosshairs are never drawn. Load order is handled by adoptShared on
-- ADDON_LOADED: a late SoftTip makes us hide our own frame and acquire the
-- shared one. Without SoftTip the previous local crosshair is used unchanged.
local function softTipApi()
	local api = rawget(_G, 'CPSoftTip')
	if type(api) == 'table'
		and type(api.AcquireCrosshair) == 'function'
		and type(api.ReleaseCrosshair) == 'function' then
		return api
	end
	return nil
end
M.GetSoftTip = softTipApi

local function isSharedCrosshair()
	return usingShared
end
M.IsCrosshairShared = isSharedCrosshair

local function releaseShared()
	if not usingShared then return false end
	local api = sharedOwner or softTipApi()
	usingShared = false
	sharedOwner = nil
	if api then pcall(api.ReleaseCrosshair, api, SHARE_KEY) end
	return true
end

local function adoptShared(api)
	api = api or softTipApi()
	if not api then return false end
	if usingShared then return true end
	usingShared = true
	sharedOwner = api
	-- Our own frame, if an earlier load order already built it, must go away.
	if crosshairFrame then
		crosshairFrame:Hide()
		if crosshairTexture then crosshairTexture:Hide() end
	end
	if db.xhair ~= false then
		pcall(api.AcquireCrosshair, api, SHARE_KEY)
	end
	return true
end
M.AdoptSoftTipCrosshair = function() return adoptShared() end
M.ReleaseSoftTipCrosshair = releaseShared

-- Toggle persisted in OUR CPEQDB. No CVar / ConsolePort write here.
-- Shared mode: the toggle releases / re-acquires our claim on SoftTip's
-- crosshair; SoftTip still draws it for its own claim while it is enabled.
local function setCrosshairEnabled(enabled)
	local on = enabled and true or false
	db.xhair = on
	if usingShared then
		local api = sharedOwner or softTipApi()
		if api then
			if on then
				pcall(api.AcquireCrosshair, api, SHARE_KEY)
			else
				pcall(api.ReleaseCrosshair, api, SHARE_KEY)
			end
		end
		if crosshairFrame and not on then
			crosshairFrame:Hide()
			if crosshairTexture then crosshairTexture:Hide() end
		end
		return on
	end
	if crosshairFrame then
		if on then
			crosshairFrame:Show()
			if crosshairTexture then crosshairTexture:Show() end
		else
			crosshairFrame:Hide()
			if crosshairTexture then crosshairTexture:Hide() end
		end
	end
	return on
end

local function initCrosshair()
	if usingShared then return nil end
	if crosshairFrame then return crosshairFrame end
	if not CreateFrame then return nil end
	crosshairY = readCrosshairY()
	crosshairFrame = CreateFrame('Frame', 'CPEQCrosshairFrame', UIParent)
	if crosshairFrame.CreateTexture then
		crosshairTexture = crosshairFrame:CreateTexture(nil, 'OVERLAY')
	end
	if crosshairFrame.CreateAnimationGroup then
		crosshairAnim = crosshairFrame:CreateAnimationGroup()
		if crosshairAnim and crosshairAnim.CreateAnimation then
			scaleAnim = crosshairAnim:CreateAnimation('Scale')
		end
	end
	if scaleAnim then
		scaleAnim:SetDuration(SCALE_DURATION)
		scaleAnim:SetScaleFrom(STARTING_SCALE, STARTING_SCALE)
		scaleAnim:SetScaleTo(ENDING_SCALE, ENDING_SCALE)
		scaleAnim:SetSmoothProgress(SCALE_DURATION)
		scaleAnim:SetSmoothing('IN_OUT')
	end
	if crosshairTexture then
		crosshairTexture:SetAllPoints(crosshairFrame)
		crosshairTexture:SetBlendMode('BLEND')
	end
	crosshairFrame:SetFrameStrata('LOW')
	crosshairFrame:SetPoint('CENTER', UIParent, 'BOTTOM', 0, getCrosshairYPos())
	crosshairFrame:SetSize(CROSSHAIR_SIZE, CROSSHAIR_SIZE)
	crosshairFrame:SetAlpha(CROSSHAIR_ALPHA)
	crosshairScale = STARTING_SCALE
	crosshairFrame:SetScale(STARTING_SCALE)
	setCrosshairAppearance('base')
	return crosshairFrame
end

-- /cpeq y writes ONLY the already-approved CursorCenteredYPos CVar and
-- repositions immediately. Never touches any other CVar or ConsolePort setting.
local function setCrosshairY(value)
	local n = tonumber(value)
	if not n or n < 0.01 or n > 0.99 then
		say('CPEQ: usage: /cpeq y <0.01..0.99>')
		return false
	end
	if SetCVar then SetCVar('CursorCenteredYPos', tostring(n)) end
	crosshairY = n
	setCrosshairPosition(crosshairScale or STARTING_SCALE)
	say('CPEQ: CursorCenteredYPos -> ' .. tostring(n))
	return true
end

local function slash(msg)
	local cmd, rest = tostring(msg or ''):match('^(%S+)%s*(.-)$')
	cmd = (cmd or ''):lower()
	if cmd == 'spell' then
		if rest and rest ~= '' then
			setSpell(rest)
		else
			say('CPEQ: usage: /cpeq spell <name|id>')
		end
	elseif cmd == 'item' then
		db.mode = 'item'
		if button and not inCombat() then
			button:SetAttribute('mode', 'item')
			button:SetAttribute('step', 1)
		else
			pending = true
		end
		refreshItemMacro()
		refreshIcon()
		say('CPEQ: item mode')
	elseif cmd == 'reset' then
		if resetStep() then
			say('CPEQ: step reset')
		else
			say('CPEQ: cannot reset while in combat')
		end
	elseif cmd == 'status' then
		local sp = db.spell or {}
		if isAddonLoaded('ExtraQuestButton') then eqbLoaded = true end
		local anchorText = tostring(db.anchor) .. (anchorWasMigrated and ' (migrated)' or '')
		local iconSlotText = iconSlotName or 'missing'
		local line = ('CPEQ: mode=%s castmode=%s spell=%s(id=%s) item=%s itemSource=%s extraQuestButton=%s step=%s binding=%s anchor=%s xhair=%s ypos=%s extra=%s iconSlot=%s iconSource=%s iconTexture=%s icon=%s crosshair=%s'):format(
			tostring(db.mode), castModeName(), tostring(sp.name), tostring(sp.id),
			tostring(currentItem or 'none'), tostring(currentSource),
			eqbLoaded and 'loaded' or 'absent',
			button and tostring(button:GetAttribute('step')) or 'none',
			db.bind and (db.bindMode == 'alt' and 'ALT-PAD4' or 'PAD4') or 'off',
			anchorText,
			db.xhair == false and 'off' or 'on',
			cvarText('CursorCenteredYPos'),
			tostring(db.extra),
			iconSlotText, tostring(iconSource), tostring(iconTextureID or 'none'),
			db.icon and 'on' or 'off',
			usingShared and 'shared(SoftTip)' or 'own')
		local targetLine = ('CPEQ cast: castmode=%s target exists=%s target hostile=%s softenemy exists=%s macro1=%s'):format(
			castModeName(), unitExistsText('target'), unitHostileText('target'),
			unitExistsText('softenemy'), macroHeadText())
		say(line .. ' macro conditional=extrabar\n' .. targetLine .. '\n' .. diag())
	elseif cmd == 'anchor' then
		local a = tostring(rest or ''):lower():match('^%s*(.-)%s*$') or ''
		if a == 'cursor' or a == 'target' then
			setAnchor(a)
		else
			say('CPEQ: usage: /cpeq anchor cursor|target')
		end
	elseif cmd == 'castmode' then
		local v = tostring(rest or ''):lower():match('^%s*(.-)%s*$') or ''
		if v == 'soft' or v == 'aim' then
			setCastMode(v)
		else
			say('CPEQ: usage: /cpsmart castmode soft|aim')
		end
	elseif cmd == 'target' then
		setAnchor('target')
	elseif cmd == 'extra' then
		local v = tostring(rest or ''):lower():match('^%s*(.-)%s*$') or ''
		if v == 'auto' or v == 'on' or v == 'off' then
			db.extra = v
			if button and inCombat() then
				pending = true
				say('CPEQ: extra -> ' .. v .. ' (applies after combat)')
			else
				stampCurrent()
				refreshIcon()
				say('CPEQ: extra -> ' .. v)
			end
		else
			say('CPEQ: usage: /cpeq extra auto|on|off')
		end
	elseif cmd == 'bind' then
		local v = tostring(rest or ''):lower():match('^%s*(.-)%s*$') or ''
		-- 'on'/'off' stay as aliases for the old boolean command.
		if v == 'on' then v = 'pad4' end
		if v == 'pad4' or v == 'alt' or v == 'off' then
			db.bindMode = v
			db.bind = (v ~= 'off')
			if button and inCombat() then
				pending = true
				say('CPEQ: bind ' .. v .. ' (applies after combat)')
			else
				applyWiring()
				say('CPEQ: bind ' .. v .. ' (' .. (v == 'off' and 'released' or bindingKey()) .. ')')
			end
		elseif v == '' then
			say(bindingDiag())
		else
			say('CPEQ: usage: /cpsmart bind pad4|alt|off')
			say(bindingDiag())
		end
	elseif cmd == 'icon' then
		local v = tostring(rest or ''):lower():match('^%s*(.-)%s*$') or ''
		if v == 'on' or v == 'off' then
			db.icon = (v == 'on')
			if not db.icon and iconOverlay then iconOverlay:Hide() end
			refreshIcon()
			say('CPEQ: icon ' .. v)
		else
			say('CPEQ: usage: /cpeq icon on|off')
		end
	elseif cmd == 'xhair' then
		local v = tostring(rest or ''):lower():match('^%s*(.-)%s*$') or ''
		if v == 'on' or v == 'off' then
			setCrosshairEnabled(v == 'on')
		else
			say('CPEQ: usage: /cpeq xhair on|off')
		end
	elseif cmd == 'y' then
		setCrosshairY(rest)
	elseif cmd == 'diag' or cmd == 'cursor' then
		-- Diagnostic alias only: /cpeq cursor prints read-only diagnostics,
		-- it does NOT set the anchor. Use /cpeq anchor cursor for that.
		say(diag())
	elseif cmd == 'dump' then
		-- Compact read-only summary of CPEQDB.diag (max 10 lines).
		local d = db.diag
		if type(d) ~= 'table' or d.at == nil then
			say('CPEQ dump: no diag snapshot yet')
		else
			local function oneLine(v)
				if v == nil or v == false then return 'none' end
				return tostring(v):gsub('\n', '|n')
			end
			local errs = d.errors or {}
			local lastErr = errs[#errs]
			local lines = {
				('CPEQ dump: v=%s at=%s mode=%s castmode=%s step=%s anchor=%s(%s)'):format(
					tostring(d.version), tostring(d.at), tostring(d.mode),
					tostring(d.castmode), tostring(d.step), tostring(d.anchor),
					tostring(d.anchorSource)),
				'CPEQ dump: macro1=' .. oneLine(d.macro1),
				'CPEQ dump: macro2=' .. oneLine(d.macro2),
				('CPEQ dump: item=%s spell=%s'):format(
					tostring(d.item), tostring(d.spell)),
				('CPEQ dump: bind PAD4=%s match=%s alt=%s'):format(
					tostring(d.bindingAction), tostring(d.bindingMatch),
					tostring(d.bindingKeyAlt)),
				('CPEQ dump: target=%s hostile=%s softenemy=%s softinteract=%s mouseover=%s'):format(
					tostring(d.target), tostring(d.targetHostile),
					tostring(d.softenemy), tostring(d.softinteract),
					tostring(d.mouseover)),
				('CPEQ dump: crosshair=%s softTip=%s reapplies=%s lastReapply=%s'):format(
					tostring(d.crosshairOwner), tostring(d.softTipFound),
					tostring(d.reapplies), tostring(d.lastReapply)),
				('CPEQ dump: hover=%s chain=%s'):format(
					oneLine(d.hoverFrame), oneLine(d.hoverParentChain)),
				('CPEQ dump: errors=%d last=%s'):format(
					#errs, lastErr and tostring(lastErr.msg) or 'none'),
			}
			say(table.concat(lines, '\n'))
		end
	elseif cmd == 'cvars' then
		-- Read-only report: current vs wanted values and whether this session
		-- wrote them. Never calls SetCVar itself.
		local function wrote(name)
			for _, w in ipairs(lastCVarWrites) do
				if w.name == name then return 'yes' end
			end
			return 'no'
		end
		say(('CPEQ cvars: emu=%s(want=%s,wrote=%s) ypos=%s(want=%s,wrote=%s)')
			:format(cvarText('GamePadCursorCenteredEmulation'), WANT_CENTER_EMULATION,
				wrote('GamePadCursorCenteredEmulation'),
				cvarText('CursorCenteredYPos'), WANT_CROSSHAIR_Y,
				wrote('CursorCenteredYPos')))
	else
		say('CPEQ: /cpeq spell <name|id> | item | reset | status | diag | dump | cvars |'
			.. ' anchor cursor|target | target | castmode soft|aim | extra auto|on|off |'
			.. ' bind [pad4|alt|off] |'
			.. ' icon on|off | xhair on|off | y <0.01..0.99>')
	end
end

local function ensureEvents()
	if events then return events end
	events = CreateFrame('Frame', 'CPEQEvents')
	events:RegisterEvent('PLAYER_LOGIN')
	events:RegisterEvent('QUEST_LOG_UPDATE')
	events:RegisterEvent('QUEST_ACCEPTED')
	events:RegisterEvent('QUEST_TURNED_IN')
	events:RegisterEvent('ADDON_LOADED')
	events:RegisterEvent('ZONE_CHANGED')
	events:RegisterEvent('PLAYER_REGEN_ENABLED')
	events:RegisterEvent('ACTIONBAR_UPDATE_STATE')
	events:RegisterEvent('SPELLS_CHANGED')
	events:RegisterEvent('PLAYER_ENTERING_WORLD')
	-- Soft-target events for the merged crosshair. Reused on OUR event frame;
	-- no second (unnamed) event frame is created for the crosshair.
	events:RegisterEvent('PLAYER_SOFT_ENEMY_CHANGED')
	events:RegisterEvent('PLAYER_SOFT_INTERACT_CHANGED')
	events:RegisterEvent('PLAYER_TARGET_CHANGED')
	-- First PLAYER_ENTERING_WORLD of this session (login or /reload): its
	-- snapshot is forced, unlike later zone-load PEWs.
	local firstWorld = true
	local function handleEvent(_, event, arg1)
		if event == 'PLAYER_SOFT_ENEMY_CHANGED'
			or event == 'PLAYER_SOFT_INTERACT_CHANGED' then
			refreshDiag()
			if db.xhair == false then return end
			handleCrosshairReaction(event == 'PLAYER_SOFT_ENEMY_CHANGED'
				and 'softenemy' or 'softinteract')
			return
		end
		if event == 'PLAYER_TARGET_CHANGED' then
			refreshDiag()
			return
		end
		if event == 'ADDON_LOADED' then
			-- Our own ADDON_LOADED is the first moment every file of this addon
			-- is in place: force a full snapshot so the SavedVariables file can
			-- never keep showing an older build (loadedVersion is written even
			-- when no value changed).
			if arg1 == 'ConsolePort_SmartExtraButton' then
				refreshDiag()
				refreshHoverDiag(true)
			end
			-- Any ADDON_LOADED may be the moment ConsolePort_SoftTip appears
			-- after us. Adopt its crosshair then, so load order does not matter.
			if not usingShared and softTipApi() then
				adoptShared()
				if db.xhair == false then setCrosshairEnabled(false) end
			end
			-- ExtraQuestButton is optional. Only re-read it when it actually
			-- loads; never Enable/Load it ourselves.
			if arg1 == 'ExtraQuestButton' then
				eqbLoaded = true
				refreshItemMacro()
				refreshIcon()
			elseif arg1 == 'ConsolePort' then
				-- Slot frames may only exist after ConsolePort finishes loading,
				-- and ConsolePort rewrites gamepad bindings in that window.
				refreshIcon()
				scheduleReapply()
			end
			return
		end
		if event == 'ACTIONBAR_UPDATE_STATE' or event == 'SPELLS_CHANGED'
			or event == 'PLAYER_ENTERING_WORLD' then
			local firstWorldNow = false
			if event == 'PLAYER_ENTERING_WORLD' then
				scheduleReapply()
				-- The first PLAYER_ENTERING_WORLD of this session is the one
				-- that follows login or /reload: force a full snapshot there.
				if firstWorld then
					firstWorld = false
					firstWorldNow = true
				end
			end
			refreshIcon()
			refreshDiag()
			if firstWorldNow then refreshHoverDiag(true) end
			return
		end
		if event == 'PLAYER_REGEN_ENABLED' then
			-- Re-apply deferred targeting CVars before clearing `pending`.
			applyTargetingCVars()
			ensureButton()
			applyWiring()
			if button then button:SetAttribute('step', 1) end
			stampCurrent()
			refreshIcon()
			pending = false
			scheduleReapply()
			refreshDiag()
			return
		end
		if event == 'PLAYER_LOGIN' then
			-- Re-assert after a fresh login in case load order differs.
			applyTargetingCVars()
			refreshItemMacro()
			refreshIcon()
			-- Forced full snapshot on login (no value comparison).
			refreshDiag()
			refreshHoverDiag(true)
			return
		end
		-- Quest changes / ZONE_CHANGED: re-read the quest item out of combat
		-- only (refreshItemMacro defers in combat). Zone changes also re-apply
		-- the key override because load/zone transitions can reset bindings.
		if event == 'ZONE_CHANGED' or event == 'ZONE_CHANGED_INDOORS'
			or event == 'ZONE_CHANGED_NEW_AREA' then
			scheduleReapply()
		end
		refreshItemMacro()
		refreshIcon()
	end

	-- Existing event dispatch is pcall-guarded (no global error handler is
	-- replaced): a failure is recorded in CPEQDB.diag.errors and posted to chat
	-- so it is visible without a taint trace.
	events:SetScript('OnEvent', function(frame, event, arg1)
		local ok, err = pcall(handleEvent, frame, event, arg1)
		if not ok then
			recordError('event ' .. tostring(event) .. ': ' .. tostring(err))
			say('CPEQ: event ' .. tostring(event) .. ' failed: ' .. tostring(err))
		end
	end)
	-- 30 s polling keeps the snapshot fresh when no watched event fires.
	-- OnUpdate only accumulates numbers and reads the same state.
	local diagElapsed = 0
	local hoverElapsed = 0
	events:SetScript('OnUpdate', function(_, elapsed)
		local dt = tonumber(elapsed) or 0
		diagElapsed = diagElapsed + dt
		if diagElapsed >= 30 then
			diagElapsed = 0
			refreshDiag()
		end
		-- Hover state changes with the cursor, so refresh it cheaply every
		-- 0.25 s. The table is only written when the text differs.
		hoverElapsed = hoverElapsed + dt
		if hoverElapsed >= 0.25 then
			hoverElapsed = 0
			refreshHoverDiag()
		end
	end)
end

ensureEvents()
ensureButton()
installBindingHook()
applyTargetingCVars()
-- Crosshair: share ConsolePort_SoftTip's frame when it is already loaded,
-- otherwise build and own our own (previous behavior). A SoftTip that loads
-- later is picked up by the ADDON_LOADED handler.
if softTipApi() then adoptShared() end
initCrosshair()
if db.xhair == false then setCrosshairEnabled(false) end
-- Icon overlay last: it needs currentItem/mode from the initial stamp.
refreshIcon()
-- First snapshot so CPEQDB.diag exists before any watched event fires.
refreshDiag()
-- Forced first hover record: the four keys exist even with nothing hovered.
refreshHoverDiag(true)

M.PRE = PRE
M.EnsureButton = ensureButton
M.SetSpell = setSpell
M.RefreshItemMacro = refreshItemMacro
M.GetButton = function() return button end
M.GetDB = function() return db end
M.GetHeader = function() return header end
M.GetItemSource = function() return currentSource end
M.SetInCombat = function(v) inCombatOverride = v end
M.ResetStep = resetStep
M.IsPending = function() return pending end
M.slash = slash
M.Diag = diag
M.RefreshDiag = function() refreshDiag() end
M.RefreshHoverDiag = function() refreshHoverDiag() end
M.GetDiag = function() return db.diag end
M.SetAnchor = setAnchor
M.SetCastMode = setCastMode
M.GetCastMode = castModeName
M.ApplyCVars = applyTargetingCVars
M.GetCVarWrites = function() return lastCVarWrites end
-- Crosshair test handles (merged child addon).
M.InitCrosshair = initCrosshair
M.GetCrosshair = function() return crosshairFrame end
M.SetCrosshairEnabled = setCrosshairEnabled
M.SetCrosshairY = setCrosshairY
-- Crossbar icon overlay test handles.
M.RefreshIcon = refreshIcon
M.GetIconOverlay = function() return iconOverlay end
M.GetIconState = function()
	return iconSlotName, iconSource, iconTextureID
end

_G.SLASH_CPEQ1 = '/cpeq'
_G.SLASH_CPSMART1 = '/cpsmart'
_G.SLASH_CPSMART2 = '/cpsb'
_G.SlashCmdList = _G.SlashCmdList or {}
_G.SlashCmdList.CPEQ = slash
_G.SlashCmdList.CPSMART = slash

return M
