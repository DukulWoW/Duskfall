-- Duskfall Core.lua: namespace, events, internal messages, saved variables, migrations,
-- character registry and scope helpers. Everything else builds on this file.
-- Public: ns.On(event, fn), ns.Listen(msg, fn), ns.Fire(msg, ...), ns.Print(fmt, ...),
--         ns.Debug(fmt, ...), ns.NewID(prefix), ns.ScopeOf(scope, guid), ns.CharName(guid),
--         ns.db (DuskfallDB), ns.cfg (DuskfallDB.settings), ns.charKey (player GUID)
-- Messages: READY (saved variables loaded), ENABLE (after PLAYER_LOGIN), EVALUATED (new target),
--           ONOFF (Duskfall switched on or off), MODE (simple / Advanced mode switched)
local ADDON, ns = ...
ns.name = ADDON
-- The TOC's Version line is the one place the version lives
local getMeta = C_AddOns and C_AddOns.GetAddOnMetadata
ns.VERSION = (getMeta and getMeta(ADDON, "Version")) or "?"

local DB_VERSION = 6

ns.DEFAULTS = {
  enabled = true,     -- automatic adjusting on
  debounce = 0.5,     -- seconds a new state must hold before it is applied (doorways)
  clock = "server",   -- "server" (GetGameTime, matches the sky) or "local" (the computer's clock)
  clock24 = true,     -- display only
  buckets = { dawn = 5, day = 8, dusk = 17, night = 20 },   -- the hour each part of the day starts
  timeFade = 45,      -- seconds a change caused only by the clock takes, whatever the mode
  adaptGap = 2,       -- seconds after an Adapt overshoot before the next one may overshoot
  debug = false,
  minimap = { hide = true },    -- LibDBIcon's table (position, hide); hide follows minimapButton
  minimapButton = "auto",       -- "auto" (only when the minimap moon can't be used), "always", "never"
  moon = true,                  -- the minimap's day / night moon opens Duskfall (C-06)
  -- broker bars (1.3.3, was brokerText): any of the setting in effect, the values, the Light
  -- slider's value (1.3.0; the wheel works with it), the time of day and weather; none = icon only
  -- 1.3.3 later: style, change from your own, blend progress, next part of the day (fill() adds them)
  brokerParts = { look = true, values = false, light = false, time = false,
                  style = false, change = false, blend = false, next = false },
  statusDisplay = "change",     -- floating display: "off", "change", "always"
  statusSeconds = 4,            -- "change": seconds it stays after the change is done
  statusStay = "seconds",       -- "seconds" (statusSeconds after the change) or "change" (as long as it runs)
  quickLight = "status",        -- 1.3.0: the Light slider under the status display: "status" (with it) or "off"
  openNow = true,               -- 1.4.0: Places (Simple) opens on the time of day, indoors / outdoors and bad weather now
  quickLightFor = "place",      -- what it saves for: "place", "io" (+ indoors / outdoors), "iotime" (+ time of day)
  advanced = false,             -- Places in Advanced mode (full list and Look editor), else simple
  ringGlow = true,              -- the glow ring on the moon badge and minimap button where a setting is in effect
  cursorLight = true,           -- a soft light follows the mouse over Duskfall's windows (UI/CursorLight.lua)
  cursorLightStrength = 1,      -- its brightness, 0.25 - 3 (1 = the built-in WIDE_A / CORE_A)
  soundNew = true,              -- a sound the first time you walk into a place (Core/Sound.lua)
  soundNewName = "Duskfall: New place",       -- LibSharedMedia sound names (ours: Assets/Sounds) --noloc
  soundActive = false,          -- a sound when walking into a place makes a setting take effect
  soundActiveName = "Duskfall: Setting starts",   --noloc
  soundChannel = "SFX",         -- PlaySoundFile channel
  peekLift = 0.5,               -- Hold to brighten: 0 - 1 (Core/Detect.lua LIFT at 1)
  blackLift = false,            -- 1.3.0: the Gamma change also drawn as a tint over the world (UI/BlackLift.lua)
  winter = true,                -- 1.3.1: snow on the windows, 1 Dec - 31 Jan (UI/Winter.lua; the snowflake on Settings)
  keepAsk = true,               -- 1.3.2: ask to keep a game slider change for here / as default (UI/KeepHere.lua)
  presetsOn = true,             -- 1.4.0: the Presets tab's main switch (each preset keeps its own in db.presets)
  presetHeadroom = true,        -- 1.4.0: preset lifts shrink when the baseline is already raised (Core/Presets.lua)
  presetTaste = 0,              -- 1.4.0: Your setup (Presets tab), atmosphere -0.3 .. 0.3 visibility, scales preset lifts
  -- presetRoom: "dark" / "dim" / "bright", 1.4.0; not set until the player picks one (works as dim)
}

-- Output ---------------------------------------------------------------------------------------
local function fmt(s, ...)
  if select("#", ...) == 0 then return tostring(s) end
  local ok, out = pcall(string.format, s, ...)
  if ok then return out end
  return tostring(s)
end

function ns.Print(s, ...)
  print("|cff9fb4ffDuskfall|r " .. fmt(s, ...))   --noloc
end

function ns.Debug(s, ...)
  if ns.cfg and ns.cfg.debug then print("|cff7f7f7fDuskfall|r " .. fmt(s, ...)) end   --noloc
end

-- An error inside a handler is printed once per place, never stops the other handlers.
local reported = {}
local function report(where, err)
  if reported[where] then return end
  reported[where] = true
  ns.Print(ns.L["CORE_ERROR"], tostring(where), tostring(err))
end

function ns.Safe(fn, where, ...)
  local ok, err = pcall(fn, ...)
  if not ok then report(where, err) end
  return ok
end

-- Events ---------------------------------------------------------------------------------------
local frame = CreateFrame("Frame")
local handlers = {}

function ns.On(event, fn)
  if not handlers[event] then
    handlers[event] = {}
    if not pcall(frame.RegisterEvent, frame, event) then ns.Debug("unknown event %s", event) end
  end
  local list = handlers[event]
  list[#list + 1] = fn
end

frame:SetScript("OnEvent", function(_, event, ...)
  local list = handlers[event]
  if not list then return end
  for i = 1, #list do ns.Safe(list[i], event, ...) end
end)

-- Internal messages ----------------------------------------------------------------------------
local listeners = {}

function ns.Listen(msg, fn)
  listeners[msg] = listeners[msg] or {}
  local list = listeners[msg]
  list[#list + 1] = fn
end

function ns.Fire(msg, ...)
  local list = listeners[msg]
  if not list then return end
  for i = 1, #list do ns.Safe(list[i], msg, ...) end
end

-- Helpers --------------------------------------------------------------------------------------
function ns.NewID(prefix)
  ns.db.nextID = (ns.db.nextID or 0) + 1
  return (prefix or "x") .. ns.db.nextID
end

-- The words of s (split on spaces)
function ns.Words(s)
  local out = {}
  for w in (s or ""):gmatch("%S+") do out[#out + 1] = w end
  return out
end

-- Two lists hold the same strings, in any order (nil = empty)
function ns.SameList(a, b)
  a, b = a or {}, b or {}
  if #a ~= #b then return false end
  local x, y = {}, {}
  for i = 1, #a do x[i] = a[i] end
  for i = 1, #b do y[i] = b[i] end
  table.sort(x)
  table.sort(y)
  for i = 1, #x do if x[i] ~= y[i] then return false end end
  return true
end

-- How a scope applies to a character: "char" (named), "global", or nil (not for this character).
-- scope = { global = true } or { chars = { [guid] = true } }. A Look scope naming no one counts as
-- Global; with strict (Styles) it means nobody: an unused Style, so two Globals never compete.
function ns.ScopeOf(scope, guid, strict)
  if type(scope) ~= "table" or scope.global then return "global" end
  local chars = scope.chars
  if type(chars) ~= "table" or next(chars) == nil then
    if strict then return nil end
    return "global"
  end
  if guid and chars[guid] then return "char" end
  return nil
end

function ns.CharName(guid)
  local c = ns.db and ns.db.chars[guid]
  return c and c.name or tostring(guid)
end

-- Removes a character from a scope. An emptied Look scope becomes Global; an emptied Style scope
-- (isStyle) stays empty = unused. Returns true when it emptied.
local function dropFromScope(scope, guid, isStyle)
  if type(scope) ~= "table" or type(scope.chars) ~= "table" or not scope.chars[guid] then return false end
  scope.chars[guid] = nil
  if next(scope.chars) == nil then
    if isStyle then return true end
    scope.chars = nil
    scope.global = true
    return true
  end
  return false
end

-- How many Styles and Looks name this character.
function ns.CharUse(guid)
  local styles, looks = 0, 0
  for _, st in ipairs(ns.db.styles) do
    if type(st.scope) == "table" and type(st.scope.chars) == "table" and st.scope.chars[guid] then styles = styles + 1 end
    for _, look in ipairs(st.looks) do
      if type(look.scope) == "table" and type(look.scope.chars) == "table" and look.scope.chars[guid] then looks = looks + 1 end
    end
  end
  return styles, looks
end

-- Forgets a character and strips it from every scope. Returns the number of scopes it emptied,
-- or nil when it is the character being played or unknown.
function ns.RemoveCharacter(guid)
  if not guid or guid == ns.charKey or not ns.db.chars[guid] then return nil end
  local emptied = 0
  for _, st in ipairs(ns.db.styles) do
    if dropFromScope(st.scope, guid, true) then emptied = emptied + 1 end
    for _, look in ipairs(st.looks) do
      if dropFromScope(look.scope, guid) then emptied = emptied + 1 end
    end
  end
  ns.db.chars[guid] = nil
  return emptied
end

-- The Style a character uses: the one naming it, else the first Global one, else the first Style
-- (R.ActiveStyle for any character).
function ns.StyleOf(guid)
  local global
  for _, st in ipairs(ns.db.styles) do
    local sc = ns.ScopeOf(st.scope, guid, true)
    if sc == "char" then return st end
    if sc == "global" and not global then global = st end
  end
  return global or ns.db.styles[1]
end

-- What is only for this character (1.3.4, Characters page): its Style when that Style names it, then
-- every Look naming it, in Style order. Each item = { style = st, look = look or nil, used = bool }:
-- used false = a Look in a Style the character does not use (it never applies).
function ns.CharOwn(guid)
  local out, mine = {}, ns.StyleOf(guid)
  for _, st in ipairs(ns.db.styles) do
    if ns.ScopeOf(st.scope, guid, true) == "char" then out[#out + 1] = { style = st, used = true } end
  end
  for _, st in ipairs(ns.db.styles) do
    for _, look in ipairs(st.looks) do
      if type(look.scope) == "table" and not look.scope.global and type(look.scope.chars) == "table"
        and look.scope.chars[guid] then
        out[#out + 1] = { style = st, look = look, used = st == mine }
      end
    end
  end
  return out
end

-- Moves or copies items (from ns.CharOwn(from)) to "global" or another character's guid. A Look copy
-- shares the Look (the target joins its scope); a Style copy moves the target onto that Style. Styles
-- go through ns.StyleClaim (UI/Styles.lua), so scopes never overlap. Returns notes on what else moved.
function ns.MoveOwn(items, from, to, copy)
  local notes = {}
  for _, it in ipairs(items) do
    local obj = it.look or it.style
    local sc = obj.scope
    if to == "global" then
      obj.scope = { global = true }
    else
      if type(sc) ~= "table" or sc.global or type(sc.chars) ~= "table" then
        sc = { chars = {} }
        obj.scope = sc
      end
      if not copy then sc.chars[from] = nil end
      sc.chars[to] = true
    end
    if not it.look and ns.StyleClaim then
      for _, n in ipairs(ns.StyleClaim(obj)) do notes[#notes + 1] = n end
    end
  end
  return notes
end

function ns.IsGlobalStyle(st)
  return ns.ScopeOf(st.scope, nil, true) == "global"
end

-- Saved variables ------------------------------------------------------------------------------
local function fill(dst, src)
  for k, v in pairs(src) do
    if type(v) == "table" then
      if type(dst[k]) ~= "table" then dst[k] = {} end
      fill(dst[k], v)
    elseif dst[k] == nil then
      dst[k] = v
    end
  end
end

-- MIGRATIONS[n] upgrades a version n-1 table to version n. Add one with every schema change.
local MIGRATIONS = {}

-- v2 (B-02/B-03, 2026-11-25): transitions exist now. Nobody could pick a mode before, so the old
-- default "instant" becomes the new default "adapt", and the untouched 1.0 s fade becomes 1.5 s.
MIGRATIONS[2] = function(db)
  for _, st in ipairs(db.styles or {}) do
    local tr = st.transition
    if type(tr) == "table" then
      if tr.mode == "instant" then tr.mode = "adapt" end
      if type(tr.fade) == "table" and tr.fade.duration == 1.0 then tr.fade.duration = 1.5 end
    end
  end
end

-- v3 (2026-11-26): db.welcomed = the welcome screen has been shown. Only new installs see it,
-- so every table that already exists counts as welcomed (a fresh table skips migrations).
MIGRATIONS[3] = function(db)
  db.welcomed = true
end

-- v4 (1.3.0, 2026-11-28): a subzone named like its zone ("Ironforge" in Ironforge) is no longer a
-- place of its own (Core/Situations.lua). Its place goes, and every Look naming it names the zone
-- instead (a "~" turned-off mark is kept; the zone is not added twice).
-- 5 (1.3.3): the broker text is a set of parts (several at once), not one choice
MIGRATIONS[5] = function(db)
  local s = db.settings
  if type(s) ~= "table" then return end
  local t = s.brokerText or "look"
  s.brokerParts = { look = t == "look" or t == "both", values = t == "values" or t == "both", light = t == "light",
                    time = false }
  s.brokerText = nil
end

-- 6 (1.4.1): a Look whose places are all switched off is paused now; up to 1.4.0 it counted everywhere
-- (and the editor said so). Such Looks become Everywhere, so they keep doing what they did.
MIGRATIONS[6] = function(db)
  for _, st in ipairs(db.styles or {}) do
    for _, look in ipairs(st.looks or {}) do
      if type(look.where) == "table" and #look.where > 0 then
        local allOff = true
        for _, s in ipairs(look.where) do
          if type(s) ~= "string" or s:sub(1, 1) ~= "~" then allOff = false end
        end
        if allOff then look.where = {} end
      end
    end
  end
end

MIGRATIONS[4] = function(db)
  local function zoneName(id)
    local p = db.places and db.places["zone:" .. id]
    if p and p.name then return p.name end
    local ok, info = pcall(C_Map.GetMapInfo, tonumber(id))
    return ok and info and info.name or nil
  end
  local function same(a, b)
    return a and b and a:lower() == b:lower()
  end
  local moved = {}   -- "sub:<id>:<name>" -> "zone:<id>"
  for key, p in pairs(db.places or {}) do
    local id, name = key:match("^sub:(%d+):(.+)$")
    if id and same(name, zoneName(id)) then
      moved[key] = "zone:" .. id
      db.places[key] = nil
      db.places["zone:" .. id] = db.places["zone:" .. id] or { first = p.first, name = zoneName(id) }
    end
  end
  -- Looks may name such a subzone without a place record (an import): check them by name too
  for _, st in ipairs(db.styles or {}) do
    for _, look in ipairs(st.looks or {}) do
      if type(look.where) == "table" then
        local out, seen = {}, {}
        for _, s in ipairs(look.where) do
          local off, key = s:match("^(~?)(.+)$")
          local id, name = key:match("^sub:(%d+):(.+)$")
          if moved[key] or (id and same(name, zoneName(id))) then key = moved[key] or ("zone:" .. id) end
          if not seen[key] then
            seen[key] = true
            out[#out + 1] = off .. key
          end
        end
        look.where = out
      end
    end
  end
end

local function newStyle(name)
  return {
    id = ns.NewID("s"), name = name, scope = { global = true },
    clarity = 0.5,   -- 1.3.0: new Styles lift Contrast with the light (Styles made before have none)
    transition = {
      mode = "adapt",
      fade = { duration = 1.5 },
      adapt = { toDark = { duration = 4.0, strength = 0.3 }, toLight = { duration = 1.0, strength = 0.3 } },
    },
    looks = {},
  }
end
ns.NewStyle = newStyle

ns.On("ADDON_LOADED", function(name)
  if name ~= ADDON then return end
  DuskfallDB = DuskfallDB or {}
  local db = DuskfallDB
  ns.db = db
  local from = tonumber(db.version) or DB_VERSION
  for v = from + 1, DB_VERSION do
    if MIGRATIONS[v] then MIGRATIONS[v](db) end
  end
  db.version = DB_VERSION
  db.settings = db.settings or {}
  fill(db.settings, ns.DEFAULTS)
  db.chars = db.chars or {}
  db.places = db.places or {}
  db.presets = db.presets or {}   -- 1.4.0: the preset ids that are on (none = all off, so no migration)
  db.lastApplied = db.lastApplied or {}
  db.styles = db.styles or {}
  if #db.styles == 0 then db.styles[1] = newStyle(ns.L["MY_STYLE"]) end
  ns.cfg = db.settings
  ns.Fire("READY")
end)

-- Characters are keyed by GUID: Forever names carry a surname in the realm slot, so a name is no key.
ns.On("PLAYER_LOGIN", function()
  local guid = UnitGUID("player")
  ns.charKey = guid
  local first, second = UnitName("player")
  local display = first or "?"
  if second and second ~= "" then display = display .. " " .. second end
  local _, class = UnitClass("player")
  -- Race file, sex (2 male, 3 female) and faction for the Characters page's icons (1.3.4, Dukul)
  local _, race = UnitRace("player")
  local faction = UnitFactionGroup("player")
  if guid then
    local c = ns.db.chars[guid] or {}
    c.name, c.class, c.last = display, class, time()
    c.race, c.sex, c.faction = race, UnitSex("player"), faction
    ns.db.chars[guid] = c
  end
  ns.Fire("ENABLE")
end)
