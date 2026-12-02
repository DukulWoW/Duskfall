-- Duskfall Presets.lua (C-09, 1.4.0, Dukul): ready-made settings the player switches on and off.
-- A preset is a layer under the player's own settings, never copied into a Style: for each value
-- (Gamma, Brightness, Contrast, Bloom) a preset setting only counts where none of the player's own
-- settings decides it (Core/Resolver.lua). Preset settings that add on top add on top of whatever
-- wins, the player's settings included. db.presets holds only the ids that are on.
--
-- Headroom: a preset's lifts (positive Gamma / Brightness changes) shrink the more the player's
-- baseline already sits above the game's default, so someone who raised everything does not get the
-- full lift again. settings.presetStrength (hidden for now, 0.5 - 1.5) scales the lifts too.
--
-- The values are our own starting values ("Duskfall draft v1"), compiled from what players report.
--
-- Public: ns.PRESETS, ns.PRESET_ORDER, P.Looks() -> the settings of the presets that are on,
--         P.Adjust(k, x) -> a preset change after headroom and strength, P.Lift(k) -> that share (0 - 1),
--         P.LooksOf(id) -> one preset's settings (named), P.IsOn(id), P.Set(id, on), P.Changed(),
--         P.AllOn(), P.SetAll(on) (the main switch), P.RowOn(id, key), P.SetRow(id, key, on) (one setting); internal message PRESETS after a switch
local ADDON, ns = ...
local L = ns.L
local P = {}
ns.Presets = P

-- Data -----------------------------------------------------------------------------------------
-- Same shape as a Look (where / when / values / stack). Values are always changes from the baseline.
local function zones(list, values, when, stack)
  local out = {}
  for _, id in ipairs(list) do
    out[#out + 1] = { where = { "zone:" .. id }, when = when, values = values, stack = stack }
  end
  return out
end

local function recommended()
  local looks = {
    -- Everywhere (all add on top)
    { when = { "time:night" }, stack = true, values = { gamma = 0.20, contrast = 2, bloom = -0.20 } },
    { when = { "time:dusk" }, stack = true, values = { gamma = 0.08, bloom = -0.10 } },
    { when = { "time:dawn" }, stack = true, values = { gamma = 0.08, bloom = -0.10 } },
    { when = { "indoors" }, stack = true, values = { gamma = 0.10, brightness = 2 } },
    { where = { "itype:party", "itype:raid" }, stack = true, values = { gamma = 0.15, brightness = 2 } },
  }
  local function add(list) for _, l in ipairs(list) do looks[#looks + 1] = l end end
  -- Gloomy zones, by day and night (night adds on top)
  add(zones({ 1431 }, { gamma = 0.15, bloom = -0.10 }))                -- Duskwood
  add(zones({ 1430, 1448, 1435 }, { gamma = 0.15 }))                   -- Deadwind Pass, Felwood, Swamp of Sorrows
  add(zones({ 1439 }, { gamma = 0.10, bloom = -0.10 }))                -- Darkshore
  add(zones({ 1420, 1421, 1440, 1438, 1422, 1423, 1450 }, { gamma = 0.10 }))   -- Tirisfal, Silverpine, Ashenvale, Teldrassil, W / E Plaguelands, Moonglade
  add(zones({ 1445, 1457, 1437, 1428 }, { gamma = 0.05 }))             -- Dustwallow, Darnassus, Wetlands, Burning Steppes
  add(zones({ 1442, 1434 }, { gamma = 0.05 }, { "time:night" }, true)) -- Stonetalon, Stranglethorn: extra at night
  -- Bright zones (glare)
  add(zones({ 1426, 1452, 1416 }, { gamma = -0.05, brightness = -2, contrast = 2, bloom = -0.40 }))   -- snow
  add(zones({ 1411, 1413, 1418, 1441, 1446, 1451, 1454 }, { gamma = -0.05, brightness = -2, contrast = 2, bloom = -0.30 }))   -- desert
  add(zones({ 1412, 1417, 1436, 1443, 1456 }, { brightness = -1, contrast = 1, bloom = -0.25 }))   -- plains
  add(zones({ 1429, 1453, 1444 }, { bloom = -0.20 }))                  -- bright green
  add(zones({ 1427 }, { contrast = 2, bloom = -0.20 }))                -- volcanic
  return looks
end

ns.PRESETS = {
  recommended = { nameKey = "PRE_RECOMMENDED", tipKey = "PRE_RECOMMENDED_TIP", noteKey = "PRE_REC_NOTE", build = recommended },
}
ns.PRESET_ORDER = { "recommended" }

-- Names ----------------------------------------------------------------------------------------
-- "Recommended: Duskwood at night". Made when the list is built (after login: map names need C_Map).
local function zoneName(id)
  local info = C_Map.GetMapInfo(tonumber(id) or 0)
  return info and info.name or tostring(id)
end

local function label(look)
  local zone = look.where and look.where[1] and look.where[1]:match("^zone:(%d+)$")
  local itype = look.where and look.where[1] and look.where[1]:match("^itype:")
  local time, indoors
  for _, s in ipairs(look.when or {}) do
    time = time or s:match("^time:(%a+)$")
    if s == "indoors" then indoors = true end
  end
  if zone then
    local n = zoneName(zone)
    if time then return L["SP_AT_" .. time:upper()]:format(n) end
    return n
  end
  if itype then return L["AI_DUNGEONS"] end
  if indoors then return L["INDOORS"] end
  if time then return L["PERIOD_" .. time:upper()] end
  return L["EVERYWHERE"]
end

-- The list ----------------------------------------------------------------------------------------
local cache          -- the settings of the presets that are on, in PRESET_ORDER
local named = {}     -- id -> that preset's settings with names (built once; the tab lists them when off)

function P.IsOn(id) return ns.db and ns.db.presets and ns.db.presets[id] and true or false end

-- One preset's settings, named ("Recommended: Duskwood"), look.label = the part after the colon
function P.LooksOf(id)
  if named[id] then return named[id] end
  local pre = ns.PRESETS[id]
  if not pre then return {} end
  local pname, list = L[pre.nameKey], pre.build()
  for _, look in ipairs(list) do
    look.preset = id
    look.key = table.concat(look.where or {}, ",") .. "|" .. table.concat(look.when or {}, ",")   -- C2: row switch
    look.label = label(look)
    look.name = pname .. ": " .. look.label
  end
  named[id] = list
  return list
end

function P.AllOn() return not (ns.cfg and ns.cfg.presetsOn == false) end

function P.Looks()
  if cache then return cache end
  cache = {}
  if not P.AllOn() then return cache end   -- the main switch is off
  for _, id in ipairs(ns.PRESET_ORDER) do
    if ns.PRESETS[id] and P.IsOn(id) then
      for _, look in ipairs(P.LooksOf(id)) do
        if P.RowOn(id, look.key) then cache[#cache + 1] = look end
      end
    end
  end
  return cache
end

function P.Changed() cache = nil end

function P.Set(id, on)
  if not ns.PRESETS[id] then return false end
  ns.db.presets = ns.db.presets or {}
  ns.db.presets[id] = on and true or nil
  P.Changed()
  if ns.Detect and ns.Detect.Evaluate then ns.Detect.Evaluate("edit") end
  ns.Fire("PRESETS")
  return true
end

-- One setting of a preset switched off (C2, Dukul: the Presets tab in Advanced mode). Only the key is
-- stored (db.presetOff[id][key]), so a newer version of the values still reaches the player.
function P.RowOn(id, key)
  local off = ns.db and ns.db.presetOff and ns.db.presetOff[id]
  return not (off and off[key])
end

function P.SetRow(id, key, on)
  ns.db.presetOff = ns.db.presetOff or {}
  local off = ns.db.presetOff[id] or {}
  off[key] = (not on) and true or nil
  ns.db.presetOff[id] = next(off) and off or nil
  P.Changed()
  if ns.Detect and ns.Detect.Evaluate then ns.Detect.Evaluate("edit") end
  ns.Fire("PRESETS")
end

-- The main switch: every preset on or off in one go; each keeps its own switch underneath
function P.SetAll(on)
  ns.cfg.presetsOn = on and true or false
  P.Changed()
  if ns.Detect and ns.Detect.Evaluate then ns.Detect.Evaluate("edit") end
  ns.Fire("PRESETS")
end

-- Headroom -------------------------------------------------------------------------------------
-- share = 1 - (baseline - default) / span, 0 - 1. Gamma 1.0 / 0.4: 1.1 -> 75 %; Brightness 50 / 20: 55 -> 75 %.
local HEAD = { gamma = { def = 1.0, span = 0.4 }, brightness = { def = 50, span = 20 } }

function P.Lift(k)
  local h = HEAD[k]
  if not h then return 1 end
  local s = tonumber(ns.cfg and ns.cfg.presetStrength) or 1
  if ns.cfg and ns.cfg.presetHeadroom ~= false then
    local b = ns.db and ns.db.baseline and tonumber(ns.db.baseline[k]) or h.def
    s = s * math.max(0, math.min(1, 1 - (b - h.def) / h.span))
  end
  return s
end

function P.Adjust(k, x)
  if not x or x <= 0 or not HEAD[k] then return x end
  return x * P.Lift(k)
end
