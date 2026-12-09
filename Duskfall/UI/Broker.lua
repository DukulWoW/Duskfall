-- Duskfall UI/Broker.lua (B-05): the LibDataBroker object (a data source: broker bars show its
-- text, LibDBIcon only the icon), the minimap button (LibDBIcon) and the addon compartment.
-- Clicks, the same everywhere (as planned for the moon icon, C-06):
--   left: the window on Places   shift-left: the mini panel for where you stand (1.3.0)
--   right: Duskfall on / off     shift-right: Settings
-- Broker text (Settings > Display, 1.3.3: tick any): the Look in effect, the values, the Light slider's
-- value for here (1.3.0, Dukul: then the mouse wheel over it moves that slider, 5% a notch), the time of
-- day and weather; none ticked = the icon only.
-- Bars that pass the wheel on call dataobj.OnMouseWheel (XIV_Databar_Continued); for the others the
-- bar's button gets a wheel script while our tooltip shows on it, only when it has none of its own.
-- Public: ns.ActiveLooks(), ns.ChannelSet(k), ns.StateText(icons), ns.LooksText(r, g, b), ns.FillLooksTip(tt), ns.HereParts(), ns.HereText(), ns.TimeText(), ns.ValuesText(), ns.LauncherClick(button),
--         ns.FillTooltip(tooltip), ns.UpdateMinimapButton(), ns.UpdateBroker()
-- Globals for the TOC: Duskfall_OnAddonCompartmentClick / Enter / Leave
local ADDON, ns = ...
local L = ns.L
local UI, C, D = ns.UI, ns.Channels, ns.Detect

local LDB = LibStub and LibStub("LibDataBroker-1.1", true)
local DBIcon = LibStub and LibStub("LibDBIcon-1.0", true)
local NAME = "Duskfall"   --noloc
local TITLE = "|cff9fb4ffDuskfall|r"

-- The Looks that set a channel right now, in channel order, each once, then those that add on top
-- (1.4.0).
function ns.ActiveLooks()
  local out, seen = {}, {}
  local src = D.state.source or {}
  for _, ch in ipairs(C.list) do
    local look = src[ch.key]
    if look and not seen[look] then
      seen[look] = true
      out[#out + 1] = look
    end
  end
  for _, c in ipairs(ns.Resolver.LiveAdds(D.state.cands)) do
    if not seen[c.look] then
      seen[c.look] = true
      out[#out + 1] = c.look
    end
  end
  -- a setting that changes the screen only by ignoring add-ons (1.5.0)
  for _, c in ipairs(ns.Resolver.Skipped(D.state.cands)) do
    if not seen[c.skipped] then
      seen[c.skipped] = true
      out[#out + 1] = c.skipped
    end
  end
  return out
end

-- Does anything set or change channel k right now (a winner, or a Look adding on top)?
function ns.ChannelSet(k)
  if D.state.source and D.state.source[k] then return true end
  for _, c in ipairs(ns.Resolver.LiveAdds(D.state.cands)) do
    if c.look.values[k] ~= nil then return true end
  end
  return false
end

-- "Off", "Previewing", the names of the Looks in effect, or "Baseline".
-- The settings in effect in reading order (1.4.0, Dukul): a part of a zone before the zone, before
-- Everywhere; yours and each preset's stay together, the group with the most specific one first.
-- { { look, cand, group ("" = yours) } }
local function inOrder()
  local cand, out, top = {}, {}, {}
  for _, c in ipairs(D.state.cands or {}) do cand[c.look] = cand[c.look] or c end
  for i, look in ipairs(ns.ActiveLooks()) do
    local c = cand[look]
    local e = { look = look, cand = c, rank = c and tonumber(c.where) or 0, i = i, group = look.preset or "" }
    top[e.group] = math.max(top[e.group] or 0, e.rank)
    out[#out + 1] = e
  end
  table.sort(out, function(a, b)
    if a.group ~= b.group then
      if top[a.group] ~= top[b.group] then return top[a.group] > top[b.group] end
      return a.group < b.group
    end
    if a.rank ~= b.rank then return a.rank > b.rank end
    return a.i < b.i
  end)
  return out
end

-- The same in one line with icons for our own frames (status display, Places box): a preset's icon
-- in place of its name, and icons for the time of day, weather, indoors / outdoors. "" = none.
-- r, g, b: the white icons' tint.
function ns.LooksText(r, g, b)
  local UI, SP = ns.UI, ns.SimplePlaces
  local groups, byId = {}, {}
  for _, e in ipairs(inOrder()) do
    local grp = byId[e.group]
    if not grp then
      grp = { id = e.group, places = {}, icons = "" }
      byId[e.group] = grp
      groups[#groups + 1] = grp
    end
    local place, icons = SP.Parts(e.look, r, g, b)
    if place then grp.places[#grp.places + 1] = place .. (icons ~= "" and (" " .. icons) or "")
    elseif not grp.icons:find(icons, 1, true) then grp.icons = grp.icons .. icons end
  end
  local out = {}
  for _, grp in ipairs(groups) do
    local t = table.concat(grp.places, " + ")
    if grp.icons ~= "" then t = t .. (t ~= "" and " + " or "") .. grp.icons end
    if grp.id ~= "" then t = UI.IconText(grp.id, r, g, b, 14) .. " " .. t end
    out[#out + 1] = t
  end
  return table.concat(out, " + ")
end

-- Tooltip lines: where you are, then each setting in effect in words with what it changes
function ns.FillLooksTip(tt)
  tt:AddLine(ns.HereText(), 1, 1, 1)
  local list = inOrder()
  if #list == 0 then tt:AddLine(L["BR_BASELINE"], 0.8, 0.8, 0.8) return end
  local UI, SP, P, src = ns.UI, ns.SimplePlaces, ns.Presets, D.state.source or {}
  for _, e in ipairs(list) do
    local look, c = e.look, e.cand or {}
    local own = look.preset and P.OwnedBy(look)
    local vals = {}
    for _, ch in ipairs(C.list) do
      local k = ch.key
      local x = look.values and tonumber(look.values[k])
      local y = c.blendTo and c.blendTo.values and tonumber(c.blendTo.values[k])
      if own and own.values[k] ~= nil then x = nil end   -- your own of the same shape replaces it
      if (x or y) and (c.stack or src[k] == look) then
        if c.blendTo then x = (x or 0) + ((y or 0) - (x or 0)) * (c.share or 0)
        elseif c.stack then x = x * (c.share or 1) end
        if look.preset then x = P.Adjust(k, x) end
        local n = tonumber(C.Format(k, x)) or 0
        if look.absolute then vals[#vals + 1] = UI.ShortIcon(k) .. " " .. C.Format(k, x)
        elseif n ~= 0 then vals[#vals + 1] = UI.ShortIcon(k) .. " " .. (n > 0 and "+" or "") .. C.Format(k, n) end
      end
    end
    tt:AddDoubleLine(SP.FullName(look), table.concat(vals, "  "), 1, 0.82, 0, 1, 1, 1)
  end
end

-- icons = true: ns.LooksText's form (our own frames)
function ns.StateText(icons)
  if D.state.comparing == "peek" then return L["BR_PEEK"] end
  if not ns.cfg or not ns.cfg.enabled then return L["WIN_OFF"] end
  if D.state.comparing then return L["BR_BEFORE"] end
  if D.state.preview then return L["BR_PREVIEWING"] end
  if icons then
    local t = ns.LooksText(1, 0.82, 0)
    return t ~= "" and t or L["BR_BASELINE"]
  end
  local names, last = {}, ""
  for _, e in ipairs(inOrder()) do
    -- "Recommended: Fargodeep Mine + Elwynn Forest": the preset is named once
    names[#names + 1] = (e.group ~= "" and e.group == last and e.look.label) or e.look.name or "?"
    last = e.group
  end
  if #names == 0 then return L["BR_BASELINE"] end
  return table.concat(names, " + ")
end

-- The broker's parts, in the order they show (1.3.3; Settings > Display ticks them)
-- "G +0.10  B +2": what is on screen less your own values (the baseline); "no change" when equal
-- icons (1.4.0): the values' icons instead of G B C Bl (our own frames; broker bars keep the letters)
local function shortName(ch, dim, icons)
  if icons then return dim and ns.UI.ShortIcon(ch.key, 0.63, 0.63, 0.63) or ns.UI.ShortIcon(ch.key) end
  return dim and ("|cffa0a0a0" .. ch.short .. "|r") or ch.short
end

function ns.ChangeText(dim, icons)
  local cur, base = C.ReadAll() or {}, ns.db and ns.db.baseline or {}
  local out = {}
  for _, ch in ipairs(C.list) do
    local v, b = cur[ch.key], base[ch.key]
    if v and b then
      local d = tonumber(C.Format(ch.key, v - b)) or 0
      if d ~= 0 then
        out[#out + 1] = shortName(ch, dim, icons) .. " " .. (d > 0 and "+" or "") .. C.Format(ch.key, d)
      end
    end
  end
  if #out == 0 then return L["BR_NO_CHANGE"] end
  return table.concat(out, "  ")
end

-- "Day > Night 40%" while dusk or dawn blends (Core/Resolver.lua gap candidates), else nil
function ns.BlendText()
  local env = D.state.env
  if not env then return nil end
  for _, c in ipairs(D.state.cands or {}) do
    if c.blendTo and c.share then
      local from, to = "PERIOD_DAY", "PERIOD_NIGHT"
      if env.period == "dawn" then from, to = "PERIOD_NIGHT", "PERIOD_DAY" end
      return L["BR_BLEND"]:format(L[from], L[to], math.floor(c.share * 100 + 0.5))
    end
  end
  return nil
end

-- "Dusk in 12 min": the next part of the day and the time left (Settings > Time of day's clock)
function ns.NextText()
  local b = (ns.cfg and ns.cfg.buckets) or ns.DEFAULTS.buckets
  local h, m = ns.Situations.Clock()
  local now = h + m / 60
  local best, name
  for _, p in ipairs({ "dawn", "day", "dusk", "night" }) do
    local left = (b[p] - now) % 24
    if left > 0 and (not best or left < best) then best, name = left, p end
  end
  if not best then return "?" end
  local mins = math.floor(best * 60 + 0.5)
  local t
  if mins >= 60 then t = L["BR_HMIN"]:format(math.floor(mins / 60), mins % 60)
  else t = L["BR_MIN"]:format(mins) end
  return L["BR_NEXT"]:format(L["PERIOD_" .. name:upper()], t)
end

-- "Day" or "Day, Rain": the time of day and any weather where you stand (1.3.3)
local WX = { rain = "WX_RAIN", snow = "WX_SNOW", sand = "WX_SAND", other = "WX_OTHER" }
function ns.TimeText()
  local env = D.state.env
  if not env or not env.period then return "?" end
  local t = L["PERIOD_" .. env.period:upper()]
  if env.weather and WX[env.weather] then t = t .. ", " .. L[WX[env.weather]] end
  return t
end

-- Where you are, the part first (1.4.0, Dukul): "Fargodeep Mine", "Elwynn Forest"; the second is nil
-- when there is no part or in an instance
function ns.HereParts()
  local env = D.state.env
  if not env then return "?" end
  if env.instance then return env.instanceName or "?" end
  if env.sub then return env.sub, env.zoneName end
  return env.zoneName or "?"
end

-- The zone's name in the colour the game gives it by who holds it (Dukul, 1.4.1; the game's own
-- colours): sanctuary blue, friendly green, hostile red, contested orange. nil when the game says
-- nothing (some places, every dungeon), then the text keeps its own colour.
local PVP_COLOR = { sanctuary = "69ccf0", friendly = "19ff19", hostile = "ff1919", arena = "ff1919",   --noloc
                    combat = "ff1919", contested = "ffb200" }   --noloc
function ns.ZoneColor()
  local env = D.state.env
  if not env or env.instance then return nil end
  -- Forever has only C_PvP.GetZonePVPInfo (API dump; the old global is not there)
  local get = (C_PvP and C_PvP.GetZonePVPInfo) or GetZonePVPInfo
  return get and PVP_COLOR[get() or ""] or nil
end
-- name, coloured by ns.ZoneColor; else in base ("c0c0c0") or as it is
function ns.ColorZone(name, base)
  local c = ns.ZoneColor() or base
  return c and ("|cff" .. c .. name .. "|r") or name
end

-- In one line: "Fargodeep Mine, Elwynn Forest". base (hex, 1.4.1): the text coloured, the zone's
-- name by who holds it (ns.ZoneColor)
function ns.HereText(base)
  local main, zone = ns.HereParts()
  if base then
    if zone then return "|cff" .. base .. main .. ", |r" .. ns.ColorZone(zone, base) end
    return ns.ColorZone(main, base)   -- no part: main is the zone (or the instance, never coloured)
  end
  return zone and (main .. ", " .. zone) or main
end

-- "G 1.40  B 48  C 65  Bl 1.00" from the values on screen.
-- dim = true (the broker, 1.3.3): the letters a little grey, so the numbers stand out
function ns.ValuesText(dim, icons)
  local cur = C.ReadAll() or {}
  local out = {}
  for _, ch in ipairs(C.list) do
    local v = cur[ch.key]
    out[#out + 1] = shortName(ch, dim, icons) .. " " .. (v and C.Format(ch.key, v) or "-")
  end
  return table.concat(out, "  ")
end

function ns.LauncherClick(button)
  if not ns.db or not D.state.started then return end
  if button == "RightButton" then
    if IsShiftKeyDown() then
      if ns.OpenWindow then ns.OpenWindow("settings", true) end
    else
      Duskfall_ToggleEnabled()
    end
  elseif IsShiftKeyDown() then
    if ns.OpenMiniHere then ns.OpenMiniHere() end
  else
    if ns.OpenWindow then ns.OpenWindow() end   -- the last main tab (Dukul, 1.4.0)
  end
end

function ns.FillTooltip(tt)
  tt:AddLine(TITLE)
  if not ns.db or not D.state.started then
    tt:AddLine(L["BR_STARTING"], 0.7, 0.7, 0.7)
    return
  end
  local onoff = "|cff40ff40" .. L["BR_ON"] .. "|r"
  if not ns.cfg.enabled then onoff = "|cffff4040" .. L["WIN_OFF"] .. "|r" end
  tt:AddDoubleLine("Duskfall", onoff,   --noloc
    0.8, 0.8, 0.8)
  tt:AddDoubleLine(L["STYLE_DEFAULT"], ns.Resolver.ActiveStyle().name or "?", 0.8, 0.8, 0.8, 1, 1, 1)
  tt:AddDoubleLine(L["PL_HERE"], ns.HereText(), 0.8, 0.8, 0.8, 1, 1, 1)
  if ns.cfg.enabled then
    tt:AddDoubleLine(L["BR_LOOK"], ns.StateText(), 0.8, 0.8, 0.8, 1, 0.82, 0)
  end
  tt:AddLine(ns.ValuesText(nil, true), 1, 1, 1)   -- our tooltip: icons
  tt:AddLine(" ")
  tt:AddLine(L["BR_LEFT"], 1, 1, 1)
  tt:AddLine(L["BR_SHIFT_LEFT"], 1, 1, 1)
  tt:AddLine(L["BR_RIGHT"], 1, 1, 1)
  tt:AddLine(L["BR_SHIFT_RIGHT"], 1, 1, 1)
end

-- Light from the broker ------------------------------------------------------------------------
local WHEEL_STEP = 0.05
local BROKER_PARTS = { "style", "look", "values", "change", "light", "time", "blend", "next" }
local function part(k) return ns.cfg and type(ns.cfg.brokerParts) == "table" and ns.cfg.brokerParts[k] == true end
local function lightMode() return part("light") end
local function lightReady()
  return lightMode() and ns.cfg.enabled and D.state.started and D.state.comparing ~= "before"
    and ns.StatusDisplay and ns.StatusDisplay.LightSet ~= nil
end

local function wheel(_, delta)
  if not lightReady() or not delta or delta == 0 then return end
  local SD = ns.StatusDisplay
  local x = SD.LightGet() + (delta > 0 and WHEEL_STEP or -WHEEL_STEP)
  x = math.floor(x / WHEEL_STEP + 0.5) * WHEEL_STEP
  x = math.max(-1, math.min(1, x))
  SD.LightSet(x)
  ns.UpdateBroker()
end

-- Bars that don't pass the wheel on: the button our tooltip is on gets a wheel script of its own
-- (only if it has none), which works only while our tooltip shows there (a bar may reuse the button).
local tipOwner
local hookedTips = {}
local function hookOwner(tt)
  if not lightMode() or not tt or not tt.GetOwner then return end
  local owner = tt:GetOwner()
  tipOwner = owner
  if not hookedTips[tt] then
    hookedTips[tt] = true
    tt:HookScript("OnHide", function() tipOwner = nil end)
  end
  if not owner or owner.duskfallWheel or not owner.EnableMouseWheel or not owner.GetScript then return end
  if owner.IsForbidden and owner:IsForbidden() then return end
  if owner.IsProtected and owner:IsProtected() then return end
  if DBIcon and owner == DBIcon:GetMinimapButton(NAME) then return end   -- the minimap's own wheel
  if owner:GetScript("OnMouseWheel") then return end
  owner.duskfallWheel = true
  pcall(owner.EnableMouseWheel, owner, true)
  pcall(owner.SetScript, owner, "OnMouseWheel", function(self, delta)
    if tipOwner == self then ns.Safe(wheel, "broker wheel", self, delta) end
  end)
end

local obj
if LDB then
  obj = LDB:NewDataObject(NAME, {
    type = "data source",   --noloc
    tocname = ADDON,   -- 1.3.3: bars that group by addon (XIV Databar) put it under Duskfall, not "Other"
    icon = UI.ART .. "icon",
    label = NAME,
    text = "",
    OnClick = function(_, button) ns.Safe(ns.LauncherClick, "broker click", button) end,
    OnTooltipShow = function(tt)
      ns.Safe(ns.FillTooltip, "broker tooltip", tt)
      if lightReady() then tt:AddLine(L["BR_WHEEL"], 1, 1, 1) end
      tt:AddLine(L["BR_DRAG"], 0.6, 0.6, 0.6)
      ns.Safe(hookOwner, "broker wheel hook", tt)
    end,
    OnMouseWheel = function(frame, delta) ns.Safe(wheel, "broker wheel", frame, delta) end,
  })
end

function ns.UpdateBroker()
  if not obj or not ns.cfg then return end
  -- The parts ticked in Settings > Display, in this order (1.3.3); none = the icon only
  -- Several parts: a middle dot between them (BR_SEP, per language), Light named, the values' letters
  -- grey (Dukul, 1.3.3: "more legible"); one part alone reads as before
  local n = 0
  for _, k in ipairs(BROKER_PARTS) do if part(k) then n = n + 1 end end
  local many = n > 1
  local out = {}
  if part("style") then
    local st = ns.Resolver.ActiveStyle()
    out[#out + 1] = st and st.name or "?"
  end
  if part("look") then out[#out + 1] = ns.StateText() end
  if part("values") then out[#out + 1] = ns.ValuesText(many) end
  if part("change") then out[#out + 1] = ns.ChangeText(many) end
  if part("light") then
    if not ns.cfg.enabled then
      if not part("look") then out[#out + 1] = L["WIN_OFF"] end
    elseif ns.StatusDisplay and ns.StatusDisplay.LightGet then
      local t = ns.StatusDisplay.LightText(ns.StatusDisplay.LightGet())
      out[#out + 1] = many and (L["DS_BR_S_LIGHT"] .. " " .. t) or t
    end
  end
  if part("time") then out[#out + 1] = ns.TimeText() end
  if part("blend") then
    local t = ns.BlendText()
    if t then out[#out + 1] = t end   -- only while a blend runs (dusk, dawn)
  end
  if part("next") then out[#out + 1] = ns.NextText() end
  obj.text = table.concat(out, L["BR_SEP"])
end

-- settings.minimapButton: "auto" (only when the minimap moon can't be used, see UI/Moon.lua),
-- "always" or "never". Until the moon search is done, auto keeps the button hidden.
function ns.UpdateMinimapButton()
  local m = ns.cfg.minimapButton or "auto"
  local show = m == "always" or (m == "auto" and ns.Moon and not ns.Moon.Usable() and ns.Moon.Searched())
  ns.cfg.minimap.hide = not show
  if not DBIcon then return end
  if show then DBIcon:Show(NAME) else DBIcon:Hide(NAME) end
end

ns.Listen("READY", function()
  local m = ns.cfg.minimapButton or "auto"
  ns.cfg.minimap.hide = m ~= "always"
  if DBIcon and obj then
    DBIcon:Register(NAME, obj, ns.cfg.minimap)
    -- The same glow ring as the moon badge, behind the button's icon
    local btn = DBIcon:GetMinimapButton(NAME)
    if btn and ns.Moon and ns.Moon.AddRing then ns.Moon.AddRing(btn, btn.icon or btn, 40) end
    -- Its icon grey while Duskfall is off (Dukul)
    if btn and btn.icon then
      local function dim() btn.icon:SetDesaturated(not ns.cfg.enabled) end
      dim()
      ns.Listen("ONOFF", function() ns.Safe(dim, "minimap button") end)
    end
  end
end)
ns.Listen("EVALUATED", function() ns.UpdateBroker() end)
ns.Listen("ONOFF", function() ns.UpdateBroker() end)

-- Values move during a transition: keep "values" broker text current (only in that mode).
C_Timer.NewTicker(0.5, function()
  if (part("values") or part("change")) and ns.Transition.IsRunning() then
    ns.UpdateBroker()
  end
end)
-- The countdown and a blend move with the clock even when nothing else changes (1.3.3)
C_Timer.NewTicker(10, function()
  if part("next") or part("blend") then ns.UpdateBroker() end
end)

-- Addon compartment (TOC: AddonCompartmentFunc / FuncOnEnter / FuncOnLeave) -------------------
function Duskfall_OnAddonCompartmentClick(_, button)
  ns.Safe(ns.LauncherClick, "compartment", button)
end

function Duskfall_OnAddonCompartmentEnter(_, frame)
  GameTooltip:SetOwner(frame, "ANCHOR_LEFT")
  ns.Safe(ns.FillTooltip, "compartment tooltip", GameTooltip)
  GameTooltip:Show()
end

function Duskfall_OnAddonCompartmentLeave()
  GameTooltip:Hide()
end
