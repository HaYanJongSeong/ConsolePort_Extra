-- Crosshair module (0.13.0 merge): Smart's own crosshair claim logic merged
-- with the former SoftTip addon (frame names CPSoftTipFrame/CPSoftTipTooltip
-- and claim key 'ConsolePort_SoftTip' kept). Effective crosshair on =
-- SmartXhair (sdb.xhair) AND SoftTipVisible (SoftTip db.visible), enforced
-- in the SoftTip ApplyVisibility below. Settings registration for the
-- SoftTip vars lives in the SoftTip section (keys unchanged).
local ns = select(2, ...)
if type(ns) ~= 'table' then ns = rawget(_G, 'ConsolePortExtraSmartNS') end
if type(ns) ~= 'table' then ns = {} end
_G.ConsolePortExtraSmartNS = ns
if type(ns.S) ~= 'table' then ns.S = { db = {}, lootRefresh = { requested = {} } } end
local S = ns.S
local M = ns.M or {}
if ns.M == nil then ns.M = M end
local ADDON_NAME_ARG, ADDON_ENV_ARG = ...
local ADDON_NAME = ADDON_NAME_ARG or "ConsolePort_SmartExtraButton"
local sdb = S.db
-- Standalone-load fallbacks (SoftTip suite loads this file without Core):
ns.Core = ns.Core or {}
ns.Core.say = ns.Core.say or function(...) if print then print(...) end end
ns.Core.inCombat = ns.Core.inCombat or function() return false end
ns.Core.readable = ns.Core.readable or function(v) return v ~= nil end
ns.Core.safeCall = ns.Core.safeCall or function(fn, a, b) if type(fn) == 'function' then return fn(a, b) end end
local say = ns.Core.say
local inCombat = ns.Core.inCombat
local readable = ns.Core.readable
local safeCall = ns.Core.safeCall
local SHARE_KEY = 'ConsolePort_SmartExtraButton'
ns.SmartXhair = ns.SmartXhair or {}
-- CROSSHAIR (merged from ConsolePort_CombatModeCrosshair; local copy only)     --
--------------------------------------------------------------------------------
-- IMPORTANT: this section deliberately creates NO GameTooltip / tooltip frame.
-- ConsolePort already owns the soft-target tooltip; duplicating it here caused
-- two tooltips in-game. We ONLY draw the crosshair texture and recolor it from
-- the soft-target reaction S.events. Do not add a tooltip here.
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

-- Same 0.6 S.fallback guard as the source addon: out-of-range / missing values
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
	-- In shared mode ConsolePort_SoftTip owns the frame and recolors it from its
	-- own soft-target S.events. Do not duplicate that logic here.
	if S.usingShared then return end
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

-- Shared crosshair. When ConsolePort_SoftTip is installed it OWNS the crosshair;
-- this addon acquires the same frame instead of creating CPEQCrosshairFrame, so
-- two crosshairs are never drawn. initOnce mounts via adoptShared (same
-- addon since 0.13.0; no late external adopt): hide our own frame and acquire the
-- shared one. Without SoftTip the previous local crosshair is used unchanged.
local function softTipApi()
	local api = rawget(_G, 'CPSoftTip')
	if type(api) == 'table'
		and type(api.AcquireCrosshair) == 'function'
		and type(api.ReleaseCrosshair) == 'function' then
		return api
	end
	return nil
end
M.GetSoftTip = softTipApi

local function isSharedCrosshair()
	return S.usingShared
end
M.IsCrosshairShared = isSharedCrosshair

local function releaseShared()
	if not S.usingShared then return false end
	local api = S.sharedOwner or softTipApi()
	S.usingShared = false
	S.sharedOwner = nil
	if api then pcall(api.ReleaseCrosshair, api, SHARE_KEY) end
	return true
end

local function adoptShared(api)
	api = api or softTipApi()
	if not api then return false end
	if S.usingShared then return true end
	S.usingShared = true
	S.sharedOwner = api
	-- Our own frame, if an earlier load order already built it, must go away.
	if crosshairFrame then
		crosshairFrame:Hide()
		if crosshairTexture then crosshairTexture:Hide() end
	end
	if sdb.xhair ~= false then
		pcall(api.AcquireCrosshair, api, SHARE_KEY)
	end
	return true
end
M.AdoptSoftTipCrosshair = function() return adoptShared() end
M.ReleaseSoftTipCrosshair = releaseShared

-- Toggle persisted in OUR CPEQDB. No CVar / ConsolePort write here.
-- Shared mode: the toggle releases / re-acquires our claim on SoftTip's
-- crosshair; SoftTip still draws it for its own claim while it is enabled.
local function setCrosshairEnabled(enabled)
	local on = enabled and true or false
	sdb.xhair = on
	if S.usingShared then
		local api = S.sharedOwner or softTipApi()
		if api then
			if on then
				pcall(api.AcquireCrosshair, api, SHARE_KEY)
			else
				pcall(api.ReleaseCrosshair, api, SHARE_KEY)
			end
		end
		if crosshairFrame and not on then
			crosshairFrame:Hide()
			if crosshairTexture then crosshairTexture:Hide() end
		end
		return on
	end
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
	if S.usingShared then return nil end
	if crosshairFrame then return crosshairFrame end
	if not CreateFrame then return nil end
	crosshairY = readCrosshairY()
	crosshairFrame = CreateFrame('Frame', 'CPEQCrosshairFrame', UIParent)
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

-- /cpeq y writes ONLY the already-approved CursorCenteredYPos CVar and
-- repositions immediately. Never touches any other CVar or ConsolePort setting.
local function setCrosshairY(value)
	local n = tonumber(value)
	if not n or n < 0.01 or n > 0.99 then
		say('CPEQ: usage: /cpeq y <0.01..0.99>')
		return false
	end
	if SetCVar then SetCVar('CursorCenteredYPos', tostring(n)) end
	crosshairY = n
	setCrosshairPosition(crosshairScale or STARTING_SCALE)
	say('CPEQ: CursorCenteredYPos -> ' .. tostring(n))
	return true
end
function ns.SmartXhair.mount()
	if softTipApi() then adoptShared() end
	initCrosshair()
	if sdb.xhair == false then setCrosshairEnabled(false) end
end
ns.SmartXhair.setCrosshairEnabled = setCrosshairEnabled
ns.SmartXhair.setCrosshairY = setCrosshairY
ns.SmartXhair.handleCrosshairReaction = handleCrosshairReaction
ns.SmartXhair.adoptShared = adoptShared
M.InitCrosshair = initCrosshair
M.GetCrosshair = function() return crosshairFrame end
M.SetCrosshairEnabled = setCrosshairEnabled
M.SetCrosshairY = setCrosshairY

local VERSION = '0.6.10'
local ADDON_NAME = ADDON_NAME_ARG or "ConsolePort_SmartExtraButton" -- merged addon folder (0.12.0); claim key below unchanged
_G.CPSoftTip = ns
ns.Version = VERSION -- public field: readable in-game as _G.CPSoftTip.Version

local BASE = "Interface\\AddOns\\ConsolePort_SmartExtraButton\\assets\\crosshairDefault.blp"
local HIT = "Interface\\AddOns\\ConsolePort_SmartExtraButton\\assets\\crosshairDefault-hit.blp"
local SIZE = 64
local FALLBACK_Y = 100
local CURSOR_CVAR = "CursorCenteredYPos"
local REPLACED_ADDON = "ConsolePort_CombatModeCrosshair"
local DEFAULTS = { x = 0, y = 100, visible = true }
local COLORS = {
  hostile = { 1, 0.2, 0.3, 1 },
  neutral = { 1, 0.82, 0.25, 0.85 },
  friendly_npc = { 0, 1, 0.3, 0.8 },
  friendly_player = { 0.3, 0.6, 1, 0.8 },
  object = { 1, 0.8, 0.2, 0.8 },
  base = { 1, 1, 1, 0.5 },
  mounted = { 1, 1, 1, 0 },
}

-- Legacy diagnostic candidate order; never used to select a displayed unit.
-- `target` (hard target) is last so a neutral/friendly quest NPC still gets a
-- tooltip. `softneutral` is deliberately absent: 12.1.x has no such token and
-- UnitExists would only ever throw for it.
local FALLBACK_TOKENS = {
  "softinteract", "softenemy", "softfriend", "target",
}

-- Soft-target CVars reported for diagnostics only.
local SOFT_CVARS = {
  "SoftTargetEnemy", "SoftTargetFriend", "SoftTargetInteract",
  "SoftTargetTooltipFriend",
}
-- ConsolePort tooltips that may already describe the soft target. Read-only.
local CP_TOOLTIPS = {
  "BattlePetTooltip", "FloatingBattlePetTooltip", "PetBattlePrimaryUnitTooltip",
  "ConsolePortPopupMenuTooltip",
  "ConsolePortLootButtonTooltip",
  "ConsolePortCredits",
  "ConsolePortForeverModTooltip",
  "ItemRefTooltip", "ShoppingTooltip1", "ShoppingTooltip2", "EmbeddedItemTooltip",
}

-- db is OUR OWN SavedVariables table (see adoptSaved() below). It is published
-- at file scope and NEVER reassigned: every function closes over this one
-- table, so identity survives adoption, migration and defaults.
local db = {}
_G.CPSoftTipDB = db
-- Adoption state: set by InitDB() (own ADDON_LOADED) once the disk table has
-- been merged in. Guards the layout / tooltip / CVar work that needs real
-- SavedVariables instead of the empty file-scope table.
local adopted = false
local adoptedFromDisk = false
-- Settings live in CPSoftTipDB only (0.13.2: no CP registry vars for SoftTip;
-- slash + defaults are the only writers, db is the SV table itself).
local activeAttempt, consumedAttempt, activePet
local globalTipWatched, globalOwnerWatched = false, false
local lastState
local pollElapsed = 0
local anchorX, anchorY = 0, FALLBACK_Y
local loadedCVars = {}   -- values read at load, reported by /cpsofttip status

local frame = CreateFrame("Frame", "CPSoftTipFrame", UIParent)
frame:SetFrameStrata("BACKGROUND")
frame:SetSize(SIZE, SIZE)
local art = frame:CreateTexture(nil, "OVERLAY")
art:SetAllPoints(frame)
art:SetBlendMode("BLEND")
art:SetTexture(BASE)
ns.Crosshair = frame
ns.Art = art

local tip = CreateFrame("GameTooltip", "CPSoftTipTooltip", nil, "GameTooltipTemplate")
tip:SetClampedToScreen(true)
ns.Tooltip = tip

-- A value may come back restricted ("secret") in 12.x, and a value can also be
-- readable-but-inaccessible. Both must fall back instead of being compared, so
-- Secret() checks issecretvalue first and canaccessvalue next, each only when
-- that function exists (same guard as ConsolePort_BugFix readable()).
local function Secret(value)
  local isSecret = rawget(_G, "issecretvalue")
  if type(isSecret) == "function" then
    local ok, secret = pcall(isSecret, value)
    if not ok or secret ~= false then return true end
  end
  local canAccess = rawget(_G, "canaccessvalue")
  if type(canAccess) == "function" then
    local ok, access = pcall(canAccess, value)
    if not ok or access ~= true then return true end
  end
  return false
end

local function PublicBool(value)
  if Secret(value) or value == nil then return nil end
  return value and true or false
end

-- Every token read is pcall guarded, because token support varies by build
-- and UnitExists/UnitName can then throw.
local function HasUnit(token)
  local ok, exists = pcall(UnitExists, token)
  if not ok then return false end
  if not Secret(exists) and exists then return true end
  local okName, name = pcall(UnitName, token)
  if not okName or Secret(name) or name == nil then return false end
  return name ~= "" and name ~= UNKNOWNOBJECT
end

-- A token is usable only when UnitExists answers without error and without nil.
local function TokenSupported(token)
  local ok, exists = pcall(UnitExists, token)
  return ok and not Secret(exists) and exists ~= nil
end

-- Crosshair reaction color still follows the soft target. This is intentionally
-- separate from the tooltip target: the crosshair color can describe the soft
-- target while the tooltip below it describes the mouseover unit, and the two
-- can disagree.
local function AimToken()
  if HasUnit("softenemy") then return "softenemy" end
  if HasUnit("softfriend") then return "softfriend" end
  if HasUnit("softinteract") then return "softinteract" end
end

-- Legacy candidate resolver for diagnostic comparisons only.
local function TooltipToken()
  local ok, exists = pcall(UnitExists, "mouseover")
  local mouseover = ok and not Secret(exists) and exists
  if mouseover then return "mouseover", "mouseover", true end
  for _, token in ipairs(FALLBACK_TOKENS) do
    if TokenSupported(token) and HasUnit(token) then return token, token, false end
  end
  return nil, "none", false
end

local function StateFor(token)
  if not token then return "base" end
  if IsMounted and IsMounted() then return "mounted" end
  if PublicBool(UnitIsGameObject(token)) then return "object" end
  local reaction = UnitReaction("player", token)
  if Secret(reaction) then return "base" end
  -- Reaction 4 is neutral for every unit type, including quest NPCs. It is
  -- checked first so a neutral player is yellow, not green/red.
  if reaction == 4 then return "neutral" end
  if PublicBool(UnitIsPlayer(token)) then
    local attack = PublicBool(UnitCanAttack("player", token))
    if attack == nil then return "base" end
    return attack and "hostile" or "friendly_player"
  end
  if type(reaction) ~= "number" then return "base" end
  -- Hostile is strictly below 4; 4 itself is neutral and >= 5 is friendly.
  if reaction < 4 then return "hostile" end
  if reaction >= 5 then return "friendly_npc" end
  return "base"
end

-- SoftTip replaces ConsolePort_CombatModeCrosshair, so the replacement addon is
-- never suppressed. This only reports whether the replaced addon is still
-- loaded/active, so /softtip status can warn. Read-only; never disables it.
local function ReplacedAddonActive()
  local ok, loaded = pcall(function()
    if C_AddOns and C_AddOns.IsAddOnLoaded then
      return C_AddOns.IsAddOnLoaded(REPLACED_ADDON)
    elseif IsAddOnLoaded then
      return IsAddOnLoaded(REPLACED_ADDON)
    end
    return nil
  end)
  if ok and loaded then return true, "addon-loaded" end
  local f = _G.ConsolePort_CombatModeCrosshairFrame
  if f and f.IsShown and f:IsShown() then return true, "frame-shown" end
  if ok and loaded == false then return false, "addon-not-loaded" end
  return false, "unknown"
end
ns.ReplacedAddonActive = ReplacedAddonActive

-- The global GameTooltip, while shown, belongs to somebody else (ConsolePort's
-- soft-target tooltip, Blizzard mouseover frames, ...). This addon never draws
-- with it; it only reads visibility so two tooltips never share the anchor.
local function GlobalTipShown()
  local gtFrame = rawget(_G, "GameTooltip")
  if type(gtFrame) ~= "table" or type(gtFrame.IsShown) ~= "function" then return false end
  local ok, shown = pcall(gtFrame.IsShown, gtFrame)
  if not ok or Secret(shown) or shown == nil then return false end
  return shown == true
end
ns.GlobalTipShown = GlobalTipShown

local function CpTooltipShown()
  local ok, shown = pcall(function()
    if GlobalTipShown() then return true end
    for _, name in ipairs(CP_TOOLTIPS) do
      local f = _G[name]
      if f and f.IsShown and f:IsShown() then return true end
    end
    for i = 1, 8 do
      local f = _G["ConsolePortTempAbilityTooltip" .. i]
      if f and f.IsShown and f:IsShown() then return true end
    end
    return false
  end)
  return ok and shown == true
end

local function CursorAnchorY()
  local value = tonumber(GetCVar(CURSOR_CVAR))
  if not value or value <= 0 or value >= 1 then return FALLBACK_Y, "fallback" end
  local height = GetScreenHeight()
  if type(height) ~= "number" or height <= 0 then return FALLBACK_Y, "fallback" end
  return height * value, "cvar"
end

local function ReadCVar(name)
  local ok, value = pcall(GetCVar, name)
  if not ok or Secret(value) or value == nil then return nil end
  return tostring(value)
end

local function ReadSoftCVars()
  local values = {}
  for _, name in ipairs(SOFT_CVARS) do values[name] = ReadCVar(name) end
  return values
end

local function FormatCVars(values)
  local parts = {}
  for _, name in ipairs(SOFT_CVARS) do
    parts[#parts + 1] = name .. "=" .. tostring(values and values[name])
  end
  return table.concat(parts, ",")
end

local function ApplyCrosshair(state)
  if state == lastState then return end
  lastState = state
  local c = COLORS[state] or COLORS.base
  art:SetTexture(state == "hostile" and HIT or BASE)
  art:SetVertexColor(c[1], c[2], c[3], c[4])
end

-- Crosshair visibility is reference counted per owner key. ConsolePort_SoftTip
-- holds its own key while the master toggle is on; ConsolePort_SmartExtraButton
-- acquires the same crosshair instead of drawing a second one.
local SELF_KEY = "ConsolePort_SoftTip"
local acquired = {}
ns.AcquiredOwners = acquired

local function OwnerCount()
  local n = 0
  for _ in pairs(acquired) do n = n + 1 end
  return n
end
ns.OwnerCount = OwnerCount

local function ApplyVisibility()
  if not adopted then return end
  if db.visible and sdb.xhair ~= false and OwnerCount() > 0 then frame:Show() else frame:Hide() end
end

local function AcquireCrosshair(ownerKey)
  if type(ownerKey) ~= "string" or ownerKey == "" then return false end
  acquired[ownerKey] = true
  ApplyVisibility()
  return true
end

local function ReleaseCrosshair(ownerKey)
  if type(ownerKey) ~= "string" or ownerKey == "" then return false end
  acquired[ownerKey] = nil
  ApplyVisibility()
  return true
end

local function OwnerKey(a, b)
  if type(b) == "string" then return b end
  return a
end

-- Public API, names fixed for ConsolePort_SmartExtraButton.
-- Both colon and dot calls are accepted.
function ns.AcquireCrosshair(a, b) return AcquireCrosshair(OwnerKey(a, b)) end
function ns.ReleaseCrosshair(a, b) return ReleaseCrosshair(OwnerKey(a, b)) end

function ns.SetCrosshairState(a, state)
  if type(state) ~= "string" then state = a end
  if type(state) ~= "string" or not COLORS[state] then return false end
  ApplyCrosshair(state)
  return true
end

function ns.GetCrosshairAnchor()
  return anchorX, anchorY, "CENTER", UIParent
end

local laidOut = false
local function Layout()
  ApplyVisibility()
  local height = CursorAnchorY()
  local y = db.yUser and (height + db.y) or height
  -- Identical anchor: the point is already set; skip the frame calls.
  if laidOut and anchorX == db.x and anchorY == y then return end
  anchorX, anchorY = db.x, y
  laidOut = true
  frame:ClearAllPoints()
  frame:SetPoint("CENTER", UIParent, "BOTTOM", anchorX, anchorY)
end

local function ReadTooltipGUID(token)
  local guid = UnitGUID(token)
  -- Check accessibility before testing the value itself. Any failed read or
  -- failed guard is handled as unknown by the caller.
  if issecretvalue and issecretvalue(guid) then return nil end
  if canaccessvalue and not canaccessvalue(guid) then return nil end
  if type(guid) == "string" and guid ~= "" then return guid end
end

local function ClearTooltipIdentity()
  activeAttempt, activePet = nil, nil
end

local function SuppressTooltip()
  ClearTooltipIdentity()
  if tip:IsShown() then tip:Hide() end
end

local function ReadNativeFailure()
  local handler = _G.ConsolePortTargetingHandler
  if not handler or type(handler.GetReticleTooltipFailure) ~= "function" then return end
  local id, guid = handler:GetReticleTooltipFailure()
  if Secret(id) or Secret(guid) or type(id) ~= "number" or type(guid) ~= "string" then return end
  if ReadTooltipGUID("mouseover") == guid then return id end
end

local function MayShowFallback()
  if db.visible ~= true or not globalTipWatched then return false end
  if PublicBool(GameTooltip:IsShown()) ~= false or PublicBool(GameTooltip:IsVisible()) ~= false then return false end
  for _, name in ipairs(CP_TOOLTIPS) do
    local f = _G[name]
    if f and PublicBool(f:IsShown()) ~= false then return false end
  end
  for i = 1, 8 do
    local f = _G["ConsolePortTempAbilityTooltip" .. i]
    if f and PublicBool(f:IsShown()) ~= false then return false end
  end
  return true
end

local function OptionalPetID(fn, token)
  if type(fn) ~= "function" then return end
  local ok, id = pcall(fn, token)
  if ok and not Secret(id) and type(id) == "number" and id > 0 then return id end
end

local function PetOwnership(species)
  return C_PetJournal.GetOwnedBattlePetString(species)
end

-- Only a verified wild pet bypasses the native failure handshake. Never
-- substitute a soft unit for an existing (even unrelated) mouseover.
local function ReadWildPet()
  local combat = InCombatLockdown()
  if Secret(combat) then return false end
  if combat then return end
  local token = "mouseover"
  local hover = PublicBool(UnitExists(token))
  if hover == nil then return false end
  if hover then
    local wild = PublicBool(UnitIsWildBattlePet(token))
    if wild == nil then return false end
    if not wild then return end
  else
    token = nil
    for _, candidate in ipairs({"softinteract", "softfriend"}) do
      local exists = PublicBool(UnitExists(candidate))
      if exists == nil then return false end
      if exists then
        local wild = PublicBool(UnitIsWildBattlePet(candidate))
        if wild == nil then return false end
        if wild then token = candidate; break end
      end
    end
    if not token then return end
  end
  -- false means a pet claim is blocked, not an ordinary native attempt.
  if PublicBool(ConsolePort:IsCursorActive()) ~= false then return false end
  local focus = GetMouseFoci()
  if Secret(focus) or not WorldFrame or type(focus) ~= "table" then return false end
  if #focus == 0 then
    if PublicBool(WorldFrame:IsMouseMotionFocus()) ~= true then return false end
  elseif #focus ~= 1 or Secret(focus[1]) or focus[1] ~= WorldFrame then
    return false
  end
  local name = UnitName(token)
  if Secret(name) or type(name) ~= "string" or name == "" then return false end
  local level = UnitBattlePetLevel and UnitBattlePetLevel(token)
  if Secret(level) then return false end
  local text = "야생 전투 애완동물"
  if type(level) == "number" and level > 0 then text = text .. " · 레벨 " .. level end
  return token, name, text
end

local function ShowWildPet(token, name, base)
  local text = base
  local typeID = OptionalPetID(UnitBattlePetType, token)
  local label = typeID and rawget(_G, "BATTLE_PET_NAME_" .. typeID)
  if not Secret(label) and type(label) == "string" and label ~= "" then text = text .. " · " .. label end
  local species = OptionalPetID(UnitBattlePetSpeciesID, token)
  -- Cache even unavailable ownership until the displayed pet changes or hides.
  local identity = name .. "\n" .. text .. "\n" .. (species or "")
  if activePet == token and activeAttempt == identity and tip:IsShown() then return end
  SuppressTooltip()
  tip:ClearLines()
  GameTooltip_SetDefaultAnchor(tip, UIParent)
  tip:AddLine(name)
  tip:AddLine(text, 1, 1, 1)
  if species and C_PetJournal then
    local ok, owned = pcall(PetOwnership, species)
    if ok and not Secret(owned) and type(owned) == "string" and owned ~= "" then
      tip:AddLine(owned, 1, 1, 1)
    end
  end
  local unit, currentName, currentText = ReadWildPet()
  if token ~= unit or name ~= currentName or base ~= currentText or not MayShowFallback() then
    SuppressTooltip()
    return
  end
  activePet, activeAttempt = token, identity
  tip:Show()
end

local function UpdateTooltip()
  local ok, id = pcall(ReadNativeFailure)
  local safe, allowed = pcall(MayShowFallback)
  if safe and allowed and type(UnitIsWildBattlePet) == "function" then
    local read, token, name, text = pcall(ReadWildPet)
    if not read or token ~= nil then
      if ok and id then consumedAttempt = id end
      if not read or not token or not pcall(ShowWildPet, token, name, text) then SuppressTooltip() end
      return
    end
  end
  if not ok or not id or not safe or not allowed then
    if ok and id then consumedAttempt = id end
    SuppressTooltip()
    return
  end
  if activeAttempt == id and tip:IsShown() then return end
  SuppressTooltip()
  if consumedAttempt == id then return end
  consumedAttempt = id
  -- Anchor and population can throw; failed attempts must not cache a dead state.
  local ok, populated = pcall(function()
    tip:ClearLines()
    -- Same anchor rule as the live in-game tooltip (Edit Mode container / corner).
    GameTooltip_SetDefaultAnchor(tip, UIParent)
    -- Blizzard's TooltipDataHandler SetUnit delegate can explicitly fail.
    local result = tip:SetUnit("mouseover")
    return not Secret(result) and result ~= false
  end)
  if not ok or not populated then
    tip:Hide()
    ClearTooltipIdentity()
    return
  end
  -- Population can run scripts; never reveal after synchronous UI takeover.
  local current, currentID = pcall(ReadNativeFailure)
  safe, allowed = pcall(MayShowFallback)
  if current and currentID == id and safe and allowed then
    tip:Show()
    activeAttempt = id
  else
    SuppressTooltip()
  end
end

local function Update()
  ApplyCrosshair(StateFor(AimToken()))
  UpdateTooltip()
end

-- 0.5.0 rename: inherit SoftTipDB (and, before that, AzerPadSoftTipDB) only
-- when CPSoftTipDB was not on disk, then drop the old globals so the names
-- cannot drift apart.
--
-- 0.6.4 (P1): the SavedVariables are adopted in our own ADDON_LOADED, the way
-- ConsolePort_BugFix's adoptSaved() does it. The client runs this file's scope
-- FIRST, parses CPSoftTipDB from disk SECOND and fires ADDON_LOADED THIRD, so
-- the global at file scope is still our own empty table. Publishing it now and
-- merging the parsed table into it later keeps one identity: `db` is never
-- reassigned, and a late LoadAddOn() (PLAYER_LOGIN already past) still ends up
-- with a fully adopted db instead of a permanent nil.
local function adoptSaved()
  local saved = rawget(_G, "CPSoftTipDB")
  if type(saved) == "table" and saved ~= db then
    -- Disk wins key by key, but only for keys this table does not have yet.
    for k, v in pairs(saved) do
      if db[k] == nil then db[k] = v end
    end
    adoptedFromDisk = true
  end
  -- The client saves whatever this global points at; point it back at OUR table.
  _G.CPSoftTipDB = db
end

-- Legacy tables are merged the same way (nil keys only) and only when the new
-- name had nothing on disk; `db` itself is never replaced by them.
local function MigrateDB()
  if not adoptedFromDisk then
    local legacy = rawget(_G, "SoftTipDB")
    if type(legacy) ~= "table" then legacy = rawget(_G, "AzerPadSoftTipDB") end
    if type(legacy) == "table" and legacy ~= db then
      for k, v in pairs(legacy) do
        if db[k] == nil then db[k] = v end
      end
    end
  end
  _G.SoftTipDB = nil
  _G.AzerPadSoftTipDB = nil
end

-- SoftTip settings (0.13.2): own-db only (CPSoftTipDB). The CP registry
-- registration/callbacks/seed-sync were removed; applySettingValue below
-- is the single apply path for slash writes into the SV-backed db table.
local function normalizeCPValue(field, value)
  if Secret(value) or value == nil then return nil end
  if field == "visible" or field == "yUser" then
    if type(value) == "boolean" then return value end
    return nil
  end
  local n = tonumber(value)
  if n == nil then return nil end
  return math.floor(n)
end

-- Presence snapshot for one-time seeding: only keys actually present in the
-- legacy SV seed the registry, never defaults filled in by InitDB.
local function applySettingValue(field, value, source)
  local v = normalizeCPValue(field, value)
  if v == nil then return false end
  if field == "visible" then
    db.visible = v
    if v then
      AcquireCrosshair(SELF_KEY)
    else
      tip:Hide()
      ReleaseCrosshair(SELF_KEY)
    end
    return true
  end
  if db[field] == v then return true end
  db[field] = v
  if adopted then Layout() end
  return true
end

-- Idempotent: adoption and the defaults only fill nil keys, and the owner set
-- makes the acquire/release pair repeat safe, so a second call changes nothing.
local function InitDB()
  adoptSaved()
  MigrateDB()
  for k, v in pairs(DEFAULTS) do if db[k] == nil then db[k] = v end end
  -- Old installs saved y=90 before the Combat Mode offset became the default.
  if db.y == 90 then db.y = 100 end
  -- An old non-default y was a deliberate user choice; default 100/90 is not.
  if type(db.yUser) ~= "boolean" then db.yUser = (db.y ~= 100) end
  adopted = true
  -- The addon itself is the primary crosshair owner while the toggle is on.
  if db.visible then AcquireCrosshair(SELF_KEY) else ReleaseCrosshair(SELF_KEY) end
end

-- Observe global claims/displays and hide our own tooltip without changing the
-- global one. Missing hooks disable fallback. OnHide never grants eligibility.
local function InstallGlobalTooltipWatch()
  if globalTipWatched then return true end
  local gtFrame = rawget(_G, "GameTooltip")
  local hookfn = rawget(_G, "hooksecurefunc")
  if type(gtFrame) ~= "table" or type(hookfn) ~= "function" then return false end
  if not globalOwnerWatched then
    globalOwnerWatched = pcall(hookfn, gtFrame, "SetOwner", function()
      if adopted and tip:IsShown() then SuppressTooltip() end
    end)
  end
  if not globalOwnerWatched then return false end
  globalTipWatched = pcall(function()
    gtFrame:HookScript("OnShow", function()
      if adopted and tip:IsShown() then SuppressTooltip() end
    end)
  end)
  return globalTipWatched
end
ns.InstallGlobalTooltipWatch = InstallGlobalTooltipWatch
InstallGlobalTooltipWatch()

-- 0.6.4 (P8): the dispatch itself is isolated. CursorAnchorY() reads a CVar,
-- Layout() compares it, StateFor() compares unit values - any of those can
-- throw (or answer with a restricted value) and must cost exactly one event,
-- not the rest of the session. Same pattern as ConsolePort_BugFix and
-- ConsolePort_SmartExtraButton: pcall around the handler, one printed line.
local function handleEvent(_, event, arg1)
  if event == "ADDON_LOADED" then
    -- Own ADDON_LOADED is where the parsed SavedVariables are adopted and
    -- where every db-reading initializer runs. It fires for a late LoadAddOn()
    -- too, with PLAYER_LOGIN already past, so capture diagnostics and lay out here.
    if arg1 == ADDON_NAME then
      InitDB()
      loadedCVars = ReadSoftCVars()
      Layout()
    end
  elseif event == "PLAYER_LOGIN" then
    if adopted then
      Layout()
    end
    InstallGlobalTooltipWatch()
  elseif event == "CVAR_UPDATE" then
    if adopted and type(arg1) == "string" and arg1 == CURSOR_CVAR then Layout() end
  elseif event == "PLAYER_REGEN_ENABLED" or event == "PLAYER_ENTERING_WORLD"
      or event == "DISPLAY_SIZE_CHANGED"
      or event == "UI_SCALE_CHANGED" then
    if adopted then Layout() end
  end
  if adopted then Update(event) end
end

frame:SetScript("OnEvent", function(f, event, arg1)
  local ok, err = pcall(handleEvent, f, event, arg1)
  if not ok then
    local printfn = rawget(_G, "print")
    if type(printfn) == "function" then
      pcall(printfn, ("CPSoftTip: event %s failed: %s"):format(
        tostring(event), tostring(err)))
    end
  end
end)

-- Sample the native signal at 4 Hz, but recheck each frame while displaying.
frame:SetScript("OnUpdate", function(_, delta)
  if adopted and activeAttempt then
    UpdateTooltip()
  end
  pollElapsed = pollElapsed + delta
  if pollElapsed < 0.25 then return end
  pollElapsed = 0
  if not adopted then return end
  ApplyVisibility()
  if not activeAttempt then UpdateTooltip() end
end)

-- Registration is defensive: an event name a client does not know is skipped
-- instead of erroring. UPDATE_MOUSEOVER_UNIT is the crosshair target change.
local function EventValid(event)
  local ok, api = pcall(function()
    return C_EventUtils and C_EventUtils.IsEventValid
  end)
  if not ok or not api then return true end
  local ok2, valid = pcall(api, event)
  if not ok2 or Secret(valid) or valid == nil then return true end
  return valid ~= false
end

local function RegisterEventSafe(event)
  if not EventValid(event) then return false end
  return (pcall(frame.RegisterEvent, frame, event))
end

for _, event in ipairs({
  "ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_ENABLED",
  "DISPLAY_SIZE_CHANGED", "UI_SCALE_CHANGED", "CVAR_UPDATE",
  "PLAYER_SOFT_ENEMY_CHANGED", "PLAYER_SOFT_FRIEND_CHANGED",
  "PLAYER_SOFT_INTERACT_CHANGED", "PLAYER_TARGET_CHANGED",
  "UPDATE_MOUSEOVER_UNIT",
  "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_STOP", "PLAYER_MOUNT_DISPLAY_CHANGED",
}) do RegisterEventSafe(event) end

local function PrintCVarStatus()
  print(("CPSoftTip cvars: current=%s | loaded=%s | prev=%s | enabled=false | pending=0"):format(
    FormatCVars(ReadSoftCVars()), FormatCVars(loadedCVars),
    FormatCVars(type(db.prevCVars) == "table" and db.prevCVars or nil)))
end

-- Snapshot only: even a hidden tooltip with a matching token does not prove
-- that ConsolePort attempted and failed to show it.
local function Observe(read)
  local ok, value = pcall(function()
    local result = read()
    if not Secret(result) then return result end
  end)
  if ok then return value end
end

local function ObservedBool(read)
  local value = Observe(read)
  return type(value) == "boolean" and tostring(value) or "unknown"
end

local function PrintArbitrationStatus()
  local global = _G.GameTooltip
  local candidate = Observe(TooltipToken)
  local globalToken = Observe(function() return select(2, global:GetUnit()) end)
  local function Guid(token)
    if type(token) == "string" then
      return Observe(function() return ReadTooltipGUID(token) end)
    end
  end
  local candidateGUID, globalGUID = Guid(candidate), Guid(globalToken)
  local match = candidateGUID and globalGUID and tostring(candidateGUID == globalGUID) or "unknown"
  print(("CPSoftTip arbitration: cursorActive=%s | shown=%s | visible=%s | uiParentOwner=%s | candidate=%s | unitMatch=%s | failure=unknown"):format(
    ObservedBool(function() return ConsolePort:IsCursorActive() end),
    ObservedBool(function() return global:IsShown() end),
    ObservedBool(function() return global:IsVisible() end),
    ObservedBool(function() return global:IsOwned(UIParent) end),
    candidate or "none", match))
end

-- /cpsofttip on|off writes CPSoftTipDB.visible, so the master toggle is
-- persistent (SavedVariables), not session-only. /softtip stays as an alias.
local function SlashHandler(msg)
  msg = msg or ""
  local cmd = msg:match("^%s*(.-)%s*$")
  if cmd == "arbitration" then
    PrintArbitrationStatus()
    return
  end
  if cmd ~= "" and not adopted then InitDB() end
  if cmd == "status" then
    local base, mode = CursorAnchorY()
    local replaced, why = ReplacedAddonActive()
    local _, _, mouseover = TooltipToken()
    local displaying = activeAttempt ~= nil and tip:IsShown()
    local token, source = displaying and "mouseover" or nil, displaying and "native-failure" or "none"
    if displaying and activePet then token, source = activePet, "wild-pet" end
    print(("CPSoftTip status: version=%s | ownCrosshair=%s | crosshairOwners=%d | anchorY=%.1f (%s) | explicitOffset=%s (%.1f) | cpTooltip=%s | visible=%s | tooltipUnit=%s | source=%s | fallback=%s | mouseover=%s | replaces=%s[%s]"):format(
      tostring(ns.Version),
      tostring(db and db.visible == true), OwnerCount(), base, tostring(mode),
      tostring(db and db.yUser), db and db.y or 0,
      tostring(CpTooltipShown()), tostring(db and db.visible),
      tostring(token), tostring(source), tostring(displaying),
      tostring(mouseover), tostring(replaced), tostring(why)))
    PrintCVarStatus()
    if replaced then
      print("CPSoftTip warning: ConsolePort_CombatModeCrosshair is loaded/active - disable it, CPSoftTip replaces it.")
    end
    return
  elseif cmd == "" then
    print(("CPSoftTip %s: renamed from SoftTip / AzerPadSoftTip. Replaces "
      .. "ConsolePort_CombatModeCrosshair - do not run both."):format(tostring(ns.Version)))
    print("Commands: /cpsofttip status | arbitration | on | off | center | default | <x> <y> | cvars")
    return
  end
  if not adopted then InitDB() end
  -- Slash writes go through applySettingValue into the SV-backed db (0.13.2:
  -- no CP registry for SoftTip any more; CPSoftTipDB is the only store).
  if cmd == "center" or cmd == "default" then
    applySettingValue("x", 0, "slash")
    applySettingValue("y", 100, "slash")
    applySettingValue("yUser", false, "slash")
  elseif cmd == "on" then
    applySettingValue("visible", true, "slash")
  elseif cmd == "off" then
    applySettingValue("visible", false, "slash")
  elseif cmd == "cvars off" or cmd == "cvars on" then
    PrintCVarStatus()
    print("CPSoftTip cvars: diagnostics only; no settings were changed.")
  elseif cmd == "cvars" then
    PrintCVarStatus()
  else
    local x, y = cmd:match("^(-?%d+)%s+(-?%d+)$")
    if x and y then
      local nx, ny = tonumber(x), tonumber(y)
      applySettingValue("x", nx, "slash")
      applySettingValue("y", ny, "slash")
      applySettingValue("yUser", true, "slash")
    end
  end
  Layout()
  ClearTooltipIdentity()
  lastState = nil
  Update()
end

SLASH_CPSOFTTIP1 = "/cpsofttip"
SLASH_SOFTTIP1 = "/softtip"
SlashCmdList.CPSOFTTIP = SlashHandler
SlashCmdList.SOFTTIP = SlashHandler

ns.CpTooltipShown = CpTooltipShown
ns.CursorAnchorY = CursorAnchorY
ns.Layout = Layout
ns.Update = Update
ns.ApplyVisibility = ApplyVisibility
ns.TooltipToken = TooltipToken
ns.AimToken = AimToken
ns.Frame = frame
ns.Tip = tip
ns.InitDB = InitDB
ns.GetDB = function() return db end
ns.ReadSoftCVars = ReadSoftCVars
ns.SOFT_CVARS = SOFT_CVARS
