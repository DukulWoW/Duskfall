-- Duskfall Resolver.lua: the active Style for this character, the Looks that match, and the
-- target value of every channel.
--
-- Winner per channel: the first matching Look that sets it, sorted by
--   1. Where specificity (sub 4 > zone 3 > instance 2 > itype 1 > everywhere 0)
--   2. number of When conditions (more = more specific)
--   3. character scope before Global
--   4. list order (higher in the list first)
-- Unset channels fall through to the next Look, then to the baseline. Values are offsets from
-- the baseline unless the Look is absolute. Results are clamped.
-- Adds on top (1.4.0, Dukul): a Look with look.stack does not compete. Its values are offsets added
-- to whatever the ranking gives (a winner or the baseline), scaled by S.WeatherShare when it has a
-- weather condition; several add up, then the result is clamped. It is never absolute.
-- Presets (1.4.0, Dukul; Core/Presets.lua): a layer under the player's own settings. Per channel, a
-- preset setting only counts where none of the player's settings (adding on top aside) sets it; then
-- the presets rank among themselves by the same rules. Preset values go through P.Adjust (headroom).
-- Preset settings that add on top join R.Adds like the player's. They come after the player's
-- settings in cands, with c.preset set and index 1000 + their place in the preset list.
-- At dusk and dawn a Day + Night pair with no Dusk / Dawn setting of its own adds a candidate (see
-- "Between day and night" below), ranked as those settings are.
--
-- Public: R.ActiveStyle(), R.Resolve(env) -> target, source, style, candidates,
--         R.WithClarity(target, source, style) -> target with the Style's Clarity added
--         cands holds the Looks that add on top too (c.stack, c.share); R.Adds(cands, k) -> their sum for k
--         R.Skipped(cands) -> the add-ons a look.ignore turned off (c.skipped = that setting)
local ADDON, ns = ...
local R = {}
ns.Resolver = R
local C, S = ns.Channels, ns.Situations

-- The Style naming this character, else the first Global one, else the first Style.
-- Try a report (1.4.0, Core/TryReport.lua): a Style made from a pasted report, only in memory, used
-- in place of the player's own until it is stopped (or the UI reloads)
R.tryStyle = nil

function R.ActiveStyle()
  if R.tryStyle then return R.tryStyle end
  local guid, global = ns.charKey, nil
  for _, st in ipairs(ns.db.styles) do
    local sc = ns.ScopeOf(st.scope, guid, true)
    if sc == "char" then return st end
    if sc == "global" and not global then global = st end
  end
  return global or ns.db.styles[1]
end

local function byRank(a, b)
  if a.where ~= b.where then return a.where > b.where end
  if a.when ~= b.when then return a.when > b.when end
  if a.char ~= b.char then return a.char > b.char end
  return a.index < b.index
end

-- Between day and night (1.3.3, Dukul): a place with a Day and a Night setting but no Dusk (or Dawn)
-- one, for the same places and the same other conditions, would drop to the next setting (often the
-- baseline) at dusk and dawn. style.between fills that gap: "blend" (nil, the default) slides from Day
-- to Night across dusk and from Night to Day across dawn, done when night or day starts; "hold" keeps
-- Day through dusk and Night through dawn; "own" leaves the gap as it was before 1.3.3.
-- A blend moves with the clock: Detect looks again every game minute while a Look uses time, and that
-- change fades over settings.timeFade like any other one the clock causes.
local GAP = { dusk = { "day", "night" }, dawn = { "night", "day" } }   -- the period before, after

-- Active When entries without the time of day, sorted: the "same other conditions" key. nil when a
-- Look has a time of day other than one plain period, or several.
local function timeAndRest(look)
  if S.Paused(look) then return nil end   -- places all off: not in any group
  local period, rest = nil, {}
  for _, s in ipairs(look.when or {}) do
    if s:sub(1, 1) ~= "~" then
      local p = s:match("^time:(%a+)$")
      if p then
        if period then return nil end
        period = p
      elseif s:find("time:", 1, true) then
        return nil
      else
        rest[#rest + 1] = s
      end
    end
  end
  if not period then return nil end
  table.sort(rest)
  local where = {}
  for _, w in ipairs(look.where or {}) do
    if w:sub(1, 1) ~= "~" then where[#where + 1] = w end
  end
  table.sort(where)
  return period, table.concat(where, ",") .. "|" .. table.concat(rest, ",")
end

-- How far through the period the clock is, 0 - 1
local function gapShare(env, period)
  local b = (ns.cfg and ns.cfg.buckets) or ns.DEFAULTS.buckets
  local from, to = b.dusk, b.night
  if period == "dawn" then from, to = b.dawn, b.day end
  local len = (to - from) % 24
  if len <= 0 then return 1 end
  local now = (env.hour or 12) + (env.min or 0) / 60
  return math.max(0, math.min(1, ((now - from) % 24) / len))
end

-- Extra candidates for dusk / dawn: { look = the setting before, blendTo = the one after, share }
local function gapCands(style, env, guid)
  local mode = style.between or "blend"
  local gap = GAP[env.period]
  if mode == "own" or not gap then return nil end
  local groups = {}
  for i, look in ipairs(style.looks) do
    if look.on ~= false and not look.stack and ns.ScopeOf(look.scope, guid) then
      local period, key = timeAndRest(look)
      if period then
        local g = groups[key] or {}
        groups[key] = g
        if not g[period] then g[period] = { look = look, index = i, char = ns.ScopeOf(look.scope, guid) == "char" } end
      end
    end
  end
  local out
  for _, g in pairs(groups) do
    local before, after = g[gap[1]], g[gap[2]]
    if before and after and not g[env.period] then
      local w = S.LookWhere(before.look, env)
      -- the other conditions, as the Look before has them (its own time is not true now)
      local n = 1
      for _, s in ipairs(before.look.when or {}) do
        if s:sub(1, 1) ~= "~" and not s:find("time:", 1, true) then
          n = n + 1
          if not S.WhenMatch(s, env) then n = nil break end
        end
      end
      if w and n then
        out = out or {}
        out[#out + 1] = { look = before.look, where = w, when = n, char = before.char and 1 or 0,
          index = before.index, blendTo = mode == "blend" and after.look or nil,
          share = mode == "blend" and gapShare(env, env.period) or nil }
      end
    end
  end
  return out
end

function R.Adds(cands, k)
  local sum, mine = 0, nil
  for _, c in ipairs(cands or {}) do
    local x = c.stack and c.look.values and tonumber(c.look.values[k])
    if x and c.preset then
      -- A setting of the player's with the same shape that sets k wins over the preset's (step D: the
      -- Simple Everywhere at night page; otherwise both would add on top)
      if not mine then
        mine = {}
        for _, o in ipairs(cands) do
          if not o.preset and o.look.values and o.look.values[k] ~= nil then mine[ns.Presets.KeyOf(o.look)] = true end
        end
      end
      if mine[c.look.key] then x = nil else x = ns.Presets.Adjust(k, x) end
    end
    if x then sum = sum + x * (c.share or 1) end
  end
  return sum
end

-- The Looks that add on top and change something right now (share above 0), in list order.
function R.LiveAdds(cands)
  local out = {}
  for _, c in ipairs(cands or {}) do
    if c.stack and (c.share or 1) > 0 and c.look.values and next(c.look.values) then out[#out + 1] = c end
  end
  table.sort(out, function(a, b) return a.index < b.index end)
  return out
end

-- Nothing on top (1.5.0, Siveon's idea): a matching setting with a place and look.ignore.time (or
-- .weather) turns off the settings that add on top with a time of day (or weather) condition and a
-- less specific Where: share 0, c.skipped = the setting that ignores them. An add-on for the same
-- place (or a more specific one) still counts; add-ons without such a condition always count.
-- The ranking is not touched. Presets carry no look.ignore (the sky rule covers theirs).
-- An add-on that is itself skipped ignores nothing. Negated conditions count ("not at night", Clear).
-- In a dusk / dawn blend the side the blend is closer to decides (blendTo from share 0.5).
local function hasTime(look)
  for _, s in ipairs(look.when or {}) do
    if s:match("^!?time:") then return true end
  end
  return false
end

local function hasWeather(look)   -- S.HasWeather leaves Clear out on purpose (WeatherShare)
  for _, s in ipairs(look.when or {}) do
    if s:match("^!?weather$") or s:match("^!?weather:") then return true end
  end
  return false
end

local function ignoreOf(c)
  local look = c.look
  if c.blendTo and (c.share or 0) >= 0.5 then look = c.blendTo end
  if type(look.ignore) == "table" then return look.ignore, look end
end

local function ignoreAdds(cands)
  local bt, bw   -- the most specific setting ignoring time / weather add-ons: { where, look }
  -- cands run most specific first (the player's settings are sorted by rank; presets carry no
  -- ignore), so every setting that could skip c has been seen before c
  for _, c in ipairs(cands) do
    if c.stack then
      local by
      if bt and c.where < bt.where and hasTime(c.look) then by = bt
      elseif bw and c.where < bw.where and hasWeather(c.look) then by = bw end
      if by then c.skipped, c.share = by.look, 0 end
    end
    if not c.skipped and (c.where or 0) > 0 then
      local ig, look = ignoreOf(c)
      if ig then
        if ig.time and not bt then bt = { where = c.where, look = look } end
        if ig.weather and not bw then bw = { where = c.where, look = look } end
      end
    end
  end
end

-- The add-ons a setting turned off right now: { c, ... } with c.skipped, in list order
function R.Skipped(cands)
  local out = {}
  for _, c in ipairs(cands or {}) do
    if c.skipped then out[#out + 1] = c end
  end
  table.sort(out, function(a, b) return a.index < b.index end)
  return out
end

function R.Resolve(env)
  if ns.Presets then ns.Presets.SetHere(env) end   -- strength here (D2) follows the place worked out
  local style = R.ActiveStyle()
  local guid = ns.charKey
  local cands = {}
  for i, look in ipairs(style.looks) do
    if look.on ~= false then
      local sc = ns.ScopeOf(look.scope, guid)
      if sc then
        local w = S.LookWhere(look, env)
        local n = w and S.LookWhen(look, env)
        if w and n then
          local isChar = 0
          if sc == "char" then isChar = 1 end
          local c = { look = look, where = w, when = n, char = isChar, index = i }
          if look.stack then c.stack, c.share = true, S.WeatherShare(look, env) end
          cands[#cands + 1] = c
        end
      end
    end
  end
  for _, c in ipairs(gapCands(style, env, guid) or {}) do cands[#cands + 1] = c end
  table.sort(cands, byRank)
  local pcands = {}
  for i, look in ipairs(ns.Presets and ns.Presets.Looks() or {}) do
    local w = S.LookWhere(look, env)
    local n = w and S.LookWhen(look, env)
    if w and n then
      local c = { look = look, where = w, when = n, char = 0, index = 1000 + i, preset = true }
      if look.stack then c.stack, c.share = true, S.WeatherShare(look, env) end
      pcands[#pcands + 1] = c
    end
  end
  table.sort(pcands, byRank)
  local mine = #cands   -- the player's settings; the preset ones join cands below

  local base = ns.db.baseline or {}
  -- The value of channel k from the candidates at i and below, else the baseline
  local function from(i, k)
    for j = i, mine do
      local c = cands[j]
      local x = c.look.values and tonumber(c.look.values[k])
      local y = c.blendTo and c.blendTo.values and tonumber(c.blendTo.values[k])
      if c.stack then x, y = nil, nil end   -- adds on top: R.Adds, not the ranking
      if x ~= nil or y ~= nil then
        local a = x ~= nil and (c.look.absolute and x or (base[k] or 0) + x) or nil
        local b = y ~= nil and (c.blendTo.absolute and y or (base[k] or 0) + y) or nil
        if c.blendTo then
          -- a value only one side sets blends with what the other side falls through to
          local rest = (a == nil or b == nil) and from(j + 1, k) or nil
          a, b = a or rest, b or rest
          return a + (b - a) * (c.share or 0), c.look
        end
        return a, c.look
      end
    end
    for _, c in ipairs(pcands) do   -- presets: only where none of the player's settings sets k
      local x = not c.stack and c.look.values and tonumber(c.look.values[k])
      if x then return (base[k] or 0) + ns.Presets.Adjust(k, x), c.look end
    end
    return base[k], nil
  end
  local target, source = {}, {}
  for _, c in ipairs(pcands) do cands[#cands + 1] = c end   -- from() stops at mine
  ignoreAdds(cands)
  for _, ch in ipairs(C.list) do
    local k = ch.key
    local v, src = from(1, k)
    source[k] = src
    local add = R.Adds(cands, k)
    if add ~= 0 then v = (v or 0) + add end
    target[k] = C.Clamp(k, v)
  end
  return target, source, style, cands
end

-- Clarity (Dukul, 1.3.0; Forever Bright's idea): a lift without more contrast looks grey and flat, so
-- when the screen goes brighter than the baseline (Gamma, Brightness), Contrast rises by
-- style.clarity (0 - 1) of that lift. Worked out here, never saved: 0 (or nil, every Style made
-- before 1.3.0) is the old behaviour. A Look with a fixed Contrast keeps its own.
-- One Brightness point = one point of lift; Gamma counts GAMMA_POINTS per 1.0 (as Hold to brighten:
-- Gamma 0.6 ~ Brightness 16).
local GAMMA_POINTS = 27
R.GAMMA_POINTS = GAMMA_POINTS
function R.WithClarity(target, source, style)
  local k = style and tonumber(style.clarity) or 0
  if k <= 0 or not target then return target end
  local src = source and source.contrast
  if src and src.absolute then return target end
  local base = ns.db.baseline or {}
  local lift = math.max(0, (target.brightness or 0) - (base.brightness or 0))
    + math.max(0, (target.gamma or 0) - (base.gamma or 0)) * GAMMA_POINTS
  if lift <= 0 then return target end
  local out = {}
  for key, v in pairs(target) do out[key] = v end
  out.contrast = C.Clamp("contrast", (target.contrast or 50) + k * lift)
  return out
end
