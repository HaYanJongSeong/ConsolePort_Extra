-- ConsolePort Extra — Core module (0.13.0 structural split)
-- Bootstrap, shared state (ns.S), CPEQDB cache, macros, CVar guard,
-- diagnostics, CP settings glue, slash root dispatch, event registration.
-- Smart module of the merged addon (SoftTip.lua + FishAssist.lua load after
-- this file; all three receive the same ... addon name). Owns ONE smart secure button; the player binds it
-- in-game (Keybindings / macro) to Y (PAD4) or any other key.
-- Folder/file/toc title are ConsolePort_SmartExtraButton; the internal
-- descriptors stay CPEQ (CPEQ* globals, CPEQDB SavedVariables) so saved data and
-- the in-game command family keep working. The folder/file name is the addon
-- identity; CPEQ is only the internal prefix.
-- The button is clicked with /click CPEQButton (or a macro bound in-game), so
-- the same press can do two-stage ground targeting:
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
--     Item mode uses the same four-line order with /use. Since 0.9.4 there is
--     NO '/click' fallback in macrotext: with no resolved item/spell the button
--     becomes a secure action button instead (see EXTRA ACTION below).
--   'aim': press 1 only starts targeting (previous behavior); press 2 casts.
--   Switch with /cpsmart castmode soft|aim. Ground-targeted spells that reject
--   @softenemy simply fall through to the bare /cast line -> normal aiming.
--
-- EXTRA ACTION (ExtraActionButton1) INTEGRATION -- 0.9.4:
--   Since WoW 11.0.2 a macro can NO LONGER /click another button from macrotext
--   (https://warcraft.wiki.gg/wiki/MACRO_click). The old
--   '/click ExtraActionButton1' prefix silently did nothing: Y reached us but
--   the eye-icon action never fired. CPEQButton now executes the action ITSELF
--   with protected type='action' / action=<id>, read read-only from
--   ExtraActionButton1.action, then CPAPI.ExtraActionButtonID, then 217.
--   Protected attributes are written OUT OF COMBAT only; in combat we defer
--   via `pending` and apply on PLAYER_REGEN_ENABLED. PRE never touches
--   type/action/macrotext in the action fallback state.
--   db.extra: 'auto' (default -- active native extra action wins),
--   'on' (always the action), 'off' (no action branch; item/spell only).
--   PRE also increments a READ-ONLY `debugClicks` counter on every click, so
--   /script print(CPEQButton:GetAttribute('debugClicks')) proves in-game that
--   Y reached this button. It affects no behaviour.
--
-- AUTO CANDIDATES (0.10.0):
--   Y can now cycle a READ-ONLY discovered list of quest items (full quest log
--   plus the watch list), active zone abilities not already on the action bar,
--   and the native extra action. collectCandidates() stores only in OUR CPEQDB
--   (candidates array + candidateIndex integer); no ConsolePort DB, binding or
--   CVar write is involved. `/cpsmart next` (alias `cycle`) advances the index
--   and stamps that candidate immediately out of combat (in combat: persist
--   the index + `pending`, apply on PLAYER_REGEN_ENABLED). A Y PRESS NEVER
--   advances the index -- cycling is command-only. db.mode is left untouched:
--   the secure 'mode' attribute alone selects the PRE macro family, so the
--   saved item/spell setting survives a cycle. Spells/items get plain /cast
--   and /use macros (no /click chaining); actions keep the type=action path
--   and the read-only debugClicks counter.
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
-- HARD RULE (user, amended 0.11.22): the ONLY ConsolePort settings this
--   addon writes are its OWN registered Smart* variables (Smart group),
--   through the public AddVariables registry + db callable accessor --
--   the FishAssist pilot pattern (CP API.lua AddVariables, CPAPI.LinkEnv,
--   Data datapoints). No other ConsolePort setting is read or written;
--   the legacy CPEQDB keys seed the registry ONCE (raw ConsolePortSettings
--   presence check) and afterwards the registry is the source of truth,
--   with the CPEQDB fields kept as the in-addon cache. Without ConsolePort
--   (or without AddVariables) every setting keeps working from CPEQDB
--   exactly as before. It creates its own frames, its own
--   SavedVariablesPerCharacter (CPEQDB), and ONE secure button.
--
-- BINDING RULE (0.9.0 incident): this addon NEVER writes key bindings.
--   0.8.0 called the client's binding-write APIs and a gamepad override. That
--   fought ConsolePort's own gamepad binding rewrite, so the in-game binding
--   set was reset when the client was force-closed (the disk copy survived).
--   Since 0.9.0 no binding write API is called at all:
--     * db.bindMode is always 'off' (forced on load); the old saved PAD4 value
--       (db.prevPad4) is deleted. 'off' now means "no SAVED binding is ever
--       written"; the key is borrowed at runtime instead (see 0.11.0 below).
--     * The button is CPEQButton; the player may still set Y (PAD4) themselves
--       in the game's Keybindings to '/click CPEQButton' (or a /click macro).
--     * /cpsmart bind prints GetBindingAction('PAD4'),
--       GetBindingAction('ALT-PAD4'), bindMode and the button name. With an
--       argument (pad4|alt|off) it only selects which key the 0.11.0 secure
--       snippet borrows; no saved binding is ever touched.
--   Do not reintroduce binding writes. The offline test suite asserts that the
--   source contains no binding-write API calls.
--
-- SECURE SNIPPET KEY BORROW (0.11.0, pattern borrowed from ExtraQuestButton,
-- p3lim -- ExtraQuestButton/addon.lua:23-58 / :97-130 / :234-246):
--   * ATTRIBUTE_HANDLER is stamped into the button's '_onattributechanged'
--     attribute; it only runs because the button now carries
--     'SecureHandlerStateTemplate, SecureHandlerAttributeTemplate' as well.
--   * While the button is SHOWING, the handler registers the borrowed key with
--     ConsolePort Layers' secure OVERRIDE claim, or the frame's own priority
--     override on versions without Layers, after checking GetBindingKey.
--   * While HIDDEN it releases that claim/override, revealing the prior binding.
--   * Frame-level SetBindingClick / ClearBindings are NOT the global binding
--     writers: SetBinding / SaveBindings / SetOverrideBindingClick /
--     ClearOverrideBindings are still never called anywhere in this file, so
--     the saved binding set can never be lost (0.9.0 incident stays fixed).
--   * A 'visible' state driver (ExtraQuestButton:120) hides the button while
--     the extra action bar or a pet battle is up, which is exactly when PAD4
--     must go back to the native EXTRAACTIONBUTTON1. db.bindParent picks the
--     borrowed key: 'PAD4' (default) | 'ALT-PAD4' | 'off'.
--   * The quest item / assigned spell is exposed as the DIRECT secure
--     attributes `item='item:<id>'` / `spell=<id>` (ExtraQuestButton
--     UpdateAttributes pattern). No '/click ExtraActionButton1' chain exists
--     (macro-to-button /click is blocked since 11.0.2).
--
-- GLOBAL MACROS (0.9.1): instead of binding keys, the addon creates two global
--   macros at load ONLY when they are absent: CPEQ_Y (/click CPEQButton) and
--   CPEQ_Clear (/cleartarget). Existing macros are never edited, so player edits
--   survive. The player drags them onto Y (PAD4), B (PAD2) or any slot in the
--   game's own UI. /cpsmart status shows each macro's creation status and
--   /cpsmart macros is a read-only summary. CreateMacro is pcall-guarded with
--   one chat warning and no retry loop. No binding API is involved.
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

local ADDON_NAME_ARG, ADDON_ENV_ARG = ...
local ns = rawget(_G, 'ConsolePortExtraSmartNS')
if type(ns) ~= 'table' then
	ns = (type(ADDON_ENV_ARG) == 'table') and ADDON_ENV_ARG or {}
	_G.ConsolePortExtraSmartNS = ns
end
ns.Core = ns.Core or {}
ns.Candidates = ns.Candidates or {}
ns.Actions = ns.Actions or {}
ns.Presentation = ns.Presentation or {}
if type(ns.S) ~= 'table' then ns.S = {} end
local S = ns.S
S.db = S.db or {}
S.lootRefresh = S.lootRefresh or { requested = {} }
S.currentSource = S.currentSource or 'fallback'
S.fallback = S.fallback or 'none'
S.bindingStamp = S.bindingStamp or 0
S.candidateActive = S.candidateActive or false
S.eqbLoaded = S.eqbLoaded or false
S.usingShared = S.usingShared or false
_G.CPEQDB = S.db

local M = {}
ns.M = M
M.Version = '0.13.18'
_G.CPEQ = M -- public API: _G.CPEQ.Version == M.Version (readable in-game)
local ADDON_NAME = ADDON_NAME_ARG or 'ConsolePort_SmartExtraButton'

-- The ONLY two game CVars this addon is allowed to write. Exact values were
-- verified in-game (see header comment). Do not add a third.
local WANT_CENTER_EMULATION = '1'
local WANT_CROSSHAIR_Y = '0.675'
local BUTTON_NAME = 'CPEQButton'
ns.Core.BUTTON_NAME = BUTTON_NAME
local DEFAULT_ACTION_ID = 217
ns.Core.DEFAULT_ACTION_ID = DEFAULT_ACTION_ID
S.actionId = S.actionId or DEFAULT_ACTION_ID
local lastCVarWrites = {} -- what applyTargetingCVars wrote on its last run
local cvarDrift = {}
local lootRefresh = S.lootRefresh
local cp = { ready = false, registered = false, callbacks = false, synced = false,
	head = '', main = '', sort = 0 }

local function resolveExtraActionId()
	local function valid(v)
		local n = tonumber(v)
		if n and n > 0 and n == math.floor(n) then return math.floor(n) end
		return nil
	end
	local f = rawget(_G, 'ExtraActionButton1')
	if f then
		if type(f.GetAttribute) == 'function' then
			local ok, v = pcall(f.GetAttribute, f, 'action')
			if ok then
				local id = valid(v)
				if id then return id end
			end
		end
		local ok, v = pcall(function() return f.action end)
		if ok then
			local id = valid(v)
			if id then return id end
		end
	end
	local cpapi = rawget(_G, 'CPAPI')
	if type(cpapi) == 'table' then
		local ok, v = pcall(function() return cpapi.ExtraActionButtonID end)
		if ok then
			local id = valid(v)
			if id then return id end
		end
	end
	return DEFAULT_ACTION_ID
end

local PRE = table.concat({
	"self:SetAttribute('debugClicks', (tonumber(self:GetAttribute('debugClicks')) or 0) + 1)",
	"if self:GetAttribute('state-visible') == 'hide' then self:SetAttribute('type', nil); self:SetAttribute('macrotext', nil); return end",
	"if self:GetAttribute('useAction') then self:SetAttribute('type', 'action'); return end",
	"local mode = self:GetAttribute('mode') or 'item'",
	"local s = self:GetAttribute('step') or 1",
	"local key = (mode == 'spell' and 'macroSpell' or 'macroItem') .. s",
	"local macro = self:GetAttribute(key)",
	"if not macro then self:SetAttribute('macrotext', nil); return end",
	"if mode == 'item' and self:GetAttribute('hasSecondary') then",
	"  local alt = self:GetAttribute('macroItemSecondary')",
	"  if alt then macro = macro .. '\\n' .. alt end",
	"end",
	"self:SetAttribute('type', 'macro')",
	"self:SetAttribute('macrotext', macro)",
	"self:SetAttribute('step', (s % 2) + 1)",
}, '\n')

-- 0.11.0 -- SECURE ATTRIBUTE SNIPPET (pattern borrowed from ExtraQuestButton,
-- p3lim: ExtraQuestButton/addon.lua:23-58 ATTRIBUTE_HANDLER).
--
-- This is the body of the button's '_onattributechanged' secure attribute. It
-- only runs when the frame carries SecureHandlerAttributeTemplate, so that
-- template is part of the button's template list (see ensureButton()).
--
-- ConsolePort 3.3.20 routes the bar through Layers at BASE. Use its secure
-- Claim/Release path (same as ConsolePort's Interact driver) so a bar refresh
-- does not displace us and NAV/MODAL still win. Older versions use the Retail
-- restricted frame method (first argument is boolean priority, not a slot).
-- Neither path writes saved bindings.
local ATTRIBUTE_HANDLER = [[
	local bindingParent, configured = %q, %q
	local layers = %s and self:GetFrameRef('CPEQLayers')
	local owner = layers and self:GetName()
	if name == 'binding-release' then
		if layers then
			layers:RunAttribute('Release', owner, configured)
		else
			self:ClearBindings()
		end
		return
	end
	if name ~= 'item' and name ~= 'spell' and name ~= 'useAction'
		and name ~= 'state-visible' and name ~= 'binding' then return end

	local item = self:GetAttribute('item')
	local spell = self:GetAttribute('spell')
	local useAction = self:GetAttribute('useAction')
	local active = (item ~= nil and item ~= '') or (spell ~= nil)
		or (useAction ~= nil and useAction ~= false)
	local visible = active and self:GetAttribute('state-visible') ~= 'hide'
	if visible then self:Show() else self:Hide() end

	if visible then
		local key1, key2 = GetBindingKey(bindingParent)
		if key1 == configured or key2 == configured then
			if layers then
				layers:RunAttribute('Claim', owner, 'OVERRIDE', configured, 'click', owner, 'LeftButton')
			else
				self:ClearBindings()
				self:SetBindingClick(true, configured, self, 'LeftButton')
			end
			return
		end
	end
	if layers then
		layers:RunAttribute('Release', owner, configured)
	else
		self:ClearBindings()
	end
]]

ns.Core.PRE = PRE
ns.Core.ATTRIBUTE_HANDLER = ATTRIBUTE_HANDLER

local function inCombat()
	if S.inCombatOverride ~= nil then return S.inCombatOverride end
	return (InCombatLockdown and InCombatLockdown()) or false
end

-- Persist the two targeting CVars so a full game restart keeps the cursor
-- hidden and the cast point on the crosshair. Only these two keys are ever
-- written; a matching value is left untouched. OUT OF COMBAT only: in combat
-- we defer via `S.pending` and retry on PLAYER_REGEN_ENABLED.
--
-- 0.11.3 (P7): ConsolePort writes the same pair out from under us.
--   Controller/Mouse.lua:396-400  Mouse:SetEnabled(true) ->
--     db:SetCVar('GamePadCursorCenteredEmulation', 0)
--   View/Cursors/Crosshair.lua:28  Crosshair:Move() reads CursorCenteredYPos
--   View/Cursors/SwingTimer.lua:133  same for the reticle
-- When that write lands, the cursor roams freely while the crosshair (and
-- SoftTip's reticle, which is placed from the same CVar) stays at 0.675 -- two
-- different units. ConsolePort_SoftTip's TooltipToken() resolves LT/RT
-- targeting with mouseover FIRST, so mouseover-first is only sound while
-- centered emulation is ON; with it OFF the soft token is the honest S.fallback
-- and the crosshair must not be trusted as the cursor. SoftTip owns that
-- decision and its file is out of scope here, so this addon only restores the
-- precondition (re-assert our two values) and reports the disagreement as
-- `cvarDrift=<name>:<cur>-><want>` instead of silently losing the alignment.
local MANAGED_CVARS = {
	['GamePadCursorCenteredEmulation'] = WANT_CENTER_EMULATION,
	['CursorCenteredYPos'] = WANT_CROSSHAIR_Y,
}

local function applyTargetingCVars()
	if not (GetCVar and SetCVar) then return end
	if inCombat() then S.pending = true; return end
	local writes = {}
	local function assertOne(name, want)
		if GetCVar(name) ~= want then
			SetCVar(name, want)
			writes[#writes + 1] = { name = name, value = want }
		end
	end
	assertOne('GamePadCursorCenteredEmulation', WANT_CENTER_EMULATION)
	assertOne('CursorCenteredYPos', WANT_CROSSHAIR_Y)
	lastCVarWrites = writes
	-- Both back on target: a drift recorded earlier is over.
	for name, want in pairs(MANAGED_CVARS) do
		if GetCVar(name) == want then cvarDrift[name] = nil end
	end
end

-- 0.11.3 (P7): CVAR_UPDATE for one of OUR two CVars. Any other CVar name is
-- returned from before a single read: the approved write set stays exactly two
-- keys, and a CVar we do not manage is never re-asserted, reported or touched.
-- Same value -> skip (our own write echoing back, or ConsolePort agreeing);
-- different value -> record the drift and put it back, deferring to
-- PLAYER_REGEN_ENABLED in combat (the existing `S.pending` path).
local function handleCVarDrift(name)
	local want = MANAGED_CVARS[name]
	if not want then return false end
	if not (GetCVar and SetCVar) then return false end
	local ok, cur = pcall(GetCVar, name)
	if not ok or cur == nil then return false end
	cur = tostring(cur)
	-- Same value: skip. A previously recorded drift is NOT cleared here -- the
	-- echo of our own SetCVar arrives with the matching value too, and clearing
	-- on it would erase the conflict before anyone could read it. Only a full
	-- applyTargetingCVars pass that finds agreement clears the record.
	if cur == want then return false end
	cvarDrift[name] = cur .. '->' .. want
	if inCombat() then
		S.pending = true
		return true
	end
	SetCVar(name, want)
	lastCVarWrites[#lastCVarWrites + 1] = { name = name, value = want }
	return true
end
M.HandleCVarDrift = handleCVarDrift

-- One line for /cpsmart status and /cpeq cvars: 'none', or one
-- '<name>:<cur>-><want>' entry per managed CVar (stable order).
local function cvarDriftBody()
	local parts = {}
	for _, name in ipairs({ 'GamePadCursorCenteredEmulation', 'CursorCenteredYPos' }) do
		local d = cvarDrift[name]
		if d then parts[#parts + 1] = name .. ':' .. d end
	end
	if #parts == 0 then return 'cvarDrift=none' end
	return 'cvarDrift=' .. table.concat(parts, ',')
end

local function cvarDriftText() return 'CPEQ cvars: ' .. cvarDriftBody() end

local function say(...)
	if print then print(...) end
end

-- GLOBAL MACROS (0.9.1): two helper macros the player can drag onto Y (PAD4)
-- and B (PAD2) in the game's own UI. Creating a macro is NOT binding a key.

local MACRO_DEFS = {
	{ name = 'CPEQ_Y', icon = 'INV_Misc_QuestionMark', body = '#showtooltip\n/click CPEQButton' },
	{ name = 'CPEQ_Clear', icon = 'Spell_Shadow_MindBlink', body = '#showtooltip\n/cleartarget' },
}
-- The two bodies shipped by 0.9.1/0.9.2. Exact match only: a body containing
-- #showtooltip (or any player edit) never reaches EditMacro.
local LEGACY_BODIES = {
	CPEQ_Y = '/click CPEQButton',
	CPEQ_Clear = '/cleartarget',
}
local MACRO_STATUS = { CPEQ_Y = 'pending', CPEQ_Clear = 'pending' }

local function ensureMacros()
	if type(GetMacroIndexByName) ~= 'function' or type(CreateMacro) ~= 'function' then
		for _, def in ipairs(MACRO_DEFS) do
			if MACRO_STATUS[def.name] == 'pending' then
				MACRO_STATUS[def.name] = 'failed'
				say('CPEQ: warning: could not create macro ' .. def.name
					.. ': macro API unavailable')
			end
		end
		return
	end
	for _, def in ipairs(MACRO_DEFS) do
		-- One decision per macro per session: later PLAYER_LOGIN / ADDON_LOADED
		-- calls are harmless no-ops (no retry loop, no repeated warning).
		if MACRO_STATUS[def.name] == 'pending' then
			local ok, index = pcall(GetMacroIndexByName, def.name)
			if ok and type(index) == 'number' and index > 0 then
				-- 0.9.3: migrate the pre-#showtooltip body in place. The read is
				-- guarded; EditMacro is protected, so never call it in combat.
				-- A deferred macro stays S.pending so a later call can migrate it.
				local migrated = false
				if type(GetMacroInfo) == 'function'
					and type(EditMacro) == 'function' and not inCombat() then
					local read, _, _, body = pcall(GetMacroInfo, index)
					if read and body == LEGACY_BODIES[def.name] then
						local edited, err = pcall(EditMacro, index, def.name,
							def.icon, def.body, 1, 1)
						if edited then
							MACRO_STATUS[def.name] = 'updated'
							migrated = true
						else
							MACRO_STATUS[def.name] = 'failed'
							say('CPEQ: warning: could not update macro ' .. def.name
								.. ': ' .. tostring(err))
						end
					end
				end
				if not migrated and MACRO_STATUS[def.name] == 'pending' then
					MACRO_STATUS[def.name] = 'exists'
				end
			else
				local created, err = pcall(CreateMacro, def.name, def.icon,
					def.body, false)
				if created then
					MACRO_STATUS[def.name] = 'created'
				else
					MACRO_STATUS[def.name] = 'failed'
					say('CPEQ: warning: could not create macro ' .. def.name
						.. ': ' .. tostring(err))
				end
			end
		end
	end
end

local function macroStatusText(name)
	return tostring(MACRO_STATUS[name] or 'pending')
end

-- READ-ONLY snapshot of the live macros (name / icon / first body line).
local function macroSummary()
	local lines = {}
	if type(GetMacroIndexByName) ~= 'function' or type(GetMacroInfo) ~= 'function' then
		lines[#lines + 1] = 'CPEQ macros: macro API unavailable'
		return lines
	end
	for _, def in ipairs(MACRO_DEFS) do
		local ok, index = pcall(GetMacroIndexByName, def.name)
		if not (ok and type(index) == 'number' and index > 0) then
			lines[#lines + 1] = ('CPEQ macro: name=%s body=missing status=%s')
				:format(def.name, macroStatusText(def.name))
		else
			local read, name, icon, body = pcall(GetMacroInfo, index)
			if not read then
				lines[#lines + 1] = ('CPEQ macro: name=%s body=unreadable')
					:format(def.name)
			else
				local first = tostring(body or ''):match('^([^\r\n]*)') or ''
				lines[#lines + 1] = ('CPEQ macro: name=%s icon=%s body=%s')
					:format(tostring(name or def.name), tostring(icon or 'none'), first)
			end
		end
	end
	return lines
end

-- db is OUR OWN SavedVariablesPerCharacter. Never a ConsolePort db.
--
-- LOAD ORDER (the reason for the split below): the client runs this file's
-- scope FIRST, loads CPEQDB from disk SECOND and fires ADDON_LOADED THIRD.
-- So _G.CPEQDB is still empty right here. Publishing our empty table now and
-- adopting the parsed file table later is what adoptSaved() does: reading the
-- SavedVariables at file scope used to leave every write in an orphan table

local db = S.db
_G.CPEQDB = db

-- Where the current anchor value came from, for the diagnostic snapshot:
-- 'default' (fresh save), 'migrated' (old 'target' migrated on this load) or
-- 'saved' (already present in CPEQDB).
-- Bundled diagnostic scalars (anchor provenance + skipped-event count);
-- one local instead of three keeps this chunk under Lua's local limit.
local anchorDiag = { source = 'saved', migrated = false, eventsSkipped = 0 }

-- 0.11.22: which setting keys were ACTUALLY present in the adopted legacy
-- CPEQDB save (captured after the merge, before defaults/normalization fill
-- the rest). One-time seeding into the CP registry uses only these keys,
-- with their post-normalization values, so the one-time anchor migration
-- above can never be undone by a seeded 'target'.
local legacyPresent = {}

-- Adopt the client-loaded SavedVariables into OUR table, restore our table as
-- the global (that is what the client saves) and only then run the migration,
-- defaults and normalization -- after the merge, so a stale saved value cannot
-- survive the normalization. `db` is never reassigned: every function below
-- closes over it, so the table identity this addon writes to never changes.
local function adoptSaved()
	-- The SavedVariables file of this addon takes precedence; the legacy name
	-- (CPSEBDB -> CPEQDB) is only inherited when CPEQDB has no file yet, and
	-- both globals are then settled: CPEQDB is ours, CPSEBDB is gone.
	local saved = rawget(_G, 'CPEQDB')
	local own = type(saved) == 'table' and saved ~= db
	if own then
		for k, v in pairs(saved) do
			if db[k] == nil then db[k] = v end
		end
	else
		local legacy = rawget(_G, 'CPSEBDB')
		if type(legacy) == 'table' then
			for k, v in pairs(legacy) do
				if db[k] == nil then db[k] = v end
			end
		end
	end
	_G.CPEQDB = db
	_G.CPSEBDB = nil

	for _, f in ipairs({ 'castmode', 'anchor', 'extra', 'bindParent', 'xhair', 'icon', 'mode', 'enabled', 'questItems' }) do
		legacyPresent[f] = db[f] ~= nil
	end
	legacyPresent.spell = type(db.spell) == 'table'
		and type(db.spell.name) == 'string' and db.spell.name ~= ''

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
	anchorDiag.migrated = false
	anchorDiag.source = 'saved'
	if db.anchor == nil then
		anchorDiag.source = 'default'
		db.anchor = 'cursor'
	elseif db.anchor ~= 'cursor' and db.anchor ~= 'target' then
		db.anchor = 'cursor'
	end
	if not db.anchorMigrated then
		if db.anchor == 'target' then
			db.anchor = 'cursor'
			anchorDiag.migrated = true
			anchorDiag.source = 'migrated'
		end
		db.anchorMigrated = true
	end

	-- ExtraActionButton1 branch: 'auto' | 'on' | 'off'. Stored in OUR db only.
	if db.extra ~= 'on' and db.extra ~= 'off' and db.extra ~= 'auto' then
		db.extra = 'auto'
	end
	-- Binding mode: ALWAYS 'off'. This addon never writes key bindings (see the
	-- BINDING RULE in the header). Any older save that still carries 'bind'/'alt'
	-- or prevPad4 is normalized here so a stale config cannot resurrect writes.
	-- Since 0.11.0 'off' means "no saved binding is ever written"; the key is
	-- borrowed by the secure snippet instead (see db.bindParent).
	db.bindMode = 'off'
	db.bind = false
	db.prevPad4 = nil
	-- 0.11.0 secure-snippet key: which key the button borrows while it is shown.
	-- 'PAD4' (default, Y) | 'ALT-PAD4' | 'off' (snippet disabled, legacy manual
	-- /click CPEQButton setup). OUR db only; never a ConsolePort or saved value.
	local bp = tostring(db.bindParent or ''):upper()
	if bp == 'ALT-PAD4' then db.bindParent = 'ALT-PAD4'
	elseif bp == 'OFF' then db.bindParent = 'off'
	elseif bp == 'PAD4' then db.bindParent = 'PAD4'
	else db.bindParent = 'PAD4' end
	-- Crosshair on/off (merged child addon). Default ON; stored in OUR db only.
	if db.xhair == nil then db.xhair = true end
	-- Crossbar Y-slot icon overlay on/off. Default ON; stored in OUR db only.
	if db.icon == nil then db.icon = true end
	-- Smart module master toggle (0.12.1). Default ON; no legacy key, so the
	-- one-time CP seeding below can only pick it up from a later no-CP save.
	if db.enabled == nil then db.enabled = true end
	if db.questItems == nil then db.questItems = true end
	-- Auto candidate list (0.10.0). OUR db only: an array of {kind,id,key,meta}
	-- plus a 1-based integer index. A stale/corrupt save is normalized in place.
	if type(db.candidates) ~= 'table' then db.candidates = {} end
	for i = #db.candidates, 1, -1 do
		local c = db.candidates[i]
		if type(c) ~= 'table'
			or (c.kind ~= 'item' and c.kind ~= 'spell' and c.kind ~= 'action')
			or type(tonumber(c.id)) ~= 'number' then
			table.remove(db.candidates, i)
		end
	end
	if type(db.candidateIndex) ~= 'number' or db.candidateIndex < 1
		or db.candidateIndex > #db.candidates then
		db.candidateIndex = 1
	end
end

-- Build the second-press macro for either mode. Every stamp goes through here
-- so changing db.anchor re-stamps both the spell and the item macro.

local function readable(v)
	local isSecret = rawget(_G, 'issecretvalue')
	local canAccess = rawget(_G, 'canaccessvalue')
	if type(isSecret) == 'function' and isSecret(v) then return false end
	if type(canAccess) == 'function' and not canAccess(v) then return false end
	return v ~= nil
end

-- Fixed arity for the 0–2 argument client readers.
local function safeCall(fn, a, b)
	if type(fn) ~= 'function' then return nil end
	local ok, r1, r2, r3, r4, r5, r6 = pcall(fn, a, b)
	if not ok then return nil end
	return r1, r2, r3, r4, r5, r6
end

-- ExtraQuestButton is OPTIONAL. Detect whether it is loaded without touching
-- its state. C_AddOns.IsAddOnLoaded is preferred; the legacy global is a
-- S.fallback for older clients.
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


-- Quest log size comes only from C_QuestLog; the 9.0.1-removed global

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

-- READ-ONLY observation counter set by PRE on every click. Pure diagnostics.
local function debugClicksText()
	if not S.button then return 'none' end
	local ok, v = pcall(S.button.GetAttribute, S.button, 'debugClicks')
	if not ok then return 'none' end
	return tostring(v or 0)
end

local function stateText()
	return ('fallback=%s actionId=%s debugClicks=%s'):format(
		tostring(S.fallback), tostring(S.actionId), debugClicksText())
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
			tostring(db.mode), ns.Actions.castModeName(),
			S.button and tostring(S.button:GetAttribute('step')) or 'none',
			tostring(S.currentItem), tostring(sp.name), tostring(db.anchor),
			tostring(db.extra),
			db.xhair == false and 'off' or 'on',
			S.usingShared and 'shared(SoftTip)' or 'own'),
		' CPEQ state: ' .. stateText(),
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
	if not S.button then return 'none' end
	local key = (db.mode == 'spell') and 'macroSpell1' or 'macroItem1'
	local ok, text = pcall(S.button.GetAttribute, S.button, key)
	if not ok or type(text) ~= 'string' or text == '' then return 'none' end
	return (text:match('^[^\n]*') or 'none')
end

--------------------------------------------------------------------------------


--------------------------------------------------------------------------
-- ConsolePort settings integration (0.11.22). Idioms follow the FishAssist
-- pilot + installed CP sources: AddVariables + Define/Data datapoints
-- (ConsolePort/API.lua, ConsolePort_Cursor/Database.lua), CPAPI.LinkEnv
-- (ConsolePort/Utils/Utils.lua), the db callable accessor
-- db('Settings/<var>') backed by ConsolePortSettings (or the character
-- table when the user enabled CP character settings; Data.lua
-- UpdateDataSource), and RegisterSafeCallback('Settings/<var>', fn, owner)
-- handlers receiving (owner, value). Guarded: with no ConsolePort /
-- AddVariables the addon behaves exactly as before from CPEQDB.
-- Excluded on purpose: bindMode/bind/prevPad4 (forced off by design),
-- candidates/candidateIndex (dynamic), anchorMigrated (internal) and the
-- crosshair Y CVar (not a db setting; the /cpeq y slash stays).
--------------------------------------------------------------------------

do
local CP_VARS = {
	{ field = 'enabled',    key = 'SmartEnabled' },
	{ field = 'questItems', key = 'SmartQuestItems' },
	{ field = 'castmode',   key = 'SmartCastMode' },
	{ field = 'anchor',     key = 'SmartAnchor' },
	{ field = 'extra',      key = 'SmartExtra' },
	{ field = 'bindParent', key = 'SmartBindParent' },
	{ field = 'xhair',      key = 'SmartXhair' },
	{ field = 'icon',       key = 'SmartIcon' },
	{ field = 'spell',      key = 'SmartSpell' },
	{ field = 'mode',       key = 'SmartMode' },
}
local CP_KEY = {}
for _, v in ipairs(CP_VARS) do CP_KEY[v.field] = v.key end

-- Validate/normalize a registry value for one field; nil = reject (the
-- current cache value wins). The spell field carries the spell NAME (or an
-- ID string); empty means "no change" -- /cpeq spell stays authoritative.
local function cpValidValue(field, value)
	if field == 'enabled' or field == 'questItems' then
		if type(value) == 'boolean' then return value end
	elseif field == 'castmode' then
		if value == 'soft' or value == 'aim' then return value end
	elseif field == 'anchor' then
		if value == 'cursor' or value == 'target' then return value end
	elseif field == 'extra' then
		if value == 'auto' or value == 'on' or value == 'off' then return value end
	elseif field == 'bindParent' then
		if value == 'PAD4' or value == 'ALT-PAD4' or value == 'off' then return value end
	elseif field == 'xhair' or field == 'icon' then
		if type(value) == 'boolean' then return value end
	elseif field == 'mode' then
		if value == 'item' or value == 'spell' then return value end
	elseif field == 'spell' then
		if type(value) == 'string' then
			local s = value:match('^%s*(.-)%s*$') or ''
			if s ~= '' then return s end
		end
	end
	return nil
end

local function cpLegacyValue(field)
	if field == 'spell' then
		if type(db.spell) == 'table' and type(db.spell.name) == 'string'
			and db.spell.name ~= '' then
			return db.spell.name
		end
		return nil
	end
	return db[field]
end

-- Single apply path for a registry change (CP callback, late sync):
-- validates, dedupes against the cache (which also swallows the callback
-- echo of a slash write-through), then delegates to the EXISTING set*
-- functions above so combat deferral/S.pending semantics are unchanged.
-- Callbacks never stamp secure attributes themselves.
function M.ApplyCPSetting(field, value, source)
	local v = cpValidValue(field, value)
	if v == nil then return false end
	if field == 'spell' then
		local _id, name = ns.Actions.resolveSpell(v)
		if not name or name == '' then return false end
		if db.spell and db.spell.name == name then return true end
		return ns.Actions.setSpell(v, true)
	end
	if db[field] == v then return true end
	if field == 'enabled' then
		M.SetEnabled(v, true)
	elseif field == 'questItems' then
		M.SetQuestItems(v, true)
	elseif field == 'castmode' then
		ns.Actions.setCastMode(v, true)
	elseif field == 'anchor' then
		ns.Actions.setAnchor(v, true)
	elseif field == 'extra' then
		M.SetExtra(v, true)
	elseif field == 'bindParent' then
		-- existing bind logic only: ns.Actions.updateBinding() defers in combat
		db.bindParent = v
		ns.Actions.updateBinding()
	elseif field == 'xhair' then
		ns.SmartXhair.setCrosshairEnabled(v)
	elseif field == 'icon' then
		M.SetIconEnabled(v, true)
	elseif field == 'mode' then
		M.SetMode(v, true)
	else
		return false
	end
	return true
end

function M.WriteCPSetting(field, value)
	if not cp.ready or not cp.db then return false end
	local key = CP_KEY[field]
	if not key then return false end
	local ok, r = pcall(cp.db, 'Settings/' .. key, value)
	if not ok then
		say('CPEQ: warning: could not write ConsolePort setting ' .. key)
		return false
	end
	return true
end

-- Resolve the CP db object + datapoint constructors (LinkEnv idiom first,
-- GetData S.fallback for CP builds without CPAPI.LinkEnv).
local function cpInit()
	if cp.ready then return true end
	local cport = rawget(_G, 'ConsolePort')
	if type(cport) ~= 'table' or type(cport.AddVariables) ~= 'function' then
		return false
	end
	local cpapi = rawget(_G, 'CPAPI')
	if type(cpapi) == 'table' and type(cpapi.LinkEnv) == 'function' then
		local ok, def, dat, _env, d = pcall(cpapi.LinkEnv, ADDON_NAME, ADDON_ENV_ARG or {})
		if ok and type(dat) == 'table' then
			cp.define, cp.data, cp.db = def, dat, d
		end
	end
	if type(cp.db) ~= 'table' and type(cport.GetData) == 'function' then
		local ok, d = pcall(function() return cport:GetData() end)
		if ok then cp.db = d end
	end
	if type(cp.db) ~= 'table' then return false end
	if type(cp.data) ~= 'table' and type(cp.db.Data) == 'table' then cp.data = cp.db.Data end
	if type(cp.data) ~= 'table' then return false end
	cp.ready = true
	return true
end

-- Local Define S.fallback mirroring the CP Define semantics (head/main/sort
-- stamping) for CP builds where LinkEnv is unavailable.
local function cpLocalDefine(v1, v2, startIndex)
	if type(v1) == 'string' then
		cp.head, cp.main, cp.sort = v1, v2, startIndex or 0
		return nil
	end
	cp.sort = cp.sort + 1
	v1.sort = cp.sort
	v1.head = cp.head
	v1.main = cp.main
	return v1
end

local function registerCPVariables()
	if cp.registered or not cp.ready then return false end
	local cport = rawget(_G, 'ConsolePort')
	local Data = cp.data
	if not cport or not Data then return false end
	local define = cp.define or cpLocalDefine
	local mainLabel = rawget(_G, 'INTERFACE_LABEL')
	if type(mainLabel) ~= 'string' then mainLabel = 'Interface' end
	define('스마트', mainLabel, 2) -- 0.13.2: Korean head (panel shows Smart + BugFix only)
	-- SmartSpell stays a visible String: Data.String is a core Field and
	-- the Config String widget is a plain EditBox (no ConsolePortKeyboard
	-- dependency in the datapoint or its widget), so registration is safe
	-- when the Keyboard module is absent; empty is a no-op (see above).
	local vars = {
		-- 0.13.2: Korean labels. Selects use Data.Map (same Select field and
		-- stored values; Map only changes option display labels).
		SmartEnabled = define({ Data.Bool(true);
			name = '스마트 모듈 켜기';
			desc = '스마트 모듈 전체 켜기/끄기. 끄면 크로스바 페이로드를 정리하고 버튼을 숨깁니다. 아래 기타행동 정책은 그대로 유지됩니다.';
		});
		SmartQuestItems = define({ Data.Bool(true);
			name = '퀘스트 아이템';
			desc = '자동 퀘스트 아이템 후보 허용. 끄면 네이티브 기타행동과 주문 경로는 그대로 동작합니다.';
		});
		SmartCastMode = define({ Data.Map('soft', { soft = '소프트 타깃 자동 캐스트', aim = '조준만 시작' });
			name = '1번 누름 방식';
			desc = '소프트 타깃: 수동 적대 대상→소프트 대상 순으로 자동 캐스트하고, 없으면 조준 모드로 들어갑니다. 조준만 시작: 1번은 조준 시작만 합니다.';
		});
		SmartAnchor = define({ Data.Map('cursor', { cursor = '커서(십자선)', target = '현재 대상' });
			name = '2번 누름 위치';
			desc = '2번 누름 시전 위치: 커서(십자선) 또는 현재 대상.';
		});
		SmartExtra = define({ Data.Map('auto', { auto = '자동', on = '항상 기타행동', off = '끄기' });
			name = '기타행동';
			desc = '자동: 기타행동 바가 떠 있거나 캐스트가 없을 때 기타행동을 실행합니다. 항상 기타행동: 항상 기타행동을 실행합니다. 끄기: 기타행동 분기 없음.';
		});
		SmartBindParent = define({ Data.Map('PAD4', { PAD4 = 'PAD4 (Y)', ['ALT-PAD4'] = 'ALT-PAD4', off = '끄기' });
			name = '대여 키';
			desc = '버튼이 표시되는 동안 보안 스니펫이 대여하는 키입니다. 저장된 바인딩은 절대 쓰지 않습니다.';
		});
		SmartXhair = define({ Data.Bool(true);
			name = '십자선';
			desc = '십자선 표시/공유 켜기/끄기.';
		});
		SmartIcon = define({ Data.Bool(true);
			name = '크로스바 아이콘';
			desc = '콘솔포트 바 Y 슬롯 아이콘 오버레이 표시.';
		});
		SmartSpell = define({ Data.String('');
			name = '지정 주문';
			desc = '주문 모드에 쓸 주문 이름 또는 ID. 비우면 변경 없음 — 변경은 /cpeq spell <이름|ID>로 하세요.';
		});
		SmartMode = define({ Data.Map('item', { item = '아이템', spell = '주문' });
			name = '모드';
			desc = '아이템: 자동 퀘스트 아이템. 주문: 위 지정 주문.';
		});
	}
	local ok, r = pcall(cport.AddVariables, cport, vars)
	if ok then
		cp.registered = true
		return true
	end
	say('CPEQ: warning: ConsolePort settings registration failed')
	return false
end

local function cpHandlerFor(field)
	return function(owner, value)
		local v = value
		if not readable(v) and cp.db then
			local ok, rv = pcall(cp.db, 'Settings/' .. CP_KEY[field])
			if ok then v = rv end
		end
		M.ApplyCPSetting(field, v, 'cp-callback')
	end
end

local function registerCPCallbacks()
	if cp.callbacks or not cp.ready then return false end
	local reg = nil
	if type(cp.db.RegisterSafeCallback) == 'function' then
		reg = 'RegisterSafeCallback'
	elseif type(cp.db.RegisterCallback) == 'function' then
		reg = 'RegisterCallback'
	end
	if not reg then return false end
	for _, v in ipairs(CP_VARS) do
		local ok, r = pcall(cp.db[reg], cp.db, 'Settings/' .. v.key, cpHandlerFor(v.field), M)
		if not ok then
			say('CPEQ: warning: could not register callback for ' .. v.key)
		end
	end
	cp.callbacks = true
	return true
end

-- One-time integration: register vars + callbacks, seed legacy CPEQDB
-- values (only the keys actually present in the adopted save) into the
-- registry where CP has no saved value yet (saved presence = raw
-- ConsolePortSettings lookup, the Proxy backing store), then sync the
-- cache FROM the registry (CP is the source of truth when present).
-- CPEQDB keeps the cache fields, so the no-CP S.fallback persists exactly
-- as before; `cpSettingsSeeded` in CPEQDB makes seeding happen once.
function M.InitCPIntegration(reason)
	if not cpInit() then return false end
	registerCPVariables()
	registerCPCallbacks()
	if not db.cpSettingsSeeded then
		local raw = rawget(_G, 'ConsolePortSettings')
		local seeded = 0
		for _, v in ipairs(CP_VARS) do
			if legacyPresent[v.field] then
				local saved = (type(raw) == 'table') and raw[v.key] or nil
				if saved == nil then
					local val = cpValidValue(v.field, cpLegacyValue(v.field))
					if v.field == 'spell' and val ~= nil then
						local _id, name = ns.Actions.resolveSpell(val)
						val = (name and name ~= '') and name or nil
					end
					if val ~= nil and M.WriteCPSetting(v.field, val) then
						seeded = seeded + 1
					end
				end
			end
		end
		db.cpSettingsSeeded = true
	end
	if not S.button then
		-- Pre-S.button sync (initOnce): direct cache assignment; the initial
		-- stamp in ensureButton() reads these values.
		for _, v in ipairs(CP_VARS) do
			local ok, val = pcall(cp.db, 'Settings/' .. v.key)
			if ok then
				local valid = cpValidValue(v.field, val)
				if valid ~= nil then
					if v.field == 'spell' then
						local id, name = ns.Actions.resolveSpell(valid)
						if name and name ~= '' then db.spell = { id = id, name = name } end
					else
						db[v.field] = valid
					end
				end
			end
		end
	else
		-- Late sync (S.button exists): route through the same apply path as
		-- callbacks. Spell before mode so SmartMode wins when both differ.
		for _, field in ipairs({ 'enabled', 'questItems', 'castmode', 'anchor', 'extra', 'bindParent',
			'xhair', 'icon', 'spell', 'mode' }) do
			local ok, val = pcall(cp.db, 'Settings/' .. CP_KEY[field])
			if ok then M.ApplyCPSetting(field, val, 'cp-sync') end
		end
	end
	cp.synced = true
	return true
end

end -- ConsolePort integration block (locals scoped; exports on M)

local function slash(msg)
	local cmd, rest = tostring(msg or ''):match('^(%S+)%s*(.-)$')
	cmd = (cmd or ''):lower()
	if cmd == 'on' or cmd == 'off' then
		local r = tostring(rest or ''):match('^%s*(.-)%s*$') or ''
		if r == '' then
			M.SetEnabled(cmd == 'on')
			M.WriteCPSetting('enabled', db.enabled)
		else
			say('CPEQ: usage: /cpsmart on|off')
		end
	elseif cmd == 'spell' then
		if rest and rest ~= '' then
			if ns.Actions.setSpell(rest) then
				-- Slash writes through to the registry (panel reflects it).
				M.WriteCPSetting('spell', db.spell and db.spell.name or nil)
				M.WriteCPSetting('mode', db.mode)
			end
		else
			say('CPEQ: usage: /cpeq spell <name|id>')
		end
	elseif cmd == 'item' then
		M.SetMode('item')
		M.WriteCPSetting('mode', db.mode)
	elseif cmd == 'next' or cmd == 'cycle' then
		-- A Y press never advances the index. In combat only the
		-- saved index changes; the secure stamp is applied on regen.
		ns.Candidates.nextCandidate()
	elseif cmd == 'candidates' then
		local previous = ns.Candidates.selectedCandidate()
		local previousBest = ns.Actions.bestAutoItem()
		S.bagQuestItems = nil
		ns.Candidates.collectCandidates()
		local current, best = ns.Candidates.selectedCandidate(), ns.Actions.bestAutoItem()
		if previous and (not current or previous.key ~= current.key) then
			ns.Candidates.applyRefreshedCandidate(previous)
		elseif not current and ((previousBest and previousBest.key) ~= (best and best.key)
				or (previousBest and previousBest.meta.source) ~= (best and best.meta.source)) then
			if inCombat() then S.pending = true else ns.Actions.stampCurrent(); ns.Presentation.refreshIcon() end
		end
		local n = #db.candidates
		say(('CPEQ: candidates=%d index=%d'):format(n, db.candidateIndex or 1))
		say(('CPEQ: worldWatches=%d'):format(ns.Candidates.worldWatchCount() or 0))
		for i, c in ipairs(db.candidates) do
			say(('CPEQ candidate[%d] %s%s%s'):format(i, ns.Candidates.candidateLabel(c),
				c.meta.autoReason and (' auto=' .. c.meta.autoReason) or '',
				(i == db.candidateIndex and S.candidateActive) and ' <= selected' or ''))
		end
	elseif cmd == 'reset' then
		if ns.Actions.resetStep() then
			say('CPEQ: step reset')
		else
			say('CPEQ: cannot reset while in combat')
		end
	elseif cmd == 'status' then
		local sp = db.spell or {}
		if isAddonLoaded('ExtraQuestButton') then S.eqbLoaded = true end
		local anchorText = tostring(db.anchor) .. (anchorDiag.migrated and ' (migrated)' or '')
		local iconSlotText = S.iconSlotName or 'missing'
		local slotSourceText = S.iconSlotSource or 'none'
		local line = ('CPEQ: version=%s | mode=%s castmode=%s spell=%s(id=%s) item=%s itemSource=%s extraQuestButton=%s step=%s binding=off bindParent=%s bindingCommand=%s button=%s anchor=%s xhair=%s ypos=%s extra=%s iconSlot=%s S.iconSource=%s iconTexture=%s icon=%s slotSource=%s candidates=%d candidate=%s candidateActive=%s crosshair=%s enabled=%s'):format(
			M.Version, tostring(db.mode), ns.Actions.castModeName(), tostring(sp.name), tostring(sp.id),
			tostring(S.currentItem or 'none'), tostring(S.currentSource),
			S.eqbLoaded and 'loaded' or 'absent',
			S.button and tostring(S.button:GetAttribute('step')) or 'none',
			tostring(db.bindParent),
			tostring((select(2, ns.Actions.resolveBindingParent())) or 'none'),
			BUTTON_NAME,
			anchorText,
			db.xhair == false and 'off' or 'on',
			cvarText('CursorCenteredYPos'),
			tostring(db.extra),
			iconSlotText, tostring(S.iconSource), tostring(S.iconTextureID or 'none'),
			db.icon and 'on' or 'off', slotSourceText,
			#db.candidates, ns.Candidates.candidateLabel(ns.Candidates.indexedCandidate()),
			S.candidateActive and 'yes' or 'no',
			S.usingShared and 'shared(SoftTip)' or 'own',
			db.enabled == false and 'off' or 'on')
		local targetLine = ('CPEQ cast: castmode=%s target exists=%s target hostile=%s softenemy exists=%s macro1=%s'):format(
			ns.Actions.castModeName(), unitExistsText('target'), unitHostileText('target'),
			unitExistsText('softenemy'), macroHeadText())
		say(line .. ' macro conditional=none\n' .. targetLine
			.. '\nCPEQ state: ' .. stateText()
			.. '\n' .. diag()
			.. '\nCPEQ key: button=' .. BUTTON_NAME
			.. '; this addon does not bind keys. Set Y (PAD4) in the game to '
			.. "'/click " .. BUTTON_NAME .. "'."
			.. '\nCPEQ snippet: bindParent=' .. tostring(db.bindParent)
			.. ' command=' .. tostring((select(2, ns.Actions.resolveBindingParent())) or 'none')
			.. ' driver=' .. tostring(S.lastDriver or 'none')
			.. ' handler=' .. (S.lastSnippet and 'on' or 'off')
			.. '\nCPEQ_Y=' .. macroStatusText('CPEQ_Y')
			.. '\nCPEQ_Clear=' .. macroStatusText('CPEQ_Clear')
			.. '\n' .. cvarDriftText()
			.. '\nCPEQ events: eventsSkipped=' .. tostring(anchorDiag.eventsSkipped)
			.. '\nCPEQ world watches: worldWatches=' .. tostring(ns.Candidates.worldWatchCount() or 0))
	elseif cmd == 'macros' then
		-- READ-ONLY: current macro name / icon / first body line. Never edits.
		for _, line in ipairs(macroSummary()) do say(line) end
	elseif cmd == 'anchor' then
		local a = tostring(rest or ''):lower():match('^%s*(.-)%s*$') or ''
		if a == 'cursor' or a == 'target' then
			ns.Actions.setAnchor(a)
			M.WriteCPSetting('anchor', db.anchor)
		else
			say('CPEQ: usage: /cpeq anchor cursor|target')
		end
	elseif cmd == 'castmode' then
		local v = tostring(rest or ''):lower():match('^%s*(.-)%s*$') or ''
		if v == 'soft' or v == 'aim' then
			ns.Actions.setCastMode(v)
			M.WriteCPSetting('castmode', db.castmode)
		else
			say('CPEQ: usage: /cpsmart castmode soft|aim')
		end
	elseif cmd == 'target' then
		ns.Actions.setAnchor('target')
		M.WriteCPSetting('anchor', db.anchor)
	elseif cmd == 'extra' then
		local v = tostring(rest or ''):lower():match('^%s*(.-)%s*$') or ''
		if v == 'auto' or v == 'on' or v == 'off' then
			M.SetExtra(v)
			M.WriteCPSetting('extra', db.extra)
		else
			say('CPEQ: usage: /cpeq extra auto|on|off')
		end
	elseif cmd == 'bind' then
		-- SAVED BINDINGS ARE ALWAYS READ-ONLY: db.bindMode stays 'off' and no
		-- binding-write API exists in this file (the offline suite proves it).
		-- The arguments only choose WHICH KEY the secure snippet borrows while
		-- the S.button is shown (0.11.0, ExtraQuestButton pattern):
		--   pad4 -> 'PAD4' (default)   alt -> 'ALT-PAD4'   off -> snippet off
		-- The snippet itself (ATTRIBUTE_HANDLER + [extrabar]/[petbattle] state
		-- driver) is what actually registers and releases the key.
		local v = tostring(rest or ''):lower():match('^%s*(.-)%s*$') or ''
		if v == 'pad4' or v == 'alt' or v == 'off' then
			db.bindParent = (v == 'pad4' and 'PAD4')
				or (v == 'alt' and 'ALT-PAD4') or 'off'
			ns.Actions.updateBinding()
			M.WriteCPSetting('bindParent', db.bindParent)
			say(ns.Actions.bindingDiag())
			say('CPEQ: bind -> ' .. v
				.. ': the secure snippet borrows that key while CPEQButton is shown;'
				.. ' saved bindings stay read-only and were not changed.')
		else
			say(ns.Actions.bindingDiag())
			if rest and rest ~= '' then
				say('CPEQ: bind is read-only; no saved binding was changed. '
					.. 'Usage: /cpsmart bind pad4|alt|off')
			end
		end
	elseif cmd == 'icon' then
		local v = tostring(rest or ''):lower():match('^%s*(.-)%s*$') or ''
		if v == 'on' or v == 'off' then
			M.SetIconEnabled(v == 'on')
			M.WriteCPSetting('icon', db.icon)
		else
			say('CPEQ: usage: /cpeq icon on|off')
		end
	elseif cmd == 'xhair' then
		local v = tostring(rest or ''):lower():match('^%s*(.-)%s*$') or ''
		if v == 'on' or v == 'off' then
			ns.SmartXhair.setCrosshairEnabled(v == 'on')
			M.WriteCPSetting('xhair', db.xhair)
		else
			say('CPEQ: usage: /cpeq xhair on|off')
		end
	elseif cmd == 'y' then
		ns.SmartXhair.setCrosshairY(rest)
	elseif cmd == 'diag' or cmd == 'cursor' then
		-- Diagnostic alias only: /cpeq cursor prints read-only diagnostics,
		-- it does NOT set the anchor. Use /cpeq anchor cursor for that.
		say(diag())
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
				wrote('CursorCenteredYPos')) .. ' ' .. cvarDriftBody())
	else
		say('CPEQ: /cpeq spell <name|id> | item | reset | status | macros (read-only)'
			.. ' | next (alias cycle) | candidates | diag | cvars |'
			.. ' anchor cursor|target | target | castmode soft|aim | extra auto|on|off |'
			.. ' bind pad4|alt|off (saved bindings stay read-only) |'
			.. ' icon on|off | xhair on|off | y <0.01..0.99> | on|off (module toggle)')
	end
end

-- Movement can cross the radius without firing a zone event. Poll only
-- while there are associated items, and reuse the event-driven bag snapshot.

-- Only CHAT_MSG_SYSTEM delivery can be filtered, not client log notices.
local chatFilterInstalled = false
local function filterCapacityNotice(_, _, text)
	if issecretvalue and issecretvalue(text) then return false end
	if type(text) ~= 'string' then return false end
	local line = text:gsub('^LimitedLuaResources: ', '')
	return line:match('^Global capacity for Font%a* changed to %d+$') ~= nil
		or line:match('^Addon capacity for Font%a* changed to %d+$') ~= nil
end

local function installChatFilter()
	if chatFilterInstalled then return end
	local add = ChatFrameUtil and ChatFrameUtil.AddMessageEventFilter or ChatFrame_AddMessageEventFilter
	if type(add) == 'function' then
		chatFilterInstalled = pcall(add, 'CHAT_MSG_SYSTEM', filterCapacityNotice)
	end
end

-- Coalesced soft-target refresh (0.13.8): bursts of soft-target events in
-- one frame collapse into a single next-frame refreshIcon/presentation
-- re-evaluation, so payload/dot/quest-area reflect the new soft target
-- without polling. Falls back RunNextFrame -> C_Timer.After(0) -> immediate.
local softRefreshPending = false
local function queueSoftRefresh()
	if softRefreshPending then return end
	softRefreshPending = true
	local function run()
		softRefreshPending = false
		ns.Presentation.refreshIcon()
	end
	local rf = rawget(_G, 'RunNextFrame')
	if type(rf) == 'function' and pcall(rf, run) then return end
	local timer = rawget(_G, 'C_Timer')
	if timer and type(timer.After) == 'function' and pcall(timer.After, 0, run) then return end
	softRefreshPending = false
	run()
end

local function startProximityTicker()
	local timer = rawget(_G, 'C_Timer')
	if not (timer and type(timer.NewTicker) == 'function') then return end
	timer.NewTicker(2, function()
		if inCombat() or S.candidateActive or db.mode ~= 'item' then return end
		for _, c in ipairs(db.candidates) do
			if c.kind ~= 'item' then break end
			if c.meta.questID then
				ns.Candidates.collectCandidates()
				local best = ns.Actions.bestAutoItem()
				if S.currentItem ~= (best and best.key) or (best and S.currentSource ~= best.meta.source) then
					ns.Actions.stampCurrent()
					ns.Presentation.refreshIcon()
				end
				break
			end
		end
	end)
end

-- Everything that reads db runs here, ONCE, from our own ADDON_LOADED -- i.e.
-- only after adoptSaved() has merged the SavedVariables (the client loads them
-- after this file's scope ran). The file scope itself only registers S.events.
local initialized = false

local function initOnce()
	if initialized then return end
	initialized = true
	adoptSaved()
	-- 0.11.22: seed once + sync the cache from the CP registry BEFORE the
	-- S.button is created/stamped (no-op without ConsolePort/AddVariables).
	M.InitCPIntegration('addon-loaded')
	ns.Candidates.collectCandidates()
	startProximityTicker()
	ns.Presentation.ensureButton()
	applyTargetingCVars()
	-- Global helper macros (create only when absent; no bindings are written).
	ensureMacros()
	-- Crosshair: share ConsolePort_SoftTip's frame when it is already loaded,
	-- otherwise build and own our own (previous behavior). A SoftTip that loads
	-- later is picked up by the ADDON_LOADED handler below.
	ns.SmartXhair.mount()
	-- Icon overlay last: it needs S.currentItem/mode from the initial stamp.
	ns.Presentation.refreshIcon()
end

-- 0.11.1 -- EVENT REGISTRATION GUARD ---------------------------------------
-- Same pattern as ConsolePort_SoftTip's EventValid/RegisterEventSafe, copied
-- into this file on purpose (these addons share no module).
--
-- Registration runs at FILE SCOPE, not inside our own ADDON_LOADED: a handler
-- can only ever fire for S.events registered before the client fires them, and
-- ADDON_LOADED fires right after this file's scope. A throw here would
-- therefore abort file scope -- the event list would stop mid-way and
-- initOnce() (S.button, icon, candidate scan) would never run. One event name
-- this client does not know must cost exactly that one event.

-- A "secret" (restricted) value cannot be compared; treat it as unknown and
-- let RegisterEvent itself decide.

local function Secret(value)
	local isSecret = rawget(_G, 'issecretvalue')
	if type(isSecret) ~= 'function' then return false end
	local ok, secret = pcall(isSecret, value)
	return ok and secret == true
end

local function EventValid(event)
	local ok, api = pcall(function()
		return C_EventUtils and C_EventUtils.IsEventValid
	end)
	if not ok or not api then return true end
	local ok2, valid = pcall(api, event)
	if not ok2 or valid == nil then return true end
	if Secret(valid) then return true end
	return valid ~= false
end

-- Returns false and bumps eventsSkipped instead of throwing. The pcall covers
-- the method lookup too, so even a frame without RegisterEvent cannot throw
-- from file scope.
local function RegisterEventSafe(f, event)
	if not EventValid(event) then
		anchorDiag.eventsSkipped = anchorDiag.eventsSkipped + 1
		return false
	end
	local ok = pcall(function() return f.RegisterEvent(f, event) end)
	if not ok then
		anchorDiag.eventsSkipped = anchorDiag.eventsSkipped + 1
		return false
	end
	return true
end

local function ensureEvents()
	if S.events then return S.events end
	S.events = CreateFrame('Frame', 'CPEQEvents')
	RegisterEventSafe(S.events, 'PLAYER_LOGIN')
	RegisterEventSafe(S.events, 'QUEST_LOG_UPDATE')
	RegisterEventSafe(S.events, 'PLAYER_INSIDE_QUEST_BLOB_STATE_CHANGED')
	RegisterEventSafe(S.events, 'QUEST_ACCEPTED')
	RegisterEventSafe(S.events, 'QUEST_TURNED_IN')
	RegisterEventSafe(S.events, 'ADDON_LOADED')
	RegisterEventSafe(S.events, 'ZONE_CHANGED')
	RegisterEventSafe(S.events, 'ZONE_CHANGED_INDOORS')
	RegisterEventSafe(S.events, 'ZONE_CHANGED_NEW_AREA')
	RegisterEventSafe(S.events, 'PLAYER_REGEN_ENABLED')
	RegisterEventSafe(S.events, 'ACTIONBAR_UPDATE_STATE')
	RegisterEventSafe(S.events, 'SPELLS_CHANGED')
	RegisterEventSafe(S.events, 'PLAYER_ENTERING_WORLD')
	RegisterEventSafe(S.events, 'PET_BATTLE_CLOSE')
	-- 0.10.0 auto-candidate refresh. QUEST_LOG_UPDATE is kept (it was already
	-- here) but the watch/spell/action/bag paths below are the precise ones;
	-- every one of them only re-reads read-only client APIs.
	RegisterEventSafe(S.events, 'QUEST_WATCH_LIST_CHANGED')
	RegisterEventSafe(S.events, 'QUEST_WATCH_UPDATE')
	RegisterEventSafe(S.events, 'QUEST_DATA_LOAD_RESULT')
	RegisterEventSafe(S.events, 'UNIT_QUEST_LOG_CHANGED')
	RegisterEventSafe(S.events, 'ACTIONBAR_SLOT_CHANGED')
	RegisterEventSafe(S.events, 'BAG_UPDATE_DELAYED')
	RegisterEventSafe(S.events, 'ITEM_DATA_LOAD_RESULT')
	RegisterEventSafe(S.events, 'UPDATE_BINDINGS')
	RegisterEventSafe(S.events, 'UPDATE_EXTRA_ACTIONBAR')
	RegisterEventSafe(S.events, 'PLAYER_MOUNT_DISPLAY_CHANGED')
	-- Soft-target S.events for the merged crosshair. Reused on OUR event frame;
	-- no second (unnamed) event frame is created for the crosshair.
	RegisterEventSafe(S.events, 'PLAYER_SOFT_ENEMY_CHANGED')
	RegisterEventSafe(S.events, 'PLAYER_SOFT_INTERACT_CHANGED')
	-- 0.13.8: guarded by EventValid when C_EventUtils exists; if the client
	-- lacks PLAYER_SOFT_TARGET_CHANGED the registration is skipped and the
	-- coalesced soft refresh below simply never fast-paths (ticker-free:
	-- soft events still arrive via ENEMY/INTERACT).
	RegisterEventSafe(S.events, 'PLAYER_SOFT_TARGET_CHANGED')
	RegisterEventSafe(S.events, 'UNIT_INVENTORY_CHANGED')
	RegisterEventSafe(S.events, 'LEARNED_SPELL_IN_TAB')
	-- 0.11.3 (P7): re-assert the two approved CVars when ConsolePort (or any
	-- other writer) changes them. Reuses this same event frame; no new frame.
	RegisterEventSafe(S.events, 'CVAR_UPDATE')
	RegisterEventSafe(S.events, 'BAG_UPDATE_COOLDOWN')
	RegisterEventSafe(S.events, 'SPELL_UPDATE_COOLDOWN')
	RegisterEventSafe(S.events, 'ACTIONBAR_UPDATE_COOLDOWN')
	RegisterEventSafe(S.events, 'ACTIONBAR_UPDATE_USABLE')
	local bagRefreshEvents = {
		BAG_UPDATE_DELAYED = true, PET_BATTLE_CLOSE = true, PLAYER_LOGIN = true, PLAYER_ENTERING_WORLD = true,
		PLAYER_REGEN_ENABLED = true, QUEST_LOG_UPDATE = true, QUEST_ACCEPTED = true,
		QUEST_TURNED_IN = true, QUEST_WATCH_LIST_CHANGED = true, QUEST_WATCH_UPDATE = true,
		QUEST_DATA_LOAD_RESULT = true, UNIT_QUEST_LOG_CHANGED = true,
		UNIT_INVENTORY_CHANGED = true,
	}
	local function handleEvent(_, event, arg1, arg2)
		if event == 'PLAYER_MOUNT_DISPLAY_CHANGED' then
			lootRefresh.queueSmartCrossbarRefresh()
			return
		end
		if event == 'PLAYER_INSIDE_QUEST_BLOB_STATE_CHANGED' then
			local manager = rawget(_G, 'ConsolePortBarManager')
			if manager and manager.SetSmartCrossbarPresentation then manager:RefreshCrossbarPresentation() end
			return
		end
		if event == 'ITEM_DATA_LOAD_RESULT' then
			local itemID = ns.Candidates.isPositiveInt(arg1)
			if itemID then lootRefresh.requested[itemID] = nil end
			if not (itemID and S.bagQuestItems and S.bagQuestItems.carried[itemID]
				and readable(arg2) and arg2 == true) then return end
			S.bagQuestItems = nil
		end
		if bagRefreshEvents[event] then S.bagQuestItems = nil end
		if event == 'BAG_UPDATE_COOLDOWN' or event == 'SPELL_UPDATE_COOLDOWN'
			or event == 'ACTIONBAR_UPDATE_USABLE'
			or event == 'ACTIONBAR_UPDATE_COOLDOWN' then
			local manager = rawget(_G, 'ConsolePortBarManager')
			if manager and manager.SetSmartCrossbarPresentation then
				manager:RefreshCrossbarPresentation()
			else
				ns.Presentation.refreshIconCooldown()
			end
			return
		end
		if event == 'PLAYER_SOFT_TARGET_CHANGED' then
			queueSoftRefresh()
			local manager = rawget(_G, 'ConsolePortBarManager')
			if manager and manager.SetSmartCrossbarPresentation then
				manager:RefreshCrossbarPresentation()
			end
			return
		end
		if event == 'PLAYER_SOFT_ENEMY_CHANGED'
			or event == 'PLAYER_SOFT_INTERACT_CHANGED' then
			queueSoftRefresh()
			-- Soft-target readiness is independent of the crosshair setting.
			local manager = rawget(_G, 'ConsolePortBarManager')
			if manager and manager.SetSmartCrossbarPresentation then
				manager:RefreshCrossbarPresentation()
			end
			if db.xhair == false then return end
			ns.SmartXhair.handleCrosshairReaction(event == 'PLAYER_SOFT_ENEMY_CHANGED'
				and 'softenemy' or 'softinteract')
			return
		end
		if event == 'CVAR_UPDATE' then
			-- arg1 is the CVar that changed. Only our two approved keys are
			-- ever re-asserted; everything else is ignored (P7).
			handleCVarDrift(arg1)
			return
		end
		if event == 'ADDON_LOADED' then
			-- Our own ADDON_LOADED is where the SavedVariables (loaded by the
			-- client AFTER this file's scope ran) are adopted and where every
			-- db-reading initializer runs -- see initOnce(). It is idempotent:
			-- a second call only re-runs the branches below.
			if arg1 == ADDON_NAME then initOnce() end
			-- 0.13.0+: SoftTip is the Crosshair module in this same addon (mounted
			-- by initOnce); there is no late external adopt any more.
			-- Keep optional addon presence diagnostic-only.
			if arg1 == 'ExtraQuestButton' then
				S.eqbLoaded = true
			elseif arg1 == 'ConsolePort' or arg1 == 'ConsolePort_Bar' then
				-- Slot frames may only exist after ConsolePort finishes loading.
				ns.Presentation.refreshIcon()
			end
			return
		end
		if event == 'ACTIONBAR_UPDATE_STATE' or event == 'SPELLS_CHANGED'
			or event == 'LEARNED_SPELL_IN_TAB'
			or event == 'PLAYER_ENTERING_WORLD' or event == 'ACTIONBAR_SLOT_CHANGED'
			or event == 'UPDATE_EXTRA_ACTIONBAR' or event == 'UPDATE_BINDINGS' then
			local previousBest = ns.Actions.bestAutoItem()
			local applied = ns.Candidates.refreshCandidates()
			local best = ns.Actions.bestAutoItem()
			if not applied and (event == 'UPDATE_EXTRA_ACTIONBAR' or event == 'PLAYER_ENTERING_WORLD'
				or event == 'SPELLS_CHANGED' or event == 'LEARNED_SPELL_IN_TAB'
				or (previousBest and previousBest.key) ~= (best and best.key)
				or (previousBest and previousBest.meta.source) ~= (best and best.meta.source)) then
				if inCombat() then S.pending = true
				else ns.Actions.stampCurrent() end
			end
			ns.Presentation.refreshIcon()
			-- 0.11.0: the extra bar coming up/down changes which key we may
			-- borrow and the player may have re-bound Y. Re-run UpdateBinding
			-- (deferred in combat via S.pendingBind).
			if event == 'UPDATE_BINDINGS' then
				-- 0.11.2 (P4): one frame later than ConsolePort's own
				-- re-claim, so the key contest is not decided in its favour.
				ns.Actions.deferUpdateBinding()
			elseif event == 'UPDATE_EXTRA_ACTIONBAR'
				or event == 'PLAYER_ENTERING_WORLD' then
				ns.Actions.updateBinding()
			end
			return
		end
		if event == 'PLAYER_REGEN_ENABLED' then
			-- Re-apply deferred targeting CVars before clearing `S.pending`.
			applyTargetingCVars()
			ns.Presentation.ensureButton()
			ns.Presentation.applyWiring()
			ns.Candidates.refreshCandidates()
			if S.button then S.button:SetAttribute('step', 1) end
			ns.Actions.stampCurrent()
			ns.Presentation.refreshIcon()
			-- Deferred (in-combat) snippet / state driver update: the offline
			-- equivalent of ExtraQuestButton's
			-- `addon:DeferMethod(self, 'UpdateBinding')`.
			ns.Actions.updateBinding()
			S.pending = false
			return
		end
		if event == 'PLAYER_LOGIN' then
			installChatFilter()
			-- Re-assert after a fresh login in case load order differs.
			-- (Retry CP integration in case ConsolePort appeared late;
			-- seeding stays one-time and sync dedupes against the cache.)
			M.InitCPIntegration('player-login')
			applyTargetingCVars()
			ensureMacros()
			ns.Candidates.refreshCandidates()
			ns.Actions.refreshItemMacro()
			ns.Presentation.refreshIcon()
			ns.Actions.updateBinding()
			return
		end
		-- Quest / bag / watch changes: re-read read-only candidate sources and
		-- the quest item out of combat only. No binding or setting is touched.
		if not ns.Candidates.refreshCandidates() then
			if inCombat() then S.pending = true else ns.Actions.stampCurrent() end
		end
		ns.Presentation.refreshIcon()
	end

	-- Existing event dispatch is pcall-guarded (no global error handler is
	-- replaced): a failure is posted to chat so it is visible without a taint
	-- trace.
	S.events:SetScript('OnEvent', function(frame, event, arg1, arg2)
		local ok, err = pcall(handleEvent, frame, event, arg1, arg2)
		if not ok then
			say('CPEQ: event ' .. tostring(event) .. ' failed: ' .. tostring(err))
		end
	end)
end

-- The event frame is the only thing that has to exist before our own
-- ADDON_LOADED fires; initOnce() (see above) does the db-reading work from
-- that handler, once the client has loaded the SavedVariables.
-- KEPT AT FILE SCOPE, deliberately NOT inside the ADDON_LOADED handler: the
-- handler cannot run before this file has registered ADDON_LOADED. Every
-- registration goes through RegisterEventSafe() (0.11.1) precisely because
-- a throw here would abort file scope and initOnce() would never be reached.
ensureEvents()


ns.Core.inCombat = inCombat
ns.Core.say = say
ns.Core.readable = readable
ns.Core.safeCall = safeCall
ns.Core.isAddonLoaded = isAddonLoaded
ns.Core.resolveExtraActionId = resolveExtraActionId
M.PRE = PRE
M.AttributeHandler = ATTRIBUTE_HANDLER
M.GetStateDriver = function() return S.lastDriver end
M.GetFallback = function() return S.fallback end
M.GetActionId = function() return S.actionId end
M.IsUseAction = function() return S.useAction end
M.ResolveExtraActionId = resolveExtraActionId
M.GetDebugClicks = debugClicksText
M.GetButton = function() return S.button end
M.GetDB = function() return db end
M.GetHeader = function() return S.header end
M.GetItemSource = function() return S.currentSource end
M.SetInCombat = function(v) S.inCombatOverride = v end
M.IsPending = function() return S.pending end
M.IsPendingBind = function() return S.pendingBind end
M.slash = slash
M.Diag = diag
M.ApplyCVars = applyTargetingCVars
M.GetCVarWrites = function() return lastCVarWrites end
M.EnsureMacros = ensureMacros
M.GetMacroStatus = macroStatusText
M.GetMacroDefs = function() return MACRO_DEFS end
M.MacroSummary = macroSummary
M.IsCPReady = function() return cp.ready end
M.IsCPRegistered = function() return cp.registered end

---------------------------------------------------------------
-- Dundun report (0.13.15)
---------------------------------------------------------------
-- Called from the CP_Dundun ring macro after the protected target-marker
-- command:
--   /cleartarget
--   /targetexact 둔둔
--   /tm [exists] 8
--   /run CPEQ.DundunReport()
-- There is no API that says "Dundun is present in this delve": the only
-- in-game test is the /targetexact attempt itself (range-limited). What the
-- client can tell us instead:
--   * C_PartyInfo.IsDelveInProgress() (fallback: delve difficulty 208)
--   * whether the current delve is bountiful today, read from its map pin
--     (C_AreaPoiInfo atlasName 'delves-bountiful'); there is no direct API.
-- Dundun only appears in bountiful delves (Delver's Journey rank 3+).
local DUNDUN_BOUNTIFUL_ATLAS = 'delves-bountiful'
local DUNDUN_DELVE_DIFFICULTY = 208
local DUNDUN_DELVE_ZONE_MAPS = { 2393, 2395, 2405, 2413, 2424, 2437, 2443, 2512 }

local function dundunInDelve()
	local partyInfo = rawget(_G, 'C_PartyInfo')
	if type(partyInfo) == 'table' and type(partyInfo.IsDelveInProgress) == 'function' then
		local ok, result = pcall(partyInfo.IsDelveInProgress)
		if ok and type(result) == 'boolean' then return result end
	end
	local ok, inInstance, _, difficultyID = pcall(GetInstanceInfo)
	if ok and inInstance and type(difficultyID) == 'number' then
		return difficultyID == DUNDUN_DELVE_DIFFICULTY
	end
	return nil
end

local function dundunBountifulDelve()
	local cMap = rawget(_G, 'C_Map')
	local poiApi = rawget(_G, 'C_AreaPoiInfo')
	if type(cMap) ~= 'table' or type(poiApi) ~= 'table'
		or type(cMap.GetBestMapForUnit) ~= 'function'
		or type(cMap.GetMapInfo) ~= 'function'
		or type(poiApi.GetDelvesForMap) ~= 'function'
		or type(poiApi.GetAreaPOIInfo) ~= 'function' then
		return nil
	end
	local okMap, mapID = pcall(cMap.GetBestMapForUnit, 'player')
	if not okMap or type(mapID) ~= 'number' then return nil end
	local okInfo, mapInfo = pcall(cMap.GetMapInfo, mapID)
	mapInfo = (okInfo and type(mapInfo) == 'table') and mapInfo or nil
	local mapName = mapInfo and readable(mapInfo.name) and mapInfo.name or nil
	local okInst, instanceName = pcall(GetInstanceInfo)
	if not okInst or not readable(instanceName) then instanceName = nil end

	local zones, seen = {}, {}
	local function addZone(id)
		if type(id) == 'number' and id > 0 and not seen[id] then
			seen[id] = true
			zones[#zones + 1] = id
		end
	end
	local info = mapInfo
	for _ = 1, 10 do
		if type(info) ~= 'table' or type(info.parentMapID) ~= 'number' or info.parentMapID <= 0 then break end
		addZone(info.parentMapID)
		local okUp, up = pcall(cMap.GetMapInfo, info.parentMapID)
		info = okUp and up or nil
	end
	for _, id in ipairs(DUNDUN_DELVE_ZONE_MAPS) do addZone(id) end

	for _, zoneID in ipairs(zones) do
		local okList, poiIDs = pcall(poiApi.GetDelvesForMap, zoneID)
		if okList and type(poiIDs) == 'table' then
			for _, poiID in ipairs(poiIDs) do
				local okPoi, poi = pcall(poiApi.GetAreaPOIInfo, zoneID, poiID)
				if okPoi and type(poi) == 'table' then
					local poiName = readable(poi.name) and poi.name or nil
					local sameMap = type(poi.linkedUiMapID) == 'number' and poi.linkedUiMapID == mapID
					local sameName = poiName ~= nil and (poiName == mapName or poiName == instanceName)
					if sameMap or sameName then
						return poi.atlasName == DUNDUN_BOUNTIFUL_ATLAS
					end
				end
			end
		end
	end
	return nil
end

local function dundunReport()
	local found = false
	local okExists, exists = pcall(UnitExists, 'target')
	if okExists and exists then found = true end
	if found then
		say('CPEQ: 둔둔 찾음!')
		return 'found'
	end
	if dundunInDelve() == false then
		say('CPEQ: 둔둔 못 찾음 (던전 안이 아님)')
		return 'not-in-delve'
	end
	local bountiful = dundunBountifulDelve()
	if bountiful == false then
		say('CPEQ: 둔둔 못 찾음 (오늘 풍요 던전이 아님)')
		return 'not-bountiful'
	end
	if bountiful == true then
		say('CPEQ: 둔둔 못 찾음 (풍요 던전 — 더 들어가서 다시 시도)')
		return 'not-in-range'
	end
	say('CPEQ: 둔둔 못 찾음 (아직 사거리 밖이거나 이 던전에 없음)')
	return 'not-found'
end
M.DundunReport = dundunReport

_G.BINDING_HEADER_CPEQ_SMART_EXTRA_BUTTON = 'ConsolePort SmartExtraButton'
_G.BINDING_NAME_CPEQ_NEXT_CANDIDATE = GetLocale and GetLocale() == 'koKR'
	and '다음 후보 선택' or 'Select Next Candidate'

_G.SLASH_CPEQ1 = '/cpeq'
_G.SLASH_CPSMART1 = '/cpsmart'
_G.SLASH_CPSMART2 = '/cpsb'
-- 0.13.14: write only our own fields on the client's SlashCmdList table.
-- Never reassign the global (even `_G.SlashCmdList = _G.SlashCmdList or {}`):
-- a global write from addon code taints the table, and secure slash commands
-- read through it then run tainted and get blocked -- e.g. `/tm`
-- (SetRaidTarget) in macros, which raises the "action blocked" popup with
-- this addon blamed. The client creates SlashCmdList before addons load.
local slashList = rawget(_G, 'SlashCmdList')
if type(slashList) == 'table' then
	slashList.CPEQ = slash
	slashList.CPSMART = slash
end

return M

