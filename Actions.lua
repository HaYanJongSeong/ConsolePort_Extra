-- Actions module (0.13.0 split): macro building/stamping, castmode/anchor
-- application, bindParent routing, native-extra handoff decisions.
local ns = select(2, ...)
if type(ns) ~= 'table' then ns = rawget(_G, 'ConsolePortExtraSmartNS') end
if type(ns) ~= 'table' then ns = {} end
_G.ConsolePortExtraSmartNS = ns
if type(ns.S) ~= 'table' then ns.S = { db = {}, lootRefresh = { requested = {} } } end
local S = ns.S
local M = ns.M or {}
if ns.M == nil then ns.M = M end
local db = S.db
local lootRefresh = S.lootRefresh
local say = ns.Core.say
local inCombat = ns.Core.inCombat
local readable = ns.Core.readable
local safeCall = ns.Core.safeCall
local isPositiveInt = ns.Candidates.isPositiveInt
local isAddonLoaded = ns.Core.isAddonLoaded
local resolveExtraActionId = ns.Core.resolveExtraActionId
local DEFAULT_ACTION_ID = ns.Core.DEFAULT_ACTION_ID
local BUTTON_NAME = ns.Core.BUTTON_NAME
local ATTRIBUTE_HANDLER = ns.Core.ATTRIBUTE_HANDLER
local stampCandidate -- forward: defined below in this file

local function secondCast(verb, subject)
	local anchor = (db.anchor == 'target') and '@target' or '@cursor'
	return '/stopspelltarget\n' .. verb .. ' [' .. anchor .. '] ' .. subject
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

-- 0.9.4: no macro prefix at all. The extra action is a protected `action`
-- attribute on this S.button, never a /click line inside macrotext.
local function pressOneMacro(verb, subject)
	return pressOneBody(verb, subject)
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
	S.button:SetAttribute('macroSpell1', pressOneMacro('/cast', name))
	S.button:SetAttribute('macroSpell2', secondCast('/cast', name))
end

-- Read-only helpers for self-contained quest-item discovery. Nothing here
-- writes a setting, a binding, a CVar, or another addon's state.

local function setTargetAttributes(itemValue, spellValue)
	if not S.button then return end
	if itemValue ~= nil then
		S.button:SetAttribute('item', itemValue)
		S.button:SetAttribute('spell', spellValue)
	elseif spellValue ~= nil then
		S.button:SetAttribute('spell', spellValue)
		S.button:SetAttribute('item', nil)
	else
		S.button:SetAttribute('item', nil)
		S.button:SetAttribute('spell', nil)
	end
end

-- Factor the protected action state: the legacy S.fallback and a selected
-- 'action' candidate use the exact same type=action path. OUT OF COMBAT only;
-- PRE still counts debugClicks and never overwrites these attributes.
local function applyActionState(id)
	S.actionId = isPositiveInt(id) or DEFAULT_ACTION_ID
	S.button:SetAttribute('mode', db.mode or 'item')
	S.useAction = true
	S.button:SetAttribute('useAction', true)
	S.button:SetAttribute('type', 'action')
	S.button:SetAttribute('action', S.actionId)
	-- No macro may remain that PRE could switch back to.
	S.button:SetAttribute('macrotext', nil)
	S.button:SetAttribute('macroItem1', nil)
	S.button:SetAttribute('macroItem2', nil)
	S.button:SetAttribute('macroItemSecondary', nil)
	S.button:SetAttribute('macroSpell1', nil)
	S.button:SetAttribute('macroSpell2', nil)
	S.button:SetAttribute('hasSecondary', false)
	-- No item/spell target: S.useAction (set above) is what the snippet reads.
	setTargetAttributes(nil, nil)
	S.fallback = 'extra-action(' .. S.actionId .. ')'
end

-- A selected spell/item candidate gets its own plain /cast or /use macros (no
-- /click chaining). The S.button's protected 'mode' attribute selects PRE's macro
-- family; db.mode is NEVER written by cycling or by this function.
local function applyCastState(kind, id, name)
	S.useAction = false
	S.button:SetAttribute('useAction', false)
	S.button:SetAttribute('mode', kind)
	S.button:SetAttribute('type', 'macro')
	S.button:SetAttribute('action', nil)
	S.button:SetAttribute('macrotext', nil)
	S.button:SetAttribute('macroItemSecondary', nil)
	S.button:SetAttribute('hasSecondary', false)
	if kind == 'spell' then
		S.button:SetAttribute('macroSpell1', pressOneMacro('/cast', name))
		S.button:SetAttribute('macroSpell2', secondCast('/cast', name))
		S.button:SetAttribute('macroItem1', nil)
		S.button:SetAttribute('macroItem2', nil)
		-- Direct secure attribute, no '/click' chain: spell=<spellID>.
		setTargetAttributes(nil, tonumber(id) or id)
		S.fallback = 'spell'
	else
		local subject = 'item:' .. id
		S.button:SetAttribute('macroItem1', pressOneMacro('/use', subject))
		S.button:SetAttribute('macroItem2', secondCast('/use', subject))
		S.button:SetAttribute('macroSpell1', nil)
		S.button:SetAttribute('macroSpell2', nil)
		-- Direct secure attribute, no '/click' chain: item='item:'..itemID.
		setTargetAttributes('item:' .. id, nil)
		S.fallback = 'item'
	end
end

-- OUT OF COMBAT only (all writes here are protected). Choose the secure state:
--   * action S.fallback: type='action', action=<id> -- CPEQButton itself runs the
--     extra action (no /click macro chaining, blocked since 11.0.2).
--   * macro state: type='macro' with the item/spell step macros; PRE stamps
--     macrotext. PRE never overwrites the action state.
-- db.extra: 'on' always action; 'off' never action; 'auto' action when the
-- native extra action is present, otherwise the item/spell macro or no payload.
-- Never writes a setting or another addon's state.
function lootRefresh.questArea.stamp(itemID, meta)
	local questID = itemID and lootRefresh.questArea.byItem and lootRefresh.questArea.byItem[itemID]
	lootRefresh.questArea.applied = questID and meta and meta.questID == questID
		and {id = itemID, questID = questID} or nil
end
local function applyFallbackState()
	if not S.button then return end
	if inCombat() then S.pending = true; return end
	S.appliedCandidate = nil
	lootRefresh.questArea.applied = nil
	S.actionId = resolveExtraActionId()
	-- 0.12.1 module master toggle: same entry point as extra='off' below,
	-- but with no payload at all (the snippet then hides the S.button).
	local moduleOff = (db.enabled == false)
	local hasItem = (not moduleOff) and S.currentItem ~= nil
	local hasSpell = (not moduleOff) and (db.mode == 'spell' and db.spell ~= nil
		and db.spell.name ~= nil)
	local wantAction
	if moduleOff or db.extra == 'off' then
		wantAction = false
	elseif db.extra == 'on' then
		wantAction = true
	else
		wantAction = ns.Candidates.hasNativeExtraAction()
	end
	if wantAction then
		-- Same protected type=action path a selected 'action' candidate uses.
		applyActionState(S.actionId)
		return
	end
	S.button:SetAttribute('mode', db.mode or 'item')
	S.useAction = false
	S.button:SetAttribute('useAction', false)
	S.button:SetAttribute('type', 'macro')
	S.button:SetAttribute('action', nil)
	S.button:SetAttribute('macroSpell1', nil)
	S.button:SetAttribute('macroSpell2', nil)
	S.button:SetAttribute('macroItemSecondary', nil)
	S.button:SetAttribute('hasSecondary', false)
	if hasItem then
		S.button:SetAttribute('macroItem1', pressOneBody('/use', S.currentItem))
		S.button:SetAttribute('macroItem2', secondCast('/use', S.currentItem))
	else
		S.button:SetAttribute('macroItem1', nil)
		S.button:SetAttribute('macroItem2', nil)
	end
	-- 0.11.0: mirror the same targets as direct secure attributes so the
	-- ATTRIBUTE_HANDLER snippet knows the S.button has something to run.
	setTargetAttributes(hasItem and S.currentItem or nil,
		hasSpell and db.spell.id or nil)
	if hasSpell then
		S.fallback = 'spell'
	elseif hasItem then
		S.fallback = 'item'
	else
		S.button:SetAttribute('macrotext', nil)
		S.fallback = 'none'
	end
end

local function bestAutoItem()
	if db.questItems == false then return nil end
	local best = db.candidates[1]
	if best and best.kind == 'item' and best.meta.autoEligible then return best end
end

-- AUTO borrows Y for the highest-ranked eligible quest item.
-- ExtraQuestButton's item attribute does not prove association.
local function refreshItemMacro()
	if not S.button then return end
	if inCombat() then S.pending = true; return end
	if db.enabled == false then applyFallbackState(); return end
	if S.candidateActive then
		local c = ns.Candidates.selectedCandidate()
		if c and (c.kind ~= 'item' or db.questItems ~= false) then stampCandidate(c); return end
	end
	if isAddonLoaded('ExtraQuestButton') then S.eqbLoaded = true end

	local best = bestAutoItem()
	local resolved, source = best and best.key, best and best.meta.source
	if resolved ~= S.currentItem and db.mode == 'item' then S.button:SetAttribute('step', 1) end
	S.currentItem = resolved
	S.currentSource = resolved and source or 'fallback'
	applyFallbackState()
	if S.fallback == 'item' and db.mode == 'item' and best then lootRefresh.questArea.stamp(best.id, best.meta) end
end

--------------------------------------------------------------------------------

-- Stamp the selected auto candidate. OUT OF COMBAT only; in combat the existing
-- secure state keeps running and PLAYER_REGEN_ENABLED applies the new one.
-- db.mode / db.spell are never written here (only the S.button 'mode' attribute).
stampCandidate = function(c, keepStep)
	if not S.button or not c then return end
	-- Only a positively completed quest (readable IsComplete==true at scan
	-- time) clears a manual pick; 'quest-not-active' from unreadable
	-- IsOnQuest is treated as active by discovery and must not clear.
	if c.kind == 'item' and c.meta and c.meta.autoReason == 'quest-complete' then
		S.candidateActive = false
		say('CPEQ: stale-clear reason=quest-complete item=' .. tostring(c.id))
		refreshItemMacro()
		return
	end
	if inCombat() then S.pending = true; return end
	if c.kind == 'item' and db.questItems == false then refreshItemMacro(); return end
	local step = keepStep and S.button:GetAttribute('step') or 1
	if c.kind == 'action' then
		applyActionState(c.id)
		S.currentItem, S.currentSource = nil, 'fallback'
	elseif c.kind == 'spell' then
		local _, name = resolveSpell(c.id)
		if not name or name == '' then
			name = (c.meta and c.meta.name) or ('spell:' .. c.id)
		end
		applyCastState('spell', c.id, name)
		S.currentItem, S.currentSource = nil, 'fallback'
	else
		applyCastState('item', c.id)
		S.currentItem, S.currentSource = 'item:' .. c.id, 'candidate'
	end
	lootRefresh.questArea.stamp(c.kind == 'item' and c.id, c.meta)
	S.button:SetAttribute('step', step)
	S.appliedCandidate = c.key
	ns.Presentation.refreshIcon()
end

-- Re-read the read-only sources; a selected candidate is re-stamped only out of

S.readBindingAction = function(key)
	local f = rawget(_G, 'GetBindingAction')
	if type(f) ~= 'function' then return nil end
	local ok, action = pcall(f, key)
	if not ok or action == nil then return nil end
	return tostring(action)
end

-- 'yes' only when PAD4 really runs our S.button. Read-only text comparison.
local function bindingMatch(action)
	if type(action) ~= 'string' or action == '' or action == 'NONE' then
		return 'unknown'
	end
	local want = ('click %s:leftbutton'):format(BUTTON_NAME):lower()
	if action:lower():find(want, 1, true) then return 'yes' end
	if action:find(BUTTON_NAME, 1, true) then return 'yes' end
	return 'no'
end
M.BindingMatch = bindingMatch

-- 0.11.0 -- SECURE SNIPPET BINDING (pattern borrowed from ExtraQuestButton,
-- ExtraQuestButton/addon.lua:97-130 UpdateBinding).
--
-- 역조회 결과에 선택한 키가 있어야 한다. 대체 명령도 같은 조건을 적용한다.
local function resolveBindingParent()
	local configured = db.bindParent
	if configured == 'off' or not configured then return configured, nil end
	local getter = rawget(_G, 'GetBindingKey')
	local function hasKey(cmd)
		if type(getter) ~= 'function' then return false end
		local ok, key1, key2 = pcall(getter, cmd)
		return ok and (key1 == configured or key2 == configured)
	end
	local command = S.readBindingAction(configured)
	if not command or command == '' or command == 'NONE' then
		command = configured
	end
	if hasKey(command) then return configured, command end
	if command ~= 'EXTRAACTIONBUTTON1' and configured:find('PAD', 1, true)
		and hasKey('EXTRAACTIONBUTTON1') then
		return configured, 'EXTRAACTIONBUTTON1'
	end
	return configured, nil
end
M.ResolveBindingParent = resolveBindingParent

local function bindingDiag()
	local pad4 = S.readBindingAction('PAD4') or 'none'
	local alt = S.readBindingAction('ALT-PAD4') or 'none'
	local shown, enabled = 'none', 'none'
	if S.button and type(S.button.IsShown) == 'function' then
		local ok, v = pcall(S.button.IsShown, S.button)
		if ok then shown = tostring(v == true) end
	end
	if S.button and type(S.button.IsEnabled) == 'function' then
		local ok, v = pcall(S.button.IsEnabled, S.button)
		if ok then enabled = tostring(v == true) end
	end
	local keyName, command = resolveBindingParent()
	local hint
	if db.bindParent == 'off' then
		hint = 'secure snippet off; set Y (PAD4) in game to /click CPEQButton'
	elseif bindingMatch(pad4) == 'yes' then
		hint = 'PAD4 already clicks our button; the snippet re-asserts it'
	elseif command then
		hint = ('secure snippet borrows %s from the %s binding')
			:format(tostring(keyName), tostring(command))
	else
		hint = 'secure snippet has no resolvable key for ' .. tostring(keyName)
	end
	return table.concat({
		('CPEQ bind: mode=%s key=PAD4 action=%s altAction=%s match=%s button=%s shown=%s enabled=%s bindParent=%s bindingCommand=%s driver=%s'):format(
			tostring(db.bindMode), pad4, alt, bindingMatch(pad4), BUTTON_NAME, shown, enabled,
			tostring(db.bindParent), tostring(command or 'none'),
			tostring(S.lastDriver or 'none')),
		'CPEQ bind: hint=' .. hint,
	}, '\n')
end
M.BindingDiag = bindingDiag

-- Stamp the snippet and the state driver. OUT OF COMBAT only; in combat we set
-- `S.pendingBind` and PLAYER_REGEN_ENABLED applies it (the ExtraQuestButton
-- `addon:DeferMethod(self, 'UpdateBinding')` defer pattern).
--
-- State driver (ExtraQuestButton/addon.lua:120):
--   * the default PAD4 key competes with the native extra action bar, so the
--     bar (and any pet battle) hides us -> releases the key to ConsolePort
--     or to the base EXTRAACTIONBUTTON1 binding;
--   * any other key only yields during a pet battle.
-- `S.bindingStamp` is written last: it always changes, so the freshly stamped
-- snippet runs once and (re)registers the key even when the driver's own
-- 'state-visible' value did not change.
local function updateBinding()
	if not S.button then return end
	if inCombat() then S.pendingBind = true; return end
	S.pendingBind = false

	local keyName, command = resolveBindingParent()
	local snippet, driver
	if command then
		local layers = rawget(_G, 'ConsolePortLayers')
		local routed = layers and type(S.button.SetFrameRef) == 'function'
			and type(layers.GetAttribute) == 'function'
			and type(layers:GetAttribute('Claim')) == 'string'
			and type(layers:GetAttribute('Release')) == 'string'
		if routed and not S.button:GetAttribute('frameref-CPEQLayers') then
			S.button:SetFrameRef('CPEQLayers', layers)
		end
		snippet = ATTRIBUTE_HANDLER:format(command, keyName, routed and 'true' or 'false')
		if keyName == 'PAD4' then
			driver = '[extrabar][petbattle] hide; show'
		else
			driver = '[petbattle] hide; show'
		end
	end

	if snippet ~= S.lastSnippet and S.lastSnippet ~= nil then
		-- 기존 핸들러가 살아 있을 때 보안 컨텍스트에서 소유 바인딩을 해제한다.
		S.button:SetAttribute('binding-release', S.bindingStamp + 1)
	end
	if snippet ~= S.lastSnippet then
		S.button:SetAttribute('_onattributechanged', snippet)
		S.lastSnippet = snippet
	end
	if driver ~= S.lastDriver then
		if type(UnregisterStateDriver) == 'function' then
			UnregisterStateDriver(S.button, 'visible')
		end
		if driver and type(RegisterStateDriver) == 'function' then
			RegisterStateDriver(S.button, 'visible', driver)
		end
		S.lastDriver = driver
		if not driver then
			-- 드라이버 해제는 이전 상태를 지우지 않으므로 수동 클릭 상태로 복구한다.
			S.button:SetAttribute('state-visible', nil)
			S.button:Show()
		end
	end

	S.bindingStamp = S.bindingStamp + 1
	S.button:SetAttribute('binding', S.bindingStamp)
	S.appliedBindingKey = command and keyName or nil
	ns.Presentation.refreshSmartCrossbar()
end
M.UpdateBinding = updateBinding

-- 0.11.2 (P4): UPDATE_BINDINGS must not re-stamp in the SAME frame.
-- Coalesce binding changes and let ConsolePort finish its deferred refresh
-- before resolving the underlying key again. In combat updateBinding only
-- sets S.pendingBind; PLAYER_REGEN_ENABLED applies protected changes.
local bindDeferred = false
local function deferUpdateBinding()
	if inCombat() then updateBinding(); return end
	if bindDeferred then return end
	local function run()
		bindDeferred = false
		updateBinding()
	end
	local nextFrame = rawget(_G, 'RunNextFrame')
	if type(nextFrame) == 'function' then
		bindDeferred = true
		local ok = pcall(nextFrame, run)
		if not ok then bindDeferred = false; updateBinding() end
		return
	end
	local timer = rawget(_G, 'C_Timer')
	if timer and type(timer.After) == 'function' then
		bindDeferred = true
		local ok = pcall(timer.After, 0, run)
		if not ok then bindDeferred = false; updateBinding() end
		return
	end
	-- No scheduler on this client: the old same-frame behaviour is the only
	-- thing left, and it is still guarded by `S.pendingBind` in combat.
	updateBinding()
end
M.DeferUpdateBinding = deferUpdateBinding

-- Factor the secure wiring so it can be re-applied on regen WITHOUT wrapping
-- twice (which would stack two PRE preBodies and corrupt the step sequence).

-- Known-spell revalidation (0.13.8): true=known, false=provably gone,
-- nil=unknown/API absent. Only an explicit false clears the assignment.
local function spellStillKnown(id)
	if not id then return nil end
	local fns = {}
	local cs = rawget(_G, 'C_Spell')
	if type(cs) == 'table' and type(cs.IsPlayerSpell) == 'function' then
		fns[#fns + 1] = cs.IsPlayerSpell
	end
	local g = rawget(_G, 'IsPlayerSpell')
	if type(g) == 'function' then fns[#fns + 1] = g end
	for _, fn in ipairs(fns) do
		local ok, r = pcall(fn, id)
		if ok and readable(r) then return r == true end
	end
	return nil
end

local function stampCurrent()
	if not S.button or inCombat() then return end
	if db.enabled == false then applyFallbackState(); return end
	if S.candidateActive then
		local c = ns.Candidates.selectedCandidate()
		if c and (c.kind ~= 'item' or db.questItems ~= false) then stampCandidate(c); return end
	end
	refreshItemMacro()
	-- In the action S.fallback state the item/spell macros are intentionally
	-- absent: PRE must not be given anything to switch back to.
	if S.useAction then return end
	if db.mode == 'spell' and db.spell then
		if spellStillKnown(db.spell.id) == false then
			-- 0.13.8: unlearned spell clears to the item path already stamped
			-- above; db.spell is kept so relearning restamps on SPELLS_CHANGED.
			say('CPEQ: stale-clear reason=spell-gone spell=' .. tostring(db.spell.name))
			db.mode = 'item'
		else
			stampSpell(db.spell.id, db.spell.name)
		end
	end
end

local function setSpell(input, quiet)
	local id, name = resolveSpell(input)
	if not name or name == '' then
		say('CPEQ: unknown spell: ' .. tostring(input))
		return false
	end
	-- An explicit manual choice takes over from a cycled candidate.
	S.candidateActive = false
	db.spell = { id = id, name = name }
	db.mode = 'spell'
	if S.button then
		if inCombat() then
			S.pending = true
		else
			S.button:SetAttribute('step', 1)
			-- stampCurrent re-derives the state: 'auto' may still prefer the
			-- action, in which case no spell macro is stamped at all.
			stampCurrent()
			ns.Presentation.refreshIcon()
		end
	end
	if not quiet then
		say('CPEQ: spell mode -> ' .. name .. (id and (' (' .. id .. ')') or ''))
	end
	return true
end

local function resetStep()
	if not S.button or inCombat() then return false end
	S.button:SetAttribute('step', 1)
	return true
end

-- Changing the anchor re-stamps secure attributes, so it is INSECURE: out of
-- combat only. In combat we persist the choice and set S.pending; the
-- PLAYER_REGEN_ENABLED handler re-stamps both modes from the new value.
local function setAnchor(value, quiet)
	local anchor = (value == 'target') and 'target' or 'cursor'
	db.anchor = anchor
	if S.button then
		if inCombat() then
			S.pending = true
		else
			stampCurrent()
		end
	end
	if not quiet then
		say('CPEQ: anchor -> ' .. anchor
			.. ((S.button and inCombat()) and ' (applies after combat)' or ''))
	end
	return anchor
end

-- Changing the press-1 cast mode re-stamps macro1, so it is INSECURE like the
-- anchor: out of combat only; in combat persist + S.pending, re-stamp on regen.
local function setCastMode(value, quiet)
	local mode = (value == 'aim') and 'aim' or 'soft'
	db.castmode = mode
	if S.button then
		if inCombat() then
			S.pending = true
		else
			stampCurrent()
		end
	end
	if not quiet then
		say('CPEQ: castmode -> ' .. mode
			.. ((S.button and inCombat()) and ' (applies after combat)' or ''))
	end
	return mode
end

-- 0.11.22: extracted verbatim from the slash handlers below so the CP
-- registry callbacks share the exact same apply + combat-defer path
-- (slash keeps its chat lines; quiet suppresses them for callbacks).
function M.SetExtra(value, quiet)
	local v = value
	S.candidateActive = false -- explicit policy takes over
	db.extra = v
	if S.button and inCombat() then
		S.pending = true
		if not quiet then say('CPEQ: extra -> ' .. v .. ' (applies after combat)') end
	else
		stampCurrent()
		ns.Presentation.refreshIcon()
		if not quiet then say('CPEQ: extra -> ' .. v) end
	end
	return v
end

-- Smart module master toggle (0.12.1): same apply shape as M.SetExtra.
-- Off clears the payload through stampCurrent (S.pending in combat) and
-- hides the S.button; on restamps via the same path. S.candidateActive and
-- db.extra are deliberately untouched, so re-enable restores prior behavior.
function M.SetEnabled(on, quiet)
	db.enabled = on and true or false
	if S.button then
		if inCombat() then
			S.pending = true
		else
			stampCurrent()
			if db.enabled then
				if S.button.Show then pcall(S.button.Show, S.button) end
			elseif S.button.Hide then
				pcall(S.button.Hide, S.button)
			end
		end
	end
	ns.Presentation.refreshIcon()
	if not quiet then
		say('CPEQ: smart -> ' .. (db.enabled and 'on' or 'off')
			.. ((S.button and inCombat()) and ' (applies after combat)' or ''))
	end
	return db.enabled
end

-- Quest-item candidate toggle (0.13.0): gates at candidate selection
-- entry points only (bestAutoItem/stampCandidate/refreshItemMacro);
-- stored candidates and spell/extra paths are untouched.
function M.SetQuestItems(on, quiet)
	db.questItems = on and true or false
	if S.button then
		if inCombat() then
			S.pending = true
		else
			stampCurrent()
		end
	end
	ns.Presentation.refreshIcon()
	if not quiet then
		say('CPEQ: questItems -> ' .. (db.questItems and 'on' or 'off')
			.. ((S.button and inCombat()) and ' (applies after combat)' or ''))
	end
	return db.questItems
end

-- Mode switch (item <-> spell) without resolving a spell: the generalized
-- form of the old slash 'item' branch. A manual mode choice takes over
-- from a cycled candidate, exactly like the slash commands did.
function M.SetMode(value, quiet)
	local mode = (value == 'spell') and 'spell' or 'item'
	S.candidateActive = false
	db.mode = mode
	if S.button and not inCombat() then
		S.button:SetAttribute('step', 1)
		stampCurrent()
	else
		S.pending = true
	end
	ns.Presentation.refreshIcon()
	if not quiet then say('CPEQ: ' .. mode .. ' mode') end
	return mode
end

function M.SetIconEnabled(on, quiet)
	db.icon = on and true or false
	if not db.icon and S.iconOverlay then S.iconOverlay:Hide() end
	ns.Presentation.refreshIcon()
	if not quiet then say('CPEQ: icon ' .. (db.icon and 'on' or 'off')) end
	return db.icon
end



ns.Actions.stampCurrent = stampCurrent
ns.Actions.stampCandidate = stampCandidate
ns.Actions.refreshItemMacro = refreshItemMacro
ns.Actions.applyFallbackState = applyFallbackState
ns.Actions.setSpell = setSpell
ns.Actions.setAnchor = setAnchor
ns.Actions.setCastMode = setCastMode
ns.Actions.resetStep = resetStep
ns.Actions.resolveSpell = resolveSpell
ns.Actions.stampSpell = stampSpell
ns.Actions.bestAutoItem = bestAutoItem
ns.Actions.castModeName = castModeName
ns.Actions.updateBinding = updateBinding
ns.Actions.deferUpdateBinding = deferUpdateBinding
ns.Actions.resolveBindingParent = resolveBindingParent
ns.Actions.bindingDiag = bindingDiag
M.SetSpell = setSpell
M.RefreshItemMacro = refreshItemMacro
M.ResetStep = resetStep
M.SetAnchor = setAnchor
M.SetCastMode = setCastMode
M.GetCastMode = castModeName
M.SetBindParent = function(value)
	db.bindParent = value
	updateBinding()
	return db.bindParent
end
