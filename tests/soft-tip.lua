-- Minimal WoW API stubs for ConsolePort_SoftTip. Runs on Lua 5.5 and LuaJIT 2.1.
-- Usage (from repo root): luajit tests/soft-tip.lua
local scriptDir = (arg and arg[0] and arg[0]:match("^(.*)[/\\]")) or "tests"
local ADDON = scriptDir .. "/../Crosshair.lua" -- 0.13.0: SoftTip merged into Crosshair module

local passed, failed = 0, 0
local function check(cond, label)
  if cond then
    passed = passed + 1
    io.write("PASS ", label, "\n")
  else
    failed = failed + 1
    io.write("FAIL ", label, "\n")
  end
end

local function near(a, b)
  return type(a) == "number" and math.abs(a - b) < 0.01
end

local SECRET = {}
local frames = {}
local cvarValue = "0.675"
local cvarValues = {
  SoftTargetEnemy = "1",
  SoftTargetFriend = "0",
  SoftTargetInteract = "0",
  SoftTargetTooltipFriend = "0",
  SoftTargetTooltipEnemy = "0",
}
local cvarWrites = 0
local inCombat = false
local screenHeight = 1600
-- Per-token unit state: the real API is token based, so the stubs are too.
local existsUnits = {}
local secretTokens = {}
local unitNames = {}
local unitPlayer, unitAttack, unitReaction, mounted = false, false, 5, false
local printed = {}
local addonLoaded = {}

local function newTexture()
  local t = {}
  function t:SetAllPoints() end
  function t:SetBlendMode() end
  function t:SetTexture(v) self.texture = v end
  function t:SetVertexColor(r, g, b, a) self.color = { r, g, b, a } end
  return t
end

local function newFrame(kind, name, parent)
  local f = { kind = kind, name = name, parent = parent, shown = true, alpha = 1,
    scripts = {}, events = {}, points = {} }
  function f:SetFrameStrata() end
  function f:SetSize(w, h) self.width, self.height = w, h end
  function f:SetClampedToScreen() end
  function f:CreateTexture() return newTexture() end
  function f:SetScript(kind2, fn) self.scripts[kind2] = fn end
  function f:RegisterEvent(e) self.events[e] = true end
  function f:Show() self.shown = true end
  function f:Hide() self.shown = false end
  function f:IsShown() return self.shown end
  function f:SetAlpha(a) self.alpha = a end
  function f:GetAlpha() return self.alpha end
  function f:SetPoint(...) self.points[#self.points + 1] = { ... } end
  function f:ClearAllPoints() self.points = {} end
  function f:ClearLines() self.lines = 0 end
  function f:SetUnit(token) self.unit = token; self.unitSet = (self.unitSet or 0) + 1 end
  function f:GetName() return self.name end
  if name then _G[name] = f end
  frames[#frames + 1] = f
  return f
end

_G.UIParent = newFrame("Frame", "UIParent")
_G.CreateFrame = function(kind, name, parent) return newFrame(kind, name, parent) end
_G.GetCVar = function(name)
  if name == "CursorCenteredYPos" then return cvarValue end
  return cvarValues[name]
end
_G.SetCVar = function(name, value)
  cvarValues[name] = tostring(value)
  cvarWrites = cvarWrites + 1
end
_G.InCombatLockdown = function() return inCombat end
_G.GetScreenHeight = function() return screenHeight end
_G.GameTooltip_SetDefaultAnchor = function(tip) tip.anchored = true end
_G.UnitExists = function(token)
  if secretTokens[token] then return SECRET end
  return existsUnits[token] and true or false
end
_G.UnitName = function(token) return unitNames[token] or "" end
_G.UnitIsGameObject = function() return false end
_G.UnitIsPlayer = function() return unitPlayer end
_G.UnitCanAttack = function() return unitAttack end
_G.UnitReaction = function() return unitReaction end
_G.IsMounted = function() return mounted end
_G.UNKNOWNOBJECT = "Unknown"
_G.issecretvalue = function(v) return v == SECRET end
_G.C_AddOns = { IsAddOnLoaded = function(name) return addonLoaded[name] == true end }
_G.SlashCmdList = {}
_G.print = function(msg) printed[#printed + 1] = msg end
_G.CPSoftTipDB = nil
_G.SoftTipDB = nil
_G.AzerPadSoftTipDB = nil
_G.CPSoftTip = nil

-- Independent claim and visibility transitions for arbitration tests.
local gtOwnerHooks, gtShowHooks = {}, {}
local globalTooltip = { shown = false, owner = nil }
function globalTooltip:IsShown() return self.shown end
function globalTooltip:IsVisible() return self.shown end
function globalTooltip:SetOwner(owner)
  self.owner = owner
  for i = 1, #gtOwnerHooks do gtOwnerHooks[i](self, owner) end
end
function globalTooltip:HookScript(kind, fn)
  if kind == "OnShow" then gtShowHooks[#gtShowHooks + 1] = fn end
end
function globalTooltip:Show()
  self.shown = true
  for i = 1, #gtShowHooks do gtShowHooks[i](self) end
end
function globalTooltip:Hide() self.shown = false end
_G.GameTooltip = globalTooltip
_G.hooksecurefunc = function(target, name, hookFn)
  if target == globalTooltip and name == "SetOwner" then
    gtOwnerHooks[#gtOwnerHooks + 1] = hookFn
  end
end

-- The client runs the addon file FIRST, parses SavedVariables SECOND and fires
-- ADDON_LOADED THIRD, so the disk table is assigned after the chunk has run.
local function loadAddon(initialDB)
  _G.CPSoftTip = nil
  printed = {}
  gtOwnerHooks, gtShowHooks = {}, {}
  globalTooltip.shown, globalTooltip.owner = false, nil
  local ns = {}
  local chunk = assert(loadfile(ADDON))
  chunk("ConsolePort_SmartExtraButton", ns) -- merged addon name (0.12.0)
  _G.CPSoftTipDB = initialDB
  return ns, _G.CPSoftTipFrame, _G.CPSoftTipTooltip
end

local function fire(frame, event, ...)
  local handler = frame.scripts.OnEvent
  if handler then handler(frame, event, ...) end
end

-- Normal login order: own ADDON_LOADED (adoption) first, PLAYER_LOGIN second.
local function login(frame)
  fire(frame, "ADDON_LOADED", "ConsolePort_SmartExtraButton")
  fire(frame, "PLAYER_LOGIN")
end

local function slash(msg)
  local fn = _G.SlashCmdList.CPSOFTTIP
  if fn then fn(msg) end
end

local function aliasSlash(msg)
  local fn = _G.SlashCmdList.SOFTTIP
  if fn then fn(msg) end
end

local function statusLine()
  for i = #printed, 1, -1 do
    if printed[i]:find("CPSoftTip status:", 1, true) then return printed[i] end
  end
  return ""
end

local function lastPrint()
  return printed[#printed] or ""
end

local function pointY(frame)
  local p = frame.points[1]
  return p and p[5] or nil
end

local function clearUnits()
  existsUnits, secretTokens, unitNames = {}, {}, {}
end

local function resetSoftCVars()
  cvarValues.SoftTargetEnemy = "1"
  cvarValues.SoftTargetFriend = "0"
  cvarValues.SoftTargetInteract = "0"
  cvarValues.SoftTargetTooltipFriend = "0"
  cvarValues.SoftTargetTooltipEnemy = "0" -- must never be written by the addon
  cvarWrites = 0
end

-- 1) Login defaults and CVar anchor.
local ns, frame, tip = loadAddon({})
login(frame)
local db = ns.GetDB()
check(db and db.x == 0 and db.y == 100 and db.visible == true and db.yUser == false,
  "login initializes defaults, yUser=false")
check(near(ns.CursorAnchorY(), 1080), "CursorAnchorY uses 0.675 * 1600")
fire(frame, "PLAYER_ENTERING_WORLD")
local p = frame.points[1]
check(p and p[1] == "CENTER" and p[2] == _G.UIParent and p[3] == "BOTTOM"
  and p[4] == 0 and near(p[5], 1080), "auto layout anchors CENTER/BOTTOM at cursor Y")
check(frame.shown == true, "own crosshair shown on login")

-- 2) Invalid CVar / screen height fallback.
cvarValue = "bogus"
check(ns.CursorAnchorY() == 100, "invalid CVar falls back to 100")
cvarValue = "0.675"
screenHeight = nil
check(ns.CursorAnchorY() == 100, "missing screen height falls back to 100")
screenHeight = 1600

-- 3) Explicit user offset wins over auto anchor.
slash("0 120")
db = ns.GetDB()
check(db.yUser == true and near(pointY(frame), 1200), "explicit /cpsofttip offset is added to cursor Y")
check(near(ns.CursorAnchorY(), 1080), "CVar anchor still used as explicit-offset base")

-- 4) center/default return to automatic anchor.
slash("center")
check(ns.GetDB().yUser == false and near(pointY(frame), 1080), "center returns to automatic cursor Y")
slash("0 200")
slash("default")
check(ns.GetDB().yUser == false and near(pointY(frame), 1080), "default clears explicit offset")

-- 5) Master toggle on/off persists through SavedVariables.
slash("off")
check(ns.GetDB().visible == false and frame.shown == false, "/cpsofttip off hides crosshair and persists in DB")
slash("on")
check(ns.GetDB().visible == true and frame.shown == true, "/cpsofttip on shows crosshair again")

-- 6) Legacy migration and old custom y treated as explicit.
local ns2, frame2 = loadAddon({ y = 90 })
login(frame2)
check(ns2.GetDB().y == 100 and ns2.GetDB().yUser == false, "legacy y=90 migrates to 100 auto")
local ns3, frame3 = loadAddon({ y = 130 })
login(frame3)
check(ns3.GetDB().yUser == true and near(pointY(frame3), 1210), "old custom y is kept as explicit offset")

-- 7) Previous SavedVariables name (SoftTipDB) merges into CPSoftTipDB.
--    0.6.4: `db` keeps one identity (it is never reassigned), so the legacy
--    table is merged key by key instead of becoming the db table itself.
_G.CPSoftTipDB = nil
local oldSV = { x = 0, y = 90, visible = true }
_G.SoftTipDB = oldSV
local ns7, frame7 = loadAddon(nil)
_G.SoftTipDB = oldSV
login(frame7)
check(ns7.GetDB() ~= oldSV and _G.CPSoftTipDB == ns7.GetDB()
  and _G.SoftTipDB == nil,
  "old SoftTipDB values merge into the adopted CPSoftTipDB table, old global cleared")
check(ns7.GetDB().visible == true and oldSV.y == 90,
  "legacy source table is read but never modified")
check(ns7.GetDB().y == 100 and ns7.GetDB().yUser == false,
  "migrated old table still gets y=90 -> 100 defaults")

-- 7b) Oldest AzerPadSoftTipDB still migrates when both old names are absent.
_G.CPSoftTipDB = nil
local oldest = { x = 0, y = 130, visible = true }
_G.SoftTipDB = nil
_G.AzerPadSoftTipDB = oldest
local ns7b, frame7b = loadAddon(nil)
_G.AzerPadSoftTipDB = oldest
login(frame7b)
check(ns7b.GetDB() ~= oldest and _G.CPSoftTipDB == ns7b.GetDB()
  and _G.AzerPadSoftTipDB == nil,
  "AzerPadSoftTipDB values merge into CPSoftTipDB and the old global is cleared")
check(ns7b.GetDB().y == 130 and ns7b.GetDB().yUser == true,
  "oldest legacy custom y survives as an explicit offset")

-- 8) Second load with existing CPSoftTipDB keeps it and clears the old globals.
_G.CPSoftTipDB = { x = 0, y = 140, visible = true, yUser = true }
_G.SoftTipDB = { x = 0, y = 100, visible = false }
_G.AzerPadSoftTipDB = { x = 0, y = 100, visible = false }
local ns8, frame8 = loadAddon(_G.CPSoftTipDB)
_G.SoftTipDB = { x = 0, y = 100, visible = false }
_G.AzerPadSoftTipDB = { x = 0, y = 100, visible = false }
login(frame8)
check(ns8.GetDB().y == 140 and _G.SoftTipDB == nil and _G.AzerPadSoftTipDB == nil,
  "existing CPSoftTipDB wins over old globals and both are cleared")
check(_G.CPSoftTipDB == ns8.GetDB(),
  "the CPSoftTipDB global keeps pointing at the adopted db table")

-- 9) ConsolePort crosshair frames never suppress the crosshair (replacement addon).
_G.CPSoftTipDB = nil
local ns9, frame9, tip9 = loadAddon({})
login(frame9)
local cp = newFrame("Frame", "ConsolePortCrosshair")
cp:SetAlpha(1)
ns9.ApplyVisibility()
check(frame9.shown == true, "crosshair drawn even when ConsolePortCrosshair is shown")
_G.ConsolePortCrosshair = nil
local cm = newFrame("Frame", "ConsolePort_CombatModeCrosshairFrame")
ns9.ApplyVisibility()
check(frame9.shown == true, "crosshair drawn even when CombatModeCrosshairFrame is shown")
_G.ConsolePort_CombatModeCrosshairFrame = nil
ns9.ApplyVisibility()
check(frame9.shown == true, "crosshair stays drawn after replaced-addon frames disappear")

-- 10) /cpsofttip status warns when the replaced addon is loaded.
addonLoaded.ConsolePort_CombatModeCrosshair = true
slash("status")
local status = statusLine()
check(status:find("replaces=true[addon-loaded]", 1, true) ~= nil,
  "/cpsofttip status reports the replaced addon as loaded")
check(lastPrint():find("disable it, CPSoftTip replaces it", 1, true) ~= nil,
  "/cpsofttip status warns to disable ConsolePort_CombatModeCrosshair")
addonLoaded.ConsolePort_CombatModeCrosshair = nil

-- Crosshair reaction stays independent of native tooltip eligibility.
clearUnits()
check(frame9.events.UPDATE_MOUSEOVER_UNIT == true, "UPDATE_MOUSEOVER_UNIT is registered")
existsUnits.mouseover, existsUnits.softenemy = true, true
unitPlayer, unitAttack, unitReaction = true, true, 3
fire(frame9, "UPDATE_MOUSEOVER_UNIT")
check(not tip9.shown, "no arbitration provider: fail closed")
check(ns9.Art.texture == "Interface\\AddOns\\ConsolePort_SmartExtraButton\\assets\\crosshairDefault-hit.blp",
  "crosshair still follows the hostile soft target")
slash("status")
check(statusLine():find("source=none", 1, true), "status reports actual displayed source")

-- 17) Reaction colors / texture (soft target drives the color).
unitPlayer, unitAttack, unitReaction = true, false, 6
existsUnits.softenemy = true
existsUnits.mouseover = nil
fire(frame9, "PLAYER_SOFT_ENEMY_CHANGED")
check(ns9.Art.texture == "Interface\\AddOns\\ConsolePort_SmartExtraButton\\assets\\crosshairDefault.blp",
  "friendly soft target uses base texture under the CPSoftTip path")

-- 18) Secret values stay guarded.
unitPlayer, unitAttack, unitReaction = false, false, SECRET
clearUnits()
existsUnits.softenemy = true
fire(frame9, "PLAYER_SOFT_ENEMY_CHANGED")
check(ns9.Art.color and ns9.Art.color[4] == 0.5, "secret reaction value falls back to base color")
unitReaction = 5
clearUnits()

-- 19) Rename notice, exact frame/global names, no old globals.
slash("")
check((printed[#printed - 1] or ""):find("renamed from SoftTip / AzerPadSoftTip", 1, true) ~= nil,
  "/cpsofttip help mentions the rename")
check(_G.CPSoftTipFrame ~= nil and _G.CPSoftTipTooltip ~= nil
  and _G.SoftTipFrame == nil and _G.SoftTipTooltip == nil
  and _G.AzerPadSoftTipFrame == nil and _G.AzerPadSoftTipTooltip == nil,
  "global frame names are CPSoftTipFrame / CPSoftTipTooltip only")

-- 19b) Public API surface and the /softtip alias.
check(type(_G.CPSoftTip) == "table", "_G.CPSoftTip namespace exposed")
check(type(_G.CPSoftTip.Crosshair) == "table"
  and type(_G.CPSoftTip.Crosshair.Show) == "function"
  and type(_G.CPSoftTip.Crosshair.Hide) == "function"
  and type(_G.CPSoftTip.Crosshair.IsShown) == "function",
  "CPSoftTip.Crosshair exposes Show/Hide/IsShown")
check(type(_G.CPSoftTip.AcquireCrosshair) == "function"
  and type(_G.CPSoftTip.ReleaseCrosshair) == "function"
  and type(_G.CPSoftTip.SetCrosshairState) == "function"
  and type(_G.CPSoftTip.GetCrosshairAnchor) == "function",
  "AcquireCrosshair/ReleaseCrosshair/SetCrosshairState/GetCrosshairAnchor exposed")
check(_G.SLASH_CPSOFTTIP1 == "/cpsofttip" and _G.SLASH_SOFTTIP1 == "/softtip"
  and _G.SlashCmdList.CPSOFTTIP == _G.SlashCmdList.SOFTTIP,
  "/cpsofttip primary + /softtip alias share one handler")

-- 21) Acquire/Release reference counting per owner key.
local nsA, frameA = loadAddon({})
login(frameA)
local api = _G.CPSoftTip
check(api.OwnerCount() == 1 and frameA.shown == true,
  "addon holds its own key after login (owners=1, shown)")
check(api:AcquireCrosshair("ConsolePort_SmartExtraButton") == true,
  "AcquireCrosshair returns true for a new owner")
check(api.OwnerCount() == 2 and frameA.shown == true, "second owner keeps the crosshair shown")
api:ReleaseCrosshair("ConsolePort_SmartExtraButton")
check(api.OwnerCount() == 1 and frameA.shown == true,
  "releasing the extra owner keeps the addon's own crosshair")
api:ReleaseCrosshair("ConsolePort_SoftTip")
check(api.OwnerCount() == 0 and frameA.shown == false,
  "releasing every owner hides the crosshair")
api:AcquireCrosshair("ConsolePort_SoftTip")
check(frameA.shown == true, "re-acquiring an owner shows the crosshair again")
check(api:AcquireCrosshair("ConsolePort_SmartExtraButton") == true
  and api:AcquireCrosshair("ConsolePort_SmartExtraButton") == true
  and api.OwnerCount() == 2,
  "repeat Acquire for the same key is idempotent (set, not a counter)")
api:ReleaseCrosshair("ConsolePort_SmartExtraButton")
check(api.OwnerCount() == 1, "one Release removes that owner entirely")
check(api:AcquireCrosshair("") == false and api:AcquireCrosshair(nil) == false,
  "empty/nil owner keys are rejected")

-- 22) Master toggle off hides even while other owners hold the crosshair.
api:AcquireCrosshair("other-owner")
slash("off")
check(frameA.shown == false and api.OwnerCount() == 1,
  "master off hides the crosshair but keeps the other owner's claim")
slash("on")
check(frameA.shown == true, "master on restores the crosshair for the remaining owners")
api:ReleaseCrosshair("other-owner")

-- 23) SetCrosshairState applies every documented state.
local nsC, frameC = loadAddon({})
login(frameC)
local artC = nsC.Art
local hit = "Interface\\AddOns\\ConsolePort_SmartExtraButton\\assets\\crosshairDefault-hit.blp"
local base = "Interface\\AddOns\\ConsolePort_SmartExtraButton\\assets\\crosshairDefault.blp"
check(_G.CPSoftTip:SetCrosshairState("hostile") == true
  and artC.texture == hit and artC.color[1] == 1 and near(artC.color[2], 0.2),
  "SetCrosshairState('hostile') -> hit texture + red")
check(_G.CPSoftTip:SetCrosshairState("friendly_npc") == true
  and artC.texture == base and near(artC.color[2], 1) and near(artC.color[3], 0.3),
  "SetCrosshairState('friendly_npc') -> base texture + green")
check(_G.CPSoftTip:SetCrosshairState("friendly_player") == true
  and near(artC.color[1], 0.3) and near(artC.color[2], 0.6),
  "SetCrosshairState('friendly_player') -> blue-ish")
check(_G.CPSoftTip:SetCrosshairState("object") == true
  and near(artC.color[1], 1) and near(artC.color[2], 0.8),
  "SetCrosshairState('object') -> yellow")
check(_G.CPSoftTip:SetCrosshairState("mounted") == true and artC.color[4] == 0,
  "SetCrosshairState('mounted') -> fully transparent")
check(_G.CPSoftTip:SetCrosshairState("base") == true
  and artC.texture == base and artC.color[4] == 0.5,
  "SetCrosshairState('base') -> base texture + half alpha")
check(_G.CPSoftTip:SetCrosshairState("bogus") == false
  and _G.CPSoftTip:SetCrosshairState(nil) == false,
  "unknown/nil state rejected")

-- 24) GetCrosshairAnchor matches the Layout values.
local ax, ay, point, rel = _G.CPSoftTip:GetCrosshairAnchor()
check(ax == nsC.GetDB().x and near(ay, 1080) and point == "CENTER" and rel == _G.UIParent,
  "GetCrosshairAnchor returns layout x, y, CENTER, UIParent")
slash("10 150")
ax, ay, point, rel = _G.CPSoftTip:GetCrosshairAnchor()
check(ax == 10 and near(ay, 1230) and point == "CENTER" and rel == _G.UIParent,
  "GetCrosshairAnchor follows an explicit offset")

-- 25) Crosshair Show/Hide escape hatches on the public frame handle.
_G.CPSoftTip.Crosshair:Hide()
check(_G.CPSoftTip.Crosshair:IsShown() == false, "CPSoftTip.Crosshair:Hide() works")
_G.CPSoftTip.Crosshair:Show()
check(_G.CPSoftTip.Crosshair:IsShown() == true, "CPSoftTip.Crosshair:Show() works")

-- 26) Status reports the owner count.
slash("status")
check(statusLine():find("crosshairOwners=1", 1, true) ~= nil,
  "/cpsofttip status reports crosshairOwners=<n>")

-- 27) Poll is minimal and separate from aim updates.
check(frame.scripts.OnUpdate ~= nil, "minimal OnUpdate poll present for ConsolePort tooltip state")
check(ns9.TooltipToken ~= nil and ns9.AimToken ~= nil, "target resolvers are exposed for tests")
check(#frames > 0, "stub frames created")

-- 29) Neutral reaction color; the hit texture stays hostile-only.
local nsV, frameV = loadAddon({})
login(frameV)
local baseTex = "Interface\\AddOns\\ConsolePort_SmartExtraButton\\assets\\crosshairDefault.blp"
local hitTex = "Interface\\AddOns\\ConsolePort_SmartExtraButton\\assets\\crosshairDefault-hit.blp"
clearUnits()
existsUnits.softenemy = true
unitPlayer, unitAttack, unitReaction = false, false, 4
_G.CPSoftTip:SetCrosshairState("base")
fire(frameV, "PLAYER_SOFT_ENEMY_CHANGED")
local nc = nsV.Art.color
check(nc and near(nc[1], 1) and near(nc[2], 0.82) and near(nc[3], 0.25)
  and near(nc[4], 0.85), "reaction 4 maps to the neutral color (1,0.82,0.25,0.85)")
check(nsV.Art.texture == baseTex,
  "neutral keeps the base texture (hit texture is hostile-only)")

unitReaction = 3
_G.CPSoftTip:SetCrosshairState("base")
fire(frameV, "PLAYER_SOFT_ENEMY_CHANGED")
check(nsV.Art.texture == hitTex and near(nsV.Art.color[2], 0.2),
  "reaction 3 stays hostile with the hit texture")

unitReaction = 5
_G.CPSoftTip:SetCrosshairState("base")
fire(frameV, "PLAYER_SOFT_ENEMY_CHANGED")
check(nsV.Art.texture == baseTex and near(nsV.Art.color[2], 1),
  "reaction 5 stays friendly_npc with the base texture")

check(_G.CPSoftTip:SetCrosshairState("neutral") == true
  and near(nsV.Art.color[4], 0.85) and nsV.Art.texture == baseTex,
  "SetCrosshairState('neutral') is accepted")

-- 30) Soft-target CVars are observed, never changed, on load or login.
clearUnits()
resetSoftCVars()
_G.SoftTipDB = nil
_G.AzerPadSoftTipDB = nil
local nsCV, frameCV = loadAddon(nil)
fire(frameCV, "ADDON_LOADED", "ConsolePort_SmartExtraButton")
check(cvarWrites == 0 and cvarValues.SoftTargetTooltipFriend == "0",
  "ADDON_LOADED never writes CVars or enables the friend tooltip")
cvarValues.SoftTargetEnemy = "2"
fire(frameCV, "PLAYER_LOGIN")
check(cvarWrites == 0 and cvarValues.SoftTargetEnemy == "2",
  "PLAYER_LOGIN leaves live CVar preferences alone")
check(nsCV.GetDB().prevCVars == nil, "load does not save a restore snapshot")
slash("status")
local cvLine = lastPrint()
check(cvLine:find("CPSoftTip cvars:", 1, true) ~= nil
  and cvLine:find("current=SoftTargetEnemy=2,SoftTargetFriend=0,SoftTargetInteract=0,SoftTargetTooltipFriend=0", 1, true) ~= nil,
  "status reports the current soft-target CVar values")
check(cvLine:find("loaded=SoftTargetEnemy=1,SoftTargetFriend=0,SoftTargetInteract=0,SoftTargetTooltipFriend=0", 1, true) ~= nil,
  "status reports the values read at load")
check(frameCV.events.CVAR_UPDATE == true
  and frameCV.events.PLAYER_SOFT_FRIEND_CHANGED == true
  and frameCV.events.PLAYER_SOFT_INTERACT_CHANGED == true
  and frameCV.events.UPDATE_MOUSEOVER_UNIT == true
  and frameCV.events.PLAYER_ENTERING_WORLD == true,
  "CVAR_UPDATE, soft-friend, soft-interact, mouseover and world events registered")

-- 31–33) Old saved values are diagnostic only, including after combat.
resetSoftCVars()
local legacy = { SoftTargetEnemy = "3", SoftTargetFriend = "3",
  SoftTargetInteract = "3", SoftTargetTooltipFriend = "1", SoftTargetTooltipEnemy = "1" }
local nsOld, frameOld = loadAddon({ prevCVars = legacy, cvarsEnabled = false })
login(frameOld)
check(cvarWrites == 0, "legacy SavedVariables do not trigger writes at login")
slash("cvars off")
check(cvarWrites == 0 and cvarValues.SoftTargetTooltipFriend == "0",
  "legacy cvars off never restores a snapshot or enables the friend tooltip")
check(cvarValues.SoftTargetTooltipEnemy == "0", "legacy snapshot cannot change the enemy tooltip")
slash("cvars on")
check(cvarWrites == 0, "legacy cvars on cannot re-enable correction")
check(nsOld.GetDB().prevCVars == legacy and nsOld.GetDB().cvarsEnabled == false,
  "legacy commands leave saved preferences and snapshots untouched")
slash("cvars")
check(lastPrint():find("pending=0", 1, true) ~= nil, "CVar diagnostics report no pending writes")
inCombat = true
slash("cvars off")
check(cvarWrites == 0, "legacy cvars off never writes during combat")
inCombat = false
fire(frameOld, "PLAYER_REGEN_ENABLED")
check(cvarWrites == 0, "combat exit never flushes legacy CVar writes")

-- 34) P1: SavedVariables are adopted in our own ADDON_LOADED, so a late load
--     (PLAYER_LOGIN already past) still ends up with a fully adopted db.
resetSoftCVars()
clearUnits()
_G.CPSoftTipDB = nil
_G.SoftTipDB = nil
_G.AzerPadSoftTipDB = nil
local savedLate = { x = 7, y = 130, visible = false }
local nsL, frameL = loadAddon(savedLate)
check(frameL.events.ADDON_LOADED == true, "ADDON_LOADED is registered")
fire(frameL, "ADDON_LOADED", "SomeOtherAddon")
check(nsL.GetDB().x == nil and nsL.GetDB().visible == nil,
  "ADDON_LOADED for another addon does not adopt SavedVariables")
-- Only PLAYER_LOGIN arrives first (the addon was loaded after login), then the
-- own ADDON_LOADED: adoption must not depend on the login event at all.
fire(frameL, "PLAYER_LOGIN")
fire(frameL, "ADDON_LOADED", "ConsolePort_SmartExtraButton")
check(nsL.GetDB().x == 7 and nsL.GetDB().y == 130 and nsL.GetDB().visible == false,
  "late ADDON_LOADED adopts the SavedVariables into db")
check(_G.CPSoftTipDB == nsL.GetDB(),
  "the CPSoftTipDB global keeps pointing at the adopted db table")
check(nsL.GetDB().yUser == true and frameL.points[1] ~= nil,
  "late load adopts y=130 as an explicit offset and runs the layout")
check(frameL.shown == false,
  "late load keeps the crosshair hidden when the saved toggle is off")
check(cvarWrites == 0 and cvarValues.SoftTargetTooltipFriend == "0",
  "late load never changes live soft-target preferences")

-- 35) Only the cursor CVar update relayouts; no CVar update triggers writes.
resetSoftCVars()
clearUnits()
local nsCU, frameCU, tipCU = loadAddon({ x = 7, y = 130, yUser = true })
login(frameCU)
check(near(pointY(frameCU), 1210), "cursor update starts from the saved offset")
cvarWrites = 0
cvarValue = "0.5"
cvarValues.SoftTargetEnemy = "1"
fire(frameCU, "CVAR_UPDATE", "SoftTargetEnemy", "1")
check(cvarWrites == 0 and cvarValues.SoftTargetEnemy == "1",
  "CVAR_UPDATE leaves external soft-target changes alone")
check(near(pointY(frameCU), 1210), "unrelated CVAR_UPDATE does not relayout")
local tipPoint = tipCU.points[1]
fire(frameCU, "CVAR_UPDATE", "CursorCenteredYPos", "0.9")
check(near(pointY(frameCU), 930), "cursor CVAR_UPDATE relayouts using the live CVar and saved offset")
local xCU, yCU = nsCU:GetCrosshairAnchor()
check(xCU == 7 and near(yCU, 930), "cursor CVAR_UPDATE refreshes the shared crosshair anchor")
check(tipCU.points[1] == tipPoint, "cursor CVAR_UPDATE does not move the tooltip anchor")
inCombat = true
cvarValues.SoftTargetFriend = "1"
fire(frameCU, "CVAR_UPDATE", "SoftTargetFriend", "1")
inCombat = false
fire(frameCU, "PLAYER_REGEN_ENABLED")
check(cvarWrites == 0 and cvarValues.SoftTargetFriend == "1",
  "combat CVAR_UPDATE never queues a correction")
cvarValue = "0.675"

-- Eligibility fixture only for SoftTip unit tests. The paired suite runs
-- the actual ConsolePort Targeting.lua rather than stubbing its signal.
do
  local nsA, frameA, tipA = loadAddon({})
  login(frameA)
  local id, nativeGUID, readGUID = 1, "Creature-A", "Creature-A"
  local savedGUID, savedAccess = _G.UnitGUID, _G.canaccessvalue
  _G.UnitGUID = function()
    if readGUID == false then error("read failed") end
    return readGUID
  end
  _G.ConsolePortTargetingHandler = { GetReticleTooltipFailure = function() return id, nativeGUID end }
  local function tick() frameA.scripts.OnUpdate(frameA, 0.25) end
  check(#gtOwnerHooks == 1 and #gtShowHooks == 1, "global claim/show hooks registered")
  check(nsA.InstallGlobalTooltipWatch() and #gtOwnerHooks == 1 and #gtShowHooks == 1,
    "watch registration is idempotent")
  tick()
  check(tipA.shown and tipA.unit == "mouseover" and tipA.unitSet == 1, "verified aim displays once")
  slash("status")
  check(statusLine():find("tooltipUnit=mouseover | source=native-failure | fallback=true", 1, true),
    "status names the actual displayed unit and source")
  tick()
  fire(frameA, "PLAYER_SOFT_ENEMY_CHANGED")
  check(tipA.unitSet == 1, "idle ticks and unrelated events do not rebuild a verified attempt")
  readGUID = "Creature-B"
  tick()
  check(not tipA.shown and tipA.unitSet == 1, "GUID replacement under same token hides stale tooltip")
  id, nativeGUID = 2, readGUID
  tick()
  check(tipA.shown and tipA.unitSet == 2, "new verified attempt replaces the same token")
  globalTooltip:SetOwner({})
  check(not tipA.shown, "global claim suppresses before global Show")
  globalTooltip:Show()
  tick()
  check(not tipA.shown and tipA.unitSet == 2, "occupied global tooltip does not rebuild")
  globalTooltip:Hide()
  tick()
  check(not tipA.shown, "global hide cannot revive the consumed attempt")

  _G.canaccessvalue = function(value) return value ~= "Unreadable" end
  local function rejected(guid, label)
    id, readGUID = id + 1, guid
    tick()
    check(not tipA.shown and tipA.unitSet == 2, label)
  end
  rejected(SECRET, "secret GUID fails closed")
  rejected("Unreadable", "inaccessible GUID fails closed")
  rejected(false, "throwing GUID read fails closed")
  rejected(nil, "missing GUID fails closed")
  readGUID = nativeGUID

  local savedAnchor = _G.GameTooltip_SetDefaultAnchor
  _G.GameTooltip_SetDefaultAnchor = function() error("anchor failure") end
  local safe = pcall(tick)
  check(safe and not tipA.shown and tipA.unitSet == 2, "anchor failure is isolated")
  _G.GameTooltip_SetDefaultAnchor = savedAnchor
  tick()
  check(not tipA.shown, "anchor failure does not retry the same attempt")
  id = id + 1
  local savedSetUnit = tipA.SetUnit
  tipA.SetUnit = function() return false end
  tick()
  check(not tipA.shown, "own SetUnit false keeps tooltip hidden")
  tipA.SetUnit = savedSetUnit
  id = id + 1
  tick()
  check(tipA.shown and tipA.unitSet == 3, "a new attempt recovers; own SetUnit nil is accepted")
  local cpTip = newFrame("GameTooltip", "ConsolePortPopupMenuTooltip")
  tick()
  check(not tipA.shown, "competing ConsolePort tooltip suppresses while displaying")
  cpTip:Hide()
  tick()
  check(not tipA.shown and tipA.unitSet == 3, "UI hide neither restores nor rebuilds consumed attempt")
  _G.ConsolePortPopupMenuTooltip = nil

  local savedHook = _G.hooksecurefunc
  _G.hooksecurefunc = nil
  local nsNoHook, frameNoHook, tipNoHook = loadAddon({})
  login(frameNoHook)
  check(#gtOwnerHooks == 0 and not nsNoHook.InstallGlobalTooltipWatch(), "missing hook leaves watcher unavailable")
  frameNoHook.scripts.OnUpdate(frameNoHook, 0.25)
  check(not tipNoHook.shown, "missing hook fails closed even with a native signal")
  _G.hooksecurefunc = savedHook
  _G.UnitGUID, _G.canaccessvalue = savedGUID, savedAccess
  _G.ConsolePortTargetingHandler = nil
end

-- Dispatch and reaction checks use a fresh addon instance.
local _, frameF = loadAddon({})
login(frameF)

-- 38) P8: a throwing event handler is isolated; exactly one line is printed.
local savedGetCVar = _G.GetCVar
local cvarBoom = false
_G.GetCVar = function(name)
  if cvarBoom and name == "CursorCenteredYPos" then error("cursor cvar boom") end
  return savedGetCVar(name)
end
local linesBefore = #printed
cvarBoom = true
local okEvent = pcall(fire, frameF, "PLAYER_ENTERING_WORLD")
check(okEvent == true, "a throwing handler does not escape the event dispatch")
check(#printed == linesBefore + 1
  and printed[#printed]:find("event PLAYER_ENTERING_WORLD failed", 1, true) ~= nil,
  "the isolated failure prints exactly one line naming the event")
cvarBoom = false
_G.GetCVar = savedGetCVar

-- 39) P9: canaccessvalue is checked next to issecretvalue.
local restricted = 777
local savedCanAccess = _G.canaccessvalue
_G.canaccessvalue = function(v) return v ~= restricted end
unitPlayer, unitAttack, unitReaction = false, false, restricted
clearUnits()
existsUnits.softenemy = true
_G.CPSoftTip:SetCrosshairState("base")
fire(frameF, "PLAYER_SOFT_ENEMY_CHANGED")
check(_G.CPSoftTip.Art.color and near(_G.CPSoftTip.Art.color[4], 0.5),
  "a value that cannot be accessed falls back to the base color")
_G.canaccessvalue = savedCanAccess
unitReaction = 5
clearUnits()

-- Arbitration diagnostics are a read-only snapshot, not a failure detector.
do
  local _, frameD, tipD = loadAddon({})
  login(frameD)
  existsUnits.mouseover = true
  _G.ConsolePort = { IsCursorActive = function() return false end }
  globalTooltip.shown, globalTooltip.owner = true, UIParent
  function globalTooltip:IsOwned(owner) return self.owner == owner end
  function globalTooltip:IsVisible() return self.shown end
  function globalTooltip:GetUnit() return "NPC", "softenemy" end
  _G.UnitGUID = function() return "Creature-A" end
  local count, writes = tipD.unitSet, cvarWrites
  slash("arbitration")
  check((printed[#printed] or ""):find("cursorActive=false | shown=true | visible=true | uiParentOwner=true | candidate=mouseover | unitMatch=true", 1, true),
    "arbitration: snapshot matches same GUID across different tokens")
  check(tipD.unitSet == count and cvarWrites == writes and globalTooltip:IsOwned(UIParent)
    and globalTooltip:IsShown(), "arbitration: snapshot does not change tooltip or CVars")
  function globalTooltip:GetUnit() return "NPC", SECRET end
  _G.ConsolePort.IsCursorActive = function() error("unavailable") end
  slash("arbitration")
  local line = printed[#printed] or ""
  check(line:find("cursorActive=unknown", 1, true)
    and line:find("unitMatch=unknown", 1, true),
    "arbitration: restricted or throwing reads are unknown")
  globalTooltip.IsOwned, globalTooltip.IsVisible, globalTooltip.GetUnit = nil, nil, nil
  _G.UnitGUID, _G.ConsolePort = nil, nil
  clearUnits()
end

-- 40) CP native settings (0.6.9): mock ConsolePort registry following the
--     FishAssist pilot harness (AddVariables capture, saved-or-default db
--     callable dispatching RegisterSafeCallback handlers with (owner, value),
--     raw ConsolePortSettings store for seeding presence checks).
local function installMockCP(opts)
  opts = opts or {}
  local store = opts.store or {}
  if opts.saved then for k, v in pairs(opts.saved) do store[k] = v end end
  local defaults, callbacks, writes = {}, {}, {}
  local payload, addCalls = nil, 0
  local DataMock = {
    Bool = function(v)
      return { ctor = "Bool", val = v, Get = function(self) return self.val end }
    end,
    Number = function(v, step, signed)
      return { ctor = "Number", val = v, step = step, signed = signed,
        Get = function(self) return self.val end }
    end,
  }
  local cpHead, cpMain, cpSort = "", "", 0
  local function DefineMock(v1, v2, startIndex)
    if type(v1) == "string" then
      cpHead, cpMain, cpSort = v1, v2, startIndex or 0
      return nil
    end
    cpSort = cpSort + 1
    v1.sort, v1.head, v1.main = cpSort, cpHead, cpMain
    return v1
  end
  local cpdb = setmetatable({ Data = DataMock }, { __call = function(self, path, val)
    if type(path) ~= "string" then return nil end
    local key = path:match("^Settings/(.+)$")
    if not key then return nil end
    if val ~= nil then
      store[key] = val
      writes[#writes + 1] = { key = key, value = val }
      for _, cb in ipairs(callbacks["Settings/" .. key] or {}) do
        pcall(cb.fn, cb.owner, val)
      end
      return val
    end
    if store[key] ~= nil then return store[key] end
    return defaults[key]
  end })
  function cpdb:RegisterSafeCallback(event, fn, owner)
    callbacks[event] = callbacks[event] or {}
    callbacks[event][#callbacks[event] + 1] = { fn = fn, owner = owner }
  end
  _G.ConsolePort = {
    AddVariables = function(self, vars)
      addCalls = addCalls + 1
      payload = vars
      for k, entry in pairs(vars) do defaults[k] = entry[1]:Get() end
    end,
    GetData = function(self) return cpdb end,
  }
  _G.ConsolePortSettings = store
  _G.INTERFACE_LABEL = "Interface"
  if not opts.noAPI then
    _G.CPAPI = {
      LinkEnv = function(name, env)
        env = env or {}
        env.db = cpdb
        return DefineMock, DataMock, env, cpdb, name, nil
      end,
    }
  end
  return {
    store = store, defaults = defaults, callbacks = callbacks, writes = writes,
    vars = function() return payload end,
    addCalls = function() return addCalls end,
    write = function(key, val) return cpdb("Settings/" .. key, val) end,
  }
end

local function uninstallMockCP()
  _G.ConsolePort, _G.CPAPI, _G.ConsolePortSettings, _G.INTERFACE_LABEL = nil, nil, nil, nil
end

local function spyHas(mock, key, value)
  for _, w in ipairs(mock.writes) do
    if w.key == key and w.value == value then return true end
  end
  return false
end

do
  -- 40a) Registration payload: exact keys/types/defaults/group, registered once.
  local mock = installMockCP()
  local nsP, frameP = loadAddon({})
  login(frameP)
  local vars = mock.vars()
  check(vars ~= nil, "40a: AddVariables payload captured")
  local nvars = 0
  for _ in pairs(vars or {}) do nvars = nvars + 1 end
  check(nvars == 4, "40a: exactly 4 registered vars")
  check(mock.addCalls() == 1, "40a: registration happens once across ADDON_LOADED+PLAYER_LOGIN")
  local function entry(k) return vars and vars[k] or nil end
  local ev = entry("SoftTipVisible")
  check(ev ~= nil and ev[1].ctor == "Bool" and ev[1].val == true
    and ev.name == "Enabled" and ev.head == "SoftTip"
    and ev.main == "Interface" and type(ev.sort) == "number" and ev.advd == nil,
    "40a: SoftTipVisible Bool(true) with SoftTip head group")
  local ex = entry("SoftTipX")
  check(ex ~= nil and ex[1].ctor == "Number" and ex[1].val == 0
    and ex[1].step == 1 and ex[1].signed == true and ex.head == "SoftTip",
    "40a: SoftTipX Number(0,1,true)")
  local ey = entry("SoftTipY")
  check(ey ~= nil and ey[1].ctor == "Number" and ey[1].val == 100
    and ey[1].step == 1 and ey[1].signed == true and ey.head == "SoftTip",
    "40a: SoftTipY Number(100,1,true)")
  local eu = entry("SoftTipYUser")
  check(eu ~= nil and eu[1].ctor == "Bool" and eu[1].val == false
    and eu.advd == true and eu.head == "SoftTip",
    "40a: SoftTipYUser Bool(false) advanced")
  local dbp = nsP.GetDB()
  check(dbp.visible == true and dbp.x == 0 and dbp.y == 100 and dbp.yUser == false,
    "40a: cache synced from registry defaults")
  check(frameP.shown == true and nsP.OwnerCount() == 1,
    "40a: crosshair shown with own owner after CP-synced login")

  -- 40b) Seed-once: only keys actually present in legacy SV seed; a later
  --      registry value is never overwritten by the legacy value.
  local mock2 = installMockCP()
  local nsS, frameS = loadAddon({ x = 40 })
  login(frameS)
  check(mock2.store.SoftTipX == 40, "40b: legacy x=40 seeds registry")
  check(mock2.store.SoftTipVisible == nil and mock2.store.SoftTipY == nil
    and mock2.store.SoftTipYUser == nil,
    "40b: keys absent from legacy SV are not seeded")
  check(nsS.GetDB().x == 40 and nsS.GetDB().cpSettingsSeeded == true,
    "40b: cache synced from seed and seeded flag stored in own SV")
  mock2.write("SoftTipX", 10)
  check(nsS.GetDB().x == 10, "40b: later registry x=10 applies live")
  local nsS2, frameS2 = loadAddon({ x = 40, cpSettingsSeeded = true })
  login(frameS2)
  check(nsS2.GetDB().x == 10 and mock2.store.SoftTipX == 10,
    "40b: second load does not overwrite registry x=10 with legacy x=40")

  -- 40c) Raw ConsolePortSettings presence: an already-saved registry value
  --      wins over the legacy key; other present legacy keys still seed.
  local mock3 = installMockCP({ saved = { SoftTipX = 10 } })
  local nsR, frameR = loadAddon({ x = 40, visible = false })
  login(frameR)
  check(mock3.store.SoftTipX == 10 and nsR.GetDB().x == 10,
    "40c: raw saved SoftTipX=10 not overwritten by legacy x=40")
  check(mock3.store.SoftTipVisible == false and nsR.GetDB().visible == false
    and frameR.shown == false,
    "40c: legacy visible=false seeds where registry had no saved value")

  -- 40d) Callbacks: visible off -> release+hide, on -> acquire+show.
  local mock4 = installMockCP()
  local nsCb, frameCb = loadAddon({})
  login(frameCb)
  check(frameCb.shown == true and nsCb.OwnerCount() == 1, "40d: shown before callback")
  mock4.write("SoftTipVisible", false)
  check(nsCb.GetDB().visible == false and nsCb.OwnerCount() == 0
    and frameCb.shown == false,
    "40d: visible=false callback releases own key and hides")
  mock4.write("SoftTipVisible", true)
  check(nsCb.GetDB().visible == true and nsCb.OwnerCount() == 1
    and frameCb.shown == true,
    "40d: visible=true callback re-acquires own key and shows")

  -- 40e) Callbacks: x sets the anchor; y sets yUser like slash <x> <y>;
  --      yUser=false returns to the automatic cursor anchor.
  mock4.write("SoftTipX", 25)
  check(nsCb.GetDB().x == 25 and frameCb.points[1][4] == 25,
    "40e: x callback updates db.x and relayouts")
  mock4.write("SoftTipY", 130)
  check(nsCb.GetDB().y == 130 and nsCb.GetDB().yUser == true
    and near(pointY(frameCb), 1210),
    "40e: y callback sets yUser=true (explicit offset, like slash)")
  check(mock4.store.SoftTipYUser == true,
    "40e: y callback writes the derived yUser through to the registry")
  mock4.write("SoftTipYUser", false)
  check(nsCb.GetDB().yUser == false and near(pointY(frameCb), 1080),
    "40e: yUser=false callback returns to automatic cursor Y")
  mock4.write("SoftTipY", 100)
  check(nsCb.GetDB().y == 100 and nsCb.GetDB().yUser == true
    and near(pointY(frameCb), 1180),
    "40e: y callback at 100 still counts as explicit (yUser=true)")

  -- 40f) Slash write-through: panel registry reflects slash changes (spy).
  slash("off")
  check(mock4.store.SoftTipVisible == false and nsCb.GetDB().visible == false
    and frameCb.shown == false, "40f: slash off writes registry + cache")
  check(spyHas(mock4, "SoftTipVisible", false), "40f: slash off registry write recorded")
  slash("on")
  check(mock4.store.SoftTipVisible == true and nsCb.GetDB().visible == true
    and frameCb.shown == true, "40f: slash on writes registry + cache")
  slash("30 140")
  check(mock4.store.SoftTipX == 30 and mock4.store.SoftTipY == 140
    and mock4.store.SoftTipYUser == true
    and nsCb.GetDB().x == 30 and nsCb.GetDB().y == 140 and nsCb.GetDB().yUser == true,
    "40f: slash <x> <y> writes x/y/yUser to registry + cache")
  check(spyHas(mock4, "SoftTipX", 30) and spyHas(mock4, "SoftTipY", 140)
    and spyHas(mock4, "SoftTipYUser", true),
    "40f: slash <x> <y> writes recorded for all three keys")
  slash("center")
  check(mock4.store.SoftTipX == 0 and mock4.store.SoftTipY == 100
    and mock4.store.SoftTipYUser == false
    and nsCb.GetDB().x == 0 and nsCb.GetDB().y == 100 and nsCb.GetDB().yUser == false,
    "40f: slash center writes defaults to registry + cache")

  -- 40g) GetData fallback without CPAPI.LinkEnv still registers (pilot path).
  local mock5 = installMockCP({ noAPI = true })
  local nsG, frameG = loadAddon({})
  login(frameG)
  check(mock5.vars() ~= nil and mock5.vars().SoftTipVisible.head == "SoftTip",
    "40g: registration works via GetData fallback without CPAPI.LinkEnv")

  -- 40h) No-CP fallback unchanged: no AddVariables -> own SV path as before.
  uninstallMockCP()
  local nsN, frameN = loadAddon({ x = 40 })
  login(frameN)
  check(nsN.GetDB().x == 40 and nsN.GetDB().cpSettingsSeeded == nil,
    "40h: without ConsolePort, legacy SV drives the cache and nothing seeds")
  slash("off")
  check(nsN.GetDB().visible == false and frameN.shown == false,
    "40h: slash off still works without CP")
  slash("on")
  check(nsN.GetDB().visible == true and frameN.shown == true,
    "40h: slash on still works without CP")
  -- CP table present but without AddVariables: guarded, behaves as no-CP.
  _G.ConsolePort = {}
  local nsN2, frameN2 = loadAddon({})
  login(frameN2)
  check(nsN2.GetDB().visible == true and frameN2.shown == true,
    "40h: ConsolePort without AddVariables is ignored")
  slash("off")
  check(nsN2.GetDB().visible == false and frameN2.shown == false,
    "40h: slash path unchanged when AddVariables unavailable")
  uninstallMockCP()
end

-- V) version: toc ## Version == code Version == _G.CPSoftTip.Version --------
do
  local f = io.open(scriptDir .. "/../ConsolePort_SmartExtraButton.toc", "r")
  local tocVer
  if f then
    for line in f:lines() do
      tocVer = line:match("^##%s*Version:%s*(%S+)")
      if tocVer then break end
    end
    f:close()
  end
  check(tocVer ~= nil, "V: toc declares ## Version")
  local nsV = loadAddon({})
   check(nsV.Version == "0.6.9", "V: code version is 0.6.9")
  check(_G.CPSoftTip ~= nil and _G.CPSoftTip.Version == nsV.Version,
    "V: _G.CPSoftTip.Version exposes the code version")
  -- Merged addon (0.12.0): toc ## Version is the addon-level version;
  -- the SoftTip module keeps its own VERSION (0.6.9) for its status print.
  check(tocVer == "0.13.0",
    ("V: merged toc Version is the addon version (%s)"):format(tostring(tocVer)))
  local before = #printed
  slash("status")
  local first = printed[before + 1] or ""
  check(#printed > before, "V: /cpsofttip status prints lines")
  check(first:find("version=" .. tostring(nsV.Version), 1, true) ~= nil,
    "V: /cpsofttip status first line carries version=" .. tostring(nsV.Version))
end

io.write(("\n%d passed, %d failed\n"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
