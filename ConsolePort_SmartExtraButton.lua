-- ConsolePort_SmartExtraButton
-- Standalone child addon. Owns ONE smart secure button bound to RB+Y (ALT-PAD4).
-- It replaces the "bind ALT-PAD4 EXTRAQUESTBUTTON" override with a /click of
-- OUR OWN button, so the same press can do two-stage ground targeting:
--   press 1: /cast (or /use) the ability  -> starts targeting / shows reticle
--   press 2: /stopspelltarget + [@cursor] (default) -> casts instantly at the cursor
--
-- SECOND-PRESS ANCHOR (db.anchor, our own CPSEBDB, default 'target'):
--   'cursor': /stopspelltarget .. /cast (or /use) [@cursor] <spell|item>
--   'target': /stopspelltarget .. /cast (or /use) [@target] <spell|item>
-- '@target' is an EXPERIMENT for setups where the game cursor and the
-- crosshair are misaligned (diag reports a large dx/dy): it casts at the
-- current target instead of the cursor for ground-targeted spells. Some
-- spells may reject it; verify in-game. Switch with
-- /cpsmart anchor cursor|target (or the /cpsmart target shortcut). Neither
-- anchor writes any ConsolePort setting or CVar. Note: /cpsmart cursor alone
-- stays a read-only DIAGNOSTIC alias, NOT an anchor setter.
--
-- HARD RULE (user): never write/modify ConsolePort settings.
--   This file does NOT call ConsolePort / CPAPI APIs and does NOT touch
--   ConsolePort SavedVariables. It creates its own frames, its own
--   SavedVariablesPerCharacter (CPSEBDB), and its own key override binding.
--
--   USER-APPROVED EXCEPTION -- exactly TWO game CVars are written (at load,
--   on PLAYER_LOGIN, and after combat) so the crosshair alignment survives a
--   full game restart:
--     GamePadCursorCenteredEmulation = '1'     (hide the game cursor)
--     CursorCenteredYPos             = '0.675' (crosshair at its original height)
--   User found 0.52 too low; restored to the original 0.675. Adjust with
--   /cpsmart y <0.01..0.99> if needed. Previously verified via /cpsmart diag:
--   dy=-16.6, emu=1, ypos=0.52 while
--   mouseAlwaysCentered=false. NO other CVar is touched: NOT
--   GamePadCursorCentering, NOT mouseAlwaysCentered, and NOT any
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
_G.CPSEB = M

-- The ONLY two game CVars this addon is allowed to write. Exact values were
-- verified in-game (see header comment). Do not add a third.
local WANT_CENTER_EMULATION = '1'
local WANT_CROSSHAIR_Y = '0.675'

local inCombatOverride = nil -- test-only override via M.SetInCombat
local button, header, events
local wrapped, pending
local currentItem = nil
local lastCVarWrites = {} -- what applyTargetingCVars wrote on its last run

-- PRE runs in the restricted environment with `self` = the wrapped button.
-- It must use only secure attributes (no secret-value reads, no protected API).
local FALLBACK_CLICK = '/click ExtraQuestButton'
local SECONDARY_CLICK = '/click ExtraActionButton1'

local PRE = table.concat({
	"local mode = self:GetAttribute('mode') or 'item'",
	"local s = self:GetAttribute('step') or 1",
	"local key = (mode == 'spell' and 'macroSpell' or 'macroItem') .. s",
	"local macro = self:GetAttribute(key)",
	"local alt = self:GetAttribute('macroItemSecondary')",
	"if mode == 'item' and alt and macro == '" .. FALLBACK_CLICK .. "' then",
	"  macro = macro .. '\\n' .. alt",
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
local db = rawget(_G, 'CPSEBDB')
if type(db) ~= 'table' then
	db = {}
	_G.CPSEBDB = db
end
if db.mode == nil then db.mode = 'item' end
-- Second-press cast anchor. 'target' is the DEFAULT (user asked to switch):
-- the crosshair sits at its original height, so @cursor misses by ~140px and
-- @target is the chosen workaround. 'cursor' is still accepted for fallback.
-- Stored in OUR db, never a ConsolePort setting. Invalid values -> 'target'.
if db.anchor ~= 'cursor' and db.anchor ~= 'target' then db.anchor = 'target' end
-- Crosshair on/off (merged child addon). Default ON; stored in OUR db only.
if db.xhair == nil then db.xhair = true end

-- Build the second-press macro for either mode. Every stamp goes through here
-- so changing db.anchor re-stamps both the spell and the item macro.
local function secondCast(verb, subject)
	local anchor = (db.anchor == 'target') and '@target' or '@cursor'
	return '/stopspelltarget\n' .. verb .. ' [' .. anchor .. '] ' .. subject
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
	button:SetAttribute('macroSpell1', '/cast ' .. name)
	button:SetAttribute('macroSpell2', secondCast('/cast', name))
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

-- OUT OF COMBAT only. Priority: ExtraQuestButton's `item` attribute, then our
-- own read-only quest-log scan, then the harmless fallback. Never writes a
-- setting to make an item appear.
local function refreshItemMacro()
	if not button then return end
	if inCombat() then pending = true; return end
	local eqb = rawget(_G, 'ExtraQuestButton')
	local itemAttr
	if eqb and type(eqb.GetAttribute) == 'function' then
		itemAttr = eqb:GetAttribute('item')
	end

	local resolved
	if type(itemAttr) == 'string' and itemAttr ~= '' then
		resolved = itemAttr
	else
		local id = itemFromQuestLog()
		if id then resolved = 'item:' .. id end
	end

	if resolved then
		button:SetAttribute('macroItem1', '/use ' .. resolved)
		button:SetAttribute('macroItem2', secondCast('/use', resolved))
		button:SetAttribute('macroItemSecondary', nil)
		currentItem = resolved
	else
		button:SetAttribute('macroItem1', FALLBACK_CLICK)
		button:SetAttribute('macroItem2', FALLBACK_CLICK)
		-- Secondary fallback is only attempted when the global button is absent.
		if eqb then
			button:SetAttribute('macroItemSecondary', nil)
		else
			button:SetAttribute('macroItemSecondary', SECONDARY_CLICK)
		end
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
	say('CP Smart: anchor -> ' .. anchor
		.. ((button and inCombat()) and ' (applies after combat)' or ''))
	return anchor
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
		'CPSEBCrosshairFrame',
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
		'CP Smart diag: ' .. cur .. ' ' .. xh .. ' ' .. delta,
		(' ctr=%s emu=%s ypos=%s %s'):format(
			cvarText('GamePadCursorCentering'),
			cvarText('GamePadCursorCenteredEmulation'),
			cvarText('CursorCenteredYPos'), mac),
		(' mode=%s step=%s item=%s spell=%s anchor=%s xhair=%s'):format(
			tostring(db.mode),
			button and tostring(button:GetAttribute('step')) or 'none',
			tostring(currentItem), tostring(sp.name), tostring(db.anchor),
			db.xhair == false and 'off' or 'on'),
	}, '\n')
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

-- Toggle persisted in OUR CPSEBDB. No CVar / ConsolePort write here.
local function setCrosshairEnabled(enabled)
	local on = enabled and true or false
	db.xhair = on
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
	if crosshairFrame then return crosshairFrame end
	if not CreateFrame then return nil end
	crosshairY = readCrosshairY()
	crosshairFrame = CreateFrame('Frame', 'CPSEBCrosshairFrame', UIParent)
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

-- /cpsmart y writes ONLY the already-approved CursorCenteredYPos CVar and
-- repositions immediately. Never touches any other CVar or ConsolePort setting.
local function setCrosshairY(value)
	local n = tonumber(value)
	if not n or n < 0.01 or n > 0.99 then
		say('CP Smart: usage: /cpsmart y <0.01..0.99>')
		return false
	end
	if SetCVar then SetCVar('CursorCenteredYPos', tostring(n)) end
	crosshairY = n
	setCrosshairPosition(crosshairScale or STARTING_SCALE)
	say('CP Smart: CursorCenteredYPos -> ' .. tostring(n))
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
		local line = ('CP Smart: mode=%s spell=%s(id=%s) item=%s step=%s binding=%s anchor=%s xhair=%s ypos=%s'):format(
			tostring(db.mode), tostring(sp.name), tostring(sp.id),
			tostring(currentItem),
			button and tostring(button:GetAttribute('step')) or 'none',
			wrapped and 'ALT-PAD4->CPSEBSmartButton' or 'none',
			tostring(db.anchor),
			db.xhair == false and 'off' or 'on',
			cvarText('CursorCenteredYPos'))
		say(line .. '\n' .. diag())
	elseif cmd == 'anchor' then
		local a = tostring(rest or ''):lower():match('^%s*(.-)%s*$') or ''
		if a == 'cursor' or a == 'target' then
			setAnchor(a)
		else
			say('CP Smart: usage: /cpsmart anchor cursor|target')
		end
	elseif cmd == 'target' then
		setAnchor('target')
	elseif cmd == 'xhair' then
		local v = tostring(rest or ''):lower():match('^%s*(.-)%s*$') or ''
		if v == 'on' or v == 'off' then
			setCrosshairEnabled(v == 'on')
		else
			say('CP Smart: usage: /cpsmart xhair on|off')
		end
	elseif cmd == 'y' then
		setCrosshairY(rest)
	elseif cmd == 'diag' or cmd == 'cursor' then
		-- Diagnostic alias only: /cpsmart cursor prints read-only diagnostics,
		-- it does NOT set the anchor. Use /cpsmart anchor cursor for that.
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
		say(('CP Smart cvars: emu=%s(want=%s,wrote=%s) ypos=%s(want=%s,wrote=%s)')
			:format(cvarText('GamePadCursorCenteredEmulation'), WANT_CENTER_EMULATION,
				wrote('GamePadCursorCenteredEmulation'),
				cvarText('CursorCenteredYPos'), WANT_CROSSHAIR_Y,
				wrote('CursorCenteredYPos')))
	else
		say('CP Smart: /cpsmart spell <name|id> | item | reset | status | diag | cvars | anchor cursor|target | target | xhair on|off | y <0.01..0.99>')
	end
end

local function ensureEvents()
	if events then return events end
	events = CreateFrame('Frame', 'CPSEBEvents')
	events:RegisterEvent('PLAYER_LOGIN')
	events:RegisterEvent('QUEST_LOG_UPDATE')
	events:RegisterEvent('QUEST_ACCEPTED')
	events:RegisterEvent('QUEST_TURNED_IN')
	events:RegisterEvent('ADDON_LOADED')
	events:RegisterEvent('ZONE_CHANGED')
	events:RegisterEvent('PLAYER_REGEN_ENABLED')
	-- Soft-target events for the merged crosshair. Reused on OUR event frame;
	-- no second (unnamed) event frame is created for the crosshair.
	events:RegisterEvent('PLAYER_SOFT_ENEMY_CHANGED')
	events:RegisterEvent('PLAYER_SOFT_INTERACT_CHANGED')
	events:SetScript('OnEvent', function(_, event, arg1)
		if event == 'PLAYER_SOFT_ENEMY_CHANGED'
			or event == 'PLAYER_SOFT_INTERACT_CHANGED' then
			if db.xhair == false then return end
			handleCrosshairReaction(event == 'PLAYER_SOFT_ENEMY_CHANGED'
				and 'softenemy' or 'softinteract')
			return
		end
		if event == 'ADDON_LOADED' then
			-- Pick up an addon that loads after ours. Read-only: never Enable/Load.
			if arg1 == 'ExtraQuestButton' then refreshItemMacro() end
			return
		end
		if event == 'PLAYER_REGEN_ENABLED' then
			-- Re-apply deferred targeting CVars before clearing `pending`.
			applyTargetingCVars()
			ensureButton()
			applyWiring()
			if button then button:SetAttribute('step', 1) end
			stampCurrent()
			pending = false
			return
		end
		if event == 'PLAYER_LOGIN' then
			-- Re-assert after a fresh login in case load order differs.
			applyTargetingCVars()
			refreshItemMacro()
			return
		end
		-- Quest changes / ZONE_CHANGED: re-read the quest item out of combat
		-- only (refreshItemMacro defers in combat).
		refreshItemMacro()
	end)
end

ensureEvents()
ensureButton()
applyTargetingCVars()
-- Crosshair is built after the CVars are applied so it reads the persisted Y.
initCrosshair()
if db.xhair == false then setCrosshairEnabled(false) end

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
M.Diag = diag
M.SetAnchor = setAnchor
M.ApplyCVars = applyTargetingCVars
M.GetCVarWrites = function() return lastCVarWrites end
-- Crosshair test handles (merged child addon).
M.InitCrosshair = initCrosshair
M.GetCrosshair = function() return crosshairFrame end
M.SetCrosshairEnabled = setCrosshairEnabled
M.SetCrosshairY = setCrosshairY

_G.SLASH_CPSMART1 = '/cpsmart'
_G.SLASH_CPSMART2 = '/cpsb'
_G.SlashCmdList = _G.SlashCmdList or {}
_G.SlashCmdList.CPSMART = slash

return M
