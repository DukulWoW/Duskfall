-- Duskfall UI/Moon.lua (C-06): the minimap's Day/Night indicator (the sun / moon; Blizzard's old
-- name for it, Dukul 1.3.0; "moon" in the code) opens Duskfall.
-- It is not GameTimeFrame but an anonymous child of MinimapCluster.MinimapContainer (made in
-- Blizzard_Minimap/Camelot/Diel.lua), found by its .Background atlas "UI-HUD-Minimap-NightCycle"
-- (A12, fstack). Clicking it does nothing by default, so it takes the minimap button's clicks
-- (ns.LauncherClick) and adds Duskfall's lines under its tooltip. Hooking the moon's own mouse
-- scripts did nothing on Forever (Dukul, 2026-11-26), so an invisible button of our own lies on top
-- of it, one strata up so no minimap frame catches the click first. The moon itself is never
-- changed; settings.moon = false hides the button.
-- Minimap addons may hide, fade or move the moon off screen: M.Usable() checks it can really be
-- seen and clicked, and the minimap button in "auto" mode shows itself when it can't. Checked at
-- login, again after other addons have set up, on every loading screen, when the moon is shown
-- or hidden, and when the Duskfall window opens.
-- Public: ns.Moon.Apply(), ns.Moon.Found(), ns.Moon.Searched(), ns.Moon.Usable(), ns.Moon.Check(),
--         ns.Moon.AddRing(host, anchor, size), ns.Moon.UpdateRings(), ns.Moon.Disc(), ns.Moon.Art()
local ADDON, ns = ...
local UI = ns.UI
local M = {}
ns.Moon = M

-- The atlas follows the clock: "...-DayCycle" by day, "...-NightCycle" by night (Dukul's /dusk moon,
-- 2026-11-26: only the night one was looked for, so by day the moon was never found)
local ATLAS = { ["ui-hud-minimap-daycycle"] = true, ["ui-hud-minimap-nightcycle"] = true }
local moon, hooked, catcher
local searched = false     -- the search is over (found or given up)

local function find()
  local host = MinimapCluster and MinimapCluster.MinimapContainer
  if not host or not host.GetChildren then return nil end
  for _, child in ipairs({ host:GetChildren() }) do
    local bg = child.Background
    if bg and bg.GetAtlas then
      local ok, atlas = pcall(bg.GetAtlas, bg)
      if ok and type(atlas) == "string" and ATLAS[atlas:lower()] then return child end
    end
  end
  return nil
end

local function on() return ns.cfg and ns.cfg.moon ~= false end

-- What the badge shows (1.4.2, Dukul; settings.moonIcon): "dynamic" (default) = the part of the
-- day's icon, the weather's while it rains, snows or blows sand; "time" = always the part of the day;
-- "weather" = always the weather (clear sky when there is none, or a kind with no icon);
-- "duskfall" = Duskfall's own icon. Also the Help page's sample.
-- The badge's size (1.4.2, Dukul: 15 -> 18, the time and weather icons need it); Help's sample too
local BADGE = 18
M.BADGE = BADGE
local WX_ART = { rain = true, snow = true, sand = true }
function M.BadgeArt(env)
  local pick = ns.cfg and ns.cfg.moonIcon or "dynamic"
  if pick == "duskfall" then return UI.ART .. "icon" end
  env = env or (ns.Detect and ns.Detect.state and ns.Detect.state.env) or ns.Situations.Snapshot()
  local wx = WX_ART[env.weather or ""] and env.weather
  if pick == "weather" then return UI.ART .. "Weather\\ui-" .. (wx or "clear") end   --noloc
  if pick == "dynamic" and wx then return UI.ART .. "Weather\\ui-" .. wx end   --noloc
  return UI.ART .. "Day\\ui-" .. (env.period or "day") .. "-small"   --noloc
end

-- Shown with all its parents, not faded out, a real size, and somewhere on the screen.
local function seen(region)
  if not region or not region:IsVisible() then return false end
  local a = region.GetEffectiveAlpha and region:GetEffectiveAlpha() or 1
  if a < 0.1 then return false end
  local w, h = region:GetSize()
  if (w or 0) < 6 or (h or 0) < 6 then return false end
  local l, b = region:GetLeft(), region:GetBottom()
  if not l or not b then return false end
  local sw, sh = UIParent:GetWidth(), UIParent:GetHeight()
  local s = region:GetEffectiveScale() / UIParent:GetEffectiveScale()
  local cx, cy = (l + w / 2) * s, (b + h / 2) * s
  return cx > 0 and cy > 0 and cx < sw and cy < sh
end

function M.Usable()
  if not moon or not on() then return false end
  return seen(moon) and seen(moon.Background)
end

function M.Found() return moon ~= nil end

-- The disc the arrow on the welcome points at (UI/Welcome.lua)
function M.Disc() return moon and (moon.Background or moon) or nil end

-- What the indicator looks like now, for Help's live sample (UI/Help.lua): { disc = atlas, ring =
-- atlas, discW, ringW } as far as known (nil fields: not found).
function M.Art()
  local out = {}
  if not moon then return out end
  local bg = moon.Background
  if bg and bg.GetAtlas then
    local ok, a = pcall(bg.GetAtlas, bg)
    if ok then out.disc, out.discW = a, bg:GetWidth() end
  end
  for _, r in ipairs({ moon:GetRegions() }) do
    if r ~= bg and r.GetAtlas then
      local ok, a = pcall(r.GetAtlas, r)
      if ok and type(a) == "string" and a:lower() == "ui-hud-minimap-frame-cycle" then
        out.ring, out.ringW = a, r:GetWidth()
      end
    end
  end
  return out
end
function M.Searched() return searched end

-- Tells the minimap button (auto mode) whether the moon can stand in for it.
function M.Check()
  if not searched then return end
  -- Not found at login (the minimap may be built later): look again now
  if not moon then
    moon = find()
    if moon then
      ns.Debug("minimap moon found late")
      M.Apply()
      return
    end
  end
  if ns.UpdateMinimapButton then ns.UpdateMinimapButton() end
end

local function describe(f)
  if not f then return "nil" end
  local name = f.GetName and f:GetName()
  local parent = f.GetParent and f:GetParent()
  local pname = parent and parent.GetName and parent:GetName()
  return string.format("%s (parent %s, %s %d, mouse %s, shown %s)", name or "anonymous", pname or "anonymous",   --noloc
    f.GetFrameStrata and f:GetFrameStrata() or "?", f.GetFrameLevel and f:GetFrameLevel() or -1,
    tostring(f.IsMouseEnabled and f:IsMouseEnabled()), tostring(f.IsVisible and f:IsVisible()))
end

-- /dusk moon: what Duskfall knows about the moon, then (after 3 s, hover the moon) what is under the mouse.
function M.Report()
  ns.Print("moon: searched %s, found %s, usable %s, setting %s.", tostring(searched), tostring(moon ~= nil),   --noloc
    tostring(M.Usable()), tostring(on()))
  if moon then ns.Print("moon frame: %s", describe(moon)) end   --noloc
  if catcher then ns.Print("click catcher: %s", describe(catcher)) end   --noloc
  local host = MinimapCluster and MinimapCluster.MinimapContainer
  if host and host.GetChildren then
    local n = 0
    for _, child in ipairs({ host:GetChildren() }) do
      n = n + 1
      local bg = child.Background
      local atlas = bg and bg.GetAtlas and bg:GetAtlas()
      if atlas then ns.Print("  container child %d: .Background atlas %s", n, tostring(atlas)) end   --noloc
    end
    ns.Print("  MinimapContainer has %d children.", n)   --noloc
  else
    ns.Print("  no MinimapCluster.MinimapContainer.")   --noloc
  end
  ns.Print("hover the moon now: in 3 seconds the frames under the mouse are listed.")   --noloc
  C_Timer.After(3, function()
    local foci = GetMouseFoci and GetMouseFoci() or {}
    if #foci == 0 then ns.Print("under the mouse: nothing that takes the mouse.") end   --noloc
    for i, f in ipairs(foci) do ns.Print("under the mouse %d: %s", i, describe(f)) end   --noloc
  end)
end

-- The glow (Dukul): while a setting is in effect where you stand, the sun glare (UI.GlowRing)
-- behind the icon. settings.ringGlow = false switches it off. Used on the moon badge and on the
-- minimap button (UI/Broker.lua).
local rings = {}

local function ringWanted()
  return ns.cfg and ns.cfg.enabled and ns.cfg.ringGlow ~= false and ns.ActiveLooks and #ns.ActiveLooks() > 0
end

-- host: the frame it lives on; anchor: the region it centres on; size: its width and height.
function M.AddRing(host, anchor, size)
  local r = UI.GlowRing(host, anchor, size)
  rings[#rings + 1] = r
  r.Set(ringWanted())
  return r
end

function M.UpdateRings()
  local on = ringWanted() and true or false
  for _, r in ipairs(rings) do r.Set(on) end
end
ns.Listen("EVALUATED", function() ns.Safe(M.UpdateRings, "glow ring") end)
ns.Listen("ONOFF", function() ns.Safe(M.UpdateRings, "glow ring") end)

local function hook()
  if hooked or not moon then return end
  hooked = true
  catcher = CreateFrame("Button", nil, moon)
  catcher:SetAllPoints(moon)
  catcher:SetFrameStrata("MEDIUM")
  catcher:RegisterForClicks("AnyUp")
  -- A tiny Duskfall icon on the moon's lower right: the moon opens Duskfall (Dukul). On the catcher,
  -- so it shows and hides with the takeover.
  local badge = catcher:CreateTexture(nil, "OVERLAY")
  badge:SetSize(BADGE, BADGE)
  local lastArt
  local function art()
    local a = M.BadgeArt()
    if a ~= lastArt then badge:SetTexture(a) lastArt = a end
  end
  art()
  M.UpdateBadge = art
  ns.Listen("EVALUATED", function() ns.Safe(art, "moon badge") end)   -- the part of the day or the weather changed
  -- It goes round the moon's rim like the hour hand of a clock (Dukul): 12 at the top, 3 on the
  -- right, 6 at the bottom, 9 on the left; 3 at night sits where 3 in the afternoon does. Same
  -- clock as Duskfall's own (server or local).
  local disc = moon.Background or catcher
  local function place()
    local env = ns.Situations.Snapshot()
    local a = ((env.hour % 12) + env.min / 60) / 12 * 2 * math.pi
    local r = math.max(8, (disc:GetWidth() or 30) / 2 + 1)   -- centred just outside the rim (Dukul)
    badge:ClearAllPoints()
    badge:SetPoint("CENTER", disc, "CENTER", r * math.sin(a), r * math.cos(a))
    art()   -- the 30 s tick too, in case dusk comes with nothing else changing
  end
  -- Behind it, the glow ring while a setting is in effect where you stand (M.AddRing)
  M.AddRing(catcher, badge, math.floor(36 * BADGE / 15 + 0.5))   -- the glow grows with the badge
  -- Grey while Duskfall is off (Dukul)
  local function dim() badge:SetDesaturated(not ns.cfg.enabled) end
  dim()
  ns.Listen("ONOFF", function() ns.Safe(dim, "moon badge") end)
  M.PlaceBadge = place
  place()
  C_Timer.NewTicker(30, function()
    if catcher:IsVisible() then ns.Safe(place, "moon badge") end
  end)
  catcher:HookScript("OnShow", function() ns.Safe(place, "moon badge") end)
  catcher:SetScript("OnClick", function(_, button)
    ns.Debug("moon click %s", tostring(button))
    ns.Safe(ns.LauncherClick, "moon click", button)
  end)
  catcher:SetScript("OnEnter", function(self)
    -- The moon's own tooltip first, if it has one, then Duskfall's lines
    local own = moon:GetScript("OnEnter")
    if own then pcall(own, moon) end
    if GameTooltip:IsOwned(moon) and GameTooltip:IsShown() then
      GameTooltip:AddLine(" ")
    else
      GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    end
    ns.Safe(ns.FillTooltip, "moon tooltip", GameTooltip)
    GameTooltip:Show()
  end)
  catcher:SetScript("OnLeave", function(self)
    local own = moon:GetScript("OnLeave")
    if own then pcall(own, moon) end
    if GameTooltip:IsOwned(self) or GameTooltip:IsOwned(moon) then GameTooltip:Hide() end
  end)
  -- A minimap addon hiding or showing it: look again on the next frame (after its layout)
  local again = function() C_Timer.After(0, function() ns.Safe(M.Check, "moon check") end) end
  moon:HookScript("OnShow", again)
  moon:HookScript("OnHide", again)
end

function M.Apply()
  if moon then
    if on() then
      hook()
      catcher:Show()
    elseif catcher then
      catcher:Hide()
    end
  end
  M.Check()
end

-- The minimap is built by a Blizzard addon: look at login, and again a little later.
local tries = 0
local function look()
  tries = tries + 1
  moon = moon or find()
  if moon or tries >= 4 then
    searched = true
    ns.Debug(moon and "minimap moon found" or "minimap moon not found")
    M.Apply()
    -- Other minimap addons set up during login: check once more when they are done
    C_Timer.After(3, function() ns.Safe(M.Check, "moon check") end)
  else
    C_Timer.After(2 * tries, function() ns.Safe(look, "moon") end)
  end
end
ns.Listen("ENABLE", look)
ns.On("PLAYER_ENTERING_WORLD", function()
  C_Timer.After(1, function() ns.Safe(M.Check, "moon check") end)
end)
