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
-- 0.13.0 structural split: the Smart module is split across files loaded
-- in toc order (Core, Candidates, Actions, Presentation, Crosshair).
-- FishAssist.lua is NOT loaded here (its own suite + merged-load cover it).
local MODULE_FILES = { 'Core.lua', 'Candidates.lua', 'Actions.lua', 'Presentation.lua', 'Crosshair.lua' }
local FILETEXTS = {}
local sourceParts = {}
for _, fname in ipairs(MODULE_FILES) do
	local fh = io.open(root .. '/' .. fname, 'r')
	if not fh then error('cannot open module source: ' .. fname) end
	FILETEXTS[fname] = fh:read('*a')
	fh:close()
	sourceParts[#sourceParts + 1] = '-- ===FILE:' .. fname .. '===\n' .. FILETEXTS[fname]
end
local SOURCE = table.concat(sourceParts, '\n')
local ADDON_FILE = root .. '/Core.lua'

local loadchunk = load or loadstring
-- 0.11.2: icon slot frames created for a scenario are dropped again on the
-- next loadMod so Retail slot sources cannot leak between scenarios.
local createdIconFrames = {}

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
	'ClearOverrideBindings', 'SetBinding', 'SetBindingClick', 'SaveBindings',
	'GetCurrentBindingSet', 'SetCVar', 'GetCVar', 'ConsolePort', 'ConsolePortLayers', 'CPAPI',
	'C_AddOns', 'IsAddOnLoaded',
	'C_Spell', 'GetSpellInfo', 'print', 'self',
	'SlashCmdList', 'SLASH_CPEQ1', 'SLASH_CPSMART1', 'SLASH_CPSMART2',
	'hooksecurefunc', 'C_Timer', 'GetBindingAction', 'GetBindingKey', 'GetTime',
	-- 0.11.0 secure state driver (ExtraQuestButton pattern).
	'RegisterStateDriver', 'UnregisterStateDriver',
	'C_QuestLog', 'C_Map', 'C_Container', 'GetNumQuestLogEntries', 'GetQuestLogSpecialItemInfo',
	-- 0.10.0 auto-candidate read-only host APIs.
	'C_ZoneAbility', 'C_ActionBar',
	'issecretvalue', 'canaccessvalue', 'ConsolePortSettings', 'INTERFACE_LABEL',
	-- 0.11.1 event registration guard (C_EventUtils.IsEventValid).
	'C_EventUtils',
	'GetCursorPosition', 'ConsolePort_CombatModeCrosshairFrame',
	'ConsolePortForeverModCrosshairFrame',
	'CPEQCrosshairFrame', 'CPEQIconOverlay',
	-- Shared crosshair host (_G.CPSoftTip from ConsolePort_SoftTip).
	'CPSoftTip', 'CPSoftTipFrame', 'CPSoftTipTooltip', 'ConsolePortExtraSmartNS',
	-- Crosshair (merged child addon) host globals.
	'UnitExists', 'UnitGUID', 'UnitReaction', 'UnitIsGameObject', 'GetScreenHeight',
	'UnitCanAttack', 'UnitIsEnemy',
	-- Icon overlay host globals.
	'GameTooltip', 'GameTooltipTextLeft1', 'GetMouseFocus', 'GetMouseFoci',
	'ExtraActionBarFrame', 'ExtraActionButton1', 'HasExtraActionBar', 'GetItemIcon', 'GetItemIconByID',
	'GetSpellTexture', 'C_Item',
	'ConsolePortGamepadBar1Slot4', 'ConsolePortGamepadBar2Slot4',
	-- 0.11.2 Retail slot sources + deferred UPDATE_BINDINGS.
	'GetActionInfo', 'RunNextFrame',
	-- Global macro APIs (0.9.1 create-only feature).
	'GetMacroIndexByName', 'CreateMacro', 'GetMacroInfo', 'GetMacroInfoByName',
	'EditMacro', 'DeleteMacro', 'PickupMacro',
}

-- 0.9.4: NO '/click' prefix is baked into macro1 any more (WoW 11.0.2 blocks
-- macro-to-button /click chaining). The extra action is a protected type=action
-- on CPEQButton, so the item/spell body is the whole macro when one is resolved.
local EXTRA_AUTO = ''
local EXTRA_ON = ''
local EXTRA_ACTION_DEFAULT_ID = 217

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
	-- 0.13.14: the client creates SlashCmdList before addons load; a global
	-- reassignment from addon code would taint it and block /tm in macros.
	-- Provide the table and remember its identity for the taint-guard check.
	G.SlashCmdList = {}
	-- 0.11.1: the registration guard consults C_EventUtils.IsEventValid.
	if opts.invalidEvents then
		G.C_EventUtils = {
			IsEventValid = function(e) return opts.invalidEvents[e] ~= true end,
		}
	end
	-- opts.legacyDB / opts.dbSeed are NOT installed here: they stand for the
	-- SavedVariables files, which the client loads AFTER this addon's file
	-- scope ran. See the loader step at the end of loadMod.

	local T = {
		combat = opts.combat or false,
		createFrame = 0, frames = {}, createdList = {}, events = {}, scripts = {},
		wrappedList = {}, wrapped = nil,
		bindings = {}, clearBindings = 0, bindingOps = 0,
		setBindings = {}, bindingClicks = {}, saveBindings = 0,
		stateDrivers = {}, stateUnregister = {},
		setCVar = 0, setCVarCalls = {}, setCVarLog = {}, cvarReads = {},
		-- 0.11.3 (P7): per-scenario CVar values; GetCVar reads these first, so
		-- a test can play "ConsolePort changed it behind our back".
		cvarValues = {},
		forbidden = 0, prints = {}, questCalls = {}, tooltip = {},
		candidateCalls = {}, -- 0.10.0 read-only source probes
		crosshairFrame = nil, iconOverlay = nil, tooltipCreations = 0,
		hooks = {}, timers = {}, now = 100,
		macroCreates = 0, macroCreateCalls = {}, macroStore = {},
		macroInfoReads = 0, macroEdits = 0, macroEditCalls = {}, macroDeletes = 0,
	}
	ALL[#ALL + 1] = T
	T.slashList = G.SlashCmdList
	-- ExtraQuestButton load state; fake global present unless noEqb is set.
	if opts.eqbLoaded ~= nil then
		T.eqbLoaded = opts.eqbLoaded
	else
		T.eqbLoaded = not opts.noEqb
	end

	-- Binding write APIs are FORBIDDEN since 0.9.0. Defining them as traps
	-- proves the addon never writes bindings: any call bumps T.forbidden.
	G.SetBinding = function() T.forbidden = T.forbidden + 1 end
	G.SetBindingClick = function() T.forbidden = T.forbidden + 1 end
	G.GetCurrentBindingSet = function() T.forbidden = T.forbidden + 1 end
	G.SaveBindings = function() T.forbidden = T.forbidden + 1 end
	G.ClearOverrideBindings = function() T.forbidden = T.forbidden + 1 end
	G.SetOverrideBindingClick = function() T.forbidden = T.forbidden + 1 end
	-- Forbidden ConsolePort/CPAPI write traps: the addon must never call these.
	G.SetOverrideBinding = function() T.forbidden = T.forbidden + 1 end
	G.CPAPI = {
		SetBinding = function() T.forbidden = T.forbidden + 1 end,
		GetData = function() T.forbidden = T.forbidden + 1 end,
		-- Read-only constant; only exercised by the 0.9.4 id-resolution tests.
		ExtraActionButtonID = opts.cpExtraActionId,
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
	-- 0.11.22: opt-in mock ConsolePort native-settings registry (FishAssist
	-- pilot mock shape): AddVariables captures the payload + defaults, the
	-- db callable reads saved-or-default and writes dispatch the
	-- RegisterSafeCallback handlers with (owner, value). Without opts.cp
	-- the traps above stay in force and the addon must never register.
	if opts.cp then
		G.INTERFACE_LABEL = 'Interface'
		T.cpStore = opts.cpStoreShared or {}
		if opts.cpSaved then
			for k, v in pairs(opts.cpSaved) do T.cpStore[k] = v end
		end
		T.cpDefaults, T.cpCallbacks, T.cpWrites = {}, {}, {}
		local DataMock = {
			Bool = function(v)
				return { ctor = 'Bool', val = v, Get = function(self) return self.val end }
			end,
			String = function(v)
				return { ctor = 'String', val = v, Get = function(self) return self.val end }
			end,
			Select = function(v, ...)
				local o = { ... }
				return { ctor = 'Select', val = v, options = o,
					Get = function(self) return self.val end }
			end,
			Map = function(v, opts)
				return { ctor = 'Map', val = v, options = opts,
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
		cpdb.RegisterCallback = cpdb.RegisterSafeCallback
		G.ConsolePort = {
			Settings = { GamePadCursorCentering = '1', mouseAlwaysCentered = true },
			AddVariables = function(self, vars)
				T.cpVars = vars
				for k, entry in pairs(vars) do T.cpDefaults[k] = entry[1]:Get() end
			end,
			GetData = function(self) return cpdb end,
			GetCurrentBindings = function() return opts.cpBindings end,
		}
		G.ConsolePortSettings = T.cpStore
		if not opts.cpNoAPI then
			G.CPAPI = {
				LinkEnv = function(name, env)
					env = env or {}
					env.db = cpdb
					return DefineMock, DataMock, env, cpdb, name, nil
				end,
				ExtraActionButtonID = opts.cpExtraActionId,
			}
		else
			G.CPAPI = { ExtraActionButtonID = opts.cpExtraActionId }
		end
		T.cpdb = cpdb
		T.cpWrite = function(key, val) return cpdb('Settings/' .. key, val) end
		T.cpRead = function(key) return cpdb('Settings/' .. key) end
	end
	G.C_AddOns = {
		IsAddOnLoaded = function(name)
			if name == 'ExtraQuestButton' then return T.eqbLoaded end
			return false
		end,
	}
	G.SetCVar = function(name, value)
		T.setCVar = T.setCVar + 1
		T.setCVarCalls[name] = tostring(value)
		T.setCVarLog[#T.setCVarLog + 1] = { name = name, value = tostring(value) }
	end
	G.GetCVar = function(name)
		T.cvarReads[name] = (T.cvarReads[name] or 0) + 1
		if T.cvarValues[name] ~= nil then return T.cvarValues[name] end
		if opts.cvars and opts.cvars[name] ~= nil then return opts.cvars[name] end
		return '0'
	end
	G.InCombatLockdown = function() return T.combat end
	G.GetTime = function() return T.now end
	-- 0.11.0: the [extrabar]/[petbattle] 'visible' state driver. Recording only
	-- -- the real client evaluates the conditions itself, so this stub must not
	-- change any attribute (that keeps every existing scenario deterministic).
	G.RegisterStateDriver = function(frame, state, conditions)
		T.stateDrivers[#T.stateDrivers + 1] =
			{ frame = frame, state = state, conditions = conditions }
	end
	G.UnregisterStateDriver = function(frame, state)
		T.stateUnregister[#T.stateUnregister + 1] =
			{ frame = frame, state = state }
	end
	G.hooksecurefunc = function(name, fn)
		T.hooks[name] = T.hooks[name] or {}
		T.hooks[name][#T.hooks[name] + 1] = fn
	end
	G.C_Timer = {
		After = function(_, fn) T.timers[#T.timers + 1] = fn end,
		NewTicker = function(interval, fn)
			if interval == 2 then T.proximityTick = fn; return {} end
			T.iconTick = fn
			return { Cancel = function() T.iconTick = nil end }
		end,
	}
	G.GetBindingAction = function(key)
		if opts.bindingAction ~= nil then return opts.bindingAction end
		if key == 'ALT-PAD4' then return opts.altBindingAction or 'CLICK CPEQButton' end
		if key == 'PAD4' then
			return opts.pad4Action or 'CLICK ConsolePortGamepadBar1Slot4:LeftButton'
		end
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

	-- Global macro stubs. opts.macros = { [name] = { icon=..., body=... } }
	-- pre-seeds EXISTING macros; no opts.macros = fresh install (nothing exists).
	-- opts.macroCreateFail = true (or a name) makes CreateMacro throw.
	-- opts.noMacroAPI = true removes the read/create globals entirely.
	local seedMacros = opts.macros or {}
	for name, def in pairs(seedMacros) do
		T.macroNextIndex = (T.macroNextIndex or 0) + 1
		T.macroStore[name] = { name = name, icon = def.icon, body = def.body,
			index = T.macroNextIndex }
	end
	T.macroNextIndex = T.macroNextIndex or 0
	if not opts.noMacroAPI then
		G.GetMacroIndexByName = function(name)
			local m = T.macroStore[name]
			return m and m.index or 0
		end
		G.CreateMacro = function(name, icon, body, perCharacter)
			T.macroCreates = T.macroCreates + 1
			T.macroCreateCalls[#T.macroCreateCalls + 1] = {
				name = name, icon = icon, body = body, perCharacter = perCharacter,
			}
			if opts.macroCreateFail == true or opts.macroCreateFail == name then
				error('CreateMacro blocked')
			end
			T.macroNextIndex = T.macroNextIndex + 1
			T.macroStore[name] = { name = name, icon = icon, body = body,
				index = T.macroNextIndex }
			return T.macroNextIndex
		end
	end
	G.GetMacroInfo = function(index)
		T.macroInfoReads = T.macroInfoReads + 1
		for _, m in pairs(T.macroStore) do
			if m.index == index then return m.name, m.icon, m.body, false end
		end
		return nil
	end
	-- EditMacro records the exact args and applies them to the seeded store.
	-- opts.macroEditFail = true (or a name) makes EditMacro throw.
	G.EditMacro = function(index, name, icon, body, isLocal, perCharacter)
		T.macroEdits = T.macroEdits + 1
		T.macroEditCalls[#T.macroEditCalls + 1] = {
			index = index, name = name, icon = icon, body = body,
			isLocal = isLocal, perCharacter = perCharacter,
		}
		if opts.macroEditFail == true or opts.macroEditFail == name then
			error('EditMacro blocked')
		end
		for _, m in pairs(T.macroStore) do
			if m.index == index then
				m.name, m.icon, m.body = name, icon, body
				break
			end
		end
	end
	G.DeleteMacro = function() T.macroDeletes = T.macroDeletes + 1 end

	-- Record the wrap; Click() below replays body with G.self = the button.
	G.SecureHandlerWrapScript = function(frame, script, header, body)
		local w = { frame = frame, script = script, header = header, body = body }
		T.wrappedList[#T.wrappedList + 1] = w
		T.wrapped = w
	end

	G.ConsolePortLayers = opts.cpLayers
	G.CreateFrame = function(kind, name, parent, template)
		T.createFrame = T.createFrame + 1
		if kind == 'GameTooltip' then T.tooltipCreations = T.tooltipCreations + 1 end
		local fr = {
			kind = kind, name = name, parent = parent, template = template,
			attrs = {}, _events = {}, _scripts = {}, clicks = nil,
			textures = {}, animGroups = {}, points = {}, _shown = true,
		}
		function fr:RegisterEvent(e)
			if opts.eventThrow and opts.eventThrow[e] then
				error('RegisterEvent rejected ' .. tostring(e))
			end
			self._events[e] = true; T.events[e] = true
		end
		function fr:SetScript(k, fn) self._scripts[k] = fn; T.scripts[k] = fn end
		function fr:RegisterForClicks(...) self.clicks = { ... } end
		function fr:SetAttribute(k, v)
			if v == nil then self.attrs[k] = nil else self.attrs[k] = v end
		end
		if opts.modelOwnerBindings and name == 'CPEQButton' then
			-- Model only secure attribute dispatch and this frame's override set.
			fr.overrides = {}
			local setAttribute = fr.SetAttribute
			function fr:SetAttribute(k, v)
				local old = self.attrs[k]
				setAttribute(self, k, v)
				local handler = self.attrs._onattributechanged
				if old ~= v and k:sub(1, 1) ~= '_' and handler then
					self.inHandler = true
					assert(loadchunk('local self, name, value = ...\n' .. handler))(self, k, v)
					self.inHandler = false
				end
			end
			function fr:ClearBindings()
				assert(self.inHandler, 'owner clear must run in the secure handler')
				self.overrides = {}
			end
			function fr:SetBindingClick(_, key, owner)
				assert(self.inHandler and owner == self)
				self.overrides[key] = owner
			end
		end
		function fr:GetAttribute(k) return self.attrs[k] end
		function fr:GetName() return self.name end
		function fr:SetFrameRef(k, frame) self.attrs['frameref-' .. k] = frame end
		function fr:GetFrameRef(k) return self.attrs['frameref-' .. k] end
		-- Texture stub (crosshair).
		function fr:CreateTexture(layer, subtype)
			local tex = {
				layer = layer, subtype = subtype, path = nil,
				vertexColor = nil, blendMode = nil, allPoints = nil, _shown = true,
			}
			function tex:SetTexture(p) self.path = p end
			function tex:GetTexture() return self.path end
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
		function fr:GetPoint() return unpack(self.point or {}) end
		function fr:ClearAllPoints() self.points = {}; self.point = nil end
		if kind == 'Cooldown' then
			T.iconCooldown = fr
			function fr:SetAllPoints(target) self.allPoints = target end
			function fr:SetDrawEdge(v) self.drawEdge = v end
			function fr:SetHideCountdownNumbers(v) self.hideNumbers = v end
			function fr:SetCooldown(...) self.timer = { ... }; self.starts = (self.starts or 0) + 1 end
			function fr:Clear() self.timer = nil end
		end
		function fr:SetSize(w, h) self.size = { w, h } end
		function fr:SetAlpha(a) self.alpha = a end
		function fr:SetScale(s) self.scale = s end
		function fr:SetFrameStrata(s) self.strata = s end
		function fr:SetClampedToScreen(v) self.clamped = v end
		function fr:Show() self._shown = true end
		function fr:Hide() self._shown = false end
		function fr:EnableMouse(v) self.mouseEnabled = v end
		if opts.modernMouse and name == 'CPEQIconOverlay' then
			function fr:SetMouseMotionEnabled(v) self.mouseMotionEnabled = v end
			function fr:SetMouseClickEnabled(v) self.mouseClickEnabled = v end
		end
		function fr:Enable() self._enabled = true end
		function fr:Disable() self._enabled = false end
		function fr:IsEnabled() return self._enabled ~= false end
		function fr:IsShown() return self._shown ~= false end
		function fr:IsVisible() return self:IsShown() end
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

	-- 0.13.0: SoftTip is merged (Crosshair.lua provides the real
	-- _G.CPSoftTip API), so opts.softTip no longer installs a mock; the
	-- flag is accepted for scenario compatibility and AA* asserts real state.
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
		IsPlayerSpell = function(id)
			if T.playerSpells then return T.playerSpells[id] == true end
			return nil
		end,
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
	for _, slotName in ipairs(createdIconFrames) do G[slotName] = nil end
	createdIconFrames = {}
	if opts.iconSlot then
		for _, slotName in ipairs({ 'ConsolePortGamepadBar1Slot4',
			'ConsolePortGamepadBar2Slot4' }) do
			if opts.iconSlot == slotName then
				G[slotName] = { GetName = function() return slotName end }
				createdIconFrames[#createdIconFrames + 1] = slotName
			end
		end
	end
	-- 0.11.2: arbitrary Retail widget names (ActionButton3, ...).
	for _, slotName in ipairs(opts.iconFrames or {}) do
		G[slotName] = { GetName = function() return slotName end }
		createdIconFrames[#createdIconFrames + 1] = slotName
	end
	-- 0.11.2 P6 source 4: GetActionInfo slot scan. opts.actionScan[slot] =
	-- { actionType, actionID }.
	if opts.actionScan then
		G.GetActionInfo = function(slot)
			local v = opts.actionScan[slot]
			if v then return v[1], v[2] end
			return nil
		end
	end
	if opts.extraParentShown then
		G.ExtraActionBarFrame = { IsShown = function() return true end }
	end
	if opts.extraFrame then
		local icon = { texture = opts.extraTexture or 555666 }
		function icon:GetTexture() return self.texture end
		local f = { icon = icon, shown = opts.extraShown and true or false,
			action = opts.extraActionField }
		function f:IsShown() return self.shown end
		if opts.extraActionAttr ~= nil then
			function f:GetAttribute(key)
				if key == 'action' then return opts.extraActionAttr end
			end
		end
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
		-- questID -> log index map. Default: position in qm.ids. Scenarios may
		-- override with indexById (and questAt for the reverse lookup).
		local indexById = qm.indexById
		if not indexById then
			indexById = {}
			for idx, questID in ipairs(qm.ids or {}) do indexById[questID] = idx end
		end
		local function questIDAt(index)
			if qm.questAt then
				local id = qm.questAt[index]
				if id ~= nil then return id end
			end
			return qm.ids and qm.ids[index]
		end
		T.questCalls.modernIndexes = {}
		G.C_QuestLog = {
			GetNumQuestLogEntries = function()
				T.questCalls.modernNum = (T.questCalls.modernNum or 0) + 1
				return qm.count or #(qm.ids or {})
			end,
			GetInfo = function(i)
				T.questCalls.modernInfoCalls = (T.questCalls.modernInfoCalls or 0) + 1
				return {
					questID = (qm.infoQuest and qm.infoQuest[i]) or questIDAt(i),
					questLogIndex = qm.logIndexes and qm.logIndexes[i],
					isComplete = (qm.complete and qm.complete[i]) or false,
				}
			end,
		}
		G.C_QuestLog.IsComplete = qm.isComplete
		if not qm.unknownDistance then
			G.C_QuestLog.GetDistanceSqToQuest = function(id) return indexById[id] or 1, true end
		end
		-- 12.1.x verified shape: the item call is a GLOBAL taking a LOG INDEX,
		-- and C_QuestLog carries no member of that name (never stubbed here).
		G.GetQuestLogSpecialItemInfo = function(index)
			T.questCalls.modernInfo = (T.questCalls.modernInfo or 0) + 1
			T.questCalls.modernIndexes[#T.questCalls.modernIndexes + 1] = index
			local ret = qm.items and qm.items[questIDAt(index)]
			if type(ret) == 'table' then return unpackFn(ret) end
			return ret
		end
		if not qm.noLogIndexForQuestID then
			function G.C_QuestLog.GetLogIndexForQuestID(questID)
				T.questCalls.logIndexCalls = (T.questCalls.logIndexCalls or 0) + 1
				if qm.logIndexNil then return nil end
				return indexById[questID]
			end
		end
		if qm.legacyIndexFn or qm.logIndexNil then
			function G.C_QuestLog.GetQuestLogIndexForQuestID(questID)
				T.questCalls.legacyIndexCalls = (T.questCalls.legacyIndexCalls or 0) + 1
				return indexById[questID]
			end
		end
		-- 0.10.0 watch list: watch index -> questID. The item lookup still goes
		-- through GetQuestLogSpecialItemInfo(log index) via indexById/questAt.
		if qm.watches then
			function G.C_QuestLog.GetNumQuestWatches()
				T.questCalls.watchNum = (T.questCalls.watchNum or 0) + 1
				return qm.watchCount or #qm.watches
			end
			function G.C_QuestLog.GetQuestIDForQuestWatchIndex(i)
				T.questCalls.watchIndexes = T.questCalls.watchIndexes or {}
				T.questCalls.watchIndexes[#T.questCalls.watchIndexes + 1] = i
				return qm.watches[i]
			end
		end
		-- 0.11.1 world quest watch pair (ExtraQuestButton/utils.lua:207-208).
		-- Opt-in: without this the two APIs stay absent, which is exactly the
		-- "client does not ship them" case the addon must skip silently.
		if qm.worldWatches then
			function G.C_QuestLog.GetNumWorldQuestWatches()
				T.questCalls.worldWatchNum = (T.questCalls.worldWatchNum or 0) + 1
				return qm.worldWatchCount or #qm.worldWatches
			end
			function G.C_QuestLog.GetQuestIDForWorldQuestWatchIndex(i)
				T.questCalls.worldWatchIndexes = T.questCalls.worldWatchIndexes or {}
				T.questCalls.worldWatchIndexes[#T.questCalls.worldWatchIndexes + 1] = i
				return qm.worldWatches[i]
			end
		end
	end
	if opts.questClassic then
		local qc = opts.questClassic
		-- 12.1.x: the count lives under C_QuestLog (the global was removed in
		-- 9.0.1) while the item call stays the global one, keyed by log index.
		G.C_QuestLog = {
			GetQuestIDForLogIndex = function(index) return index + 1000 end,
			GetDistanceSqToQuest = function(id) return id - 1000, true end,
			GetNumQuestLogEntries = function()
				T.questCalls.classicNum = (T.questCalls.classicNum or 0) + 1
				return qc.count or #(qc.entries or {})
			end,
		}
		G.GetQuestLogSpecialItemInfo = function(index)
			T.questCalls.classicInfo = (T.questCalls.classicInfo or 0) + 1
			local ret = qc.entries and qc.entries[index]
			if type(ret) == 'table' then return unpackFn(ret) end
			return ret
		end
	end
	-- 0.10.0 auto-candidate read-only APIs. No write trap is involved here;
	-- forbidden counters stay driven by the binding / ConsolePort-write traps.
	if opts.zoneAbilities then
		G.C_ZoneAbility = {
			GetActiveAbilities = function()
				T.candidateCalls.zone = (T.candidateCalls.zone or 0) + 1
				return opts.zoneAbilities
			end,
		}
	end
	if opts.spellActionButtons then
		G.C_ActionBar = {
			FindSpellActionButtons = function(spellID)
				T.candidateCalls.findButtons = T.candidateCalls.findButtons or {}
				T.candidateCalls.findButtons[spellID] =
					(T.candidateCalls.findButtons[spellID] or 0) + 1
				return opts.spellActionButtons[spellID]
			end,
		}
	end
	if opts.hasExtraActionBar then
		G.C_ActionBar = G.C_ActionBar or {}
		G.C_ActionBar.HasExtraActionBar = opts.hasExtraActionBar
	end
	if opts.legacyHasExtraActionBar then
		G.HasExtraActionBar = opts.legacyHasExtraActionBar
	end
	if opts.itemUsable then
	G.C_Item = G.C_Item or {}
		function G.C_Item.IsUsableItem(id)
			T.candidateCalls.usable = T.candidateCalls.usable or {}
			T.candidateCalls.usable[id] = true
			if opts.itemUsableThrow then error('IsUsableItem boom') end
			return opts.itemUsable[id]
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

	-- Binding, macro and icon tests need an actual nearby quest payload, not
	-- the now diagnostic-only EQB attribute. Keep EQB independently stubbed.
	if not (opts.questModern or opts.questClassic or opts.noEqb) then
		T.questItem = opts.questItem or 'item:12345'
		G.C_QuestLog = {
			GetNumQuestLogEntries = function() return 1 end,
			GetQuestIDForLogIndex = function() return 101 end,
			GetDistanceSqToQuest = function() return 100, true end,
		}
		G.GetQuestLogSpecialItemInfo = function() return T.questItem end
	end
	G.C_Minimap = { IsInsideQuestBlob = function(id) return T.blobQuests and T.blobQuests[id] or false end }
	G.C_Item = G.C_Item or {}
	G.C_Item.IsUsableItem = G.C_Item.IsUsableItem or function() return true end
	if opts.setup then opts.setup(T) end
	local sharedEnv = {}
	local M
	for _, fname in ipairs(MODULE_FILES) do
		local text = (opts.fileOverrides and opts.fileOverrides[fname]) or FILETEXTS[fname]
		local chunk, err = loadchunk(text, root .. '/' .. fname)
		if not chunk then error('addon load error (' .. fname .. '): ' .. tostring(err)) end
		local r = chunk('ConsolePort_SmartExtraButton', sharedEnv)
		if r ~= nil then M = r end
	end
	T.sharedEnv = sharedEnv
	T.M = M
	T.fireEvent = function(event, arg1, arg2)
		local ef = T.eventsFrame
		if not ef or not ef._scripts.OnEvent then return 0 end
		ef._scripts.OnEvent(ef, event, arg1, arg2)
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
	-- SavedVariables load-sequence simulation. The real client runs the file
	-- scope first (nothing saved yet, so the addon publishes its own empty
	-- table), then loads the SavedVariables file -- which REPLACES _G.CPEQDB
	-- with the parsed table, i.e. the orphan situation -- and only then fires
	-- ADDON_LOADED. Both steps are reproduced here so loadMod hands back the
	-- addon exactly as the client leaves it: values adopted, global restored,
	-- normalization applied.
	if opts.dbSeed then G.CPEQDB = opts.dbSeed end
	if opts.legacyDB then G.CPSEBDB = opts.legacyDB end
	T.fireEvent('ADDON_LOADED', 'ConsolePort_SmartExtraButton')
	return T, M
end

-- A: creation, exact templates, initial attributes, wrap + binding -------------
do
	local T, M = loadMod()
	local b = T.button
	check(b ~= nil, 'A: CPEQButton created out of combat')
	check(b and b.kind == 'Button' and b.name == 'CPEQButton'
		and b.parent == G.UIParent, 'A: named Button parented to UIParent')
	check(b and b.template == 'SecureActionButtonTemplate,SecureHandlerBaseTemplate,'
		.. 'SecureHandlerStateTemplate,SecureHandlerAttributeTemplate',
		'A: exact secure templates requested (0.11.0 adds the attribute handler)')
	check(b and b.clicks and b.clicks[1] == 'LeftButtonUp' and #b.clicks == 1,
		'A: RegisterForClicks(LeftButtonUp) only (one click per press)')
	check(b and b.attrs.useOnKeyDown == false, 'A: secure action explicitly uses key-up')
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
	check(T.forbidden == 0, 'A: no binding write API called at load')
	check(#T.timers == 0, 'A: no deferred binding re-apply scheduled')
	check(T.M.GetDB().bindMode == 'off' and T.M.GetDB().bind == false,
		'A: binding mode is forced off')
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
	check(G.SlashCmdList == T.slashList,
		'A: SlashCmdList global not reassigned (taint guard for /tm in macros)')
end

-- B: item macros stamped from a nearby native quest item ----------------
do
	local T = loadMod({ questItem = 'item:987654' , dbSeed = { anchor = 'cursor' } })
	local a = T.button.attrs
	check(a.macroItem1 == EXTRA_AUTO .. useSoft('item:987654'),
		'B: macroItem1 =  branch + /use item:987654')
	check(a.macroItem2 == '/stopspelltarget\n/use [@cursor] item:987654',
		'B: macroItem2 = /stopspelltarget + /use [@cursor] at crosshair')
	check(a.macroSpell1 == nil, 'B: no spell macro in item mode')
end


-- Empty AUTO must not claim Y or advertise a phantom extra action.
do
	local T, M = loadMod({ noEqb = true, modelOwnerBindings = true,
		extraFrame = true, extraShown = true, extraParentShown = true,
		hasExtraActionBar = function() return false end })
	local b = T.button
	check(not b:IsShown() and next(b.overrides) == nil and not M.IsUseAction(),
		'0.11.12: empty AUTO does not borrow PAD4 with a phantom action')
	check(b.attrs.action == nil and M.GetFallback() == 'none' and #M.GetCandidates() == 0,
		'0.11.12: empty AUTO has no action payload or candidate')
end

-- An explicitly bound/shown button must not replay a removed quest item.
do
	local T = loadMod({ questItem = 'item:12345' })
	G.SlashCmdList.CPSMART('bind off')
	G.SlashCmdList.CPSMART('extra off')
	T.button:Click()
	check(T.button.attrs.macrotext == useSoft('item:12345'), '0.11.12: initial item executed')
	T.questItem = nil
	T.fireEvent('QUEST_LOG_UPDATE')
	T.button:Click()
	check(T.button:IsShown() and T.button.attrs.macrotext == nil,
		'0.11.12: empty button never replays stale macrotext')
end

-- Native quest completion and the fourth return apply to every source.
do
	for _, source in ipairs({ 'questlog', 'watch', 'worldwatch' }) do
		for _, case in ipairs({
			{ true, false, false }, { true, true, true }, { false, false, true },
			{ 'missing', false, true }, { 'throw', false, true },
			{ 'secret', false, true }, { true, nil, true },
		}) do
			local questID = 6006
			local qm = { ids = { questID }, count = source == 'questlog' and 1 or 0,
				watches = source == 'watch' and { questID } or nil,
				worldWatches = source == 'worldwatch' and { questID } or nil,
				items = { [questID] = { '|Hitem:444444:0:0|h[Quest]|h', 123, 0, case[2] } },
				isComplete = case[1] ~= 'missing' and function(id)
					if id ~= questID or case[1] == 'throw' then error('unknown completion') end
					return case[1]
				end or nil }
			local _, M = loadMod({ noEqb = true, questModern = qm,
				isSecret = function(v) return v == 'secret' end })
			local found = false
			for _, c in ipairs(M.GetCandidates()) do
				if c.key == 'item:444444' then found = true end
			end
			check(found == case[3], '0.11.12: ' .. source .. ' completion=' .. tostring(case[1])
				.. ' showWhenComplete=' .. tostring(case[2]))
		end
	end
end

-- C: empty AUTO leaves no action or macro payload ----------------------------
do
	local T, M = loadMod({ noEqb = true })
	local a = T.button.attrs
	check(a.type == 'macro' and a.action == nil,
		'C: absent EQB and extra bar leave no action')
	check(a.useAction == false and M.GetFallback() == 'none',
		'C: fallback state is none')
	check(a.macroItem1 == nil and a.macroItem2 == nil and a.macrotext == nil,
		'C: no macro is left in the empty state')
	check(a.hasSecondary == false,
		'C: no secondary fallback when EQB is absent')

	local T2 = loadMod({ questItem = '' })
	check(T2.button.attrs.type == 'macro'
		and T2.button.attrs.action == nil,
		'C: empty item with EQB loaded leaves no action')
	check(T2.button.attrs.macroItem1 == nil
		and T2.button.attrs.macroItemSecondary == nil,
		'C: EQB fallback no longer puts /click in macrotext')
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
		'D: macroSpell1 =  branch + /cast <name>')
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
	local T = loadMod({ questItem = 'item:111' , dbSeed = { anchor = 'cursor' } })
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
	local T, M = loadMod({ questItem = 'item:222' })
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
	check(#T.wrappedList == 0 and T.forbidden == 0,
		'J: no wrap / binding write while in combat')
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
	check(T.forbidden == 0, 'J: regen never writes a binding')
	T.fireEvent('PLAYER_REGEN_ENABLED')
	check(#T.wrappedList == 1, 'J: still one wrap after a second regen')
end

-- K: setting change events re-stamp item macros ------------------------------
do
	local T = loadMod({ questItem = 'item:801' , dbSeed = { anchor = 'cursor' } })
	check(T.button.attrs.macroItem1 == EXTRA_AUTO .. useSoft('item:801'), 'K: initial item = item:801')
	T.questItem = 'item:802'
	T.fireEvent('QUEST_LOG_UPDATE')
	check(T.button.attrs.macroItem1 == EXTRA_AUTO .. useSoft('item:802'),
		'K: QUEST_LOG_UPDATE re-stamps from changed native quest item')
	check(T.button.attrs.macroItem2 == '/stopspelltarget\n/use [@cursor] item:802',
		'K: QUEST_LOG_UPDATE re-stamps [@cursor] macro too')
	T.questItem = nil
	T.fireEvent('ZONE_CHANGED')
	check(T.button.attrs.type == 'macro'
		and T.button.attrs.action == nil
		and T.button.attrs.macroItem1 == nil,
		'K: ZONE_CHANGED with no item clears the payload')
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
	local T, M = loadMod({ questItem = 'item:333' })
	G.SlashCmdList.CPSMART('spell 12345')
	G.SlashCmdList.CPSMART('status')
	local s = T.prints[#T.prints] or ''
	check(s:find('mode=spell') ~= nil, 'M: status prints mode')
	check(s:find('Fake AoE Spell') ~= nil and s:find('12345') ~= nil,
		'M: status prints spell name + id')
	check(s:find('item=item:333') ~= nil, 'M: status prints current item attr')
	check(s:find('step=') ~= nil, 'M: status prints step')
	check(s:find('binding=off', 1, true) ~= nil,
		'M: status prints binding=off (addon never binds)')
	check(s:find('button=CPEQButton', 1, true) ~= nil,
		'M: status prints the button name')
	local guide = T.prints[#T.prints] or ''
	check(guide:find('this addon does not bind keys', 1, true) ~= nil
		and guide:find('/click CPEQButton', 1, true) ~= nil,
		'M: status prints in-game binding guidance')
	check(s:find('extra=auto', 1, true) ~= nil
		and s:find('anchor=cursor', 1, true) ~= nil,
		'M: status prints extra=auto and anchor=cursor')
	check(s:find('macro conditional=none', 1, true) ~= nil,
		'M: status prints macro conditional=none')
	check(s:find('extraQuestButton=loaded', 1, true) ~= nil
		and s:find('itemSource=questlog', 1, true) ~= nil,
		'M: status prints extraQuestButton/itemSource')
	check(s:find('iconSlot=', 1, true) ~= nil
		and s:find('iconSource=', 1, true) ~= nil
		and s:find('iconTexture=', 1, true) ~= nil,
		'M: status prints icon fields')
end

-- N: HARD RULE -- only the TWO approved CVars may be written; no CP writes ---
do
	local T = loadMod({ questItem = 'item:444' })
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
	-- 0.11.22: CPAPI use is limited to LinkEnv (settings integration) plus
	-- the read-only ExtraActionButtonID constant; GetData appears exactly
	-- once, as the LinkEnv fallback inside cpInit. Registry writes go
	-- through the db callable, never by assigning ConsolePortSettings.
	local scrubbed = SOURCE:gsub('CPAPI%.ExtraActionButtonID', 'CP_CONST')
		:gsub('CPAPI%.LinkEnv', 'CP_LINK'):gsub('CPAPI%.Define', 'CP_DEF')
	local nGetData = 0
	for _ in SOURCE:gmatch('GetData%s*%(') do nGetData = nGetData + 1 end
	-- 0.13.3: panel cleanup removed the SoftTip/Fish CP fallbacks from these
	-- Smart-module sources; only Core's cpInit fallback remains (FishAssist.lua
	-- is not part of SOURCE and keeps its own reel fallback).
	check(scrubbed:find('CPAPI%.') == nil and nGetData == 1,
		'N: source CPAPI limited to LinkEnv + ID constant; GetData once (Core fallback)')
	check(SOURCE:find('SpellIsTargeting%s*%(') == nil,
		'N: source never calls SpellIsTargeting')
	check(SOURCE:find('SetOverrideBinding%s*%(') == nil,
		'N: source never calls bare SetOverrideBinding')
end

-- O: mutation probe -- disabling the wrap guard would double-wrap on regen ---
do
	local mutated, n = FILETEXTS['Presentation.lua']:gsub("if not S.wrapped and SecureHandlerWrapScript then",
		"if SecureHandlerWrapScript then", 1)
	check(n == 1, 'O: wrap-guard mutation applied to in-memory source')
	local T = loadMod({ fileOverrides = { ['Presentation.lua'] = mutated }, combat = true })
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

-- P-auto: discovery order is only a manual fallback; zone/quest events re-rank AUTO.
do
	local T, M = loadMod({ noEqb = true, questModern = {
		ids = { 1001, 1002, 1003, 1004 }, unknownDistance = true,
		items = { [1001] = 'item:101', [1002] = 'item:102',
			[1003] = 'item:103', [1004] = 'item:104' },
	} })
	local attrs = T.button.attrs
	local function auto(id) return attrs.macroItem1 == EXTRA_AUTO .. useSoft('item:' .. id) end
	check(auto(101) and #M.GetCandidates() == 4, 'P-auto: unknown locations retain discovery order')
	local mapID, distances = 77, { [1001] = 10000, [1002] = 20, [1003] = 200, [1004] = 1 }
	G.C_Map = { GetBestMapForUnit = function(unit) if unit == 'player' then return mapID end end }
	G.C_QuestLog.GetQuestsOnMap = function(map)
		if map == 77 then return { { questID = 1003, mapID = 77, isQuestStart = false },
			{ questID = 1004, mapID = 78, isQuestStart = false },
			{ questID = 1001, mapID = 77, isQuestStart = true } } end
	end
	G.C_QuestLog.GetDistanceSqToQuest = function(id) return distances[id], id ~= 1004 end
	T.fireEvent('ZONE_CHANGED_NEW_AREA')
	check(auto(102), 'P-auto: finite nearer distance (20) beats far local POI (200) under 0.13.7 tiers')
	mapID = 78
	T.fireEvent('ZONE_CHANGED_INDOORS')
	check(auto(102), 'P-auto: valid nearer distance wins without local POIs; off-continent ignored')
	check(M.GetCandidates()[4].key == 'item:104', 'P-auto: unknown candidate remains selectable')
	M.NextCandidate()
	local manual = M.GetCandidate().key
	check(manual == 'item:103', 'P-auto: explicit cycling selects the next ranked item')
	mapID = 77
	T.fireEvent('QUEST_LOG_UPDATE')
	check(M.GetCandidate().key == manual and M.GetCandidateIndex() == 2
		and attrs.macroItem1 == useSoft('item:103'), 'P-auto: explicit kind:id survives re-ranking')
	G.GetQuestLogSpecialItemInfo = function(i) if i ~= 3 then return 'item:' .. (100 + i) end end
	T.fireEvent('QUEST_LOG_UPDATE')
	check(not M.IsCandidateActive() and auto(102), 'P-auto: removed selection returns to AUTO')
	distances[1001], distances[1002] = math.huge, -1
	T.fireEvent('QUEST_LOG_UPDATE')
	check(auto(101) and M.GetCandidates()[2].key == 'item:102'
		and M.GetCandidates()[3].key == 'item:104',
		'P-auto: rejected distances fall back to discovery order')
	distances[1002] = 0
	G.SlashCmdList.CPSMART('candidates')
	check(auto(102), 'P-auto: listing candidates refreshes the Y payload when the top item changes')
end

do
	local T, M = loadMod({ noEqb = true, questModern = {
		ids = { 1001, 1002, 1003 },
		items = { [1001] = 'item:101', [1002] = 'item:102', [1003] = 'item:101' },
	} })
	G.C_QuestLog.GetDistanceSqToQuest = function(id)
		if id == 1001 then return 10000, true end
		if id == 1002 then return 9, true end
		return 0, true
	end
	T.fireEvent('QUEST_LOG_UPDATE')
	local first = M.GetCandidates()[1]
	check(first.key == 'item:101' and first.meta.questID == 1003
		and T.button.attrs.macroItem1 == EXTRA_AUTO .. useSoft('item:101'),
		'P-auto: deduped item retains its best quest association, including zero distance')
end

-- P2: 0.9.2 questID -> logIndex conversion (ExtraQuestButton pattern) -------
do
	-- GetInfo reports questID 1001 at display slot 1, but the real log index
	-- is 5. Slot 1 holds a different quest with no item, so resolving with the
	-- iteration index instead of the converted one cannot pass.
	local T = loadMod({
		noEqb = true,
		questModern = {
			count = 1,
			ids = { 9000 },
			infoQuest = { [1] = 1001 },
			indexById = { [1001] = 5 },
			questAt = { [1] = 9000, [5] = 1001 },
			items = { [1001] = { '|Hitem:111111:0:0|h[Converted]|h' } },
		},
	})
	check(T.button.attrs.macroItem1 == EXTRA_AUTO .. useSoft('item:111111'),
		'P2: item resolved through questID -> logIndex conversion')
	check((T.questCalls.logIndexCalls or 0) >= 1,
		'P2: C_QuestLog.GetLogIndexForQuestID was called')
	check(T.questCalls.modernIndexes[1] == 5,
		'P2: GetQuestLogSpecialItemInfo got the converted index, not the slot')

	-- GetInfo.questLogIndex takes priority over questID conversion.
	local T2 = loadMod({
		noEqb = true,
		questModern = {
			count = 1,
			ids = { 8008 },
			infoQuest = { [1] = 4004 },
			logIndexes = { [1] = 7 },
			questAt = { [7] = 4004 },
			items = { [4004] = { '|Hitem:222222:0:0|h[InfoIndex]|h' } },
		},
	})
	check(T2.button.attrs.macroItem1 == EXTRA_AUTO .. useSoft('item:222222'),
		'P2: GetInfo.questLogIndex takes priority')
	check((T2.questCalls.logIndexCalls or 0) == 0,
		'P2: no questID conversion when questLogIndex is present')

	-- Legacy GetQuestLogIndexForQuestID fallback when the primary returns nil.
	local T3 = loadMod({
		noEqb = true,
		questModern = {
			count = 1,
			ids = { 5005 },
			logIndexNil = true,
			indexById = { [5005] = 4 },
			questAt = { [4] = 5005 },
			items = { [5005] = { '|Hitem:333333:0:0|h[LegacyIndex]|h' } },
		},
	})
	check(T3.button.attrs.macroItem1 == EXTRA_AUTO .. useSoft('item:333333'),
		'P2: GetQuestLogIndexForQuestID fallback resolves the item')
	check((T3.questCalls.legacyIndexCalls or 0) >= 1,
		'P2: legacy index function was called')

	-- GetInfo.isComplete alone is not the native IsComplete result.
	-- Keep the item if IsComplete is unavailable.
	local T4 = loadMod({
		noEqb = true,
		questModern = {
			count = 1,
			ids = { 6006 },
			indexById = { [6006] = 2 },
			questAt = { [2] = 6006 },
			complete = { [1] = true },
			items = { [6006] = { '|Hitem:444444:0:0|h[Completed]|h', 444444, true, false } },
		},
	})
	check(T4.button.attrs.macroItem1 == EXTRA_AUTO .. useSoft('item:444444'),
		'P2: no native completion API keeps the quest item')

	-- Index-based path kept when no conversion API exists at all.
	local T5 = loadMod({
		noEqb = true,
		questModern = {
			count = 1,
			ids = { 7007 },
			noLogIndexForQuestID = true,
			items = { [7007] = { '|Hitem:555555:0:0|h[PlainIndex]|h' } },
		},
	})
	check(T5.button.attrs.macroItem1 == EXTRA_AUTO .. useSoft('item:555555'),
		'P2: index-based path kept when no conversion API exists')
end

-- P3: 12.1.x regression -- the item call is ONLY the global function ----------
-- C_QuestLog has no GetQuestLogSpecialItemInfo member, the count still comes
-- from C_QuestLog.GetNumQuestLogEntries, and GetQuestLogSpecialItemInfo is
-- reached through the global with a converted LOG INDEX.
do
	local T = loadMod({
		noEqb = true,
		questModern = {
			count = 2,
			ids = { 6001, 6002 },
			-- Slot 2 resolves to log index 7, where quest 6002 really lives.
			logIndexes = { [2] = 7 },
			questAt = { [1] = 6001, [7] = 6002 },
			items = { [6002] = { '|Hitem:765432:0:0|h[GlobalOnly]|h' } },
		},
	})
	check(G.C_QuestLog ~= nil and G.C_QuestLog.GetQuestLogSpecialItemInfo == nil,
		'P3: C_QuestLog carries no GetQuestLogSpecialItemInfo (12.1.x)')
	check(type(G.GetQuestLogSpecialItemInfo) == 'function',
		'P3: the item API exists only as the global function')
	check(T.button.attrs.macroItem1 == EXTRA_AUTO .. useSoft('item:765432'),
		'P3: item resolved through the global GetQuestLogSpecialItemInfo')
	check(T.questCalls.modernIndexes[#T.questCalls.modernIndexes] == 7,
		'P3: the global call received the converted log index, not slot 2')
	check((T.questCalls.modernNum or 0) >= 1,
		'P3: count still comes from C_QuestLog.GetNumQuestLogEntries')

	-- Candidate discovery uses the same global-only shape.
	local T2, M2 = loadMod({
		noEqb = true,
		dbSeed = { extra = 'off' },
		questModern = {
			ids = { 6002 },
			indexById = { [6002] = 1 },
			items = { [6002] = { '|Hitem:765432:0:0|h[GlobalOnly]|h' } },
		},
	})
	local c2
	for _, c in ipairs(M2.GetCandidates()) do
		if c.key == 'item:765432' then c2 = c end
	end
	check(c2 ~= nil and c2.meta.source == 'questlog',
		'P3: candidate scan resolves the item through the global too')
	check(T2.questCalls.modernIndexes[#T2.questCalls.modernIndexes] == 1,
		'P3: candidate scan called the global with a log index')
	check(G.C_QuestLog.GetQuestLogSpecialItemInfo == nil,
		'P3: still no C_QuestLog item member after a second scenario')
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
	local T = loadMod({ noEqb = true, hasExtraActionBar = function() return true end })
	local a = T.button.attrs
	check(a.type == 'action' and a.action == EXTRA_ACTION_DEFAULT_ID,
		'R: absent EQB -> direct native action')
	check(a.macroItemSecondary == nil and a.hasSecondary == false,
		'R: absent EQB has no secondary fallback')
	T.button:Click()
	check(a.type == 'action' and a.action == EXTRA_ACTION_DEFAULT_ID
		and a.macrotext == nil and a.debugClicks == 1,
		'R: click1 leaves the action state untouched, counts the click')
	T.button:Click()
	check(a.type == 'action' and a.action == EXTRA_ACTION_DEFAULT_ID
		and a.macrotext == nil and a.debugClicks == 2,
		'R: click2 leaves the action state untouched too')

	local T2 = loadMod({ questItem = '', hasExtraActionBar = function() return true end })
	check(T2.button.attrs.type == 'action'
		and T2.button.attrs.action == EXTRA_ACTION_DEFAULT_ID,
		'R: loaded EQB with empty item -> direct native action')
	check(T2.button.attrs.macroItem1 == nil
		and T2.button.attrs.macroItemSecondary == nil,
		'R: loaded EQB no longer chains /click')
	T2.button:Click()
	check(T2.button.attrs.type == 'action' and T2.button.attrs.macrotext == nil,
		'R: click does not switch an EQB fallback back to macro')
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

	-- EQB's item has no verified active association or locality.
	G.C_QuestLog.GetNumQuestLogEntries = function() return 0 end
	T.fireEvent('QUEST_LOG_UPDATE')
	check(T.button.attrs.macroItem1 == nil and M.GetItemSource() == 'fallback',
		'S: loaded EQB cannot bypass AUTO eligibility')

	T.combat = true
	eqb.attrs.item = 'item:70707'
	T.fireEvent('ADDON_LOADED', 'ExtraQuestButton')
	check(T.button.attrs.macroItem1 == nil and not M.IsPending(),
		'S: loading EQB does not schedule an item refresh')
	T.combat = false
	T.fireEvent('PLAYER_REGEN_ENABLED')
	check(T.button.attrs.macroItem1 == nil and not M.IsPending(),
		'S: regen still does not use an unassociated EQB item')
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
		questItem = 'item:12345' })
	check(M2.GetDB().anchor == 'cursor', 'V: invalid persisted anchor -> cursor')
	check(T2.button.attrs.macroItem2 == ITEM2_CURSOR,
		'V: invalid persisted anchor keeps cursor macro')

	-- One-time migration: a stored 'target' becomes 'cursor' and is reported.
	local T3, M3 = loadMod({ dbSeed = { mode = 'item', anchor = 'target' },
		questItem = 'item:12345' })
	check(M3.GetDB().anchor == 'cursor' and M3.GetDB().anchorMigrated == true,
		'V: stored target migrated to cursor once')
	check(T3.button.attrs.macroItem2 == ITEM2_CURSOR,
		'V: migrated anchor stamps [@cursor]')
	G.SlashCmdList.CPSMART('status')
	check((T3.prints[#T3.prints] or ''):find('anchor=cursor (migrated)', 1, true) ~= nil,
		'V: status reports anchor=cursor (migrated)')

	-- After migration is recorded, an explicit target is NOT migrated again.
	local T4, M4 = loadMod({ dbSeed = { mode = 'item', anchor = 'target',
		anchorMigrated = true }, questItem = 'item:12345' })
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

-- X1-X5 (0.13.0 merged): Smart's own CPEQCrosshairFrame is no longer
-- created (the merged SoftTip module in Crosshair.lua always owns the
-- crosshair); geometry/animation/reaction characterization of the shared
-- frame lives in tests/soft-tip.lua. These blocks assert the merged
-- Smart-side intent: shared frame identity/assets, SoftTip Layout anchor,
-- Smart handler inertness in shared mode, xhair toggle persistence +
-- AND-gate visibility, and the y CVar command.
-- X1: shared crosshair frame identity + merged asset path --------------------
do
	local T, M = loadMod({ cvars = { CursorCenteredYPos = '0.5' } })
	local f = T.frames.CPSoftTipFrame
	check(f ~= nil, 'X1: CPSoftTipFrame created at load (merged SoftTip module)')
	check(f and f.name == 'CPSoftTipFrame', 'X1: shared crosshair keeps SoftTip frame name')
	check(T.crosshairFrame == nil, 'X1: no own CPEQCrosshairFrame in shared mode')
	check(M.GetCrosshair() == nil, 'X1: M.GetCrosshair returns own frame (nil while shared)')
	check(T.frames.ConsolePort_CombatModeCrosshairFrame == nil,
		'X1: no frame named ConsolePort_CombatModeCrosshairFrame')
	check(f.kind == 'Frame' and f.parent == G.UIParent,
		'X1: crosshair is a Frame parented to UIParent')
	local tex = f.textures[1]
	check(tex ~= nil, 'X1: crosshair texture created')
	local base = 'Interface\\AddOns\\ConsolePort_SmartExtraButton\\assets\\crosshairDefault.blp'
	check(tex.path == base, 'X1: base texture uses merged addon asset path')
	check(tex.path:find('ConsolePort_SoftTip', 1, true) == nil,
		'X1: texture path never references the old SoftTip folder')
	check(f.strata == 'BACKGROUND' and f.size[1] == 64 and f.size[2] == 64,
		'X1: SoftTip frame strata BACKGROUND, size 64')
	check(f._shown == true, 'X1: default enabled -> shared frame visible')
	check(M.GetDB().xhair == true, 'X1: db.xhair defaults to true')
end

-- X2: SoftTip Layout anchor from CursorCenteredYPos --------------------------
do
	local T = loadMod({ cvars = { CursorCenteredYPos = '0.4' }, screenHeight = 1000 })
	-- Harness fireEvent targets CPEQEvents only; fire the SoftTip frame's own
	-- ADDON_LOADED so its Layout() anchors the shared frame.
	T.frames.CPSoftTipFrame._scripts.OnEvent(T.frames.CPSoftTipFrame, 'ADDON_LOADED', 'ConsolePort_SmartExtraButton')
	local p = T.frames.CPSoftTipFrame.point
	check(p and p[1] == 'CENTER' and p[2] == G.UIParent and p[3] == 'BOTTOM' and p[4] == 0,
		'X2: Layout CENTER of UIParent at BOTTOM, x=0')
	check(p and p[5] == 400, 'X2: Y offset = screenHeight * CVar 0.4 = 400')
	local T2 = loadMod({ cvars = { CursorCenteredYPos = '0' }, screenHeight = 1000 })
	T2.frames.CPSoftTipFrame._scripts.OnEvent(T2.frames.CPSoftTipFrame, 'ADDON_LOADED', 'ConsolePort_SmartExtraButton')
	check(T2.frames.CPSoftTipFrame.point[5] == 100,
		'X2: zero/invalid CVar falls back to FALLBACK_Y=100 (SoftTip guard)')
	local T3 = loadMod({ cvars = { CursorCenteredYPos = '1.4' }, screenHeight = 1000 })
	T3.frames.CPSoftTipFrame._scripts.OnEvent(T3.frames.CPSoftTipFrame, 'ADDON_LOADED', 'ConsolePort_SmartExtraButton')
	check(T3.frames.CPSoftTipFrame.point[5] == 100,
		'X2: out-of-range CVar falls back to FALLBACK_Y=100 (SoftTip guard)')
end

-- X3: Smart soft events are inert in shared mode (SoftTip module recolors) ---
do
	local T = loadMod({
		units = { softenemy = { exists = true, guid = true } },
		reactions = { softenemy = 2 },
	})
	local f = T.frames.CPSoftTipFrame
	local tex = f.textures[1]
	local before = tex.path
	T.fireEvent('PLAYER_SOFT_ENEMY_CHANGED')
	check(tex.path == before,
		'X3: Smart soft-event handler does not recolor the shared frame locally')
	check(T.crosshairFrame == nil, 'X3: still no own crosshair frame after soft events')
	check(T.forbidden == 0, 'X3: no forbidden APIs from soft events')
end

-- X4: /cpsmart xhair on|off persists + AND-gates the shared frame ------------
do
	local T, M = loadMod()
	T.frames.CPSoftTipFrame._scripts.OnEvent(T.frames.CPSoftTipFrame, 'ADDON_LOADED', 'ConsolePort_SmartExtraButton')
	local f = T.frames.CPSoftTipFrame
	G.SlashCmdList.CPSMART('xhair off')
	check(M.GetDB().xhair == false, 'X4: xhair off persists false in CPEQDB')
	check(f._shown == false, 'X4: off hides the shared frame (AND gate)')
	check(M.Diag():find('xhair=off', 1, true) ~= nil, 'X4: diag reports xhair=off')
	G.SlashCmdList.CPSMART('xhair on')
	check(M.GetDB().xhair == true, 'X4: xhair on restores true in DB')
	check(f._shown == true, 'X4: on shows the shared frame again')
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
	T2.frames.CPSoftTipFrame._scripts.OnEvent(T2.frames.CPSoftTipFrame, 'ADDON_LOADED', 'ConsolePort_SmartExtraButton')
	check(T2.frames.CPSoftTipFrame._shown == false,
		'X4: persisted xhair=false hides shared frame at load')

	local T3, M3 = loadMod({
		units = { softenemy = { exists = true, guid = true } },
		reactions = { softenemy = 2 },
	})
	T3.frames.CPSoftTipFrame._scripts.OnEvent(T3.frames.CPSoftTipFrame, 'ADDON_LOADED', 'ConsolePort_SmartExtraButton')
	M3.SetCrosshairEnabled(false)
	local f3 = T3.frames.CPSoftTipFrame
	check(f3._shown == false, 'X4: shared frame hidden while xhair disabled')
	T3.fireEvent('PLAYER_SOFT_ENEMY_CHANGED')
	check(f3._shown == false, 'X4: soft events do not reshown while crosshair disabled')
end

-- X5: /cpsmart y writes ONLY CursorCenteredYPos (reposition via SoftTip) -----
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
	check((T.prints[#T.prints] or ''):find('0.4', 1, true) ~= nil, 'X5: prints new value')
	check(T.forbidden == 0, 'X5: no forbidden ConsolePort / binding / CPAPI calls')
	G.SlashCmdList.CPSMART('y 1.5')
	G.SlashCmdList.CPSMART('y 0')
	G.SlashCmdList.CPSMART('y abc')
	check(T.setCVar == 1, 'X5: out-of-range / non-numeric y rejected without CVar write')
	check(M.SetCrosshairY('0.9') == true
		and T.setCVarCalls.CursorCenteredYPos == '0.9',
		'X5: M.SetCrosshairY handle works')
end

-- X6: NO GameTooltip / tooltip frame is ever created --------------------------
do
	local T = loadMod()
	-- 0.13.0: Presentation (Smart) still creates no tooltip frame; the one
	-- GameTooltip-kind frame in the merged env is the SoftTip module's own
	-- CPSoftTipTooltip (Crosshair.lua), which Smart never touches.
	check(T.tooltipCreations == 1, 'X6: exactly one GameTooltip-kind frame (SoftTip module tooltip)')
	check(T.frames.GameTooltip == nil, 'X6: no unnamed GameTooltip frame registered')
	local tooltips, otherTooltips = 0, 0
	for _, fr in ipairs(T.createdList) do
		if fr.kind == 'GameTooltip' then
			tooltips = tooltips + 1
			if fr.name ~= 'CPSoftTipTooltip' then otherTooltips = otherTooltips + 1 end
		end
	end
	check(tooltips == 1 and otherTooltips == 0,
		'X6: the only tooltip frame is the SoftTip module CPSoftTipTooltip')
	check(FILETEXTS['Presentation.lua']:find("CreateFrame%s*%(%s*['\"]GameTooltip", 1) == nil,
		'X6: Presentation source contains no CreateFrame("GameTooltip") call')
	check(FILETEXTS['Crosshair.lua']:find('NO GameTooltip / tooltip frame', 1, true) ~= nil,
		'X6: explicit no-tooltip code comment present (Crosshair Smart section)')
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


-- Y1: extra auto/on/off selects the secure action state (no /click chaining) -
do
	local T, M = loadMod({ questItem = 'item:12345' })
	local db = M.GetDB()
	local a = T.button.attrs
	check(db.extra == 'auto', 'Y1: default extra mode is auto')
	check(a.type == 'macro' and a.useAction == false,
		'Y1: auto + resolved item + hidden bar -> macro state')
	check(a.macroItem1 == useSoft('item:12345')
		and a.macroItem1:find('/click', 1, true) == nil,
		'Y1: no /click prefix in the item macro')
	check(a.macroItem2 == '/stopspelltarget\n/use [@cursor] item:12345',
		'Y1: press-2 is unchanged')
	check(M.GetFallback() == 'item', 'Y1: fallback=item')

	G.SlashCmdList.CPEQ('extra on')
	check(db.extra == 'on' and a.type == 'action'
		and a.action == EXTRA_ACTION_DEFAULT_ID and a.macroItem1 == nil,
		'Y1: on -> always direct action, item macro removed')
	check(M.GetFallback() == 'extra-action(217)',
		'Y1: on fallback reports the action id')

	G.SlashCmdList.CPEQ('extra off')
	check(db.extra == 'off' and a.type == 'macro'
		and a.macroItem1 == useSoft('item:12345'),
		'Y1: off -> item macro, no action branch')
	check(a.action == nil and M.GetFallback() == 'item',
		'Y1: off clears the action attribute')

	-- Spell mode gets no prefix either.
	G.SlashCmdList.CPEQ('extra auto')
	G.SlashCmdList.CPEQ('spell 12345')
	check(a.macroSpell1 == castSoft('Fake AoE Spell')
		and a.macroSpell1:find('/click', 1, true) == nil,
		'Y1: spell press-1 has no /click prefix')
	check(a.macroSpell2 == '/stopspelltarget\n/cast [@cursor] Fake AoE Spell',
		'Y1: spell press-2 is unchanged')
	check(M.GetFallback() == 'spell', 'Y1: fallback=spell in spell mode')

	-- Invalid value is ignored, usage printed.
	G.SlashCmdList.CPEQ('extra bogus')
	check(db.extra == 'auto', 'Y1: invalid extra value ignored')
	check((T.prints[#T.prints] or ''):find('usage: /cpeq extra auto|on|off', 1, true) ~= nil,
		'Y1: invalid extra prints usage')

	-- Changing protected attributes is insecure: defer in combat, apply on regen.
	T.combat = true
	G.SlashCmdList.CPEQ('extra on')
	check(db.extra == 'on' and M.IsPending(), 'Y1: in-combat extra change defers')
	check(a.type == 'macro' and a.macroSpell1 == castSoft('Fake AoE Spell'),
		'Y1: no protected write while in combat')
	T.combat = false
	T.fireEvent('PLAYER_REGEN_ENABLED')
	check(a.type == 'action' and a.action == EXTRA_ACTION_DEFAULT_ID
		and not M.IsPending(), 'Y1: regen applies the deferred action state')
end

-- Y2: bindings are NEVER written; /cpsmart bind is a read-only diagnostic ---
do
	local T, M = loadMod({ noEqb = true,
		dbSeed = { bindMode = 'bind', bind = true, prevPad4 = 'CLICK Original' } })
	local db = M.GetDB()
	check(db.bindMode == 'off' and db.bind == false,
		'Y2: a stale bindMode is forced to off on load')
	check(db.prevPad4 == nil, 'Y2: stale prevPad4 is deleted on load')
	check(T.forbidden == 0, 'Y2: load wrote no binding API')
	check(#T.timers == 0, 'Y2: load scheduled no binding re-apply')

	G.SlashCmdList.CPEQ('status')
	local s = T.prints[#T.prints] or ''
	check(s:find('binding=off', 1, true) ~= nil,
		'Y2: status reports binding=off')

	-- Every argument is accepted but changes nothing.
	local writes = T.forbidden
	for _, arg in ipairs({ 'bind', 'alt', 'off', 'on', 'pad4', 'bogus', '' }) do
		G.SlashCmdList.CPEQ('bind ' .. arg)
		check(db.bindMode == 'off' and db.bind == false and db.prevPad4 == nil,
			'Y2: /cpeq bind ' .. arg .. ' leaves mode/prevPad4 untouched')
		check(T.forbidden == writes,
			'Y2: /cpeq bind ' .. arg .. ' makes no binding write')
	end
	check(#T.timers == 0, 'Y2: /cpeq bind schedules no deferred work')

	local all = table.concat(T.prints, '\n')
	check(all:find('CPEQ bind:', 1, true) ~= nil,
		'Y2: /cpeq bind prints the diagnostic')
	check(all:find('mode=off', 1, true) ~= nil, 'Y2: diag shows mode=off')
	check(all:find('button=CPEQButton', 1, true) ~= nil,
		'Y2: diag shows the button name')
	check(all:find('read-only', 1, true) ~= nil,
		'Y2: an argument confirms the command is read-only')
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
	local T, M = loadMod({ noEqb = true, hasExtraActionBar = function() return true end })
	check(M.GetItemSource() == 'fallback', 'Y4: absent EQB reports fallback source')
	check(T.button.attrs.type == 'action'
		and T.button.attrs.action == EXTRA_ACTION_DEFAULT_ID,
		'Y4: absent EQB uses the native extra action directly')
	check(T.button.attrs.macroItem1 == nil,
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
	local T, M = loadMod({ legacyDB = legacy, questItem = 'item:900' })
	-- The legacy table is never adopted by identity (that would orphan the
	-- addon's own table): its values are merged in, and OUR table stays the
	-- one the client saves.
	check(M.GetDB() ~= legacy, 'Y5: the addon keeps its own table, not the legacy one')
	check(rawget(_G, 'CPEQDB') == M.GetDB(),
		'Y5: CPEQDB points at the addon table (the saved target)')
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
		questItem = 'item:98765',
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

-- Z3: 0.11.2 P6 -- Retail slot source from the PAD4 action (no Camelot ------
-- ConsolePortGamepadBar*Slot* widgets exist on Retail 12.1.x, and the old
-- hardcoded fallback names are gone: the overlay must resolve the slot from
-- the command PAD4 actually runs.
do
	local T, M = loadMod({
		iconFrames = { 'ActionButton3' },
		pad4Action = 'ACTIONBUTTON3',
		dbSeed = { mode = 'spell', anchor = 'cursor',
			spell = { id = 12345, name = 'Fake AoE Spell' } },
		spellTexture = 777888,
	})
	local slot, src, tex, slotSource = M.GetIconState()
	check(slot == 'ActionButton3',
		'Z3: GetBindingAction(PAD4)=ACTIONBUTTON3 -> ActionButton3')
	check(slotSource == 'pad4', 'Z3: slot source tag is pad4')
	check(src == 'spell' and tex == 777888,
		'Z3: spell icon source uses the spell texture')
	check(T.iconOverlay.textures[1].path == 777888,
		'Z3: overlay texture set to the spell texture')
	check(T.iconOverlay.point[2] == G.ActionButton3,
		'Z3: overlay anchored to the discovered retail widget')
	G.SlashCmdList.CPEQ('status')
	local s = T.prints[#T.prints] or ''
	check(s:find('iconSlot=ActionButton3', 1, true) ~= nil
		and s:find('slotSource=pad4', 1, true) ~= nil,
		'Z3: status prints iconSlot + slotSource')
end

-- Z4: extra-action icon takes priority while ExtraActionButton1 is shown ----
do
	local T, M = loadMod({
		iconSlot = 'ConsolePortGamepadBar1Slot4',
		cpBindings = { PAD4 = { [''] = 'CLICK ConsolePortGamepadBar1Slot4:LeftButton' } },
		extraFrame = true, extraShown = true, extraTexture = 555666,
		hasExtraActionBar = function() return true end,
		questItem = 'item:444',
	})
	local slot, src, tex = M.GetIconState()
	check(src == 'extra' and tex == 555666,
		'Z4: auto + active extra action -> extra icon')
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
		questItem = 'item:444',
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
		questItem = 'item:98765',
		modernMouse = true,
	})
	local function tooltip()
		local tip = G.GameTooltip
		function tip:IsOwned(owner) return self.owner == owner end
		function tip:Show() self.shown = (self.shown or 0) + 1 end
		return tip
	end
	local o = T.iconOverlay
	local tip = tooltip()
	check(o and type(o._scripts.OnEnter) == 'function'
		and type(o._scripts.OnLeave) == 'function',
		'Z5: OnEnter/OnLeave installed')
	check(o.mouseMotionEnabled == true and o.mouseClickEnabled == false,
		'Z5: modern overlay receives hover without taking clicks')
	o._scripts.OnEnter(o)
	check(tip.owner == o and tip.anchor == 'ANCHOR_RIGHT',
		'Z5: tooltip owner is the overlay, ANCHOR_RIGHT')
	check(tip.itemID == 98765 and tip.shown == 1, 'Z5: item payload explicitly shown')
	o._scripts.OnLeave(o)
	check(tip.hidden == 1, 'Z5: OnLeave hides only its owned tooltip')
	tip:SetOwner({}, 'ANCHOR_LEFT')
	o._scripts.OnLeave(o)
	if o._scripts.OnHide then o._scripts.OnHide(o) end
	check(tip.hidden == 1, 'Z5: leave/hide do not close another owner tooltip')
	o._scripts.OnEnter(o)
	if o._scripts.OnHide then o._scripts.OnHide(o) end
	check(tip.hidden == 2, 'Z5: OnHide closes the overlay tooltip')
	tip:SetOwner({}, 'ANCHOR_LEFT')
	tip.SetItemByID = nil
	o._scripts.OnEnter(o)
	check(tip.owner ~= o and tip.shown == 2, 'Z5: missing item setter leaves tooltip untouched')
	function tip:SetItemByID() error('payload failed') end
	o._scripts.OnEnter(o)
	check(tip.shown == 2 and tip.hidden == 3, 'Z5: failed setter never shows and clears its own tooltip')

	local T2, M2 = loadMod({
		iconSlot = 'ConsolePortGamepadBar1Slot4',
		cpBindings = { PAD4 = { [''] = 'CLICK ConsolePortGamepadBar1Slot4:LeftButton' } },
		dbSeed = { mode = 'spell', anchor = 'cursor',
			spell = { id = 12345, name = 'Fake AoE Spell' } },
	})
	local o2 = T2.iconOverlay
	local tip2 = tooltip()
	o2._scripts.OnEnter(o2)
	check(tip2.spellID == 12345 and tip2.shown == 1, 'Z5: spell payload explicitly shown')
	check(o2.mouseEnabled == true, 'Z5: legacy overlay still receives hover')

	local T3 = loadMod({
		iconSlot = 'ConsolePortGamepadBar1Slot4',
		cpBindings = { PAD4 = { [''] = 'CLICK ConsolePortGamepadBar1Slot4:LeftButton' } },
		extraFrame = true, extraShown = true, extraActionAttr = 219,
		hasExtraActionBar = function() return true end,
	})
	local o3, tip3 = T3.iconOverlay, tooltip()
	function tip3:SetAction(id) self.actionID = id; return true end
	o3._scripts.OnEnter(o3)
	check(tip3.actionID == 219 and tip3.text == nil and tip3.shown == 1,
		'Z5: native extra action tooltip uses the resolved action slot')
	function tip3:SetAction() return false end
	o3._scripts.OnEnter(o3)
	check(tip3.text == 'Extra Action' and tip3.shown == 2,
		'Z5: native action without tooltip data uses the text fallback')
end

-- Z5a: missing texture cannot substitute a different executable payload.
do
	local T, M = loadMod({ iconSlot = 'ConsolePortGamepadBar1Slot4', questItem = 'item:123' })
	local o, tip, cd = T.iconOverlay, G.GameTooltip, T.iconCooldown
	function tip:IsOwned(owner) return self.owner == owner end
	function tip:Show() self.shown = true end
	local itemReads = 0
	G.C_Item = { GetItemCooldown = function() itemReads = itemReads + 1; return 12, 8, true end }
	M.RefreshIcon()
	check(cd._shown and itemReads == 1, 'Z5a: visible item cooldown before switching')
	o._scripts.OnEnter(o)
	tip.itemID, tip.shown = nil, nil
	G.C_Spell.GetSpellTexture = function() return nil end
	M.slash('spell 12345')
	tip:SetOwner({}, 'ANCHOR_LEFT')
	o._scripts.OnEnter(o)
	local _, source, texture = M.GetIconState()
	check(T.button.attrs.spell == 12345 and T.button.attrs.item == 'item:123',
		'Z5a: applied spell coexists with inactive item')
	check(source == 'none' and texture == nil and not o:IsShown(), 'Z5a: no substitute item icon')
	check(tip.itemID == nil and not tip.shown and tip.owner ~= o, 'Z5a: no substitute item tooltip')
	check(itemReads == 1 and not cd._shown, 'Z5a: no substitute item cooldown')
end

-- Z5b: combat slot drift cannot replace the applied tooltip or take over native hover.
do
	local T = loadMod({ iconSlot = 'ConsolePortGamepadBar1Slot4', noEqb = true,
		modelOwnerBindings = true, pad4Action = 'EXTRAACTIONBUTTON1',
		extraFrame = true, extraShown = true, extraActionAttr = 219,
		hasExtraActionBar = function() return true end })
	local o, tip, b = T.iconOverlay, G.GameTooltip, T.button
	function tip:IsOwned(owner) return self.owner == owner end
	function tip:Show() self.shown = (self.shown or 0) + 1 end
	function tip:SetAction(id) self.actionID = id end
	T.combat = true
	T.extraFrame.GetAttribute = function() return 220 end
	T.fireEvent('UPDATE_EXTRA_ACTIONBAR')
	o._scripts.OnEnter(o)
	check(b.attrs.action == 219 and b.overrides.PAD4 == b and tip.actionID == 219 and tip.shown == 1,
		'Z5b: retained PAD4 hovers the applied 219 after the live slot moves to 220')
	b:SetAttribute('state-visible', 'hide')
	local beforeHandoff = tip.hidden
	T.fireEvent('UPDATE_EXTRA_ACTIONBAR')
	check(tip.hidden == beforeHandoff + 1, 'Z5b: handoff dismisses the stale overlay-owned tooltip')
	tip:SetOwner(T.extraFrame, 'ANCHOR_LEFT')
	tip.actionID = nil
	local hidden = tip.hidden
	o._scripts.OnEnter(o)
	check(not b.overrides.PAD4 and tip.owner == T.extraFrame and tip.actionID == nil
		and tip.shown == 1 and tip.hidden == hidden,
		'Z5b: ceded PAD4 cannot show a stale payload or touch the native tooltip')
	T.combat = false
	T.fireEvent('PLAYER_REGEN_ENABLED')
	o._scripts.OnEnter(o)
	check(b.attrs.action == 220 and tip.actionID == 220 and tip.shown == 2,
		'Z5b: regen brings the overlay back in sync with the native slot')
end

-- Z6: /cpeq icon on|off toggles and persists --------------------------------
do
	local T, M = loadMod({
		iconSlot = 'ConsolePortGamepadBar1Slot4',
		cpBindings = { PAD4 = { [''] = 'CLICK ConsolePortGamepadBar1Slot4:LeftButton' } },
		questItem = 'item:321',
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
		questItem = 'item:123',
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

-- Z8a: cooldown follows the displayed payload; invalid data clears it.
do
	local T, M = loadMod({ iconSlot = 'ConsolePortGamepadBar1Slot4', questItem = 'item:123' })
	local cd = T.iconCooldown or {}
	local requested
	G.C_Item = { GetItemCooldown = function(id) requested = id; return 12, 8, true end }
	M.RefreshIcon()
	check(cd.parent == T.iconOverlay and cd.allPoints == T.iconOverlay
		and cd.template == 'CooldownFrameTemplate' and cd.mouseEnabled == false,
		'Z8a: cooldown is a click-through child bounded by the existing icon')
	check(requested == 123 and cd.timer and cd.timer[1] == 12 and cd.timer[2] == 8
		and cd._shown, 'Z8a: displayed item uses Retail item tuple')
	local starts = cd.starts
	T.iconTick()
	check(cd.starts == starts, 'Z8a: unchanged ticker sample does not restart cooldown')

	local spell = { startTime = 21, duration = 9, isEnabled = true, isActive = true, modRate = 1.5 }
	G.C_Spell.GetSpellCooldown = function(id) requested = id; return spell end
	M.slash('spell 12345')
	check(requested == 12345 and cd.timer and cd.timer[1] == 21 and cd.timer[3] == 1.5,
		'Z8a: spell replaces item timer and forwards Retail modRate')
	local protectedWrite = T.button.SetAttribute
	T.button.SetAttribute = function() error('cooldown path wrote a protected attribute') end
	T.combat = true
	spell = { startTime = 23, duration = 11, isEnabled = true, isActive = true, modRate = 1 }
	local chatCount = #T.prints
	T.fireEvent('SPELL_UPDATE_COOLDOWN')
	check(T.events.SPELL_UPDATE_COOLDOWN and cd.timer and cd.timer[1] == 23
		and #T.prints == chatCount, 'Z8a: spell cooldown event is cosmetic even in combat')
	G.issecretvalue = function(v) return v == 11 end
	T.iconTick()
	check(cd.timer == nil and cd._shown == false, 'Z8a: restricted numeric field clears without comparison')
	G.issecretvalue = nil
	T.iconTick()
	M.slash('icon off')
	check(cd.timer == nil and cd._shown == false, 'Z8a: hiding icon clears timer even in combat')
	T.button.SetAttribute = protectedWrite
end

-- Z8b: cooldown for a native action uses its stamped slot, not the icon anchor.
do
	local T, M = loadMod({ iconSlot = 'ConsolePortGamepadBar1Slot4',
		extraFrame = true, extraShown = true, extraActionAttr = 219,
		hasExtraActionBar = function() return true end })
	local cd = T.iconCooldown or {}
	local requested
	G.C_ActionBar.GetActionCooldown = function(slot)
		requested = slot
		return { startTime = 30, duration = 4, isEnabled = true, isActive = true, modRate = 1 }
	end
	T.fireEvent('ACTIONBAR_UPDATE_COOLDOWN')
	check(T.events.ACTIONBAR_UPDATE_COOLDOWN and requested == 219
		and cd.timer and cd.timer[2] == 4, 'Z8b: native action uses C_ActionBar table and stamped slot')
	T.extraFrame.GetAttribute = function() return 220 end
	T.fireEvent('ACTIONBAR_UPDATE_COOLDOWN')
	check(cd.timer == nil and cd._shown == false,
		'Z8b: changed native slot immediately clears before the overlay is restamped')
	T.extraFrame.GetAttribute = function() return 219 end
	T.iconTick()
	G.C_ActionBar.GetActionCooldown = function() error('unavailable') end
	T.iconTick()
	check(cd.timer == nil and cd._shown == false, 'Z8b: failing action API clears the previous timer')
	G.C_ActionBar.GetActionCooldown = nil
	M.RefreshIcon()
	check(cd.timer == nil and cd._shown == false, 'Z8b: missing action API leaves no timer')
end

-- Z9: 0.11.2 P6 -- 'CLICK <frame>:' command resolves to that frame ----------
do
	local T, M = loadMod({
		iconFrames = { 'RetailActionBarSlot7' },
		pad4Action = 'CLICK RetailActionBarSlot7:LeftButton',
		questItem = 'item:555',
	})
	local slot, _, _, slotSource = M.GetIconState()
	check(slot == 'RetailActionBarSlot7', 'Z9: CLICK command resolves to its frame')
	check(slotSource == 'pad4', 'Z9: CLICK resolution is reported as pad4')
end

-- Z10: 0.11.2 P6 -- ExtraActionButton1 (Actionbar.lua:39) is source 'extra' --
do
	local T, M = loadMod({
		noEqb = true, extraFrame = true, extraShown = true,
		hasExtraActionBar = function() return true end,
		extraTexture = 424242,
	})
	local slot, src, tex, slotSource = M.GetIconState()
	check(slot == 'ExtraActionButton1',
		'Z10: no PAD4 slot -> the native extra action button')
	check(slotSource == 'extra', 'Z10: slot source tag is extra')
	check(src == 'extra' and tex == 424242, 'Z10: extra icon follows the slot')
end

-- Z10a: Retail ConsolePort layout widgets take precedence and can arrive late.
if not SOURCE:find('local function refreshSmartCrossbar()', 1, true) then
	local group, cluster = 'ConsolePortGroupCrossbar_PAD4', 'CPB_PAD4'
	local T, M = loadMod({
		noEqb = true, extraFrame = true, extraShown = true, extraTexture = 424242,
		pad4Action = 'EXTRAACTIONBUTTON1', tooltip = true,
		iconFrames = { cluster, group },
	})
	local crossbar, clusterButton = G[group], G[cluster]
	crossbar.IsVisible = function() return true end
	clusterButton.IsVisible = function() return false end
	M.RefreshIcon()
	local overlay = T.iconOverlay
	check(M.GetIconState() == group and overlay.point[2] == crossbar,
		'Z10a: visible Crossbar Y beats hidden Cluster and native extra action')
	G[group], G[cluster] = nil, nil
	M.RefreshIcon()
	check(overlay.point[2] == G.ExtraActionButton1, 'Z10a: native fallback while layout is absent')

	G[cluster] = clusterButton
	clusterButton.IsVisible = function() return true end
	T.combat = true
	if T.iconTick then T.iconTick() end
	check(overlay.point[2] == G.ExtraActionButton1, 'Z10a: late Cluster cannot move the overlay in combat')
	T.combat = false
	if T.iconTick then T.iconTick() end
	check(M.GetIconState() == cluster and overlay.point[2] == clusterButton and #overlay.points == 1,
		'Z10a: late Cluster replaces native anchor on the same overlay')

	G[group] = crossbar
	local tip = G.GameTooltip
	function tip:IsOwned(owner) return self.owner == owner end
	tip:SetOwner(overlay, 'ANCHOR_RIGHT')
	local hidden = tip.hidden
	if T.iconTick then T.iconTick() end
	check(M.GetIconState() == group and overlay.point[2] == crossbar and #overlay.points == 1,
		'Z10a: late Crossbar replaces Cluster even when both are visible')
	check(tip.hidden == hidden + 1, 'Z10a: reanchor dismisses the overlay-owned tooltip')
	tip:SetOwner(clusterButton, 'ANCHOR_RIGHT')
	crossbar.IsVisible = function() return false end
	if T.iconTick then T.iconTick() end
	check(M.GetIconState() == cluster and overlay.point[2] == clusterButton,
		'Z10a: hidden Crossbar yields to visible Cluster')
	check(tip.hidden == hidden + 1, 'Z10a: reanchor leaves another owner’s tooltip alone')
else
	-- The installed Crossbar integration replaces, rather than reanchors,
	-- the floating Smart overlay over the real Retail Y widgets.
	local group, cluster = 'ConsolePortGroupCrossbar_PAD4', 'CPB_PAD4'
	local widget, provider
	local T, M = loadMod({
		modelOwnerBindings = true, iconFrames = { cluster, group },
		setup = function()
			G[group].IsVisible = function() return true end
			G[cluster].IsVisible = function() return false end
			G.ConsolePortBarManager = {
				SetSmartCrossbarPresentation = function(_, w, read) widget, provider = w, read end,
				RefreshCrossbarPresentation = function() end,
			}
		end,
	})
	M.RefreshIcon()
	local kind, id = provider()
	check(widget == G[group] and not T.iconOverlay and kind == 'item' and id == 12345,
		'Z10a: Crossbar owns the rendered slot; Smart publishes the applied item')
	G[group].IsVisible = function() return false end
	G[cluster].IsVisible = function() return true end
	M.RefreshIcon()
	check(widget == G[cluster] and not T.iconOverlay, 'Z10a: hidden Crossbar yields to visible Cluster')
	T.button:SetAttribute('state-visible', 'hide')
	check(provider() == nil, 'Z10a: native handoff stops Smart presentation')
	G.ConsolePortBarManager = nil
end

-- Z11: 0.11.2 P6 -- GetActionInfo scan finds the extra action on a real bar --
do
	local T, M = loadMod({
		noEqb = true,
		pad4Action = 'NONE',
		actionScan = { [37] = { 'action', 217 } },
		iconFrames = { 'MultiBarRightButton1' },
		extraTexture = 777,
	})
	local slot, _, _, slotSource = M.GetIconState()
	check(slot == 'MultiBarRightButton1',
		'Z11: slot scan maps slot 37 to MultiBarRightButton1')
	check(slotSource == 'scan', 'Z11: slot source tag is scan')
end

-- Z12: 0.11.2 P6 -- no source at all stays missing (no guessing) -------------
do
	local T, M = loadMod({
		noEqb = true, pad4Action = 'CLICK NowhereAtAll:LeftButton',
		actionScan = { [5] = { 'action', 999 } },
	})
	local slot, src, slotSource
	slot, src, _, slotSource = M.GetIconState()
	check(slot == nil and src == 'none',
		'Z12: unknown command + unknown action -> iconSlot=missing')
	check(T.iconOverlay == nil, 'Z12: no overlay frame is created')
	G.SlashCmdList.CPEQ('status')
	local s = T.prints[#T.prints] or ''
	check(s:find('iconSlot=missing', 1, true) ~= nil
		and s:find('slotSource=none', 1, true) ~= nil,
		'Z12: status reports iconSlot=missing / slotSource=none')
end

-- AA (0.13.0 merged): SoftTip is the Crosshair module in this same addon,
-- so the crosshair is ALWAYS shared from load (no own CPEQCrosshairFrame,
-- no late adopt). Claims are observed on the real CPSoftTip API state
-- (AcquiredOwners / CPSoftTipFrame), and effective visibility is
-- SmartXhair AND SoftTipVisible (Crosshair.lua ApplyVisibility gate).
local function softOwners(T)
	return G.CPSoftTip and G.CPSoftTip.AcquiredOwners or {}
end
local function fireSoftLoaded(T)
	local f = T.frames.CPSoftTipFrame
	if f and f._scripts.OnEvent then
		f._scripts.OnEvent(f, 'ADDON_LOADED', 'ConsolePort_SmartExtraButton')
	end
end
local function softFrameShown(T)
	local f = T.frames.CPSoftTipFrame
	return f ~= nil and f:IsShown() == true
end

-- AA1: merged load -> shared crosshair from the start -------------------------
do
	local T, M = loadMod()
	check(T.crosshairFrame == nil,
		'AA1: merged SoftTip present -> no CPEQCrosshairFrame is created')
	check(M.IsCrosshairShared() == true, 'AA1: IsCrosshairShared is true')
	check(softOwners(T)['ConsolePort_SmartExtraButton'] == true,
		'AA1: Smart claim key registered in SoftTip at load')
	check(softFrameShown(T), 'AA1: shared crosshair frame shown at load')
	G.SlashCmdList.CPSMART('status')
	local s = T.prints[#T.prints] or ''
	check(s:find('crosshair=shared(SoftTip)', 1, true) ~= nil,
		'AA1: /cpsmart status reports crosshair=shared(SoftTip)')
	check(M.Diag():find('crosshair=shared(SoftTip)', 1, true) ~= nil,
		'AA1: diag reports crosshair=shared(SoftTip)')
end

-- AA2: SoftTip claims coexist (SELF + Smart) ----------------------------------
do
	local T, M = loadMod({ softTip = true })
	fireSoftLoaded(T)
	check(T.crosshairFrame == nil,
		'AA2: SoftTip present -> no CPEQCrosshairFrame is created')
	check(G.CPSoftTip.OwnerCount() == 2,
		'AA2: both SoftTip self-claim and Smart claim are held')
	check(softOwners(T)['ConsolePort_SoftTip'] == true
		and softOwners(T)['ConsolePort_SmartExtraButton'] == true,
		'AA2: both owner keys registered')
end

-- AA3: replacing _G.CPSoftTip after load does NOT re-adopt (same-module call) --
do
	local T, M = loadMod()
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
	T.fireEvent('ADDON_LOADED', 'ConsolePort_SmartExtraButton')
	check(#api.acquireCalls == 0,
		'AA3: late external CPSoftTip is not adopted (same-module SoftTip already mounted)')
	check(M.IsCrosshairShared() == true,
		'AA3: shared mode stays with the merged module')
	check(T.crosshairFrame == nil,
		'AA3: still no own crosshair frame after late replacement')
end

-- AA4: SmartXhair toggling releases/re-acquires and gates visibility ----------
do
	local T, M = loadMod({ softTip = true })
	fireSoftLoaded(T)
	G.SlashCmdList.CPSMART('xhair off')
	check(M.GetDB().xhair == false, 'AA4: xhair off persists false')
	check(softOwners(T)['ConsolePort_SmartExtraButton'] == nil,
		'AA4: xhair off releases the Smart claim key')
	check(not softFrameShown(T),
		'AA4: effective crosshair hides while SmartXhair=false (AND gate)')
	G.SlashCmdList.CPSMART('xhair on')
	check(M.GetDB().xhair == true, 'AA4: xhair on persists true')
	check(softOwners(T)['ConsolePort_SmartExtraButton'] == true,
		'AA4: xhair on re-acquires the Smart claim')
	check(softFrameShown(T), 'AA4: crosshair shown again after xhair on')
	check(M.SetCrosshairEnabled(false) == false
		and softOwners(T)['ConsolePort_SmartExtraButton'] == nil,
		'AA4: M.SetCrosshairEnabled(false) releases in shared mode')
	check(M.SetCrosshairEnabled(true) == true
		and softOwners(T)['ConsolePort_SmartExtraButton'] == true,
		'AA4: M.SetCrosshairEnabled(true) re-acquires in shared mode')
end

-- AA5: soft events in shared mode do not touch a local texture ----------------
do
	local T, M = loadMod({
		softTip = true,
		units = { softenemy = { exists = true, guid = true } },
		reactions = { softenemy = 2 },
	})
	check(T.crosshairFrame == nil, 'AA5: no local frame in shared mode')
	T.fireEvent('PLAYER_SOFT_ENEMY_CHANGED')
	check(T.crosshairFrame == nil,
		'AA5: shared mode leaves crosshair recoloring to the SoftTip module')
	check(T.forbidden == 0, 'AA5: no forbidden APIs in shared mode')
end

-- AA6: a persisted xhair=false install does not acquire at load ---------------
do
	local T, M = loadMod({ softTip = true, dbSeed = { mode = 'item', xhair = false } })
	fireSoftLoaded(T)
	check(M.GetDB().xhair == false, 'AA6: persisted xhair=false kept')
	check(softOwners(T)['ConsolePort_SmartExtraButton'] == nil,
		'AA6: merged mode does not acquire the Smart claim while xhair=false')
end


-- AB1: the source contains NO GLOBAL binding-write calls (0.9.0 safety rule) --
do
	-- Patterns are built from pieces so this test file itself stays readable.
	local API = {
		'Set' .. 'Binding', 'Set' .. 'BindingClick',
		'Save' .. 'Bindings', 'Set' .. 'OverrideBindingClick',
		'Set' .. 'OverrideBinding', 'Clear' .. 'OverrideBindings',
		'Get' .. 'CurrentBindingSet',
	}
	-- 0.11.0 approved exception: the FRAME METHOD `<frame>:SetBindingClick(...)`
	-- (ExtraQuestButton pattern) registers a key on the frame's own binding set
	-- only; it is not a binding write and never reaches the saved set. Scrub the
	-- approved method form first, then every remaining occurrence would be a
	-- GLOBAL call and must be absent.
	local scrubbed = SOURCE:gsub('[:%.]%s*' .. 'Set' .. 'BindingClick%s*%(',
		'FRAME_METHOD(')
	local methodCalls = 0
	for _ in SOURCE:gmatch('[:%.]%s*' .. 'Set' .. 'BindingClick%s*%(') do
		methodCalls = methodCalls + 1
	end
	check(methodCalls >= 1,
		'AB1: the snippet uses the owner frame method SetBindingClick')
	for _, name in ipairs(API) do
		check(scrubbed:find(name .. '%s*%(') == nil,
			'AB1: source has no global ' .. name .. ' call')
	end
	check(SOURCE:find('hooksecurefunc%s*%(%s*[\'"]Set' .. 'OverrideBinding') == nil,
		'AB1: source installs no binding-write hook')
end

-- AB2: loading and all binding-related events write no bindings --------------
do
	local T = loadMod()
	check(T.hooks.SetOverrideBindingClick == nil and T.hooks.SetOverrideBinding == nil,
		'AB2: no binding hooks installed at load')
	local writes = T.forbidden
	for _, ev in ipairs({ 'PLAYER_ENTERING_WORLD', 'ZONE_CHANGED',
		'ZONE_CHANGED_NEW_AREA', 'PLAYER_REGEN_ENABLED', 'PLAYER_LOGIN' }) do
		T.fireEvent(ev)
		T.runTimers()
	end
	T.fireEvent('ADDON_LOADED', 'ConsolePort')
	T.runTimers()
	check(T.forbidden == writes, 'AB2: events wrote no binding API')
	check(#T.timers == 0, 'AB2: events scheduled no deferred binding work')
end

-- AB3: write handles are gone from the public surface -------------------------
do
	local _, M = loadMod()
	check(M.GetBindingKey == nil, 'AB3: M.GetBindingKey (write path) removed')
	check(M.ReapplyBinding == nil, 'AB3: M.ReapplyBinding (write path) removed')
	check(type(M.BindingDiag) == 'function' and type(M.BindingMatch) == 'function',
		'AB3: read-only binding diagnostics remain')
end

-- AB4: /cpsmart bind diagnostic shows PAD4, ALT-PAD4, mode, button ------------
do
	local T, M = loadMod({
		pad4Action = 'CLICK ConsolePortGamepadBar1Slot4:LeftButton',
		altBindingAction = 'CLICK SomethingElse',
	})
	G.SlashCmdList.CPSMART('bind')
	local s = T.M.BindingDiag()
	check(s:find('mode=off', 1, true) ~= nil, 'AB4: diag shows mode=off')
	check(s:find('key=PAD4', 1, true) ~= nil, 'AB4: diag shows the PAD4 key')
	check(s:find('action=CLICK ConsolePortGamepadBar1Slot4:LeftButton', 1, true) ~= nil,
		'AB4: diag shows the live PAD4 action')
	check(s:find('altAction=CLICK SomethingElse', 1, true) ~= nil,
		'AB4: diag shows the live ALT-PAD4 action')
	check(s:find('button=CPEQButton', 1, true) ~= nil,
		'AB4: diag shows the button name')
	check(s:find('hint=', 1, true) ~= nil, 'AB4: diag prints a hint')
	check(T.forbidden == 0, 'AB4: the diagnostic wrote no binding')
end

-- AB5: match classification is read-only text comparison ----------------------
do
	local _, M = loadMod()
	check(M.BindingMatch('CLICK CPEQButton:LeftButton') == 'yes',
		'AB5: match accepts CLICK <button>:LeftButton')
	check(M.BindingMatch('CPEQButton') == 'yes',
		'AB5: match accepts a bare button action')
	check(M.BindingMatch('CLICK Other') == 'no', 'AB5: match rejects others')
	check(M.BindingMatch(nil) == 'unknown', 'AB5: match reports unknown')
end

-- AB6: missing binding read APIs degrade to action=none, never error ---------
do
	local T = loadMod()
	G.GetBindingAction = nil
	local ok, s = pcall(T.M.BindingDiag)
	check(ok and type(s) == 'string' and s:find('action=none', 1, true) ~= nil,
		'AB6: missing GetBindingAction degrades to action=none')
	check(s:find('altAction=none', 1, true) ~= nil,
		'AB6: missing ALT-PAD4 read degrades to none')
end

-- AB7: 0.11.0 secure snippet + state driver + direct item/spell attributes ----
-- (ExtraQuestButton pattern: addon.lua:23-58 / :97-130 / :234-246)
do
	local T, M = loadMod({ questItem = 'item:987654' })
	local b = T.button

	-- (a) the template combination MUST carry the secure attribute handler,
	-- otherwise '_onattributechanged' is never executed.
	check(b and type(b.template) == 'string'
		and b.template:find('SecureHandlerAttributeTemplate', 1, true) ~= nil,
		'AB7: template combination includes SecureHandlerAttributeTemplate')
	check(b.template:find('SecureHandlerStateTemplate', 1, true) ~= nil,
		'AB7: template combination includes SecureHandlerStateTemplate')

	-- (b) the snippet is stamped and has the required content.
	local handler = b.attrs._onattributechanged
	check(type(handler) == 'string',
		'AB7: _onattributechanged holds the formatted snippet')
	check(handler:find('ClearBindings', 1, true) ~= nil,
		'AB7: snippet calls the frame method ClearBindings')
	check(handler:find(':SetBindingClick(', 1, true) ~= nil,
		'AB7: snippet calls the frame method SetBindingClick')
	check(handler:find('GetBindingKey(', 1, true) ~= nil,
		'AB7: snippet resolves the key with GetBindingKey')
	check(handler:find('%q', 1, true) == nil,
		'AB7: the %s placeholder was formatted with the resolved command')
	check(type(M.AttributeHandler) == 'string'
		and M.AttributeHandler:find('%q', 1, true) ~= nil,
		'AB7: the raw snippet template is exposed as M.AttributeHandler')

	-- RestrictedExecution.lua:120-131 refuses these in a snippet body.
	check(handler:find('function', 1, true) == nil,
		'AB7: restricted snippet body contains no function keyword')
	check(handler:find('[{}]') == nil,
		'AB7: restricted snippet body contains no table braces')

	-- (c) state driver registration.
	local drv
	for _, d in ipairs(T.stateDrivers) do
		if d.state == 'visible' then drv = d; break end
	end
	check(drv ~= nil and drv.frame == b, 'AB7: a visible state driver targets our button')
	check(drv ~= nil and drv.conditions == '[extrabar][petbattle] hide; show',
		'AB7: default PAD4 key registers [extrabar][petbattle] hide; show')
	check(M.GetStateDriver() == '[extrabar][petbattle] hide; show',
		'AB7: the active driver is reported')

	-- (d) the GLOBAL binding writers are absent from the source.
	for _, name in ipairs({ 'SetBinding(', 'SaveBindings(',
		'SetOverrideBindingClick(' }) do
		check(SOURCE:find(name, 1, true) == nil,
			'AB7: source contains no global ' .. name)
	end

	-- (e) direct secure attributes, no '/click' chain.
	check(b.attrs.item == 'item:987654',
		"AB7: item is set directly as SetAttribute('item', 'item:<id>')")
	check(b.attrs.spell == nil,
		'AB7: no spell attribute while a quest item is resolved')
	check(b.attrs.type == 'macro',
		"AB7: the two-press macro pipeline still owns type='macro'")
end

-- AB8: the snippet actually runs -- shown binds, hidden releases -------------
do
	local T, M = loadMod({ questItem = 'item:987654' })
	local handler = T.button.attrs._onattributechanged
	check(type(handler) == 'string', 'AB8: formatted snippet available')

	local calls = {}
	local mock = {
		_attrs = { item = 'item:987654', ['state-visible'] = 'show' },
		_shown = true,
	}
	function mock:GetName() return 'CPEQButton' end
	function mock:GetAttribute(k) return self._attrs[k] end
	function mock:SetAttribute(k, v) self._attrs[k] = v end
	function mock:Show() self._shown = true end
	function mock:Hide() self._shown = false end
	function mock:IsShown() return self._shown end
	function mock:ClearBindings() calls[#calls + 1] = 'clear' end
	function mock:SetBindingClick(priority, key, frame, mouse)
		calls[#calls + 1] = ('bind:%s:%s:%s:%s'):format(tostring(priority),
			tostring(key), frame == mock and 'self' or 'other', tostring(mouse))
	end
	G.GetBindingKey = function(cmd)
		if cmd == 'EXTRAACTIONBUTTON1' then return 'PAD4', 'ALT-PAD4' end
		return nil
	end
	-- self / name / value are locals injected like the secure handler does.
	local run = assert(loadchunk(
		'local self, name, value = ...\n' .. handler, 'CPEQ_snippet'))

	run(mock, 'state-visible', 'show')
	check(mock._shown == true, 'AB8: state-visible=show keeps the button shown')
	check(#calls == 2 and calls[1] == 'clear'
		and calls[2] == 'bind:true:PAD4:self:LeftButton',
		'AB8: shown -> ClearBindings then SetBindingClick for configured PAD4 on ourselves')

	calls = {}
	mock._attrs['state-visible'] = 'hide'
	run(mock, 'state-visible', 'hide')
	check(mock._shown == false, 'AB8: state-visible=hide hides the button')
	check(#calls == 1 and calls[1] == 'clear',
		'AB8: hidden -> ClearBindings only, the key falls back to its own binding')

	calls = {}
	mock._attrs['state-visible'] = 'show'
	mock._attrs.item = nil
	run(mock, 'item', nil)
	check(mock._shown == false, 'AB8: losing the item hides the button')
	check(#calls == 1 and calls[1] == 'clear',
		'AB8: no item -> ClearBindings, Y returns to the native extra action')
end

-- Integration: run the installed ConsolePort layer snippets against the addon.
-- CONSOLEPORT_LAYERS points to ConsolePort/Controller/Layers.lua on Miriam.
local layersFile = os.getenv('CONSOLEPORT_LAYERS')
if layersFile then
	local file = assert(io.open(layersFile, 'r'))
	local source = file:read('*a')
	file:close()
	local snippets, effective = {}, {}
	local layers = {}
	function layers:GetAttribute(name) return snippets[name] and name end
	function layers:RunAttribute(name, ...) return assert(snippets[name])(...) end
	function layers:SetBindingClick(priority, key, target, mouse)
		effective[key] = { priority = priority, target = target, mouse = mouse }
	end
	function layers:ClearBinding(key) effective[key] = nil end
	local env = {
		ALIAS = {}, CLAIMS = {}, LIVE = {}, LEVEL_NAV = 3,
		LEVELS = { BASE = 1, OVERRIDE = 2, NAV = 3, MODAL = 4 },
		newtable = function(...) return { ... } end, tremove = table.remove,
	}
	setmetatable(env, { __index = G })
	for _, name in ipairs({ 'Claim', 'Release', 'Resolve' }) do
		local body = assert(source:match('\n%s+' .. name .. ' = %[%[(.-)%]%]'))
		body = body:gsub("self::(%w+)%(", "self:RunAttribute('%1', ")
		snippets[name] = setfenv(assert(loadchunk('local self = ...\n'
			.. 'return function(...)\n' .. body .. '\nend')), env)(layers)
	end
	local function crossbar()
		layers:RunAttribute('Claim', 'row', 'BASE', 'PAD4', 'click',
			'ConsolePortGroupCrossbar_PAD4', 'ControllerInput')
	end
	local function target()
		local binding = effective.PAD4
		return binding and (binding.target .. ':' .. binding.mouse)
	end
	crossbar()
	local T, M = loadMod({ questItem = 'item:34669', cpLayers = layers, modelOwnerBindings = true })
	local button = T.button
	local function show(state) button:SetAttribute('state-visible', state) end
	show('show')
	check(target() == 'CPEQButton:LeftButton', 'AB8 CP: displayed quest item wins over Crossbar')
	layers:RunAttribute('Release', 'row', 'PAD4')
	crossbar()
	check(target() == 'CPEQButton:LeftButton', 'AB8 CP: Crossbar refresh preserves the claim')
	layers:RunAttribute('Claim', 'menu', 'MODAL', 'PAD4', 'click', 'Menu', 'LeftButton')
	check(target() == 'Menu:LeftButton' and effective.PAD4.priority, 'AB8 CP: modal still wins')
	layers:RunAttribute('Release', 'menu', 'PAD4')
	check(target() == 'CPEQButton:LeftButton', 'AB8 CP: modal release restores the quest item')
	for _, reason in ipairs({ 'extrabar', 'petbattle' }) do
		show('hide')
		check(target() == 'ConsolePortGroupCrossbar_PAD4:ControllerInput' and not button:IsShown(),
			'AB8 CP: hands off to Crossbar during ' .. reason)
		show('show')
		check(target() == 'CPEQButton:LeftButton', 'AB8 CP: reclaims after ' .. reason)
	end
	M.GetDB().bindParent = 'off'
	M.UpdateBinding()
	check(target() == 'ConsolePortGroupCrossbar_PAD4:ControllerInput', 'AB8 CP: off releases the claim')
end

-- AB9: item vs spell attributes follow the resolved target -------------------
do
	local T, M = loadMod({ questItem = 'item:12345' })
	check(T.button.attrs.item == 'item:12345' and T.button.attrs.spell == nil,
		'AB9: quest item mode -> item set, spell nil')
	check(T.button.attrs.macroItem1 == useSoft('item:12345'),
		'AB9: the press-1 /use body is unchanged')

	local T2, M2 = loadMod({ noEqb = true,
		dbSeed = { mode = 'spell', spell = { id = 4242, name = 'Fake AoE Spell' } } })
	local a2 = T2.button.attrs
	check(a2.spell == 4242, "AB9: spell mode sets the direct spell=<spellID> attribute")
	check(a2.item == nil, 'AB9: spell mode clears the item attribute')
	check(a2.type == 'macro' and a2.macroSpell1 == castSoft('Fake AoE Spell'),
		'AB9: spell mode keeps the press-1/press-2 macro pipeline')
end

-- AB10: /cpsmart bind pad4|alt|off only picks the borrowed key --------------
do
	local T, M = loadMod({ questItem = 'item:987654' })
	G.GetBindingKey = function(cmd)
		if cmd == 'EXTRAACTIONBUTTON1' then return 'PAD4', 'ALT-PAD4' end
	end
	local db = M.GetDB()
	check(db.bindParent == 'PAD4', 'AB10: default bindParent is PAD4')
	check(T.stateDrivers[1]
		and T.stateDrivers[1].conditions == '[extrabar][petbattle] hide; show',
		'AB10: PAD4 key -> the extrabar-aware driver')

	G.SlashCmdList.CPSMART('bind alt')
	check(db.bindParent == 'ALT-PAD4' and db.bindMode == 'off' and db.bind == false,
		'AB10: bind alt -> ALT-PAD4, saved-binding mode untouched')
	check(M.GetStateDriver() == '[petbattle] hide; show',
		'AB10: a non-PAD4 key -> [petbattle] hide; show only')

	G.SlashCmdList.CPSMART('bind off')
	check(db.bindParent == 'off'
		and M.GetStateDriver() == nil
		and T.button.attrs._onattributechanged == nil,
		'AB10: bind off drops the snippet and the state driver')
	check(T.button._shown == true,
		'AB10: with the snippet off the button is kept shown (legacy setup)')

	G.SlashCmdList.CPSMART('bind pad4')
	check(db.bindParent == 'PAD4'
		and M.GetStateDriver() == '[extrabar][petbattle] hide; show'
		and type(T.button.attrs._onattributechanged) == 'string',
		'AB10: bind pad4 restores the snippet and the extrabar driver')

	local all = table.concat(T.prints, '\n')
	check(all:find('read-only', 1, true) ~= nil,
		'AB10: every bind reply says saved bindings stay read-only')
	check(all:find('CPEQ bind:', 1, true) ~= nil,
		'AB10: every bind reply prints the diagnostic')
	check(T.forbidden == 0,
		'AB10: /cpsmart bind never calls a binding-write API')
end


-- AB11: dropping the handler must first release its frame-owned override.
for _, transition in ipairs({ 'off', 'unresolvable', 'combat off' }) do
	local T, M = loadMod({ questItem = 'item:987654', modelOwnerBindings = true })
	local b = T.button
	check(b.overrides.PAD4 == b, 'AB11: visible owner borrows PAD4 before ' .. transition)
	if transition == 'unresolvable' then
		G.GetBindingKey = function() return nil end
		M.UpdateBinding()
	else
		T.combat = transition == 'combat off'
		G.SlashCmdList.CPSMART('bind off')
		if T.combat then
			check(M.IsPendingBind() and b.overrides.PAD4 == b,
				'AB11: in combat the override remains until regen')
			T.combat = false
			T.fireEvent('PLAYER_REGEN_ENABLED')
		end
	end
	check(next(b.overrides) == nil, 'AB11: no stale frame override after ' .. transition)
	check(b.attrs._onattributechanged == nil and M.GetStateDriver() == nil,
		'AB11: handler and driver gone after ' .. transition)
end

-- Simulate the custom visibility driver hiding the button before bind off.
for _, combat in ipairs({ false, true }) do
	local T, M = loadMod({ questItem = 'item:987654', modelOwnerBindings = true })
	local b = T.button
	b:SetAttribute('state-visible', 'hide')
	check(not b:IsShown(), 'AB11: driver hide before bind off')
	local unregisterCount = #T.stateUnregister
	T.combat = combat
	G.SlashCmdList.CPSMART('bind off')
	if combat then
		check(M.IsPendingBind() and not b:IsShown() and b.attrs['state-visible'] == 'hide'
			and b.attrs._onattributechanged ~= nil and #T.stateUnregister == unregisterCount,
			'AB11: hidden bind off defers driver removal and visibility until regen')
		T.combat = false
		T.fireEvent('PLAYER_REGEN_ENABLED')
	end
	check(not M.IsPendingBind() and #T.stateUnregister == unregisterCount + 1
		and b.attrs._onattributechanged == nil and b.attrs['state-visible'] == nil
		and b:IsShown() and next(b.overrides) == nil,
		'AB11: bind off restores the hidden manual button (combat=' .. tostring(combat) .. ')')
end

-- AB12: a command shared by both keys may only lend the selected key.
do
	local T, M = loadMod({ questItem = 'item:987654', modelOwnerBindings = true,
		bindingAction = 'EXTRAACTIONBUTTON1' })
	local b = T.button
	G.GetBindingKey = function(command)
		if command == 'EXTRAACTIONBUTTON1' then return 'PAD4', 'ALT-PAD4' end
	end
	M.UpdateBinding()
	check(b.overrides.PAD4 == b and b.overrides['ALT-PAD4'] == nil,
		'AB12: default borrows only PAD4 when both keys share a command')
	G.SlashCmdList.CPSMART('bind alt')
	check(b.overrides.PAD4 == nil and b.overrides['ALT-PAD4'] == b,
		'AB12: alt borrows only ALT-PAD4, including in reverse lookup slot two')
	b:SetAttribute('state-visible', 'hide')
	check(next(b.overrides) == nil, 'AB12: secure driver hide releases the borrowed key')
	b:SetAttribute('state-visible', 'show')
	G.GetBindingKey = function(command)
		if command == 'EXTRAACTIONBUTTON1' then return 'PAD4' end
	end
	M.UpdateBinding()
	check(next(b.overrides) == nil and M.GetStateDriver() == nil,
		'AB12: an alt lookup that only returns PAD4 must not borrow it')
end

-- AB13: an empty but shown native bar must not steal Y.
do
	local active = false
	local T, M = loadMod({ noEqb = true, modelOwnerBindings = true,
		extraParentShown = true, extraFrame = true, extraShown = true,
		hasExtraActionBar = function() return active end,
		legacyHasExtraActionBar = function() return true end,
		zoneAbilities = { { spellID = 4242, name = 'Fake AoE Spell' } },
		dbSeed = { mode = 'spell', spell = { id = 4242, name = 'Fake AoE Spell' } } })
	local b = T.button
	check(G.ExtraActionBarFrame:IsShown() and G.ExtraActionButton1:IsShown(),
		'AB13: empty native parent and child are both shown')
	check(b.attrs.type == 'macro' and b.attrs.spell == 4242 and b.overrides.PAD4 == b,
		'AB13: API false overrides both shown frames and the legacy true result')
	active = true
	G.HasExtraActionBar = function() return false end
	T.extraFrame.shown = false
	b:SetAttribute('state-visible', 'hide') -- model the registered [extrabar] driver
	T.fireEvent('UPDATE_EXTRA_ACTIONBAR')
	check(b.attrs.type == 'action', 'AB13: event restamps manual state for a real extra')
	check(M.GetStateDriver() == '[extrabar][petbattle] hide; show'
		and not b:IsShown() and next(b.overrides) == nil,
		'AB13: secure driver hands PAD4 back for a real extra')
	active = false
	T.extraFrame.shown = true
	b:SetAttribute('state-visible', 'show')
	T.fireEvent('UPDATE_EXTRA_ACTIONBAR')
	check(b.attrs.type == 'macro' and b.attrs.spell == 4242 and b.overrides.PAD4 == b,
		'AB13: event restores manual spell without waiting for another event')
	G.SlashCmdList.CPSMART('next') -- select the discovered spell
	T.fireEvent('UPDATE_EXTRA_ACTIONBAR')
	check(b.attrs.type == 'macro' and b.attrs.spell == 4242 and b.overrides.PAD4 == b,
		'AB13: selected spell candidate keeps PAD4 with the empty visible native bar')
end

-- AB14: an unavailable presence API never makes shown frames authoritative.
do
	local T = loadMod({ questItem = 'item:12345', extraParentShown = true,
		extraFrame = true, extraShown = true })
	check(T.button.attrs.type == 'macro', 'AB14: no presence API does not trust shown frames')
	G.C_ActionBar = { HasExtraActionBar = function() error('unavailable') end }
	G.HasExtraActionBar = function() return true end
	T.fireEvent('UPDATE_EXTRA_ACTIONBAR')
	check(T.button.attrs.type == 'action', 'AB14: unusable modern API falls back to legacy presence')
end

-- AC: press-1 castmode soft (default) / aim --------------------------------
do
	local T, M = loadMod({ questItem = 'item:12345' })
	local db = M.GetDB()
	check(db.castmode == 'soft', 'AC: default castmode is soft')
	check(M.Version == '0.13.18', 'AC: version is 0.13.18')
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
	check(s:find('macro1=/cast [@target,harm,exists,nodead]', 1, true) ~= nil,
		'AC: status prints the first macro1 line (no /click prefix)')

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
		questItem = 'item:12345' })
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
		questItem = 'item:1',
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


-- AE1: fresh install -> exactly two global macros with exact name/icon/body ----
do
	local T, M = loadMod()
	check(T.macroCreates == 2, 'AE1: fresh load creates exactly 2 macros')
	check(#T.macroCreateCalls == 2, 'AE1: two CreateMacro calls recorded')
	local byName = {}
	for _, c in ipairs(T.macroCreateCalls) do byName[c.name] = c end
	local y, clr = byName.CPEQ_Y, byName.CPEQ_Clear
	check(y ~= nil and y.icon == 'INV_Misc_QuestionMark' and y.body == '#showtooltip\n/click CPEQButton'
		and y.perCharacter == false,
		'AE1: CPEQ_Y exact icon/body/perCharacter=false (global macro)')
	check(clr ~= nil and clr.icon == 'Spell_Shadow_MindBlink'
		and clr.body == '#showtooltip\n/cleartarget' and clr.perCharacter == false,
		'AE1: CPEQ_Clear exact icon/body/perCharacter=false (global macro)')
	check(M.GetMacroStatus('CPEQ_Y') == 'created'
		and M.GetMacroStatus('CPEQ_Clear') == 'created',
		'AE1: both creation statuses are created')
	check(T.macroEdits == 0 and T.macroDeletes == 0,
		'AE1: no EditMacro / DeleteMacro call')
end

-- AE2: pre-existing macros are preserved byte-for-byte -----------------------
do
	local yBody = '/click MyButton\n/say hi'
	local cBody = '/cleartarget\n/clearfocus'
	local T, M = loadMod({ macros = {
		CPEQ_Y = { icon = 'MY_ICON', body = yBody },
		CPEQ_Clear = { icon = 'MY_CLEAR', body = cBody },
	} })
	check(T.macroCreates == 0, 'AE2: existing macros -> zero CreateMacro calls')
	check(M.GetMacroStatus('CPEQ_Y') == 'exists'
		and M.GetMacroStatus('CPEQ_Clear') == 'exists',
		'AE2: both statuses report exists')
	check(T.macroStore.CPEQ_Y.icon == 'MY_ICON'
		and T.macroStore.CPEQ_Y.body == yBody,
		'AE2: CPEQ_Y user icon/body untouched')
	check(T.macroStore.CPEQ_Clear.icon == 'MY_CLEAR'
		and T.macroStore.CPEQ_Clear.body == cBody,
		'AE2: CPEQ_Clear user icon/body untouched')
	check(T.macroEdits == 0 and T.macroDeletes == 0,
		'AE2: no edit/delete of an existing macro')
end

-- AE3: mixed state -> only the missing macro is created ----------------------
do
	local T, M = loadMod({ macros = {
		CPEQ_Y = { icon = 'KEEP', body = '/click KEEP' },
	} })
	check(T.macroCreates == 1, 'AE3: only the missing macro is created')
	check(T.macroCreateCalls[1] and T.macroCreateCalls[1].name == 'CPEQ_Clear',
		'AE3: CPEQ_Clear is the created one')
	check(M.GetMacroStatus('CPEQ_Y') == 'exists'
		and M.GetMacroStatus('CPEQ_Clear') == 'created',
		'AE3: statuses are independent per macro')
end

-- AE4: CreateMacro failure -> pcall, one warning, no retry loop --------------
do
	local T, M = loadMod({ macroCreateFail = 'CPEQ_Y' })
	check(M.GetMacroStatus('CPEQ_Y') == 'failed', 'AE4: failed macro status=failed')
	check(M.GetMacroStatus('CPEQ_Clear') == 'created',
		'AE4: the other macro is still created')
	local function warnings()
		local n = 0
		for _, s in ipairs(T.prints) do
			if s:find('could not create macro CPEQ_Y', 1, true) then n = n + 1 end
		end
		return n
	end
	check(warnings() == 1, 'AE4: exactly one chat warning for the failure')
	check(#T.timers == 0, 'AE4: no retry timer scheduled')
	T.fireEvent('PLAYER_LOGIN')
	T.fireEvent('ADDON_LOADED', 'ConsolePort_SmartExtraButton')
	check(T.macroCreates == 2 and warnings() == 1,
		'AE4: login/ADDON_LOADED do not retry or re-warn')
end

-- AE5: /cpsmart status adds the two creation-status lines -------------------
do
	local T = loadMod()
	G.SlashCmdList.CPSMART('status')
	local s = T.prints[#T.prints] or ''
	check(s:find('\nCPEQ_Y=created', 1, true) ~= nil,
		'AE5: status prints CPEQ_Y=created')
	check(s:find('\nCPEQ_Clear=created', 1, true) ~= nil,
		'AE5: status prints CPEQ_Clear=created')

	local T2 = loadMod({ macros = {
		CPEQ_Y = { icon = 'I', body = '/x' },
		CPEQ_Clear = { icon = 'J', body = '/y' },
	} })
	G.SlashCmdList.CPSMART('status')
	local s2 = T2.prints[#T2.prints] or ''
	check(s2:find('\nCPEQ_Y=exists', 1, true) ~= nil
		and s2:find('\nCPEQ_Clear=exists', 1, true) ~= nil,
		'AE5: status prints exists for pre-existing macros')

	local T3 = loadMod({ macroCreateFail = true })
	G.SlashCmdList.CPSMART('status')
	local s3 = T3.prints[#T3.prints] or ''
	check(s3:find('\nCPEQ_Y=failed', 1, true) ~= nil
		and s3:find('\nCPEQ_Clear=failed', 1, true) ~= nil,
		'AE5: status prints failed when CreateMacro fails')
end

-- AE6: /cpsmart macros is a read-only name/icon/body summary ----------------
do
	local T = loadMod()
	G.SlashCmdList.CPSMART('macros')
	local a = T.prints[#T.prints - 1] or ''
	local b = T.prints[#T.prints] or ''
	check(a:find('name=CPEQ_Y', 1, true) ~= nil
		and a:find('icon=INV_Misc_QuestionMark', 1, true) ~= nil
		and a:find('body=#showtooltip', 1, true) ~= nil,
		'AE6: macros prints CPEQ_Y name/icon/body')
	check(b:find('name=CPEQ_Clear', 1, true) ~= nil
		and b:find('icon=Spell_Shadow_MindBlink', 1, true) ~= nil
		and b:find('body=#showtooltip', 1, true) ~= nil,
		'AE6: macros prints CPEQ_Clear name/icon/body')
	local creates, reads, edits = T.macroCreates, T.macroInfoReads, T.macroEdits
	G.SlashCmdList.CPSMART('macros')
	check(T.macroCreates == creates and T.macroEdits == edits
		and T.macroInfoReads == reads + 2,
		'AE6: /cpsmart macros is read-only (2 info reads, no create/edit)')

	local T2 = loadMod({ macros = {
		CPEQ_Y = { icon = 'CUSTOM', body = '/click MyButton\n/foo' },
		CPEQ_Clear = { icon = 'X', body = '#showtooltip\n/cleartarget' },
	} })
	G.SlashCmdList.CPSMART('macros')
	check((T2.prints[#T2.prints - 1] or ''):find('body=/click MyButton', 1, true) ~= nil,
		'AE6: macros reports the live user-edited body')
end

-- AE7: missing API degrades; own ADDON_LOADED / PLAYER_LOGIN are no-ops ------
do
	local T, M = loadMod({ noMacroAPI = true })
	check(M.GetMacroStatus('CPEQ_Y') == 'failed'
		and M.GetMacroStatus('CPEQ_Clear') == 'failed',
		'AE7: absent macro API -> status=failed for both')
	local warns = 0
	for _, s in ipairs(T.prints) do
		if s:find('could not create macro', 1, true) then warns = warns + 1 end
	end
	check(warns == 2, 'AE7: one warning per macro when API unavailable')
	G.SlashCmdList.CPSMART('macros')
	check((T.prints[#T.prints] or ''):find('macro API unavailable', 1, true) ~= nil,
		'AE7: /cpsmart macros degrades gracefully')

	local T2, M2 = loadMod()
	local calls = T2.macroCreates
	T2.fireEvent('ADDON_LOADED', 'ConsolePort_SmartExtraButton')
	T2.fireEvent('PLAYER_LOGIN')
	T2.fireEvent('ADDON_LOADED', 'ConsolePort')
	check(T2.macroCreates == calls and M2.GetMacroStatus('CPEQ_Y') == 'created',
		'AE7: own ADDON_LOADED / PLAYER_LOGIN are idempotent no-ops')
end

-- AE8: no forbidden API call in the macro code; exact defs are in the source -
do
	local startAt = SOURCE:find('-- GLOBAL MACROS (0.9.1): two helper macros',
		1, true)
	local stopAt = SOURCE:find('-- db is OUR OWN', 1, true)
	check(startAt ~= nil and stopAt ~= nil and startAt < stopAt,
		'AE8: macro code block markers present')
	local block = SOURCE:sub(startAt or 1, stopAt or #SOURCE)
	local FORBIDDEN = {
		'Set' .. 'Binding', 'Save' .. 'Bindings',
		'Set' .. 'OverrideBindingClick', 'Clear' .. 'OverrideBindings',
		'SetCVar',
	}
	for _, name in ipairs(FORBIDDEN) do
		check(block:find(name .. '%s*%(') == nil,
			'AE8: macro code contains no ' .. name .. ' call')
	end
	check(SOURCE:find("name = 'CPEQ_Y', icon = 'INV_Misc_QuestionMark', body = '#showtooltip\\n/click CPEQButton'",
		1, true) ~= nil, 'AE8: exact CPEQ_Y definition is in the source')
	check(SOURCE:find("name = 'CPEQ_Clear', icon = 'Spell_Shadow_MindBlink', body = '#showtooltip\\n/cleartarget'",
		1, true) ~= nil, 'AE8: exact CPEQ_Clear definition is in the source')
end

-- AE9: 0.9.3 upgrades the exact legacy bodies, out of combat only -----------
do
	local T, M = loadMod({ macros = {
		CPEQ_Y = { icon = 'INV_Misc_QuestionMark', body = '/click CPEQButton' },
		CPEQ_Clear = { icon = 'Spell_Shadow_MindBlink', body = '/cleartarget' },
	} })
	check(T.macroEdits == 2 and T.macroCreates == 0,
		'AE9: legacy bodies -> 2 EditMacro calls, 0 CreateMacro')
	check(T.macroStore.CPEQ_Y.body == '#showtooltip\n/click CPEQButton'
		and T.macroStore.CPEQ_Clear.body == '#showtooltip\n/cleartarget',
		'AE9: both bodies now carry #showtooltip')
	local c = T.macroEditCalls[1]
	check(c ~= nil and c.index > 0 and c.name == 'CPEQ_Y'
		and c.icon == 'INV_Misc_QuestionMark'
		and c.body == '#showtooltip\n/click CPEQButton'
		and c.isLocal == 1 and c.perCharacter == 1,
		'AE9: EditMacro(index, name, icon, body, 1, 1) exact args')
	check(M.GetMacroStatus('CPEQ_Y') == 'updated'
		and M.GetMacroStatus('CPEQ_Clear') == 'updated',
		'AE9: both statuses report updated')

	local T2 = loadMod({ combat = true, macros = {
		CPEQ_Y = { icon = 'INV_Misc_QuestionMark', body = '/click CPEQButton' },
		CPEQ_Clear = { icon = 'Spell_Shadow_MindBlink', body = '/cleartarget' },
	} })
	check(T2.macroEdits == 0
		and T2.macroStore.CPEQ_Y.body == '/click CPEQButton',
		'AE9: in combat no EditMacro, legacy body untouched')
	T2.fireEvent('PLAYER_LOGIN')
	check(T2.macroEdits == 0,
		'AE9: combat events do not trigger a protected edit')
end

-- AE10: user-edited bodies are never overwritten ----------------------------
do
	local userY = '/click MyButton\n/say hi'
	local T, M = loadMod({ macros = {
		CPEQ_Y = { icon = 'MY_ICON', body = userY },
		CPEQ_Clear = { icon = 'Spell_Shadow_MindBlink', body = '/cleartarget' },
	} })
	check(T.macroEdits == 1, 'AE10: only the legacy macro is edited')
	check(T.macroStore.CPEQ_Y.body == userY
		and T.macroStore.CPEQ_Y.icon == 'MY_ICON',
		'AE10: user Y body/icon preserved byte-for-byte')
	check(T.macroStore.CPEQ_Clear.body == '#showtooltip\n/cleartarget',
		'AE10: the legacy Clear macro is migrated')
	check(M.GetMacroStatus('CPEQ_Y') == 'exists'
		and M.GetMacroStatus('CPEQ_Clear') == 'updated',
		'AE10: statuses independent (exists / updated)')

	local T2 = loadMod({ macros = {
		CPEQ_Y = { icon = 'I', body = '#showtooltip\n/click CPEQButton' },
		CPEQ_Clear = { icon = 'J', body = '/my/own/thing' },
	} })
	check(T2.macroEdits == 0 and T2.macroCreates == 0,
		'AE10: current or custom bodies are left alone')

	local T3, M3 = loadMod({ macroEditFail = true, macros = {
		CPEQ_Y = { icon = 'INV_Misc_QuestionMark', body = '/click CPEQButton' },
	} })
	local function updateWarnings(TT)
		local n = 0
		for _, s in ipairs(TT.prints) do
			if s:find('could not update macro CPEQ_Y', 1, true) then n = n + 1 end
		end
		return n
	end
	check(M3.GetMacroStatus('CPEQ_Y') == 'failed',
		'AE10: EditMacro failure -> status failed')
	check(updateWarnings(T3) == 1,
		'AE10: exactly one warning on a failed edit')
	T3.fireEvent('PLAYER_LOGIN')
	check(updateWarnings(T3) == 1 and T3.macroEdits == 1,
		'AE10: failed edit is not retried or re-warned')
end

-- AF: 0.9.4 -- direct action fallback, no /click chaining -------------------
do
	-- id resolution: ExtraActionButton1.action (GetAttribute, then field) -> CPAPI -> 217
	local T = loadMod({ noEqb = true, extraFrame = true, extraActionAttr = 42, hasExtraActionBar = function() return true end })
	check(T.button.attrs.type == 'action' and T.button.attrs.action == 42,
		'AF: id read read-only from ExtraActionButton1.action attribute')
	check(T.M.GetActionId() == 42 and T.M.GetFallback() == 'extra-action(42)',
		'AF: diagnostics reflect the resolved id')

	local T2 = loadMod({ noEqb = true, extraFrame = true, extraActionField = 63, hasExtraActionBar = function() return true end })
	check(T2.button.attrs.action == 63,
		'AF: id read from the ExtraActionButton1.action field')

	local T3 = loadMod({ noEqb = true, cpExtraActionId = 99, hasExtraActionBar = function() return true end })
	check(T3.button.attrs.action == 99,
		'AF: id from the read-only CPAPI.ExtraActionButtonID constant')

	local T4 = loadMod({ noEqb = true, extraFrame = true,
		extraActionAttr = 'secret', extraActionField = -1, cpExtraActionId = 0,
		hasExtraActionBar = function() return true end })
	check(T4.button.attrs.action == 217, 'AF: invalid ids fall back to 217')
	check(type(T4.M.ResolveExtraActionId()) == 'number',
		'AF: id resolver always returns a number')

	-- PRE never overwrites the action state; debugClicks is pure observation.
	local b = T4.button
	local stepBefore = b.attrs.step
	for _ = 1, 5 do b:Click() end
	check(b.attrs.type == 'action' and b.attrs.action == 217
		and b.attrs.macrotext == nil and b.attrs.macroItem1 == nil,
		'AF: five clicks leave type/action/macrotext untouched')
	check(b.attrs.step == stepBefore, 'AF: step is untouched in action state')
	check(b.attrs.debugClicks == 5,
		'AF: debugClicks counted all five PRE executions')
	check(T4.M.GetDebugClicks() == '5',
		'AF: read-only debugClicks handle matches the attribute')

	-- Protected writes are deferred in combat and applied on regen.
	local T5, M5 = loadMod({ noEqb = true, combat = true, hasExtraActionBar = function() return true end })
	check(M5.GetButton() == nil and M5.IsPending(),
		'AF: no protected button is written in combat')
	T5.combat = false
	T5.fireEvent('PLAYER_REGEN_ENABLED')
	check(T5.button ~= nil and T5.button.attrs.type == 'action'
		and T5.button.attrs.action == 217 and not M5.IsPending(),
		'AF: regen applies the deferred action fallback')
	check(M5.GetFallback() == 'extra-action(217)',
		'AF: deferred fallback state is reported')

	-- auto honors a live extra bar even with an item; off/on override it.
	local T6, M6 = loadMod({ questItem = 'item:1', extraFrame = true,
		extraShown = true, hasExtraActionBar = function() return true end })
	check(T6.button.attrs.type == 'action'
		and M6.GetFallback() == 'extra-action(217)',
		'AF: auto + active extra action takes the action despite the item')
	G.SlashCmdList.CPEQ('extra off')
	check(T6.button.attrs.type == 'macro'
		and T6.button.attrs.macroItem1 == useSoft('item:1'),
		'AF: off removes the action branch and restores the item macro')
	T6.button:Click()
	check(T6.button.attrs.debugClicks == 1
		and T6.button.attrs.macrotext == useSoft('item:1'),
		'AF: PRE switches to macro once an item macro exists')
	G.SlashCmdList.CPEQ('extra on')
	check(T6.button.attrs.type == 'action' and T6.button.attrs.action == 217,
		'AF: on forces the action again')

	-- off with nothing resolved has no action branch at all.
	local T7, M7 = loadMod({ noEqb = true })
	G.SlashCmdList.CPEQ('extra off')
	check(T7.button.attrs.type == 'macro' and T7.button.attrs.action == nil
		and M7.GetFallback() == 'none' and T7.button.attrs.macroItem1 == nil,
		'AF: off with no item/spell yields fallback=none')

	-- status + Diag expose fallback / actionId / debugClicks.
	G.SlashCmdList.CPSMART('status')
	local s = table.concat(T7.prints, '\n')
	check(s:find('fallback=', 1, true) ~= nil
		and s:find('actionId=217', 1, true) ~= nil
		and s:find('debugClicks=', 1, true) ~= nil,
		'AF: status shows fallback / actionId / debugClicks')
	local d = M7.Diag()
	check(d:find('fallback=', 1, true) ~= nil
		and d:find('actionId=217', 1, true) ~= nil
		and d:find('debugClicks=', 1, true) ~= nil,
		'AF: Diag shows fallback / actionId / debugClicks')

	-- No stamped macro may contain /click any more.
	local T8 = loadMod({ questItem = 'item:88' })
	G.SlashCmdList.CPSMART('spell 12345')
	local all = table.concat({
		tostring(T8.button.attrs.macroItem1 or ''),
		tostring(T8.button.attrs.macroItem2 or ''),
		tostring(T8.button.attrs.macroSpell1 or ''),
		tostring(T8.button.attrs.macroSpell2 or ''),
	}, '\n')
	check(all:find('/click', 1, true) == nil,
		'AF: no /click line remains in any stamped macro')
	check(T8.button.attrs.type == 'macro' and T8.button.attrs.useAction == false,
		'AF: a resolved cast keeps the macro state')
end

--------------------------------------------------------------------------------
-- AG: 0.10.0 auto candidates + command-only cycling --------------------------
local function hasCandidate(M, key)
	for _, c in ipairs(M.GetCandidates() or {}) do
		if c.key == key then return c end
	end
	return nil
end

-- AG1: watched quest -> questID -> log index -> item candidate + meta questID.
do
	local T, M = loadMod({
		noEqb = true,
		questModern = {
			count = 0,
			indexById = { [700] = 3 },
			questAt = { [3] = 700 },
			items = { [700] = { '|Hitem:700700:0:0|h[Watch Item]|h' } },
			watches = { 700 },
		},
		setup = function() G.C_QuestLog.IsOnQuest = function(id) return id == 700 end end,
	})
	local c = hasCandidate(M, 'item:700700')
	check((T.questCalls.watchNum or 0) >= 1, 'AG1: GetNumQuestWatches was read')
	check(T.questCalls.watchIndexes and T.questCalls.watchIndexes[1] == 1,
		'AG1: GetQuestIDForQuestWatchIndex got the watch index')
	check(c ~= nil, 'AG1: watch-only quest item becomes a candidate')
	check(c ~= nil and c.kind == 'item' and c.id == 700700,
		'AG1: candidate is item:700700')
	check(c ~= nil and c.meta.questID == 700 and c.meta.source == 'watch',
		'AG1: candidate meta carries questID / watch source')
	check(T.button.attrs.macroItem1 == EXTRA_AUTO .. useSoft('item:700700')
		and M.GetItemSource() == 'watch', 'AG1: AUTO shares the eligible watch-only candidate')
end

-- AG2: active zone abilities, excluding spells already on the action bar.
do
	local T, M = loadMod({
		noEqb = true,
		zoneAbilities = {
			{ spellID = 12345, name = 'Fake AoE Spell' },
			{ spellID = 67890, name = 'Second Spell' },
		},
		spellActionButtons = { [67890] = { 7 } },
	})
	check((T.candidateCalls.zone or 0) >= 1, 'AG2: GetActiveAbilities read')
	check(T.candidateCalls.findButtons
		and (T.candidateCalls.findButtons[12345] or 0) >= 1,
		'AG2: FindSpellActionButtons checked the zone spell')
	check(hasCandidate(M, 'spell:12345') ~= nil,
		'AG2: zone spell not on the action bar becomes a candidate')
	check(hasCandidate(M, 'spell:67890') == nil,
		'AG2: zone spell already on the action bar is excluded')
	check(#M.GetCandidates() == 1, 'AG2: only the spell has a payload')
end

-- AG3: extra action candidate follows db.extra policy (auto/on/off).
do
	local T1, M1 = loadMod({ noEqb = true, extraFrame = true,
		extraActionAttr = 42, hasExtraActionBar = function() return true end })
	check(hasCandidate(M1, 'action:42') ~= nil,
		'AG3: auto policy adds the resolved extra action')
	G.SlashCmdList.CPSMART('extra off')
	M1.CollectCandidates()
	check(hasCandidate(M1, 'action:42') == nil,
		'AG3: extra=off drops the action candidate')
	check(#M1.GetCandidates() == 0, 'AG3: off with no other source -> empty list')

	local T2, M2 = loadMod({ noEqb = true, extraFrame = true,
		extraActionAttr = 42, dbSeed = { extra = 'off' } })
	check(hasCandidate(M2, 'action:42') == nil,
		'AG3: persisted extra=off has no action candidate at load')
	local T3, M3 = loadMod({ noEqb = true, extraFrame = true,
		extraActionAttr = 42, dbSeed = { extra = 'on' } })
	check(hasCandidate(M3, 'action:42') ~= nil,
		'AG3: persisted extra=on has the action candidate at load')
end

-- AG4: dedupe on kind:id when the same item comes from log and watch.
do
	local T, M = loadMod({
		noEqb = true,
		questModern = {
			ids = { 1002 },
			indexById = { [1002] = 1 },
			items = { [1002] = { '|Hitem:556677:0:0|h[Quest]|h' } },
			watches = { 1002 },
		},
	})
	local count = 0
	for _, c in ipairs(M.GetCandidates()) do
		if c.key == 'item:556677' then count = count + 1 end
	end
	check(count == 1, 'AG4: quest log + watch duplicate collapses to one candidate')
	local c = hasCandidate(M, 'item:556677')
	check(c ~= nil and c.meta.source == 'questlog',
		'AG4: first source (quest log) wins the meta')
end

-- AG5: cap zone candidates without counting quest items against the cap.
do
	local spells = {}
	for i = 1, 10 do spells[#spells + 1] = { spellID = 30000 + i } end
	local T, M = loadMod({ noEqb = true, zoneAbilities = spells,
		dbSeed = { extra = 'off' } })
	check(#M.GetCandidates() == 8, 'AG5: nonquest candidates capped at 8')
	check(hasCandidate(M, 'spell:30009') == nil,
		'AG5: ninth spell is dropped')
end

-- AG5b: reach a ninth quest item, keep it by identity after a reorder, and
-- fall back to the first remaining item when it is removed.
do
	local entries = {}
	for i = 1, 10 do entries[i] = 'item:' .. (40000 + i) end
	local T, M = loadMod({ noEqb = true, questClassic = { entries = entries },
		zoneAbilities = { { spellID = 12345 } }, dbSeed = { extra = 'off' } })
	check(#M.GetCandidates() == 11 and hasCandidate(M, 'item:40010')
		and hasCandidate(M, 'spell:12345'), 'AG5b: ten quest items plus the zone spell')
	for _ = 1, 8 do G.SlashCmdList.CPSMART('next') end
	local b = T.button
	check(M.GetCandidate().key == 'item:40009' and b.attrs.macroItem1 == useSoft('item:40009'),
		'AG5b: next selects the ninth quest item')
	check((b.attrs.debugClicks or 0) == 0 and b.attrs.macrotext == nil and b.attrs.step == 1,
		'AG5b: next selects without clicking or casting')
	b:Click()
	check(b.attrs.macrotext == EXTRA_AUTO .. useSoft('item:40009'),
		'AG5b: first Y press uses the selected item')
	entries[2], entries[9] = entries[9], entries[2]
	T.fireEvent('QUEST_LOG_UPDATE')
	check(M.GetCandidateIndex() == 2 and M.GetCandidate().key == 'item:40009',
		'AG5b: refresh remaps selection to its new index')
	b:Click()
	check(b.attrs.macrotext == '/stopspelltarget\n/use [@cursor] item:40009',
		'AG5b: second Y press uses the same item after reorder')
	table.remove(entries, 2)
	T.fireEvent('QUEST_LOG_UPDATE')
	check(M.GetCandidateIndex() == 1 and M.GetCandidate().key == 'item:40001'
		and not M.IsCandidateActive()
		and b.attrs.macroItem1 == EXTRA_AUTO .. useSoft('item:40001') and b.attrs.step == 1,
		'AG5b: removal restores AUTO without pinning the replacement and resets Y')
	for i = #entries, 1, -1 do entries[i] = nil end
	G.C_ZoneAbility.GetActiveAbilities = function() return {} end
	T.fireEvent('QUEST_LOG_UPDATE')
	check(#M.GetCandidates() == 0 and not M.IsCandidateActive() and b.attrs.macroItem1 == nil,
		'AG5b: empty list clears the removed candidate macro')
end

-- AG5c: native texture/charges with no link are not item IDs, but the
-- explicit first-slot legacy ID remains supported by both discovery paths.
do
	local T, M = loadMod({ noEqb = true, questClassic = { count = 1 },
		dbSeed = { extra = 'off' } })
	G.GetQuestLogSpecialItemInfo = function() return nil, 466001, 2, true end
	T.fireEvent('QUEST_LOG_UPDATE')
	check(#M.GetCandidates() == 0 and T.button.attrs.macroItem1 == nil,
		'AG5c: neither path uses native texture or charges as an item')
	G.GetQuestLogSpecialItemInfo = function() return 40011, 466001, 2, true end
	T.fireEvent('QUEST_LOG_UPDATE')
	check(hasCandidate(M, 'item:40011') and #M.GetCandidates() == 1
		and T.button.attrs.macroItem1 == useSoft('item:40011'),
		'AG5c: both paths accept the first-slot legacy ID')
end

-- AG5d: quest 11617 can require item 34772 without exposing a native link.
do
	local ids, native, complete, count = { 11617 }, {}, false, 1
	local indexById = { [11617] = 1 }
	local T, M = loadMod({ noEqb = true, dbSeed = { extra = 'off' },
		itemUsable = { [34772] = false },
		questModern = { ids = ids, items = native, watches = { 11617 }, indexById = indexById,
			isComplete = function() return complete end } })
	G.C_Item.GetItemCount = function(id)
		if id == 34772 then return count end
	end
	T.fireEvent('BAG_UPDATE_DELAYED')
	local candidate = hasCandidate(M, 'item:34772')
	check(#M.GetCandidates() == 1 and candidate and candidate.meta.questID == 11617
		and T.button.attrs.macroItem1 == useSoft('item:34772'),
		'AG5d: owned item reaches AUTO without a native link even while unusable')
	count = 0
	T.fireEvent('BAG_UPDATE_DELAYED')
	check(#M.GetCandidates() == 0 and T.button.attrs.macroItem1 == nil,
		'AG5d: unowned item clears AUTO')
	count, ids[1] = 1, 11618
	T.fireEvent('QUEST_LOG_UPDATE')
	check(#M.GetCandidates() == 0, 'AG5d: unrelated log row and stale watch do not qualify')
	ids[1], complete = 11617, true
	T.fireEvent('QUEST_LOG_UPDATE')
	check(#M.GetCandidates() == 0, 'AG5d: completed quest does not qualify')
	complete = nil
	T.fireEvent('QUEST_LOG_UPDATE')
	check(#M.GetCandidates() == 0, 'AG5d: unknown completion does not qualify')
	complete, count = false, nil
	T.fireEvent('QUEST_LOG_UPDATE')
	check(#M.GetCandidates() == 0, 'AG5d: unknown ownership does not qualify')
	count = 1
	ids[2], native[11618] = 11618, 'item:34772'
	indexById[11618] = 2
	G.C_Item.IsUsableItem = function() return true end
	T.fireEvent('QUEST_LOG_UPDATE')
	check(#M.GetCandidates() == 1 and hasCandidate(M, 'item:34772'),
		'AG5d: fallback and a native source dedupe')
	native[11617] = 'item:34772'
	T.fireEvent('QUEST_LOG_UPDATE')
	candidate = hasCandidate(M, 'item:34772')
	check(#M.GetCandidates() == 1 and candidate and candidate.meta.source == 'questlog',
		'AG5d: native link wins when available')
end

-- AG6: the new read-only refresh events are registered and actually refresh.
do
	local T, M = loadMod({ noEqb = true, dbSeed = { extra = 'off' },
		zoneAbilities = { { spellID = 12345 } } })
	for _, e in ipairs({
		'QUEST_WATCH_LIST_CHANGED', 'QUEST_WATCH_UPDATE', 'QUEST_DATA_LOAD_RESULT',
		'UNIT_QUEST_LOG_CHANGED', 'SPELLS_CHANGED', 'ACTIONBAR_SLOT_CHANGED',
		'BAG_UPDATE_DELAYED', 'UPDATE_BINDINGS', 'UPDATE_EXTRA_ACTIONBAR',
		'PLAYER_ENTERING_WORLD',
	}) do
		check(T.events[e] == true, 'AG6: ' .. e .. ' registered')
	end
	G.C_ZoneAbility.GetActiveAbilities = function() return { { spellID = 67890 } } end
	T.fireEvent('UPDATE_EXTRA_ACTIONBAR')
	check(hasCandidate(M, 'spell:12345') == nil
		and hasCandidate(M, 'spell:67890') ~= nil,
		'AG6: UPDATE_EXTRA_ACTIONBAR refreshes the candidate list')
	G.C_ZoneAbility.GetActiveAbilities = function() return {} end
	T.fireEvent('BAG_UPDATE_DELAYED')
	check(#M.GetCandidates() == 0, 'AG6: BAG_UPDATE_DELAYED refreshes candidates')
end

-- AG7: combat cycle persists the index but defers the secure stamp to regen.
do
	local T, M = loadMod({ noEqb = true, dbSeed = { extra = 'off' },
		zoneAbilities = { { spellID = 12345 }, { spellID = 67890 } } })
	local b = T.button
	local before = b.attrs.macroSpell1
	T.combat = true
	G.SlashCmdList.CPSMART('next')
	check(M.GetCandidateIndex() == 2, 'AG7: next persists the index in combat')
	check(b.attrs.macroSpell1 == before,
		'AG7: no protected macro write while in combat')
	check(M.IsPending() == true, 'AG7: combat cycle sets pending')
	T.combat = false
	T.fireEvent('PLAYER_REGEN_ENABLED')
	check(b.attrs.macroSpell1 == castSoft('Second Spell'),
		'AG7: regen stamps the selected spell candidate')
	check(M.IsPending() == false, 'AG7: regen clears pending')
end

-- AG8: command-only cycling wraps 1..n and never touches db.mode / db.spell.
do
	local T, M = loadMod({ noEqb = true, dbSeed = {
		extra = 'off', mode = 'spell',
		spell = { id = 12345, name = 'Fake AoE Spell' },
	}, zoneAbilities = { { spellID = 12345 }, { spellID = 67890 } } })
	local db = M.GetDB()
	G.SlashCmdList.CPSMART('next')
	check(M.GetCandidateIndex() == 2, 'AG8: first next advances to index 2')
	check(db.mode == 'spell' and db.spell.id == 12345,
		'AG8: db.mode / db.spell untouched by cycle')
	check(T.button.attrs.mode == 'spell'
		and T.button.attrs.macroSpell1 == castSoft('Second Spell'),
		'AG8: secure mode follows the candidate, not db.mode')
	G.SlashCmdList.CPSMART('cycle')
	check(M.GetCandidateIndex() == 1, 'AG8: cycle alias wraps to index 1')
	check(T.button.attrs.macroSpell1 == castSoft('Fake AoE Spell'),
		'AG8: wrapped cycle re-stamps index 1')
	for _ = 1, 3 do T.button:Click() end
	check(M.GetCandidateIndex() == 1, 'AG8: Y presses never advance the index')
	check(T.button.attrs.debugClicks == 3, 'AG8: debugClicks still counted on Y')
end

-- AG9: item candidate uses plain /use macros; /cpsmart candidates + status.
do
	local T, M = loadMod({
		noEqb = true,
		dbSeed = { extra = 'off', mode = 'spell',
			spell = { id = 12345, name = 'Fake AoE Spell' } },
		questModern = {
			count = 0,
			indexById = { [700] = 3 },
			questAt = { [3] = 700 },
			items = { [700] = { '|Hitem:700700:0:0|h[Watch Item]|h' } },
			watches = { 700 },
		},
	})
	G.SlashCmdList.CPSMART('next')
	local a = T.button.attrs
	check(a.type == 'macro' and a.mode == 'item',
		'AG9: item candidate stamps a macro with mode=item')
	check(a.macroItem1 == useSoft('item:700700'),
		'AG9: /use body stamped (no /click chaining)')
	check(a.macroItem2 == '/stopspelltarget\n/use [@cursor] item:700700',
		'AG9: second press uses /use [@cursor]')
	check(a.macroSpell1 == nil, 'AG9: no spell macro left after selecting an item')
	check(M.GetDB().mode == 'spell', 'AG9: db.mode stays spell')
	G.SlashCmdList.CPSMART('candidates')
	local out = table.concat(T.prints, '\n')
	check(out:find('candidates=1', 1, true) ~= nil,
		'AG9: /cpsmart candidates prints the count')
	check(out:find('item:700700', 1, true) ~= nil,
		'AG9: /cpsmart candidates lists the item candidate')
	G.SlashCmdList.CPSMART('status')
	local s = table.concat(T.prints, '\n')
	check(s:find('candidates=1', 1, true) ~= nil
		and s:find('candidate=item:700700', 1, true) ~= nil,
		'AG9: status shows candidates=<n> and the current candidate')
end

-- AG10: action candidate keeps the existing useAction / debugClicks path.
do
	local T, M = loadMod({ noEqb = true, extraFrame = true,
		extraActionAttr = 42, dbSeed = { mode = 'item' },
		hasExtraActionBar = function() return true end })
	G.SlashCmdList.CPSMART('next')
	check(T.button.attrs.type == 'action' and T.button.attrs.action == 42,
		'AG10: action candidate uses protected type=action')
	check(M.IsUseAction() == true, 'AG10: existing useAction path selected')
	local step = T.button.attrs.step
	for _ = 1, 3 do T.button:Click() end
	check(T.button.attrs.debugClicks == 3 and T.button.attrs.step == step,
		'AG10: debugClicks kept, step untouched in the action state')
end

-- AG11: a trusted native item does not depend on the current-use query.
do
	local T, M = loadMod({ noEqb = true, dbSeed = { extra = 'off' },
		itemUsableThrow = true, itemUsable = {},
		questModern = { ids = { 1002 },
			indexById = { [1002] = 1 },
			items = { [1002] = { '|Hitem:556677:0:0|h[Quest]|h' } } } })
	check(not T.candidateCalls.usable, 'AG11: discovery does not query current usability')
	check(#M.GetCandidates() == 1,
		'AG11: an IsUsableItem error keeps (never crashes on) the candidate')
	local T2, M2 = loadMod({ noEqb = true, dbSeed = { extra = 'off' },
		itemUsable = { [556677] = false },
		questModern = { ids = { 1002 },
			indexById = { [1002] = 1 },
			items = { [1002] = { '|Hitem:556677:0:0|h[Quest]|h' } } } })
	check(#M2.GetCandidates() == 1,
		'AG11: explicit IsUsableItem=false keeps the native candidate')
end

-- AG12: world quest watches (0.11.1) -- C_QuestLog.GetNumWorldQuestWatches ---
-- ExtraQuestButton reads this pair (utils.lua:207-208); without it a world
-- quest the player watches never reaches the candidate list.
do
	-- AG12a: the API pair exists -> the world watch becomes a candidate.
	local T, M = loadMod({
		noEqb = true, dbSeed = { extra = 'off' },
		questModern = {
			count = 0,
			indexById = { [800] = 2 },
			questAt = { [2] = 800 },
			items = { [800] = { '|Hitem:800800:0:0|h[World Quest Item]|h' } },
			worldWatches = { 800 },
		},
	})
	local c = hasCandidate(M, 'item:800800')
	check((T.questCalls.worldWatchNum or 0) >= 1,
		'AG12a: GetNumWorldQuestWatches was read')
	check(T.questCalls.worldWatchIndexes
		and T.questCalls.worldWatchIndexes[1] == 1,
		'AG12a: GetQuestIDForWorldQuestWatchIndex got the watch index')
	check(c ~= nil and c.kind == 'item' and c.id == 800800,
		'AG12a: world watch-only item becomes a candidate')
	check(c ~= nil and c.meta.questID == 800
		and c.meta.source == 'worldwatch',
		'AG12a: candidate meta carries questID / worldwatch source')
	G.SlashCmdList.CPSMART('candidates')
	local out = table.concat(T.prints, '\n')
	check(out:find('candidates=1', 1, true) ~= nil
		and out:find('worldWatches=1', 1, true) ~= nil,
		'AG12a: /cpsmart candidates reports worldWatches=1')
	G.SlashCmdList.CPSMART('status')
	local s = table.concat(T.prints, '\n')
	check(s:find('worldWatches=1', 1, true) ~= nil,
		'AG12a: /cpsmart status reports worldWatches=1')

	-- AG12b: neither API exists -> silently skipped, no error, count 0.
	local T2, M2 = loadMod({
		noEqb = true, dbSeed = { extra = 'off' },
		questModern = {
			ids = { 801 },
			indexById = { [801] = 1 },
			questAt = { [1] = 801 },
			items = { [801] = { '|Hitem:801801:0:0|h[Logged Only]|h' } },
		},
	})
	check(rawget(_G, 'C_QuestLog').GetNumWorldQuestWatches == nil
		and rawget(_G, 'C_QuestLog').GetQuestIDForWorldQuestWatchIndex == nil,
		'AG12b: the harness leaves both world watch APIs absent')
	check(T2.questCalls.worldWatchNum == nil,
		'AG12b: the addon never calls a missing world watch API')
	check(hasCandidate(M2, 'item:801801') ~= nil,
		'AG12b: a missing world watch API leaves the other sources working')
	G.SlashCmdList.CPSMART('candidates')
	local out2 = table.concat(T2.prints, '\n')
	check(out2:find('worldWatches=0', 1, true) ~= nil,
		'AG12b: candidates reports worldWatches=0 when the API is absent')
	G.SlashCmdList.CPSMART('status')
	local s2 = table.concat(T2.prints, '\n')
	check(s2:find('worldWatches=0', 1, true) ~= nil,
		'AG12b: status reports worldWatches=0 when the API is absent')

	-- AG12c: same quest from the log and from a world watch -> one candidate.
	local T3, M3 = loadMod({
		noEqb = true, dbSeed = { extra = 'off' },
		questModern = {
			ids = { 802 },
			indexById = { [802] = 1 },
			items = { [802] = { '|Hitem:909090:0:0|h[Shared]|h' } },
			worldWatches = { 802 },
		},
	})
	local count = 0
	for _, cand in ipairs(M3.GetCandidates()) do
		if cand.key == 'item:909090' then count = count + 1 end
	end
	check(count == 1,
		'AG12c: quest log + world watch duplicate collapses to one candidate')
	local c3 = hasCandidate(M3, 'item:909090')
	check(c3 ~= nil and c3.meta.source == 'questlog',
		'AG12c: first source (quest log) wins the meta')
end


-- Real order: the file scope runs first (no saved data yet, the addon
-- publishes its own empty table), then the client loads CPEQDB.lua -- which
-- REPLACES _G.CPEQDB with the parsed table, i.e. the orphan situation -- and
-- only then fires ADDON_LOADED. loadMod reproduces those three steps; the
-- addon must end up with the saved values merged into ITS table, the global
-- restored to that table, and the normalization applied AFTER the merge so a
-- stale saved value cannot survive it.
do
	local seed = {
		mode = 'spell', spell = { id = 12345, name = 'Fake AoE Spell' },
		castmode = 'aim', anchor = 'target', anchorMigrated = false,
		extra = 'off', xhair = false, icon = false,
		bindMode = 'bind', bind = true, prevPad4 = 'CLICK Original',
		keepMe = 'inherited',
	}
	local T, M = loadMod({ dbSeed = seed, noEqb = true })
	local db = M.GetDB()
	check(db ~= seed, 'AH1: the addon keeps its own table (no identity adoption)')
	check(rawget(_G, 'CPEQDB') == db,
		'AH1: _G.CPEQDB is the addon table (db is the saved target)')
	check(db.keepMe == 'inherited', 'AH1: saved values are merged into db')
	check(db.mode == 'spell' and type(db.spell) == 'table' and db.spell.id == 12345,
		'AH1: saved mode and spell survive the adoption')
	check(db.castmode == 'aim' and db.extra == 'off' and db.xhair == false
		and db.icon == false, 'AH1: saved settings survive the adoption')
	check(db.bindMode == 'off' and db.bind == false and db.prevPad4 == nil,
		'AH1: bindMode normalization runs after the merge (stale bind dropped)')
	check(db.anchor == 'cursor', 'AH1: a stored anchor=target migrates to cursor')
	check(T.button.attrs.mode == 'spell',
		'AH1: the button was stamped from the adopted db, not from an empty one')
end


-- Y: version = toc ## Version = _G.CPEQ.Version; /cpsmart status first line ---
do
	local T, M = loadMod({})
	check(M.Version == '0.13.18', 'Y: code version is 0.13.18')
	check(G.CPEQ ~= nil and G.CPEQ == M and G.CPEQ.Version == M.Version,
		'Y: _G.CPEQ.Version exposes the code version')
	local tocFile = io.open(root .. '/ConsolePort_SmartExtraButton.toc', 'r')
	check(tocFile ~= nil, 'Y: toc is readable')
	local tocVer
	if tocFile then
		for line in tocFile:lines() do
			tocVer = line:match('^##%s*Version:%s*(%S+)')
			if tocVer then break end
		end
		tocFile:close()
	end
	check(tocVer == M.Version,
		'Y: toc Version (' .. tostring(tocVer) .. ') == code Version (' ..
		tostring(M.Version) .. ')')
	G.SlashCmdList.CPSMART('status')
	local s = T.prints[#T.prints] or ''
	local firstLine = s:match('^[^\n]*') or ''
	check(firstLine:find('version=' .. tostring(M.Version), 1, true) ~= nil,
		'Y: /cpsmart status first line carries version=' .. tostring(M.Version))
end

-- AI: 0.11.1 -- event registration guard -----------------------------------
-- An event this client does not know (or refuses to register) must cost
-- exactly that event: the rest of the list registers and file scope completes,
-- so the ADDON_LOADED handler -- and with it initOnce() -- still runs.
do
	-- AI1: C_EventUtils.IsEventValid returns false for one event.
	local T, M = loadMod({ invalidEvents = { QUEST_DATA_LOAD_RESULT = true } })
	check(M ~= nil and M.Version == '0.13.18',
		'AI1: file scope completed despite a rejected event (version 0.13.18)')
	check(T.events.QUEST_DATA_LOAD_RESULT == nil,
		'AI1: the event IsEventValid rejects is not registered')
	local registered = 0
	for _ in pairs(T.events) do registered = registered + 1 end
	-- Merged build (0.12.0): canonical 27 registrations + seam's
	-- PLAYER_INSIDE_QUEST_BLOB_STATE_CHANGED, PLAYER_MOUNT_DISPLAY_CHANGED
	-- and ACTIONBAR_UPDATE_USABLE = 30 total; 1 rejected/throwing -> 29.
	-- 0.13.0: +7 SoftTip-only events on CPSoftTipFrame (DISPLAY_SIZE_CHANGED,
	-- UI_SCALE_CHANGED, PLAYER_SOFT_FRIEND_CHANGED, PLAYER_TARGET_CHANGED,
	-- UPDATE_MOUSEOVER_UNIT, UNIT_SPELLCAST_START/STOP) -> 36 registered.
	-- 0.13.8: +UNIT_INVENTORY_CHANGED +LEARNED_SPELL_IN_TAB
	-- +PLAYER_SOFT_TARGET_CHANGED (guarded registrations) -> 40 registered.
	local expected = SOURCE:find("'PLAYER_MOUNT_DISPLAY_CHANGED'", 1, true) and 40
		or (SOURCE:find("'ACTIONBAR_UPDATE_USABLE'", 1, true) and 27 or 26)
	check(registered == expected,
		'AI1: the other events are registered (got ' .. tostring(registered) .. ')')
	check(T.events.ADDON_LOADED == true and T.events.PLAYER_LOGIN == true
		and T.events.PLAYER_SOFT_INTERACT_CHANGED == true,
		'AI1: ADDON_LOADED, first and last events still registered')
	check(M.GetButton() ~= nil,
		'AI1: initOnce() ran from ADDON_LOADED (button exists)')
	G.SlashCmdList.CPSMART('status')
	check((T.prints[#T.prints] or ''):find('eventsSkipped=1', 1, true) ~= nil,
		'AI1: /cpsmart status exposes eventsSkipped=1')

	-- AI2: RegisterEvent itself throws for one event (pcall failure).
	local T2, M2 = loadMod({ eventThrow = { UPDATE_BINDINGS = true } })
	check(M2 ~= nil and M2.Version == '0.13.18',
		'AI2: file scope completed despite a throwing RegisterEvent')
	check(T2.events.UPDATE_BINDINGS == nil,
		'AI2: the event RegisterEvent throws on is not registered')
	local registered2 = 0
	for _ in pairs(T2.events) do registered2 = registered2 + 1 end
	check(registered2 == expected,
		'AI2: the other events are registered (got ' .. tostring(registered2) .. ')')
	check(T2.events.ADDON_LOADED == true and M2.GetButton() ~= nil,
		'AI2: initOnce() still ran from ADDON_LOADED')
	G.SlashCmdList.CPSMART('status')
	check((T2.prints[#T2.prints] or ''):find('eventsSkipped=1', 1, true) ~= nil,
		'AI2: /cpsmart status exposes eventsSkipped=1')
end

-- AJ: 0.11.2 P4 -- UPDATE_BINDINGS re-stamps ONE FRAME LATER -----------------
-- ConsolePort re-claims its overrides on the next frame
-- (Controller/Bindings.lua:141-151 "Deferred a frame so override owners have
-- reclaimed"), so a same-frame stamp loses the key contest. The re-stamp must
-- be scheduled, collapse into one pass, and keep the in-combat pendingBind.
do
	local scheduled = {}
	local T, M = loadMod({ noEqb = true })
	G.RunNextFrame = function(fn) scheduled[#scheduled + 1] = fn end
	local b = T.button
	local stamp0 = b.attrs.binding or 0

	T.fireEvent('UPDATE_BINDINGS')
	check(#scheduled == 1,
		'AJ1: UPDATE_BINDINGS schedules exactly one deferred re-stamp')
	check((b.attrs.binding or 0) == stamp0,
		'AJ1: nothing is stamped in the same frame as the event')
	T.fireEvent('UPDATE_BINDINGS')
	check(#scheduled == 1,
		'AJ1: a second event before the frame does not stack a second stamp')
	T.fireEvent('UPDATE_EXTRA_ACTIONBAR')
	check(#scheduled == 1 and (b.attrs.binding or 0) > stamp0,
		'AJ1: UPDATE_EXTRA_ACTIONBAR still re-stamps in-frame (unchanged)')

	scheduled[1]()
	check((b.attrs.binding or 0) > stamp0,
		'AJ1: the deferred pass stamps the binding attribute')
	check(M.IsPendingBind() == false, 'AJ1: the deferred pass clears pendingBind')

	-- In combat nothing is scheduled: pendingBind is set at once and
	-- PLAYER_REGEN_ENABLED applies it (existing path, unchanged).
	scheduled = {}
	T.combat = true
	T.fireEvent('UPDATE_BINDINGS')
	check(#scheduled == 0 and M.IsPendingBind() == true,
		'AJ2: in combat UPDATE_BINDINGS only sets pendingBind')
	local stampCombat = b.attrs.binding or 0
	T.combat = false
	T.fireEvent('PLAYER_REGEN_ENABLED')
	check(M.IsPendingBind() == false and (b.attrs.binding or 0) > stampCombat,
		'AJ2: PLAYER_REGEN_ENABLED applies the deferred re-stamp')
	check(#scheduled == 0,
		'AJ2: the regen path does not schedule an extra frame defer')
	G.RunNextFrame = nil
end

-- AJ3: without a scheduler the addon falls back to C_Timer.After(0) ----------
do
	local T, M = loadMod({ noEqb = true })
	local b = T.button
	local stamp0 = b.attrs.binding or 0
	T.fireEvent('UPDATE_BINDINGS')
	check(#T.timers == 1 and (b.attrs.binding or 0) == stamp0,
		'AJ3: C_Timer.After(0) is the fallback scheduler (no same-frame stamp)')
	T.runTimers()
	check((b.attrs.binding or 0) > stamp0,
		'AJ3: the flushed timer stamps the binding')
end

-- AK: 0.11.3 P7 -- CVAR_UPDATE re-asserts ONLY the two approved CVars --------
-- ConsolePort/Controller/Mouse.lua SetEnabled(true) forces
-- GamePadCursorCenteredEmulation to 0 while our crosshair (and SoftTip's
-- reticle, placed from CursorCenteredYPos) stays at 0.675: the cursor and the
-- crosshair then point at different units, which is exactly when
-- mouseover-first targeting resolves LT/RT against a unit the crosshair is not
-- on. We put our two values back, defer in combat, and report the drift.
do
	local T, M = loadMod({ questItem = 'item:444' })

	-- AK1: ConsolePort turns centered emulation off -> re-assert + drift line.
	T.cvarValues.GamePadCursorCenteredEmulation = '0'
	local before = T.setCVar
	T.fireEvent('CVAR_UPDATE', 'GamePadCursorCenteredEmulation')
	check(T.setCVar == before + 1
		and T.setCVarCalls.GamePadCursorCenteredEmulation == '1',
		'AK1: an external 0 is put back to 1')
	check(#T.setCVarLog == 3 and T.setCVarLog[3].name
		== 'GamePadCursorCenteredEmulation',
		'AK1: the re-assert writes only the managed CVar')
	G.SlashCmdList.CPSMART('status')
	local s = T.prints[#T.prints] or ''
	check(s:find('cvarDrift=GamePadCursorCenteredEmulation:0->1', 1, true) ~= nil,
		'AK1: status carries cvarDrift=<name>:<cur>-><want>')

	-- AK2: the same value is skipped (our own write echoing back).
	T.cvarValues.GamePadCursorCenteredEmulation = '1'
	local before2 = T.setCVar
	T.fireEvent('CVAR_UPDATE', 'GamePadCursorCenteredEmulation')
	check(T.setCVar == before2, 'AK2: a matching value writes nothing')

	-- AK3: a CVar outside the approved pair is never touched or reported.
	T.cvarValues.SomeOtherCVar = '9'
	local before3 = T.setCVar
	T.fireEvent('CVAR_UPDATE', 'SomeOtherCVar')
	check(T.setCVar == before3, 'AK3: an unmanaged CVar is ignored')
	check(T.cvarReads.SomeOtherCVar == nil,
		'AK3: an unmanaged CVar is not even read')

	-- AK4: in combat the re-assert is deferred to PLAYER_REGEN_ENABLED.
	local T4, M4 = loadMod({ questItem = 'item:444' })
	-- Only the Y position drifts in this scenario: the emulation CVar already
	-- holds our value, so every later pass writes at most one key.
	T4.cvarValues.GamePadCursorCenteredEmulation = '1'
	T4.cvarValues.CursorCenteredYPos = '0.5'
	T4.combat = true
	local w4 = T4.setCVar
	T4.fireEvent('CVAR_UPDATE', 'CursorCenteredYPos')
	check(T4.setCVar == w4 and M4.IsPending() == true,
		'AK4: in combat no write, pending is set instead')
	G.SlashCmdList.CPSMART('status')
	local s4 = T4.prints[#T4.prints] or ''
	check(s4:find('cvarDrift=CursorCenteredYPos:0.5->0.675', 1, true) ~= nil,
		'AK4: the deferred drift is still reported')
	T4.combat = false
	T4.fireEvent('PLAYER_REGEN_ENABLED')
	check(T4.setCVar == w4 + 1
		and T4.setCVarCalls.CursorCenteredYPos == '0.675' and M4.IsPending() == false,
		'AK4: PLAYER_REGEN_ENABLED flushes the pending CVar')

	-- AK5: once the value agrees again a full pass clears the record.
	T4.cvarValues.CursorCenteredYPos = '0.675'
	local w5 = T4.setCVar
	M4.ApplyCVars()
	check(T4.setCVar == w5, 'AK5: agreeing values are left untouched')
	G.SlashCmdList.CPSMART('status')
	local s5 = T4.prints[#T4.prints] or ''
	check(s5:find('cvarDrift=none', 1, true) ~= nil,
		'AK5: the drift record clears when both values agree')
end

-- AL: Live icon diagnostics describe observations, not guesses.
do
	local T, M = loadMod({ noEqb = true, extraFrame = true, extraShown = true,
		extraTexture = 424242, pad4Action = 'EXTRAACTIONBUTTON1',
		hasExtraActionBar = function() return true end })
	local get = M.GetIconSnapshot
	check(type(get) == 'function', 'AL: public icon snapshot exists')
	if get then
		local overlay, slot = T.iconOverlay, G.ExtraActionButton1
		slot.GetName = function() return 'ExtraActionButton1' end
		slot.IsVisible = function() return false end
		slot.GetFrameStrata = function() return 'LOW' end
		slot.GetFrameLevel = function() return 3 end
		slot.GetEffectiveAlpha = function() return 0 end
		overlay.GetFrameStrata = function() return 'MEDIUM' end
		overlay.GetFrameLevel = function() return 9 end
		overlay.GetEffectiveAlpha = function() return 0.5 end
		overlay.IsVisible = function() return false end
		G.GetBindingAction = function(_, effective)
			return effective and 'CLICK CPEQButton:LeftButton' or 'EXTRAACTIONBUTTON1'
		end
		local snap = get()
		check(snap.anchor == 'ExtraActionButton1' and snap.slotSource == 'pad4'
			and snap.source == 'extra' and snap.texture == 424242,
			'AL: actual anchor, source and texture')
		check(snap.slotShown == true and snap.slotVisible == false
			and snap.overlayShown == true and snap.overlayVisible == false
			and snap.hideReason == 'overlay-not-visible', 'AL: shown differs from visible')
		check(snap.buttonType == 'action' and snap.appliedAction == 217
			and snap.bindingBase == 'EXTRAACTIONBUTTON1'
			and snap.bindingEffective == 'CLICK CPEQButton:LeftButton',
			'AL: applied action and base/effective binding observations')
		check(snap.slotStrata == 'LOW' and snap.slotLevel == 3 and snap.slotEffectiveAlpha == 0
			and snap.overlayStrata == 'MEDIUM' and snap.overlayLevel == 9
			and snap.overlayEffectiveAlpha == 0.5, 'AL: frame layering and effective alpha')
		local oldSecret = G.issecretvalue
		G.issecretvalue = function(v) return v == 0.5 end
		check(get().overlayEffectiveAlpha == nil, 'AL: secret alpha is omitted')
		G.issecretvalue = oldSecret
		local other = { GetName = function() return 'OtherAnchor' end }
		overlay:SetPoint('CENTER', other, 'CENTER')
		check(get().anchor == 'OtherAnchor' and get().slot == 'ExtraActionButton1',
			'AL: actual point is not inferred from resolution')
		M.slash('icon off')
		check(get().hideReason == 'disabled' and get().overlayShown == false,
			'AL: disabled is the branch reason')
		M.slash('icon on')
		G.ExtraActionButton1 = nil
		M.RefreshIcon()
		check(get().hideReason == 'no-slot' and get().slot == nil,
			'AL: no resolved slot is not a texture failure')
	end
end

do
	local _, M = loadMod({ noEqb = true, extraFrame = true, extraShown = true })
	G.ExtraActionButton1.icon = nil
	M.RefreshIcon()
	if M.GetIconSnapshot then
		check(M.GetIconSnapshot().hideReason == 'no-texture', 'AL: missing texture branch')
	end
end

-- AM: Pending candidate is not the item the secure button can use yet.
do
	local T, M = loadMod({ noEqb = true, questClassic = {
		entries = { 'item:42', 'item:43' },
	}, dbSeed = { extra = 'off' } })
	local get = M.GetIconSnapshot
	T.combat = true
	M.NextCandidate()
	local d = get()
	check(d.version == M.Version and d.refreshPending and d.candidate == 'item:43'
		and d.candidateActive and d.appliedItem == 'item:42' and not d.appliedCandidate,
		'AM: deferred selection does not change applied item')
	T.combat = false
	T.fireEvent('PLAYER_REGEN_ENABLED')
	d = get()
	check(d.appliedItem == 'item:43' and d.appliedCandidate == 'item:43' and not d.refreshPending,
		'AM: the post-combat sample reports the newly stamped candidate')
end

-- AN: Bag quest metadata is not equivalent to an active association.
do
	local slots = {
		{ 501, true, 701, true }, { 502, true, 702, true }, { 503, true, 703, true },
		{ 504, true, nil, true }, { 505, false, 701, false }, { 506, true, 704, true },
		{ 507, true, 701, true }, { 507, true, 702, true }, { 509, false, 701, true },
	}
	local distance = { [701] = 1000000, [702] = 1000001 }
	local complete, onQuest, extra = {}, { [701] = true, [702] = true, [703] = true }, false
	local T, M = loadMod({ noEqb = true, modelOwnerBindings = true,
		hasExtraActionBar = function() return extra end,
		setup = function(T)
			G.C_Container = {
				GetContainerNumSlots = function(bag) return bag == 0 and #slots or 0 end,
				GetContainerItemID = function(_, slot)
					T.bagReads = (T.bagReads or 0) + 1
					return slots[slot][1]
				end,
				GetContainerItemQuestInfo = function(_, slot)
					local data = slots[slot]
					return { isQuestItem = data[2], questID = data[3], isActive = data[4] }
				end,
			}
			G.C_QuestLog = {
				IsOnQuest = function(id) return onQuest[id] == true end,
				IsComplete = function(id) return complete[id] == true end,
				GetDistanceSqToQuest = function(id) return distance[id], true end,
			}
			G.C_Item = {
				IsUsableItem = function() return true end,
				GetItemSpell = function(id) if id ~= 509 then return 'Use', 1 end end,
			}
		end,
	})
	local a = T.button.attrs
	check(#M.GetCandidates() == 5 and hasCandidate(M, 'item:503') and hasCandidate(M, 'item:509')
		and a.item == 'item:501' and T.button.overrides.PAD4 == T.button, 'AN: startup finds only unambiguous owned active quest items; 1000yd qualifies')
	local collection = hasCandidate(M, 'item:509')
	check(collection and collection.meta.autoReason == 'no-use-spell' and not collection.meta.autoEligible,
		'AN: local collection item never owns Y')
	slots[#slots + 1] = { 508, true, 701, true }
	T.fireEvent('BAG_UPDATE_DELAYED')
	check(hasCandidate(M, 'item:508') ~= nil, 'AN: bag update discovers an acquired item')
	check(hasCandidate(M, 'item:504') and not hasCandidate(M, 'item:505'),
		'AN: an actionable quest marker without ID is eligible, a quest starter is not')
	local reads = T.bagReads
	distance[701] = 1000002
	T.combat = true
	if T.proximityTick then T.proximityTick() end
	check(a.item == 'item:501' and T.bagReads == reads, 'AN: no movement refresh in combat')
	T.combat = false
	if T.proximityTick then T.proximityTick() end
	check(a.item == 'item:502' and T.bagReads == reads and T.button.overrides.PAD4 == T.button,
		'AN: movement ranks the nearer distant item without rescanning bags')
	distance[701] = 100
	if T.proximityTick then T.proximityTick() end
	check(a.item == 'item:501' and T.bagReads == reads, 'AN: movement can reclaim Y without a zone event')
	distance[701] = 1000001
	if T.proximityTick then T.proximityTick() end
	M.NextCandidate()
	check(a.item ~= nil and M.IsCandidateActive(), 'AN: far and unknown candidates remain manually selectable')
	G.SlashCmdList.CPSMART('item')
	G.C_Map = { GetBestMapForUnit = function() return 88 end }
	G.C_QuestLog.GetQuestsOnMap = function() return { { questID = 703, mapID = 88, isQuestStart = false } } end
	T.fireEvent('ZONE_CHANGED_NEW_AREA')
	check(a.item == 'item:501', 'AN: finite far distance beats current-map POI without distance (0.13.7 tiers)')
	complete[703] = true
	T.fireEvent('QUEST_LOG_UPDATE')
	check(a.item == 'item:501' and not hasCandidate(M, 'item:503'), 'AN: completed bag-only quest clears')
	onQuest[701] = false
	T.fireEvent('QUEST_TURNED_IN')
	check(not hasCandidate(M, 'item:501'), 'AN: no longer active quest clears even with stale bag metadata')
	distance[702] = 150
	if T.proximityTick then T.proximityTick() end
	check(a.item == 'item:502', 'AN: remaining active bag item can own Y')
	extra = true
	T.button:SetAttribute('state-visible', 'hide') -- simulate [extrabar]
	T.fireEvent('UPDATE_EXTRA_ACTIONBAR')
	check(a.type == 'action' and a.action == 217 and next(T.button.overrides) == nil,
		'AN: native extra action still takes over and gets PAD4 back')
end

-- AO: explicit commands retry bag metadata that was unavailable at the last event.
do
	local ready, owned, usable = false, true, false
	local T, M = loadMod({ noEqb = true, setup = function()
		G.C_Container = {
			GetContainerNumSlots = function(bag) return bag == 0 and 2 or 0 end,
			GetContainerItemID = function(_, slot)
				if slot == 2 then return 522 end
				if owned then return 521 end
			end,
			GetContainerItemQuestInfo = function(_, slot)
				if slot == 2 then return { isQuestItem = true, questID = 751, isActive = false } end
				return { isQuestItem = true, questID = ready and 751 or nil, isActive = true }
			end,
		}
		G.C_QuestLog = {
			IsOnQuest = function(id) return id == 751 end,
			GetDistanceSqToQuest = function() return 1, true end,
		}
		G.C_Item = { IsUsableItem = function() return usable end, GetItemSpell = function() return 'Use', 1 end }
	end })
	T.fireEvent('BAG_UPDATE_DELAYED')
	check(#M.GetCandidates() == 1 and T.button.attrs.item == 'item:521',
		'AO: warm marker requires no quest ID or transient usability; quest starter excluded')
	ready = true
	G.SlashCmdList.CPSMART('candidates')
	check(#M.GetCandidates() == 1 and hasCandidate(M, 'item:521').meta.questID == 751 and T.button.attrs.item == 'item:521',
		'AO: explicit listing finds and auto-assigns the currently unusable bag item')
	owned = false
	G.SlashCmdList.CPSMART('candidates')
	check(#M.GetCandidates() == 0, 'AO: explicit listing drops a stale owned item')
	owned, usable = true, true
	G.SlashCmdList.CPSMART('next')
	check(M.IsCandidateActive() and T.button.attrs.item == 'item:521',
		'AO: explicit cycling finds and applies a newly readable bag item')
end

-- AP: a matching item-data event retries the cached carried-bag scan.
do
	local ready, near, spellID = false, false, 1
	local T, M = loadMod({ noEqb = true, modelOwnerBindings = true, setup = function(T)
		G.C_Container = {
			GetContainerNumSlots = function(bag) return bag == 0 and 1 or 0 end,
			GetContainerItemID = function()
				T.bagReads = (T.bagReads or 0) + 1
				return 531
			end,
			GetContainerItemQuestInfo = function()
				return { isQuestItem = false, questID = ready and 761 or nil, isActive = ready }
			end,
		}
		G.C_QuestLog = {
			IsOnQuest = function(id) return id == 761 end,
			GetDistanceSqToQuest = function() if near then return 1, true end end,
		}
		G.C_Item = { IsUsableItem = function() return true end, GetItemSpell = function() return 'Use', spellID end }
	end })
	T.fireEvent('BAG_UPDATE_DELAYED')
	local reads = T.bagReads
	ready = true
	T.fireEvent('ITEM_DATA_LOAD_RESULT', 532, true)
	T.fireEvent('ITEM_DATA_LOAD_RESULT', 531, false)
	check(T.bagReads == reads and #M.GetCandidates() == 0, 'AP: unrelated/failed item loads do not rescan')
	T.fireEvent('ITEM_DATA_LOAD_RESULT', 531, true)
	local candidate = hasCandidate(M, 'item:531')
	check(candidate and candidate.meta.autoReason == 'unknown-locality-fallback' and T.button.attrs.item == 'item:531',
		'AP: matching load discovers usable active ID without marker or locality')
	near, spellID = true, nil
	if T.proximityTick then T.proximityTick() end
	candidate = hasCandidate(M, 'item:531')
	check(candidate and candidate.meta.autoReason == 'no-use-spell' and T.button.attrs.item == nil,
		'AP: a local bag item without confirmed use evidence cannot own Y')
	spellID = 1
	if T.proximityTick then T.proximityTick() end
	check(T.button.attrs.item == 'item:531' and T.button.overrides.PAD4 == T.button,
		'AP: discovered item owns Y once its use spell is known')
end

-- AQ: native quest 12053 provides 36738 even when the map APIs know nothing.
do
	local distance, continent, competitor, poi, complete, usable, active = nil, nil, false, false, false, true, true
	local T, M = loadMod({ noEqb = true, modelOwnerBindings = true, setup = function()
		G.C_Container = {
			GetContainerNumSlots = function(bag) return bag == 0 and complete == 'hidden' and 1 or 0 end,
			GetContainerItemID = function() return 36738 end,
			GetContainerItemQuestInfo = function() return { isQuestItem = true, isActive = false } end,
		}
		G.GetQuestLogSpecialItemInfo = function(index)
		return index == 1 and 'item:36738' or 'item:36739', nil, nil, complete ~= 'hidden'
		end
		G.C_QuestLog = {
			GetNumQuestLogEntries = function() return competitor and 2 or 1 end,
			GetInfo = function(index) return { questID = 12052 + index, questLogIndex = index } end,
			IsOnQuest = function() return active end,
			IsComplete = function() return not not complete end,
			GetQuestsOnMap = function() return poi and { { questID = 12053, mapID = 88, isQuestStart = false } } or {} end,
			GetDistanceSqToQuest = function(id)
				if id == 12053 then return distance, continent end
				if competitor == 'near' then return 100, true end
			end,
		}
		G.C_Map = { GetBestMapForUnit = function() return 88 end }
		G.C_Item = { IsUsableItem = function(id) if id == 36738 then return usable end return false end,
			GetItemSpell = function() return 'Use', 1 end }
	end })
	local function checkAuto(item, reason, label)
		local candidate = hasCandidate(M, 'item:36738')
		check(T.button.attrs.item == item and candidate and candidate.meta.autoReason == reason,
			'AQ: ' .. label)
	end
	checkAuto('item:36738', 'unknown-locality-fallback', 'usable native item claims Y without POI/distance')
	check(T.button.overrides.PAD4 == T.button, 'AQ: fallback borrows PAD4')
	distance, continent, usable = 1000001, true, false
	T.fireEvent('QUEST_LOG_UPDATE')
	checkAuto('item:36738', 'distant-fallback', 'only far and currently unusable native item still claims Y')
	check(T.button.overrides.PAD4 == T.button, 'AQ: far unusable fallback borrows PAD4')
	distance, continent = nil, false
	T.fireEvent('QUEST_LOG_UPDATE')
	checkAuto('item:36738', 'off-continent-fallback', 'off-continent is distinct from unknown')
	continent, competitor = nil, true
	T.fireEvent('QUEST_LOG_UPDATE')
	checkAuto('item:36738', 'unknown-locality-fallback', 'multiple unknown candidates fall back in discovery order')
	distance, continent = 1000001, true
	T.fireEvent('QUEST_LOG_UPDATE')
	checkAuto('item:36738', 'distant-fallback', 'valid distance wins over unknown')
	T.button:Click()
	G.C_Map = nil
	G.C_QuestLog.GetNumQuestWatches = function() return 1 end
	G.C_QuestLog.GetQuestIDForQuestWatchIndex = function() return 12053 end
	G.C_QuestLog.GetLogIndexForQuestID = function() return 1 end
	competitor = 'near'
	T.fireEvent('QUEST_LOG_UPDATE')
	check(T.button.attrs.macrotext == nil and T.button.attrs.step == 1,
		'AQ: nearer untracked item without map API replaces watched click and resets targeting')
	checkAuto('item:36739', 'distant-fallback', 'nearby unusable candidate wins over the far candidate')
	competitor, usable, distance, continent = false, nil, nil, nil
	T.fireEvent('QUEST_LOG_UPDATE')
	checkAuto('item:36738', 'unknown-locality-fallback', 'unknown readiness does not invalidate a trusted native item')
	usable, complete = true, true
	T.fireEvent('QUEST_LOG_UPDATE')
	checkAuto(nil, 'quest-complete', 'completed quest blocks fallback despite showWhenComplete')
	complete = 'hidden'
	T.fireEvent('QUEST_LOG_UPDATE')
	check(not hasCandidate(M, 'item:36738') and T.button.attrs.item == nil,
		'AQ: a completed hidden special item stays out of the candidate list even with an actionable bag marker')
	complete, active = false, false
	T.fireEvent('QUEST_LOG_UPDATE')
	checkAuto(nil, 'quest-not-active', 'inactive quest blocks fallback')
end

-- Incoming loot with no native quest item link or locality.
do
	local slot, questID, competitors
	local rows = {
		{ 36738, true, nil, false }, -- duplicate stack with no linked quest
		{ 36739, true, 12054, true }, -- nearby
		{ 36740, true, 12055, false }, -- starter / inactive
		{ 36741, true, 12056, true }, -- complete
		{ 36742, true, nil, false }, -- collection, no use spell
		{ 36743, false, nil, false }, -- ordinary usable item
		{ 36740, true, nil, false }, -- duplicate cannot revive a starter
		{ 36741, true, nil, false }, -- duplicate cannot revive a completed quest
	}
	local T, M = loadMod({ noEqb = true, modelOwnerBindings = true, setup = function()
		G.C_Container = {
			GetContainerNumSlots = function(bag) return bag == 0 and (competitors and #rows + 1 or 1) or 0 end,
			GetContainerItemID = function(_, i) if i == 1 then return slot end return rows[i - 1][1] end,
			GetContainerItemQuestInfo = function(_, i)
				if i == 1 then return { isQuestItem = true, isActive = true, questID = questID } end
				local row = rows[i - 1]
				return { isQuestItem = row[2], questID = row[3], isActive = row[4] }
			end,
		}
		G.C_QuestLog = {
			IsOnQuest = function(id) return id ~= 12055 end,
			IsComplete = function(id) return id == 12056 end,
			GetDistanceSqToQuest = function(id) if id == 12054 then return 100, true end end,
		}
		G.C_Item = { IsUsableItem = function() return false end,
			GetItemSpell = function(id) if id ~= 36742 then return 'Use', 1 end end }
	end })
	slot, questID = 36738, 12053
	T.fireEvent('BAG_UPDATE_DELAYED')
	check(T.button.attrs.item == 'item:36738' and T.button.overrides.PAD4 == T.button
		and hasCandidate(M, 'item:36738').meta.source == 'bag',
		'AR: newly looted usable quest item claims Y without native special link or locality')
	questID = nil
	T.fireEvent('BAG_UPDATE_DELAYED')
	local marker = hasCandidate(M, 'item:36738')
	check(T.button.attrs.item == 'item:36738' and marker and marker.meta.questID == nil
		and marker.meta.autoEligible and marker.meta.autoReason == 'unknown-locality-fallback',
		'AR: an actionable marker without ID owns Y without inventing an association')
	competitors = true
	T.fireEvent('BAG_UPDATE_DELAYED')
	check(T.button.attrs.item == 'item:36739' and #M.GetCandidates() == 2 and hasCandidate(M, 'item:36738'),
		'AR: known near wins; duplicate, starter, completed, collection and unmarked rows add nothing')
	questID = 12053
	T.fireEvent('BAG_UPDATE_DELAYED')
	marker = hasCandidate(M, 'item:36738')
	check(marker and marker.meta.questID == 12053 and marker.meta.source == 'bag' and #M.GetCandidates() == 2,
		'AR: a verified stack retains its association over the no-ID duplicate')
end

-- AV: ranking tiers (0.13.7) -- blob > finite distance > localPOI > markerOnly
do
	local function setupRank(T)
		T.distances = {}
		T.poiQuests = {}
		T.blobQuests = {}
		G.C_QuestLog = {
			GetNumQuestLogEntries = function() return 2 end,
			GetInfo = function(i) return { questID = 20000 + i, questLogIndex = i } end,
			GetQuestIDForLogIndex = function(i) return 20000 + i end,
			IsOnQuest = function() return true end,
			IsComplete = function() return false end,
			GetQuestsOnMap = function()
				local rows = {}
				for qid in pairs(T.poiQuests) do
					rows[#rows + 1] = { questID = qid, mapID = 88, isQuestStart = false }
				end
				return rows
			end,
			GetDistanceSqToQuest = function(id)
				local d = T.distances[id]
				if d ~= nil then return d, true end
				return nil, false
			end,
		}
		G.GetQuestLogSpecialItemInfo = function(i)
			return i == 1 and 'item:40001' or 'item:40002'
		end
		G.C_Map = { GetBestMapForUnit = function() return 88 end }
		G.C_Item = { GetItemSpell = function() return 'Use', 1 end,
			IsUsableItem = function() return true end }
		G.C_Container = {
			GetContainerNumSlots = function() return 0 end,
			GetContainerItemID = function() return nil end,
			GetContainerItemQuestInfo = function() return {} end,
		}
	end
	-- (a) far localPOI (nil dist) vs near finite no-POI -> near wins
	local T, M = loadMod({ noEqb = true, modelOwnerBindings = true, setup = setupRank })
	T.distances = { [20002] = 10000 }
	T.poiQuests = { [20001] = true }
	T.fireEvent('QUEST_LOG_UPDATE')
	check(T.button.attrs.item == 'item:40002'
		and hasCandidate(M, 'item:40002').meta.autoReason == 'nearby',
		'AV-a: finite near (100yd) beats far localPOI with nil distance')
	-- (b) blob item nil-dist beats far localPOI AND beats near finite
	T.blobQuests[20001] = true
	T.fireEvent('QUEST_LOG_UPDATE')
	check(T.button.attrs.item == 'item:40001'
		and hasCandidate(M, 'item:40001').meta.autoReason == 'in-quest-area'
		and hasCandidate(M, 'item:40001').meta.inBlob == true,
		'AV-b: blob-inside nil-distance beats finite near and localPOI')
	-- (c) two blob items: nearer finite wins
	T.distances = { [20001] = 40000, [20002] = 100 }
	T.blobQuests[20002] = true
	T.fireEvent('QUEST_LOG_UPDATE')
	check(T.button.attrs.item == 'item:40002',
		'AV-c: nearer of two blob items wins (finite distance within tier)')
	-- blob+nil (20001) vs finite-near non-blob (20002): blob tier wins
	T.blobQuests[20002] = false
	T.distances = { [20001] = nil, [20002] = 100 }
	T.fireEvent('QUEST_LOG_UPDATE')
	check(T.button.attrs.item == 'item:40001',
		'AV-c: blob+nil-dist beats non-blob finite near')
	-- (g) blob leaving demotes on refresh
	T.blobQuests[20001] = false
	T.blobQuests[20002] = false
	T.fireEvent('QUEST_LOG_UPDATE')
	check(T.button.attrs.item == 'item:40002',
		'AV-g: blob leaving (re-read on refresh) demotes to finite-near winner')
	-- (f) manual selection overrides ranking
	check(M.GetCandidateIndex() == 1, 'AV-f: indexed candidate is ranking winner before manual cycle')
	M.slash('next')
	check(T.button.attrs.item == 'item:40001' and M.IsCandidateActive(),
		'AV-f: manual next overrides ranking pick')
	-- (e) only-candidate far item still auto-assigned (fallback preserved)
	local T5, M5 = loadMod({ noEqb = true, modelOwnerBindings = true, setup = setupRank })
	G.C_QuestLog.GetNumQuestLogEntries = function() return 1 end
	T5.distances = { [20001] = 4000000 }
	T5.fireEvent('QUEST_LOG_UPDATE')
	check(T5.button.attrs.item == 'item:40001'
		and hasCandidate(M5, 'item:40001').meta.autoReason == 'distant-fallback',
		'AV-e: only far candidate still auto-assigned (distant fallback)')
	-- (d) markerOnly bag unknown never beats a linked tier
	local TD, MD = loadMod({ noEqb = true, modelOwnerBindings = true, setup = function(Tx)
		setupRank(Tx)
		G.C_Container = {
			GetContainerNumSlots = function(bag) return bag == 0 and 1 or 0 end,
			GetContainerItemID = function() return 40009 end,
			GetContainerItemQuestInfo = function()
				return { isQuestItem = true, isActive = true }
			end,
		}
	end })
	TD.distances = {}
	TD.poiQuests = { [20001] = true }
	TD.fireEvent('BAG_UPDATE_DELAYED')
	check(TD.button.attrs.item == 'item:40001'
		and hasCandidate(MD, 'item:40009') ~= nil
		and hasCandidate(MD, 'item:40009').meta.autoReason == 'unknown-locality-fallback',
		'AV-d: markerOnly unknown never beats linked localPOI item')
end

-- AW: stale-payload revalidation + soft-target coalesced refresh (0.13.8)
do
	local function said(T, sub)
		for _, pr in ipairs(T.prints) do
			if pr:find(sub, 1, true) then return true end
		end
		return false
	end
	-- (a) assigned bag item removed -> payload clears (auto and manual), no resurrect
	do
		local removed = false
		local T, M = loadMod({ noEqb = true, modelOwnerBindings = true, setup = function()
			G.C_Container = {
				GetContainerNumSlots = function(bag) return (bag == 0 and not removed) and 1 or 0 end,
				GetContainerItemID = function() return 36738 end,
				GetContainerItemQuestInfo = function()
					return { isQuestItem = true, isActive = true, questID = 12053 }
				end,
			}
			G.C_QuestLog = {
				IsOnQuest = function() return true end,
				IsComplete = function() return false end,
				GetDistanceSqToQuest = function() return 100, true end,
			}
			G.C_Item = { GetItemSpell = function() return 'Use', 1 end,
				IsUsableItem = function() return true end,
				GetItemCount = function() return removed and 0 or 1 end }
		end })
		check(T.button.attrs.item == 'item:36738', 'AW-a: bag quest item assigned at load')
		M.slash('next')
		check(M.IsCandidateActive() and T.button.attrs.item == 'item:36738',
			'AW-a: manual pick stamped')
		removed = true
		T.fireEvent('BAG_UPDATE_DELAYED')
		check(T.button.attrs.item == nil and not M.IsCandidateActive(),
			'AW-a: item removed from bag clears manual pick + payload')
		check(said(T, 'stale-clear reason=item-gone'), 'AW-a: item-gone stale-clear logged')
		T.fireEvent('BAG_UPDATE_DELAYED')
		check(T.button.attrs.item == nil and not hasCandidate(M, 'item:36738'),
			'AW-a: removed candidate does not resurrect on next refresh')
	end
	-- (b) assigned spell unlearned -> clears to item path; relearn does not resurrect mode
	do
		local T, M = loadMod({ noEqb = true, modelOwnerBindings = true })
		M.slash('spell 12345')
		check(T.button.attrs.macroSpell1 ~= nil, 'AW-b: spell stamped (known/unknown API)')
		T.button:Click()
		T.playerSpells = { [12345] = false }
		T.fireEvent('SPELLS_CHANGED')
		check(M.GetDB().mode == 'item' and T.button.attrs.macroSpell1 == nil,
			'AW-b: unlearned spell clears assignment to item path')
		check(T.button.attrs.spell == nil and T.button.attrs.mode == 'item' and T.button.attrs.macrotext == nil
			and not T.button.overrides.PAD4, 'AW-b: unlearned spell revokes click and releases Y immediately')
		check(said(T, 'stale-clear reason=spell-gone'), 'AW-b: spell-gone stale-clear logged')
		T.playerSpells[12345] = true
		T.fireEvent('SPELLS_CHANGED')
		check(M.GetDB().mode == 'item',
			'AW-b: relearning does not resurrect spell mode (db.spell kept, mode stays item)')
	end
	-- (c) quest completes while manually picked -> cleared, no stale payload
	do
		local T, M = loadMod({ modelOwnerBindings = true, questItem = 'item:777' })
		M.slash('next')
		check(T.button.attrs.item == 'item:777' and M.IsCandidateActive(),
			'AW-c: manual pick stamped before completion')
		G.C_QuestLog.IsComplete = function() return true end
		T.fireEvent('QUEST_LOG_UPDATE')
		check(T.button.attrs.item == nil and not M.IsCandidateActive(),
			'AW-c: quest-complete clears manual pick + payload')
		check(said(T, 'stale-clear reason=quest-complete'), 'AW-c: quest-complete stale-clear logged')
	end
	-- (d) A disabled or abandoned manual pick cannot re-arm via a log refresh.
	do
		local T, M = loadMod({ modelOwnerBindings = true, questItem = 'item:777' })
		M.NextCandidate()
		M.SetEnabled(false, true)
		T.fireEvent('QUEST_LOG_UPDATE')
		T.button:Click()
		check(not T.button.attrs.item and not T.button.attrs.macroItem1 and not T.button.attrs.macrotext,
			'AW-d: disabled manual pick stays inert on refresh')
		M.SetEnabled(true, true)
		T.button:Click()
		check(T.button.attrs.macrotext ~= nil, 'AW-d: valid pick restored')
		G.C_QuestLog.IsOnQuest = function() return false end
		T.fireEvent('QUEST_LOG_UPDATE')
		check(not M.IsCandidateActive() and not T.button.attrs.item and not T.button.attrs.macrotext,
			'AW-d: explicit abandonment clears manual pick even with lingering log link')
	end
	-- (e) soft-target burst coalesces to exactly one refresh after flush
	do
		local installs = 0
		local T, M = loadMod({ modelOwnerBindings = true,
			iconFrames = { 'ConsolePortGroupCrossbar_PAD4' },
			setup = function(Tx)
				local yFrame = G.ConsolePortGroupCrossbar_PAD4
				if yFrame then yFrame.IsVisible = function() return true end end
				G.ConsolePortBarManager = {
					SetSmartCrossbarPresentation = function(_, w, read)
						installs = installs + 1
						Tx._provider = read
					end,
				}
			end })
		local afterLoad = installs
		for _ = 1, 5 do T.fireEvent('PLAYER_SOFT_INTERACT_CHANGED') end
		check(installs == afterLoad,
			'AW-e: burst of 5 soft events does not refresh synchronously (coalesced pending)')
		T.runTimers()
		check(installs == afterLoad + 1,
			'AW-e: exactly one coalesced refresh after flush')
		local kind = T._provider and T._provider()
		check(kind == 'item', 'AW-e: provider re-reads live payload after soft change')
	end
end

-- AS: loot proactively loads cold data for verified active bag associations.
do
	local id, loaded, requests, extra = nil, {}, {}, false
	local T, M = loadMod({ noEqb = true, modelOwnerBindings = true,
		hasExtraActionBar = function() return extra end, setup = function()
			G.C_Container = {
				GetContainerNumSlots = function(bag) return bag == 0 and (id and 1 or 0) or 0 end,
				GetContainerItemID = function() return id end,
				GetContainerItemQuestInfo = function()
					return {isQuestItem = id == 602, isActive = id ~= 602,
						questID = (id == 601 or id == 604) and 731 or nil}
				end,
			}
			G.C_QuestLog = {IsOnQuest = function(q) return q == 731 end}
			G.C_Item = {
				IsItemDataCachedByID = function(item) return loaded[item] == true end,
				RequestLoadItemDataByID = function(item) requests[item] = (requests[item] or 0) + 1 end,
				GetItemSpell = function(item) if loaded[item] then return 'Use', 555 end end,
				IsUsableItem = function() return false end,
			}
		end,
	})
	local a = T.button.attrs
	local function applied(item)
		return a.item == 'item:' .. item and T.button.overrides.PAD4 == T.button and not a.debugClicks
	end
	id = 601
	T.fireEvent('BAG_UPDATE_DELAYED')
	check(requests[id] == 1 and not a.item, 'AS: requests cold verified bag data without speculative payload')
	T.fireEvent('BAG_UPDATE_DELAYED')
	check(requests[id] == 1, 'AS: does not duplicate an outstanding item data request')
	T.fireEvent('ITEM_DATA_LOAD_RESULT', id, false)
	check(requests[id] == 1 and not a.item, 'AS: failed item load does not trigger immediate retry or claim')
	T.fireEvent('BAG_UPDATE_DELAYED')
	check(requests[id] == 2, 'AS: a later bag event retries a failed request')
	loaded[id] = true
	T.fireEvent('ITEM_DATA_LOAD_RESULT', id, true)
	check(applied(id), 'AS: successful load claims Y without pressing it')
	extra = true
	T.button:SetAttribute('state-visible', 'hide')
	T.fireEvent('UPDATE_EXTRA_ACTIONBAR')
	check(a.type == 'action' and a.action == 217 and not T.button.overrides.PAD4, 'AS: native handoff is unchanged')
	extra = false
	T.button:SetAttribute('state-visible', 'show')
	T.fireEvent('UPDATE_EXTRA_ACTIONBAR')
	check(applied(id), 'AS: native handoff returns Y to the verified applied item')
	id = 604; loaded[id] = true
	T.fireEvent('BAG_UPDATE_DELAYED')
	check(applied(id) and not requests[id], 'AS: cached bag loot immediately claims Y without a request')
	id = 602; T.combat = true
	T.fireEvent('BAG_UPDATE_DELAYED')
	loaded[id] = true
	T.fireEvent('ITEM_DATA_LOAD_RESULT', id, true)
	check(requests[id] == 1 and applied(604) and M.GetIconSnapshot().refreshPending,
		'AS: cold marker without ID requests data in combat but keeps the previous secure payload')
	T.combat = false
	T.fireEvent('PLAYER_REGEN_ENABLED')
	check(applied(id) and not M.GetIconSnapshot().refreshPending, 'AS: regen stamps deferred loot without a press')
	id = 603
	T.fireEvent('BAG_UPDATE_DELAYED')
	check(not a.item and not requests[id], 'AS: never requests or infers an unmarked item without ID')
end

-- AT: 0.11.22 ConsolePort native settings (Smart group) --------------------
do
	local function optHas(e, v)
		if not e or not e[1].options then return false end
		if e[1].options[v] ~= nil then return true end
		for _, o in ipairs(e[1].options) do if o == v then return true end end
		return false
	end
	local function entry(T, k) return T.cpVars and T.cpVars[k] or nil end

	-- (a) Registration payload: exact keys/types/defaults/group, head Smart.
	local T, M = loadMod({ cp = true })
	check(T.cpVars ~= nil, 'AT-a: AddVariables payload captured')
	local nvars = 0
	for _ in pairs(T.cpVars or {}) do nvars = nvars + 1 end
	check(nvars == 10, 'AT-a: exactly 10 registered Smart vars')
	local function expectSelect(key, def, opts)
		-- 0.13.3: selects are Data.Map (Korean option labels, same values).
		local e = entry(T, key)
		local ok = e ~= nil and e[1].ctor == 'Map' and e[1].val == def
		 and type(e.name) == 'string' and e.head == '스마트'
			and e.main == 'Interface' and type(e.sort) == 'number'
			and type(e[1].options[def]) == 'string' and e[1].options[def] ~= ''
		for _, o in ipairs(opts) do ok = ok and optHas(e, o) end
		check(ok, 'AT-a: ' .. key .. ' Map(' .. def .. ', Korean labels) head=스마트 main=Interface')
	end
	do
		local ee = entry(T, 'SmartEnabled')
		local ec = entry(T, 'SmartCastMode')
		check(ee ~= nil and ee[1].ctor == 'Bool' and ee[1].val == true
			and ee.head == '스마트' and ee.main == 'Interface'
			and ec ~= nil and type(ee.sort) == 'number' and ee.sort < ec.sort,
			'AT-a: SmartEnabled Bool(true) sorts before SmartCastMode')
	end
	do
		local eq = entry(T, 'SmartQuestItems')
		check(eq ~= nil and eq[1].ctor == 'Bool' and eq[1].val == true
			and type(eq.name) == 'string' and eq.head == '스마트' and eq.main == 'Interface',
			'AT-a: SmartQuestItems Bool(true) with 스마트 head group')
	end
	expectSelect('SmartCastMode', 'soft', { 'soft', 'aim' })
	expectSelect('SmartAnchor', 'cursor', { 'cursor', 'target' })
	expectSelect('SmartExtra', 'auto', { 'auto', 'on', 'off' })
	expectSelect('SmartBindParent', 'PAD4', { 'PAD4', 'ALT-PAD4', 'off' })
	expectSelect('SmartMode', 'item', { 'item', 'spell' })
	for _, k in ipairs({ 'SmartXhair', 'SmartIcon' }) do
		local e = entry(T, k)
		check(e ~= nil and e[1].ctor == 'Bool' and e[1].val == true
			and e.head == '스마트' and e.main == 'Interface',
			'AT-a: ' .. k .. ' Bool(true) head=Smart')
	end
	local se = entry(T, 'SmartSpell')
	check(se ~= nil and se[1].ctor == 'String' and se[1].val == ''
		and se.head == '스마트' and se.hide ~= true,
		'AT-a: SmartSpell String(\'\') visible (core Field + EditBox widget, no Keyboard dep)')
	check(entry(T, 'SmartBindMode') == nil and entry(T, 'SmartBind') == nil
		and entry(T, 'SmartCandidates') == nil and entry(T, 'SmartAnchorMigrated') == nil,
		'AT-a: bindMode/bind/candidates/anchorMigrated never registered')
	check(M.IsCPReady() and M.IsCPRegistered(), 'AT-a: CP ready+registered flags set')
	check(M.GetDB().enabled == true and M.GetDB().questItems == true and M.GetDB().castmode == 'soft' and M.GetDB().anchor == 'cursor'
		and M.GetDB().extra == 'auto' and M.GetDB().bindParent == 'PAD4'
		and M.GetDB().xhair == true and M.GetDB().icon == true
		and M.GetDB().mode == 'item', 'AT-a: cache synced from registry defaults')

	-- (b) Seed-once: legacy CPEQDB keys actually present seed the registry;
	-- a later registry change is never overwritten by a reseed.
	local T2, M2 = loadMod({ cp = true, dbSeed = {
		castmode = 'aim', xhair = false, mode = 'spell',
		spell = { id = 12345, name = 'Fake AoE Spell' } } })
	check(T2.cpStore.SmartCastMode == 'aim' and T2.cpStore.SmartXhair == false
		and T2.cpStore.SmartSpell == 'Fake AoE Spell'
		and T2.cpStore.SmartMode == 'spell',
		'AT-b: legacy castmode/xhair/spell/mode seeded into registry once')
	check(M2.GetDB().castmode == 'aim' and M2.GetDB().spell.name == 'Fake AoE Spell',
		'AT-b: cache synced from seeded registry values')
	check(T2.button.attrs.macroSpell1 == aimBody('/cast', 'Fake AoE Spell'),
		'AT-b: initial stamp uses seeded aim+spell (sync before ensureButton)')
	check(M2.GetDB().cpSettingsSeeded == true, 'AT-b: seeded flag stored in CPEQDB')
	T2.cpWrite('SmartCastMode', 'soft')
	check(M2.GetDB().castmode == 'soft', 'AT-b: registry change applies live')
	local T2b, M2b = loadMod({ cp = true, cpStoreShared = T2.cpStore,
		dbSeed = { castmode = 'aim', cpSettingsSeeded = true } })
	check(M2b.GetDB().castmode == 'soft' and T2b.cpStore.SmartCastMode == 'soft',
		'AT-b: second load does not overwrite later registry soft with legacy aim')
	-- Presence guard: with no seeded flag, an existing saved registry
	-- value still blocks reseeding a legacy key.
	local T2c, M2c = loadMod({ cp = true, cpSaved = { SmartCastMode = 'aim' },
		dbSeed = { castmode = 'soft' } })
	check(T2c.cpStore.SmartCastMode == 'aim' and M2c.GetDB().castmode == 'aim',
		'AT-b: saved registry presence blocks legacy reseed (raw presence check)')

	-- (c) Castmode callback routes through setCastMode: stamp out of
	-- combat, pending (no stamp) in combat, applied on regen; quiet.
	local T3, M3 = loadMod({ cp = true })
	check(T3.button.attrs.macroItem1 == useSoft('item:12345'),
		'AT-c: default soft stamp before callback')
	local printsBefore = #T3.prints
	T3.cpWrite('SmartCastMode', 'aim')
	check(M3.GetDB().castmode == 'aim'
		and T3.button.attrs.macroItem1 == aimBody('/use', 'item:12345'),
		'AT-c: castmode callback stamps aim macro via existing apply path')
	check(#T3.prints == printsBefore, 'AT-c: CP callback is quiet (no slash say)')
	T3.combat = true
	T3.cpWrite('SmartCastMode', 'soft')
	check(M3.GetDB().castmode == 'soft'
		and T3.button.attrs.macroItem1 == aimBody('/use', 'item:12345')
		and M3.IsPending(),
		'AT-c: in-combat callback persists + pending, never stamps directly')
	T3.combat = false
	T3.fireEvent('PLAYER_REGEN_ENABLED')
	check(T3.button.attrs.macroItem1 == useSoft('item:12345') and not M3.IsPending(),
		'AT-c: regen applies the deferred castmode stamp')

	-- (d) BindParent callback goes through updateBinding (pendingBind in
	-- combat; protected snippet/driver writes out of combat only).
	local T4, M4 = loadMod({ cp = true })
	check(M4.GetDB().bindParent == 'PAD4' and M4.GetStateDriver() ~= nil,
		'AT-d: default PAD4 snippet driver present')
	T4.cpWrite('SmartBindParent', 'off')
	check(M4.GetDB().bindParent == 'off' and M4.GetStateDriver() == nil,
		'AT-d: bindParent=off callback clears snippet via updateBinding')
	T4.combat = true
	T4.cpWrite('SmartBindParent', 'PAD4')
	check(M4.GetDB().bindParent == 'PAD4' and M4.IsPendingBind()
		and M4.GetStateDriver() == nil,
		'AT-d: in-combat bindParent persists + pendingBind, driver untouched')
	T4.combat = false
	T4.fireEvent('PLAYER_REGEN_ENABLED')
	check(M4.GetStateDriver() ~= nil and not M4.IsPendingBind(),
		'AT-d: regen applies deferred binding snippet')

	-- (e) Slash write-through: every slash setter mirrors into the registry.
	local T5, M5 = loadMod({ cp = true })
	M5.slash('castmode aim')
	check(T5.cpStore.SmartCastMode == 'aim' and M5.GetDB().castmode == 'aim',
		'AT-e: slash castmode writes registry + cache')
	local lastW = T5.cpWrites[#T5.cpWrites]
	check(lastW ~= nil and lastW.key == 'SmartCastMode' and lastW.value == 'aim',
		'AT-e: slash castmode registry write recorded (spy)')
	M5.slash('anchor target')
	check(T5.cpStore.SmartAnchor == 'target'
		and T5.button.attrs.macroItem2:find('@target', 1, true) ~= nil,
		'AT-e: slash anchor writes registry + restamps')
	M5.slash('spell 67890')
	check(T5.cpStore.SmartSpell == 'Second Spell' and T5.cpStore.SmartMode == 'spell'
		and M5.GetDB().mode == 'spell', 'AT-e: slash spell writes spell+mode registry')
	M5.slash('item')
	check(T5.cpStore.SmartMode == 'item' and M5.GetDB().mode == 'item',
		'AT-e: slash item writes mode registry')
	M5.slash('xhair off')
	check(T5.cpStore.SmartXhair == false and M5.GetDB().xhair == false,
		'AT-e: slash xhair writes registry (false)')
	M5.slash('icon off')
	check(T5.cpStore.SmartIcon == false and M5.GetDB().icon == false,
		'AT-e: slash icon writes registry (false)')
	M5.slash('bind alt')
	check(T5.cpStore.SmartBindParent == 'ALT-PAD4' and M5.GetDB().bindParent == 'ALT-PAD4',
		'AT-e: slash bind writes registry')
	M5.slash('extra on')
	check(T5.cpStore.SmartExtra == 'on' and M5.GetDB().extra == 'on',
		'AT-e: slash extra writes registry')
	M5.slash('castmode bogus')
	check(T5.cpStore.SmartCastMode == 'aim',
		'AT-e: invalid slash castmode leaves registry unchanged')

	-- (f) Spell callback: resolves through setSpell; empty/unknown no-op;
	-- combat defers the stamp via the existing pending path.
	local T6, M6 = loadMod({ cp = true })
	T6.cpWrite('SmartSpell', '67890')
	check(M6.GetDB().spell.name == 'Second Spell' and M6.GetDB().mode == 'spell'
		and T6.button.attrs.macroSpell1 == castSoft('Second Spell'),
		'AT-f: spell callback resolves + stamps spell macro via setSpell')
	T6.cpWrite('SmartSpell', '')
	check(M6.GetDB().spell.name == 'Second Spell' and M6.GetDB().mode == 'spell',
		'AT-f: empty spell string is a no-op (slash remains authoritative)')
	T6.cpWrite('SmartSpell', '999999')
	check(M6.GetDB().spell.name == 'Second Spell',
		'AT-f: unknown spell id leaves spell unchanged')
	T6.combat = true
	T6.cpWrite('SmartSpell', '12345')
	check(M6.GetDB().spell.name == 'Fake AoE Spell' and M6.IsPending()
		and T6.button.attrs.macroSpell1 == castSoft('Second Spell'),
		'AT-f: in-combat spell callback persists + pending, stamp deferred')
	T6.combat = false
	T6.fireEvent('PLAYER_REGEN_ENABLED')
	check(T6.button.attrs.macroSpell1 == castSoft('Fake AoE Spell'),
		'AT-f: regen stamps deferred spell')

	-- (g) Remaining callbacks: extra/mode/icon/xhair/anchor.
	local T7, M7 = loadMod({ cp = true })
	T7.cpWrite('SmartExtra', 'on')
	check(M7.GetDB().extra == 'on' and M7.IsUseAction()
		and T7.button.attrs.type == 'action',
		'AT-g: extra=on callback applies action state via setExtra/stamp')
	T7.cpWrite('SmartExtra', 'off')
	check(M7.GetDB().extra == 'off' and not M7.IsUseAction(),
		'AT-g: extra=off callback leaves action state')
	T7.cpWrite('SmartAnchor', 'target')
	check(M7.GetDB().anchor == 'target'
		and T7.button.attrs.macroItem2:find('@target', 1, true) ~= nil,
		'AT-g: anchor callback restamps via setAnchor')
	T7.cpWrite('SmartIcon', false)
	check(M7.GetDB().icon == false, 'AT-g: icon callback updates cache')
	T7.cpWrite('SmartXhair', false)
	check(M7.GetDB().xhair == false, 'AT-g: xhair callback updates cache')
	T7.cpWrite('SmartMode', 'spell')
	check(M7.GetDB().mode == 'spell', 'AT-g: mode callback updates cache')

	-- (h) No-CP fallback unchanged; GetData fallback registration path.
	local T8, M8 = loadMod()
	check(not M8.IsCPReady() and not M8.IsCPRegistered() and T8.cpVars == nil,
		'AT-h: no-CP env never registers (fallback unchanged)')
	M8.slash('castmode aim')
	check(M8.GetDB().castmode == 'aim',
		'AT-h: slash still works from CPEQDB without CP')
	local T9, M9 = loadMod({ cp = true, cpNoAPI = true })
	check(T9.cpVars ~= nil and M9.IsCPRegistered()
		and T9.cpVars.SmartCastMode.head == '스마트',
		'AT-h: registration via GetData + local Define fallback (no LinkEnv)')

	-- (i) SmartEnabled master toggle (0.12.1): callback clears presentation
	-- and hides the button through the existing stamp path; on restores;
	-- SmartExtra is never rewritten by the toggle; slash writes through;
	-- a saved registry value wins on reload (no legacy seed for this key).
	local TI, MI = loadMod({ cp = true })
	check(MI.GetDB().enabled == true and TI.button:IsShown(),
		'AT-i: module on by default, button shown')
	TI.cpWrite('SmartEnabled', false)
	check(MI.GetDB().enabled == false and MI.GetDB().extra == 'auto'
		and TI.cpStore.SmartExtra == nil,
		'AT-i: callback off updates cache only (SmartExtra untouched)')
	check(TI.button.attrs.macroItem1 == nil and TI.button.attrs.item == nil
		and TI.button.attrs.macroSpell1 == nil and MI.GetFallback() == 'none',
		'AT-i: callback off clears payload via stamp path (extra=auto, no payload)')
	check(not TI.button:IsShown(), 'AT-i: callback off hides CPEQButton')
	TI.cpWrite('SmartEnabled', true)
	check(MI.GetDB().enabled == true and TI.button:IsShown()
		and TI.button.attrs.macroItem1 == useSoft('item:12345'),
		'AT-i: callback on restamps prior behavior and shows button')
	-- combat: persist + pending only, applied on regen
	TI.combat = true
	TI.cpWrite('SmartEnabled', false)
	check(MI.GetDB().enabled == false and MI.IsPending()
		and TI.button.attrs.macroItem1 == useSoft('item:12345'),
		'AT-i: in-combat off persists + pending, never stamps directly')
	TI.combat = false
	TI.fireEvent('PLAYER_REGEN_ENABLED')
	check(TI.button.attrs.macroItem1 == nil and MI.GetFallback() == 'none',
		'AT-i: regen applies the deferred module-off clear')
	MI.slash('on')
	check(TI.cpStore.SmartEnabled == true and MI.GetDB().enabled == true,
		'AT-i: slash on writes registry + cache')
	local lastWI = TI.cpWrites[#TI.cpWrites]
	check(lastWI ~= nil and lastWI.key == 'SmartEnabled' and lastWI.value == true,
		'AT-i: slash on registry write recorded (spy)')
	MI.slash('off')
	check(TI.cpStore.SmartEnabled == false and MI.GetDB().enabled == false,
		'AT-i: slash off writes registry + cache')
	MI.slash('on bogus')
	check(TI.cpStore.SmartEnabled == false and MI.GetDB().enabled == false,
		'AT-i: slash on with junk arg changes nothing')
	check(TI.prints[#TI.prints]:find('usage: /cpsmart on|off', 1, true) ~= nil,
		'AT-i: invalid slash toggle prints usage')
	MI.slash('on')
	-- reload persistence: saved registry false wins, no reseed (no legacy key)
	local TI2, MI2 = loadMod({ cp = true, cpSaved = { SmartEnabled = false } })
	check(MI2.GetDB().enabled == false and TI2.cpStore.SmartEnabled == false,
		'AT-i: reload keeps saved SmartEnabled=false (no reseed overwrite)')
	local TI3, MI3 = loadMod({ cp = true })
	check(MI3.GetDB().enabled == true and TI3.cpStore.SmartEnabled == nil,
		'AT-i: fresh registry defaults SmartEnabled=true without seeding')

	-- (j) SmartQuestItems toggle (0.13.0): gates quest-item candidates at
	-- selection entry only; spell and native-extra paths untouched.
	local TQ, MQ = loadMod({ cp = true })
	check(MQ.GetDB().questItems == true and TQ.button.attrs.macroItem1 == useSoft('item:12345'),
		'AT-j: quest items on by default, item payload stamped')
	TQ.cpWrite('SmartQuestItems', false)
	check(MQ.GetDB().questItems == false and TQ.button.attrs.macroItem1 == nil
		and MQ.GetFallback() == 'none',
		'AT-j: questItems off clears item payload (no quest-item candidate)')
	TQ.cpWrite('SmartQuestItems', true)
	check(TQ.button.attrs.macroItem1 == useSoft('item:12345'),
		'AT-j: questItems on restamps the item payload')
	MQ.slash('spell 12345')
	TQ.cpWrite('SmartQuestItems', false)
	check(TQ.button.attrs.macroSpell1 == castSoft('Fake AoE Spell'),
		'AT-j: spell path untouched by questItems off')
	MQ.slash('extra on')
	check(MQ.IsUseAction() == true and TQ.button.attrs.type == 'action',
		'AT-j: native extra path untouched by questItems off')
	local TQ2, MQ2 = loadMod({ cp = true, cpSaved = { SmartQuestItems = false } })
	check(MQ2.GetDB().questItems == false and TQ2.button.attrs.macroItem1 == nil,
		'AT-j: reload keeps saved SmartQuestItems=false')
end

-- Dundun report (0.13.17): what the CP_Dundun macro's /run prints after
-- `/tm [exists] 8` — found, or the delve/bountiful context for "not found".
do
	-- found: target exists → found message (no delve APIs consulted)
	local T, M = loadMod({})
	G.UnitExists = function() return true end
	check(M.DundunReport() == 'found'
		and (T.prints[#T.prints] or ''):find('둔둔 찾음', 1, true) ~= nil,
		'D: found target prints 둔둔 찾음')

	-- not found, and C_PartyInfo says we are not in a delve
	local T2, M2 = loadMod({})
	G.UnitExists = function() return false end
	G.C_PartyInfo = { IsDelveInProgress = function() return false end }
	check(M2.DundunReport() == 'not-in-delve'
		and (T2.prints[#T2.prints] or ''):find('던전 안이 아님', 1, true) ~= nil,
		'D: outside a delve reports not-in-delve')

	-- in a delve, bountiful pin → not-in-range message
	local T3, M3 = loadMod({})
	G.UnitExists = function() return false end
	G.C_PartyInfo = { IsDelveInProgress = function() return true end }
	G.GetInstanceInfo = function() return '테스트 던전', 'scenario', 208 end
	G.C_Map = {
		GetBestMapForUnit = function() return 2512 end,
		GetMapInfo = function(id)
			if id == 2512 then return { name = '테스트 던전', parentMapID = 2393 } end
			if id == 2393 then return { name = '지역', parentMapID = 0 } end
			return nil
		end,
	}
	G.C_AreaPoiInfo = {
		GetDelvesForMap = function(zone) return zone == 2393 and { 7 } or {} end,
		GetAreaPOIInfo = function() return { name = '테스트 던전', linkedUiMapID = 2512, atlasName = 'delves-bountiful' } end,
	}
	check(M3.DundunReport() == 'not-in-range'
		and (T3.prints[#T3.prints] or ''):find('풍요 던전', 1, true) ~= nil,
		'D: bountiful delve reports not-in-range')

	-- in a delve, pin is not bountiful → not-bountiful message
	G.C_AreaPoiInfo.GetAreaPOIInfo = function() return { name = '테스트 던전', linkedUiMapID = 2512, atlasName = 'delves-normal' } end
	check(M3.DundunReport() == 'not-bountiful'
		and (T3.prints[#T3.prints] or ''):find('풍요 던전이 아님', 1, true) ~= nil,
		'D: non-bountiful delve reports not-bountiful')

	-- in a delve but no map API → generic not-found message
	local T4, M4 = loadMod({})
	G.UnitExists = function() return false end
	G.C_PartyInfo = { IsDelveInProgress = function() return true end }
	G.GetInstanceInfo = function() return '테스트 던전', 'scenario', 208 end
	G.C_Map = nil
	G.C_AreaPoiInfo = nil
	check(M4.DundunReport() == 'not-found'
		and (T4.prints[#T4.prints] or ''):find('둔둔 못 찾음', 1, true) ~= nil,
		'D: missing map APIs falls back to generic not-found')

	-- difficulty-208 fallback when C_PartyInfo is absent
	local T5, M5 = loadMod({})
	G.UnitExists = function() return false end
	G.C_PartyInfo = nil
	G.GetInstanceInfo = function() return '테스트 던전', 'scenario', 208 end
	G.C_Map = nil
	G.C_AreaPoiInfo = nil
	check(M5.DundunReport() == 'not-found',
		'D: difficulty 208 fallback recognizes the delve')

	-- clean the stubs so later blocks do not see them
	G.UnitExists = nil
	G.C_PartyInfo = nil
	G.C_Map = nil
	G.C_AreaPoiInfo = nil
	G.GetInstanceInfo = nil
end

local totalForbidden = 0
for _, T in ipairs(ALL) do totalForbidden = totalForbidden + T.forbidden end
check(totalForbidden == 0, 'Z: forbidden APIs called 0 times (all scenarios)')

realPrint(('RESULT passed=%d failed=%d scenarios=%d'):format(passed, failed, #ALL))
if failed > 0 then os.exit(1) end
