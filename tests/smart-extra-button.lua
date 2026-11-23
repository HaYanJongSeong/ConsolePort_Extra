-- Offline host-stub harness for ConsolePort_SmartExtraButton.
-- Run from anywhere:  lua tests/smart-extra-button.lua
--                     luajit tests/smart-extra-button.lua
-- No game, no ConsolePort install, no WTF, no bindings, no real frames.
-- Stubs CreateFrame (attrs / scripts / events), SecureHandlerWrapScript,
-- SetOverrideBindingClick, InCombatLockdown, C_Spell / GetSpellInfo, a fake
-- global ExtraQuestButton button, and a fake Click() that replays the PRE body
-- with G.self = our button (same technique as the CPFM harness).

local realPrint = print

local src = debug.getinfo and debug.getinfo(1, 'S').source or nil
local file = (src and src:match('^@(.+)$')) or 'tests/smart-extra-button.lua'
local testsDir = file:match('^(.*)/[^/]*$') or '.'
local root = testsDir:match('^(.*)/[^/]*$') or '.'
local ADDON_FILE = root .. '/ConsolePort_SmartExtraButton.lua'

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

local GLOBALS_TO_CLEAR = {
	'CPSEB', 'CPSEBDB', 'CPSEBSmartButton', 'CPSEBHeader', 'CPSEBEvents',
	'ExtraQuestButton', 'UIParent', 'InCombatLockdown', 'CreateFrame',
	'SecureHandlerWrapScript', 'SetOverrideBindingClick', 'SetOverrideBinding',
	'SetBinding', 'SetCVar', 'GetCVar', 'ConsolePort', 'CPAPI',
	'C_Spell', 'GetSpellInfo', 'print', 'self',
	'SlashCmdList', 'SLASH_CPSMART1', 'SLASH_CPSMART2',
}

local SPELL_NAME_MAP = {
	[12345] = 'Fake AoE Spell',
	[67890] = 'Second Spell',
}

local function nameFor(x)
	if type(x) == 'number' then return SPELL_NAME_MAP[x] end
	for id, n in pairs(SPELL_NAME_MAP) do if n == x then return id end end
	return nil
end

local function loadMod(opts)
	opts = opts or {}
	for _, k in ipairs(GLOBALS_TO_CLEAR) do G[k] = nil end

	local T = {
		combat = opts.combat or false,
		createFrame = 0, frames = {}, createdList = {}, events = {}, scripts = {},
		wrappedList = {}, wrapped = nil,
		bindings = {}, setCVar = 0, setCVarCalls = {},
		forbidden = 0, prints = {},
	}
	ALL[#ALL + 1] = T

	-- Forbidden API traps: the addon must never call these.
	G.SetBinding = function() T.forbidden = T.forbidden + 1 end
	G.SetOverrideBinding = function() T.forbidden = T.forbidden + 1 end
	G.CPAPI = {
		SetBinding = function() T.forbidden = T.forbidden + 1 end,
		GetData = function() T.forbidden = T.forbidden + 1 end,
	}
	-- ConsolePort table with a settings subtable we snapshot and later compare.
	T.cpSettingsBefore = { GamePadCursorCentering = '1', mouseAlwaysCentered = true }
	G.ConsolePort = {
		Settings = { GamePadCursorCentering = '1', mouseAlwaysCentered = true },
		GetData = function() T.forbidden = T.forbidden + 1 end,
		SetBinding = function() T.forbidden = T.forbidden + 1 end,
	}
	G.SetCVar = function(name, value)
		T.setCVar = T.setCVar + 1
		T.setCVarCalls[name] = tostring(value)
	end
	G.GetCVar = function() return '0' end
	G.InCombatLockdown = function() return T.combat end
	G.print = function(...)
		local parts = {}
		for i = 1, select('#', ...) do parts[i] = tostring((select(i, ...))) end
		T.prints[#T.prints + 1] = table.concat(parts, '\t')
	end

	-- Record the wrap; Click() below replays body with G.self = the button.
	G.SecureHandlerWrapScript = function(frame, script, header, body)
		local w = { frame = frame, script = script, header = header, body = body }
		T.wrappedList[#T.wrappedList + 1] = w
		T.wrapped = w
	end

	G.SetOverrideBindingClick = function(owner, isPriority, key, btn)
		T.bindings[#T.bindings + 1] = {
			owner = owner, isPriority = isPriority, key = key, button = btn,
		}
	end

	G.CreateFrame = function(kind, name, parent, template)
		T.createFrame = T.createFrame + 1
		local fr = {
			kind = kind, name = name, parent = parent, template = template,
			attrs = {}, _events = {}, _scripts = {}, clicks = nil,
		}
		function fr:RegisterEvent(e) self._events[e] = true; T.events[e] = true end
		function fr:SetScript(k, fn) self._scripts[k] = fn; T.scripts[k] = fn end
		function fr:RegisterForClicks(...) self.clicks = { ... } end
		function fr:SetAttribute(k, v)
			if v == nil then self.attrs[k] = nil else self.attrs[k] = v end
		end
		function fr:GetAttribute(k) return self.attrs[k] end
		function fr:Click()
			local snip
			if T.wrapped and T.wrapped.frame == self then snip = T.wrapped.body end
			if not snip then return end
			local prev = G.self
			G.self = self
			local fn, err = loadchunk(snip, 'CPSEB_PRE')
			if not fn then error('PRE compile error: ' .. tostring(err)) end
			fn()
			G.self = prev
		end
		T.createdList[#T.createdList + 1] = fr
		if name then T.frames[name] = fr end
		if name == 'CPSEBSmartButton' then T.button = fr
		elseif name == 'CPSEBHeader' then T.header = fr
		elseif name == 'CPSEBEvents' then T.eventsFrame = fr end
		return fr
	end

	G.UIParent = { GetEffectiveScale = function() return 1 end }

	-- Spell lookup stubs (ID -> fake name; name -> fake id).
	local lookup = opts.spellNameLookup or nameFor
	G.C_Spell = {
		GetSpellName = function(id) return lookup(id) end,
		GetSpellInfo = function(x)
			if type(x) == 'number' then
				return { name = lookup(x), spellID = x }
			end
			return { name = x, spellID = lookup(x) }
		end,
	}
	G.GetSpellInfo = function(x)
		if type(x) == 'number' then return lookup(x) end
		return x, nil, nil, nil, nil, nil, lookup(x)
	end

	-- Fake global ExtraQuestButton button (p3lim style: item = 'item:ID').
	if not opts.noEqb then
		local eqb = { attrs = { item = opts.eqbItem or 'item:12345' } }
		function eqb:GetAttribute(k) return self.attrs[k] end
		function eqb:SetAttribute(k, v) self.attrs[k] = v end
		G.ExtraQuestButton = eqb
		T.eqb = eqb
	end

	local chunk, err = loadchunk(opts.source or SOURCE, ADDON_FILE)
	if not chunk then error('addon load error: ' .. tostring(err)) end
	local M = chunk('ConsolePort_SmartExtraButton')
	T.M = M
	T.fireEvent = function(event)
		local ef = T.eventsFrame
		if not ef or not ef._scripts.OnEvent then return 0 end
		ef._scripts.OnEvent(ef, event)
		return 1
	end
	return T, M
end

-- A: creation, exact templates, initial attributes, wrap + binding -------------
do
	local T, M = loadMod()
	local b = T.button
	check(b ~= nil, 'A: CPSEBSmartButton created out of combat')
	check(b and b.kind == 'Button' and b.name == 'CPSEBSmartButton'
		and b.parent == G.UIParent, 'A: named Button parented to UIParent')
	check(b and b.template == 'SecureActionButtonTemplate,SecureHandlerBaseTemplate',
		'A: exact secure templates requested')
	check(b and b.clicks and b.clicks[1] == 'AnyUp', 'A: RegisterForClicks(AnyUp)')
	check(b and b.attrs.type == 'macro', "A: initial type='macro'")
	check(b and b.attrs.step == 1, 'A: initial step=1')
	check(b and b.attrs.mode == 'item', "A: initial mode from db ('item')")
	check(b and b.attrs._onclick == nil, 'A: no dead _onclick attribute stamped')
	check(M.PRE and type(M.PRE) == 'string', 'A: PRE exposed as string')
	check(T.header ~= nil and T.header.kind == 'Frame' and T.header.name == 'CPSEBHeader'
		and T.header.parent == nil
		and T.header.template == 'SecureHandlerBaseTemplate',
		'A: CPSEBHeader created once with SecureHandlerBaseTemplate')
	check(#T.wrappedList == 1, 'A: exactly one SecureHandlerWrapScript call')
	local w = T.wrapped
	check(w and w.frame == b, 'A: wrap targets our button')
	check(w and w.script == 'OnClick', 'A: wrap is on OnClick')
	check(w and w.header == T.header, 'A: wrap uses CPSEBHeader')
	check(w and w.body == M.PRE, 'A: wrap body is exactly M.PRE')
	check(#T.bindings == 1, 'A: exactly one binding override call')
	local bd = T.bindings[1]
	check(bd and bd.owner == b and bd.isPriority == true
		and bd.key == 'ALT-PAD4' and bd.button == 'CPSEBSmartButton',
		'A: SetOverrideBindingClick(button,true,ALT-PAD4,CPSEBSmartButton)')
	check(T.events.PLAYER_LOGIN and T.events.QUEST_LOG_UPDATE
		and T.events.ZONE_CHANGED and T.events.PLAYER_REGEN_ENABLED,
		'A: all four events registered')
	check(G.SLASH_CPSMART1 == '/cpsmart' and G.SLASH_CPSMART2 == '/cpsb'
		and G.SlashCmdList.CPSMART ~= nil, 'A: slash /cpsmart + /cpsb registered')
end

-- B: item macros stamped from ExtraQuestButton's item attribute ----------------
do
	local T = loadMod({ eqbItem = 'item:987654' })
	local a = T.button.attrs
	check(a.macroItem1 == '/use item:987654', 'B: macroItem1 = /use item:987654')
	check(a.macroItem2 == '/stopspelltarget\n/use [@cursor] item:987654',
		'B: macroItem2 = /stopspelltarget + /use [@cursor] at crosshair')
	check(a.macroSpell1 == nil, 'B: no spell macro in item mode')
end

-- C: fallback when ExtraQuestButton has no item -------------------------------
do
	local T = loadMod({ noEqb = true })
	check(T.button.attrs.macroItem1 == '/click ExtraQuestButton',
		'C: fallback macroItem1 forwards via /click ExtraQuestButton')
	check(T.button.attrs.macroItem2 == '/click ExtraQuestButton',
		'C: fallback macroItem2 forwards via /click ExtraQuestButton')
	local T2 = loadMod({ eqbItem = '' })
	check(T2.button.attrs.macroItem1 == '/click ExtraQuestButton',
		'C: empty item also falls back')
end

-- D: /cpsmart spell <id> resolves name and stamps spell macros ---------------
do
	local T, M = loadMod()
	G.SlashCmdList.CPSMART('spell 12345')
	local db = M.GetDB()
	check(db.mode == 'spell', 'D: db.mode = spell')
	check(db.spell and db.spell.id == 12345 and db.spell.name == 'Fake AoE Spell',
		'D: db.spell = {id=12345, name=Fake AoE Spell}')
	local a = T.button.attrs
	check(a.macroSpell1 == '/cast Fake AoE Spell', 'D: macroSpell1 = /cast <name>')
	check(a.macroSpell2 == '/stopspelltarget\n/cast [@cursor] Fake AoE Spell',
		'D: macroSpell2 = /stopspelltarget + /cast [@cursor] <name>')
	check(a.mode == 'spell' and a.step == 1, 'D: mode=spell and step reset to 1')
end

-- E: /cpsmart spell <name> works too ----------------------------------------
do
	local T, M = loadMod()
	G.SlashCmdList.CPSMART('spell Second Spell')
	check(M.GetDB().spell.name == 'Second Spell', 'E: name input resolves to name')
	check(T.button.attrs.macroSpell1 == '/cast Second Spell',
		'E: name input stamps /cast with the given name')
end

-- F: PRE click sequence in ITEM mode: 1 -> 2 -> 1 -> 2 ------------------------
do
	local T = loadMod({ eqbItem = 'item:111' })
	local b = T.button
	b:Click()
	check(b.attrs.macrotext == '/use item:111', 'F: click1 applies macroItem1')
	check(b.attrs.step == 2, 'F: click1 advances step to 2')
	b:Click()
	check(b.attrs.macrotext == '/stopspelltarget\n/use [@cursor] item:111',
		'F: click2 applies macroItem2 (auto-cast at crosshair)')
	check(b.attrs.step == 1, 'F: click2 wraps step to 1')
	b:Click()
	check(b.attrs.macrotext == '/use item:111', 'F: click3 applies macroItem1 again')
	check(b.attrs.step == 2, 'F: click3 advances step to 2')
	b:Click()
	check(b.attrs.macrotext == '/stopspelltarget\n/use [@cursor] item:111'
		and b.attrs.step == 1, 'F: click4 applies macroItem2 and wraps to 1')
end

-- G: PRE click sequence in SPELL mode: 1 -> 2 -> 1 -> 2 -----------------------
do
	local T = loadMod()
	G.SlashCmdList.CPSMART('spell 12345')
	local b = T.button
	b:Click()
	check(b.attrs.macrotext == '/cast Fake AoE Spell', 'G: click1 applies macroSpell1')
	check(b.attrs.step == 2, 'G: click1 advances step to 2')
	b:Click()
	check(b.attrs.macrotext == '/stopspelltarget\n/cast [@cursor] Fake AoE Spell',
		'G: click2 applies macroSpell2 (auto-cast at crosshair)')
	check(b.attrs.step == 1, 'G: click2 wraps step to 1')
	b:Click()
	check(b.attrs.macrotext == '/cast Fake AoE Spell' and b.attrs.step == 2,
		'G: click3 applies macroSpell1 and advances to 2')
	b:Click()
	check(b.attrs.macrotext == '/stopspelltarget\n/cast [@cursor] Fake AoE Spell'
		and b.attrs.step == 1, 'G: click4 applies macroSpell2 and wraps to 1')
end

-- H: mode switch spell -> item, and item -> spell ----------------------------
do
	local T, M = loadMod({ eqbItem = 'item:222' })
	G.SlashCmdList.CPSMART('spell 12345')
	local b = T.button
	b:Click()
	check(b.attrs.macrotext == '/cast Fake AoE Spell', 'H: spell mode before switch')
	G.SlashCmdList.CPSMART('item')
	check(M.GetDB().mode == 'item' and b.attrs.mode == 'item' and b.attrs.step == 1,
		'H: /cpsmart item switches mode + resets step')
	b:Click()
	check(b.attrs.macrotext == '/use item:222', 'H: click after switch uses item macro')
	G.SlashCmdList.CPSMART('spell 67890')
	b:Click()
	check(b.attrs.macrotext == '/cast Second Spell', 'H: switch back to spell works')
end

-- I: reset (out of combat) and combat no-op ----------------------------------
do
	local T, M = loadMod()
	local b = T.button
	b:Click(); b:Click(); b:Click()
	check(b.attrs.step == 2, 'I: step advanced before reset')
	G.SlashCmdList.CPSMART('reset')
	check(b.attrs.step == 1, 'I: /cpsmart reset sets step=1 out of combat')
	b:Click()
	b:Click()
	check(b.attrs.step == 1, 'I: back to step 1 after full cycle')
	T.combat = true
	b:Click() -- PRE still runs in restricted env, but insecure reset is blocked
	G.SlashCmdList.CPSMART('reset')
	check(b.attrs.step == 2, 'I: reset is a no-op while in combat')
	check(M.ResetStep() == false, 'I: direct reset handle returns false in combat')
	T.combat = false
	check(M.ResetStep() == true and b.attrs.step == 1,
		'I: direct reset handle works out of combat')
end

-- J: combat deferral of button creation + regen apply, no double wrap ---------
do
	local T = loadMod({ combat = true })
	check(T.button == nil, 'J: no button while in combat (deferred)')
	check(T.header == nil, 'J: no secure header while in combat')
	check(T.createFrame >= 1 and T.eventsFrame ~= nil,
		'J: plain event frame still created in combat')
	check(#T.wrappedList == 0 and #T.bindings == 0,
		'J: no wrap / binding while in combat')
	T.fireEvent('PLAYER_LOGIN')
	check(T.button == nil, 'J: still no button after PLAYER_LOGIN in combat')
	T.combat = false
	T.fireEvent('PLAYER_REGEN_ENABLED')
	check(T.button ~= nil and T.header ~= nil, 'J: button + header created on regen')
	check(T.button.attrs.type == 'macro' and T.button.attrs.step == 1,
		'J: deferred button stamped type=macro, step=1')
	check(T.button.attrs.macroItem1 == '/use item:12345',
		'J: deferred item macro re-stamped on regen')
	check(#T.wrappedList == 1, 'J: exactly one wrap after regen (no double-wrapping)')
	check(#T.bindings >= 1 and T.bindings[#T.bindings].key == 'ALT-PAD4',
		'J: binding re-applied on regen')
	T.fireEvent('PLAYER_REGEN_ENABLED')
	check(#T.wrappedList == 1, 'J: still one wrap after a second regen')
end

-- K: setting change events re-stamp item macros ------------------------------
do
	local T = loadMod({ eqbItem = 'item:AAA' })
	check(T.button.attrs.macroItem1 == '/use item:AAA', 'K: initial item = item:AAA')
	T.eqb.attrs.item = 'item:BBB'
	T.fireEvent('QUEST_LOG_UPDATE')
	check(T.button.attrs.macroItem1 == '/use item:BBB',
		'K: QUEST_LOG_UPDATE re-stamps from changed ExtraQuestButton item')
	check(T.button.attrs.macroItem2 == '/stopspelltarget\n/use [@cursor] item:BBB',
		'K: QUEST_LOG_UPDATE re-stamps [@cursor] macro too')
	T.eqb.attrs.item = nil
	T.fireEvent('ZONE_CHANGED')
	check(T.button.attrs.macroItem1 == '/click ExtraQuestButton',
		'K: ZONE_CHANGED with no item falls back')
end

-- L: M.SetInCombat override + test handles ----------------------------------
do
	local T, M = loadMod()
	check(M.GetButton() == T.button, 'L: M.GetButton returns our button')
	check(M.GetDB() == rawget(_G, 'CPSEBDB'), 'L: M.GetDB returns CPSEBDB')
	check(type(M.EnsureButton) == 'function' and type(M.SetSpell) == 'function'
		and type(M.RefreshItemMacro) == 'function' and type(M.SetInCombat) == 'function'
		and type(M.ResetStep) == 'function', 'L: all required test handles exposed')
	M.SetInCombat(true)
	T.button:SetAttribute('step', 2)
	M.ResetStep()
	check(T.button.attrs.step == 2, 'L: M.SetInCombat(true) blocks insecure writes')
	M.SetInCombat(false)
	check(M.ResetStep() == true and T.button.attrs.step == 1,
		'L: M.SetInCombat(false) restores writes')
end

-- M: /cpsmart status prints mode / spell / item / step / binding -------------
do
	local T, M = loadMod({ eqbItem = 'item:333' })
	G.SlashCmdList.CPSMART('spell 12345')
	G.SlashCmdList.CPSMART('status')
	local s = T.prints[#T.prints] or ''
	check(s:find('mode=spell') ~= nil, 'M: status prints mode')
	check(s:find('Fake AoE Spell') ~= nil and s:find('12345') ~= nil,
		'M: status prints spell name + id')
	check(s:find('item=item:333') ~= nil, 'M: status prints current item attr')
	check(s:find('step=') ~= nil, 'M: status prints step')
	check(s:find('ALT-PAD4->CPSEBSmartButton', 1, true) ~= nil,
		'M: status prints binding')
end

-- N: HARD RULE -- no ConsolePort / CVar writes, in code and at runtime -------
do
	local T = loadMod({ eqbItem = 'item:444' })
	G.SlashCmdList.CPSMART('spell 12345')
	G.SlashCmdList.CPSMART('item')
	G.SlashCmdList.CPSMART('reset')
	G.SlashCmdList.CPSMART('status')
	T.button:Click(); T.button:Click()
	T.fireEvent('PLAYER_LOGIN')
	T.fireEvent('QUEST_LOG_UPDATE')
	T.fireEvent('ZONE_CHANGED')
	check(T.setCVar == 0, 'N: SetCVar called 0 times')
	check(next(T.setCVarCalls) == nil, 'N: no CVar names touched at all')
	check(T.forbidden == 0,
		'N: no forbidden binding / ConsolePort / CPAPI calls')
	for k, v in pairs(T.cpSettingsBefore) do
		check(G.ConsolePort.Settings[k] == v,
			'N: ConsolePort.Settings.' .. k .. ' unchanged')
	end
	local n = 0
	for _ in pairs(G.ConsolePort.Settings) do n = n + 1 end
	check(n == 2, 'N: no keys added to ConsolePort.Settings')
	check(SOURCE:find('SetCVar%s*%(') == nil,
		'N: source contains no SetCVar( call')
	check(SOURCE:find('GetData%s*%(') == nil and SOURCE:find('CPAPI%.') == nil,
		'N: source contains no ConsolePort db / CPAPI usage')
	check(SOURCE:find('SpellIsTargeting%s*%(') == nil,
		'N: source never calls SpellIsTargeting')
	check(SOURCE:find('SetOverrideBinding%s*%(') == nil,
		'N: source never calls bare SetOverrideBinding')
end

-- O: mutation probe -- disabling the wrap guard would double-wrap on regen ---
do
	local mutated, n = SOURCE:gsub("if not wrapped and SecureHandlerWrapScript then",
		"if SecureHandlerWrapScript then", 1)
	check(n == 1, 'O: wrap-guard mutation applied to in-memory source')
	local T = loadMod({ source = mutated, combat = true })
	T.combat = false
	T.fireEvent('PLAYER_REGEN_ENABLED')
	T.fireEvent('PLAYER_REGEN_ENABLED')
	check(#T.wrappedList >= 2,
		'O: mutation produces duplicate wraps (proves guard is load-bearing)')
end

local totalForbidden = 0
for _, T in ipairs(ALL) do totalForbidden = totalForbidden + T.forbidden end
check(totalForbidden == 0, 'Z: forbidden APIs called 0 times (all scenarios)')

realPrint(('RESULT passed=%d failed=%d scenarios=%d'):format(passed, failed, #ALL))
if failed > 0 then os.exit(1) end
