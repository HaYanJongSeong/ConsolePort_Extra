-- Merged-addon load test (0.12.0): Smart + SoftTip + FishAssist load
-- sequentially into ONE game-like stub env, all receiving the same
-- (addonName, envTable) pair the client gives one addon. Asserts:
-- no load/ADDON_LOADED errors, all three CP AddVariables payloads with
-- their own heads, key frames from every module, every module's slash
-- handlers, and SavedVariables adoption per module (values merged,
-- FishAssist table identity preserved) with NO global SV overwrites.
-- Run: luajit tests/test-merged-load.lua

local realPrint = print
local src = debug.getinfo and debug.getinfo(1, 'S').source or nil
local file = (src and src:match('^@(.+)$')) or 'tests/test-merged-load.lua'
local testsDir = file:match('^(.*)/[^/]*$') or '.'
local root = testsDir:match('^(.*)/[^/]*$') or '.'

local passed, failed = 0, 0
local function check(cond, msg)
	if cond then passed = passed + 1
	else failed = failed + 1; realPrint('FAIL: ' .. msg) end
end

local G = _G
local ADDON_NAME = 'ConsolePort_SmartExtraButton'

-- ---- frame stub (union of the three modules' file-scope needs) ----
local T = { frames = {}, prints = {}, cpCaptures = {}, cpCallbacks = {},
	cpStore = {}, cpDefaults = {}, created = {} }
local function newFrame(kind, name, parent, template)
	local fr = {
		kind = kind, name = name, parent = parent, template = template,
		attrs = {}, _events = {}, _scripts = {}, _shown = true, _enabled = true,
	}
	local function mkn(fn) return fn end
	fr.RegisterEvent = function(self, e) self._events[e] = true end
	fr.RegisterUnitEvent = function(self, e) self._events[e] = true end
	fr.SetScript = function(self, k, fn) self._scripts[k] = fn end
	fr.GetScript = function(self, k) return self._scripts[k] end
	fr.HookScript = function(self, k, fn) self._scripts[k] = fn end
	fr.RegisterForClicks = function(self, ...) self.clicks = { ... } end
	fr.SetAttribute = function(self, k, v) if v == nil then self.attrs[k] = nil else self.attrs[k] = v end end
	fr.GetAttribute = function(self, k) return self.attrs[k] end
	fr.SetFrameRef = function(self, k, f) self.attrs['frameref-' .. k] = f end
	fr.GetFrameRef = function(self, k) return self.attrs['frameref-' .. k] end
	fr.GetName = function(self) return self.name end
	fr.Show = function(self) self._shown = true end
	fr.Hide = function(self) self._shown = false end
	fr.IsShown = function(self) return self._shown end
	fr.IsVisible = function(self) return self._shown end
	fr.Enable = function(self) self._enabled = true end
	fr.Disable = function(self) self._enabled = false end
	fr.IsEnabled = function(self) return self._enabled end
	fr.SetPoint = function(self, ...) self.point = { ... } end
	fr.GetPoint = function(self) if self.point then return unpack(self.point) end end
	fr.ClearAllPoints = function(self) self.point = nil end
	fr.SetAllPoints = function(self, ...) self.allPoints = { ... } end
	fr.SetSize = function(self, w, h) self.size = { w, h } end
	fr.GetSize = function(self) return self.size and self.size[1] or 0, self.size and self.size[2] or 0 end
	fr.SetScale = function(self, s) self.scale = s end
	fr.GetScale = function(self) return self.scale or 1 end
	fr.SetAlpha = function(self, a) self.alpha = a end
	fr.GetAlpha = function(self) return self.alpha or 1 end
	fr.SetFrameStrata = function(self, s) self.strata = s end
	fr.GetFrameStrata = function(self) return self.strata end
	fr.SetFrameLevel = function(self, l) self.level = l end
	fr.GetFrameLevel = function(self) return self.level or 0 end
	fr.GetEffectiveAlpha = function(self) return self.alpha or 1 end
	fr.SetClampedToScreen = function(self, v) self.clamped = v end
	fr.SetBackdrop = function(self, ...) end
	fr.SetBackdropColor = function(self, ...) end
	fr.SetBackdropBorderColor = function(self, ...) end
	fr.EnableMouse = function(self, v) self.mouse = v end
	fr.ClearBindings = function(self) end
	fr.SetBindingClick = function(self, ...) return true end
	fr.GetLeft = function(self) return 0 end
	fr.GetRight = function(self) return 100 end
	fr.GetBottom = function(self) return 0 end
	fr.GetTop = function(self) return 100 end
	fr.GetCenter = function(self) return 50, 50 end
	fr.CreateTexture = function(self, layer, subtype)
		local tex = { layer = layer, subtype = subtype, _shown = true }
		tex.SetTexture = function(s, p) s.path = p end
		tex.GetTexture = function(s) return s.path end
		tex.SetVertexColor = function(s, ...) s.vertexColor = { ... } end
		tex.SetBlendMode = function(s, m) s.blendMode = m end
		tex.SetAllPoints = function(s, t) s.allPoints = t end
		tex.Show = function(s) s._shown = true end
		tex.Hide = function(s) s._shown = false end
		tex.IsShown = function(s) return s._shown end
		tex.SetSize = function(s, w, h) s.size = { w, h } end
		tex.SetPoint = function(s, ...) s.point = { ... } end
		tex.SetAlpha = function(s, a) s.alpha = a end
		return tex
	end
	fr.CreateAnimationGroup = function(self)
		local grp = { _scripts = {} }
		grp.SetScript = function(s, k, fn) s._scripts[k] = fn end
		grp.CreateAnimation = function(s, kind2)
			local an = { duration = nil }
			an.SetDuration = function(a, d) a.duration = d end
			an.SetScaleFrom = function(a, x, y) a.from = { x, y } end
			an.SetScaleTo = function(a, x, y) a.to = { x, y } end
			an.SetSmoothProgress = function(a, s2) end
			an.SetSmoothing = function(a, s2) end
			an.SetScript = function(a, k, fn) end
			return an
		end
		grp.Play = function(s, rev) s.played = rev end
		grp.SetScript = function(s, k, fn) s._scripts[k] = fn end
		return grp
	end
	fr.CreateFontString = function(self, layer, subtype)
		local fs = { text = nil, _shown = true }
		fs.SetText = function(s, t) s.text = t end
		fs.GetText = function(s) return s.text end
		fs.SetPoint = function(s, ...) end
		fs.Show = function(s) s._shown = true end
		fr.fontStrings = fr.fontStrings or {}
		fr.fontStrings[#fr.fontStrings + 1] = fs
		return fs
	end
	fr.SetOwner = function(self, ...) end
	fr.SetItemByID = function(self, ...) end
	fr.SetSpellByID = function(self, ...) end
	fr.SetText = function(self, t) self.text = t end
	fr.GetText = function(self) return self.text end
	fr.ClearAllPoints = fr.ClearAllPoints and fr.ClearAllPoints or function(self) self.point = nil end
	T.created[#T.created + 1] = fr
	if name then T.frames[name] = fr; G[name] = fr end
	return fr
end
G.CreateFrame = newFrame
G.UIParent = { GetEffectiveScale = function() return 1 end, IsShown = function() return true end }

-- ---- host API stubs ----
G.print = function(...)
	local parts = {}
	for i = 1, select('#', ...) do parts[i] = tostring((select(i, ...))) end
	T.prints[#T.prints + 1] = table.concat(parts, '\t')
end
G.InCombatLockdown = function() return false end
G.GetTime = function() return 100 end
G.GetLocale = function() return 'enUS' end
G.GetScreenHeight = function() return 1000 end
G.GetScreenWidth = function() return 1600 end
G.GetCVar = function() return '0' end
G.SetCVar = function() return true end
G.GetCVarBool = function() return false end
G.GetBindingAction = function() return nil end
G.GetBindingKey = function() return nil end
G.RegisterStateDriver = function() end
G.UnregisterStateDriver = function() end
G.SecureHandlerWrapScript = function(...) T.wrapped = { ... } end
G.RunNextFrame = function(fn) T.nextFrame = fn end
G.C_Timer = {
	After = function(_, fn) T.timers = T.timers or {}; T.timers[#T.timers + 1] = fn end,
	NewTicker = function(interval, fn) return { Cancel = function() end } end,
}
G.C_AddOns = { IsAddOnLoaded = function(n) return n == 'ConsolePort_SoftTip' end }
G.IsAddOnLoaded = function(n) return n == 'ConsolePort_SoftTip' end
G.GetMacroIndexByName = function() return 0 end
G.CreateMacro = function() return 1 end
G.GetMacroInfo = function() return nil end
G.GetMacroInfoByName = function() return nil end
G.EditMacro = function() end
G.C_Spell = {
	GetSpellName = function(id) return 'Fake Spell' end,
	GetSpellInfo = function(x) return { name = 'Fake Spell', spellID = 12345 } end,
	GetSpellTexture = function() return 134400 end,
}
G.GetSpellInfo = function() return 'Fake Spell', nil, nil, nil, nil, nil, 12345 end
G.C_QuestLog = {
	GetNumQuestLogEntries = function() return 0 end,
	GetNumQuestWatches = function() return 0 end,
	GetNumWorldQuestWatches = function() return 0 end,
}
G.GetQuestLogSpecialItemInfo = function() return nil end
G.UnitExists = function() return false end
G.UnitGUID = function() return nil end
G.UnitReaction = function() return nil end
G.UnitIsGameObject = function() return false end
G.UnitCanAttack = function() return false end
G.UnitIsEnemy = function() return false end
G.GetMouseFocus = function() return nil end
T.hookCounts = {}
G.hooksecurefunc = function(a, b, c)
	if type(a) == 'table' and type(b) == 'string' and type(c) == 'function' then
		local orig = a[b]
		a[b] = function(self, ...)
			local r = orig and orig(self, ...)
			c(self, ...)
			return r
		end
		return true
	end
	return false
end
G.ChatFrameUtil = { AddMessageEventFilter = function(event, filter)
	T.hookCounts[event] = (T.hookCounts[event] or 0) + 1
	T[event] = filter
end }
G.ChatFrame_MessageEventHandler = function(frame, event, arg1)
	if T[event] and T[event](frame, event, arg1) then return true end
	T.chatLog = T.chatLog or {}
	T.chatLog[#T.chatLog + 1] = arg1
	return nil
end
G.INTERFACE_LABEL = 'Interface'
G.SlashCmdList = {}

-- ---- one CP registry mock shared by all three modules ----
local DataMock = {
	Bool = function(v) return { ctor = 'Bool', val = v, Get = function(self) return self.val end } end,
	String = function(v) return { ctor = 'String', val = v, Get = function(self) return self.val end } end,
	Number = function(v, step, signed) return { ctor = 'Number', val = v, step = step, Get = function(self) return self.val end } end,
	Range = function(v, step, min, max) return { ctor = 'Range', val = v, step = step, min = min, max = max, Get = function(self) return self.val end } end,
	Select = function(v, ...)
		local o = { ... }
		return { ctor = 'Select', val = v, options = o, Get = function(self) return self.val end }
	end,
	Map = function(v, opts) return { ctor = 'Map', val = v, options = opts, Get = function(self) return self.val end } end,
}
local cpHead, cpMain, cpSort = '', '', 0
local function DefineMock(v1, v2, startIndex)
	if type(v1) == 'string' then cpHead, cpMain, cpSort = v1, v2, startIndex or 0; return nil end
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
		for _, cb in ipairs(T.cpCallbacks['Settings/' .. key] or {}) do pcall(cb.fn, cb.owner, val) end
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
	AddVariables = function(self, vars)
		T.cpCaptures[#T.cpCaptures + 1] = vars
		for k, e in pairs(vars) do T.cpDefaults[k] = e[1]:Get() end
	end,
	GetData = function(self) return cpdb end,
	GetCurrentBindings = function() return nil end,
}
G.CPAPI = {
	LinkEnv = function(name, env)
		env = env or {}
		env.db = cpdb
		return DefineMock, DataMock, env, cpdb, name, nil
	end,
}
G.ConsolePortSettings = T.cpStore

-- ---- load all three modules into the ONE env (game order: Smart, SoftTip, Fish) ----
local env = {}
local modules = {
	{ file = root .. '/Core.lua', label = 'Core' },
	{ file = root .. '/Candidates.lua', label = 'Candidates' },
	{ file = root .. '/Actions.lua', label = 'Actions' },
	{ file = root .. '/Presentation.lua', label = 'Presentation' },
	{ file = root .. '/Crosshair.lua', label = 'Crosshair(SoftTip)' },
	{ file = root .. '/FishAssist.lua', label = 'FishAssist' },
}
local returns = {}
for _, m in ipairs(modules) do
	local chunk, err = loadfile(m.file)
	check(chunk ~= nil, 'merged: ' .. m.label .. ' loadfile (' .. tostring(err) .. ')')
	if chunk then
		local ok, r = pcall(chunk, ADDON_NAME, env)
		check(ok, 'merged: ' .. m.label .. ' file scope runs (' .. tostring(r) .. ')')
		returns[m.label] = ok and r or nil
	end
end

-- Client loads SavedVariables after file scope, before ADDON_LOADED.
local presetCPEQ = { castmode = 'aim' }
local presetSoft = { x = 5, y = 120 }
local presetFish = { zoomSteps = 3, log = {} }
G.CPEQDB = presetCPEQ
G.CPSoftTipDB = presetSoft
G.ConsolePort_FishAssistDB = presetFish

local function fireAll(event, arg1)
	local errors = 0
	for _, fr in ipairs(T.created) do
		if fr._events[event] and fr._scripts.OnEvent then
			local ok, e = pcall(fr._scripts.OnEvent, fr, event, arg1)
			if not ok then errors = errors + 1; realPrint('ERR ' .. event .. ' on ' .. tostring(fr.name) .. ': ' .. tostring(e)) end
		end
	end
	return errors
end
check(fireAll('ADDON_LOADED', ADDON_NAME) == 0, 'merged: ADDON_LOADED dispatched without errors')
check(fireAll('PLAYER_LOGIN') == 0, 'merged: PLAYER_LOGIN dispatched without errors')

-- ---- frames from every module ----
-- (CPEQIconOverlay is created lazily only when an icon slot resolves.)
for _, name in ipairs({ 'CPEQButton', 'CPEQHeader', 'CPEQEvents',
	'CPSoftTipFrame', 'CPSoftTipTooltip',
	'ConsolePortFishAssistCast', 'ConsolePortFishAssistOwner', 'ConsolePortFishAssistFrame' }) do
	check(T.frames[name] ~= nil, 'merged: frame exists: ' .. name)
end
check(T.frames.CPEQButton and T.frames.CPEQButton.attrs.type ~= nil,
	'merged: CPEQButton stamped (type attr)')

-- ---- CP payloads: one capture per module, own heads, unchanged keys ----
check(#T.cpCaptures == 2, 'merged: exactly 2 AddVariables registrations (Smart + Fish reel; got ' .. #T.cpCaptures .. ')')
local function findKey(key)
	for _, vars in ipairs(T.cpCaptures) do if vars[key] then return vars[key] end end
	return nil
end
for _, k in ipairs({ 'SmartEnabled', 'SmartQuestItems', 'SmartCastMode', 'SmartAnchor', 'SmartExtra', 'SmartBindParent',
	'SmartXhair', 'SmartIcon', 'SmartSpell', 'SmartMode' }) do
	local e = findKey(k)
	check(e ~= nil and e.head == '스마트', 'merged: Smart key registered with head Smart: ' .. k)
end
check(findKey('FishAutoArm') ~= nil and findKey('FishAutoArm').head == '스마트',
	'merged: FishAutoArm registered inside Smart (스마트) group (only Fish vars: reel + autoarm)')
for _, k in ipairs({ 'SoftTipVisible', 'SoftTipX', 'SoftTipY', 'SoftTipYUser',
	'FishEnabled', 'FishSound', 'FishCamera', 'FishRecast', 'FishZoomSteps' }) do
	check(findKey(k) == nil, 'merged: ' .. k .. ' NOT registered (panel cleanup 0.13.3)')
end
do
	local e = findKey('FishReelVolume')
	check(e ~= nil and e.head == '스마트' and e.main == 'Interface',
		'merged: FishReelVolume registered inside Smart (스마트) group')
	for _, vars in ipairs(T.cpCaptures) do
		for kk, ee in pairs(vars) do
			check(ee.head ~= 'FishAssist' and ee.head ~= 'SoftTip',
				'merged: no FishAssist/SoftTip group heads (' .. kk .. ')')
		end
	end
end
check(T.cpStore.SmartCastMode == 'aim', 'merged: Smart legacy castmode seeded once into registry')
check(T.cpStore.SoftTipX == nil and G.CPSoftTip.GetDB().x == 5 and G.CPSoftTip.GetDB().y == 120, 'merged: SoftTip legacy x/y stay own-db only (no registry seeding)')
check(T.cpStore.FishZoomSteps == nil and returns.FishAssist.GetDB().zoomSteps == 3, 'merged: Fish legacy zoomSteps stays own-SV only (no registry seeding)')

-- ---- slash handlers from every module ----
for _, k in ipairs({ 'CPEQ', 'CPSMART', 'CPSOFTTIP', 'SOFTTIP', 'CPFISH' }) do
	check(type(G.SlashCmdList[k]) == 'function', 'merged: SlashCmdList.' .. k .. ' registered')
end
check(G.SLASH_CPSMART1 == '/cpsmart' and G.SLASH_CPSOFTTIP1 == '/cpsofttip'
	and G.SLASH_CPFISH1 == '/cpfish', 'merged: SLASH globals for all three modules')

-- ---- versions: addon 0.12.0 reported by Smart; module versions kept ----
check(G.CPEQ ~= nil and G.CPEQ.Version == '0.13.13', 'merged: _G.CPEQ.Version is addon 0.13.13')
check(G.CPSoftTip ~= nil and G.CPSoftTip.Version == '0.6.10', 'merged: CPSoftTip.Version keeps module 0.6.10')
check(returns.FishAssist ~= nil and returns.FishAssist.Version == '0.2.0',
	'merged: FishAssist module return keeps 0.2.0')
check(type(G.CPSoftTip.AcquireCrosshair) == 'function', 'merged: SoftTip public API present for Smart sharing')

-- ---- SavedVariables: values adopted, no global overwritten/lost ----
check(G.CPEQDB ~= nil and G.CPEQDB.castmode == 'aim', 'merged: CPEQDB castmode adopted (aim)')
check(G.CPEQDB ~= nil and type(G.CPEQDB.candidates) == 'table', 'merged: CPEQDB normalized (candidates table)')
local softDB = G.CPSoftTip.GetDB and G.CPSoftTip.GetDB()
check(softDB ~= nil and softDB.x == 5 and softDB.y == 120, 'merged: CPSoftTipDB x/y adopted (5/120)')
check(G.ConsolePort_FishAssistDB == presetFish, 'merged: FishAssist SV table identity preserved')
-- FishAssist strips setting keys from its SV into its cache by design.
check(returns.FishAssist ~= nil and returns.FishAssist.GetDB().zoomSteps == 3,
	'merged: FishAssist zoomSteps adopted into cache (3)')
check(G.CPEQDB ~= presetSoft and G.CPSoftTipDB ~= presetCPEQ,
	'merged: SV globals not cross-overwritten between modules')

-- ---- toc load list (0.13.0 split): old Smart main + SoftTip.lua gone ----
do
	local fh = io.open(root .. '/ConsolePort_SmartExtraButton.toc', 'r')
	check(fh ~= nil, 'merged: toc readable')
	if fh then
		local toc = fh:read('*a'); fh:close()
		check(toc:find('SoftTip%.lua') == nil, 'merged: SoftTip.lua absent from toc load list')
		check(toc:find('ConsolePort_SmartExtraButton%.lua') == nil,
			'merged: old Smart main file absent from toc load list')
		for _, f in ipairs({ 'Core.lua', 'Candidates.lua', 'Actions.lua', 'Presentation.lua', 'Crosshair.lua', 'FishAssist.lua' }) do
			check(toc:find(f, 1, true) ~= nil, 'merged: toc loads ' .. f)
		end
	end
end
check(G.CPSoftTip ~= nil and G.CPSoftTip.AcquiredOwners ~= nil
	and G.CPSoftTip.AcquiredOwners['ConsolePort_SmartExtraButton'] == true,
	'merged: Crosshair module holds Smart claim (payload published through shared crosshair)')

do
	local b = {macrotext = 'old', type = 'macro'}
	function b:GetAttribute(k) return self[k] end
	function b:SetAttribute(k,v) self[k] = v end
	local click = assert((loadstring or load)('local self = ...; ' .. G.CPEQ.PRE))
	click(b)
	check(not b.macrotext, 'invalid click clears stale macro')
	b['state-visible'], b.macroItem1, b.macrotext = 'hide', 'new', 'old'
	click(b)
	check(not b.type and not b.macrotext, 'hidden button cannot run a macro')
	b['state-visible'] = 'show'
	click(b)
	check(b.type == 'macro' and b.macrotext == 'new', 'macro resumes after pet battle')
	b['state-visible'], b.useAction, b.type = 'hide', true, 'action'
	click(b)
	check(not b.type, 'hidden action is inert')
	b['state-visible'] = 'show'
	click(b)
	check(b.type == 'action', 'action resumes after pet battle')
end

do
	local original, calls = env.Candidates.refreshCandidates, 0
	env.Candidates.refreshCandidates = function(...) calls = calls + 1; return original(...) end
	check(fireAll('PET_BATTLE_CLOSE') == 0 and calls == 1, 'pet battle close refreshes candidates')
	env.Candidates.refreshCandidates = original
end

-- ---- chat capacity-notice filter (0.13.9): installed at PLAYER_LOGIN ----
do
	local frame = { name = 'ChatFrame1' }
	local function dispatch(text)
		return G.ChatFrame_MessageEventHandler(frame, 'CHAT_MSG_SYSTEM', text)
	end
	local function logged(text)
		for _, v in ipairs(T.chatLog or {}) do if v == text then return true end end
		return false
	end
	check((T.hookCounts['CHAT_MSG_SYSTEM'] or 0) == 1,
		'merged: capacity filter hook installed once at login')
	local globalLine = 'LimitedLuaResources: Global capacity for FontString changed to 50000'
	check(dispatch(globalLine) == true and not logged(globalLine),
		'merged: global capacity-changed line filtered')
	local addonLine = 'LimitedLuaResources: Addon capacity for Font changed to 300'
	check(dispatch(addonLine) == true and not logged(addonLine),
		'merged: per-addon capacity-changed line filtered')
	local bareAddonLine = 'Addon capacity for Font changed to 300'
	check(dispatch(bareAddonLine) == true and not logged(bareAddonLine),
		'merged: bare addon capacity line filtered')
	local exceedLine = 'LimitedLuaResources: Global capacity for FontString exceeded (50000)'
	check(dispatch(exceedLine) ~= true and logged(exceedLine),
		'merged: capacity-exceeded warning passes through')
	local normalLine = 'Somebody says hello'
	check(dispatch(normalLine) ~= true and logged(normalLine),
		'merged: normal chat passes through')
	check(dispatch(42) ~= true and logged(42),
		'merged: non-string message passes through untouched')
	fireAll('PLAYER_LOGIN')
	check((T.hookCounts['CHAT_MSG_SYSTEM'] or 0) == 1,
		'merged: second login does not double-install the filter hook')
	check(dispatch(globalLine) == true and not logged(globalLine),
		'merged: filter still active after second login')
end

realPrint(('RESULT passed=%d failed=%d'):format(passed, failed))
if failed > 0 then os.exit(1) end
