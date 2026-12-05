-- Duskfall Core/TryReport.lua: Try a report (1.4.0, Siveon's idea; Dukul). Paste a Share my values
-- report (UI/Pages.lua reportLines) and see its settings where you stand, without touching yours:
--   * its settings become a Style that lives only in memory (Resolver R.tryStyle), never saved; Stop or
--     a reload ends it. Settings made meanwhile go into that Style and are gone with it.
--   * its values are changes from a baseline, so they go onto YOUR baseline (what a preset made from
--     them would do); its own baseline describes the reporter's screen and is left out
--   * presets: yours by default; "theirs" reads the report's preset choices instead (P.override)
-- Only "set:", "presets:", "preset off:", "strength here:", "style:", "time:" and "cvars:" (HDR) lines
-- are read; anything else is skipped. Subzone names are in the reporter's language.
-- Public: ns.TryReport.Parse(text) -> report or nil, err; .Start(report), .Stop(), .Active() -> report,
--         .UseTheirs(on), .Theirs()
local ADDON, ns = ...
local L = ns.L
local TR = {}
ns.TryReport = TR

local active, theirs = nil, false

local function words(s)
  local out = {}
  for w in (s or ""):gmatch("%S+") do out[#out + 1] = w end
  return out
end

local function list(s)
  if not s or s == "-" or s == "" then return {} end
  local out = {}
  for part in s:gmatch("[^,]+") do out[#out + 1] = part end
  return out
end

-- One "set:" line -> a Look, or nil
local function parseSet(line)
  local where, when, rest = line:match("^set:%s+where=(.-)%s+when=(%S+)%s*(.*)$")
  if not where then return nil end
  local look = { id = "try" .. tostring(math.random(1, 1e9)), on = true, scope = { global = true }, absolute = false,
                 where = list(where), when = list(when), values = {} }
  local flags = rest:match("%[(.-)%]")
  if flags then
    rest = rest:gsub("%[.-%]", "")
    for f in flags:gmatch("[^,]+") do
      if f == "fixed" then look.absolute = true
      elseif f == "ontop" then look.stack = true
      elseif f == "notime" then look.ignore = look.ignore or {} look.ignore.time = true
      elseif f == "noweather" then look.ignore = look.ignore or {} look.ignore.weather = true
      elseif f == "off" then look.on = false end
    end
  end
  for _, w in ipairs(words(rest)) do
    local k, v = w:match("^(%a+)=([%+%-]?[%d%.]+)$")
    if k and ns.Channels.byKey[k] and tonumber(v) then look.values[k] = tonumber(v) end
  end
  if next(look.values) == nil then return nil end
  look.name = (look.where[1] or L["EVERYWHERE"]) .. (#look.when > 0 and (" (" .. table.concat(look.when, ", ") .. ")") or "")
  return look
end

function TR.Parse(text)
  if type(text) ~= "string" or not text:find("Duskfall report", 1, true) then   --noloc
    return nil, L["TRY_NOT_REPORT"]
  end
  local r = { looks = {}, presets = {}, groups = {}, off = {}, scale = {}, all = true }
  local groupIds = {}
  for _, g in ipairs(ns.Presets.GROUPS or {}) do groupIds[g.id] = true end
  for line in text:gmatch("[^\r\n]+") do
    line = line:gsub("^%s+", ""):gsub("%s+$", "")
    if line:find("^set:") then
      local look = parseSet(line)
      if look then r.looks[#r.looks + 1] = look end
    elseif line:find("^presets:") then
      for _, w in ipairs(words(line:sub(9))) do
        local k, v = w:match("^(%w+)=(%S+)$")
        if k == "all" then r.all = v ~= "off"
        elseif k == "headroom" then r.headroom = v ~= "off"
        elseif k == "strength" then r.strength = tonumber(v)
        elseif k == "bloom" then r.bloom = tonumber(v)
        elseif k and ns.PRESETS[k] then r.presets[k] = v == "on"
        elseif k and groupIds[k] then r.groups[k] = v == "on" end
      end
    elseif line:find("^preset off:") then
      local id, key = line:match("^preset off:%s+(%S+)%s+(.+)$")
      if id and key then
        r.off[id] = r.off[id] or {}
        r.off[id][key] = true
      end
    elseif line:find("^strength here:") then
      local key, pct = line:match("^strength here:%s+(%S+)%s+([%+%-]?%d+)%%")
      if key and tonumber(pct) then r.scale[key] = tonumber(pct) / 100 end
    elseif line:find("^cvars:") then
      r.hdr = (tonumber(line:match("HDROutput=(%d+)")) or 0) ~= 0   --noloc
    elseif line:find("^style:") or line:find("^time:") then
      if line:find("^style:") then
        r.clarity = tonumber(line:match("clarity=([%d%.]+)"))
        r.between = line:match("between=(%a+)")
      end
      -- The hours each part of the day starts: shown on the card only, the trial keeps yours. Reports
      -- before 1.4.0's "time:" line had them at the end of "style:".
      r.clock = line:match("clock=(%a+)") or r.clock
      for _, p in ipairs({ "dawn", "day", "dusk", "night" }) do   --noloc
        local h = tonumber(line:match("%f[%a]" .. p .. "=([%d%.]+)"))
        if h then
          r.hours = r.hours or {}
          r.hours[p] = h
        end
      end
    end
  end
  return r
end

local function evaluate()
  ns.Presets.Changed()
  local D = ns.Detect
  D.ClearHolds()
  D.state.target = nil
  D.Evaluate("edit")
  ns.Fire("PRESETS")
  ns.Fire("TRYREPORT", active ~= nil)
  if ns.Window and ns.Window.UpdateTitle then ns.Window.UpdateTitle() end
end

local function applyPresets()
  if active and theirs then
    ns.Presets.override = { presets = active.presets, groups = active.groups, off = active.off, scale = active.scale,
                            all = active.all, headroom = active.headroom, strength = active.strength,
                            bloom = active.bloom }
  else
    ns.Presets.override = nil
  end
end

function TR.Start(r)
  if not r then return end
  local R = ns.Resolver
  local mine = (not R.tryStyle) and R.ActiveStyle() or nil
  local tr = mine and mine.transition or (R.tryStyle and R.tryStyle.transition) or {}
  local copy = {}
  for k, v in pairs(tr) do copy[k] = v end
  R.tryStyle = { id = "try", name = "|cffff6060" .. L["TRY_STYLE"] .. "|r", scope = { global = true },
                 looks = r.looks, transition = copy, clarity = r.clarity, between = r.between }
  active = r
  applyPresets()
  evaluate()
  ns.Print(L["TRY_STARTED"], #r.looks)
end

function TR.Stop()
  if not active then return end
  active = nil
  ns.Resolver.tryStyle = nil
  applyPresets()
  evaluate()
  ns.Print(L["TRY_STOPPED"])
end

function TR.Active() return active end
function TR.Theirs() return theirs end

function TR.UseTheirs(on)
  theirs = on and true or false
  if active then applyPresets() evaluate() end
end
