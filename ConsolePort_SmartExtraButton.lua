-- ConsolePort_SmartExtraButton
-- Standalone child addon. Owns ONE smart secure button bound to RB+Y (ALT-PAD4).
-- It replaces the "bind ALT-PAD4 EXTRAQUESTBUTTON" override with a /click of
-- OUR OWN button, so the same press can do two-stage ground targeting:
--   press 1: /cast (or /use) the ability  -> starts targeting / shows reticle
--   press 2: /stopspelltarget + [@cursor] -> casts instantly at the centered crosshair
--
-- HARD RULE (user): never write/modify ConsolePort settings.
--   This file does NOT call ConsolePort / CPAPI APIs, does NOT SetCVar
--   (camera/cursor), and does NOT touch ConsolePort SavedVariables. It only
--   creates its own frames, its own SavedVariablesPerCharacter (CPSEBDB), and
--   its own key override binding. The centered cursor is CONSUMED as-is from
--   the player's existing setup; we never change it.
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
_G.CPSEB = M

local inCombatOverride = nil -- test-only override via M.SetInCombat
local button, header, events
local wrapped, pending
local currentItem = nil

-- PRE runs in the restricted environment with `self` = the wrapped button.
-- It must use only secure attributes (no secret-value reads, no protected API).
local PRE = table.concat({
	"local mode = self:GetAttribute('mode') or 'item'",
	"local s = self:GetAttribute('step') or 1",
	"local key = (mode == 'spell' and 'macroSpell' or 'macroItem') .. s",
	"self:SetAttribute('macrotext', self:GetAttribute(key))",
	"self:SetAttribute('step', (s % 2) + 1)",
}, '\n')

local function inCombat()
	if inCombatOverride ~= nil then return inCombatOverride end
	return (InCombatLockdown and InCombatLockdown()) or false
end

local function say(...)
	if print then print(...) end
end

-- db is OUR OWN SavedVariablesPerCharacter. Never a ConsolePort db.
local db = rawget(_G, 'CPSEBDB')
if type(db) ~= 'table' then
	db = {}
	_G.CPSEBDB = db
end
if db.mode == nil then db.mode = 'item' end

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
	button:SetAttribute('macroSpell1', '/cast ' .. name)
	button:SetAttribute('macroSpell2', '/stopspelltarget\n/cast [@cursor] ' .. name)
end

-- OUT OF COMBAT only. Read ExtraQuestButton's `item` attribute (read-only) and
-- stamp the item macros. If there is no current quest item, fall back to a
-- harmless /click ExtraQuestButton so the original addon still handles it.
local function refreshItemMacro()
	if not button then return end
	if inCombat() then pending = true; return end
	local eqb = rawget(_G, 'ExtraQuestButton')
	local itemAttr
	if eqb and type(eqb.GetAttribute) == 'function' then
		itemAttr = eqb:GetAttribute('item')
	end
	if type(itemAttr) == 'string' and itemAttr ~= '' then
		button:SetAttribute('macroItem1', '/use ' .. itemAttr)
		button:SetAttribute('macroItem2', '/stopspelltarget\n/use [@cursor] ' .. itemAttr)
		currentItem = itemAttr
	else
		button:SetAttribute('macroItem1', '/click ExtraQuestButton')
		button:SetAttribute('macroItem2', '/click ExtraQuestButton')
		currentItem = nil
	end
end

-- Factor the secure wiring so it can be re-applied on regen WITHOUT wrapping
-- twice (which would stack two PRE preBodies and corrupt the step sequence).
local function applyWiring()
	if not button then return end
	if not wrapped and SecureHandlerWrapScript then
		SecureHandlerWrapScript(button, 'OnClick', header, PRE)
		wrapped = true
	end
	-- The override binding is OUR OWN. Re-asserting it is idempotent and repairs
	-- an override the game may have cleared (e.g. on spec change).
	if SetOverrideBindingClick then
		SetOverrideBindingClick(button, true, 'ALT-PAD4', 'CPSEBSmartButton')
	end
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
		header = CreateFrame('Frame', 'CPSEBHeader', nil, 'SecureHandlerBaseTemplate')
	end
	button = CreateFrame('Button', 'CPSEBSmartButton', UIParent,
		'SecureActionButtonTemplate,SecureHandlerBaseTemplate')
	button:RegisterForClicks('AnyUp')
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
		say('CP Smart: unknown spell: ' .. tostring(input))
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
		end
	end
	say('CP Smart: spell mode -> ' .. name .. (id and (' (' .. id .. ')') or ''))
	return true
end

local function resetStep()
	if not button or inCombat() then return false end
	button:SetAttribute('step', 1)
	return true
end

local function slash(msg)
	local cmd, rest = tostring(msg or ''):match('^(%S+)%s*(.-)$')
	cmd = (cmd or ''):lower()
	if cmd == 'spell' then
		if rest and rest ~= '' then
			setSpell(rest)
		else
			say('CP Smart: usage: /cpsmart spell <name|id>')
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
		say('CP Smart: item mode')
	elseif cmd == 'reset' then
		if resetStep() then
			say('CP Smart: step reset')
		else
			say('CP Smart: cannot reset while in combat')
		end
	elseif cmd == 'status' then
		local sp = db.spell or {}
		say(('CP Smart: mode=%s spell=%s(id=%s) item=%s step=%s binding=%s'):format(
			tostring(db.mode), tostring(sp.name), tostring(sp.id),
			tostring(currentItem),
			button and tostring(button:GetAttribute('step')) or 'none',
			wrapped and 'ALT-PAD4->CPSEBSmartButton' or 'none'))
	else
		say('CP Smart: /cpsmart spell <name|id> | item | reset | status')
	end
end

local function ensureEvents()
	if events then return events end
	events = CreateFrame('Frame', 'CPSEBEvents')
	events:RegisterEvent('PLAYER_LOGIN')
	events:RegisterEvent('QUEST_LOG_UPDATE')
	events:RegisterEvent('ZONE_CHANGED')
	events:RegisterEvent('PLAYER_REGEN_ENABLED')
	events:SetScript('OnEvent', function(_, event)
		if event == 'PLAYER_REGEN_ENABLED' then
			ensureButton()
			applyWiring()
			if button then button:SetAttribute('step', 1) end
			stampCurrent()
			pending = false
			return
		end
		-- PLAYER_LOGIN / QUEST_LOG_UPDATE / ZONE_CHANGED: the quest item can
		-- change at any of these points, so re-read it (out of combat only).
		refreshItemMacro()
	end)
end

ensureEvents()
ensureButton()

M.PRE = PRE
M.EnsureButton = ensureButton
M.SetSpell = setSpell
M.RefreshItemMacro = refreshItemMacro
M.GetButton = function() return button end
M.GetDB = function() return db end
M.GetHeader = function() return header end
M.SetInCombat = function(v) inCombatOverride = v end
M.ResetStep = resetStep
M.IsPending = function() return pending end
M.slash = slash

_G.SLASH_CPSMART1 = '/cpsmart'
_G.SLASH_CPSMART2 = '/cpsb'
_G.SlashCmdList = _G.SlashCmdList or {}
_G.SlashCmdList.CPSMART = slash

return M
