-- Offline host-stub harness for ConsolePort_SmartExtraButton.
-- Run from anywhere:  luajit tests/smart-extra-button.lua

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
	'CPEQ', 'CPEQDB', 'CPEQButton', 'CPEQHeader', 'CPEQEvents',
	'CPSEBDB', -- legacy SavedVariables name (migration test)
	'ExtraQuestButton', 'UIParent', 'InCombatLockdown', 'CreateFrame',
	'SecureHandlerWrapScript', 'SetOverrideBindingClick', 'SetOverrideBinding',
	'ClearOverrideBindings', 'SetBinding', 'SetCVar', 'GetCVar', 'ConsolePort', 'CPAPI',
	'C_AddOns', 'IsAddOnLoaded',
	'C_Spell', 'GetSpellInfo', 'print', 'self',
	'SlashCmdList', 'SLASH_CPEQ1', 'SLASH_CPSMART1', 'SLASH_CPSMART2',
	'hooksecurefunc', 'C_Timer', 'GetBindingAction', 'GetBindingKey', 'GetTime',
	'C_QuestLog', 'GetNumQuestLogEntries', 'GetQuestLogSpecialItemInfo',
	'issecretvalue', 'canaccessvalue', 'ConsolePortSettings',
	'GetCursorPosition', 'ConsolePort_CombatModeCrosshairFrame',
	'ConsolePortForeverModCrosshairFrame',
	'CPEQCrosshairFrame', 'CPEQIconOverlay',
	-- Shared crosshair host (_G.CPSoftTip from ConsolePort_SoftTip).
	'CPSoftTip', 'CPSoftTipFrame',
	-- Crosshair (merged child addon) host globals.
	'UnitExists', 'UnitGUID', 'UnitReaction', 'UnitIsGameObject', 'GetScreenHeight',
	'UnitCanAttack', 'UnitIsEnemy',
	-- Icon overlay host globals.
	'GameTooltip', 'GameTooltipTextLeft1', 'GetMouseFocus', 'GetMouseFoci',
	'ExtraActionButton1', 'GetItemIcon', 'GetItemIconByID',
	'GetSpellTexture', 'C_Item',
	'ConsolePortGamepadBar1Slot4', 'ConsolePortGamepadBar2Slot4',
}

-- Press-1 ExtraActionButton1 branch baked into item/spell macro1 (db.extra=auto).
local EXTRA_AUTO = '/click [extrabar] ExtraActionButton1\n/stopmacro [extrabar]\n'
local EXTRA_ON = '/click ExtraActionButton1\n/stopmacro\n'

-- Press-1 body for castmode='soft' (the default): the manual hostile target
-- first, then the soft target, then soft interact, then a bare cast that lets
-- the game enter its own targeting mode. No target-changing verb is included.
local function softBody(verb, subject)
	return table.concat({
		verb .. ' [@target,harm,exists,nodead] ' .. subject,
		verb .. ' [@softenemy,exists,harm,nodead] ' .. subject,
		verb .. ' [@softinteract,exists] ' .. subject,
		verb .. ' ' .. subject,
	}, '\n')
end
local function useSoft(subject) return softBody('/use', subject) end
local function castSoft(subject) return softBody('/cast', subject) end
local function aimBody(verb, subject) return verb .. ' ' .. subject end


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
	if opts.legacyDB then G.CPSEBDB = opts.legacyDB end
	if opts.dbSeed then G.CPEQDB = opts.dbSeed end

	local T = {
		combat = opts.combat or false,
		createFrame = 0, frames = {}, createdList = {}, events = {}, scripts = {},
		wrappedList = {}, wrapped = nil,
		bindings = {}, clearBindings = 0,
		setCVar = 0, setCVarCalls = {}, setCVarLog = {}, cvarReads = {},
		forbidden = 0, prints = {}, questCalls = {}, tooltip = {},
		crosshairFrame = nil, iconOverlay = nil, tooltipCreations = 0,
		hooks = {}, timers = {}, now = 100,
	}
	ALL[#ALL + 1] = T
	-- ExtraQuestButton load state; fake global present unless noEqb is set.
	if opts.eqbLoaded ~= nil then
		T.eqbLoaded = opts.eqbLoaded
	else
		T.eqbLoaded = not opts.noEqb
	end

	-- Forbidden API traps: the addon must never call these.
	G.SetBinding = function() T.forbidden = T.forbidden + 1 end
	G.SetOverrideBinding = function() T.forbidden = T.forbidden + 1 end
	G.CPAPI = {
		SetBinding = function() T.forbidden = T.forbidden + 1 end,
		GetData = function() T.forbidden = T.forbidden + 1 end,
	}
	-- ConsolePort table with a settings subtable we snapshot and later compare.
	-- GetCurrentBindings is the read-only public API used for icon slot lookup.
	T.cpSettingsBefore = { GamePadCursorCentering = '1', mouseAlwaysCentered = true }
	G.ConsolePort = {
		Settings = { GamePadCursorCentering = '1', mouseAlwaysCentered = true },
		GetData = function() T.forbidden = T.forbidden + 1 end,
		SetBinding = function() T.forbidden = T.forbidden + 1 end,
		GetCurrentBindings = function() return opts.cpBindings end,
	}
	G.C_AddOns = {
		IsAddOnLoaded = function(name)
			if name == 'ExtraQuestButton' then return T.eqbLoaded end
			return false
		end,
	}
	G.ClearOverrideBindings = function() T.clearBindings = T.clearBindings + 1 end
	G.SetCVar = function(name, value)
		T.setCVar = T.setCVar + 1
		T.setCVarCalls[name] = tostring(value)
		T.setCVarLog[#T.setCVarLog + 1] = { name = name, value = tostring(value) }
	end
	G.GetCVar = function(name)
		T.cvarReads[name] = (T.cvarReads[name] or 0) + 1
		if opts.cvars and opts.cvars[name] ~= nil then return opts.cvars[name] end
		return '0'
	end
	G.InCombatLockdown = function() return T.combat end
	G.GetTime = function() return T.now end
	G.hooksecurefunc = function(name, fn)
		T.hooks[name] = T.hooks[name] or {}
		T.hooks[name][#T.hooks[name] + 1] = fn
	end
	G.C_Timer = {
		After = function(_, fn) T.timers[#T.timers + 1] = fn end,
	}
	G.GetBindingAction = function(key)
		if opts.bindingAction ~= nil then return opts.bindingAction end
		if key == 'ALT-PAD4' then return 'CLICK CPEQButton' end
		return 'CLICK CPEQButton'
	end
	G.GetBindingKey = function(action)
		if action == 'EXTRAACTIONBUTTON1' then
			return opts.extraActionKey or 'PAD4'
		end
		return nil
	end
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
		-- Optional: emulate the client firing hooksecurefunc for this call, so
		-- the addon's recursion guard can be tested.
		if opts.hookOnSet then
			for _, fn in ipairs(T.hooks.SetOverrideBindingClick or {}) do fn() end
		end
	end

	G.CreateFrame = function(kind, name, parent, template)
		T.createFrame = T.createFrame + 1
		if kind == 'GameTooltip' then T.tooltipCreations = T.tooltipCreations + 1 end
		local fr = {
			kind = kind, name = name, parent = parent, template = template,
			attrs = {}, _events = {}, _scripts = {}, clicks = nil,
			textures = {}, animGroups = {}, points = {}, _shown = true,
		}
		function fr:RegisterEvent(e) self._events[e] = true; T.events[e] = true end
		function fr:SetScript(k, fn) self._scripts[k] = fn; T.scripts[k] = fn end
		function fr:RegisterForClicks(...) self.clicks = { ... } end
		function fr:SetAttribute(k, v)
			if v == nil then self.attrs[k] = nil else self.attrs[k] = v end
		end
		function fr:GetAttribute(k) return self.attrs[k] end
		-- Texture stub (crosshair).
		function fr:CreateTexture(layer, subtype)
			local tex = {
				layer = layer, subtype = subtype, path = nil,
				vertexColor = nil, blendMode = nil, allPoints = nil, _shown = true,
			}
			function tex:SetTexture(p) self.path = p end
			function tex:SetVertexColor(r, g, b, a) self.vertexColor = { r, g, b, a } end
			function tex:SetBlendMode(m) self.blendMode = m end
			function tex:SetAllPoints(target) self.allPoints = target end
			function tex:Show() self._shown = true end
			function tex:Hide() self._shown = false end
			self.textures[#self.textures + 1] = tex
			return tex
		end
		-- Animation group stub (crosshair scale 1 -> 0.9).
		function fr:CreateAnimationGroup()
			local grp = { kind = 'AnimationGroup', _scripts = {}, plays = {}, anims = {} }
			function grp:SetScript(k, fn) self._scripts[k] = fn end
			function grp:Play(reverse) self.plays[#self.plays + 1] = reverse end
			function grp:CreateAnimation(kindAnim)
				local anim = {
					kind = kindAnim, duration = nil, scaleFrom = nil,
					scaleTo = nil, smoothProgress = nil, smoothing = nil,
				}
				function anim:SetDuration(v) self.duration = v end
				function anim:SetScaleFrom(x, y) self.scaleFrom = { x, y } end
				function anim:SetScaleTo(x, y) self.scaleTo = { x, y } end
				function anim:SetSmoothProgress(v) self.smoothProgress = v end
				function anim:SetSmoothing(v) self.smoothing = v end
				grp.anims[#grp.anims + 1] = anim
				return anim
			end
			self.animGroups[#self.animGroups + 1] = grp
			return grp
		end
		-- Geometry / visibility stubs (crosshair placement).
		function fr:SetPoint(...) self.points[#self.points + 1] = { ... }; self.point = self.points[#self.points] end
		function fr:SetSize(w, h) self.size = { w, h } end
		function fr:SetAlpha(a) self.alpha = a end
		function fr:SetScale(s) self.scale = s end
		function fr:SetFrameStrata(s) self.strata = s end
		function fr:Show() self._shown = true end
		function fr:Hide() self._shown = false end
		function fr:EnableMouse(v) self.mouseEnabled = v end
		function fr:Enable() self._enabled = true end
		function fr:Disable() self._enabled = false end
		function fr:IsEnabled() return self._enabled ~= false end
		function fr:IsShown() return self._shown ~= false end
		function fr:CreateFontString(layer, subtype)
			local fs = { layer = layer, subtype = subtype, text = nil, points = {}, _shown = true }
			function fs:SetPoint(...) self.points[#self.points + 1] = { ... } end
			function fs:SetText(t) self.text = t end
			function fs:Show() self._shown = true end
			function fs:Hide() self._shown = false end
			self.fontStrings = self.fontStrings or {}
			self.fontStrings[#self.fontStrings + 1] = fs
			return fs
		end
		function fr:Click()
			local snip
			if T.wrapped and T.wrapped.frame == self then snip = T.wrapped.body end
			if not snip then return end
			local prev = G.self
			G.self = self
			local fn, err = loadchunk(snip, 'CPEQ_PRE')
			if not fn then error('PRE compile error: ' .. tostring(err)) end
			fn()
			G.self = prev
		end
		T.createdList[#T.createdList + 1] = fr
		if name then T.frames[name] = fr end
		if name == 'CPEQButton' then T.button = fr
		elseif name == 'CPEQHeader' then T.header = fr
		elseif name == 'CPEQEvents' then T.eventsFrame = fr
		elseif name == 'CPEQCrosshairFrame' then T.crosshairFrame = fr
		elseif name == 'CPEQIconOverlay' then T.iconOverlay = fr; T.iconFrame = fr end
		return fr
	end

	G.UIParent = { GetEffectiveScale = function() return 1 end }

	-- Fake ConsolePort_SoftTip public API (_G.CPSoftTip). The addon must use only
	-- the documented methods: AcquireCrosshair / ReleaseCrosshair / Crosshair /
	-- SetCrosshairState / GetCrosshairAnchor.
	if opts.softTip then
		local api = {
			acquired = {}, acquireCalls = {}, releaseCalls = {}, states = {},
			crosshair = { shown = true },
		}
		function api:AcquireCrosshair(key)
			self.acquireCalls[#self.acquireCalls + 1] = key
			self.acquired[key] = true
			return true
		end
		function api:ReleaseCrosshair(key)
			self.releaseCalls[#self.releaseCalls + 1] = key
			self.acquired[key] = nil
			return true
		end
		function api:SetCrosshairState(state)
			self.states[#self.states + 1] = state
			return true
		end
		function api:GetCrosshairAnchor() return 0, 675, 'CENTER', G.UIParent end
		G.CPSoftTip = api
		T.softTip = api
	end

	-- Crosshair host globals (overridable per scenario via opts).
	G.GetScreenHeight = function() return opts.screenHeight or 1000 end
	G.UnitExists = function(target)
		return (opts.units and opts.units[target] and opts.units[target].exists) or false
	end
	G.UnitGUID = function(target)
		if opts.units and opts.units[target] and opts.units[target].guid then
			return 'guid-' .. target
		end
		return nil
	end
	G.UnitReaction = function(_, target)
		if opts.reactions and opts.reactions[target] ~= nil then
			return opts.reactions[target]
		end
		return nil
	end
	G.UnitIsGameObject = function(target)
		return (opts.objects and opts.objects[target]) or false
	end
	-- Harm check used by /cpsmart status (target hostile=...).
	G.UnitCanAttack = function(_, target)
		local u = opts.units and opts.units[target]
		return (u and u.hostile) or false
	end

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
		GetSpellTexture = function(id)
			if opts.spellTexture ~= nil then return opts.spellTexture end
			return 134400
		end,
	}
	G.GetSpellInfo = function(x)
		if type(x) == 'number' then return lookup(x) end
		return x, nil, nil, nil, nil, nil, lookup(x)
	end

	-- Icon overlay host stubs.
	G.GetItemIcon = function(id)
		T.lastItemIconID = id
		if opts.itemTexture ~= nil then return opts.itemTexture end
		return 134400
	end
	if opts.iconSlot then
		for _, slotName in ipairs({ 'ConsolePortGamepadBar1Slot4',
			'ConsolePortGamepadBar2Slot4' }) do
			if opts.iconSlot == slotName then
				G[slotName] = { GetName = function() return slotName end }
			end
		end
	end
	if opts.extraFrame then
		local icon = { texture = opts.extraTexture or 555666 }
		function icon:GetTexture() return self.texture end
		local f = { icon = icon, shown = opts.extraShown and true or false }
		function f:IsShown() return self.shown end
		G.ExtraActionButton1 = f
		T.extraFrame = f
	end
	if opts.tooltip ~= false then
		G.GameTooltip = {
			owner = nil, itemID = nil, spellID = nil, text = nil, hidden = 0,
		}
		function G.GameTooltip:SetOwner(owner, anchor) self.owner = owner; self.anchor = anchor end
		function G.GameTooltip:SetItemByID(id) self.itemID = id end
		function G.GameTooltip:SetSpellByID(id) self.spellID = id end
		function G.GameTooltip:SetText(t) self.text = t end
		function G.GameTooltip:Hide() self.hidden = self.hidden + 1 end
	end

	-- Mouse-hover stubs (read-only diagnostic: GetMouseFocus / GetMouseFoci /
	-- GameTooltipTextLeft1). Everything is opt-in per scenario.
	if opts.hover then
		local h = opts.hover
		G.GetMouseFocus = function() return h.focus end
		if h.foci then
			G.GetMouseFoci = function() return h.foci end
		end
		if h.tooltipText ~= nil then
			G.GameTooltip = G.GameTooltip or {}
			G.GameTooltip.IsShown = function()
				return h.tooltipShown ~= false
			end
			G.GameTooltipTextLeft1 = {
				GetText = function() return h.tooltipText end,
			}
		end
		if h.throwFocus then
			G.GetMouseFocus = function() error('focus boom') end
		end
	end

	-- Fake global ExtraQuestButton button (p3lim style: item = 'item:ID').
	if not opts.noEqb then
		local eqb = { attrs = { item = opts.eqbItem or 'item:12345' } }
		function eqb:GetAttribute(k) return self.attrs[k] end
		function eqb:SetAttribute(k, v) self.attrs[k] = v end
		G.ExtraQuestButton = eqb
		T.eqb = eqb
	end

	-- Read-only quest log stubs. Scenarios opt in explicitly.
	local unpackFn = table.unpack or unpack
	if opts.questModern then
		local qm = opts.questModern
		G.C_QuestLog = {
			GetNumQuestLogEntries = function()
				T.questCalls.modernNum = (T.questCalls.modernNum or 0) + 1
				return qm.count or #(qm.ids or {})
			end,
			GetInfo = function(i)
				return { questID = qm.ids and qm.ids[i] }
			end,
			GetQuestLogSpecialItemInfo = function(questID)
				T.questCalls.modernInfo = (T.questCalls.modernInfo or 0) + 1
				local ret = qm.items and qm.items[questID]
				if type(ret) == 'table' then return unpackFn(ret) end
				return ret
			end,
		}
	end
	if opts.questClassic then
		local qc = opts.questClassic
		G.GetNumQuestLogEntries = function()
			T.questCalls.classicNum = (T.questCalls.classicNum or 0) + 1
			return qc.count or #(qc.entries or {})
		end
		G.GetQuestLogSpecialItemInfo = function(index)
			T.questCalls.classicInfo = (T.questCalls.classicInfo or 0) + 1
			local ret = qc.entries and qc.entries[index]
			if type(ret) == 'table' then return unpackFn(ret) end
			return ret
		end
	end
	if opts.isSecret or opts.canAccess then
		G.issecretvalue = function(v)
			return (opts.isSecret and opts.isSecret(v)) or false
		end
		G.canaccessvalue = function(v)
			if opts.canAccess then return opts.canAccess(v) end
			return not ((opts.isSecret and opts.isSecret(v)) or false)
		end
	end
	if opts.cursor then
		G.GetCursorPosition = function() return opts.cursor[1], opts.cursor[2] end
	end
	if opts.crosshair or opts.crosshairRect then
		local f = {}
		if opts.crosshairRect then
			local r = opts.crosshairRect
			f.GetLeft = function() return r[1] end
			f.GetRight = function() return r[2] end
			f.GetBottom = function() return r[3] end
			f.GetTop = function() return r[4] end
		else
			local c = opts.crosshair
			f.GetCenter = function() return c[1], c[2] end
		end
		G[opts.crosshairName or 'ConsolePort_CombatModeCrosshairFrame'] = f
	end
	if opts.consolePortSettings then
		G.ConsolePortSettings = opts.consolePortSettings
	end

	local chunk, err = loadchunk(opts.source or SOURCE, ADDON_FILE)
	if not chunk then error('addon load error: ' .. tostring(err)) end
	local M = chunk('ConsolePort_SmartExtraButton')
	T.M = M
	T.fireEvent = function(event, arg1)
		local ef = T.eventsFrame
		if not ef or not ef._scripts.OnEvent then return 0 end
		ef._scripts.OnEvent(ef, event, arg1)
		return 1
	end
	-- Run one stored hook chain (simulates another addon calling the API).
	T.fireHook = function(name)
		for _, fn in ipairs(T.hooks[name] or {}) do fn() end
	end
	-- Flush C_Timer.After(0, ...) callbacks. Runaway scheduling is visible.
	T.runTimers = function()
		local runs = 0
		while #T.timers > 0 and runs < 20 do
			runs = runs + 1
			local fn = table.remove(T.timers, 1)
			fn()
		end
		T.timerRuns = (T.timerRuns or 0) + runs
		return runs
	end
	return T, M
end

-- A: creation, exact templates, initial attributes, wrap + binding -------------
do
	local T, M = loadMod()
	local b = T.button
	check(b ~= nil, 'A: CPEQButton created out of combat')
	check(b and b.kind == 'Button' and b.name == 'CPEQButton'
		and b.parent == G.UIParent, 'A: named Button parented to UIParent')
	check(b and b.template == 'SecureActionButtonTemplate,SecureHandlerBaseTemplate',
		'A: exact secure templates requested')
	check(b and b.clicks and b.clicks[1] == 'LeftButtonUp' and #b.clicks == 1,
		'A: RegisterForClicks(LeftButtonUp) only (one click per press)')
	check(b and b.attrs.type == 'macro', "A: initial type='macro'")
	check(b and b.attrs.step == 1, 'A: initial step=1')
	check(b and b.attrs.mode == 'item', "A: initial mode from db ('item')")
	check(b and b.attrs._onclick == nil, 'A: no dead _onclick attribute stamped')
	check(M.PRE and type(M.PRE) == 'string', 'A: PRE exposed as string')
	check(T.header ~= nil and T.header.kind == 'Frame' and T.header.name == 'CPEQHeader'
		and T.header.parent == nil
		and T.header.template == 'SecureHandlerBaseTemplate',
		'A: CPEQHeader created once with SecureHandlerBaseTemplate')
	check(#T.wrappedList == 1, 'A: exactly one SecureHandlerWrapScript call')
	local w = T.wrapped
	check(w and w.frame == b, 'A: wrap targets our button')
	check(w and w.script == 'OnClick', 'A: wrap is on OnClick')
	check(w and w.header == T.header, 'A: wrap uses CPEQHeader')
	check(w and w.body == M.PRE, 'A: wrap body is exactly M.PRE')
	check(#T.bindings == 1, 'A: exactly one binding override call')
	check(T.clearBindings == 1,
		'A: ClearOverrideBindings ran before rebinding (drops old ALT-PAD4)')
	local bd = T.bindings[1]
	check(bd and bd.owner == b and bd.isPriority == true
		and bd.key == 'PAD4' and bd.button == 'CPEQButton',
		'A: SetOverrideBindingClick(button,true,PAD4,CPEQButton)')
	check(T.events.PLAYER_LOGIN and T.events.QUEST_LOG_UPDATE
		and T.events.ZONE_CHANGED and T.events.PLAYER_REGEN_ENABLED,
		'A: all four events registered')
	check(T.events.QUEST_ACCEPTED and T.events.QUEST_TURNED_IN
		and T.events.ADDON_LOADED,
		'A: QUEST_ACCEPTED / QUEST_TURNED_IN / ADDON_LOADED also registered')
	check(G.SLASH_CPEQ1 == '/cpeq' and G.SLASH_CPSMART1 == '/cpsmart'
		and G.SLASH_CPSMART2 == '/cpsb' and G.SlashCmdList.CPEQ ~= nil
		and G.SlashCmdList.CPSMART == G.SlashCmdList.CPEQ,
		'A: /cpeq primary + /cpsmart + /cpsb aliases registered')
end

-- B: item macros stamped from ExtraQuestButton's item attribute ----------------
do
	local T = loadMod({ eqbItem = 'item:987654' , dbSeed = { anchor = 'cursor' } })
	local a = T.button.attrs
	check(a.macroItem1 == EXTRA_AUTO .. useSoft('item:987654'),
		'B: macroItem1 = [extrabar] branch + /use item:987654')
	check(a.macroItem2 == '/stopspelltarget\n/use [@cursor] item:987654',
		'B: macroItem2 = /stopspelltarget + /use [@cursor] at crosshair')
	check(a.macroSpell1 == nil, 'B: no spell macro in item mode')
end

-- C: no item + ExtraQuestButton absent -> native ExtraActionButton1 fallback --
do
	local T = loadMod({ noEqb = true })
	check(T.button.attrs.macroItem1 == EXTRA_AUTO .. '/click ExtraActionButton1',
		'C: absent EQB fallback uses native /click ExtraActionButton1')
	check(T.button.attrs.macroItem2 == '/click ExtraActionButton1',
		'C: step-2 fallback is the native click too')
	check(T.button.attrs.macroItem1:find('/click ExtraQuestButton', 1, true) == nil,
		'C: absent EQB never puts /click ExtraQuestButton in macrotext')
	check(T.button.attrs.hasSecondary == false,
		'C: no secondary fallback when EQB is absent')

	local T2 = loadMod({ eqbItem = '' })
	check(T2.button.attrs.macroItem1 == EXTRA_AUTO .. '/click ExtraQuestButton',
		'C: empty item with EQB loaded falls back to /click ExtraQuestButton')
	check(T2.button.attrs.macroItemSecondary == '/click ExtraActionButton1',
		'C: EQB fallback keeps the native secondary click')
	check(T2.button.attrs.hasSecondary == true,
		'C: secondary fallback flagged for the PRE body')
end

-- D: /cpsmart spell <id> resolves name and stamps spell macros ---------------
do
	local T, M = loadMod({ dbSeed = { anchor = 'cursor' } })
	G.SlashCmdList.CPSMART('spell 12345')
	local db = M.GetDB()
	check(db.mode == 'spell', 'D: db.mode = spell')
	check(db.spell and db.spell.id == 12345 and db.spell.name == 'Fake AoE Spell',
		'D: db.spell = {id=12345, name=Fake AoE Spell}')
	local a = T.button.attrs
	check(a.macroSpell1 == EXTRA_AUTO .. castSoft('Fake AoE Spell'),
		'D: macroSpell1 = [extrabar] branch + /cast <name>')
	check(a.macroSpell2 == '/stopspelltarget\n/cast [@cursor] Fake AoE Spell',
		'D: macroSpell2 = /stopspelltarget + /cast [@cursor] <name>')
	check(a.mode == 'spell' and a.step == 1, 'D: mode=spell and step reset to 1')
end

-- E: /cpsmart spell <name> works too ----------------------------------------
do
	local T, M = loadMod()
	G.SlashCmdList.CPSMART('spell Second Spell')
	check(M.GetDB().spell.name == 'Second Spell', 'E: name input resolves to name')
	check(T.button.attrs.macroSpell1 == EXTRA_AUTO .. castSoft('Second Spell'),
		'E: name input stamps /cast with the given name')
end

-- F: PRE click sequence in ITEM mode: 1 -> 2 -> 1 -> 2 ------------------------
do
	local T = loadMod({ eqbItem = 'item:111' , dbSeed = { anchor = 'cursor' } })
	local b = T.button
	b:Click()
	check(b.attrs.macrotext == EXTRA_AUTO .. useSoft('item:111'), 'F: click1 applies macroItem1')
	check(b.attrs.step == 2, 'F: click1 advances step to 2')
	b:Click()
	check(b.attrs.macrotext == '/stopspelltarget\n/use [@cursor] item:111',
		'F: click2 applies macroItem2 (auto-cast at crosshair)')
	check(b.attrs.step == 1, 'F: click2 wraps step to 1')
	b:Click()
	check(b.attrs.macrotext == EXTRA_AUTO .. useSoft('item:111'), 'F: click3 applies macroItem1 again')
	check(b.attrs.step == 2, 'F: click3 advances step to 2')
	b:Click()
	check(b.attrs.macrotext == '/stopspelltarget\n/use [@cursor] item:111'
		and b.attrs.step == 1, 'F: click4 applies macroItem2 and wraps to 1')
end

-- G: PRE click sequence in SPELL mode: 1 -> 2 -> 1 -> 2 -----------------------
do
	local T = loadMod({ dbSeed = { anchor = 'cursor' } })
	G.SlashCmdList.CPSMART('spell 12345')
	local b = T.button
	b:Click()
	check(b.attrs.macrotext == EXTRA_AUTO .. castSoft('Fake AoE Spell'),
		'G: click1 applies macroSpell1')
	check(b.attrs.step == 2, 'G: click1 advances step to 2')
	b:Click()
	check(b.attrs.macrotext == '/stopspelltarget\n/cast [@cursor] Fake AoE Spell',
		'G: click2 applies macroSpell2 (auto-cast at crosshair)')
	check(b.attrs.step == 1, 'G: click2 wraps step to 1')
	b:Click()
	check(b.attrs.macrotext == EXTRA_AUTO .. castSoft('Fake AoE Spell') and b.attrs.step == 2,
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
	check(b.attrs.macrotext == EXTRA_AUTO .. castSoft('Fake AoE Spell'),
		'H: spell mode before switch')
	G.SlashCmdList.CPSMART('item')
	check(M.GetDB().mode == 'item' and b.attrs.mode == 'item' and b.attrs.step == 1,
		'H: /cpsmart item switches mode + resets step')
	b:Click()
	check(b.attrs.macrotext == EXTRA_AUTO .. useSoft('item:222'),
		'H: click after switch uses item macro')
	G.SlashCmdList.CPSMART('spell 67890')
	b:Click()
	check(b.attrs.macrotext == EXTRA_AUTO .. castSoft('Second Spell'),
		'H: switch back to spell works')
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
	check(T.button.attrs.macroItem1 == EXTRA_AUTO .. useSoft('item:12345'),
		'J: deferred item macro re-stamped on regen')
	check(#T.wrappedList == 1, 'J: exactly one wrap after regen (no double-wrapping)')
	check(#T.bindings >= 1 and T.bindings[#T.bindings].key == 'PAD4',
		'J: binding re-applied on regen')
	T.fireEvent('PLAYER_REGEN_ENABLED')
	check(#T.wrappedList == 1, 'J: still one wrap after a second regen')
end

-- K: setting change events re-stamp item macros ------------------------------
do
	local T = loadMod({ eqbItem = 'item:AAA' , dbSeed = { anchor = 'cursor' } })
	check(T.button.attrs.macroItem1 == EXTRA_AUTO .. useSoft('item:AAA'), 'K: initial item = item:AAA')
	T.eqb.attrs.item = 'item:BBB'
	T.fireEvent('QUEST_LOG_UPDATE')
	check(T.button.attrs.macroItem1 == EXTRA_AUTO .. useSoft('item:BBB'),
		'K: QUEST_LOG_UPDATE re-stamps from changed ExtraQuestButton item')
	check(T.button.attrs.macroItem2 == '/stopspelltarget\n/use [@cursor] item:BBB',
		'K: QUEST_LOG_UPDATE re-stamps [@cursor] macro too')
	T.eqb.attrs.item = nil
	T.fireEvent('ZONE_CHANGED')
	check(T.button.attrs.macroItem1 == EXTRA_AUTO .. '/click ExtraQuestButton',
		'K: ZONE_CHANGED with no item falls back')
end

-- L: M.SetInCombat override + test handles ----------------------------------
do
	local T, M = loadMod()
	check(M.GetButton() == T.button, 'L: M.GetButton returns our button')
	check(M.GetDB() == rawget(_G, 'CPEQDB'), 'L: M.GetDB returns CPEQDB')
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
	check(s:find('binding=PAD4', 1, true) ~= nil,
		'M: status prints binding=PAD4')
	check(s:find('extra=auto', 1, true) ~= nil
		and s:find('anchor=cursor', 1, true) ~= nil,
		'M: status prints extra=auto and anchor=cursor')
	check(s:find('macro conditional=extrabar', 1, true) ~= nil,
		'M: status prints macro conditional=extrabar')
	check(s:find('extraQuestButton=loaded', 1, true) ~= nil
		and s:find('itemSource=eqb', 1, true) ~= nil,
		'M: status prints extraQuestButton/itemSource')
	check(s:find('iconSlot=', 1, true) ~= nil
		and s:find('iconSource=', 1, true) ~= nil
		and s:find('iconTexture=', 1, true) ~= nil,
		'M: status prints icon fields')
end

-- N: HARD RULE -- only the TWO approved CVars may be written; no CP writes ---
do
	local T = loadMod({ eqbItem = 'item:444' })
	local writesAtLoad = T.setCVar
	G.SlashCmdList.CPSMART('spell 12345')
	G.SlashCmdList.CPSMART('item')
	G.SlashCmdList.CPSMART('reset')
	G.SlashCmdList.CPSMART('status')
	G.SlashCmdList.CPSMART('diag')
	G.SlashCmdList.CPSMART('cursor')
	G.SlashCmdList.CPSMART('cvars')
	T.button:Click(); T.button:Click()
	T.fireEvent('PLAYER_LOGIN')
	T.fireEvent('QUEST_LOG_UPDATE')
	T.fireEvent('QUEST_ACCEPTED')
	T.fireEvent('QUEST_TURNED_IN')
	T.fireEvent('ADDON_LOADED', 'ExtraQuestButton')
	T.fireEvent('ZONE_CHANGED')
	check(T.cvarReads.GamePadCursorCentering and T.cvarReads.GamePadCursorCenteredEmulation
		and T.cvarReads.CursorCenteredYPos,
		'N: diag reads the three cursor CVars (read-only)')
	-- Default CVars start '0'/'0', so load writes exactly the two approved keys.
	check(writesAtLoad == 2, 'N: load writes exactly 2 CVars')
	check(T.setCVarCalls.GamePadCursorCenteredEmulation == '1',
		'N: writes GamePadCursorCenteredEmulation=1')
	check(T.setCVarCalls.CursorCenteredYPos == '0.675',
		'N: writes CursorCenteredYPos=0.52')
	local writtenNames = 0
	for _ in pairs(T.setCVarCalls) do writtenNames = writtenNames + 1 end
	check(writtenNames == 2, 'N: no other CVar name was written')
	check(T.forbidden == 0,
		'N: no forbidden binding / ConsolePort / CPAPI calls')
	for k, v in pairs(T.cpSettingsBefore) do
		check(G.ConsolePort.Settings[k] == v,
			'N: ConsolePort.Settings.' .. k .. ' unchanged')
	end
	local n = 0
	for _ in pairs(G.ConsolePort.Settings) do n = n + 1 end
	check(n == 2, 'N: no keys added to ConsolePort.Settings')
	check(SOURCE:find("SetCVar%s*%(%s*['\"]GamePadCursorCentering") == nil,
		'N: source never writes GamePadCursorCentering')
	check(SOURCE:find("SetCVar%s*%(%s*['\"]mouseAlwaysCentered") == nil,
		'N: source never writes mouseAlwaysCentered')
	check(SOURCE:find('ConsolePortSettings%s*%.%s*[%w_]+%s*=') == nil,
		'N: source never assigns a ConsolePortSettings field')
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

-- P: self-contained discovery via C_QuestLog (retail, questID signature) ------
do
	local T, M = loadMod({
		noEqb = true,
		dbSeed = { anchor = 'cursor' },
		questModern = {
			ids = { 1001, 1002, 1003 },
			items = {
				[1002] = { '|Hitem:556677:0:0|h[Quest Trinket]|h' },
				[1003] = { '|Hitem:998877:0:0|h[Other]|h' },
			},
		},
	})
	local a = T.button.attrs
	check(a.macroItem1 == EXTRA_AUTO .. useSoft('item:556677'),
		'P: C_QuestLog item link discovered without ExtraQuestButton')
	check(a.macroItem2 == '/stopspelltarget\n/use [@cursor] item:556677',
		'P: C_QuestLog item stamps [@cursor] macro')
	check(a.macroItemSecondary == nil,
		'P: no fallback click when an item was discovered')
	check((T.questCalls.modernInfo or 0) >= 2,
		'P: quest-log scan called GetQuestLogSpecialItemInfo')
	G.SlashCmdList.CPSMART('status')
	check((T.prints[#T.prints] or ''):find('item=item:556677', 1, true) ~= nil,
		'P: status exposes resolved currentItem')
end

-- Q: classic globals signature (item link string and bare numeric return) ----
do
	local T = loadMod({
		noEqb = true,
		questClassic = { entries = {
			{ 'no item here' },
			{ '|Hitem:777888:0|h[Classic Quest Item]|h' },
		} },
	})
	check(T.button.attrs.macroItem1 == EXTRA_AUTO .. useSoft('item:777888'),
		'Q: classic GetQuestLogSpecialItemInfo item link discovered')
	check((T.questCalls.classicInfo or 0) >= 2,
		'Q: classic signature iterated quest log indices')

	local T2 = loadMod({
		noEqb = true,
		questClassic = { entries = {
			{ 'texture-only' },
			{ 88888, 'numeric item id' },
		} },
	})
	check(T2.button.attrs.macroItem1 == EXTRA_AUTO .. useSoft('item:88888'),
		'Q: numeric item return used directly')
end

-- Q2: secret values are skipped, never tostring'd ----------------------------
do
	local secret = setmetatable({}, { __tostring = function() return 'SECRET' end })
	local T = loadMod({
		noEqb = true,
		isSecret = function(v) return v == secret end,
		questClassic = { entries = {
			{ secret },
			{ 'item:123456' },
		} },
	})
	check(T.button.attrs.macroItem1 == EXTRA_AUTO .. useSoft('item:123456'),
		'Q2: secret value ignored, next valid item chosen')
end

-- R: fallback priority with and without the ExtraQuestButton addon -----------
do
	local T = loadMod({ noEqb = true })
	check(T.button.attrs.macroItem1 == EXTRA_AUTO .. '/click ExtraActionButton1',
		'R: absent EQB -> native ExtraActionButton1 fallback')
	check(T.button.attrs.macroItemSecondary == nil
		and T.button.attrs.hasSecondary == false,
		'R: absent EQB has no secondary fallback')
	T.button:Click()
	check(T.button.attrs.macrotext == EXTRA_AUTO .. '/click ExtraActionButton1',
		'R: click1 replays the native fallback')
	T.button:Click()
	check(T.button.attrs.macrotext == '/click ExtraActionButton1'
		and T.button.attrs.step == 1,
		'R: click2 replays the native fallback and wraps to 1')

	local T2 = loadMod({ eqbItem = '' })
	check(T2.button.attrs.macroItem1 == EXTRA_AUTO .. '/click ExtraQuestButton',
		'R: loaded EQB falls back to /click ExtraQuestButton')
	check(T2.button.attrs.macroItemSecondary == '/click ExtraActionButton1'
		and T2.button.attrs.hasSecondary == true,
		'R: loaded EQB keeps the native secondary click')
	T2.button:Click()
	check(T2.button.attrs.macrotext
		== EXTRA_AUTO .. '/click ExtraQuestButton\n/click ExtraActionButton1',
		'R: click replays both fallback clicks')
	T2.button:Click()
	check(T2.button.attrs.macrotext
		== '/click ExtraQuestButton\n/click ExtraActionButton1'
		and T2.button.attrs.step == 1,
		'R: secondary fallback applies to both steps')
end

-- S: ADDON_LOADED picks up a later-loading ExtraQuestButton ------------------
do
	local T, M = loadMod({
		noEqb = true,
		questModern = { ids = { 5 }, items = { [5] = { 'item:50505' } } },
	})
	check(T.button.attrs.macroItem1 == EXTRA_AUTO .. useSoft('item:50505'),
		'S: initial item from our own quest-log scan')
	check(M.GetItemSource() == 'questlog',
		'S: quest-log scan wins when present')

	local eqb = { attrs = { item = 'item:60606' } }
	function eqb:GetAttribute(k) return self.attrs[k] end
	G.ExtraQuestButton = eqb

	T.fireEvent('ADDON_LOADED', 'SomeOtherAddon')
	check(T.button.attrs.macroItem1 == EXTRA_AUTO .. useSoft('item:50505'),
		'S: unrelated ADDON_LOADED is ignored')
	T.fireEvent('ADDON_LOADED', 'ExtraQuestButton')
	check(T.button.attrs.macroItem1 == EXTRA_AUTO .. useSoft('item:50505'),
		'S: quest-log item still has priority after EQB loads')
	G.SlashCmdList.CPSMART('status')
	check((T.prints[#T.prints] or ''):find('extraQuestButton=loaded', 1, true) ~= nil,
		'S: status reports ExtraQuestButton loaded')

	-- Empty quest log now: fall through to ExtraQuestButton's item attribute.
	G.C_QuestLog.GetNumQuestLogEntries = function() return 0 end
	T.fireEvent('QUEST_LOG_UPDATE')
	check(T.button.attrs.macroItem1 == EXTRA_AUTO .. useSoft('item:60606')
		and M.GetItemSource() == 'eqb',
		'S: EQB item used when the quest log has none')

	T.combat = true
	eqb.attrs.item = 'item:70707'
	T.fireEvent('ADDON_LOADED', 'ExtraQuestButton')
	check(T.button.attrs.macroItem1 == EXTRA_AUTO .. useSoft('item:60606') and M.IsPending(),
		'S: in-combat addon load defers and sets pending')
	T.combat = false
	T.fireEvent('PLAYER_REGEN_ENABLED')
	check(T.button.attrs.macroItem1 == EXTRA_AUTO .. useSoft('item:70707') and not M.IsPending(),
		'S: deferred refresh applies on PLAYER_REGEN_ENABLED')
end

-- T: read-only diag / cursor commands ---------------------------------------
do
	local T, M = loadMod({
		noEqb = true,
		cursor = { 614, 518 },
		crosshair = { 711, 599 },
		cvars = {
			GamePadCursorCentering = '1',
			GamePadCursorCenteredEmulation = '0',
			CursorCenteredYPos = '0.5',
		},
		consolePortSettings = { mouseAlwaysCentered = true },
	})
	local d = M.Diag()
	for _, label in ipairs({ 'cur=', 'xh=', 'dx=', 'dy=', 'ctr=', 'emu=',
		'ypos=', 'mac=', 'mode=', 'step=', 'item=', 'spell=' }) do
		check(d:find(label, 1, true) ~= nil, 'T: Diag contains ' .. label)
	end
	check(d:find('cur=614.0,518.0', 1, true) ~= nil, 'T: reported cursor position')
	check(d:find('xh=711.0,599.0', 1, true) ~= nil, 'T: reported crosshair center')
	check(d:find('dx=-97.0', 1, true) ~= nil
		and d:find('dy=-81.0', 1, true) ~= nil,
		'T: reported cursor/crosshair delta')
	check(d:find('ctr=1', 1, true) ~= nil
		and d:find('emu=0', 1, true) ~= nil
		and d:find('ypos=0.5', 1, true) ~= nil
		and d:find('mac=true', 1, true) ~= nil,
		'T: reported CVar + ConsolePortSettings values')

	for _, cmd in ipairs({ 'diag', 'cursor' }) do
		G.SlashCmdList.CPSMART(cmd)
		local s = T.prints[#T.prints] or ''
		check(s:find('cur=', 1, true) ~= nil and s:find('xh=', 1, true) ~= nil
			and s:find('ctr=', 1, true) ~= nil and s:find('emu=', 1, true) ~= nil
			and s:find('mode=', 1, true) ~= nil and s:find('step=', 1, true) ~= nil,
			'T: /cpsmart ' .. cmd .. ' prints all required labels')
	end
	G.SlashCmdList.CPSMART('status')
	local st = T.prints[#T.prints] or ''
	check(st:find('cur=', 1, true) ~= nil and st:find('xh=', 1, true) ~= nil
		and st:find('mode=', 1, true) ~= nil and st:find('step=', 1, true) ~= nil,
		'T: status includes the cursor/crosshair diagnostic line')
end

-- U: crosshair frame preference and "none" reporting ------------------------
do
	local T, M = loadMod({
		noEqb = true,
		cursor = { 10, 20 },
		crosshair = { 30, 40 },
		crosshairName = 'ConsolePortForeverModCrosshairFrame',
	})
	G.ConsolePort_CombatModeCrosshairFrame = {
		GetCenter = function() return 100, 200 end,
	}
	check(M.Diag():find('xh=100.0,200.0', 1, true) ~= nil,
		'U: CombatModeCrosshair frame takes priority')

	local T2, M2 = loadMod({ noEqb = true, cursor = { 614, 518 } })
	check(M2.Diag():find('xh=none', 1, true) ~= nil
		and M2.Diag():find('delta=none', 1, true) ~= nil,
		'U: no crosshair -> xh=none and delta=none')

	local T3, M3 = loadMod({
		noEqb = true,
		cursor = { 10, 20 },
		crosshairRect = { 100, 200, 300, 400 },
		crosshairName = 'ConsolePortForeverModCrosshairFrame',
	})
	check(M3.Diag():find('xh=150.0,350.0', 1, true) ~= nil,
		'U: edge-coordinate fallback computes frame center')
end

-- V: selectable second-press anchor (default @cursor, target migration) ------
do
	local SPELL2_CURSOR = '/stopspelltarget\n/cast [@cursor] Fake AoE Spell'
	local SPELL2_TARGET = '/stopspelltarget\n/cast [@target] Fake AoE Spell'
	local ITEM2_CURSOR  = '/stopspelltarget\n/use [@cursor] item:12345'
	local ITEM2_TARGET  = '/stopspelltarget\n/use [@target] item:12345'

	local T, M = loadMod()
	local db = M.GetDB()
	check(db.anchor == 'cursor', 'V: default anchor is cursor')
	check(db == rawget(_G, 'CPEQDB'), 'V: anchor lives in our own CPEQDB')
	check(T.button.attrs.macroItem2 == ITEM2_CURSOR,
		'V: default item macro2 keeps the exact [@cursor] string')
	G.SlashCmdList.CPSMART('spell 12345')
	check(T.button.attrs.macroSpell2 == SPELL2_CURSOR,
		'V: default spell macro2 keeps the exact [@cursor] string')
	check(type(M.SetAnchor) == 'function', 'V: M.SetAnchor test handle exposed')

	-- /cpeq anchor target is the manual fallback and re-stamps BOTH modes.
	G.SlashCmdList.CPSMART('anchor target')
	check(db.anchor == 'target', 'V: /cpeq anchor target persists target')
	check((T.prints[#T.prints] or ''):find('anchor -> target', 1, true) ~= nil,
		'V: slash prints the new anchor')
	G.SlashCmdList.CPSMART('item')
	check(T.button.attrs.macroItem2 == ITEM2_TARGET,
		'V: anchor target re-stamps item macro2 with [@target]')

	-- Switching back to default cursor restores the original strings.
	G.SlashCmdList.CPSMART('anchor cursor')
	check(db.anchor == 'cursor', 'V: /cpeq anchor cursor persists cursor')
	check(T.button.attrs.macroItem2 == ITEM2_CURSOR,
		'V: switching back restores exact item macro2')
	G.SlashCmdList.CPSMART('spell 12345')
	check(T.button.attrs.macroSpell2 == SPELL2_CURSOR,
		'V: switching back restores exact spell macro2')

	-- The secure PRE consumes the re-stamped macro on press 2.
	G.SlashCmdList.CPSMART('target')
	check(db.anchor == 'target', 'V: /cpeq target short alias sets anchor')
	T.button:Click()
	T.button:Click()
	check(T.button.attrs.macrotext == SPELL2_TARGET,
		'V: click2 applies the [@target] macrotext')

	-- /cpeq cursor stays a DIAGNOSTIC alias; invalid values are rejected.
	G.SlashCmdList.CPSMART('anchor bogus')
	check(db.anchor == 'target', 'V: invalid anchor value is ignored')
	G.SlashCmdList.CPSMART('cursor')
	check(db.anchor == 'target', 'V: /cpeq cursor does NOT set the anchor')
	check((T.prints[#T.prints] or ''):find('cur=', 1, true) ~= nil,
		'V: /cpeq cursor still prints read-only diagnostics')
	G.SlashCmdList.CPSMART('anchor CURSOR')
	check(db.anchor == 'cursor', 'V: anchor command accepts case-insensitive input')

	-- diag / status expose the anchor.
	check(M.Diag():find('anchor=cursor', 1, true) ~= nil,
		'V: M.Diag reports anchor=')
	G.SlashCmdList.CPSMART('status')
	check((T.prints[#T.prints] or ''):find('anchor=cursor', 1, true) ~= nil,
		'V: /cpeq status reports anchor=')
	G.SlashCmdList.CPSMART('diag')
	check((T.prints[#T.prints] or ''):find('anchor=cursor', 1, true) ~= nil,
		'V: /cpeq diag reports anchor=')

	-- Anchor changes are insecure: defer in combat, re-stamp on regen.
	T.combat = true
	check(M.SetAnchor('target') == 'target' and db.anchor == 'target'
		and M.IsPending(), 'V: in-combat anchor change persists + sets pending')
	check(T.button.attrs.macroSpell2 == SPELL2_CURSOR,
		'V: in-combat anchor change does not write secure attributes')
	T.combat = false
	T.fireEvent('PLAYER_REGEN_ENABLED')
	check(T.button.attrs.macroSpell2 == SPELL2_TARGET and not M.IsPending(),
		'V: PLAYER_REGEN_ENABLED re-stamps with the new anchor')

	-- A persisted invalid value is normalized to cursor at load.
	local T2, M2 = loadMod({ dbSeed = { mode = 'item', anchor = 'bogus' },
		eqbItem = 'item:12345' })
	check(M2.GetDB().anchor == 'cursor', 'V: invalid persisted anchor -> cursor')
	check(T2.button.attrs.macroItem2 == ITEM2_CURSOR,
		'V: invalid persisted anchor keeps cursor macro')

	-- One-time migration: a stored 'target' becomes 'cursor' and is reported.
	local T3, M3 = loadMod({ dbSeed = { mode = 'item', anchor = 'target' },
		eqbItem = 'item:12345' })
	check(M3.GetDB().anchor == 'cursor' and M3.GetDB().anchorMigrated == true,
		'V: stored target migrated to cursor once')
	check(T3.button.attrs.macroItem2 == ITEM2_CURSOR,
		'V: migrated anchor stamps [@cursor]')
	G.SlashCmdList.CPSMART('status')
	check((T3.prints[#T3.prints] or ''):find('anchor=cursor (migrated)', 1, true) ~= nil,
		'V: status reports anchor=cursor (migrated)')

	-- After migration is recorded, an explicit target is NOT migrated again.
	local T4, M4 = loadMod({ dbSeed = { mode = 'item', anchor = 'target',
		anchorMigrated = true }, eqbItem = 'item:12345' })
	check(M4.GetDB().anchor == 'target', 'V: explicit target after migration kept')
	check(T4.button.attrs.macroItem2 == ITEM2_TARGET,
		'V: explicit target stamps [@target]')
	G.SlashCmdList.CPSMART('status')
	local s4 = T4.prints[#T4.prints] or ''
	check(s4:find('anchor=target', 1, true) ~= nil
		and s4:find('(migrated)', 1, true) == nil,
		'V: status does not claim a migration for an explicit target')

	-- Still ZERO forbidden writes: anchor changes never add a CVar name
	-- beyond the two approved load-time targeting writes.
	local onlyApproved = true
	for name in pairs(T.setCVarCalls) do
		if name ~= 'GamePadCursorCenteredEmulation' and name ~= 'CursorCenteredYPos' then
			onlyApproved = false
		end
	end
	check(onlyApproved and T.forbidden == 0,
		'V: anchor changes never write other CVars / ConsolePort / bindings')

	local T5 = loadMod({ dbSeed = { mode = 'spell', anchor = 'target',
		anchorMigrated = true, spell = { id = 12345, name = 'Fake AoE Spell' } } })
	check(T5.button.attrs.macroSpell2 == SPELL2_TARGET,
		'V: persisted explicit target anchor stamps spell macro on load')
end

-- W: user-approved persistence of exactly TWO targeting CVars ---------------
do
	-- Wrong starting values -> exactly two writes, correct keys/values.
	local T, M = loadMod({
		cvars = { GamePadCursorCenteredEmulation = '0', CursorCenteredYPos = '0.5' },
	})
	check(T.setCVar == 2, 'W: wrong CVars at load -> exactly 2 writes')
	check(T.setCVarCalls.GamePadCursorCenteredEmulation == '1',
		'W: writes GamePadCursorCenteredEmulation=1')
	check(T.setCVarCalls.CursorCenteredYPos == '0.675',
		'W: writes CursorCenteredYPos=0.52')
	local w = M.GetCVarWrites()
	check(#w == 2, 'W: GetCVarWrites reports exactly 2 writes')
	check(w[1] and w[1].name == 'GamePadCursorCenteredEmulation' and w[1].value == '1',
		'W: first recorded write is emu=1')
	check(w[2] and w[2].name == 'CursorCenteredYPos' and w[2].value == '0.675',
		'W: second recorded write is ypos=0.675')

	-- /cpsmart cvars is read-only and prints current vs wanted with wrote= flag.
	-- Call it before loading another module: the harness swaps the global print.
	M.slash('cvars')
	local s = T.prints[#T.prints] or ''
	check(s:find('emu=', 1, true) ~= nil and s:find('ypos=', 1, true) ~= nil,
		'W: /cpsmart cvars prints emu= and ypos= labels')
	check(s:find('want=1', 1, true) ~= nil
		and s:find('want=0.675', 1, true) ~= nil,
		'W: /cpsmart cvars prints wanted values')
	check(s:find('wrote=yes', 1, true) ~= nil,
		'W: /cpsmart cvars reports wrote=yes after a write')
	check(T.setCVar == 2, 'W: /cpsmart cvars itself writes no CVars')

	-- Already-matching values -> zero writes.
	local T2, M2 = loadMod({
		cvars = { GamePadCursorCenteredEmulation = '1', CursorCenteredYPos = '0.675' },
	})
	check(T2.setCVar == 0, 'W: matching CVars at load -> zero writes')
	check(#M2.GetCVarWrites() == 0, 'W: GetCVarWrites empty when values match')
	T2.fireEvent('PLAYER_LOGIN')
	check(T2.setCVar == 0, 'W: PLAYER_LOGIN writes nothing when values already match')
	M2.slash('cvars')
	local s2 = T2.prints[#T2.prints] or ''
	check(s2:find('wrote=no', 1, true) ~= nil,
		'W: /cpsmart cvars reports wrote=no when nothing was written')

	-- Combat deferral: no writes in combat, applied on PLAYER_REGEN_ENABLED.
	local T3, M3 = loadMod({
		combat = true,
		cvars = { GamePadCursorCenteredEmulation = '0', CursorCenteredYPos = '0.5' },
	})
	check(T3.setCVar == 0, 'W: no CVar writes at load while in combat')
	T3.combat = false
	T3.fireEvent('PLAYER_REGEN_ENABLED')
	check(T3.setCVar == 2, 'W: deferred targeting CVars applied after regen')
	check(T3.setCVarCalls.GamePadCursorCenteredEmulation == '1'
		and T3.setCVarCalls.CursorCenteredYPos == '0.675',
		'W: regen applies the exact two approved values')
	check(#M3.GetCVarWrites() == 2, 'W: GetCVarWrites reflects regen-applied writes')

	-- PLAYER_LOGIN re-applies after a fresh login / load-order difference.
	local T4 = loadMod({
		cvars = { GamePadCursorCenteredEmulation = '1', CursorCenteredYPos = '0.675' },
	})
	G.GetCVar = function(name)
		if name == 'GamePadCursorCenteredEmulation' then return '0' end
		if name == 'CursorCenteredYPos' then return '0.5' end
		return '0'
	end
	T4.fireEvent('PLAYER_LOGIN')
	check(T4.setCVar == 2, 'W: PLAYER_LOGIN re-applies targeting CVars')

	-- Manual test handles exposed and functional.
	local T5, M5 = loadMod({
		cvars = { GamePadCursorCenteredEmulation = '1', CursorCenteredYPos = '0.675' },
	})
	check(type(M5.ApplyCVars) == 'function' and type(M5.GetCVarWrites) == 'function',
		'W: M.ApplyCVars and M.GetCVarWrites exposed')
	G.GetCVar = function(name)
		if name == 'GamePadCursorCenteredEmulation' then return '0' end
		if name == 'CursorCenteredYPos' then return '0.5' end
		return '0'
	end
	M5.ApplyCVars()
	check(T5.setCVar == 2, 'W: M.ApplyCVars writes the two CVars')
	check(#M5.GetCVarWrites() == 2, 'W: GetCVarWrites reflects manual apply')
end

-- X1: merged crosshair frame identity, our asset path, geometry, animation ----
do
	local T, M = loadMod({ cvars = { CursorCenteredYPos = '0.5' } })
	local f = T.crosshairFrame
	check(f ~= nil, 'X1: CPEQCrosshairFrame created at load')
	check(f and f.name == 'CPEQCrosshairFrame', 'X1: crosshair uses OUR frame name')
	check(M.GetCrosshair() == f, 'X1: M.GetCrosshair returns our frame')
	check(T.frames.ConsolePort_CombatModeCrosshairFrame == nil,
		'X1: no frame named ConsolePort_CombatModeCrosshairFrame')
	check(f.kind == 'Frame' and f.parent == G.UIParent,
		'X1: crosshair is a Frame parented to UIParent')
	local tex = f.textures[1]
	check(tex ~= nil, 'X1: crosshair texture created')
	local base = 'Interface\\AddOns\\ConsolePort_SmartExtraButton\\assets\\crosshairDefault.blp'
	check(tex.path == base, 'X1: base texture uses OUR addon asset path')
	check(tex.path:find('ConsolePort_CombatModeCrosshair', 1, true) == nil,
		'X1: texture path never references the old addon folder')
	check(tex.blendMode == 'BLEND' and tex.allPoints == f, 'X1: texture BLEND + SetAllPoints')
	check(f.strata == 'LOW' and f.size[1] == 64 and f.size[2] == 64 and f.alpha == 0.8,
		'X1: frame strata LOW, size 64, alpha 0.8')
	check(f.scale == 1, 'X1: starting scale 1')
	local grp = f.animGroups[1]
	check(grp ~= nil and grp.anims[1] ~= nil, 'X1: animation group + scale animation created')
	local a = grp.anims[1]
	check(a.kind == 'Scale' and a.duration == 0.15
		and a.scaleFrom[1] == 1 and a.scaleFrom[2] == 1
		and a.scaleTo[1] == 0.9 and a.scaleTo[2] == 0.9
		and a.smoothProgress == 0.15 and a.smoothing == 'IN_OUT',
		'X1: scale animation 1->0.9 params preserved')
	check(grp._scripts.OnFinished ~= nil, 'X1: OnFinished script installed on group')
	check(#grp.plays == 1, 'X1: base appearance plays animation once at init')
	check(f._shown == true and tex._shown == true, 'X1: default enabled -> visible')
	check(M.GetDB().xhair == true, 'X1: db.xhair defaults to true')
end

-- X2: position uses CVar Y and the 0.6 fallback guard ------------------------
do
	local T = loadMod({ cvars = { CursorCenteredYPos = '0.4' }, screenHeight = 1000 })
	local p = T.crosshairFrame.point
	check(p and p[1] == 'CENTER' and p[2] == G.UIParent and p[3] == 'BOTTOM' and p[4] == 0,
		'X2: SetPoint CENTER of UIParent at BOTTOM, x=0')
	check(p and p[5] == 400, 'X2: Y offset = screenHeight * CVar 0.4 = 400')
	local T2 = loadMod({ cvars = { CursorCenteredYPos = '0' }, screenHeight = 1000 })
	check(T2.crosshairFrame.point[5] == 600,
		'X2: zero/invalid CVar falls back to 0.6 -> Y=600')
	local T3 = loadMod({ cvars = { CursorCenteredYPos = '1.4' }, screenHeight = 1000 })
	check(T3.crosshairFrame.point[5] == 600,
		'X2: out-of-range CVar falls back to 0.6 -> Y=600')
end

-- X3: soft-enemy / soft-interact events change texture + color ---------------
do
	local hit = 'Interface\\AddOns\\ConsolePort_SmartExtraButton\\assets\\crosshairDefault-hit.blp'
	local T = loadMod({
		units = { softenemy = { exists = true, guid = true } },
		reactions = { softenemy = 2 },
		objects = { softinteract = true },
	})
	local tex = T.crosshairFrame.textures[1]
	local grp = T.crosshairFrame.animGroups[1]
	T.fireEvent('PLAYER_SOFT_ENEMY_CHANGED')
	check(tex.path == hit, 'X3: soft enemy -> -hit texture')
	check(tex.vertexColor[1] == 1 and math.abs(tex.vertexColor[2] - 0.2) < 1e-9
		and math.abs(tex.vertexColor[3] - 0.3) < 1e-9,
		'X3: soft enemy hostile -> red vertex color')
	check(grp.plays[2] == false, 'X3: hostile appearance plays forward (reverse=false)')
	T.fireEvent('PLAYER_SOFT_INTERACT_CHANGED')
	check(tex.path == hit, 'X3: soft interact object -> -hit texture')
	check(tex.vertexColor[1] == 1 and math.abs(tex.vertexColor[2] - 0.8) < 1e-9
		and math.abs(tex.vertexColor[3] - 0.2) < 1e-9,
		'X3: soft interact object -> yellow vertex color')

	local T2 = loadMod({
		units = { softenemy = { exists = true, guid = true } },
		reactions = { softenemy = 6 },
	})
	T2.fireEvent('PLAYER_SOFT_ENEMY_CHANGED')
	local c2 = T2.crosshairFrame.textures[1].vertexColor
	check(c2[2] == 1 and math.abs(c2[3] - 0.3) < 1e-9,
		'X3: friendly reaction -> green vertex color')

	local T3 = loadMod()
	local tex3 = T3.crosshairFrame.textures[1]
	T3.fireEvent('PLAYER_SOFT_ENEMY_CHANGED')
	check(tex3.path:find('crosshairDefault.blp', 1, true) ~= nil,
		'X3: no soft target -> base/default texture')
	check(tex3.vertexColor[1] == 1 and tex3.vertexColor[2] == 1 and tex3.vertexColor[3] == 1,
		'X3: no soft target -> white base color')
end

-- X4: /cpsmart xhair on|off hides/shows + persists in CPEQDB ----------------
do
	local T, M = loadMod()
	local f = T.crosshairFrame
	local tex = f.textures[1]
	G.SlashCmdList.CPSMART('xhair off')
	check(M.GetDB().xhair == false, 'X4: xhair off persists false in CPEQDB')
	check(f._shown == false and tex._shown == false, 'X4: off hides frame + texture')
	check(M.Diag():find('xhair=off', 1, true) ~= nil, 'X4: diag reports xhair=off')
	G.SlashCmdList.CPSMART('xhair on')
	check(M.GetDB().xhair == true, 'X4: xhair on restores true in DB')
	check(f._shown == true and tex._shown == true, 'X4: on shows frame + texture')
	check(M.Diag():find('xhair=on', 1, true) ~= nil, 'X4: diag reports xhair=on')
	G.SlashCmdList.CPSMART('xhair bogus')
	check(M.GetDB().xhair == true, 'X4: invalid xhair value ignored')
	check((T.prints[#T.prints] or ''):find('usage: /cpeq xhair on|off', 1, true) ~= nil,
		'X4: invalid xhair prints usage')
	check(M.SetCrosshairEnabled(false) == false and M.GetDB().xhair == false,
		'X4: M.SetCrosshairEnabled(false) handle works')
	check(M.SetCrosshairEnabled(true) == true and M.GetDB().xhair == true,
		'X4: M.SetCrosshairEnabled(true) handle works')

	local T2 = loadMod({ dbSeed = { mode = 'item', xhair = false } })
	check(T2.crosshairFrame._shown == false
		and T2.crosshairFrame.textures[1]._shown == false,
		'X4: persisted xhair=false hides frame + texture at load')

	local T3, M3 = loadMod({
		units = { softenemy = { exists = true, guid = true } },
		reactions = { softenemy = 2 },
	})
	M3.SetCrosshairEnabled(false)
	local tex3 = T3.crosshairFrame.textures[1]
	tex3.path = 'sentinel'
	T3.fireEvent('PLAYER_SOFT_ENEMY_CHANGED')
	check(tex3.path == 'sentinel', 'X4: soft events ignored while crosshair disabled')
end

-- X5: /cpsmart y writes ONLY CursorCenteredYPos and repositions --------------
do
	local T, M = loadMod({
		cvars = { GamePadCursorCenteredEmulation = '1', CursorCenteredYPos = '0.675' },
		screenHeight = 1000,
	})
	check(T.setCVar == 0, 'X5: load writes no CVars when values already correct')
	G.SlashCmdList.CPSMART('y 0.4')
	check(T.setCVar == 1, 'X5: /cpsmart y writes exactly one CVar')
	check(T.setCVarCalls.CursorCenteredYPos == '0.4', 'X5: writes CursorCenteredYPos=0.4')
	check(T.setCVarCalls.GamePadCursorCenteredEmulation == nil,
		'X5: does NOT touch GamePadCursorCenteredEmulation')
	local names = 0
	for _ in pairs(T.setCVarCalls) do names = names + 1 end
	check(names == 1, 'X5: only the CursorCenteredYPos name was written')
	local p = T.crosshairFrame.point
	check(p and p[5] == 400, 'X5: crosshair repositioned to Y=400 after y command')
	check((T.prints[#T.prints] or ''):find('0.4', 1, true) ~= nil, 'X5: prints new value')
	check(T.forbidden == 0, 'X5: no forbidden ConsolePort / binding / CPAPI calls')
	G.SlashCmdList.CPSMART('y 1.5')
	G.SlashCmdList.CPSMART('y 0')
	G.SlashCmdList.CPSMART('y abc')
	check(T.setCVar == 1, 'X5: out-of-range / non-numeric y rejected without CVar write')
	check(M.SetCrosshairY('0.9') == true
		and T.setCVarCalls.CursorCenteredYPos == '0.9',
		'X5: M.SetCrosshairY handle works')
	check(T.crosshairFrame.point[5] == 900, 'X5: M.SetCrosshairY repositions immediately')
end

-- X6: NO GameTooltip / tooltip frame is ever created --------------------------
do
	local T = loadMod()
	check(T.tooltipCreations == 0, 'X6: CreateFrame never asked for a GameTooltip')
	check(T.frames.GameTooltip == nil, 'X6: no GameTooltip frame registered')
	local tooltips = 0
	for _, fr in ipairs(T.createdList) do
		if fr.kind == 'GameTooltip' then tooltips = tooltips + 1 end
	end
	check(tooltips == 0, 'X6: zero tooltip frames in created list')
	check(SOURCE:find("CreateFrame%s*%(%s*['\"]GameTooltip", 1) == nil,
		'X6: source contains no CreateFrame("GameTooltip") call')
	check(SOURCE:find('NO GameTooltip / tooltip frame', 1, true) ~= nil,
		'X6: explicit no-tooltip code comment present')
end

-- X7: soft events reused on OUR frame; no second unnamed event frame ---------
do
	local T = loadMod()
	check(T.events.PLAYER_SOFT_ENEMY_CHANGED and T.events.PLAYER_SOFT_INTERACT_CHANGED,
		'X7: both soft-target events registered')
	check(T.eventsFrame._events.PLAYER_SOFT_ENEMY_CHANGED
		and T.eventsFrame._events.PLAYER_SOFT_INTERACT_CHANGED,
		'X7: soft events registered on CPEQEvents (our frame)')
	local unnamed = 0
	for _, fr in ipairs(T.createdList) do
		if fr.kind == 'Frame' and fr.name == nil then unnamed = unnamed + 1 end
	end
	check(unnamed == 0, 'X7: no second unnamed event frame created')
end

-- X8: diag / status expose xhair= and ypos= ----------------------------------
do
	local T, M = loadMod({ cvars = { CursorCenteredYPos = '0.5' } })
	G.SlashCmdList.CPSMART('status')
	local s = T.prints[#T.prints] or ''
	check(s:find('xhair=on', 1, true) ~= nil, 'X8: status prints xhair=')
	check(s:find('ypos=', 1, true) ~= nil, 'X8: status prints ypos=')
	local d = M.Diag()
	check(d:find('xhair=on', 1, true) ~= nil, 'X8: diag prints xhair=')
	check(d:find('ypos=', 1, true) ~= nil, 'X8: diag prints ypos=')
end


-- Y1: extra-action branch via the secure [extrabar] macro conditional --------
do
	local T, M = loadMod()
	local db = M.GetDB()
	check(db.extra == 'auto', 'Y1: default extra mode is auto')
	local a = T.button.attrs
	check(a.macroItem1 == EXTRA_AUTO .. useSoft('item:12345'),
		'Y1: auto press-1 carries the [extrabar] branch')
	check(a.macroItem1:find('/click [extrabar] ExtraActionButton1', 1, true) ~= nil
		and a.macroItem1:find('/stopmacro [extrabar]', 1, true) ~= nil,
		'Y1: exact [extrabar] click + stopmacro lines')
	check(a.macroItem2:find('[extrabar]', 1, true) == nil,
		'Y1: press-2 does not carry the extra branch')

	G.SlashCmdList.CPEQ('extra on')
	check(db.extra == 'on', 'Y1: /cpeq extra on persists')
	check(T.button.attrs.macroItem1 == EXTRA_ON .. useSoft('item:12345'),
		'Y1: on press-1 clicks ExtraActionButton1 unconditionally then stops')
	check(T.button.attrs.macroItem1:find('[extrabar]', 1, true) == nil,
		'Y1: on mode has no conditional')

	G.SlashCmdList.CPEQ('extra off')
	check(db.extra == 'off', 'Y1: /cpeq extra off persists')
	check(T.button.attrs.macroItem1 == useSoft('item:12345'),
		'Y1: off press-1 is the plain targeting command')
	check(T.button.attrs.macroItem1:find('ExtraActionButton1', 1, true) == nil,
		'Y1: off mode has no extra-action branch')

	-- Spell mode gets the same press-1 prefix.
	G.SlashCmdList.CPEQ('extra auto')
	G.SlashCmdList.CPEQ('spell 12345')
	check(T.button.attrs.macroSpell1 == EXTRA_AUTO .. castSoft('Fake AoE Spell'),
		'Y1: spell press-1 carries the [extrabar] branch')
	check(T.button.attrs.macroSpell2 == '/stopspelltarget\n/cast [@cursor] Fake AoE Spell',
		'Y1: spell press-2 is unchanged')

	-- Invalid value is ignored, usage printed.
	G.SlashCmdList.CPEQ('extra bogus')
	check(db.extra == 'auto', 'Y1: invalid extra value ignored')
	check((T.prints[#T.prints] or ''):find('usage: /cpeq extra auto|on|off', 1, true) ~= nil,
		'Y1: invalid extra prints usage')

	-- Changing macrotext is insecure: defer in combat, apply on regen.
	T.combat = true
	G.SlashCmdList.CPEQ('extra on')
	check(db.extra == 'on' and M.IsPending(), 'Y1: in-combat extra change defers')
	check(T.button.attrs.macroSpell1 == EXTRA_AUTO .. castSoft('Fake AoE Spell'),
		'Y1: no secure attribute write while in combat')
	T.combat = false
	T.fireEvent('PLAYER_REGEN_ENABLED')
	check(T.button.attrs.macroSpell1 == EXTRA_ON .. castSoft('Fake AoE Spell')
		and not M.IsPending(),
		'Y1: regen applies the deferred extra mode')
end

-- Y2: PAD4 override ownership and /cpeq bind on|off --------------------------
do
	local T, M = loadMod({ noEqb = true })
	check(M.GetDB().bind == true, 'Y2: binding enabled by default')
	G.SlashCmdList.CPEQ('status')
	check((T.prints[#T.prints] or ''):find('binding=PAD4', 1, true) ~= nil,
		'Y2: status reports binding=PAD4')

	local bindCount = #T.bindings
	G.SlashCmdList.CPEQ('bind off')
	check(M.GetDB().bind == false, 'Y2: /cpeq bind off persists false')
	check(T.clearBindings >= 2, 'Y2: bind off clears our overrides')
	check(#T.bindings == bindCount, 'Y2: bind off adds no new PAD4 override')
	G.SlashCmdList.CPEQ('status')
	check((T.prints[#T.prints] or ''):find('binding=off', 1, true) ~= nil,
		'Y2: status reports binding=off')

	G.SlashCmdList.CPEQ('bind on')
	check(M.GetDB().bind == true, 'Y2: /cpeq bind on persists true')
	local last = T.bindings[#T.bindings]
	check(last and last.key == 'PAD4' and last.button == 'CPEQButton',
		'Y2: bind on re-adds the PAD4 override only')

	G.SlashCmdList.CPEQ('bind bogus')
	local bad = (T.prints[#T.prints - 1] or '') .. '\n' .. (T.prints[#T.prints] or '')
	check(bad:find('usage: /cpsmart bind pad4|alt|off', 1, true) ~= nil,
		'Y2: invalid bind prints usage')

	-- In combat the override cannot be touched; defer to regen.
	local clears = T.clearBindings
	T.combat = true
	G.SlashCmdList.CPEQ('bind off')
	check(M.GetDB().bind == false and M.IsPending() and T.clearBindings == clears,
		'Y2: in-combat bind change defers without touching the override')
	T.combat = false
	T.fireEvent('PLAYER_REGEN_ENABLED')
	check(T.clearBindings > clears, 'Y2: regen applies the bind change')
end

-- Y3: /cpeq primary command and both legacy aliases share one handler --------
do
	local T, M = loadMod()
	check(G.SlashCmdList.CPEQ == G.SlashCmdList.CPSMART,
		'Y3: CPEQ and CPSMART slash keys share the handler')
	for _, key in ipairs({ 'CPEQ', 'CPSMART' }) do
		G.SlashCmdList[key]('status')
		check((T.prints[#T.prints] or ''):find('CPEQ:', 1, true) ~= nil,
			'Y3: ' .. key .. ' runs the shared handler')
	end
	check(G.SLASH_CPEQ1 == '/cpeq' and G.SLASH_CPSMART1 == '/cpsmart'
		and G.SLASH_CPSMART2 == '/cpsb', 'Y3: all three slash strings registered')
end

-- Y4: ExtraQuestButton is optional; quest log only works without it ---------
do
	local T, M = loadMod({ noEqb = true })
	check(M.GetItemSource() == 'fallback', 'Y4: absent EQB reports fallback source')
	check(T.button.attrs.macroItem1 == EXTRA_AUTO .. '/click ExtraActionButton1',
		'Y4: absent EQB uses the native ExtraActionButton1 fallback')
	check(T.button.attrs.macroItem1:find('/click ExtraQuestButton', 1, true) == nil,
		'Y4: absent EQB never references the third-party button')
	G.SlashCmdList.CPEQ('status')
	local s = T.prints[#T.prints] or ''
	check(s:find('extraQuestButton=absent', 1, true) ~= nil,
		'Y4: status reports extraQuestButton=absent')
	check(s:find('itemSource=fallback', 1, true) ~= nil
		and s:find('item=none', 1, true) ~= nil,
		'Y4: status reports itemSource=fallback and item=none')

	local T2, M2 = loadMod({
		noEqb = true,
		questModern = { ids = { 77 }, items = { [77] = { 'item:556677' } } },
	})
	check(T2.button.attrs.macroItem1 == EXTRA_AUTO .. useSoft('item:556677'),
		'Y4: quest log alone resolves the item without EQB')
	check(M2.GetItemSource() == 'questlog', 'Y4: source is questlog')
	G.SlashCmdList.CPEQ('status')
	check((T2.prints[#T2.prints] or ''):find('item=item:556677', 1, true) ~= nil,
		'Y4: status prints the quest-log item')
end

-- Y5: SavedVariables migration from CPSEBDB to CPEQDB -----------------------
do
	local legacy = { mode = 'spell', anchor = 'cursor',
		spell = { id = 12345, name = 'Fake AoE Spell' } }
	local T, M = loadMod({ legacyDB = legacy, eqbItem = 'item:900' })
	check(M.GetDB() == legacy, 'Y5: legacy CPSEBDB table inherited')
	check(rawget(_G, 'CPEQDB') == legacy, 'Y5: CPEQDB points at the legacy table')
	check(rawget(_G, 'CPSEBDB') == nil, 'Y5: old CPSEBDB global cleared')
	check(M.GetDB().mode == 'spell', 'Y5: inherited mode preserved')
	check(T.button.attrs.macroSpell2
		== '/stopspelltarget\n/cast [@cursor] Fake AoE Spell',
		'Y5: inherited spell re-stamped')
end

-- Z1: icon overlay slot discovery via ConsolePort bindings -------------------
do
	local T, M = loadMod({
		iconSlot = 'ConsolePortGamepadBar1Slot4',
		cpBindings = { PAD4 = { [''] = 'CLICK ConsolePortGamepadBar1Slot4:LeftButton' } },
		eqbItem = 'item:98765',
	})
	local slot, src, tex = M.GetIconState()
	check(slot == 'ConsolePortGamepadBar1Slot4',
		'Z1: PAD4 binding resolves to ConsolePortGamepadBar1Slot4')
	check(src == 'item' and tex == 134400,
		'Z1: item icon source + fixed stub texture')
	check(T.lastItemIconID == 98765, 'Z1: GetItemIcon called with the item id')
	check(T.iconOverlay ~= nil and T.iconOverlay._shown == true,
		'Z1: overlay created and shown')
	check(T.iconOverlay and T.iconOverlay.point
		and T.iconOverlay.point[1] == 'CENTER'
		and T.iconOverlay.point[2] == G.ConsolePortGamepadBar1Slot4,
		'Z1: overlay anchored to the discovered slot')
	check(T.iconOverlay.fontStrings and T.iconOverlay.fontStrings[1].text == 'Y',
		'Z1: key hint text is Y')
	G.SlashCmdList.CPEQ('status')
	local s = T.prints[#T.prints] or ''
	check(s:find('iconSlot=ConsolePortGamepadBar1Slot4', 1, true) ~= nil,
		'Z1: status prints iconSlot')
	check(s:find('iconSource=item', 1, true) ~= nil
		and s:find('iconTexture=134400', 1, true) ~= nil,
		'Z1: status prints iconSource + iconTexture')
end

-- Z2: slot discovery failure draws nothing and reports missing --------------
do
	local T, M = loadMod({ noEqb = true })
	check(T.iconOverlay == nil, 'Z2: no overlay when the slot cannot be found')
	local slot, src, tex = M.GetIconState()
	check(slot == nil and src == 'none' and tex == nil,
		'Z2: icon state degrades to missing/none')
	G.SlashCmdList.CPEQ('status')
	local s = T.prints[#T.prints] or ''
	check(s:find('iconSlot=missing', 1, true) ~= nil
		and s:find('iconSource=none', 1, true) ~= nil
		and s:find('iconTexture=none', 1, true) ~= nil,
		'Z2: status reports iconSlot=missing / iconSource=none')
end

-- Z3: known-name fallback when ConsolePort bindings are unavailable ---------
do
	local T, M = loadMod({
		iconSlot = 'ConsolePortGamepadBar2Slot4',
		dbSeed = { mode = 'spell', anchor = 'cursor',
			spell = { id = 12345, name = 'Fake AoE Spell' } },
		spellTexture = 777888,
	})
	local slot, src, tex = M.GetIconState()
	check(slot == 'ConsolePortGamepadBar2Slot4',
		'Z3: fallback candidate ConsolePortGamepadBar2Slot4 found')
	check(src == 'spell' and tex == 777888,
		'Z3: spell icon source uses the spell texture')
	check(T.iconOverlay.textures[1].path == 777888,
		'Z3: overlay texture set to the spell texture')
end

-- Z4: extra-action icon takes priority while ExtraActionButton1 is shown ----
do
	local T, M = loadMod({
		iconSlot = 'ConsolePortGamepadBar1Slot4',
		cpBindings = { PAD4 = { [''] = 'CLICK ConsolePortGamepadBar1Slot4:LeftButton' } },
		extraFrame = true, extraShown = true, extraTexture = 555666,
		eqbItem = 'item:444',
	})
	local slot, src, tex = M.GetIconState()
	check(src == 'extra' and tex == 555666,
		'Z4: auto + shown extra bar -> extra icon')
	G.SlashCmdList.CPEQ('extra off')
	local _, src2 = M.GetIconState()
	check(src2 == 'item', 'Z4: extra off falls back to the item icon')
	G.SlashCmdList.CPEQ('extra on')
	local _, src3 = M.GetIconState()
	check(src3 == 'extra', 'Z4: extra on keeps the extra icon')

	local T2, M2 = loadMod({
		iconSlot = 'ConsolePortGamepadBar1Slot4',
		cpBindings = { PAD4 = { [''] = 'CLICK ConsolePortGamepadBar1Slot4:LeftButton' } },
		extraFrame = true, extraShown = false, extraTexture = 555666,
		eqbItem = 'item:444',
	})
	G.SlashCmdList.CPEQ('extra auto')
	local _, src4 = M2.GetIconState()
	check(src4 == 'item', 'Z4: auto + hidden extra bar -> item icon')
end

-- Z5: overlay tooltip uses the shared Blizzard GameTooltip ------------------
do
	local T, M = loadMod({
		iconSlot = 'ConsolePortGamepadBar1Slot4',
		cpBindings = { PAD4 = { [''] = 'CLICK ConsolePortGamepadBar1Slot4:LeftButton' } },
		eqbItem = 'item:98765',
	})
	local o = T.iconOverlay
	check(o and type(o._scripts.OnEnter) == 'function'
		and type(o._scripts.OnLeave) == 'function',
		'Z5: OnEnter/OnLeave installed')
	o._scripts.OnEnter(o)
	check(G.GameTooltip.owner == o and G.GameTooltip.anchor == 'ANCHOR_RIGHT',
		'Z5: tooltip owner is the overlay, ANCHOR_RIGHT')
	check(G.GameTooltip.itemID == 98765, 'Z5: item tooltip via SetItemByID')
	o._scripts.OnLeave()
	check(G.GameTooltip.hidden == 1, 'Z5: OnLeave hides the shared tooltip')

	local T2, M2 = loadMod({
		iconSlot = 'ConsolePortGamepadBar1Slot4',
		cpBindings = { PAD4 = { [''] = 'CLICK ConsolePortGamepadBar1Slot4:LeftButton' } },
		dbSeed = { mode = 'spell', anchor = 'cursor',
			spell = { id = 12345, name = 'Fake AoE Spell' } },
	})
	local o2 = T2.iconOverlay
	o2._scripts.OnEnter(o2)
	check(G.GameTooltip.spellID == 12345, 'Z5: spell tooltip via SetSpellByID')
end

-- Z6: /cpeq icon on|off toggles and persists --------------------------------
do
	local T, M = loadMod({
		iconSlot = 'ConsolePortGamepadBar1Slot4',
		cpBindings = { PAD4 = { [''] = 'CLICK ConsolePortGamepadBar1Slot4:LeftButton' } },
		eqbItem = 'item:321',
	})
	G.SlashCmdList.CPEQ('icon off')
	check(M.GetDB().icon == false, 'Z6: icon off persists false')
	check(T.iconOverlay._shown == false, 'Z6: icon off hides the overlay')
	G.SlashCmdList.CPEQ('status')
	local s = T.prints[#T.prints] or ''
	check(s:find('icon=off', 1, true) ~= nil
		and s:find('iconSource=none', 1, true) ~= nil,
		'Z6: status reports icon=off')
	G.SlashCmdList.CPEQ('icon on')
	check(M.GetDB().icon == true and T.iconOverlay._shown == true,
		'Z6: icon on shows the overlay again')
	check(M.GetIconState() == 'ConsolePortGamepadBar1Slot4',
		'Z6: slot still resolvable after toggle')
	G.SlashCmdList.CPEQ('icon bogus')
	check((T.prints[#T.prints] or ''):find('usage: /cpeq icon on|off', 1, true) ~= nil,
		'Z6: invalid icon value prints usage')
end

-- Z7: icon refresh on ACTIONBAR_UPDATE_STATE / SPELLS_CHANGED ---------------
do
	local T, M = loadMod({
		iconSlot = 'ConsolePortGamepadBar1Slot4',
		cpBindings = { PAD4 = { [''] = 'CLICK ConsolePortGamepadBar1Slot4:LeftButton' } },
		dbSeed = { mode = 'spell', anchor = 'cursor',
			spell = { id = 12345, name = 'Fake AoE Spell' } },
		spellTexture = 111,
	})
	check(T.iconOverlay.textures[1].path == 111, 'Z7: initial spell texture 111')
	G.C_Spell.GetSpellTexture = function() return 222 end
	T.fireEvent('ACTIONBAR_UPDATE_STATE')
	check(T.iconOverlay.textures[1].path == 222,
		'Z7: ACTIONBAR_UPDATE_STATE refreshes the icon')
	G.C_Spell.GetSpellTexture = function() return 333 end
	T.fireEvent('SPELLS_CHANGED')
	check(T.iconOverlay.textures[1].path == 333,
		'Z7: SPELLS_CHANGED refreshes the icon')
end

-- Z8: in-combat icon refresh defers to PLAYER_REGEN_ENABLED -----------------
do
	local T, M = loadMod({
		iconSlot = 'ConsolePortGamepadBar1Slot4',
		cpBindings = { PAD4 = { [''] = 'CLICK ConsolePortGamepadBar1Slot4:LeftButton' } },
		eqbItem = 'item:123',
	})
	check(T.iconOverlay ~= nil, 'Z8: overlay exists before combat')
	local pathBefore = T.iconOverlay.textures[1].path
	G.GetItemIcon = function() return 999 end
	T.combat = true
	T.fireEvent('ACTIONBAR_UPDATE_STATE')
	check(T.iconOverlay.textures[1].path == pathBefore and M.IsPending(),
		'Z8: in-combat icon refresh deferred')
	T.combat = false
	T.fireEvent('PLAYER_REGEN_ENABLED')
	check(T.iconOverlay.textures[1].path == 999,
		'Z8: regen applies the pending icon refresh')
end

-- AA1: no ConsolePort_SoftTip -> own crosshair (previous behavior), status=own ---
do
	local T, M = loadMod()
	check(T.crosshairFrame ~= nil and T.crosshairFrame.name == 'CPEQCrosshairFrame',
		'AA1: without SoftTip the addon builds its own crosshair frame')
	check(M.IsCrosshairShared() == false, 'AA1: IsCrosshairShared is false')
	check(T.softTip == nil, 'AA1: no CPSoftTip host stub present')
	G.SlashCmdList.CPSMART('status')
	local s = T.prints[#T.prints] or ''
	check(s:find('crosshair=own', 1, true) ~= nil,
		'AA1: /cpsmart status reports crosshair=own')
	check(M.Diag():find('crosshair=own', 1, true) ~= nil,
		'AA1: diag reports crosshair=own')
end

-- AA2: SoftTip present at load -> no own frame, shared acquire -----------------
do
	local T, M = loadMod({ softTip = true })
	check(T.crosshairFrame == nil,
		'AA2: SoftTip present -> no CPEQCrosshairFrame is created')
	check(M.IsCrosshairShared() == true, 'AA2: IsCrosshairShared is true')
	check(#T.softTip.acquireCalls == 1
		and T.softTip.acquireCalls[1] == 'ConsolePort_SmartExtraButton',
		'AA2: AcquireCrosshair("ConsolePort_SmartExtraButton") called once')
	check(T.softTip.acquired.ConsolePort_SmartExtraButton == true,
		'AA2: the owner key is registered in SoftTip')
	G.SlashCmdList.CPSMART('status')
	local s = T.prints[#T.prints] or ''
	check(s:find('crosshair=shared(SoftTip)', 1, true) ~= nil,
		'AA2: /cpsmart status reports crosshair=shared(SoftTip)')
	check(M.Diag():find('crosshair=shared(SoftTip)', 1, true) ~= nil,
		'AA2: diag reports crosshair=shared(SoftTip)')
end

-- AA3: SoftTip appears after us -> adopt on ADDON_LOADED, hide own frame -------
do
	local T, M = loadMod()
	local own = T.crosshairFrame
	check(own ~= nil and M.IsCrosshairShared() == false,
		'AA3: own crosshair exists before SoftTip loads')
	local api = {
		acquired = {}, acquireCalls = {}, releaseCalls = {}, states = {},
		crosshair = { shown = true },
	}
	function api:AcquireCrosshair(key)
		self.acquireCalls[#self.acquireCalls + 1] = key
		self.acquired[key] = true
		return true
	end
	function api:ReleaseCrosshair(key)
		self.releaseCalls[#self.releaseCalls + 1] = key
		self.acquired[key] = nil
		return true
	end
	function api:SetCrosshairState(state)
		self.states[#self.states + 1] = state
		return true
	end
	function api:GetCrosshairAnchor() return 0, 675, 'CENTER', G.UIParent end
	G.CPSoftTip = api
	T.fireEvent('ADDON_LOADED', 'ConsolePort_SoftTip')
	check(M.IsCrosshairShared() == true,
		'AA3: late SoftTip switches the crosshair to shared')
	check(own._shown == false and own.textures[1]._shown == false,
		'AA3: the addon hides its own crosshair frame and texture')
	check(#api.acquireCalls == 1
		and api.acquireCalls[1] == 'ConsolePort_SmartExtraButton',
		'AA3: the late SoftTip is acquired with our owner key')
	T.fireEvent('ADDON_LOADED', 'ConsolePort_SoftTip')
	check(#api.acquireCalls == 1,
		'AA3: a second ADDON_LOADED does not acquire again')
	check(T.crosshairFrame == own,
		'AA3: no second crosshair frame is created after adopting')
end

-- AA4: shared mode xhair on/off releases and re-acquires the claim ------------
do
	local T, M = loadMod({ softTip = true })
	local api = T.softTip
	G.SlashCmdList.CPSMART('xhair off')
	check(M.GetDB().xhair == false, 'AA4: xhair off persists false')
	check(#api.releaseCalls == 1
		and api.releaseCalls[1] == 'ConsolePort_SmartExtraButton',
		'AA4: xhair off releases the shared crosshair claim')
	check(api.acquired.ConsolePort_SmartExtraButton == nil,
		'AA4: owner key removed after release')
	G.SlashCmdList.CPSMART('xhair on')
	check(M.GetDB().xhair == true, 'AA4: xhair on persists true')
	check(#api.acquireCalls == 2
		and api.acquireCalls[2] == 'ConsolePort_SmartExtraButton',
		'AA4: xhair on re-acquires the shared crosshair')
	check(M.SetCrosshairEnabled(false) == false
		and api.acquired.ConsolePort_SmartExtraButton == nil,
		'AA4: M.SetCrosshairEnabled(false) releases in shared mode')
	check(M.SetCrosshairEnabled(true) == true
		and api.acquired.ConsolePort_SmartExtraButton == true,
		'AA4: M.SetCrosshairEnabled(true) re-acquires in shared mode')
end

-- AA5: soft events in shared mode do not touch a local texture ---------------
do
	local T, M = loadMod({
		softTip = true,
		units = { softenemy = { exists = true, guid = true } },
		reactions = { softenemy = 2 },
	})
	check(T.crosshairFrame == nil, 'AA5: no local frame in shared mode')
	local before = #T.softTip.states
	T.fireEvent('PLAYER_SOFT_ENEMY_CHANGED')
	check(#T.softTip.states == before,
		'AA5: shared mode leaves crosshair recoloring to SoftTip')
	check(T.forbidden == 0, 'AA5: no forbidden APIs in shared mode')
end

-- AA6: a persisted xhair=false install does not acquire at load --------------
do
	local T, M = loadMod({ softTip = true, dbSeed = { mode = 'item', xhair = false } })
	check(M.GetDB().xhair == false, 'AA6: persisted xhair=false kept')
	check(#T.softTip.acquireCalls == 0,
		'AA6: shared mode does not acquire while xhair=false')
end


-- AB1: binding re-apply hook is installed for both binding APIs ---------------
do
	local T = loadMod()
	check(T.hooks.SetOverrideBindingClick ~= nil
		and #T.hooks.SetOverrideBindingClick == 1,
		'AB1: hooksecurefunc installed for SetOverrideBindingClick')
	check(T.hooks.SetOverrideBinding ~= nil and #T.hooks.SetOverrideBinding == 1,
		'AB1: hooksecurefunc installed for SetOverrideBinding')
	check(#T.bindings == 1 and T.bindings[1].key == 'PAD4',
		'AB1: initial single PAD4 override')
end

-- AB2: a foreign SetOverrideBindingClick schedules exactly one re-apply ---------
do
	local T = loadMod()
	local before = #T.bindings
	T.fireHook('SetOverrideBindingClick')
	check(#T.timers == 1, 'AB2: foreign binding change schedules one deferred re-apply')
	check(#T.bindings == before,
		'AB2: re-apply is deferred, not executed inside the hook')
	T.runTimers()
	check(#T.bindings == before + 1
		and T.bindings[#T.bindings].key == 'PAD4'
		and T.bindings[#T.bindings].button == 'CPEQButton',
		'AB2: deferred re-apply restores the PAD4 -> CPEQButton override')
	check(#T.timers == 0, 'AB2: no timer left behind')
end

-- AB3: recursion guard -- our own SetOverrideBindingClick does not loop ---------
do
	local T = loadMod({ hookOnSet = true })
	-- Load already set the binding once; the hook fires for it while the hook
	-- list is still empty, so only external calls can schedule.
	local before = #T.bindings
	T.fireHook('SetOverrideBindingClick')
	check(#T.timers == 1, 'AB3: one re-apply scheduled')
	T.runTimers()
	check(#T.bindings == before + 1,
		'AB3: re-apply adds exactly one binding despite the hook firing on it')
	check(#T.timers == 0,
		'AB3: our own SetOverrideBindingClick did not schedule another re-apply')
	check(T.timerRuns <= 2, 'AB3: bounded timer runs (no recursion)')
end

-- AB4: load/zone/regen events also re-apply the override ----------------------
do
	local T = loadMod()
	local before = #T.bindings
	T.fireEvent('PLAYER_ENTERING_WORLD')
	check(#T.timers == 1, 'AB4: PLAYER_ENTERING_WORLD schedules a re-apply')
	T.runTimers()
	check(#T.bindings == before + 1, 'AB4: entering world re-applied the override')
	T.fireEvent('ZONE_CHANGED')
	T.runTimers()
	check(#T.bindings == before + 2, 'AB4: ZONE_CHANGED re-applied the override')
	T.fireEvent('ADDON_LOADED', 'ConsolePort')
	T.runTimers()
	check(#T.bindings == before + 3,
		'AB4: ADDON_LOADED(ConsolePort) re-applied the override')
	T.fireEvent('PLAYER_REGEN_ENABLED')
	check(#T.bindings >= before + 3, 'AB4: regen path also re-applies')
end

-- AB5: in-combat foreign binding change is deferred via pending ---------------
do
	local T, M = loadMod()
	local before = #T.bindings
	T.combat = true
	T.fireHook('SetOverrideBindingClick')
	T.runTimers()
	check(#T.bindings == before, 'AB5: no binding write in combat')
	check(M.IsPending() == true, 'AB5: in-combat re-apply is marked pending')
end

-- AB6: bind modes pad4 / alt / off, with defaults and aliases -----------------
do
	local T, M = loadMod()
	local db = M.GetDB()
	check(db.bindMode == 'pad4' and db.bind == true,
		'AB6: default bind mode is pad4')
	check(M.GetBindingKey() == 'PAD4', 'AB6: default key is PAD4')
	T.runTimers()
	G.SlashCmdList.CPSMART('bind alt')
	check(db.bindMode == 'alt' and db.bind == true,
		'AB6: /cpsmart bind alt persists alt mode')
	check(T.bindings[#T.bindings].key == 'ALT-PAD4',
		'AB6: alt mode binds ALT-PAD4')
	G.SlashCmdList.CPSMART('status')
	check((T.prints[#T.prints] or ''):find('binding=ALT-PAD4', 1, true) ~= nil,
		'AB6: status reports binding=ALT-PAD4')
	G.SlashCmdList.CPSMART('bind off')
	check(db.bindMode == 'off' and db.bind == false,
		'AB6: bind off persists off mode')
	local afterOff = #T.bindings
	T.fireHook('SetOverrideBindingClick')
	T.runTimers()
	check(#T.bindings == afterOff,
		'AB6: off mode never re-adds an override')
	G.SlashCmdList.CPSMART('bind on')
	check(db.bindMode == 'pad4' and db.bind == true,
		'AB6: legacy bind on maps to pad4')
	check(T.bindings[#T.bindings].key == 'PAD4',
		'AB6: bind on restores PAD4')
	G.SlashCmdList.CPSMART('bind pad4')
	check(db.bindMode == 'pad4', 'AB6: explicit bind pad4 accepted')
end

-- AB7: /cpsmart bind prints the read-only diagnostic ---------------------------
do
	local T, M = loadMod()
	G.SlashCmdList.CPSMART('bind')
	local s = T.prints[#T.prints] or ''
	check(s:find('CPEQ bind:', 1, true) ~= nil or
		((T.prints[#T.prints - 1] or ''):find('CPEQ bind:', 1, true) ~= nil),
		'AB7: /cpsmart bind prints the binding diagnostic')
	local all = table.concat(T.prints, '\n')
	check(all:find('mode=pad4', 1, true) ~= nil, 'AB7: diag shows mode')
	check(all:find('key=PAD4', 1, true) ~= nil, 'AB7: diag shows key')
	check(all:find('action=CLICK CPEQButton', 1, true) ~= nil,
		'AB7: diag shows GetBindingAction result')
	check(all:find('match=yes', 1, true) ~= nil, 'AB7: diag matches our button')
	check(all:find('button=CPEQButton', 1, true) ~= nil, 'AB7: diag shows button name')
	check(all:find('shown=true', 1, true) ~= nil, 'AB7: diag shows the shown state')
	check(all:find('enabled=true', 1, true) ~= nil, 'AB7: diag shows the enabled state')
	check(all:find('type=macro', 1, true) ~= nil, 'AB7: diag shows the macro type attribute')
	check(all:find('step=', 1, true) ~= nil, 'AB7: diag shows the step attribute')
	check(all:find('macrotext=', 1, true) ~= nil, 'AB7: diag shows the macrotext head')
	check(all:find('reapplies=', 1, true) ~= nil, 'AB7: diag shows the re-apply count')
	check(all:find('lastReapply=', 1, true) ~= nil, 'AB7: diag shows the last re-apply time')
	check(all:find('crosshair=own', 1, true) ~= nil,
		'AB7: diag shows the crosshair sharing state')
	check(all:find('hint=', 1, true) ~= nil, 'AB7: diag prints a verdict hint')
	check(M.BindingDiag ~= nil and M.BindingDiag():find('match=', 1, true) ~= nil,
		'AB7: M.BindingDiag returns the same report')
end

-- AB8: overwritten binding is reported as match=no with a hint ----------------
do
	local T = loadMod({ bindingAction = 'CLICK ConsolePortGamepadBar1Slot4' })
	local s = T.M.BindingDiag()
	check(s:find('match=no', 1, true) ~= nil,
		'AB8: a foreign PAD4 target reports match=no')
	check(s:find('another addon overwrote PAD4', 1, true) ~= nil,
		'AB8: diag hint explains an overwritten binding')
end

-- AB9: missing binding APIs degrade to "unknown", never error -----------------
do
	local T = loadMod()
	G.GetBindingAction = nil
	G.GetBindingKey = nil
	local ok, s = pcall(T.M.BindingDiag)
	check(ok and type(s) == 'string' and s:find('action=none', 1, true) ~= nil,
		'AB9: missing GetBindingAction degrades to action=none')
end


-- AC: press-1 castmode soft (default) / aim --------------------------------
do
	local T, M = loadMod({ eqbItem = 'item:12345' })
	local db = M.GetDB()
	check(db.castmode == 'soft', 'AC: default castmode is soft')
	check(M.Version == '0.6.4', 'AC: version is 0.6.4')
	check(M.GetCastMode() == 'soft' and type(M.SetCastMode) == 'function',
		'AC: cast mode handles exposed')

	-- item mode, soft: exact four-line order with the manual target first.
	check(T.button.attrs.macroItem1 == EXTRA_AUTO .. useSoft('item:12345'),
		'AC: soft item macro1 uses target/softenemy/softinteract/bare order')
	local m1 = T.button.attrs.macroItem1
	local iTarget = m1:find('/use [@target,harm,exists,nodead] item:12345', 1, true)
	local iSoft = m1:find('/use [@softenemy,exists,harm,nodead] item:12345', 1, true)
	local iInteract = m1:find('/use [@softinteract,exists] item:12345', 1, true)
	check(iTarget and iSoft and iInteract and iTarget < iSoft and iSoft < iInteract,
		'AC: soft order target < softenemy < softinteract')
	check(m1:sub(-#'/use item:12345') == '/use item:12345',
		'AC: soft item macro1 ends with the bare /use fallback')
	for _, verb in ipairs({ '/target', '/cleartarget', '/targetenemy', '/startattack' }) do
		check(m1:find(verb, 1, true) == nil, 'AC: soft macro1 never emits ' .. verb)
	end
	check(T.button.attrs.macroItem2 == '/stopspelltarget\n/use [@cursor] item:12345',
		'AC: soft mode press 2 still confirms at the crosshair')

	-- spell mode, soft
	G.SlashCmdList.CPSMART('spell 12345')
	check(T.button.attrs.macroSpell1 == EXTRA_AUTO .. castSoft('Fake AoE Spell'),
		'AC: soft spell macro1 uses the same condition order')
	check(T.button.attrs.macroSpell1:find(
			'/cast [@softenemy,exists,harm,nodead] Fake AoE Spell', 1, true) ~= nil
		and T.button.attrs.macroSpell1:find(
			'/cast [@softinteract,exists] Fake AoE Spell', 1, true) ~= nil,
		'AC: soft spell macro1 carries softenemy + softinteract')
	check(T.button.attrs.macroSpell1:find(
			'/cast [@target,harm,exists,nodead] Fake AoE Spell', 1, true) ~= nil,
		'AC: manual hostile target line is first for spells')
	check(T.button.attrs.macroSpell1:sub(-#'/cast Fake AoE Spell') == '/cast Fake AoE Spell',
		'AC: soft spell falls back to a bare cast (game aiming mode)')
	check(T.button.attrs.macroSpell2 == '/stopspelltarget\n/cast [@cursor] Fake AoE Spell',
		'AC: soft mode press 2 = [@cursor]')

	-- status fields
	G.SlashCmdList.CPSMART('status')
	local s = T.prints[#T.prints] or ''
	check(s:find('castmode=soft', 1, true) ~= nil, 'AC: status prints castmode=soft')
	check(s:find('target exists=', 1, true) ~= nil
		and s:find('target hostile=', 1, true) ~= nil,
		'AC: status prints target exists/hostile')
	check(s:find('softenemy exists=', 1, true) ~= nil,
		'AC: status prints softenemy exists')
	check(s:find('macro1=/click [extrabar] ExtraActionButton1', 1, true) ~= nil,
		'AC: status prints the first macro1 line')

	-- aim mode: single-line press 1, persisted in our own CPEQDB.
	G.SlashCmdList.CPSMART('castmode aim')
	check(db.castmode == 'aim', 'AC: castmode aim persists in CPEQDB')
	check((T.prints[#T.prints] or ''):find('castmode -> aim', 1, true) ~= nil,
		'AC: slash prints the new cast mode')
	check(T.button.attrs.macroSpell1 == EXTRA_AUTO .. '/cast Fake AoE Spell',
		'AC: aim spell macro1 is the single targeting-start line')
	check(T.button.attrs.macroSpell1:find('@', 1, true) == nil,
		'AC: aim macro1 has no unit/soft condition')
	check(T.button.attrs.macroSpell2 == '/stopspelltarget\n/cast [@cursor] Fake AoE Spell',
		'AC: aim press 2 is still [@cursor]')
	G.SlashCmdList.CPSMART('item')
	check(T.button.attrs.macroItem1 == EXTRA_AUTO .. '/use item:12345',
		'AC: aim item macro1 is the single /use line')
	check(T.button.attrs.macroItem2 == '/stopspelltarget\n/use [@cursor] item:12345',
		'AC: aim item press 2 is still [@cursor]')
	G.SlashCmdList.CPSMART('status')
	check((T.prints[#T.prints] or ''):find('castmode=aim', 1, true) ~= nil,
		'AC: status reports castmode=aim')
	G.SlashCmdList.CPSMART('castmode bogus')
	check(db.castmode == 'aim', 'AC: invalid castmode value ignored')

	-- persisted cast mode is honoured at load
	local T2, M2 = loadMod({ dbSeed = { mode = 'spell', castmode = 'aim',
		spell = { id = 12345, name = 'Fake AoE Spell' } } })
	check(M2.GetDB().castmode == 'aim', 'AC: persisted aim restored')
	check(T2.button.attrs.macroSpell1 == EXTRA_AUTO .. '/cast Fake AoE Spell',
		'AC: persisted aim stamps the single line at load')

	-- an invalid persisted value normalizes to soft
	local T3, M3 = loadMod({ dbSeed = { mode = 'item', castmode = 'bogus' },
		eqbItem = 'item:12345' })
	check(M3.GetDB().castmode == 'soft', 'AC: invalid persisted castmode -> soft')
	check(T3.button.attrs.macroItem1 == EXTRA_AUTO .. useSoft('item:12345'),
		'AC: normalized soft stamps the four-line item macro')

	-- in-combat change defers secure writes
	T3.combat = true
	check(M3.SetCastMode('aim') == 'aim' and M3.IsPending(),
		'AC: in-combat castmode change persists + sets pending')
	check(T3.button.attrs.macroItem1 == EXTRA_AUTO .. useSoft('item:12345'),
		'AC: in-combat change does not write secure attributes')
	T3.combat = false
	T3.fireEvent('PLAYER_REGEN_ENABLED')
	check(T3.button.attrs.macroItem1 == EXTRA_AUTO .. '/use item:12345',
		'AC: regen re-stamps the deferred aim macro')
end

-- AD: status reports the live target / soft-target probes -------------------
do
	local T, M = loadMod({
		eqbItem = 'item:1',
		units = { target = { exists = true, hostile = true },
			softenemy = { exists = true } },
	})
	check(M.GetDB().castmode == 'soft', 'AD: fresh load defaults to soft')
	G.SlashCmdList.CPSMART('status')
	local s = T.prints[#T.prints] or ''
	check(s:find('target exists=yes', 1, true) ~= nil,
		'AD: status reports target exists=yes')
	check(s:find('target hostile=yes', 1, true) ~= nil,
		'AD: status reports target hostile=yes')
	check(s:find('softenemy exists=yes', 1, true) ~= nil,
		'AD: status reports softenemy exists=yes')
end


-- AE: CPEQDB.diag snapshot fields (read-only) --------------------------------
do
	local opts = { eqbItem = 'item:12345', units = {
		target = { exists = true, hostile = true },
		softenemy = { exists = true },
		softinteract = { exists = true },
		mouseover = { exists = true },
	} }
	local T, M = loadMod(opts)
	local d = M.GetDB().diag
	check(type(d) == 'table', 'AE: CPEQDB.diag exists after load')
	check(d.version == '0.6.4', 'AE: diag.version is the addon version')
	check(d.loadedVersion == '0.6.4', 'AE: diag.loadedVersion is the loaded addon version')
	check(d.loadedAt == 100, 'AE: diag.loadedAt is the load-time stamp')
	check(d.savedAt == d.at, 'AE: diag.savedAt matches the last write time')
	check(type(d.at) == 'number', 'AE: diag.at is a number')
	check(d.castmode == 'soft', 'AE: diag.castmode=soft')
	check(d.mode == 'item', 'AE: diag.mode=item')
	check(d.anchor == 'cursor' and d.anchorSource == 'default',
		'AE: diag.anchor=cursor anchorSource=default on a fresh save')
	check(d.step == 1, 'AE: diag.step=1')
	check(d.macro1 == T.button.attrs.macroItem1
		and d.macro1 == EXTRA_AUTO .. useSoft('item:12345'),
		'AE: diag.macro1 is the full press-1 item macro')
	check(d.macro2 == T.button.attrs.macroItem2
		and d.macro2 == '/stopspelltarget\n/use [@cursor] item:12345',
		'AE: diag.macro2 is the full press-2 item macro')
	check(d.item == 'item:12345', 'AE: diag.item records the resolved item')
	check(d.spell == nil, 'AE: diag.spell is empty in item mode')
	check(d.bindingAction == 'CLICK CPEQButton', 'AE: diag.bindingAction reads PAD4')
	check(d.bindingMatch == true, 'AE: diag.bindingMatch=true for our button')
	check(d.bindingKeyAlt == 'CLICK CPEQButton',
		'AE: diag.bindingKeyAlt reads ALT-PAD4')
	check(d.target == true and d.targetHostile == true,
		'AE: diag.target/targetHostile read UnitExists/UnitCanAttack')
	check(d.softenemy == true and d.softinteract == true and d.mouseover == true,
		'AE: diag reads soft targets and mouseover')
	check(d.crosshairOwner == 'own' and d.softTipFound == false,
		'AE: diag.crosshairOwner=own, softTipFound=false without SoftTip')
	check(d.reapplies == 0 and d.lastReapply == 0,
		'AE: diag binding counters start at 0')
	check(type(d.errors) == 'table' and #d.errors == 0,
		'AE: diag.errors starts empty')
end

-- AF: snapshot refresh points (events, macro rewrite, 30 s polling) ----------
do
	local opts = { eqbItem = 'item:12345' }
	local T, M = loadMod(opts)
	local db = M.GetDB()
	local d = db.diag
	check(d.target == false, 'AF: initial target is absent')

	-- PLAYER_ENTERING_WORLD
	opts.units = { target = { exists = true, hostile = true } }
	T.fireEvent('PLAYER_ENTERING_WORLD')
	check(d.target == true and d.targetHostile == true,
		'AF: PLAYER_ENTERING_WORLD refreshes the snapshot')

	-- PLAYER_TARGET_CHANGED: clear it, event must re-read
	opts.units = {}
	T.fireEvent('PLAYER_TARGET_CHANGED')
	check(d.target == false, 'AF: PLAYER_TARGET_CHANGED refreshes the snapshot')

	-- PLAYER_SOFT_ENEMY_CHANGED / PLAYER_SOFT_INTERACT_CHANGED
	opts.units = { softenemy = { exists = true } }
	T.fireEvent('PLAYER_SOFT_ENEMY_CHANGED')
	check(d.softenemy == true, 'AF: PLAYER_SOFT_ENEMY_CHANGED refreshes')
	opts.units = { softinteract = { exists = true } }
	T.fireEvent('PLAYER_SOFT_INTERACT_CHANGED')
	check(d.softinteract == true, 'AF: PLAYER_SOFT_INTERACT_CHANGED refreshes')

	-- PLAYER_REGEN_ENABLED
	opts.units = { mouseover = { exists = true } }
	T.fireEvent('PLAYER_REGEN_ENABLED')
	check(d.mouseover == true, 'AF: PLAYER_REGEN_ENABLED refreshes')

	-- macro rewrite: switching to spell mode restamps and refreshes
	G.SlashCmdList.CPSMART('spell 12345')
	check(d.mode == 'spell' and d.macro1 == T.button.attrs.macroSpell1
		and d.spell == 'Fake AoE Spell',
		'AF: the spell macro rewrite refreshes diag.macro1/mode/spell')

	-- 30 s polling: under 30 s no change, crossing 30 s refreshes
	T.now = 500
	T.scripts.OnUpdate(nil, 10)
	opts.units = { target = { exists = true, hostile = true } }
	check(d.target == false, 'AF: OnUpdate under 30 s does not refresh')
	T.scripts.OnUpdate(nil, 25)
	check(d.target == true, 'AF: 30 s polling refreshes the snapshot')
	check(d.at == 500, 'AF: polled snapshot carries the new timestamp')
end

-- AG: error capture (last 5) and read-only behaviour -------------------------
do
	local T, M = loadMod({ eqbItem = 'item:12345' })
	local db = M.GetDB()
	local before = {
		cvars = T.setCVar, bindings = #T.bindings,
		macro1 = T.button.attrs.macroItem1, step = T.button.attrs.step,
	}
	G.GetBindingAction = function() error('bind boom') end
	for i = 1, 7 do M.RefreshDiag() end
	local errs = db.diag.errors
	check(type(errs) == 'table' and #errs == 5,
		'AG: errors are capped at the last 5 entries')
	local last = errs[#errs]
	check(type(last) == 'table' and type(last.at) == 'number'
		and type(last.msg) == 'string' and last.msg:find('bind boom', 1, true) ~= nil,
		'AG: an error entry carries {at, msg} from the pcall failure')
	check(db.diag.bindingAction == nil, 'AG: a failed read leaves bindingAction empty')
	-- a throwing unit probe is captured by the event path without escaping
	G.UnitExists = function() error('unit boom') end
	local ok = pcall(T.fireEvent, 'PLAYER_TARGET_CHANGED')
	check(ok, 'AG: event dispatch is pcall-guarded (error did not escape)')
	check(#db.diag.errors == 5 and db.diag.errors[5].msg:find('unit boom', 1, true) ~= nil,
		'AG: the event-path failure is recorded in diag.errors')
	check(T.setCVar == before.cvars and #T.bindings == before.bindings
		and T.button.attrs.macroItem1 == before.macro1
		and T.button.attrs.step == before.step,
		'AG: a snapshot never changes CVars, bindings or macros')
end

-- AH: /cpsmart dump prints a <=10 line summary -------------------------------
do
	local T, M = loadMod({ eqbItem = 'item:12345' })
	G.SlashCmdList.CPSMART('dump')
	local out = T.prints[#T.prints] or ''
	local lines = 1
	for _ in out:gmatch('\n') do lines = lines + 1 end
	check(out:find('CPEQ dump:', 1, true) == 1, 'AH: dump prints a CPEQ dump header')
	check(lines <= 10, 'AH: dump stays within 10 lines (got ' .. lines .. ')')
	check(out:find('macro1=', 1, true) ~= nil and out:find('bind PAD4=', 1, true) ~= nil,
		'AH: dump includes macro and binding fields')
end

-- AI: dump without a snapshot degrades cleanly -------------------------------
do
	local T, M = loadMod()
	M.GetDB().diag = nil
	G.SlashCmdList.CPSMART('dump')
	check((T.prints[#T.prints] or ''):find('no diag snapshot', 1, true) ~= nil,
		'AI: dump reports a missing snapshot instead of erroring')
end


-- AJ: hover snapshot fields (frame, foci, parent chain, tooltip) -------------
do
	local function fr(name, kind, up)
		local f = { name = name, kind = kind, up = up }
		function f:GetName() return self.name end
		function f:GetObjectType() return self.kind end
		function f:GetParent() return self.up end
		return f
	end
	local top = fr('DungeonSupportParent', 'Frame')
	local mid = fr(nil, 'Button', top)
	local focus = fr('DungeonSupportButton', 'Button', mid)
	local hover = {
		focus = focus,
		foci = { focus, mid, top, fr(nil, nil), fr('Fourth', 'Frame'),
			fr('Fifth', 'Frame') },
		tooltipText = 'Dungeon support',
	}
	local T, M = loadMod({ eqbItem = 'item:12345', hover = hover })
	local d = M.GetDB().diag
	check(d.hoverFrame == 'DungeonSupportButton',
		'AJ: hoverFrame records the focused frame name')
	check(d.hoverFoci == 'DungeonSupportButton,unnamed:Button,'
		.. 'DungeonSupportParent,unnamed:Frame,Fourth',
		'AJ: hoverFoci joins the top 5 names/types')
	check(d.hoverParentChain == 'DungeonSupportButton(Button)>'
		.. 'unnamed:Button(Button)>DungeonSupportParent(Frame)',
		'AJ: hoverParentChain joins the frame and three parent steps')
	check(d.hoverTooltip == 'Dungeon support',
		'AJ: hoverTooltip reads GameTooltipTextLeft1 when shown')

	-- Only changed fields are written: count assignments through a proxy.
	local store = {}
	local writes, changes = 0, 0
	local proxy = setmetatable({}, {
		__index = function(_, k) return store[k] end,
		__newindex = function(_, k, v)
			writes = writes + 1
			store[k] = v
		end,
	})
	store.errors = {}
	M.GetDB().diag = proxy
	M.RefreshHoverDiag()
	check(writes == 4, 'AJ: first hover refresh stores all four keys')
	changes = writes
	M.RefreshHoverDiag()
	check(writes == changes, 'AJ: an unchanged hover refresh writes nothing')
	hover.focus = fr('OtherButton', 'Button', top)
	M.RefreshHoverDiag()
	check(writes > changes and store.hoverFrame == 'OtherButton',
		'AJ: a changed hover frame is re-stored')
end

-- AK: hover snapshot tolerates secrets, missing APIs and failures ------------
do
	local name = 'SecretFrameName'
	local function fr()
		local f = { kind = 'Button' }
		function f:GetName() return name end
		function f:GetObjectType() return self.kind end
		function f:GetParent() return nil end
		return f
	end
	local T, M = loadMod({ eqbItem = 'item:12345', hover = {
		focus = fr(), tooltipText = 'SecretTip',
	}, isSecret = function(v) return v == name or v == 'SecretTip' end })
	local d = M.GetDB().diag
	check(d.hoverFrame == 'unnamed:Button',
		'AK: a secret frame name falls back to unnamed:<type>')
	check(d.hoverTooltip == false, 'AK: a secret tooltip text is dropped to false')
	check(d.hoverFoci == false, 'AK: hoverFoci is false without GetMouseFoci')

	local T2, M2 = loadMod({ eqbItem = 'item:12345' })
	local d2 = M2.GetDB().diag
	check(d2.hoverFrame == false and d2.hoverFoci == false
		and d2.hoverParentChain == false and d2.hoverTooltip == false,
		'AK: no mouse APIs leaves the four hover keys present as false')

	local T3, M3 = loadMod({ eqbItem = 'item:12345', hover = { throwFocus = true } })
	local ok = pcall(M3.RefreshHoverDiag)
	check(ok and M3.GetDB().diag.hoverFrame == false,
		'AK: a throwing GetMouseFocus is pcall guarded')
end

-- AL: hover refresh keeps the existing diag fields and adds a dump line ------
do
	local function fr()
		local f = { kind = 'Button' }
		function f:GetName() return 'SupportButton' end
		function f:GetObjectType() return self.kind end
		function f:GetParent() return nil end
		return f
	end
	local T, M = loadMod({ eqbItem = 'item:12345', hover = { focus = fr() } })
	local d = M.GetDB().diag
	local macro1, at, version = d.macro1, d.at, d.version
	M.RefreshHoverDiag()
	check(d.macro1 == macro1 and d.at == at and d.version == version,
		'AL: a hover refresh leaves the existing diag fields intact')
	M.RefreshDiag()
	check(d.hoverFrame == 'SupportButton',
		'AL: a full diag refresh keeps the hover fields')
	G.SlashCmdList.CPSMART('dump')
	local out = T.prints[#T.prints] or ''
	check(out:find('CPEQ dump: hover=SupportButton', 1, true) ~= nil,
		'AL: dump includes a hover= line')
end

-- AM: 0.25 s hover poll refreshes without waiting for the 30 s diag poll ----
do
	local function fr(n)
		local f = { kind = 'Button', n = n }
		function f:GetName() return self.n end
		function f:GetObjectType() return self.kind end
		function f:GetParent() return nil end
		return f
	end
	local hover = { focus = fr('FirstHover') }
	local T, M = loadMod({ eqbItem = 'item:12345', hover = hover })
	local d = M.GetDB().diag
	check(d.hoverFrame == 'FirstHover', 'AM: initial hover snapshot is recorded')
	hover.focus = fr('SecondHover')
	T.scripts.OnUpdate(nil, 0.1)
	check(d.hoverFrame == 'FirstHover', 'AM: under 0.25 s the hover snapshot is not refreshed')
	T.scripts.OnUpdate(nil, 0.2)
	check(d.hoverFrame == 'SecondHover', 'AM: crossing 0.25 s refreshes the hover snapshot')
end

-- AN: forced load snapshots (ADDON_LOADED / PLAYER_LOGIN / first PEW) --------
do
	local function fr(n)
		local f = { kind = 'Button', n = n }
		function f:GetName() return self.n end
		function f:GetObjectType() return self.kind end
		function f:GetParent() return nil end
		return f
	end
	local T, M = loadMod({ eqbItem = 'item:12345', hover = { focus = fr('ForcedHover') } })
	local db = M.GetDB()
	local d = db.diag
	check(d.loadedVersion == '0.6.4' and d.loadedAt == 100 and d.savedAt == 100,
		'AN: the initial write stores loadedVersion/loadedAt/savedAt')

	-- Count only hover-key writes through a proxy; equality checks still read.
	local store = {}
	for k, v in pairs(d) do store[k] = v end
	local hoverWrites = 0
	db.diag = setmetatable({}, {
		__index = function(_, k) return store[k] end,
		__newindex = function(_, k, v)
			if type(k) == 'string' and k:sub(1, 5) == 'hover' then
				hoverWrites = hoverWrites + 1
			end
			store[k] = v
		end,
	})
	d = db.diag

	-- Own ADDON_LOADED is forced: all four hover keys are written again and
	-- savedAt moves, while loadedAt keeps the session start.
	T.now = 200
	T.fireEvent('ADDON_LOADED', 'ConsolePort_SmartExtraButton')
	check(d.savedAt == 200 and d.at == 200,
		'AN: own ADDON_LOADED forces a snapshot with a new savedAt')
	check(d.loadedVersion == '0.6.4' and d.loadedAt == 100,
		'AN: loadedAt stays at the session load time')
	check(hoverWrites == 4, 'AN: own ADDON_LOADED forces all four hover keys')

	-- Another addon's ADDON_LOADED must not force anything.
	hoverWrites = 0
	T.now = 250
	T.fireEvent('ADDON_LOADED', 'SomeOtherAddon')
	check(d.savedAt == 200, 'AN: a foreign ADDON_LOADED does not force a snapshot')
	check(hoverWrites == 0, 'AN: a foreign ADDON_LOADED leaves hover alone')

	hoverWrites = 0
	T.now = 300
	T.fireEvent('PLAYER_LOGIN')
	check(d.savedAt == 300 and hoverWrites == 4,
		'AN: PLAYER_LOGIN forces the full snapshot')

	hoverWrites = 0
	T.now = 400
	T.fireEvent('PLAYER_ENTERING_WORLD')
	check(d.savedAt == 400 and hoverWrites == 4,
		'AN: the first PLAYER_ENTERING_WORLD forces the full snapshot')

	hoverWrites = 0
	T.now = 500
	T.fireEvent('PLAYER_ENTERING_WORLD')
	check(d.savedAt == 500 and hoverWrites == 0,
		'AN: a later PLAYER_ENTERING_WORLD does not force hover writes')

	-- Forced writes never clear the error list.
	d.errors[#d.errors + 1] = { at = 1, msg = 'keep me' }
	T.now = 600
	T.fireEvent('PLAYER_LOGIN')
	check(#d.errors == 1 and d.errors[1].msg == 'keep me',
		'AN: forced writes preserve diag.errors')
	check(d.savedAt == 600, 'AN: the forced write refreshes savedAt')
end

local totalForbidden = 0
for _, T in ipairs(ALL) do totalForbidden = totalForbidden + T.forbidden end
check(totalForbidden == 0, 'Z: forbidden APIs called 0 times (all scenarios)')

realPrint(('RESULT passed=%d failed=%d scenarios=%d'):format(passed, failed, #ALL))
if failed > 0 then os.exit(1) end
