-- Duskfall Situations.lua: what the player's surroundings are right now (the env snapshot),
-- whether a situation string matches it, and place discovery.
--
-- Where (any one must match; no active Where = everywhere):
--   "zone:<mapID>"            zone-level map, or the best map itself
--   "sub:<mapID>:<name>"      that zone + GetSubZoneText(), or the minimap's name for a building without one (client language)
--   "instance:<instanceID>"   select(8, GetInstanceInfo())
--   "itype:<party|raid|pvp|arena|scenario>"
-- When (all must match):
--   indoors, outdoors, resting, combat, mounted, swimming, underwater, ghost, torch, fishing, camping, weather,
--   "time:<dawn|day|dusk|night>", "time:HH:MM-HH:MM" (may wrap past midnight),
--   "weather:<rain|snow|sand|other>"
-- "~" in front = switched off (kept, never matched). "!" in front of a When = negated.
--
-- Inside a dungeon C_Map.GetBestMapForUnit returns nil and the subzone is "" (A7, 2026-11-25):
-- instances match by instance / itype only.
--
-- Public: S.Snapshot(), S.LookWhere(look, env), S.LookWhen(look, env), S.Period(hour),
--         S.Discover(env), S.PlaceKey(kind, env), S.PlaceName(kind, env), S.FLAGS, S.WHERE_SCORE
local ADDON, ns = ...
local S = {}
ns.Situations = S

S.WHERE_SCORE = { sub = 4, zone = 3, instance = 2, itype = 1 }

local ZONE_TYPE = (Enum and Enum.UIMapType and Enum.UIMapType.Zone) or 3

-- Walk a map up to its zone (dungeon, micro and orphan maps sit below it).
local function zoneOf(mapID)
  local id, guard = mapID, 0
  while id and guard < 10 do
    local info = C_Map.GetMapInfo(id)
    if not info then return mapID end
    if info.mapType <= ZONE_TYPE or not info.parentMapID or info.parentMapID == 0 then return id end
    id = info.parentMapID
    guard = guard + 1
  end
  return mapID
end

local function mapName(id)
  local info = id and C_Map.GetMapInfo(id)
  return info and info.name or nil
end

local function clock()
  if ns.cfg and ns.cfg.clock == "local" then
    local t = date("*t")
    return t.hour, t.min
  end
  local h, m = GetGameTime()
  return h or 12, m or 0
end
S.Clock = clock   -- hour, minute (game or local time, as Settings says)

function S.Period(hour)
  local b = (ns.cfg and ns.cfg.buckets) or ns.DEFAULTS.buckets
  if hour >= b.night or hour < b.dawn then return "night" end
  if hour < b.day then return "dawn" end
  if hour < b.dusk then return "day" end
  return "dusk"
end

-- Places the game calls outdoors though they are underground: they count as indoors (Dukul, 1.3.0).
-- Undercity (map 1458) is flagged outdoors, which is why you can mount there (probe: IsIndoors()
-- false, IsOutdoors() true in the Trade Quarter). The Ruins of Lordaeron above are Tirisfal's.
-- Ironforge (map 1455) too: under the mountain, but the game says outdoors (Dukul, 2026-11-28).
local UNDERGROUND = { [1458] = true, [1455] = true }

-- Torch (1.3.2): the buff of Night Watchman's Torch (item 280612), not an equipped item. Spell IDs
-- from Night Watch Torch's notes (facts only; its code is All rights reserved), not seen by us yet.
local TORCH_BUFFS = { 1309410, 1321139 }
local function hasTorch()
  local get = C_UnitAuras and C_UnitAuras.GetPlayerAuraBySpellID
  if not get then return false end
  for _, id in ipairs(TORCH_BUFFS) do
    if get(id) then return true end
  end
  return false
end

-- Fishing (1.4.0, Dukul's probe): UnitChannelInfo("player") gives spell 7620 "Fishing", icon 136245,
-- a 30 s channel. Any rank by ID or by its icon (names differ per language). Held FISH_HOLD seconds
-- after the cast ends, so the screen does not flicker between casts.
local FISHING = { [7620] = true, [7731] = true, [7732] = true, [18248] = true }
local FISH_ICON, FISH_HOLD = 136245, 10
local fishSeen = nil
local function isFishing()
  if UnitChannelInfo then
    local name, _, icon, _, _, _, _, spellID = UnitChannelInfo("player")
    if name and (FISHING[spellID or 0] or icon == FISH_ICON) then fishSeen = GetTime() return true end
  end
  return fishSeen ~= nil and GetTime() - fishSeen < FISH_HOLD
end

-- Camping (1.4.0, Dukul's probes): the buff "Welcoming Campfire" (1229739), which the game gives after
-- sitting by a campfire for 5 s, so walking past does not count. "Campfire Nearby" (1283391) is only near one.
local CAMP_BUFF = 1229739
local function isCamping()
  local get = C_UnitAuras and C_UnitAuras.GetPlayerAuraBySpellID
  return (get and get(CAMP_BUFF)) and true or false
end

-- Weather (1.3.2): C_Weather.GetCurrentWeather() -> { type, intensity }; clear = 0, 0 (seen by Dukul).
-- Types 1-4 from Night Watch Torch's notes, not seen by us yet. It counts while intensity > 0.
-- The game reports no fog: mist and shade are not weather.
S.WEATHER = { "rain", "snow", "sand", "other" }
local WEATHER_OF = { [1] = "rain", [2] = "snow", [3] = "sand", [4] = "other" }
-- Returns the kind and the intensity (a float, 0.85 seen in Stormwind rain; 1.4.0 scales "Adds on top").
local function weatherNow()
  local w = C_Weather and C_Weather.GetCurrentWeather and C_Weather.GetCurrentWeather()
  local i = type(w) == "table" and tonumber(w.intensity) or 0
  if type(w) ~= "table" or not w.type or i <= 0 then return nil, 0 end
  return WEATHER_OF[w.type] or (w.type ~= 0 and "other" or nil), i
end

-- A subzone named like its zone is no part of it: the game gives unnamed spots the city's own name
-- (Ironforge, 2026-11-28: GetSubZoneText() "Ironforge" in the Commons, "Vault of Ironforge" in the
-- bank). Such a spot counts as the zone alone. Core.lua's v4 migration moves old settings for it.
local function sameName(a, b)
  if not a or not b then return false end
  return a:lower():gsub("^%s+", ""):gsub("%s+$", "") == b:lower():gsub("^%s+", ""):gsub("%s+$", "")
end
S.SameName = sameName

function S.Snapshot()
  local env = {}
  local iname, itype, _, _, _, _, _, instID = GetInstanceInfo()
  if itype and itype ~= "none" then
    env.instance, env.itype, env.instanceName = instID, itype, iname
  end
  local best = C_Map.GetBestMapForUnit("player")
  env.map = best
  env.zone = best and zoneOf(best) or nil
  env.zoneName = mapName(env.zone) or GetRealZoneText()
  local sub = GetSubZoneText()
  if sub and sub ~= "" and not sameName(sub, env.zoneName) and not sameName(sub, GetZoneText()) then env.sub = sub end
  -- Some buildings have a name only on the minimap (1.4.0, Dukul's probe: in Lion's Pride Inn the subzone
  -- is "", while the minimap, GetZoneText and GetRealZoneText all say "Lion's Pride Inn"). So with no
  -- subzone, indoors and not in an instance, the minimap's name is the part; compared with the map's
  -- own zone name only. Indoors only: at a zone's edge the text can be the next zone's name.
  if (not sub or sub == "") and not env.instance and env.zone and IsIndoors() and GetMinimapZoneText then
    local mini = GetMinimapZoneText()
    if mini and mini ~= "" and not sameName(mini, env.zoneName) then env.sub = mini end
  end
  env.indoors = (IsIndoors() or UNDERGROUND[best or 0] or UNDERGROUND[env.zone or 0]) and true or false
  env.resting = IsResting() and true or false
  env.combat = ns.inCombat and true or false
  env.mounted = IsMounted() and true or false
  env.swimming = IsSwimming() and true or false
  env.underwater = (IsSubmerged and IsSubmerged()) and true or false
  env.ghost = UnitIsGhost("player") and true or false
  env.torch = hasTorch()
  env.fishing = isFishing()
  env.camping = isCamping()
  env.weather, env.wxIntensity = weatherNow()   -- "rain" / "snow" / "sand" / "other", or nil (clear); 0 - 1
  env.hour, env.min = clock()
  env.period = S.Period(env.hour)
  return env
end

-- Where -----------------------------------------------------------------------------------------
local function whereScore(str, env)
  local kind, rest = str:match("^(%a+):(.+)$")
  if kind == "zone" then
    local id = tonumber(rest)
    if id and (id == env.zone or id == env.map) then return S.WHERE_SCORE.zone end
  elseif kind == "sub" then
    local id, name = rest:match("^(%d+):(.+)$")
    if id and env.sub and tonumber(id) == env.zone and name == env.sub then return S.WHERE_SCORE.sub end
  elseif kind == "instance" then
    if env.instance and tonumber(rest) == env.instance then return S.WHERE_SCORE.instance end
  elseif kind == "itype" then
    if env.itype and rest == env.itype then return S.WHERE_SCORE.itype end
  end
  return nil
end

S.WhereScore = whereScore   -- one Where entry here: its score, or nil (the Look editor's now dots)

-- The best score of the Look's Where list, 0 when the list is empty (everywhere), nil = no match.
-- Places listed but all switched off: no match, the Look pauses (1.4.1, Dukul; it counted everywhere,
-- the opposite of what switching the only place off means).
function S.LookWhere(look, env)
  local any, best = false, nil
  if look.where and #look.where > 0 then any = true end
  for _, s in ipairs(look.where or {}) do
    if s:sub(1, 1) ~= "~" then
      any = true
      local sc = whereScore(s, env)
      if sc and (not best or sc > best) then best = sc end
    end
  end
  if not any then return 0 end
  return best   -- nil also when every place is switched off
end

-- Places listed but every one switched off: the Look is paused (S.LookWhere never matches). Checks that
-- group Looks by shape skip these, or a paused Look passes for an Everywhere one (1.4.1, Dukul).
function S.Paused(look)
  if not look.where or #look.where == 0 then return false end
  for _, s in ipairs(look.where) do
    if s:sub(1, 1) ~= "~" then return false end
  end
  return true
end

-- When ------------------------------------------------------------------------------------------
S.FLAGS = {
  indoors    = function(env) return env.indoors end,
  outdoors   = function(env) return not env.indoors end,
  resting    = function(env) return env.resting end,
  combat     = function(env) return env.combat end,
  mounted    = function(env) return env.mounted end,
  swimming   = function(env) return env.swimming end,
  underwater = function(env) return env.underwater end,
  ghost      = function(env) return env.ghost end,
  torch      = function(env) return env.torch end,
  fishing    = function(env) return env.fishing end,   -- 1.4.0
  camping    = function(env) return env.camping end,   -- 1.4.0
  weather    = function(env) return env.weather ~= nil end,   -- any bad weather
}
local WEATHER_KIND = {}
for _, w in ipairs(S.WEATHER) do WEATHER_KIND[w] = true end

local function matchTime(rest, env)
  local h1, m1, h2, m2 = rest:match("^(%d+):(%d+)%-(%d+):(%d+)$")
  if h1 then
    local now = env.hour * 60 + env.min
    local a = tonumber(h1) * 60 + tonumber(m1)
    local b = tonumber(h2) * 60 + tonumber(m2)
    if a <= b then return now >= a and now < b end
    return now >= a or now < b
  end
  return env.period == rest
end

-- true / false, or nil for a kind this build does not know (never matches, negated or not).
local function whenMatch(str, env)
  local neg = false
  if str:sub(1, 1) == "!" then
    neg = true
    str = str:sub(2)
  end
  local r
  local kind, rest = str:match("^(%a+):(.+)$")
  if kind == "time" then
    r = matchTime(rest, env)
  elseif kind == "weather" then
    if not WEATHER_KIND[rest] then return nil end
    r = env.weather == rest
  elseif S.FLAGS[str] then
    r = S.FLAGS[str](env) and true or false
  else
    return nil
  end
  if neg then return not r end
  return r
end

S.WhenMatch = whenMatch   -- one When entry here: true / false / nil (the Look editor's amber edges)

-- Under the open sky (1.4.0): not indoors, not in a dungeon, raid, arena or scenario (those report
-- outdoors, A7). Battlegrounds have a sky (Dukul), so there indoors / outdoors decides.
function S.UnderSky(env)
  if env.indoors then return false end
  return env.itype == nil or env.itype == "pvp"
end

-- The number of active When conditions when all match, nil when one does not. look.sky: presets only
-- (Core/Presets.lua), never saved.
function S.LookWhen(look, env)
  if look.sky and not S.UnderSky(env) then return nil end
  local n = 0
  for _, s in ipairs(look.when or {}) do
    if s:sub(1, 1) ~= "~" then
      n = n + 1
      if not whenMatch(s, env) then return nil end
    end
  end
  return n
end

-- Adds on top (1.4.0, Dukul): a Look with an active weather condition (any bad weather or one kind)
-- follows how heavy the weather is: full from intensity WX_FULL up, less below, nothing when clear.
-- 1 for every other Look. "Clear" (!weather) is no weather to follow.
local WX_FULL = 0.8
function S.HasWeather(look)
  for _, s in ipairs(look.when or {}) do
    if s == "weather" or s:match("^weather:") then return true end
  end
  return false
end

function S.WeatherShare(look, env)
  if not S.HasWeather(look) then return 1 end
  return math.max(0, math.min(1, (tonumber(env.wxIntensity) or 0) / WX_FULL))
end

function S.UsesTime(look)
  for _, s in ipairs(look.when or {}) do
    if s:find("time:", 1, true) then return true end
  end
  return false
end

-- Places ----------------------------------------------------------------------------------------
-- kind: "sub" | "zone" | "instance". nil when the player is not in such a place.
function S.PlaceKey(kind, env)
  if kind == "instance" then return env.instance and ("instance:" .. env.instance) or nil end
  if kind == "zone" then return env.zone and ("zone:" .. env.zone) or nil end
  if kind == "sub" then return (env.zone and env.sub) and ("sub:" .. env.zone .. ":" .. env.sub) or nil end
  return nil
end

function S.PlaceName(kind, env)
  if kind == "instance" then return env.instanceName end
  if kind == "zone" then return env.zoneName end
  if kind == "sub" then return env.sub end
  return nil
end

-- Every place the player has been, for the place list (B-04). Off until a Look uses it.
function S.Discover(env)
  local places, now = ns.db.places, time()
  S.foundNew = false
  for _, kind in ipairs({ "instance", "zone", "sub" }) do
    local key = S.PlaceKey(kind, env)
    if key then
      local p = places[key]
      if not p then
        p = { first = now }
        places[key] = p
        S.foundNew = true   -- Core/Sound.lua: a new place was found by this Discover
        ns.Debug("new place %s", key)
      end
      p.name = S.PlaceName(kind, env) or p.name
      if kind == "sub" then p.zoneName = env.zoneName end
      if kind == "instance" then p.itype = env.itype end   -- party / raid / pvp (1.4.1: its icon, Add instance)
      p.last = now
    end
  end
end
