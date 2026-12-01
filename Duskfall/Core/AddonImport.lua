-- Duskfall Core/AddonImport.lua: brings settings from other lighting addons into a new Style
-- "From <addon>" (Dukul, 2026-11-27). Only the player's own saved data is read, never the addons'
-- code. A saved-variables table only exists while its addon is enabled, so an import has to run
-- before that addon is turned off (UI/Conflict.lua offers it in its dialog).
--
-- Each source turns its data into plain entries:
--   { zone = name, sub = name or "", place = "outdoor" / "indoor" / "instance",
--     time = "dawn" / "day" / "dusk" / "night" or nil, g = gamma, b = brightness, c = contrast }
-- (fixed values; nil = not set). Also: mapID (tried before the name), everywhere = true (no place),
-- relative = true (g / b / c are already changes, as the starter Style's), zones = { { id, name } }
-- (one Look for several zones; the id first, then the name; those not found are skipped), keys = { "itype:party", ... } (places as they are),
-- label = the Look's name. A source's clarity (optional) is the new Style's. The shared part does the rest:
--   place     Subzone -> part of a zone, empty -> the zone (by name: Duskfall's places first, then
--             the game's map list); instance -> a dungeon Duskfall has been in (by name)
--   when      outdoor / indoor -> outdoors / indoors, the part of the day as it is
--   values    changes from the player's baseline (simple mode shows them), zero changes left out
-- Entries that match no place are skipped and named in chat.
--
-- Sources: iris (IrisDB.contexts["Zone|Subzone|outdoor/indoor/instance|dawn/day/dusk/night"] =
-- { g, b, c, n, last }); Forever Bright and NightLight (1.3.3, below). Add more in SOURCES. A source
-- may also give baseline() -> { gamma, brightness, contrast }: the player's own values as that addon
-- saved them before it changed anything; when Duskfall's baseline differs, the summary offers them.
-- Public: ns.AddonImport.For(folder) -> source or nil, .Available(src), .Run(src) -> style,
--         matched, skipped; .Use(style); .Report(style, matched, skipped)
local ADDON, ns = ...
local AI = {}
ns.AddonImport = AI

local PERIODS = { dawn = true, day = true, dusk = true, night = true }
local MAX_MAP = 3000   -- the map scan's upper id

local function round(v, places)
  local m = 10 ^ (places or 0)
  return math.floor(v * m + 0.5) / m
end

local function clamp(v, lo, hi)
  if v < lo then return lo elseif v > hi then return hi end
  return v
end

-- Forever Bright (1.3.3, Dukul; layout of ForeverBrightDB read 2026-11-28, its own data only):
-- a base look (preset, its own values, or "forever" = the player's own) plus Gamma boosts that add up:
-- night (outdoors only), indoors, dungeons, and per zone. Its clarity lifts Brightness and Contrast with
-- the Gamma. Each case is worked out here to the values it shows on screen, then saved as changes from
-- the player's own values (db.originals), so the Style looks as Forever Bright did.
local FB_PRESET = { soft = 1.15, classic = 1.25, sunlit = 1.40 }   -- Gamma; Brightness and Contrast 50
-- The zones Forever Bright brightens on its own until the player changes them: its English names
-- (the keys it saves the player's changes under) with the Classic map ids, which work in every
-- language (Dukul: always ids)
local FB_ZONES = {
  ["Duskwood"] = { 1431, 0.25 }, ["Deadwind Pass"] = { 1430, 0.25 }, ["Swamp of Sorrows"] = { 1435, 0.15 },   --noloc
  ["Felwood"] = { 1448, 0.20 }, ["Ashenvale"] = { 1440, 0.10 }, ["Darkshore"] = { 1439, 0.10 },   --noloc
  ["Teldrassil"] = { 1438, 0.10 }, ["Wetlands"] = { 1437, 0.10 }, ["Silverpine Forest"] = { 1421, 0.10 },   --noloc
  ["Tirisfal Glades"] = { 1420, 0.10 }, ["Burning Steppes"] = { 1428, 0.10 }, ["Blasted Lands"] = { 1419, 0.10 },   --noloc
  ["Moonglade"] = { 1450, 0.10 }, ["Western Plaguelands"] = { 1422, 0.10 },   --noloc
  ["Eastern Plaguelands"] = { 1423, 0.10 },   --noloc
}
local FB_KNEE, FB_CLAR_C, FB_CLAR_B = 1.6, 66, 27   -- Gamma above the knee counts half; clarity per 1.0 lift
local FB_CAP_C, FB_CAP_B, FB_INDOOR = 75, 70, 0.6  -- clarity caps; indoors it is gentler

local function fbOriginals(db)
  local o = type(db.originals) == "table" and db.originals or {}
  local g, b, c = tonumber(o.Gamma), tonumber(o.Brightness), tonumber(o.Contrast)   --noloc
  if g and b and c then return { gamma = g, brightness = b, contrast = c } end
end

-- What Forever Bright shows with this boost: Gamma, Brightness, Contrast
local function fbTone(db, own, boost, indoors)
  local g, b, c
  if db.preset == "forever" then g, b, c = own.gamma, own.brightness, own.contrast
  elseif FB_PRESET[db.preset] then g, b, c = FB_PRESET[db.preset], 50, 50
  else g, b, c = tonumber(db.gamma) or 1, tonumber(db.brightness) or 50, tonumber(db.contrast) or 50 end
  local ref = db.preset == "forever" and g or 1
  local k = clamp(tonumber(db.clarity) or 0, 0, 1) * (indoors and FB_INDOOR or 1)
  local gamma = g + boost
  if gamma > FB_KNEE then gamma = FB_KNEE + (gamma - FB_KNEE) * 0.5 end
  gamma = clamp(gamma, 0.3, math.min(tonumber(db.maxGamma) or 2.8, 2.8))
  local lift = math.max(0, gamma - ref)
  return gamma, clamp(b + lift * FB_CLAR_B * k, 0, math.max(b, FB_CAP_B)),
         clamp(c + lift * FB_CLAR_C * k, 0, math.max(c, FB_CAP_C))
end

local function boostOf(t)
  return type(t) == "table" and t.on ~= false and tonumber(t.boost) or 0
end

local function fbEntries()
  local db = rawget(_G, "ForeverBrightDB")   --noloc
  if type(db) ~= "table" then return nil end
  local own = fbOriginals(db) or ns.db.baseline
  if not own or not own.gamma then return nil end
  local night, indoor, dungeon = boostOf(db.night), boostOf(db.indoor), boostOf(db.dungeon)
  local out = {}
  local function add(e, boost, indoors)
    local g, b, c = fbTone(db, own, boost, indoors)
    e.relative, e.g, e.b, e.c = true, g - own.gamma, b - own.brightness, c - own.contrast
    out[#out + 1] = e
  end
  add({ everywhere = true }, 0)
  if night ~= 0 then add({ everywhere = true, place = "outdoor", time = "night" }, night) end
  if indoor ~= 0 then add({ everywhere = true, place = "indoor" }, indoor, true) end
  if dungeon ~= 0 then
    add({ keys = { "itype:party", "itype:raid", "itype:scenario" }, label = ns.L["AI_DUNGEONS"] }, dungeon, true)   --noloc
  end
  -- Zones, grouped by boost: its own list first, then the player's changes (0 = none)
  if db.zonesOn ~= false then
    local boosts, ids = {}, {}
    for name, z in pairs(FB_ZONES) do boosts[name], ids[name] = z[2], z[1] end
    for name, v in pairs(type(db.zones) == "table" and db.zones or {}) do boosts[name] = tonumber(v) end
    local groups, order = {}, {}
    for name, v in pairs(boosts) do
      v = v and round(v, 2) or 0
      if v ~= 0 then
        if not groups[v] then groups[v] = {} order[#order + 1] = v end
        table.insert(groups[v], { name = name, id = ids[name] })
      end
    end
    table.sort(order, function(a, b) return a > b end)
    for _, v in ipairs(order) do
      table.sort(groups[v], function(a, b) return a.name < b.name end)
      local label = ns.L["AI_ZONES"]:format((v > 0 and "+" or "") .. string.format("%.2f", v))
      add({ zones = groups[v], label = label }, v)
      if night ~= 0 then add({ zones = groups[v], label = label, place = "outdoor", time = "night" }, v + night) end
      if indoor ~= 0 then add({ zones = groups[v], label = label, place = "indoor" }, v + indoor, true) end
    end
  end
  return out
end

-- Graphics settings Forever Bright changed (its "Classic extras": ambient occlusion, shadows,
-- sharpening, weather). It puts them back only when the player unticks them in it, not when it is
-- turned off, so they stay changed (Dukul's test, 2026-12-01: shadows 5 -> 0, ambient occlusion
-- 4 -> 0). Its db.originals has the player's own values. Gamma, Brightness, Contrast and Bloom are
-- Duskfall's own business (the baseline), so not here.
local FB_TONE = { Gamma = true, Brightness = true, Contrast = true, bloomUserMult = true }   --noloc
local function sameValue(a, b)
  local x, y = tonumber(a), tonumber(b)
  if x and y then return math.abs(x - y) < 0.001 end
  return tostring(a) == tostring(b)
end
AI.SameValue = sameValue

local function fbGraphics()
  local db = rawget(_G, "ForeverBrightDB")   --noloc
  if type(db) ~= "table" or type(db.originals) ~= "table" then return nil end
  local out = {}
  for name, orig in pairs(db.originals) do
    if not FB_TONE[name] then
      local cur = GetCVar(name)
      if cur ~= nil and orig ~= nil and not sameValue(cur, orig) then
        out[#out + 1] = { cvar = name, orig = tostring(orig), now = tostring(cur) }
      end
    end
  end
  table.sort(out, function(a, b) return a.cvar < b.cvar end)
  return out
end

-- NightLight (1.3.3, Dukul; NightLightDB, per character): a day and a night Gamma the player picks by
-- hand. As Everywhere and Everywhere at night.
local function nlEntries()
  local db = rawget(_G, "NightLightDB")   --noloc
  if type(db) ~= "table" then return nil end
  local day, night = tonumber(db.day), tonumber(db.night)
  if not day and not night then return nil end
  local out = {}
  if day then out[#out + 1] = { everywhere = true, g = day } end
  if night then out[#out + 1] = { everywhere = true, time = "night", g = night } end
  return out
end

-- Sources ----------------------------------------------------------------------------------------
local SOURCES = {
  {
    folder = "Iris", name = "Iris",   --noloc
    entries = function()
      local db = rawget(_G, "IrisDB")   --noloc
      if type(db) ~= "table" or type(db.contexts) ~= "table" then return nil end
      local out = {}
      for key, e in pairs(db.contexts) do
        local zone, sub, place, time = tostring(key):match("^(.-)|(.-)|(.-)|(.-)$")
        if zone and type(e) == "table" then
          out[#out + 1] = { zone = zone, sub = sub, place = place, time = time,
                            g = tonumber(e.g), b = tonumber(e.b), c = tonumber(e.c) }
        end
      end
      return out
    end,
  },
  {
    folder = "ForeverBright", name = "Forever Bright",   --noloc
    entries = fbEntries, clarity = 0, graphics = fbGraphics,
    baseline = function()
      local db = rawget(_G, "ForeverBrightDB")   --noloc
      return type(db) == "table" and fbOriginals(db) or nil
    end,
  },
  { folder = "NightLight", name = "NightLight", entries = nlEntries, clarity = 0 },   --noloc
}

function AI.For(folder)
  for _, src in ipairs(SOURCES) do
    if src.folder == folder then return src end
  end
end

-- The first source whose data is loaded now (its addon is enabled), or nil.
function AI.FirstAvailable()
  for _, src in ipairs(SOURCES) do
    if AI.Available(src) then return src end
  end
end

function AI.Available(src)
  local list = src and src.entries()
  return list ~= nil and #list > 0
end

-- Places -----------------------------------------------------------------------------------------
local mapByName
local function zoneMap(name)
  -- Duskfall's own places first: those are the maps it really sees
  for key, p in pairs(ns.db.places or {}) do
    local id = key:match("^zone:(%d+)$")
    if id and p.name == name then return tonumber(id) end
  end
  if not mapByName then
    mapByName = {}
    local zoneType = Enum and Enum.UIMapType and Enum.UIMapType.Zone
    if C_Map and C_Map.GetMapInfo then
      for id = 1, MAX_MAP do
        local info = C_Map.GetMapInfo(id)
        if info and info.name and info.name ~= "" then
          local cur = mapByName[info.name]
          -- A zone map wins over a continent, dungeon floor or the like of the same name
          if not cur or (zoneType and info.mapType == zoneType and cur.type ~= zoneType) then
            mapByName[info.name] = { id = id, type = info.mapType }
          end
        end
      end
    end
  end
  local m = mapByName[name]
  return m and m.id
end

-- A part of a zone Duskfall has been in, by its name. One match: that one, whatever zone the other
-- addon named (Iris says "Undercity | Ruins of Lordaeron" where Duskfall sees Tirisfal Glades);
-- several: the one in zoneId, if any.
local function subKey(name, zoneId)
  local found, inZone, n = nil, nil, 0
  for key in pairs(ns.db.places or {}) do
    local z, s = key:match("^sub:(%d+):(.+)$")
    if s == name then
      n = n + 1
      found = key
      if zoneId and tonumber(z) == zoneId then inZone = key end
    end
  end
  if n == 1 then return found end
  return inZone
end

local function instanceKey(name)
  for key, p in pairs(ns.db.places or {}) do
    if key:match("^instance:") and p.name == name then return key end
  end
end

-- Import -----------------------------------------------------------------------------------------
-- A zone map by id, if this client has it as a zone
local function zoneById(id)
  local info = id and C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(id)
  if not info then return nil end
  local zoneType = Enum and Enum.UIMapType and Enum.UIMapType.Zone
  if zoneType and info.mapType ~= zoneType then return nil end
  return id
end

function AI.Run(src)
  local list = src and src.entries()
  if not list or #list == 0 then return nil, 0, {} end
  local base = ns.db.baseline or {}
  local st = ns.NewStyle(src.styleName or ns.L["AI_FROM"]:format(src.name))
  st.scope = { chars = {} }   -- not in use until the player says so
  if src.clarity then st.clarity = src.clarity end   -- 0: the values already hold it, or the addon had none
  local seen, matched, skipped = {}, 0, {}
  for _, e in ipairs(list) do
    local zone, sub, place, time = e.zone, e.sub or "", e.place, e.time
    local key
    if e.everywhere then
      key = false   -- no place: everywhere
    elseif e.keys then
      key = e.keys
    elseif e.zones then
      -- one Look for several zones: the ones found; the others are named once
      key = {}
      for _, z in ipairs(e.zones) do
        local id = zoneById(z.id) or zoneMap(z.name)
        if id then key[#key + 1] = "zone:" .. id
        elseif not seen["?" .. z.name] then
          seen["?" .. z.name] = true
          skipped[#skipped + 1] = z.name
        end
      end
      if #key == 0 then key = nil end
    elseif place == "instance" then
      key = instanceKey(zone)
    else
      local id = zoneById(e.mapID) or zoneMap(zone)
      if sub ~= "" then
        key = subKey(sub, id) or (id and ("sub:" .. id .. ":" .. sub))
      elseif id then
        key = "zone:" .. id
      end
    end
    local name = e.label or (e.everywhere and ns.L["EVERYWHERE"]) or (sub ~= "" and (sub .. ", " .. zone))
      or zone or "?"
    local where = type(key) == "table" and key or (key and { key }) or {}
    if key == nil then
      if not e.zones then skipped[#skipped + 1] = name end
    else
      local when = {}
      if PERIODS[time] then when[#when + 1] = "time:" .. time end
      if place == "indoor" then when[#when + 1] = "indoors" elseif place == "outdoor" then when[#when + 1] = "outdoors" end
      local values = {}
      if e.relative then
        if e.g and e.g ~= 0 then values.gamma = round(e.g, 2) end
        if e.b and e.b ~= 0 then values.brightness = round(e.b) end
        if e.c and e.c ~= 0 then values.contrast = round(e.c) end
      end
      -- Changes too small to see are left out (Dukul: Gamma below 0.03; the others round to whole numbers)
      if not e.relative and e.g and base.gamma then
        local d = round(e.g - base.gamma, 2)
        if math.abs(d) >= 0.03 then values.gamma = d end
      end
      if not e.relative and e.b and base.brightness then
        local d = round(e.b - base.brightness)
        if d ~= 0 then values.brightness = d end
      end
      if not e.relative and e.c and base.contrast then
        local d = round(e.c - base.contrast)
        if d ~= 0 then values.contrast = d end
      end
      local shapeKey = table.concat(where, ";") .. "|" .. table.concat(when, ",")
      if next(values) and not seen[shapeKey] then
        seen[shapeKey] = true
        matched = matched + 1
        local label = name
        if place == "indoor" then label = ns.L["AI_LOOK_INDOORS"]:format(label)
        elseif place == "outdoor" then label = ns.L["AI_LOOK_OUTDOORS"]:format(label) end
        if PERIODS[time] then label = ns.L["AI_LOOK_TIME"]:format(label, ns.L["PERIOD_" .. time:upper()]) end
        st.looks[#st.looks + 1] = { id = ns.NewID("l"), name = label, on = true, scope = { global = true },
          absolute = false, where = where, when = when, values = values }
      end
    end
  end
  if matched == 0 then return nil, 0, skipped end
  table.insert(ns.db.styles, st)
  AI.NoteGraphics(src, false)
  -- The player's own values as the other addon saved them, when Duskfall's baseline differs (it was
  -- taken while that addon was already changing the screen)
  local own = src.baseline and src.baseline()
  if own and (math.abs(own.gamma - (base.gamma or own.gamma)) >= 0.03
              or math.abs(own.brightness - (base.brightness or own.brightness)) >= 1
              or math.abs(own.contrast - (base.contrast or own.contrast)) >= 1) then
    return st, matched, skipped, own
  end
  return st, matched, skipped
end

-- Duskfall's baseline from the other addon's record of the player's own values (Bloom stays)
local function useOwn(own)
  local b = ns.db.baseline
  if not b then return end
  b.gamma = clamp(own.gamma, 0.3, 2.8)
  b.brightness = clamp(own.brightness, 0, 100)
  b.contrast = clamp(own.contrast, 0, 100)
  ns.Detect.ClearHolds()
  ns.Detect.state.target = nil
  ns.Detect.Evaluate("baseline")
  ns.Fire("BASELINE")
  ns.Print(ns.L["AI_BASE_DONE"])
end

-- Use st as picking it on the Styles tab does (UI/SimpleStyles.lua ns.UseStyle: for this
-- character when characters have their own Styles, else for every character).
function AI.Use(st)
  if ns.UseStyle then ns.UseStyle(st) return end
  for _, o in ipairs(ns.db.styles) do
    if o ~= st and ns.UI.ScopeIsGlobal(o.scope, true) then o.scope = { chars = {} } end
  end
  st.scope = { global = true }
  ns.Detect.state.target = nil
  ns.Detect.Evaluate("style")
end

-- Chat summary, then "Use it now?".
function AI.Report(st, matched, skipped, from, own)
  if not st then
    if #skipped > 0 then
      ns.Print(ns.L["AI_NOTHING_MATCHED_LIST"], from or ns.L["AI_OTHER_ADDON"], table.concat(skipped, "; "))
    else
      ns.Print(ns.L["AI_NOTHING_MATCHED"], from or ns.L["AI_OTHER_ADDON"])
    end
    return
  end
  if matched == 1 then ns.Print(ns.L["AI_IMPORTED_ONE"], st.name)
  else ns.Print(ns.L["AI_IMPORTED_MANY"], matched, st.name) end
  if #skipped > 0 then ns.Print(ns.L["AI_SKIPPED"], table.concat(skipped, "; ")) end
  -- The other addon changed graphics settings too (Dukul: tell people)
  local g = ns.db.gfxRestore
  if g and g.from == from and not g.auto then
    ns.Print(ns.L["AI_GFX_WARN"], from, AI.GraphicsLabels(g.list))
  end
  local function askUse()
    ns.UI.Confirm(ns.L["AI_USE_NOW"]:format(st.name), function() AI.Use(st) end)
  end
  if not own then askUse() return end
  local base = ns.db.baseline or {}
  ns.UI.Confirm(ns.L["AI_BASE_ASK"]:format(from or ns.L["AI_OTHER_ADDON"],
      string.format("%.2f", base.gamma or 0), round(base.brightness or 0), round(base.contrast or 0),
      string.format("%.2f", own.gamma), round(own.brightness), round(own.contrast)),
    function() useOwn(own) askUse() end, askUse)
end

-- Starter Style (Dukul, 2026-11-27): our own values for places that are too dark, as changes from
-- the player's baseline. Placeholders until Dukul has tuned them in the game. Map ids are the
-- Classic ones; the name is the fallback.
local DARK = { g = 0.15, b = 4, c = 3 }
local NIGHT = { g = 0.08, b = 2, c = 1 }
local STARTER = {
  name = ns.L["AI_STARTER"], styleName = ns.L["AI_DARK_PLACES"],
  entries = function()
    local out = {}
    -- English names are only the fallback when a map id is missing (ids work in every language)
    for _, z in ipairs({ { 1431, "Duskwood" }, { 1430, "Deadwind Pass" }, { 1448, "Felwood" },   --noloc
                         { 1435, "Swamp of Sorrows" } }) do   --noloc
      out[#out + 1] = { mapID = z[1], zone = z[2], relative = true, g = DARK.g, b = DARK.b, c = DARK.c }
    end
    out[#out + 1] = { everywhere = true, time = "night", relative = true, g = NIGHT.g, b = NIGHT.b, c = NIGHT.c }
    return out
  end,
}

-- Adds the starter Style. ask = true: then "Use it now?"; false: use it at once (the welcome's switch).
function AI.AddStarter(ask)
  local st, matched, skipped = AI.Run(STARTER)
  if not st then
    ns.Print(ns.L["AI_STARTER_NONE"])
    return
  end
  if ask then
    AI.Report(st, matched, skipped, STARTER.name)
  else
    AI.Use(st)
    ns.Print(ns.L["AI_STARTER_USED"], st.name)
    if #skipped > 0 then ns.Print(ns.L["AI_SKIPPED"], table.concat(skipped, "; ")) end
  end
  return st
end

-- Import, then turn the addon off: the interface reloads, so the summary comes after it.
function AI.RunBeforeReload(src)
  local st, matched, skipped, own = AI.Run(src)
  ns.db.addonImported = { id = st and st.id, matched = matched, skipped = skipped, from = src.name, own = own }
  AI.NoteGraphics(src, true)
end

-- Graphics settings another addon changed (1.3.3, Dukul) -----------------------------------------
-- The other addon's own record of the player's values is only readable while it is on, so it is
-- noted at import (or when Duskfall's dialog turns it off). At the first login with that addon off,
-- every setting that still holds the addon's value goes back: at once when Duskfall's button turned
-- it off (its dialog says so), else after asking. A setting the player changed since is left alone.
local GFX_LABEL = {
  graphicsShadowQuality = "AI_GFX_SHADOWS", raidGraphicsShadowQuality = "AI_GFX_SHADOWS",   --noloc
  graphicsSSAO = "AI_GFX_SSAO", raidGraphicsSSAO = "AI_GFX_SSAO",   --noloc
  ResampleAlwaysSharpen = "AI_GFX_SHARPEN", ResampleQuality = "AI_GFX_SHARPEN",   --noloc
  ResampleSharpness = "AI_GFX_SHARPEN", weatherDensity = "AI_GFX_WEATHER",   --noloc
}

function AI.GraphicsLabels(list)
  local out, seen = {}, {}
  for _, e in ipairs(list or {}) do
    local key = GFX_LABEL[e.cvar]
    local text = key and ns.L[key] or e.cvar
    if not seen[text] then
      seen[text] = true
      out[#out + 1] = text
    end
  end
  return table.concat(out, ns.L["KH_SEP"])
end

-- What src changed, or nil (the addon is off, or changed nothing)
function AI.GraphicsChanged(src)
  local list = src and src.graphics and src.graphics()
  if list and #list > 0 then return list end
end

-- Note it for the next login without the addon. auto = put back without asking.
function AI.NoteGraphics(src, auto)
  local list = AI.GraphicsChanged(src)
  if list then
    ns.db.gfxRestore = { from = src.name, folder = src.folder, auto = auto and true or false, list = list }
  elseif auto and ns.db.gfxRestore and ns.db.gfxRestore.folder == (src and src.folder) then
    ns.db.gfxRestore.auto = true
  end
end

ns.Listen("ENABLE", function()
  local g = ns.db and ns.db.gfxRestore
  if not g then return end
  if C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded(g.folder) then return end   -- still on
  ns.db.gfxRestore = nil
  local left = {}
  for _, e in ipairs(g.list or {}) do
    if sameValue(GetCVar(e.cvar), e.now) then left[#left + 1] = e end
  end
  if #left == 0 then return end
  local function putBack()
    for _, e in ipairs(left) do pcall(SetCVar, e.cvar, e.orig) end
    ns.Print(ns.L["AI_GFX_DONE"], g.from, AI.GraphicsLabels(left))
  end
  if g.auto then
    C_Timer.After(2, putBack)
  else
    C_Timer.After(5, function() ns.UI.Confirm(ns.L["AI_GFX_ASK"]:format(g.from, AI.GraphicsLabels(left)), putBack) end)
  end
end)

ns.Listen("ENABLE", function()
  local pending = ns.db and ns.db.addonImported
  if not pending then return end
  ns.db.addonImported = nil
  local st
  for _, o in ipairs(ns.db.styles) do if o.id == pending.id then st = o end end
  C_Timer.After(3, function() AI.Report(st, pending.matched or 0, pending.skipped or {}, pending.from, pending.own)
  end)
end)
