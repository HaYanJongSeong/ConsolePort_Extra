-- Run from the merged repo with the exact paired ConsolePort file:
-- luajit tests/arbitration.lua /absolute/path/to/ConsolePort/Controller/Targeting.lua
local nativePath, softPath = ...
assert(nativePath, "pass the paired ConsolePort Controller/Targeting.lua path")
local scriptDir = arg[0]:match("^(.*)[/\\]") or "."
softPath = softPath or scriptDir .. "/../Crosshair.lua" -- 0.13.0 merged SoftTip module
local function scenario()
  local now, guid, world, cursor, delay, nativeOK = 0, "A", true, false, 0, false
  local calls, writes, timers = 0, 0, {}
  local otherGUIDs = {}
  local function noop() end
  local function frame()
    local f = {shown = false, scripts = {}, hooks = {}}
    function f:SetScript(key, fn) self.scripts[key] = fn end
    function f:HookScript(key, fn)
      self.hooks[key] = self.hooks[key] or {}
      table.insert(self.hooks[key], fn)
    end
    function f:SetOwner(owner) self.owner = owner end
    function f:IsOwned(owner) return self.owner == owner end
    function f:IsShown() return self.shown end
    f.IsVisible = f.IsShown
    function f:Show()
      if self.shown then return end
      self.shown = true
      for _, fn in ipairs(self.hooks.OnShow or {}) do fn() end
    end
    function f:Hide()
      if not self.shown then return end
      self.shown = false
      for _, fn in ipairs(self.hooks.OnHide or {}) do fn() end
    end
    function f:CreateTexture() return self end
    function f:SetUnit(unit) self.unit = unit end
    function f:GetAlpha() return 1 end
    f.FadeOut = f.Hide
    for _, k in ipairs({"SetSize","SetPoint","SetFrameStrata","SetAllPoints","SetBlendMode","SetTexture",
      "SetVertexColor","SetClampedToScreen","ClearAllPoints","RegisterEvent","UnregisterEvent","ClearLines"}) do f[k] = noop end
    return f
  end
  _G.UIParent, _G.GameTooltip = frame(), frame()
  _G.ConsolePort = {IsCursorActive = function() return cursor end}
  _G.ConsolePortPopupMenuTooltip = frame()
  _G.WorldFrame = {IsMouseMotionFocus = function() return world end}
  _G.C_GamePad = {}
  _G.C_NamePlate = {GetNamePlateForUnit = function() end}
  _G.C_Timer = {NewTimer = function(seconds, fn)
    local t = {due = now + seconds, fn = fn, Cancel = function(self) self.cancel = true end}
    timers[#timers + 1] = t
    return t
  end}
  _G.GetTime = function() return now end
  _G.UnitGUID = function(token)
    if token == "mouseover" then return guid end
    return otherGUIDs[token]
  end
  _G.UnitExists = function(token) return UnitGUID(token) ~= nil end
  _G.UnitName = function() return "" end
  _G.GetCVar = function() return "0.5" end
  _G.SetCVar = function() writes = writes + 1 end
  _G.GetScreenHeight = function() return 800 end
  _G.nop = noop
  _G.SlashCmdList = {}
  _G.CreateFrame = frame
  _G.GameTooltip_SetDefaultAnchor = function(f, owner) f:SetOwner(owner) end
  _G.hooksecurefunc = function(f, key, fn)
    local original = f[key]
    f[key] = function(self, ...)
      local result = original(self, ...)
      fn(self, ...)
      return result
    end
  end
  function GameTooltip:SetUnit()
    calls = calls + 1
    if nativeOK then self:Show() return true end
    return nativeOK
  end
  _G.CPAPI = {
    Scrub = function(v) return v end,
    CreateEventHandler = function(_, _, methods)
      local handler = frame()
      for k, v in pairs(methods) do handler[k] = v end
      return handler
    end,
    Debounce = function(fn, target) return function() fn(target) end end,
  }
  local db = setmetatable({
    Mouse = {enabled = true, mouseOverGUID = guid},
    Data = {Cvar = function() return {Set = noop} end},
    Register = function(_, _, handler) _G.ConsolePortTargetingHandler = handler; return handler end,
    RegisterCallback = noop, RegisterCallbacks = noop,
    GetCVar = function(_, key, default)
      if key == "GamePadCursorCentering" then return true end
      return default
    end,
  }, {__call = function(_, key)
    if key == "mouseShowCenterTooltip" then return true end
    if key == "trgtHardTooltip" or key == "trgtEnemyTooltip" or key == "trgtFriendTooltip" then return true end
    if key == "trgtTooltipOnPlate" then return delay > 0 end
    if key == "trgtTooltipDelay" then return delay end
  end})
  assert(loadfile(nativePath))("ConsolePort", db)
  local target = ConsolePortTargetingHandler
  local ns = {}
  assert(loadfile(softPath))("ConsolePort_SmartExtraButton", ns) -- merged addon name
  ns.Frame.scripts.OnEvent(ns.Frame, "ADDON_LOADED", "ConsolePort_SmartExtraButton")
  local function tick(t)
    now = t
    local timerCount = #timers
    for i = 1, timerCount do
      local timer = timers[i]
      if not timer.cancel and timer.due <= now then timer.cancel = true; timer.fn() end
    end
    ns.Frame.scripts.OnUpdate(ns.Frame, 0.25)
  end
  return {
    target = target, tip = ns.Tip, tick = tick,
    native = function(value) nativeOK = value end,
    delay = function(value) delay = value end,
    world = function(value) world = value end,
    cursor = function(value) cursor = value end,
    other = function(token, value) otherGUIDs[token] = value end,
    aim = function(value)
      guid = value
      if target.UPDATE_MOUSEOVER_UNIT then target:UPDATE_MOUSEOVER_UNIT() end
      db.Mouse.mouseOverGUID = value
    end,
    count = function() return calls, writes end,
  }
end

local s = scenario()
assert(not s.tip:IsShown(), "no native attempt: no fallback")
s.target:UpdateTooltip()
s.tick(0.25)
assert(s.tip:IsShown() and s.tip.unit == "mouseover", "direct explicit false permits fallback")
assert(s.count() == 1 and select(2, s.count()) == 0, "SoftTip never writes native tooltip or CVars")
GameTooltip:Show()
assert(not s.tip:IsShown(), "yield to late native/global show immediately")
GameTooltip:Hide()
s.tick(0.75)
assert(not s.tip:IsShown(), "global hide does not revive fallback")

s = scenario()
s.delay(0.5)
s.target:UpdateTooltip()
s.tick(0.25)
assert(not s.tip:IsShown() and s.count() == 0, "pending native delay is not failure")
s.tick(0.5)
assert(s.tip:IsShown(), "delayed explicit false permits fallback")
s.tick(2)
assert(not s.tip:IsShown(), "fallback cannot outlive native expiry")

s = scenario()
s.delay(0.5)
s.target:UpdateTooltip()
s.aim("B"); s.aim("A")
s.tick(0.5)
assert(not s.tip:IsShown(), "superseded attempt cannot publish even if GUID returns")

s = scenario()
s.delay(2)
s.target:UpdateTooltip()
s.tick(2)
assert(not s.tip:IsShown(), "focus callback at expiry cannot publish")

s = scenario()
s.delay(0.5)
s.target:UpdateTooltip()
GameTooltip:SetOwner({})
s.tick(0.5)
assert(not s.tip:IsShown(), "external owner invalidates pending fallback attempt")

s = scenario()
s.native(true)
s.target:UpdateTooltip()
s.tick(0.25)
assert(not s.tip:IsShown() and GameTooltip:IsShown(), "native success wins")

s = scenario()
s.native(nil)
s.target:UpdateTooltip()
s.tick(0.25)
assert(not s.tip:IsShown(), "nil is not explicit failure")

s = scenario()
s.aim(nil)
s.other("target", "hard")
s.target:UpdateTooltip()
s.tick(0.25)
assert(s.count() == 1 and not s.tip:IsShown(), "explicit hard-target failure is not a reticle failure")

s = scenario()
s.aim(nil)
s.other("softenemy", "enemy")
s.target:PLAYER_SOFT_ENEMY_CHANGED()
s.tick(0.25)
assert(s.count() == 1 and not s.tip:IsShown(), "explicit soft-enemy failure is not a reticle failure")

s = scenario()
s.world(false)
s.target:UpdateTooltip()
s.tick(0.25)
assert(not s.tip:IsShown(), "unknown/non-world focus fails closed")

s = scenario()
s.target:UpdateTooltip()
ConsolePortPopupMenuTooltip:Show()
s.tick(0.25)
ConsolePortPopupMenuTooltip:Hide()
s.tick(0.5)
assert(not s.tip:IsShown(), "seen competing UI consumes rather than defers fallback")

s = scenario()
s.target:UpdateTooltip()
s.tick(0.25)
s.cursor(true)
s.tick(0.5)
s.cursor(false)
s.tick(0.75)
assert(not s.tip:IsShown(), "cursor takeover suppresses and does not revive fallback")
print("arbitration integration passed")
