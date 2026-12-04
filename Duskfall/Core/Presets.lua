-- Duskfall Presets.lua (C-09, 1.4.0, Dukul): ready-made settings the player switches on and off.
-- A preset is a layer under the player's own settings, never copied into a Style: for each value
-- (Gamma, Brightness, Contrast, Bloom) a preset setting only counts where none of the player's own
-- settings decides it (Core/Resolver.lua). Preset settings that add on top add on top of whatever
-- wins, the player's settings included. db.presets holds only the ids that are on.
--
-- Headroom: a preset's lifts (positive Gamma / Brightness changes) shrink the more the player's
-- baseline already sits above the game's default, so someone who raised everything does not get the
-- full lift again. Your setup (the Presets tab) scales the lifts too: P.Strength, P.BloomCut.
--
-- The values are our own starting values ("Duskfall draft v1"), compiled from what players report.
--
-- Public: ns.PRESETS, ns.PRESET_ORDER, P.Looks() -> the settings of the presets that are on,
--         P.Adjust(k, x) -> a preset change after headroom and strength, P.Lift(k) -> that share (0 - 1.5),
--         P.Room(), P.Strength() (0.5 - 1.5), P.BloomCut() (1 or 1.25) (Your setup),
--         P.LooksOf(id) -> one preset's settings (named), P.IsOn(id), P.Set(id, on), P.Changed(),
--         P.AllOn(), P.SetAll(on) (the main switch), P.RowOn(id, key), P.SetRow(id, key, on) (one setting),
--         P.KeyOf(look) (shape string), P.MakeOwn(look) -> the player's copy, P.OwnedBy(look),
--         P.GROUPS, P.GroupOn(group), P.SetGroup(group, on) (parts of a preset),
--         P.HereKey(env), P.SetHere(env), P.Here(), P.Scale([key]), P.SetScale(key, s) (strength here); internal message PRESETS after a switch
local ADDON, ns = ...
local L = ns.L
local P = {}
ns.Presets = P

-- Data -----------------------------------------------------------------------------------------
-- Same shape as a Look (where / when / values / stack). Values are always changes from the baseline.
local function zones(list, values, when, stack)
  local out = {}
  for _, id in ipairs(list) do
    out[#out + 1] = { where = { "zone:" .. id }, when = when, values = values, stack = stack, group = "zones",
                    sky = when and true or nil }   -- the only When here is a time of day
  end
  return out
end

-- Caves (step E, Dukul 2026-12-02): a group of Recommended, off until the player switches it on.
-- Extra light in caves and mines, on top of whatever counts there
-- (Recommended's indoors included: a cave then gets about Gamma +0.25, Brightness +4, Contrast -2).
-- Forever reports a cave as a subzone of its zone, and Where matches the subzone by its name, which
-- differs per language: so { zone map ID, area ID } here, and the name from C_Map.GetAreaInfo in the
-- player's language when the list is built. An area the client does not know is left out.
-- Not in it: Alterac Valley's caves (a battleground: an instance, no subzones there) and Blackrock
-- Mountain (a lit hub, not a dark cave). Zephras Isle (Nightclaw Cavern 16720, Thendal Cave 16673)
-- and Ruins of Gilneas (Emberstone Mine 16762) wait for their map IDs (Dukul probes them).
local CAVES = {
  { 1416, 1683 }, { 1416, 277 },                    -- Alterac Mountains: Growless Cave, The Foothill Caverns
  { 1417, 1837 },                                   -- Arathi Highlands: Witherbark Caverns
  { 1440, 432 },                                    -- Ashenvale: The Dor'Danil Barrow Den
  { 1447, 3140 },                                   -- Azshara: Scalebeard's Cave
  { 1418, 347 },                                    -- Badlands: Dustbelch Grotto
  { 1426, 135 }, { 1426, 136 },                     -- Dun Morogh: Frostmane Hold, The Grizzled Den
  { 1411, 365 }, { 1411, 371 }, { 1411, 817 },      -- Durotar: Burning Blade Coven, Dustwind Cave, Skull Rock
  { 1445, 499 }, { 1445, 2158 }, { 1445, 509 },     -- Dustwallow Marsh: Darkmist Cavern, Emberstrife's Den, The Den of Flame
  { 1423, 2626 }, { 1423, 2261 },                   -- Eastern Plaguelands: Terrorweb Tunnel, The Undercroft
  { 1429, 34 }, { 1429, 57 }, { 1429, 54 },         -- Elwynn Forest: Echo Ridge, Fargodeep, Jasperlode Mine
  { 1448, 1768 }, { 1448, 1770 }, { 1448, 1769 },   -- Felwood: Irontree Cavern, Shadow Hold, Timbermaw Hold
  { 1444, 3117 },                                   -- Feralas: Shalzaru's Lair
  { 1424, 288 },                                    -- Hillsbrad Foothills: Azurelode Mine
  { 1432, 149 },                                    -- Loch Modan: Silver Stream Mine
  { 1450, 2363 },                                   -- Moonglade: Stormrage Barrow Dens
  { 1412, 360 },                                    -- Mulgore: The Venture Co. Mine
  { 1433, 98 },                                     -- Redridge Mountains: Rethban Caverns
  { 1427, 1957 },                                   -- Searing Gorge: Blackchar Cave
  { 1421, 213 }, { 1421, 928 },                     -- Silverpine Forest: Deep Elem Mine, North Tide's Hollow
  { 1442, 3157 }, { 1442, 2160 },                   -- Stonetalon Mountains: Boulderslide Cavern, Windshear Mine
  { 1434, 310 },                                    -- Stranglethorn Vale: Crystalvein Mine
  { 1435, 1777 }, { 1435, 1817 },                   -- Swamp of Sorrows: Itharius's Cave, Stagalbog Cave
  { 1446, 982 }, { 1446, 986 },                     -- Tanaris: The Noxious Lair, Zalashji's Den
  { 1438, 262 }, { 1438, 257 },                     -- Teldrassil: Ban'ethil Barrow Den, Shadowthread Cave
  { 1413, 381 },                                    -- The Barrens: Boulder Lode Mine
  { 1420, 158 }, { 1420, 155 },                     -- Tirisfal Glades: Agamand Family Crypt, Night Web's Hollow
  { 1422, 198 },                                    -- Western Plaguelands: The Weeping Cave
  { 1436, 111 },                                    -- Westfall: Jangolode Mine
  { 1452, 2254 },                                   -- Winterspring: Ban'Thallow Barrow Den
}
local CAVE_VALUES = { gamma = 0.15, brightness = 2, contrast = -2 }

local function caves(looks)
  for _, c in ipairs(CAVES) do
    local info = C_Map.GetAreaInfo and C_Map.GetAreaInfo(c[2])
    local name = type(info) == "table" and info.name or info   -- a name string (or a table on some builds)
    if type(name) == "string" and name ~= "" then
      looks[#looks + 1] = { where = { "sub:" .. c[1] .. ":" .. name }, values = CAVE_VALUES, stack = true,
                            area = c[2], group = "caves" }
    end
  end
end

-- sky = true: counts only under the open sky (S.UnderSky; Dukul, 1.4.0): night does not darken an inn
-- or a dungeon. A player's own copy has no such flag and counts everywhere.
local function recommended()
  local looks = {
    -- Everywhere (all add on top)
    { when = { "time:night" }, stack = true, sky = true, values = { gamma = 0.20, contrast = 2, bloom = -0.20 }, group = "time" },
    { when = { "time:dusk" }, stack = true, sky = true, values = { gamma = 0.08, bloom = -0.10 }, group = "time" },
    { when = { "time:dawn" }, stack = true, sky = true, values = { gamma = 0.08, bloom = -0.10 }, group = "time" },
    -- Snow glare (Siveon's idea, 1.4.1): less Bloom and Contrast, scaled by how heavy the snow is
    -- (S.WeatherShare: full from intensity 0.8). Only under the open sky, as the times of day.
    { when = { "weather:snow" }, stack = true, sky = true, values = { contrast = -3, bloom = -0.20 }, group = "weather" },
    { when = { "indoors" }, stack = true, values = { gamma = 0.10, brightness = 2 }, group = "indoors" },
    -- one per instance type, so Simple shows each under All dungeons / All raids (step D)
    { where = { "itype:party" }, stack = true, values = { gamma = 0.15, brightness = 2 }, group = "dungeons" },
    { where = { "itype:raid" }, stack = true, values = { gamma = 0.15, brightness = 2 }, group = "dungeons" },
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
  caves(looks)
  return looks
end

ns.PRESETS = {
  recommended = { nameKey = "PRE_RECOMMENDED", tipKey = "PRE_RECOMMENDED_TIP", noteKey = "PRE_REC_NOTE", build = recommended },
}

-- Groups (Dukul, 2026-12-02): parts of a preset switched on / off in one go (the Presets tab: switches
-- in Simple mode, the list's sections in Advanced). In list order, broad to narrow. db.presetGroups
-- [group] holds a choice only where it differs from the default (Caves is off until switched on).
P.GROUPS = {
  { id = "time", nameKey = "PRE_G_TIME" },
  { id = "weather", nameKey = "LE_WEATHER" },
  { id = "zones", nameKey = "PRE_G_ZONES" },
  { id = "indoors", nameKey = "INDOORS" },
  { id = "caves", nameKey = "PRE_G_CAVES", off = true },
  { id = "dungeons", nameKey = "PRE_G_DUNGEONS" },
}
local GROUP_OFF = {}
for _, g in ipairs(P.GROUPS) do GROUP_OFF[g.id] = g.off and true or false end

-- Try a report (1.4.0, Core/TryReport.lua): while P.override is set, the presets read the reported
-- choices from it instead of the player's own ({ presets, groups, off, scale, all, headroom, strength, bloom })
P.override = nil

function P.GroupOn(gid)
  if not gid then return true end
  local t = P.override and P.override.groups or (ns.db and ns.db.presetGroups)
  local v = t and t[gid]
  if v == nil then return not GROUP_OFF[gid] end
  return v and true or false
end

function P.SetGroup(gid, on)
  ns.db.presetGroups = ns.db.presetGroups or {}
  on = on and true or false
  -- only a choice that differs from the default is stored (not "x and on or nil": on = false gave nil)
  if on == not GROUP_OFF[gid] then ns.db.presetGroups[gid] = nil else ns.db.presetGroups[gid] = on end
  if not next(ns.db.presetGroups) then ns.db.presetGroups = nil end
  P.Changed()
  if ns.Detect and ns.Detect.Evaluate then ns.Detect.Evaluate("edit") end
  ns.Fire("PRESETS")
end
ns.PRESET_ORDER = { "recommended" }

-- Names ----------------------------------------------------------------------------------------
-- "Recommended: Duskwood at night". Made when the list is built (after login: map names need C_Map).
local function zoneName(id)
  local info = C_Map.GetMapInfo(tonumber(id) or 0)
  return info and info.name or tostring(id)
end

local function label(look)
  local sub = look.where and look.where[1] and look.where[1]:match("^sub:%d+:(.+)$")
  if sub then return sub end   -- a cave: its name in the player's language
  local zone = look.where and look.where[1] and look.where[1]:match("^zone:(%d+)$")
  local itype = look.where and look.where[1] and look.where[1]:match("^itype:(%a+)$")
  local time, indoors, wx
  for _, s in ipairs(look.when or {}) do
    time = time or s:match("^time:(%a+)$")
    wx = wx or s:match("^weather:(%a+)$")
    if s == "indoors" then indoors = true end
  end
  if zone then
    local n = zoneName(zone)
    if time then return L["SP_AT_" .. time:upper()]:format(n) end
    return n
  end
  if itype then return L["ITYPE_" .. itype:upper()] end   -- "All dungeons" / "All raids", as in Places
  if indoors then return L["INDOORS"] end
  if wx then return L["WX_" .. wx:upper()] end
  if time then return L["PERIOD_" .. time:upper()] end
  return L["EVERYWHERE"]
end

-- A setting's shape as one string: its active Where and When entries, sorted ("zone:1421|time:night").
-- The same for a preset setting and a player's one of the same place and conditions.
function P.KeyOf(look)
  local w, n = {}, {}
  for _, s in ipairs(look.where or {}) do if s:sub(1, 1) ~= "~" then w[#w + 1] = s end end
  for _, s in ipairs(look.when or {}) do if s:sub(1, 1) ~= "~" then n[#n + 1] = s end end
  table.sort(w)
  table.sort(n)
  return table.concat(w, ",") .. "|" .. table.concat(n, ",")
end

-- The list ----------------------------------------------------------------------------------------
local cache          -- the settings of the presets that are on, in PRESET_ORDER
local named = {}     -- id -> that preset's settings with names (built once; the tab lists them when off)

function P.IsOn(id)
  if P.override then return P.override.presets[id] and true or false end
  return ns.db and ns.db.presets and ns.db.presets[id] and true or false
end

-- One preset's settings, named ("Recommended: Duskwood"), look.label = the part after the colon
function P.LooksOf(id)
  if named[id] then return named[id] end
  local pre = ns.PRESETS[id]
  if not pre then return {} end
  local pname, list = L[pre.nameKey], pre.build()
  for _, look in ipairs(list) do
    look.preset = id
    look.key = P.KeyOf(look)   -- C2: the row switch; D: the player's setting of the same shape
    look.label = label(look)
    look.name = pname .. ": " .. look.label
  end
  named[id] = list
  return list
end

function P.AllOn()
  if P.override then return P.override.all ~= false end
  return not (ns.cfg and ns.cfg.presetsOn == false)
end

function P.Looks()
  if cache then return cache end
  cache = {}
  if not P.AllOn() then return cache end   -- the main switch is off
  for _, id in ipairs(ns.PRESET_ORDER) do
    if ns.PRESETS[id] and P.IsOn(id) then
      for _, look in ipairs(P.LooksOf(id)) do
        if P.RowOn(id, look.key) and P.GroupOn(look.group) then cache[#cache + 1] = look end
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
  local all = P.override and P.override.off or (ns.db and ns.db.presetOff)
  local off = all and all[id]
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

-- The player's own setting with the same shape as preset setting `look` (on, changes, not fixed
-- values), or nil: the Presets list greys the row then ("replaced by yours"; Dukul). Nothing is stored,
-- so deleting the copy brings the preset back by itself.
function P.OwnedBy(look)
  local key = look.key or P.KeyOf(look)
  for _, l in ipairs(ns.Resolver.ActiveStyle().looks) do
    if l.on ~= false and not l.absolute and l.values and next(l.values) and not ns.Situations.Paused(l)
       and P.KeyOf(l) == key then return l end
  end
  return nil
end

-- The question before Make it my own; a sky setting's copy counts in more places, so it says that
function P.OwnQuestion(look)
  local q = L["PRE_OWN_Q"]:format(look.name or "?")
  return look.sky and (q .. "\n\n" .. L["PRE_OWN_SKY"]) or q
end

-- Make it my own (step D): copy a preset setting into the active Style as an ordinary setting, with
-- the values the player gets now (after headroom). A setting of theirs with the same shape (Global,
-- not fixed values) gets only the values it lacks. Returns the player's setting.
function P.MakeOwn(look)
  local style = ns.Resolver.ActiveStyle()
  local key, mine = P.KeyOf(look), nil
  for _, l in ipairs(style.looks) do
    if not l.absolute and ns.ScopeOf(l.scope) == "global" and not ns.Situations.Paused(l) and P.KeyOf(l) == key then
      mine = l break
    end
  end
  if not mine then
    local copy = function(t) local o = {} for i, v in ipairs(t or {}) do o[i] = v end return o end
    mine = { id = ns.NewID("l"), name = look.label or look.name, on = true, scope = { global = true },
             absolute = false, where = copy(look.where), when = copy(look.when), values = {},
             stack = look.stack or nil }
    style.looks[#style.looks + 1] = mine
  end
  mine.values = mine.values or {}
  for k, x in pairs(look.values or {}) do
    if mine.values[k] == nil then mine.values[k] = tonumber(ns.Channels.Format(k, P.Adjust(k, x))) end
  end
  if ns.Detect and ns.Detect.Evaluate then ns.Detect.Evaluate("edit") end
  return mine
end

-- The main switch: every preset on or off in one go; each keeps its own switch underneath
function P.SetAll(on)
  ns.cfg.presetsOn = on and true or false
  P.Changed()
  if ns.Detect and ns.Detect.Evaluate then ns.Detect.Evaluate("edit") end
  ns.Fire("PRESETS")
end

-- Strength here (D2; Siveon's idea, Dukul 2026-12-02): one number per zone or instance, -1 .. 1
-- (shown -100 % .. +100 %), that scales everything the presets add while you are there. 0 = as the
-- preset is; -1 = presets off here; +1 = twice. db.presetScale[key]; nothing stored at 0.
local hereKey
function P.HereKey(env)
  if not env then return nil end
  if env.instance then return "instance:" .. env.instance end
  return env.zone and ("zone:" .. env.zone) or nil
end
function P.SetHere(env) hereKey = P.HereKey(env) end   -- the resolver, every time it works out a place
function P.Here() return hereKey end
function P.Scale(key)
  key = key or hereKey
  local t = key and (P.override and P.override.scale or (ns.db and ns.db.presetScale))
  return t and tonumber(t[key]) or 0
end
-- Whole percent, rounded by size then signed (-0.05 is -0.0500000001: rounding down gave -6 %)
function P.Pct(s)
  s = tonumber(s) or 0
  local n = math.floor(math.abs(s) * 100 + 0.5)
  return s < 0 and -n or n
end

function P.SetScale(key, s)
  key = key or hereKey
  if not key then return end
  s = math.max(-100, math.min(100, P.Pct(s))) / 100
  if math.abs(s) < 0.001 then s = nil end
  ns.db.presetScale = ns.db.presetScale or {}
  ns.db.presetScale[key] = s
  if ns.Detect and ns.Detect.Evaluate then ns.Detect.Evaluate("edit") end
  ns.Fire("PRESETS")
end

-- Your setup (step G, Dukul 2026-12-03): the room and atmosphere / visibility scale every preset lift,
-- a dark room also deepens preset Bloom cuts (glare hurts adapted eyes). Rules of thumb, tuned from reports.
local ROOM = { dark = -0.2, dim = 0, bright = 0.2 }
local ROOM_BLOOM = { dark = 1.25 }
function P.Room()
  local r = ns.cfg and ns.cfg.presetRoom
  return ROOM[r] and r or "dim"
end
function P.Strength()
  if P.override and P.override.strength then return P.override.strength end
  local taste = math.max(-0.3, math.min(0.3, tonumber(ns.cfg and ns.cfg.presetTaste) or 0))
  return 1 + ROOM[P.Room()] + taste
end
function P.BloomCut()
  if P.override then return P.override.bloom or 1 end   -- reports from before Your setup have none
  return ROOM_BLOOM[P.Room()] or 1
end

-- Headroom -------------------------------------------------------------------------------------
-- share = 1 - (baseline - default) / span, 0 - 1. Gamma 1.0 / 0.4: 1.1 -> 75 %; Brightness 50 / 20: 55 -> 75 %.
local HEAD = { gamma = { def = 1.0, span = 0.4 }, brightness = { def = 50, span = 20 } }

function P.Lift(k)
  local h = HEAD[k]
  if not h then return 1 end
  local o = P.override
  local s = P.Strength()
  local head
  if o and o.headroom ~= nil then head = o.headroom else head = ns.cfg and ns.cfg.presetHeadroom ~= false end
  if head then   -- always against your own baseline, a report's values included
    local b = ns.db and ns.db.baseline and tonumber(ns.db.baseline[k]) or h.def
    s = s * math.max(0, math.min(1, 1 - (b - h.def) / h.span))
  end
  return s
end

-- Rounded to the value's own step here, once (Dukul, 1.4.0: +0.10 at 75 % headroom is +0.075; the
-- screen took 1.175 and showed 1.18 while the sliders rounded the change first and showed 1.17)
local function round(k, x)
  local ch = ns.Channels.byKey[k]
  local m = 10 ^ ((ch and ch.decimals) or 0)
  local n = math.floor(math.abs(x) * m + 0.5 + 1e-9) / m
  return x < 0 and -n or n
end

function P.Adjust(k, x)
  if not x then return x end
  x = x * (1 + P.Scale())   -- strength here (D2): every value, lifts and lowering alike
  if x > 0 and HEAD[k] then x = x * P.Lift(k) end
  if x < 0 and k == "bloom" then x = x * P.BloomCut() end
  return round(k, x)
end
