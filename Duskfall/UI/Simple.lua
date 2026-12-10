-- Duskfall UI/Simple.lua: the Places tab in simple mode, the default (Dukul, 2026-11-26: "What would
-- Apple do?"). One question: how should it look here? Advanced mode (the switch left of the
-- window's close button) shows the full place list and the Look editor instead.
--   left:  where you are and what is in effect; Place / Time / Inside pickers choose which setting
--          the sliders show; four light sliders (0 = no change); Reset.
--   right: Your places: every Look of the active Style in plain words. Click a simple one to
--          adjust it on the left; an Advanced one opens in Advanced mode.
-- A setting is an ordinary Look: Global, offsets, Where = one place or none (everywhere), When =
-- at most one part of the day and indoors or outdoors. Moving a slider off 0 makes the Look; a
-- Look with no values left is removed. Edits show at once where the Look is in effect, otherwise
-- as a 10 second preview.
-- Public: ns.SimplePlaces.Create(parent, hooks) -> frame; hooks = { openAdvanced = fn(look) }
local ADDON, ns = ...
local UI, C, S, D, R = ns.UI, ns.Channels, ns.Situations, ns.Detect, ns.Resolver
local L = ns.L
local SP = {}
ns.SimplePlaces = SP

local LEFT_W = 440
local LIST_ROW_H = 40
local ROW_GAP = 40       -- Place / Time / Inside rows
local SLIDER_GAP = 44    -- the sliders (the mini panel keeps 36)
local VALUE_COL = 54     -- the sliders' value column, measured when the page is built (1.3.2)
local PREVIEW_SECONDS = 10
local EVERYWHERE = "*"
local GREY = "|cff9d9d9d"
local ORANGE = "|cffff9f40"
local GREEN = "|cff40ff40"
local PRESET_C = "|cff8fb0ff"   -- values that come from a preset (step D)
local HELD_C = "|cffa6e6a6"     -- values that come from a wider setting of yours (1.4.0)

local SLIDERS = {
  { key = "gamma", min = -1, max = 1, step = 0.05,
    tip = L["SP_TIP_GAMMA"] },
  { key = "brightness", min = -50, max = 50, step = 1,
    tip = L["SP_TIP_BRIGHTNESS"] },
  { key = "contrast", min = -50, max = 50, step = 1,
    tip = L["SP_TIP_CONTRAST"] },
  { key = "bloom", min = -1, max = 1, step = 0.05,
    tip = L["SP_TIP_BLOOM"] },
}

local PERIODS = { "dawn", "day", "dusk", "night" }
local PLACE_KIND = { sub = L["SP_KIND_SUB"], zone = L["KIND_ZONE"], instance = L["KIND_INSTANCE"], itype = L["SP_KIND_ITYPE"] }
local PERIOD_NAME = { dawn = L["PERIOD_DAWN"], day = L["PERIOD_DAY"], dusk = L["PERIOD_DUSK"], night = L["PERIOD_NIGHT"] }
local ITYPE_NAME = { party = L["ITYPE_PARTY"], raid = L["ITYPE_RAID"], pvp = L["ITYPE_PVP"], arena = L["ITYPE_ARENA"],
                     scenario = L["ITYPE_SCENARIO"] }
-- Offered in search; arenas and scenarios only keep their names for old settings (none on Forever, 1.4.1)
local ITYPE_OFFER = { "party", "raid", "pvp" }

-- What a Look is in simple terms -------------------------------------------------------------------
-- { key = place key or nil (everywhere), time = period or nil, io = "indoors" / "outdoors" / "underwater" / nil },
-- or nil when it needs Advanced mode.
-- Before / after (Dukul, 2026-11-27): hold to see your own settings, let go for this place again.
-- icon = true: a narrow button with the before / after symbol (Assets/Buttons/compare), where the
-- word does not fit (Places' button row; Dukul keeps L["SP_MINI"] as it is).
local function compareButton(parent, w, icon)
  local b = UI.Button(parent, icon and "" or L["BTN_COMPARE"], w or 96)
  if icon then
    local sym = b:CreateTexture(nil, "OVERLAY")
    sym:SetSize(18, 18)
    sym:SetPoint("CENTER")
    sym:SetTexture(UI.ART .. "Buttons\\compare")
    b.sym = sym
  end
  b:SetScript("OnMouseDown", function(_, btn) if btn == "LeftButton" then D.Compare(true) end end)
  b:SetScript("OnMouseUp", function() D.Compare(false) end)
  b:HookScript("OnHide", function() D.Compare(false) end)
  if b.sym then
    b:HookScript("OnMouseDown", function() b.sym:SetPoint("CENTER", 1, -1) end)
    b:HookScript("OnMouseUp", function() b.sym:SetPoint("CENTER", 0, 0) end)
  end
  UI.Tooltip(b, L["BTN_COMPARE"], L["SP_COMPARE_TIP"])
  return b
end

-- Weather in simple mode (1.3.2, Dukul): rain, snow, sandstorm or clear; bad weather in general and
-- "other" stay Advanced. sel.weather <-> the When string.
local WEATHER_WHEN = { rain = "weather:rain", snow = "weather:snow", sand = "weather:sand", clear = "!weather" }
local WEATHER_OF_WHEN = {}
for k, v in pairs(WEATHER_WHEN) do WEATHER_OF_WHEN[v] = k end
local SIMPLE_WEATHERS = { "rain", "snow", "sand", "clear" }

local function shapeOf(look)
  if look.on == false or look.absolute then return nil end
  if not UI.ScopeIsGlobal(look.scope) then return nil end
  local where = look.where or {}
  if #where > 1 then return nil end
  local key = where[1]
  if key and key:find("^[~!]") then return nil end
  local time, io, weather
  for _, s in ipairs(look.when or {}) do
    local t = s:match("^time:(%a+)$")
    local wx = WEATHER_OF_WHEN[s]
    if t and PERIOD_NAME[t] and not time then time = t
    elseif (s == "indoors" or s == "outdoors" or s == "underwater") and not io then io = s
    elseif wx and not weather then weather = wx
    else return nil end
  end
  return { key = key, time = time, io = io, weather = weather }
end

local function sameShape(a, b) return a.key == b.key and a.time == b.time and a.io == b.io and a.weather == b.weather end

local function findLook(sh)
  for _, look in ipairs(R.ActiveStyle().looks) do
    local s = shapeOf(look)
    if s and sameShape(s, sh) then return look end
  end
  return nil
end

-- The preset setting with this shape (C-09 step D), from the presets that are on, or nil. The sliders
-- show its values (blue) where the player has none of their own.
local function presetLook(sh)
  local P = ns.Presets
  if not P then return nil end
  for _, look in ipairs(P.Looks()) do
    local s = shapeOf(look)
    if s and sameShape(s, sh) then return look end
  end
  return nil
end
local function presetName(look) return look and ns.PRESETS[look.preset] and L[ns.PRESETS[look.preset].nameKey] or "?" end

-- For the status display's Light slider (UI/StatusDisplay.lua): the same settings simple mode makes
SP.FindLook = findLook

local function kindOf(key) return key and ns.PlaceUI.kindOf(key) end
local function noIndoors(key) local k = kindOf(key) return k == "instance" or k == "itype" end

-- Another zone has a part with the same name (then the list adds the zone; Dukul: the names were cut off)
local function sharedName(key)
  local zone, name = key:match("^sub:([^:]+):(.+)$")
  if not name then return false end
  for k in pairs(ns.db.places or {}) do
    local z, n = k:match("^sub:([^:]+):(.+)$")
    if n == name and z ~= zone then return true end
  end
  return false
end

-- "Canals" or, when two zones have a part called that, "Canals, Undercity" (lists; long).
-- force: always add the zone (the Place picker, when a part has the zone's own name).
local function placeLabel(key, long, force)
  if not key then return L["EVERYWHERE"] end
  local P = ns.PlaceUI
  if long and P.kindOf(key) == "sub" and (force or sharedName(key)) then
    return P.placeName(key) .. ", " .. P.zoneName(P.zoneKeyOf(key))
  end
  return P.placeName(key)
end

local function describe(sh, long)
  local s = placeLabel(sh.key, long)
  if sh.io then s = L["SP_IO_" .. sh.io:upper()]:format(s) end
  if sh.time then s = L["SP_AT_" .. sh.time:upper()]:format(s) end
  if sh.weather then s = L["SP_WX_" .. sh.weather:upper()]:format(s) end
  return s
end

SP.Describe = describe   -- UI/KeepHere.lua names the place it keeps a change for

local function lookLabel(look)
  local sh = shapeOf(look)
  if sh then return describe(sh, true) end
  return look.name or "?"
end

function SP.IsSimple(look) return shapeOf(look) ~= nil end   -- its label says its conditions too
SP.LookLabel = lookLabel   -- the Characters page names a Look as the places list does

-- A name the player typed (Advanced editor): kept as it is, never turned into icons
local function typedName(look, sh)
  if look.preset or not look.name then return nil end
  if look.name == describe(sh) or look.name == describe(sh, true) then return nil end
  return look.name
end

-- In words: "Recommended: Duskwood", a typed name, or what describes it
function SP.FullName(look)
  local sh = not look.preset and shapeOf(look)
  return sh and (typedName(look, sh) or describe(sh, true)) or look.name or "?"
end

-- For one line with icons (1.4.0, Dukul: less text, easier to translate): the place (nil = everywhere
-- and the icons say it all), then icons for indoors / outdoors, time of day and weather. r, g, b tint
-- the white ones (Assets/Icons/inside-icon, outside, underwater); time and weather have their own colours.
function SP.Parts(look, r, g, b)
  local sh = shapeOf(look)
  if not sh then return look.label or look.name or "?", "" end
  local typed = typedName(look, sh)
  if typed then return typed, "" end
  local icons = {}
  if sh.io == "indoors" then icons[#icons + 1] = UI.IconText("inside-icon", r, g, b, 14)
  elseif sh.io == "outdoors" then icons[#icons + 1] = UI.IconText("outside", r, g, b, 14)
  elseif sh.io == "underwater" then icons[#icons + 1] = UI.IconText("underwater", r, g, b, 14) end
  if sh.time then icons[#icons + 1] = "|T" .. UI.ART .. "Day\\ui-" .. sh.time .. "-small:14|t" end   --noloc
  if sh.weather then icons[#icons + 1] = "|T" .. UI.ART .. "Weather\\ui-" .. sh.weather .. ":14|t" end   --noloc
  local place = sh.key and placeLabel(sh.key, true) or (#icons == 0 and L["EVERYWHERE"]) or nil
  return place, table.concat(icons, " ")
end

local function valuesLine(look)
  local out = {}
  for _, ch in ipairs(C.list) do
    local v = look.values and tonumber(look.values[ch.key])
    if v ~= nil then
      local s = C.Format(ch.key, v)
      if not look.absolute and v > 0 then s = "+" .. s end
      out[#out + 1] = UI.ShortIcon(ch.key) .. " " .. s   -- the value's icon (1.4.0; was its name)
    end
  end
  if #out == 0 then return L["SP_NOTHING_SET"] end
  return table.concat(out, ", ")
end

local function whyAdvanced(look)
  if look.on == false then return L["SP_WHY_OFF"] end
  if look.absolute then return L["SP_WHY_ABSOLUTE"] end
  if not UI.ScopeIsGlobal(look.scope) then return L["SP_WHY_CHARS"] end
  if #(look.where or {}) > 1 then return L["SP_WHY_PLACES"] end
  return L["SP_WHY_WHEN"]
end

local function whenOf(sh)
  local when = {}
  if sh.time then when[#when + 1] = "time:" .. sh.time end
  if sh.io then when[#when + 1] = sh.io end
  if sh.weather then when[#when + 1] = WEATHER_WHEN[sh.weather] end
  return when
end

local function newLook(sh)
  local look = { id = ns.NewID("l"), name = describe(sh), on = true, scope = { global = true }, absolute = false,
                 where = sh.key and { sh.key } or {}, when = whenOf(sh), values = {} }
  -- Everywhere with a weather or time of day adds on top (1.4.0), as the Everywhere buttons make it
  if not sh.key and (sh.weather or sh.time) then look.stack = true end
  table.insert(R.ActiveStyle().looks, look)
  return look
end

local function removeLook(look)
  local looks = R.ActiveStyle().looks
  for i, l in ipairs(looks) do
    if l == look then table.remove(looks, i) return end
  end
end
-- After its last value went to 0: remove the setting, unless it ignores add-ons (1.5.0), which still
-- changes the screen on its own. True when removed.
local function dropIfEmpty(look)
  if next(look.values or {}) ~= nil then return false end
  local ig = look.ignore
  if type(ig) == "table" and (ig.time or ig.weather) then return false end
  removeLook(look)
  return true
end
SP.NewLook, SP.RemoveLook, SP.DropIfEmpty = newLook, removeLook, dropIfEmpty

-- Shift-left-click on a launcher (UI/Broker.lua): the mini panel for where you stand. Builds the
-- window's Places tab first if needed (the panel lives there), without showing the window.
function ns.OpenMiniHere()
  if not ns.Window.Prepare("places") then ns.Print(L["SL_NOT_READY"]) return end
  if SP.OpenMiniHere then SP.OpenMiniHere() end
end

-- Its key binding (1.4.0): open it for here, or close it when it is open
function ns.ToggleMiniHere()
  if SP.MiniShown and SP.MiniShown() then SP.CloseMini() return end
  ns.OpenMiniHere()
end

-- Does the Look set every one of its values where the player is now?
local function wins(look, env)
  if S.LookWhere(look, env) == nil or S.LookWhen(look, env) == nil then return false, false end
  local _, source, _, cands = R.Resolve(env)
  if look.stack then
    -- adds on top (1.4.0): never outranked, but a setting that ignores add-ons (1.5.0) can skip it
    for _, c in ipairs(cands) do
      if c.look == look and c.skipped then return false, true end
    end
    return true, true
  end
  for k in pairs(look.values or {}) do
    if source[k] ~= look then return false, true end
  end
  return true, true
end

-- The setting to show when the page opens: the one in effect here (when simple), else the zone.
local function defaultShape(env)
  local count, best, n = {}, nil, 0
  for _, ch in ipairs(C.list) do
    local look = D.state.source and D.state.source[ch.key]
    if look and not look.preset then   -- a preset's setting (1.4.0) is no page of the player's
      count[look] = (count[look] or 0) + 1
      if count[look] > n then best, n = look, count[look] end
    end
  end
  local sh = best and shapeOf(best)
  local now = ns.cfg.openNow ~= false
  -- Open on what's true now (1.4.0, Siveon's idea; Dukul): an Everywhere setting in effect gives way
  -- to the place, so a change counts for here and now, not for the whole world at this time of day
  if sh and not (now and not sh.key) then
    -- keeps sh
  elseif env.instance then sh = { key = "instance:" .. env.instance }
  else sh = { key = S.PlaceKey("zone", env) } end
  if not now then return sh end
  -- Rows left on Any get what is true now: the time of day; indoors / outdoors (never Underwater, a
  -- swim is short); the weather only when it changes the light (rain, snow, sand: never Clear)
  if not sh.time then sh.time = env.period end
  if not sh.io and not noIndoors(sh.key) then sh.io = env.indoors and "indoors" or "outdoors" end
  if not sh.weather and WEATHER_WHEN[env.weather or ""] and env.weather ~= "clear" then sh.weather = env.weather end
  return sh
end

local function placeID(env)
  return tostring(env.instance) .. "|" .. tostring(env.zone) .. "|" .. tostring(env.sub)
end

-- The page -----------------------------------------------------------------------------------------
function SP.Create(parent, hooks)
  hooks = hooks or {}
  local f = CreateFrame("Frame", nil, parent)
  f:SetAllPoints()
  f:Hide()

  local sel = {}             -- the setting the sliders show
  local picked = false       -- sel was clicked in Your places, so it stays when you walk somewhere
                             -- else; a pick in the Place / Time / Inside rows follows you (Dukul)
  local lastPlace
  local previewEnd
  local refresh
  local refreshRows   -- the four rows only (their dots), safe while a slider is dragged

  local function current() return findLook(sel) end

  -- The values you get without this setting's own (1.4.0): where the choice is true here and now, what
  -- the screen shows from your wider settings and the presets, so the sliders start from it and the
  -- first nudge does not jump (Dukul: Simple opens on the time of day, which often has no setting
  -- yet). Only from settings this one would win over; never for one that adds on top (it starts at
  -- 0). Elsewhere, the preset setting of the same shape, as before. { [k] = { v, look } }, worked out
  -- once a frame per choice.
  local heldVer, heldMemo, heldKey, heldAt = 0, nil, nil, nil
  local function held()
    if heldMemo and heldKey == sel and heldAt == GetTime() and heldMemo.ver == heldVer then return heldMemo end
    local out = { ver = heldVer }
    heldMemo, heldKey, heldAt = out, sel, GetTime()
    local env = D.state.env or S.Snapshot()
    local fake = { where = sel.key and { sel.key } or {}, when = whenOf(sel) }
    local w = S.LookWhere(fake, env)
    local n = w and S.LookWhen(fake, env)
    if not (sel.key or not (sel.time or sel.weather)) then w = nil end   -- adds on top
    if w and n then
      local mine = current()
      if mine then mine.on = false end
      local ok, target, source, _, cands = pcall(R.Resolve, env)
      if mine then mine.on = true end
      if not ok then return out end
      local base = ns.db.baseline or {}
      local me = { where = w, when = n, char = 0, index = math.huge }
      for _, ch in ipairs(C.list) do
        local k, src = ch.key, source[ch.key]
        if src and not src.absolute then
          local c
          for _, x in ipairs(cands) do if x.look == src and not x.stack then c = x break end end
          -- Only from settings at most as wide as this one: yours when this one would outrank it, a
          -- preset also at the same rank (yours always beat presets). Everywhere never starts from a
          -- zone's preset: it counts in every zone.
          local under = c and (c.where < me.where or (c.where == me.where
            and (c.when < me.when or (c.preset and c.when == me.when))))
          if under then
            local v = (target[k] or 0) - (base[k] or 0) - R.Adds(cands, k)
            out[k] = { tonumber(C.Format(k, v)) or 0, src }
          end
        end
      end
      return out
    end
    local pl = presetLook(sel)
    for k, x in pairs(pl and pl.values or {}) do
      local v = tonumber(x)
      if v then out[k] = { tonumber(C.Format(k, ns.Presets.Adjust(k, v))) or 0, pl } end
    end
    return out
  end
  -- The first preset / own setting the held values come from (hints, Reset's tooltip)
  local function heldFrom(isPreset)
    for _, ch in ipairs(C.list) do
      local h = held()[ch.key]
      if h and (h[2].preset and true or false) == isPreset then return h[2] end
    end
  end

  -- "Has a setting here" (1.3.3, Dukul): would this choice, with the other rows as they are picked,
  -- show a saved setting? The rows' dots say so (UI.Segmented o.saved).
  local function hasSetting(sh)
    if noIndoors(sh.key) and sh.io ~= "underwater" then sh.io = nil end
    local look = findLook(sh)
    return look ~= nil and type(look.values) == "table" and next(look.values) ~= nil
  end
  local function savedWith(field, v)
    local sh = { key = sel.key, time = sel.time, io = sel.io, weather = sel.weather }
    if v == "any" then v = nil end
    sh[field] = v
    return hasSetting(sh)
  end
  f.CurrentLook = current   -- UI/Places.lua: Advanced opens the setting being adjusted

  -- Showing edits ------------------------------------------------------------------------------
  local function evaluate()
    D.ClearHolds()
    D.state.target = nil
    D.Evaluate("edit")
  end

  local function stopPreview()
    if not previewEnd then return end
    previewEnd = nil
    if D.state.preview then D.Preview(nil) end
  end

  local pending = false
  local function show()
    if pending then return end
    pending = true
    C_Timer.After(0.04, function()
      pending = false
      local look = current()
      local env = S.Snapshot()
      if look and not wins(look, env) then
        local target, _, _, cands = R.Resolve(env)
        local base = ns.db.baseline or {}
        for k, v in pairs(look.values) do
          -- a skipped add-on (1.5.0) goes on top of what is there; others replace it,
          -- with the add-ons that count here on top, as in the editor's preview
          if look.stack then target[k] = C.Clamp(k, (target[k] or base[k] or 0) + v)
          else
            local add = R.Adds(cands, k)
            if look.absolute then target[k] = C.Clamp(k, v + add)
            else target[k] = C.Clamp(k, (base[k] or 0) + v + add) end
          end
        end
        previewEnd = GetTime() + PREVIEW_SECONDS
        D.Preview(target, PREVIEW_SECONDS)
        C_Timer.After(PREVIEW_SECONDS + 0.1, function() if refresh then refresh() end end)
      else
        -- In effect here (or removed): straight to the screen, no transition
        previewEnd = nil
        D.state.preview = nil
        evaluate()
      end
    end)
  end

  -- Mini panel Reset (Dukul, 1.3.0): what each setting was before the mini panel changed it, one
  -- record per setting touched since the panel opened (the sliders may follow you somewhere else).
  -- nil while the panel is closed.
  local miniBefore
  local onMiniChange   -- set by the mini panel: its Reset button lights up
  local function remember()
    if not miniBefore then return end
    for _, r in ipairs(miniBefore) do
      if sameShape(r.sh, sel) then return end
    end
    local look = current()
    local idx
    if look then
      for i, l in ipairs(R.ActiveStyle().looks) do if l == look then idx = i break end end
    end
    miniBefore[#miniBefore + 1] = { sh = { key = sel.key, time = sel.time, io = sel.io, weather = sel.weather }, look = look, idx = idx,
                                    values = look and UI.DeepCopy(look.values or {}) or nil }
    if onMiniChange then onMiniChange() end
  end

  local function setValue(k, v)
    v = tonumber(C.Format(k, v)) or 0
    remember()
    local look = current()
    local h = held()[k]
    heldVer = heldVer + 1
    if math.abs(v) < 1e-6 and h and math.abs(h[1]) > 1e-6 then
      -- 0 over a preset value is a choice (step D): kept, so the preset does not count for it here;
      -- the same over a wider setting of yours (1.4.0)
      local made = not look
      look = look or newLook(sel)
      look.values = look.values or {}
      look.values[k] = 0
      if made and refreshRows then refreshRows() end
      show()
      return
    end
    if math.abs(v) < 1e-6 then
      if not look then return end
      look.values[k] = nil
      if dropIfEmpty(look) and refreshRows then refreshRows() end
    else
      local made = not look
      look = look or newLook(sel)
      look.values = look.values or {}
      look.values[k] = v
      if made and refreshRows then refreshRows() end
    end
    show()
  end

  -- how: "list" (Your places: stays when you walk on) or "row" (the pickers: follows you)
  local function pick(sh, how)
    if noIndoors(sh.key) and sh.io ~= "underwater" then sh.io = nil end
    sel = sh
    picked = how == "list"
    stopPreview()
    refresh(true)
  end

  -- Left: where you are --------------------------------------------------------------------------
  local left = CreateFrame("Frame", nil, f)
  left:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
  left:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 0, 0)
  left:SetWidth(LEFT_W + 24)

  local card = CreateFrame("Frame", nil, left)
  card:SetPoint("TOPLEFT", left, "TOPLEFT", 12, -10)
  card:SetPoint("TOPRIGHT", left, "TOPRIGHT", -12, -10)
  card:SetHeight(82)
  UI.RoundBox(card, { radius = 10, bottom = { 0, 0, 0, 0.5 }, top = { 0.22, 0.17, 0.1, 0.4 },
    border = { 1, 0.82, 0, 0.12 } })   -- soft: strong gold is for controls (Dukul)
  local placeText = UI.Label(card, "", "GameFontNormalHuge")
  placeText:SetPoint("TOPLEFT", card, "TOPLEFT", 14, -12)
  local zoneText = UI.Label(card, "", "GameFontDisable")   -- the zone, after its part (UI.SetPlaceTitle)
  local subText = UI.Label(card, "", "GameFontHighlight")
  subText:SetPoint("TOPLEFT", placeText, "BOTTOMLEFT", 0, -7)
  subText:SetPoint("RIGHT", card, "RIGHT", -14, 0)
  subText:SetWordWrap(false)
  local nowText = UI.Label(card, "", "GameFontHighlightSmall")
  nowText:SetPoint("TOPLEFT", subText, "BOTTOMLEFT", 0, -7)
  nowText:SetPoint("RIGHT", card, "RIGHT", -14, 0)
  nowText:SetWordWrap(false)
  -- Its icons in words, and what each setting changes (1.4.0)
  local nowHot = CreateFrame("Frame", nil, card)
  nowHot:SetAllPoints(nowText)
  nowHot:EnableMouse(true)
  nowHot:SetScript("OnEnter", function(self)
    if not ns.cfg.enabled then return end
    GameTooltip:SetOwner(self, "ANCHOR_TOPLEFT")
    ns.FillLooksTip(GameTooltip)
    GameTooltip:Show()
  end)
  nowHot:SetScript("OnLeave", function() GameTooltip:Hide() end)

  -- The Advanced badge (Dukul, 1.4.0): shown while a setting in effect here can only be changed in
  -- Advanced mode. Hover lists them and why; a click opens the first in Advanced mode. Art:
  -- Assets/Buttons/badge-advanced (a placeholder, _work/tools/advanced_badge.py; Dukul may replace it).
  local badge = CreateFrame("Button", nil, card)
  badge:SetSize(26, 26)
  badge:SetPoint("TOPRIGHT", card, "TOPRIGHT", -12, -12)
  local bTex = badge:CreateTexture(nil, "ARTWORK")
  bTex:SetAllPoints()
  bTex:SetTexture(UI.ART .. "Buttons\\badge-advanced")
  local bHot = badge:CreateTexture(nil, "HIGHLIGHT")
  bHot:SetAllPoints()
  bHot:SetTexture(UI.ART .. "Buttons\\badge-advanced")
  bHot:SetBlendMode("ADD")
  bHot:SetAlpha(0.5)
  local advLive = {}
  local function advancedLive()
    local out = {}
    for _, look in ipairs(ns.ActiveLooks()) do
      if not look.preset and not shapeOf(look) then out[#out + 1] = look end
    end
    return out
  end
  badge:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine(L["SP_ADV_BADGE"], 1, 1, 1)
    for _, look in ipairs(advLive) do
      GameTooltip:AddLine(lookLabel(look), 0.25, 1, 0.25)
      GameTooltip:AddLine("   " .. whyAdvanced(look), 0.62, 0.71, 1, true)
    end
    GameTooltip:AddLine(L["SP_ADV_BADGE_CLICK"], 0.6, 0.6, 0.6)
    GameTooltip:Show()
  end)
  badge:SetScript("OnLeave", function() GameTooltip:Hide() end)
  badge:SetScript("OnClick", function()
    if advLive[1] and hooks.openAdvanced then ns.Safe(hooks.openAdvanced, "open advanced", advLive[1]) end
  end)
  badge.Refresh = function()
    advLive = (ns.cfg.enabled and advancedLive()) or {}
    badge:SetShown(#advLive > 0)
  end
  badge:Hide()

  -- Strength here (D2, Siveon's idea; Dukul: option A): "Strength  < +10% >" at the right end of
  -- the "In effect" line while a preset is on (the presets' names in the hover). < > (the sliders'
  -- arrows, blue and gold) step 5 %; a click on the number turns it into a small input box (only
  -- while typing: Enter takes it, Esc or clicking away keeps the old value); right-click = 0 %.
  local P = ns.Presets
  local str = CreateFrame("Frame", nil, card)
  str:SetSize(96, 18)
  -- Level with the "In effect" line: hung from the line above it (the "In effect" text ends at
  -- this control, so it can't hang from that line itself); the offset is set in Refresh
  local function placeStr()
    local _, fh = nowText:GetFont()
    str:ClearAllPoints()
    str:SetPoint("TOPRIGHT", subText, "BOTTOMRIGHT", 2, -7 - math.floor(((fh or 10) - 18) / 2 + 0.5))
  end
  placeStr()
  local strUp = UI.StepArrow(str, 1, UI.RING_GOLD)
  strUp:SetPoint("RIGHT", str, "RIGHT", 0, 0)
  local strNum = CreateFrame("Button", nil, str)
  strNum:SetSize(40, 18)
  strNum:SetPoint("RIGHT", strUp, "LEFT", -1, 0)
  strNum:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  local strText = strNum:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  strText:SetAllPoints()
  strText:SetJustifyH("CENTER")
  UI.HoverBox(strNum, { radius = 4 })
  local strDown = UI.StepArrow(str, -1, UI.RING_BLUE)
  strDown:SetPoint("RIGHT", strNum, "LEFT", -1, 0)
  local strIcon = UI.IconLabel(str, "strength", 16, L["PRE_SCALE"])   -- Dukul's icon in place of the word
  strIcon:SetPoint("RIGHT", strDown, "LEFT", -5, 0)
  local strEdit = CreateFrame("EditBox", nil, str, "InputBoxTemplate")
  strEdit:SetSize(42, 18)
  strEdit:SetPoint("CENTER", strNum, "CENTER", 3, 0)
  strEdit:SetAutoFocus(false)
  strEdit:SetMaxLetters(5)
  strEdit:SetJustifyH("CENTER")
  strEdit:Hide()
  local function pctText(s)
    local n = P.Pct(s)
    return (n > 0 and "+" or "") .. n .. "%"
  end
  local function setStrength(s) P.SetScale(nil, s) end
  local function stepBy(d) setStrength((P.Pct(P.Scale()) + d * 100) / 100) end
  strUp:SetScript("OnClick", function() stepBy(0.05) end)
  strDown:SetScript("OnClick", function() stepBy(-0.05) end)
  -- Closing always redraws the number: the refresh skips it while the box is open (Dukul, 1.4.2: typed
  -- 0 + Enter changed the screen but the old 50% stayed)
  local function closeEdit()
    strEdit:ClearFocus()
    strEdit:Hide()
    strText:SetText(pctText(P.Scale()))
    strText:Show()
  end
  strNum:SetScript("OnClick", function(_, button)
    if button == "RightButton" then setStrength(0) return end
    strText:Hide()
    strEdit:SetText(tostring(P.Pct(P.Scale())))
    strEdit:Show()
    strEdit:SetFocus()
    strEdit:HighlightText()
  end)
  strEdit:SetScript("OnEnterPressed", function(self)
    local n = tonumber(((self:GetText() or ""):gsub("[%%%s+]", "")))
    closeEdit()   -- first, so the refresh the new strength fires draws the number
    if n then setStrength(n / 100) end
  end)
  strEdit:SetScript("OnEscapePressed", closeEdit)
  strEdit:SetScript("OnEditFocusLost", closeEdit)
  local strOn = {}
  local strTip = function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine(L["PRE_SCALE"], 1, 1, 1)
    if strOn[1] then GameTooltip:AddLine(L["TAB_PRESETS"] .. ": " .. table.concat(strOn, ", "), 1, 0.82, 0, true) end
    GameTooltip:AddLine(L["PRE_SCALE_TIP"], 0.8, 0.8, 0.8, true)
    GameTooltip:AddLine(L["SP_SCALE_CLICK"], 0.62, 0.71, 1, true)
    GameTooltip:Show()
  end
  strNum:SetScript("OnEnter", strTip)
  strIcon:HookScript("OnEnter", strTip)
  strNum:SetScript("OnLeave", function() GameTooltip:Hide() end)
  str.Refresh = function()
    local on = {}
    for _, id in ipairs(ns.PRESET_ORDER or {}) do
      if P.AllOn() and P.IsOn(id) then on[#on + 1] = L[ns.PRESETS[id].nameKey] end
    end
    strOn = on
    local show = #on > 0 and P.Here() ~= nil and ns.cfg.enabled
    str:SetShown(show)
    placeStr()
    nowText:ClearAllPoints()
    nowText:SetPoint("TOPLEFT", subText, "BOTTOMLEFT", 0, -7)
    nowText:SetPoint("RIGHT", show and str or card, show and "LEFT" or "RIGHT", show and -8 or -14, 0)
    if not show then return end
    if not strEdit:IsShown() then strText:SetText(pctText(P.Scale())) end
    local s = P.Scale()
    if s > 0 then strText:SetTextColor(1, 0.82, 0.3) elseif s < 0 then strText:SetTextColor(0.55, 0.65, 1)
    else strText:SetTextColor(0.85, 0.85, 0.85) end
  end
  str:Hide()

  -- Left: which setting ------------------------------------------------------------------------
  local y = -112
  -- The rows' names are icons since 1.4.0 (Dukul's art): hover shows the name and what it does, a
  -- click opens its Help topic (the "?" icons beside the names went with them)
  local ICON_S = 22
  local labelW = ICON_S + 10
  local SEG_W = LEFT_W - labelW
  local function row(key, title, tip, topic, seg)
    local ic = UI.IconLabel(left, key, ICON_S, title, tip, topic)
    ic:SetPoint("TOPLEFT", left, "TOPLEFT", 12, y - 1)
    seg:SetPoint("TOPLEFT", left, "TOPLEFT", 12 + labelW, y)
    y = y - ROW_GAP
    return ic
  end

  local placeSeg = UI.Segmented(left, SEG_W, {
    items = function()
      local env = D.state.env or S.Snapshot()
      local out = {}
      if env.instance then
        out[#out + 1] = { "instance:" .. env.instance, env.instanceName or L["SP_THIS_INSTANCE"], nil, L["SP_ONLY_INSTANCE"] }
        if ITYPE_NAME[env.itype] then
          out[#out + 1] = { "itype:" .. env.itype, ITYPE_NAME[env.itype], nil, L["SP_EVERY_KIND"] }
        end
      else
        local sk = S.PlaceKey("sub", env)
        if sk then out[#out + 1] = { sk, env.sub, nil, L["SP_ONLY_PART"]:format(env.zoneName or L["SP_THE_ZONE"]) } end
        local zk = S.PlaceKey("zone", env)
        if zk then out[#out + 1] = { zk, env.zoneName or L["SP_THIS_ZONE"], nil, L["SP_WHOLE_ZONE"] } end
      end
      out[#out + 1] = { EVERYWHERE, L["EVERYWHERE"], nil, L["SP_EVERYWHERE_TIP"] }
      -- A setting picked in Your places for somewhere else comes first
      local mine = sel.key or EVERYWHERE
      local found = false
      for _, it in ipairs(out) do if it[1] == mine then found = true end end
      if not found then
        -- Two places can share a name (Ruins of Lordaeron in Undercity and in Tirisfal): add the zone
        local label = placeLabel(sel.key)
        for _, it in ipairs(out) do if it[2] == label then label = placeLabel(sel.key, true, true) end end
        table.insert(out, 1, { mine, label, nil, L["SP_PICKED"] })
      end
      return out
    end,
    get = function() return sel.key or EVERYWHERE end,
    saved = function(v)
      if v == EVERYWHERE then v = nil end
      return savedWith("key", v)
    end,
    set = function(v)
      local key = v
      if key == EVERYWHERE then key = nil end
      -- A place where you are follows you; only the Your places pick (first button) stays put
      pick({ key = key, time = sel.time, io = sel.io, weather = sel.weather }, (picked and key == sel.key) and "list" or "row")
    end })
  row("place", L["SP_PLACE"], L["SP_PLACE_TIP"], "wins", placeSeg)

  -- Time and Weather share a row (1.3.2, Dukul): the times of day as icons only (names in their
  -- tooltips), then "Weather" and its icons. Both 32 x 32 for the 20 px buttons: Assets/Weather/ui-<kind>
  -- and Assets/Day/ui-<period>-small (placeholders until Dukul's art; the big Day medallions stay for
  -- the Time of day page)
  local GAPX = 12
  local wLabel = UI.IconLabel(left, "weather", ICON_S, L["LE_WEATHER"], L["SP_WEATHER_TIP"], "time")
  local wLabelW = ICON_S + 8
  local HALF_W = math.floor((SEG_W - GAPX - wLabelW) / 2)
  local timeSeg = UI.Segmented(left, HALF_W, {
    items = function()
      local out = { { "any", L["SP_ANY_T"], nil, L["SP_ANY_TIME_TIP"] } }
      for _, p in ipairs(PERIODS) do
        out[#out + 1] = { p, PERIOD_NAME[p], UI.ART .. "Day\\ui-" .. p .. "-small", L["SP_TIME_" .. p:upper()], true }
      end
      return out
    end,
    get = function() return sel.time or "any" end,
    now = function() return (D.state.env or S.Snapshot()).period end,
    saved = function(v) return savedWith("time", v) end,
    set = function(v)
      if v == "any" then v = nil end
      pick({ key = sel.key, time = v, io = sel.io, weather = sel.weather }, picked and "list" or "row")
    end })
  local weatherY = y
  row("time", L["SP_TIME"], L["SP_TIME_TIP"], "time", timeSeg)
  local WX_NAME = { rain = L["WX_RAIN"], snow = L["WX_SNOW"], sand = L["WX_SAND"], clear = L["WX_CLEAR"] }
  local weatherSeg = UI.Segmented(left, SEG_W - HALF_W - GAPX - wLabelW, {
    items = function()
      local out = { { "any", L["SP_ANY_W"], nil, L["SP_ANY_WEATHER_TIP"] } }
      for _, w in ipairs(SIMPLE_WEATHERS) do
        out[#out + 1] = { w, WX_NAME[w], UI.ART .. "Weather\\ui-" .. w, L["SP_WX_" .. w:upper() .. "_TIP"], true }
      end
      return out
    end,
    get = function() return sel.weather or "any" end,
    -- Clear is no bad weather; "other" (type 4) has no choice here, so no dot
    now = function() return (D.state.env or S.Snapshot()).weather or "clear" end,
    saved = function(v) return savedWith("weather", v) end,
    set = function(v)
      if v == "any" then v = nil end
      pick({ key = sel.key, time = sel.time, io = sel.io, weather = v }, picked and "list" or "row")
    end })
  wLabel:SetPoint("TOPLEFT", left, "TOPLEFT", 12 + labelW + HALF_W + GAPX, weatherY - 1)
  weatherSeg:SetPoint("TOPLEFT", left, "TOPLEFT", 12 + labelW + HALF_W + GAPX + wLabelW, weatherY)

  local ioSeg = UI.Segmented(left, SEG_W, {
    items = function()
      -- Underwater as a fourth choice (Dukul, 2026-11-27); dungeons have no indoors / outdoors, but water
      local out = { { "any", L["SP_IN_AND_OUT"], nil, L["SP_IN_AND_OUT_TIP"] } }
      if not noIndoors(sel.key) then
        out[#out + 1] = { "indoors", L["INDOORS"], nil, L["SP_INDOORS_TIP"] }
        out[#out + 1] = { "outdoors", L["OUTDOORS"], nil, L["SP_OUTDOORS_TIP"] }
      end
      out[#out + 1] = { "underwater", L["UNDERWATER"], nil, L["SP_UNDERWATER_TIP"] }
      return out
    end,
    get = function() return sel.io or "any" end,
    -- Both can be true: under water outdoors lights Outdoors and Underwater (as the Looks match)
    now = function()
      local env = D.state.env or S.Snapshot()
      return { indoors = env.indoors, outdoors = not env.indoors, underwater = env.underwater }
    end,
    saved = function(v) return savedWith("io", v) end,
    set = function(v)
      if v == "any" then v = nil end
      pick({ key = sel.key, time = sel.time, io = v, weather = sel.weather }, picked and "list" or "row")
    end })
  row("inside", L["SP_INSIDE"], L["SP_INSIDE_TIP"], "wins", ioSeg)
  refreshRows = function()
    placeSeg:Refresh()
    timeSeg:Refresh()
    weatherSeg:Refresh()
    ioSeg:Refresh()
  end

  -- Left: the sliders --------------------------------------------------------------------------
  -- The value column is as wide as the widest value it shows, in this language's font, so the values
  -- end at the rows' right edge and the tracks get the rest (Dukul, 1.3.2)
  do
    local m = left:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    local w = 0
    for _, t in ipairs({ "(+0.00)", "(-0.00)", L["SP_CAP_MAX"], L["SP_CAP_MIN"] }) do m:SetText(t) w = math.max(w, m:GetUnboundedStringWidth()) end   --noloc
    m:SetFontObject("GameFontHighlight")
    for _, t in ipairs({ "2.80", "100" }) do m:SetText(t) w = math.max(w, m:GetUnboundedStringWidth()) end   --noloc
    m:Hide()
    VALUE_COL = math.ceil(w) + 2
  end
  y = y - 18
  local sliders = {}
  -- "max" / "min" when baseline + v runs past the channel's range (what the game can do), else nil
  local function capped(key, v)
    if math.abs(v) < 1e-6 then return nil end
    local ch = C.byKey[key]
    local base = ns.db.baseline and ns.db.baseline[key] or 0
    local eps = ch.eps or 0.001
    if v > 0 and base + v > ch.max + eps then return "max" end
    if v < 0 and base + v < ch.min - eps then return "min" end
    return nil
  end
  local function sliderOpts(def, lineH)
    local ch = C.byKey[def.key]
    return { label = ch.label, icon = def.key, labelW = 32, min = def.min, max = def.max, step = def.step,
      from = UI.CHANNEL_GRADIENT[def.key].from, to = UI.CHANNEL_GRADIENT[def.key].to,
      tip = def.tip .. "\n\n" .. L["SP_TIP_CAP"]:format(C.Format(def.key, ch.min), C.Format(def.key, ch.max)),
      -- What you get, as the game's own slider shows it, and under it the change from your baseline
      -- (Dukul; 1.3.2: the change on its own line, so the value column is narrow and the track longer)
      valueW = VALUE_COL,
      -- At the game's limit (1.3.4, Dukul: Bloom +1.00 on a 1.00 baseline still gives 1.00) the value
      -- turns orange and the line under it says max / min instead of the change
      fmt = function(v)
        local base = ns.db.baseline and ns.db.baseline[def.key] or 0
        local t = C.Format(def.key, C.Clamp(def.key, base + v))
        if capped(def.key, v) then t = ORANGE .. t .. "|r" end
        return t
      end,
      sub = function(v)
        local cap = capped(def.key, v)
        if cap then return ORANGE .. L[cap == "max" and "SP_CAP_MAX" or "SP_CAP_MIN"] .. "|r" end
        local t = C.Format(def.key, v)
        if v > 0 then t = "+" .. t end
        -- A preset's value where you have none of your own: blue (step D; the hint line says whose);
        -- a wider setting of yours: soft green (1.4.0)
        local look = current()
        if not (look and look.values and look.values[def.key] ~= nil) then
          local h = held()[def.key]
          if h then return (h[2].preset and PRESET_C or HELD_C) .. "(" .. t .. ")|r" end
        end
        return "(" .. t .. ")"
      end,
      zero = function()
        local base = ns.db.baseline and ns.db.baseline[def.key] or 0
        return GREY .. C.Format(def.key, base) .. "|r"
      end,
      lineH = lineH or SLIDER_GAP,
      get = function()
        local look = current()
        local v = look and look.values and tonumber(look.values[def.key])
        if v ~= nil then return v end
        local h = held()[def.key]   -- else what you get here now (a preset's after headroom)
        return h and h[1] or 0
      end,
      set = function(v) setValue(def.key, v) end }
  end
  for _, def in ipairs(SLIDERS) do
    local s = UI.LightSlider(left, LEFT_W, sliderOpts(def))
    s:SetPoint("TOPLEFT", left, "TOPLEFT", 12, y)
    y = y - SLIDER_GAP
    sliders[#sliders + 1] = s
  end

  -- Values clipboard, shared with the Look editor and the Your places menu (ns.valueClip)
  local function copyValues(look)
    ns.valueClip = { absolute = look.absolute and true or false, values = UI.DeepCopy(look.values or {}) }
  end
  -- The copied values, made fit for a Look that is (not) absolute. nil when none apply.
  local function clipFor(absolute)
    local clip = ns.valueClip
    if not clip then return nil end
    local base, out = ns.db.baseline or {}, {}
    for k, x in pairs(clip.values) do
      x = tonumber(x)
      if x ~= nil and C.byKey[k] and base[k] then
        if clip.absolute == (absolute and true or false) then out[k] = x
        elseif absolute then out[k] = tonumber(C.Format(k, C.Clamp(k, base[k] + x)))
        else out[k] = tonumber(C.Format(k, x - base[k])) end
      end
    end
    return next(out) and out or nil
  end
  -- Paste into a Look, or (look nil) into the setting the pickers show, made if it is missing:
  -- set it up for Any time by mistake, Copy, pick Night, Paste (Dukul)
  local function pasteValues(look)
    local vals = clipFor(look and look.absolute)
    if not vals then return end
    look = look or newLook(sel)
    look.values = vals
    stopPreview()
    show()
    refresh(true)
  end

  -- Reset, Mini panel, Copy and Paste in a rounded box at the bottom, the hint just above (Dukul)
  local actions = CreateFrame("Frame", nil, left)
  actions:SetPoint("BOTTOMLEFT", left, "BOTTOMLEFT", 12, 8)
  actions:SetPoint("BOTTOMRIGHT", left, "BOTTOMRIGHT", -12, 8)
  actions:SetHeight(46)
  UI.RoundBox(actions, { radius = 10, bottom = { 0, 0, 0, 0.5 }, top = { 0.22, 0.17, 0.1, 0.4 },
    border = { 1, 0.82, 0, 0.12 } })   -- soft: strong gold is for controls (Dukul)
  local reset = UI.Button(actions, L["BTN_RESET"], 76, function()
    local look = current()
    if not look then return end
    UI.Confirm(L["SP_REMOVE_CONFIRM"]:format(lookLabel(look)), function()
      removeLook(look)
      stopPreview()
      evaluate()
      refresh(true)
    end)
  end)
  reset:SetKind("danger")
  reset:SetPoint("LEFT", actions, "LEFT", 10, 0)
  -- Where a preset covers this setting, Reset is "Back to Recommended" (step D): removing yours lets it count
  reset.hasTip = true
  reset:HookScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    local pl = heldFrom(true)
    if pl and not heldFrom(false) then
      GameTooltip:AddLine(L["SP_BACK_PRESET"]:format(presetName(pl)), 1, 1, 1)
      GameTooltip:AddLine(L["SP_BACK_PRESET_TIP"]:format(presetName(pl)), 0.8, 0.8, 0.8, true)
    else
      GameTooltip:AddLine(L["BTN_RESET"], 1, 1, 1)
      GameTooltip:AddLine(L["SP_RESET_TIP"], 0.8, 0.8, 0.8, true)
    end
    GameTooltip:Show()
  end)
  reset:HookScript("OnLeave", function() GameTooltip:Hide() end)
  -- Mini panel (Dukul): the window steps aside for a small panel with only the sliders, so the
  -- whole screen shows the change. Back (or closing it) brings the window back.
  local mini, miniSliders, miniTitle, miniHint = nil, {}, nil, nil
  local miniZone, miniChips, miniTitleW = nil, nil, 300
  -- The mini panel's head (1.4.2, Dukul: "easier at a glance", as the Places card): the place big with
  -- its zone small after it, then each condition the setting has as an icon and a word
  local function miniHead(sh)
    local P = ns.PlaceUI
    local main, zone, zkey = placeLabel(sh.key), nil, nil
    if sh.key and P.kindOf(sh.key) == "sub" then
      zkey = P.zoneKeyOf(sh.key)
      zone = zkey and P.zoneName(zkey)
      main = P.placeName(sh.key)
    elseif sh.key and P.kindOf(sh.key) == "zone" then
      zkey = sh.key
    end
    -- The hostility colour only for the zone you stand in (the game tells only that one)
    local env = D.state.env
    local live = zkey and env and not env.instance and env.zone and zkey == ("zone:" .. env.zone)
    if live and zone then zone = ns.ColorZone(zone)
    elseif live then main = ns.ColorZone(main) end
    UI.SetPlaceTitle(miniTitle, miniZone, main, zone, miniTitleW)
    local parts = {}
    if sh.io then
      local icon = (sh.io == "indoors" and "inside-icon") or (sh.io == "underwater" and "underwater") or "outside"   --noloc
      parts[#parts + 1] = UI.IconText(icon, 1, 0.82, 0, 16) .. " " .. L[sh.io:upper()]
    end
    if sh.time then
      parts[#parts + 1] = "|T" .. UI.ART .. "Day\\ui-" .. sh.time .. "-small:16|t " .. PERIOD_NAME[sh.time]   --noloc
    end
    if sh.weather then
      parts[#parts + 1] = "|T" .. UI.ART .. "Weather\\ui-" .. sh.weather .. ":16|t " .. L["WX_" .. sh.weather:upper()]   --noloc
    end
    if #parts == 0 then miniChips:SetText(GREY .. L["SP_ANY_TIME"] .. "|r")
    else miniChips:SetText(table.concat(parts, GREY .. "   /   |r")) end
  end
  local miniFollows = false   -- opened for where you stand (a launcher): it follows you as you move
  local keepSel = false
  local function refreshMini()
    if not (mini and mini:IsShown()) then return end
    miniHead(sel)
    for _, sl in ipairs(miniSliders) do sl:Refresh() end
    local look = current()
    local env = S.Snapshot()
    local own, pl = heldFrom(false), heldFrom(true)
    if not look and own then miniHint:SetText(HELD_C .. L["SP_HINT_HELD"]:format(lookLabel(own)) .. "|r")
    elseif not look and pl then miniHint:SetText(PRESET_C .. L["SP_HINT_PRESET"]:format(presetName(pl)) .. "|r")
    elseif not look then miniHint:SetText(GREY .. L["SP_MINI_NOTHING"] .. "|r")
    elseif wins(look, env) then miniHint:SetText(GREEN .. L["SP_IN_EFFECT_HERE"] .. "|r")
    else miniHint:SetText(GREY .. L["SP_MINI_NOT"] .. "|r") end
  end
  local function buildMini()
    local m = CreateFrame("Frame", "DuskfallMiniPanel", UIParent)
    m:SetSize(470, 262)   -- 232 before the conditions line and the two-line hint (1.4.2)
    m:SetFrameStrata("HIGH")
    m:SetClampedToScreen(true)
    m:SetMovable(true)
    m:EnableMouse(true)
    m:RegisterForDrag("LeftButton")
    m:SetScript("OnDragStart", m.StartMoving)
    m:SetScript("OnDragStop", function(self)
      self:StopMovingOrSizing()
      local point, _, rel, x, yy = self:GetPoint(1)
      ns.cfg.miniPos = { point = point, rel = rel, x = x, y = yy }
    end)
    local pos = ns.cfg.miniPos
    if type(pos) == "table" and pos.point then m:SetPoint(pos.point, UIParent, pos.rel or pos.point, pos.x or 0, pos.y or 0)
    else m:SetPoint("BOTTOM", UIParent, "BOTTOM", 0, 140) end
    UI.RoundBox(m, { radius = 12, bottom = { 0.03, 0.02, 0.01, 0.72 }, top = { 0.14, 0.11, 0.07, 0.72 },
      border = { 1, 0.82, 0, 0.85 }, sweep = true })   -- gold to blue, as the window frame (Dukul)
    -- The round icon half out of the top-left corner, as on the main window (Dukul)
    local badge = CreateFrame("Frame", nil, m)
    badge:SetSize(52, 52)
    badge:SetPoint("TOPLEFT", m, "TOPLEFT", -16, 16)
    badge:SetFrameLevel(m:GetFrameLevel() + 10)
    local icon = badge:CreateTexture(nil, "ARTWORK")
    icon:SetAllPoints()
    icon:SetTexture(UI.ART .. "icon")
    -- Winter (UI/Winter.lua): the small snowman on the top edge next to the badge
    if ns.Winter then
      ns.Winter.Piece(badge, "scarf", function(t, seat) t:SetPoint("TOPLEFT", m, "TOPLEFT", 34, seat) end,
        { scale = 0.4 })
    end
    miniTitle = UI.Label(m, "", "GameFontNormalLarge")
    miniTitle:SetPoint("TOPLEFT", m, "TOPLEFT", 46, -16)
    miniZone = UI.Label(m, "", "GameFontDisable")
    miniChips = UI.Label(m, "", "GameFontHighlight")
    miniChips:SetPoint("TOPLEFT", m, "TOPLEFT", 46, -40)
    miniChips:SetPoint("RIGHT", m, "RIGHT", -14, 0)
    miniChips:SetWordWrap(false)
    -- Close (1.4.1, Dukul): the title bar's round X. Changes are saved as the sliders move, so no Save
    local close = UI.ClearX(m, 22, function() m:FadeHide() end, L["BTN_CLOSE"], L["SP_MINI_CLOSE_TIP"])
    close:SetPoint("TOPRIGHT", m, "TOPRIGHT", -12, -12)
    -- Back only when the panel came from the window (its Mini panel button); from shift-left-click on
    -- a launcher there is no window to go back to (Dukul): openMini shows or hides it
    local back = UI.Button(m, L["BTN_BACK"], 76, function()
      keepSel = true
      m:FadeHide()
      ns.OpenWindow("places", true)
    end, 22)
    back:SetPoint("RIGHT", close, "LEFT", -6, 0)
    UI.Tooltip(back, L["BTN_BACK"], L["SP_BACK_TIP"])
    m.back, m.close = back, close
    local yy = -68
    for _, def in ipairs(SLIDERS) do
      local sl = UI.LightSlider(m, 446, sliderOpts(def, 36))
      sl:SetPoint("TOPLEFT", m, "TOPLEFT", 12, yy)
      yy = yy - 36
      miniSliders[#miniSliders + 1] = sl
    end
    local cmp = compareButton(m, 96)
    cmp:SetPoint("BOTTOMRIGHT", m, "BOTTOMRIGHT", -12, 10)
    -- Reset (Dukul, 1.3.0): back to the values from when the panel opened, no question asked. An
    -- icon, as the sliders' Reset, so the hint keeps its room.
    local undo = UI.Button(m, "", 28, function()
      if not miniBefore or #miniBefore == 0 then return end
      local looks = R.ActiveStyle().looks
      for i = #miniBefore, 1, -1 do
        local r = miniBefore[i]
        local now = findLook(r.sh)
        if not r.look then
          -- There was nothing: the setting the panel made goes again
          if now then removeLook(now) end
        else
          if now and now ~= r.look then removeLook(now) end
          r.look.values = UI.DeepCopy(r.values)
          local there = false
          for _, l in ipairs(looks) do if l == r.look then there = true break end end
          -- Taken out when every slider went to 0: back in its old place
          if not there then table.insert(looks, math.min(r.idx or (#looks + 1), #looks + 1), r.look) end
        end
      end
      miniBefore = {}
      stopPreview()
      evaluate()
      refresh(true)
      if onMiniChange then onMiniChange() end
    end)
    undo:SetGlyph("reset")
    undo:SetPoint("RIGHT", cmp, "LEFT", -8, 0)
    UI.Tooltip(undo, L["BTN_RESET"], L["SP_MINI_RESET_TIP"])
    onMiniChange = function() undo:SetEnabled(miniBefore ~= nil and #miniBefore > 0) end
    onMiniChange()
    m:HookScript("OnHide", function() miniBefore, miniFollows = nil, false end)
    -- Two lines (1.4.2): the hint was cut off, and it is what tells you where the values come from
    miniHint = UI.Label(m, "")
    miniHint:SetPoint("LEFT", m, "BOTTOMLEFT", 14, 24)
    miniHint:SetPoint("RIGHT", undo, "LEFT", -10, 0)
    miniHint:SetWordWrap(true)
    if miniHint.SetMaxLines then miniHint:SetMaxLines(2) end
    tinsert(UISpecialFrames, "DuskfallMiniPanel")
    if ns.CursorLight then ns.CursorLight.Attach(m) end
    UI.Fader(m, { esc = true })
    m:Hide()
    mini = m
  end
  -- here = true: for where you stand, following you (shift-left-click on a launcher, Dukul 1.3.0);
  -- else the setting the page shows (the Mini panel button)
  local function openMini(here)
    if not mini then buildMini() end
    if here then
      local env = D.state.env or S.Snapshot()
      stopPreview()
      sel, picked = defaultShape(env), false
      lastPlace = placeID(env)
    end
    if ns.Window.frame then ns.Window.frame:FadeHide() end
    mini.back:SetShown(not here)
    -- Room for the place title (UI.SetPlaceTitle wants no right edge): up to the X, or to Back
    miniTitleW = here and (470 - 46 - 12 - 22 - 8) or (470 - 46 - 12 - 22 - 6 - 76 - 8)
    miniBefore = {}
    if onMiniChange then onMiniChange() end
    mini:Show()
    miniFollows = here and true or false
    refreshMini()
  end
  SP.OpenMiniHere = function() openMini(true) end
  SP.PickPlace = function(sh) pick(sh, "list") end   -- Advanced Places' right-click Open in Simple mode (1.4.0)
  SP.MiniShown = function() return mini and mini:IsShown() end
  SP.CloseMini = function() if mini then mini:FadeHide() end end
  local miniBtn = UI.Button(actions, L["SP_MINI"], 104, function() openMini(false) end)
  miniBtn:SetPoint("LEFT", reset, "RIGHT", 8, 0)
  UI.Tooltip(miniBtn, L["SP_MINI"], L["SP_MINI_TIP"])
  ns.Listen("EVALUATED", function(why)
    -- Opened for where you stand: walk somewhere else and it shows that place
    if miniFollows and mini and mini:IsShown() and why ~= "edit" then
      local env = D.state.env or S.Snapshot()
      local id = placeID(env)
      if id ~= lastPlace then
        lastPlace = id
        stopPreview()
        sel = defaultShape(env)
      end
    end
    refreshMini()
  end)

  local pasteBtn
  local copyBtn = UI.Button(actions, L["BTN_COPY"], 76, function()
    local look = current()
    if not look then return end
    copyValues(look)
    if pasteBtn then pasteBtn:SetEnabled(true) end
  end)
  copyBtn:SetPoint("LEFT", miniBtn, "RIGHT", 8, 0)
  UI.Tooltip(copyBtn, L["COPY_VALUES"], L["SP_COPY_TIP"])
  pasteBtn = UI.Button(actions, L["BTN_PASTE"], 76, function() pasteValues(current()) end)
  pasteBtn:SetKind("main")
  pasteBtn:SetPoint("LEFT", copyBtn, "RIGHT", 8, 0)
  UI.Tooltip(pasteBtn, L["PASTE_VALUES"], L["SP_PASTE_TIP"])
  local cmpBtn = compareButton(actions, 40, true)
  cmpBtn:SetPoint("LEFT", pasteBtn, "RIGHT", 8, 0)
  -- The row centred in its box: the same room on both sides (Dukul, 1.3.1)
  local function centreRow()
    local row = 4 * 8
    for _, b in ipairs({ reset, miniBtn, copyBtn, pasteBtn, cmpBtn }) do row = row + (b:GetWidth() or 0) end
    local w = actions:GetWidth() or 0
    if w <= 0 then return end
    reset:ClearAllPoints()
    reset:SetPoint("LEFT", actions, "LEFT", math.max(6, math.floor((w - row) / 2 + 0.5)), 0)
  end
  actions:SetScript("OnSizeChanged", centreRow)
  centreRow()

  local hint = UI.Label(left, "")
  hint:SetPoint("BOTTOMLEFT", actions, "TOPLEFT", 4, 6)
  hint:SetPoint("RIGHT", actions, "RIGHT", -4, 0)
  hint:SetWordWrap(false)

  -- Right: Your places -------------------------------------------------------------------------
  local right = CreateFrame("Frame", nil, f)
  right:SetPoint("TOPLEFT", f, "TOPLEFT", LEFT_W + 36, 0)
  right:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -8, 0)
  local head = UI.Header(right, L["SP_YOUR_PLACES"])
  head:SetFontObject("GameFontNormalLarge")
  UI.Slug(head)
  head:SetPoint("TOPLEFT", right, "TOPLEFT", 4, -14)
  local headSub = UI.Label(right, L["SP_CLICK_ONE"])
  headSub:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 0, -6)
  headSub:SetTextColor(0.7, 0.7, 0.7)

  local import = UI.Button(right, L["BTN_IMPORT"], 90, function()
    ns.Share.ImportDialog(function() evaluate() refresh(true) end)
  end)
  -- On the title's line, centred on it (Dukul, 1.4.0: it hung lower and covered the German line
  -- under the title), so the line under it has the whole width
  local th = head:GetStringHeight() or 18
  import:SetPoint("TOPRIGHT", right, "TOPRIGHT", -16, -14 - math.floor((th - import:GetHeight()) / 2 + 0.5))
  UI.Tooltip(import, L["BTN_IMPORT"], L["SP_IMPORT_TIP"])
  local headHelp = UI.HelpIcon(right, "start", L["SP_YOUR_PLACES"], L["SP_YOUR_PLACES_TIP"])
  headHelp:SetPoint("LEFT", head, "RIGHT", 6, 0)

  -- Search: empty = your places; typed = your places and every place you have been that match
  local query = ""
  -- 32 high: its bottom lines up with the Here card's on the left (Dukul)
  local search = UI.SearchBox(right, 300, { placeholder = L["SP_SEARCH"], height = 32,
    onChange = function(t)
      query = (t or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
      if refresh then refresh(false) end
    end })
  search:SetPoint("TOPLEFT", right, "TOPLEFT", 0, -60)   -- own box: level with the list below
  search:SetPoint("RIGHT", right, "RIGHT", -16, 0)

  local area = CreateFrame("Frame", nil, right)
  area:SetPoint("TOPLEFT", right, "TOPLEFT", 0, -100)
  area:SetPoint("BOTTOMRIGHT", right, "BOTTOMRIGHT", -16, 8)
  UI.RoundBox(area, { radius = 8, bottom = { 0, 0, 0, 0.32 }, top = { 0, 0, 0, 0.22 } })
  local box = CreateFrame("Frame", nil, area, "WowScrollBoxList")
  box:SetAllPoints()
  local scroll = CreateFrame("EventFrame", nil, right, "MinimalScrollBar")
  scroll:SetPoint("TOPLEFT", area, "TOPRIGHT", 4, 0)
  scroll:SetPoint("BOTTOMLEFT", area, "BOTTOMRIGHT", 4, 0)
  local empty = UI.Label(area, L["SP_EMPTY"])
  empty:SetPoint("CENTER")
  empty:SetWidth(220)
  empty:SetJustifyH("CENTER")
  empty:SetTextColor(0.7, 0.7, 0.7)

  local function removeMenu(owner, look)
    if not (MenuUtil and MenuUtil.CreateContextMenu) then return end
    UI.ContextMenu(owner, function(_, root)
      root:CreateTitle(lookLabel(look))
      -- The same clipboard as the Look editor's Copy / Paste values (ns.valueClip)
      root:CreateButton(L["COPY_VALUES"], function() copyValues(look) end)
      local paste = root:CreateButton(L["PASTE_VALUES"], function() pasteValues(look) end)
      if not ns.valueClip and paste and paste.SetEnabled then pcall(paste.SetEnabled, paste, false) end
      root:CreateButton(L["BTN_EXPORT"], function()
        UI.Copy(lookLabel(look), ns.Share.ExportLook(look), owner)
      end)
      root:CreateDivider()
      root:CreateButton(L["BTN_REMOVE"], function()
        UI.Confirm(L["SP_REMOVE_CONFIRM"]:format(lookLabel(look)), function()
          removeLook(look)
          stopPreview()
          evaluate()
          refresh(true)
        end)
      end)
    end)
  end

  local view = CreateScrollBoxListLinearView()
  -- The divider between the settings in effect here and the rest is a short row of its own
  local DIVIDER_H = 12
  if view.SetElementExtentCalculator then
    view:SetElementExtentCalculator(function(_, e) return e.divider and DIVIDER_H or LIST_ROW_H end)
  else
    view:SetElementExtent(LIST_ROW_H)
  end
  view:SetElementInitializer("Button", function(r, e)
    if not r.div then
      -- Blue at both ends, gold in the middle (as the line on About)
      r.div = CreateFrame("Frame", nil, r)
      r.div:SetHeight(1)
      r.div:SetPoint("LEFT", r, "LEFT", 10, 0)
      r.div:SetPoint("RIGHT", r, "RIGHT", -10, 0)
      local B = { UI.RING_BLUE[1], UI.RING_BLUE[2], UI.RING_BLUE[3], 0.7 }
      local G = { UI.RING_GOLD[1], UI.RING_GOLD[2], UI.RING_GOLD[3], 0.7 }
      local l = r.div:CreateTexture(nil, "ARTWORK")
      l:SetPoint("TOPLEFT")
      l:SetPoint("BOTTOMRIGHT", r.div, "BOTTOM")
      UI.Gradient(l, "HORIZONTAL", B, G)
      local rr = r.div:CreateTexture(nil, "ARTWORK")
      rr:SetPoint("TOPLEFT", r.div, "TOP")
      rr:SetPoint("BOTTOMRIGHT")
      UI.Gradient(rr, "HORIZONTAL", G, B)
    end
    r.div:SetShown(e.divider == true)
    r:EnableMouse(not e.divider)
    if r.name then
      for _, part in ipairs({ r.name, r.vals, r.tag, r.sel }) do part:SetShown(not e.divider) end
      if e.divider then r.dot:Hide() end
    end
    if e.divider then r.data = nil return end
    if not r.name then
      r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
      r.sel = UI.SelBox(r, { color = { 1, 0.82, 0, 0.28 }, right = { 1, 0.82, 0, 0.04 } })
      UI.HoverBox(r)
      r.dot = r:CreateTexture(nil, "ARTWORK")
      r.dot:SetSize(9, 9)
      r.dot:SetPoint("TOPLEFT", r, "TOPLEFT", 7, -9)
      UI.Gradient(r.dot, "VERTICAL", { 0.05, 0.55, 0.1 }, { 0.55, 1, 0.5 }, UI.ART .. "Shapes\\dot")
      r.tag = UI.Label(r, "", "GameFontHighlightSmall")
      r.tag:SetPoint("TOPRIGHT", r, "TOPRIGHT", -8, -6)
      r.tag:SetTextColor(0.62, 0.71, 1)
      r.name = UI.Label(r, "", "GameFontHighlight")
      r.name:SetPoint("TOPLEFT", r, "TOPLEFT", 22, -6)
      r.name:SetPoint("RIGHT", r.tag, "LEFT", -6, 0)
      r.name:SetWordWrap(false)
      r.vals = UI.Label(r, "", "GameFontHighlightSmall")
      r.vals:SetPoint("TOPLEFT", r.name, "BOTTOMLEFT", 0, -3)
      r.vals:SetPoint("RIGHT", r, "RIGHT", -8, 0)
      r.vals:SetWordWrap(false)
      r.vals:SetTextColor(0.72, 0.72, 0.72)
      r:SetScript("OnEnter", function(self)
        local d = self.data
        if not d then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if d.place then
          GameTooltip:AddLine(d.label, 1, 1, 1)
          GameTooltip:AddLine(d.kind, 0.8, 0.8, 0.8)
          GameTooltip:AddLine(L["SP_CLICK_ADJUST"], 0.62, 0.71, 1)
          GameTooltip:Show()
          return
        end
        GameTooltip:AddLine(lookLabel(d.look), 1, 1, 1)
        GameTooltip:AddLine(valuesLine(d.look), 0.8, 0.8, 0.8, true)
        if d.live then GameTooltip:AddLine(L["SP_LIVE"], 0.25, 1, 0.25) end
        if not d.shape then
          GameTooltip:AddLine(" ")
          GameTooltip:AddLine(L["SP_ADVANCED_WHY"]:format(whyAdvanced(d.look)), 0.62, 0.71, 1, true)
          GameTooltip:AddLine(L["SP_OPEN_THERE"], 0.62, 0.71, 1)
        end
        GameTooltip:AddLine(L["SP_RIGHT_CLICK"], 0.6, 0.6, 0.6)
        GameTooltip:Show()
      end)
      r:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end
    r.data = e
    if e.place then
      -- A place from the search, with nothing set for it yet
      r.name:SetText(e.label)
      r.vals:SetText(e.kind)
      r.tag:SetText("")
      r.dot:Hide()
      r.sel:SetShown(sel.key == e.place and not sel.time and not sel.io and not sel.weather)
      r.name:SetTextColor(0.85, 0.85, 0.85)
      r:SetScript("OnClick", function(_, button)
        if button == "LeftButton" then pick({ key = e.place }, "list") end
      end)
      return
    end
    r.name:SetText(lookLabel(e.look))
    r.vals:SetText(valuesLine(e.look))
    r.tag:SetText(e.shape and "" or L["SP_ADVANCED"])
    r.dot:SetShown(e.live)
    r.sel:SetShown(e.shape ~= nil and sameShape(e.shape, sel))
    if e.look.on == false then r.name:SetTextColor(0.6, 0.6, 0.6) else r.name:SetTextColor(1, 1, 1) end
    r:SetScript("OnClick", function(self, button)
      if button == "RightButton" then
        removeMenu(self, e.look)
      elseif e.shape then
        pick({ key = e.shape.key, time = e.shape.time, io = e.shape.io, weather = e.shape.weather }, "list")
      elseif hooks.openAdvanced then
        ns.Safe(hooks.openAdvanced, "open advanced", e.look)
      end
    end)
  end)
  ScrollUtil.InitScrollBoxListWithScrollBar(box, scroll, view)
  UI.AutoHideScroll(box, scroll)

  local function refreshList()
    local live = {}
    for _, look in ipairs(ns.ActiveLooks()) do live[look] = true end
    local rows = {}
    local function hit(label) return query == "" or label:find(query, 1, true) ~= nil end
    for _, look in ipairs(R.ActiveStyle().looks) do
      local label = lookLabel(look):lower()
      if hit(label) then
        rows[#rows + 1] = { look = look, shape = shapeOf(look), live = live[look] or false, label = label }
      end
    end
    -- The settings in effect here first (Dukul, 1.3.0), then a divider, then the rest
    table.sort(rows, function(a, b)
      if a.live ~= b.live then return a.live end
      if a.label ~= b.label then return a.label < b.label end
      return tostring(a.look.id) < tostring(b.look.id)
    end)
    -- Searching: every place you have been (and the instance types), after your own settings
    if query ~= "" then
      local places = {}
      local function addPlace(key)
        local label = placeLabel(key, true)
        -- Found by its zone's name too, even when the list leaves the zone out
        if hit(placeLabel(key, true, true):lower()) then
          local k = kindOf(key)
          local kind = PLACE_KIND[k] or ""
          places[#places + 1] = { place = key, label = label, kind = kind, sort = label:lower() }
        end
      end
      for key in pairs(ns.db.places) do addPlace(key) end
      for _, it in ipairs(ITYPE_OFFER) do addPlace("itype:" .. it) end
      table.sort(places, function(a, b) return a.sort < b.sort end)
      for _, e in ipairs(places) do rows[#rows + 1] = e end
    end
    -- (the places found by a search count as the rest too)
    local nLive = 0
    for _, e in ipairs(rows) do if e.live then nLive = nLive + 1 end end
    if nLive > 0 and nLive < #rows then table.insert(rows, nLive + 1, { divider = true }) end
    local ok = pcall(box.SetDataProvider, box, CreateDataProvider(rows), ScrollBoxConstants and ScrollBoxConstants.RetainScrollPosition)
    if not ok then box:SetDataProvider(CreateDataProvider(rows)) end
    empty:SetShown(#rows == 0)
    if query ~= "" then empty:SetText(L["SP_NOTHING_FOUND"])
    else empty:SetText(L["SP_EMPTY"]) end
  end

  -- Refresh ------------------------------------------------------------------------------------
  local function refreshCard(env)
    local main, zone = ns.HereParts()
    UI.SetPlaceTitle(placeText, zoneText, main, zone, math.max(200, (card:GetWidth() or 0) - 14 - 46))   -- 46: the Advanced badge
    local parts = {}
    if not env.instance then
      local icon, word = "outside", L["OUTDOORS"]
      if env.underwater then icon, word = "underwater", L["UNDERWATER"]   -- while you dive (Dukul, 1.4.0)
      elseif env.indoors then icon, word = "inside-icon", L["INDOORS"] end
      parts[#parts + 1] = UI.IconText(icon, 1, 0.82, 0, 16) .. " " .. word
    end
    parts[#parts + 1] = "|T" .. UI.ART .. "Day\\ui-" .. env.period .. "-small:16|t " .. PERIOD_NAME[env.period] ..
      " " .. ns.FormatHour(env.hour, env.min)
    -- Bad weather where you stand (1.3.2): its icon and name; clear weather says nothing
    if env.weather then
      local icon = env.weather ~= "other" and ("|T" .. UI.ART .. "Weather\\ui-" .. env.weather .. ":16|t ") or ""   --noloc
      parts[#parts + 1] = icon .. (L["WX_" .. env.weather:upper()] or L["WX_BAD"])
    end
    subText:SetText(table.concat(parts, GREY .. "   /   |r"))
    if not ns.cfg.enabled then
      nowText:SetText("|cffff4040" .. L["SP_OFF"] .. "|r")
      return
    end
    local t = ns.LooksText(0.25, 1, 0.25)
    if t == "" then nowText:SetText(L["SP_IN_EFFECT"]:format(GREY .. L["SP_NORMAL"] .. "|r"))
    else nowText:SetText(L["SP_IN_EFFECT"]:format(GREEN .. t .. "|r")) end
  end

  local function refreshHint(env)
    local look = current()
    if not look then
      local own, pl = heldFrom(false), heldFrom(true)
      if own then hint:SetText(HELD_C .. L["SP_HINT_HELD"]:format(lookLabel(own)) .. "|r")
      elseif pl then hint:SetText(PRESET_C .. L["SP_HINT_PRESET"]:format(presetName(pl)) .. "|r")
      else hint:SetText(GREY .. L["SP_HINT_NOTHING"] .. "|r") end
      return
    end
    local won, matches = wins(look, env)
    local pv = previewEnd and D.state.preview and GetTime() < previewEnd
    if won then
      hint:SetText(GREEN .. L["SP_IN_EFFECT_HERE"] .. "|r " .. L["SP_HINT_AT_ONCE"])
    elseif matches then
      hint:SetText("|cffffb040" .. L["SP_HINT_MORE"] .. "|r" .. (pv and (" " .. L["SP_HINT_PREVIEW"]) or ""))
    else
      hint:SetText(GREY .. L["SP_HINT_NOT_HERE"] .. "|r" .. (pv and (" " .. L["SP_HINT_PREVIEW"]) or ""))
    end
  end

  -- full: also the pickers and the sliders (not while a slider is being dragged)
  refresh = function(full)
    if not f:IsVisible() then return end
    local env = D.state.env or S.Snapshot()
    refreshCard(env)
    badge.Refresh()
    str.Refresh()
    if full then
      placeSeg:Refresh()
      timeSeg:Refresh()
      weatherSeg:Refresh()
      ioSeg:Refresh()   -- its choices follow the place (no indoors / outdoors in dungeons)
      for _, s in ipairs(sliders) do s:Refresh() end
    end
    reset:SetEnabled(current() ~= nil)
    copyBtn:SetEnabled(current() ~= nil)
    pasteBtn:SetEnabled(ns.valueClip ~= nil)
    refreshHint(env)
    refreshList()
  end

  -- The card's clock moves on its own: once a second while the page shows, a new minute redraws it
  -- (only the hour and minute; the rest waits for Detect, so doorways do not flicker here first)
  local clockTicker
  local function tickClock()
    local env = D.state.env
    if not env or not f:IsVisible() then return end
    local h, m = S.Clock()
    if h ~= env.hour or m ~= env.min then
      local copy = {}
      for k, v in pairs(env) do copy[k] = v end
      copy.hour, copy.min = h, m
      refreshCard(copy)
    end
  end
  f:HookScript("OnHide", function()
    if clockTicker then clockTicker:Cancel() clockTicker = nil end
  end)

  f:SetScript("OnShow", function()
    if not clockTicker then clockTicker = C_Timer.NewTicker(1, function() ns.Safe(tickClock, "card clock") end) end
    local env = D.state.env or S.Snapshot()
    lastPlace = placeID(env)
    -- Back from the mini panel: keep the setting that was being adjusted
    if keepSel then
      keepSel = false
    else
      picked = false
      sel = defaultShape(env)
    end
    refresh(true)
  end)

  ns.Listen("EVALUATED", function(why)
    if not f:IsVisible() then return end
    if why == "edit" then refresh(false) return end
    local env = D.state.env or S.Snapshot()
    local id = placeID(env)
    if id ~= lastPlace then
      lastPlace = id
      if not picked then sel = defaultShape(env) end
    end
    refresh(true)
  end)
  ns.Listen("MODE", function() if f:IsVisible() then refresh(true) end end)
  ns.Listen("PRESETS", function() if f:IsVisible() then refresh(true) end end)   -- the sliders' preset values

  return f
end
