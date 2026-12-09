-- Duskfall UI/Places.lua: the Places tab (B-04b). This file is Advanced mode; simple mode (the
-- default) is UI/Simple.lua, and the switch is W.SetAdvanced (title bar).
--   left:  search, L["PL_ACTIVE"] filter, L["PL_HERE"] jump, and the place list: Instances (the five instance
--          types first, then every instance visited) and Zones with their subzones. The number is
--          how many Looks of the active Style use the place (green = one of them is in effect now),
--          grey = no Looks (off). A blue bar marks where you are. Right-click: Forget place.
--          Pinned on top (1.3.0): a Here group with the places you are in (green dot = a Look for it
--          is in effect), then a divider. A double chevron on the Here line opens / closes all.
--   right: the selected place, its Looks (on/off, Delete, "active" / "matches" tags) and the
--          quick-add buttons. Clicking a Look (or adding one) opens the Look editor over the tab.
-- Opening the window selects the place of the Look in effect now, and that Look (Dukul).
-- A flat list with open / closed zones, not Blizzard's tree view (untested on Forever).
local ADDON, ns = ...
local UI, W, C, S, D, R = ns.UI, ns.Window, ns.Channels, ns.Situations, ns.Detect, ns.Resolver
local L = ns.L

local LEFT_W = 270
local ROW_H = 20
local LOOK_H = 34
local GREY = "|cff9d9d9d"

local ITYPES = {
  { key = "itype:party", name = L["ITYPE_PARTY"] },
  { key = "itype:raid", name = L["ITYPE_RAID"] },
  { key = "itype:pvp", name = L["ITYPE_PVP"] },
}
-- No arenas or scenarios on Forever (Dukul checked, 1.4.1): not offered, but an old setting with one
-- still shows its name
local ITYPE_NAME = { ["itype:arena"] = L["ITYPE_ARENA"], ["itype:scenario"] = L["ITYPE_SCENARIO"] }
for _, it in ipairs(ITYPES) do ITYPE_NAME[it.key] = it.name end

-- Every classic dungeon, raid and battleground by instance ID (1.4.1, Dukul: the editor's Add instance
-- menu lists them all, visited or not). Names come from the game in the player's language
-- (GetRealZoneText(id), probed: 36 = "Deadmines"); an ID the client does not know is left out.
-- Forever's own instances by their instance map IDs (Dukul's list and probes, 2026-12-03); the ones
-- with no known ID yet (Barrow Deeps; Battle for Gilneas 3005 is not out) join the menu once visited (db.places[...].itype). Raids of a later phase
-- (Molten Core 409, Blackwing Lair 469, Zul'Gurub 309, AQ 509 / 531, Naxxramas 533) are left out until
-- they open (Dukul): visiting one adds it the same way.
local INSTANCES = {
  party = { 389, 43, 36, 33, 48, 34, 90, 47, 189, 129, 70, 209, 349, 109, 230, 229, 429, 329, 289,
            2970, 3039, 2994, 2974, 3001,   -- Drowned City, Krol'dok, Alcaz Prison, Blackmaw Hold, Shaper's Terrace
            2999, 2959, 2998, 3065 },   -- Ruins of Lordaeron, City of Dalaran, Excavation Site: Wetlands,
                                        -- The Hall of Thanes (Dukul's probes, GetRealZoneText 2900-3200)
  raid = { 249 },   -- Onyxia's Lair (opens 9 Dec). Not 2995 Hyjal Crater: Map.csv (build 71139) has it as
                    -- no instance (type 0), so it reports as a zone and an instance setting would never match
  pvp = { 489, 529, 30, 2997 },   -- + Darkspear Islands (Warsong Gulch (Winter) 2996 is no instance in Map.csv)
}
local INST_KIND = {}
for kind, list in pairs(INSTANCES) do for _, id in ipairs(list) do INST_KIND[id] = kind end end
local function instanceName(id)
  local n = GetRealZoneText and GetRealZoneText(tonumber(id) or 0)
  return (n and n ~= "") and n or nil
end
-- party / raid / pvp for "instance:<id>", from the list or what was seen there; nil when unknown
local function instanceKind(key)
  local id = tonumber(key:match("^instance:(%d+)$") or "")
  if not id then return nil end
  local p = ns.db and ns.db.places and ns.db.places[key]
  return INST_KIND[id] or (p and p.itype)
end
-- The icon for a kind of place (Dukul's art): zone, part of a zone (the zone's icon until there is one
-- of its own), an instance or instance type by its kind. "" for none.
local ITYPE_ICON = { party = "dungeon", raid = "raid", pvp = "battleground", arena = "dungeon", scenario = "dungeon" }   --noloc
local function placeIcon(key, r, g, b, size)
  local kind, rest = key:match("^(%a+):(.+)$")
  local icon
  if kind == "zone" then icon = "zone"   --noloc
  elseif kind == "sub" then icon = "subzone"   --noloc   (Dukul's art, coming)
  elseif kind == "itype" then icon = ITYPE_ICON[rest]
  elseif kind == "instance" then icon = ITYPE_ICON[instanceKind(key) or "party"] end   --noloc
  return icon and UI.IconText(icon, r or 1, g or 0.82, b or 0, size or 14) or ""
end

local KIND_TEXT = { sub = L["KIND_SUB"], zone = L["KIND_ZONE"], instance = L["KIND_INSTANCE"], itype = L["KIND_ITYPE"] }

-- Everywhere (1.3.2, Dukul): the Looks with no place on (weather only, night only, ...) get a row of
-- their own under Here. "*" is its key in this file only (as in simple mode); such Looks have an
-- empty Where list (or every place switched off, which also counts everywhere).
local EVERY = "*"

local WHEN_TEXT = {
  indoors = L["WHEN_INDOORS"], outdoors = L["WHEN_OUTDOORS"], resting = L["WHEN_RESTING"], combat = L["WHEN_COMBAT"],
  mounted = L["WHEN_MOUNTED"], swimming = L["WHEN_SWIMMING"], underwater = L["WHEN_UNDERWATER"], ghost = L["WHEN_GHOST"],
  torch = L["WHEN_TORCH"], fishing = L["WHEN_FISHING"], camping = L["WHEN_CAMPING"], weather = L["WHEN_WEATHER"], ["weather:rain"] = L["WHEN_RAIN"], ["weather:snow"] = L["WHEN_SNOW"],
  ["weather:sand"] = L["WHEN_SAND"], ["weather:other"] = L["WHEN_WEATHER_OTHER"],
  ["time:dawn"] = L["WHEN_DAWN"], ["time:day"] = L["WHEN_DAY"], ["time:dusk"] = L["WHEN_DUSK"], ["time:night"] = L["WHEN_NIGHT"],
}

-- Helpers ----------------------------------------------------------------------------------------
local function kindOf(key) return key and key:match("^(%a+):") end

local function stripOff(s)
  if s:sub(1, 1) == "~" then return s:sub(2), true end
  return s, false
end

local function subParts(key)
  local id, name = key:match("^sub:(%d+):(.+)$")
  return id, name
end

-- The zone a subzone key belongs to ("zone:<id>"), nil for other kinds.
local function zoneKeyOf(key)
  local id = subParts(key)
  if id then return "zone:" .. id end
  return nil
end

local function groupOf(key)
  local k = kindOf(key)
  if k == "instance" or k == "itype" then return "g:inst" end
  return "g:zones"
end

local function placeName(key)
  if key == EVERY then return L["EVERYWHERE"] end
  if ITYPE_NAME[key] then return ITYPE_NAME[key] end
  local p = ns.db.places[key]
  if p and p.name then return p.name end
  local iid = key:match("^instance:(%d+)$")   -- not visited yet (1.4.1, Add instance): the game's name
  if iid and instanceName(iid) then return instanceName(iid) end
  local _, sub = subParts(key)
  if sub then return sub end
  -- A zone not visited yet (the starter Style, an import): the game's map name
  if key:match("^zone:%d+$") then
    local info = C_Map.GetMapInfo(tonumber(key:match("%d+")))
    if info and info.name then return info.name end
  end
  return key
end

local function zoneName(zkey)
  local p = ns.db.places[zkey]
  if p and p.name then return p.name end
  local id = zkey:match("^zone:(%d+)$")
  local info = id and C_Map.GetMapInfo(tonumber(id))
  return (info and info.name) or zkey
end

-- No place at all: the Look counts everywhere (S.LookWhere gives 0). Places that are all switched off
-- do not make it Everywhere (1.4.1): it stays under its places, paused.
local function isEverywhere(look)
  return not look.where or #look.where == 0
end

local function usesPlace(look, key)
  if key == EVERY then return isEverywhere(look), false end
  for _, s in ipairs(look.where or {}) do
    local k, off = stripOff(s)
    if k == key then return true, off end
  end
  return false
end

-- place key -> number of Looks using it, in the given Styles.
local function countIn(styles)
  local n = {}
  for _, st in ipairs(styles) do
    for _, look in ipairs(st.looks) do
      local seen = {}
      if isEverywhere(look) then n[EVERY] = (n[EVERY] or 0) + 1 end
      for _, s in ipairs(look.where or {}) do
        local k = stripOff(s)
        if not seen[k] then
          seen[k] = true
          n[k] = (n[k] or 0) + 1
        end
      end
    end
  end
  return n
end

-- Does this single place match where the player is?
local function isHere(key, env)
  if key == EVERY then return true end
  return env ~= nil and S.LookWhere({ where = { key } }, env) ~= nil
end

-- The most specific place the player is in.
local function currentKey(env)
  if not env then return nil end
  return S.PlaceKey("instance", env) or S.PlaceKey("sub", env) or S.PlaceKey("zone", env)
end

-- Looks that set a channel right now, and Looks that match but are outranked.
local function liveSets()
  local st = D.state
  local active, matching = {}, {}
  for _, look in pairs(st.source or {}) do active[look] = true end
  for _, c in ipairs(R.LiveAdds(st.cands)) do active[c.look] = true end   -- adds on top (1.4.0)
  for _, c in ipairs(R.Skipped(st.cands)) do active[c.skipped] = true end   -- ignores add-ons (1.5.0)
  for _, c in ipairs(st.cands or {}) do matching[c.look] = true end
  return active, matching
end

-- The best-ranked Look in effect that names a place, and the place of it that matches here.
local function winnerPlace(env)
  local active = liveSets()
  for _, c in ipairs(D.state.cands or {}) do
    if active[c.look] and not c.preset then   -- presets (1.4.0) are not in the player's list
      local bestK, bestS
      for _, s in ipairs(c.look.where or {}) do
        if s:sub(1, 1) ~= "~" then
          local sc = S.LookWhere({ where = { s } }, env)
          if sc and (not bestS or sc > bestS) then bestK, bestS = s, sc end
        end
      end
      if bestK then return bestK, c.look end
      if isEverywhere(c.look) then return EVERY, c.look end
    end
  end
  return nil
end

local function whenText(s)
  local neg = s:sub(1, 1) == "!"
  if neg then s = s:sub(2) end
  local t
  local tm = s:match("^time:(.+)$")
  if WHEN_TEXT[s] then t = WHEN_TEXT[s] elseif tm then t = tm else t = s end
  if neg then t = L["WHEN_NOT"]:format(t) end
  return t
end

-- The same as an icon (1.4.0, Dukul's art; the row's hover has the words): time of day and weather in
-- their own colours, the rest white; "not" = the word and the icon in red; custom hours = the clock and
-- the hours. What has no icon (other weather) stays a word.
local WHEN_ICON = { indoors = "inside-icon", outdoors = "outside", resting = "resting", combat = "in-combat",
  mounted = "mounted", swimming = "swimming", underwater = "underwater", ghost = "ghost", torch = "torch",
  fishing = "fishing", camping = "camping", weather = "weather" }
local WHEN_ART = { ["weather:rain"] = "Weather\\ui-rain", ["weather:snow"] = "Weather\\ui-snow",
  ["weather:sand"] = "Weather\\ui-sand", ["!weather"] = "Weather\\ui-clear", ["time:dawn"] = "Day\\ui-dawn-small",
  ["time:day"] = "Day\\ui-day-small", ["time:dusk"] = "Day\\ui-dusk-small", ["time:night"] = "Day\\ui-night-small" }
local WHEN_SAME = { ["!indoors"] = "outdoors", ["!outdoors"] = "indoors" }
local function whenIcon(s)
  s = WHEN_SAME[s] or s
  if WHEN_ART[s] then return "|T" .. UI.ART .. WHEN_ART[s] .. ":14|t" end   --noloc
  local neg = s:sub(1, 1) == "!"
  local k = neg and s:sub(2) or s
  local hours = k:match("^time:(%d+:%d+%-%d+:%d+)$")
  local t
  if WHEN_ICON[k] then t = neg and UI.IconText(WHEN_ICON[k], 1, 0.38, 0.31, 14) or UI.IconText(WHEN_ICON[k], 0.85, 0.85, 0.85, 14)
  elseif WHEN_ART[k] then t = "|T" .. UI.ART .. WHEN_ART[k] .. ":14|t"   --noloc
  elseif hours then t = UI.IconText("time", neg and 1 or 0.85, neg and 0.38 or 0.85, neg and 0.31 or 0.85, 14) .. " " .. hours
  else return whenText(s) end
  return neg and ("|cffff6050" .. L["WHEN_NOT"]:format(t) .. "|r") or t
end

-- All of a setting's conditions in words, "day, outdoors, rain" ("" = none)
local function whenWords(look)
  local t = {}
  for _, s in ipairs(look.when or {}) do
    if s:sub(1, 1) ~= "~" then t[#t + 1] = whenText(s) end
  end
  return table.concat(t, ", ")
end

-- The live row's tag (Dukul, 1.4.0): which of the place's Looks is in effect, as its conditions
-- (icons, the words are in the row's hover), best-ranked first, "+1" for each more. "" when none applies.
local function liveTag(key)
  local active = liveSets()
  local first, more, seen = nil, 0, {}
  for _, c in ipairs(D.state.cands or {}) do
    local l = c.look
    if active[l] and not c.preset and not seen[l] and l.on ~= false then
      local uses, off = usesPlace(l, key)
      if uses and not off then
        seen[l] = true
        if first then more = more + 1 else first = l end
      end
    end
  end
  if not first then return "" end
  local parts = {}
  for _, s in ipairs(first.when or {}) do
    if s:sub(1, 1) ~= "~" then
      local t = whenIcon(s)
      if not t:find("|", 1, true) then t = GREY .. t .. "|r" end   -- a word: what has no icon
      parts[#parts + 1] = t
    end
  end
  local tag = table.concat(parts, " ")
  if more > 0 then tag = (tag ~= "" and (tag .. " ") or "") .. GREY .. "+" .. more .. "|r" end
  return tag
end

local function valuesText(look)
  local out = {}
  for _, ch in ipairs(C.list) do
    local v = look.values and tonumber(look.values[ch.key])
    if v ~= nil then
      local s = C.Format(ch.key, v)
      if not look.absolute and v >= 0 then s = "+" .. s end
      out[#out + 1] = UI.ShortIcon(ch.key) .. " " .. s
    end
  end
  if #out == 0 then return GREY .. L["PL_NO_VALUES"] .. "|r" end
  return "|cffffffff" .. table.concat(out, "  ") .. "|r"
end

local function detailText(look, key)
  local parts = { valuesText(look) }
  local when = {}
  for _, s in ipairs(look.when or {}) do
    if s:sub(1, 1) ~= "~" then when[#when + 1] = whenIcon(s) end
  end
  if #when > 0 then parts[#parts + 1] = table.concat(when, "  ") end
  local others = 0
  for _, s in ipairs(look.where or {}) do
    if key ~= EVERY and stripOff(s) ~= key then others = others + 1 end
  end
  if others > 0 then parts[#parts + 1] = others == 1 and L["PL_OTHER_ONE"] or L["PL_OTHER_MANY"]:format(others) end
  local scope = look.scope
  if type(scope) == "table" and not scope.global and type(scope.chars) == "table" and next(scope.chars) then
    local names = {}
    for guid in pairs(scope.chars) do names[#names + 1] = ns.CharName(guid) end
    table.sort(names)
    local s = L["PL_FOR"]:format(table.concat(names, ", "))
    if not ns.ScopeOf(scope, ns.charKey) then s = GREY .. s .. "|r" end
    parts[#parts + 1] = s
  end
  return table.concat(parts, GREY .. "  /  |r")
end

-- Shared with the Look editor
ns.PlaceUI = { kindOf = kindOf, placeName = placeName, zoneName = zoneName, zoneKeyOf = zoneKeyOf, liveSets = liveSets,
                INSTANCES = INSTANCES, instanceName = instanceName, instanceKind = instanceKind, placeIcon = placeIcon }

local function changed(why)
  D.ClearHolds()
  D.state.target = nil
  D.Evaluate(why)
end

-- A list's background: a rounded dark well, as Your places in simple mode (Dukul)
local function shade(parent)
  return UI.RoundBox(parent, { radius = 8, bottom = { 0, 0, 0, 0.32 }, top = { 0, 0, 0, 0.22 } })
end

-- The tab --------------------------------------------------------------------------------------
-- The tab holds two pages: simple mode (UI/Simple.lua, the default) and this one, Advanced mode.
W.AddTab("places", L["TAB_PLACES"], function(tab)
  UI.Glow(tab, nil, 0.8)
  local page = CreateFrame("Frame", nil, tab)
  page:SetAllPoints()
  page:Hide()

  local selKey, selLook          -- selected place key, selected Look (table)
  local expanded, collapsed = {}, {}   -- zones open, groups closed (this session only)
  local activeOnly = false
  local wantJump = true          -- select the live Look on the next show of this page
  local refreshAll, selectPlace, openEditor, quickAdd

  -- Left ---------------------------------------------------------------------------------------
  local left = CreateFrame("Frame", nil, page)
  left:SetPoint("TOPLEFT", page, "TOPLEFT", 0, 0)
  left:SetPoint("BOTTOMLEFT", page, "BOTTOMLEFT", 0, 0)
  left:SetWidth(LEFT_W)

  -- The same search box as simple mode (own rounded box, round clear X; Dukul)
  local search = UI.SearchBox(left, 160, { placeholder = L["PL_SEARCH"], height = 24,
    onChange = function() if refreshAll then refreshAll() end end })
  search:SetPoint("TOPLEFT", left, "TOPLEFT", 10, -8)

  local active = UI.Check(left, { label = L["PL_ACTIVE"],
    tip = L["PL_ACTIVE_TIP"],
    get = function() return activeOnly end,
    set = function(v) activeOnly = v refreshAll() end })
  active:SetPoint("LEFT", search, "RIGHT", 10, 0)

  -- Open / close every zone (1.3.0, Dukul): a double chevron at the end of the Here line. Since 1.3.4
  -- in two steps (Dukul): all open -> the zones close -> the groups (Here, Instances, Zones) close,
  -- and back the same way: the groups open -> the zones open. In between it keeps the way it was
  -- going. Down = the next click opens, up = it closes.
  local canOpen = true       -- set by buildRows / nextStep: the next click opens
  local zonesWithSubs = {}   -- set by buildRows
  local GROUPS = { "g:here", "g:inst", "g:zones" }
  local listState = { groupClosed = false, allGroupsClosed = false, zoneOpen = false, zoneClosed = false }
  local allDir = "close"
  -- What the next click does: "zones" (close the zones), "groups" (close the groups), "openGroups",
  -- "openZones"
  local function nextStep()
    local st = listState
    if not st.groupClosed and not st.zoneClosed then allDir = "close"
    elseif st.allGroupsClosed then allDir = "open" end
    if allDir == "close" then
      return st.zoneOpen and "zones" or "groups"
    end
    return st.groupClosed and "openGroups" or "openZones"
  end
  local STEP_TIP = { zones = "PL_CLOSE_ALL", groups = "PL_CLOSE_GROUPS", openGroups = "PL_OPEN_GROUPS",
                     openZones = "PL_OPEN_ALL" }
  local allBtn = CreateFrame("Button", nil, left)
  allBtn:SetSize(20, ROW_H)
  allBtn:SetPoint("TOPRIGHT", left, "TOPRIGHT", -16, -36)
  allBtn.tex = {}
  for i, dy in ipairs({ 3, -3 }) do
    local t = allBtn:CreateTexture(nil, "ARTWORK")
    t:SetSize(13, 13)
    t:SetPoint("CENTER", allBtn, "CENTER", 0, dy)
    t:SetTexture(UI.ART .. "Buttons\\chevron")
    t:SetVertexColor(1, 0.82, 0)
    allBtn.tex[i] = t
  end
  local function allLook(over)
    local turn = canOpen and -math.pi / 2 or math.pi / 2
    for _, t in ipairs(allBtn.tex) do
      t:SetRotation(turn)
      if over then t:SetVertexColor(1, 0.94, 0.62) else t:SetVertexColor(1, 0.82, 0) end
    end
  end
  allBtn:SetScript("OnEnter", function(self)
    allLook(true)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine(L[STEP_TIP[nextStep()]], 1, 1, 1)
    GameTooltip:Show()
  end)
  allBtn:SetScript("OnLeave", function()
    allLook(false)
    GameTooltip:Hide()
  end)
  allBtn:SetScript("OnClick", function(self)
    local step = nextStep()
    if step == "zones" then expanded = {}
    elseif step == "groups" then
      collapsed = {}
      for _, g in ipairs(GROUPS) do collapsed[g] = true end
    elseif step == "openGroups" then collapsed = {}
    else
      collapsed = {}
      for _, z in ipairs(zonesWithSubs) do expanded[z] = true end
    end
    refreshAll()
    if self:IsMouseOver() then self:GetScript("OnEnter")(self) end
  end)

  local here = CreateFrame("Button", nil, left)
  here:SetPoint("TOPLEFT", left, "TOPLEFT", 8, -36)
  here:SetPoint("RIGHT", allBtn, "LEFT", -2, 0)
  here:SetHeight(ROW_H)
  UI.HoverBox(here)
  here.text = UI.Label(here, "", "GameFontHighlightSmall")
  here.text:SetPoint("LEFT", here, "LEFT", 4, 0)
  here.text:SetPoint("RIGHT", here, "RIGHT", -4, 0)
  here.text:SetWordWrap(false)
  UI.Tooltip(here, L["PL_HERE"], L["PL_HERE_TIP"])

  local treeBox = CreateFrame("Frame", nil, left)
  treeBox:SetPoint("TOPLEFT", left, "TOPLEFT", 8, -60)
  treeBox:SetPoint("BOTTOMRIGHT", left, "BOTTOMRIGHT", -18, 6)
  shade(treeBox)
  local box = CreateFrame("Frame", nil, treeBox, "WowScrollBoxList")
  box:SetAllPoints()
  local scroll = CreateFrame("EventFrame", nil, left, "MinimalScrollBar")
  scroll:SetPoint("TOPLEFT", treeBox, "TOPRIGHT", 4, 0)
  scroll:SetPoint("BOTTOMLEFT", treeBox, "BOTTOMRIGHT", 4, 0)

  -- Paste copied values (Simple / the editor's Copy, ns.valueClip) into the place's plain setting,
  -- made if missing (1.4.0, the right-click menu). Everywhere's adds on top, as its buttons make it.
  -- The copied values into a setting, turned into fixed values or changes as the setting has them
  local function applyClip(look)
    local clip = ns.valueClip
    if not clip then return end
    local base = ns.db.baseline or {}
    look.values = look.values or {}
    for k, x in pairs(clip.values or {}) do
      x = tonumber(x)
      if x ~= nil and C.byKey[k] then
        if look.absolute and not clip.absolute then x = (base[k] or 0) + x
        elseif clip.absolute and not look.absolute then x = x - (base[k] or 0) end
        look.values[k] = tonumber(C.Format(k, x))
      end
    end
  end

  -- Right-click on a setting in the list (1.4.0, Dukul): on / off, open, duplicate, copy / paste
  -- values, delete; on a preset's grey row: Make it my own, switch it off in the preset
  local function lookMenu(owner, look, isPreset)
    if not (MenuUtil and MenuUtil.CreateContextMenu) then return end
    UI.ContextMenu(owner, function(_, root)
      root:CreateTitle(look.name or "?")
      if isPreset then
        root:CreateButton(L["PRE_OWN"], function()
          UI.Confirm(ns.Presets.OwnQuestion(look), function()
            local mine = ns.Presets.MakeOwn(look)
            changed("places")
            openEditor(mine)
          end)
        end)
        root:CreateButton(L["PRE_ROW_OFF"], function() ns.Presets.SetRow(look.preset, look.key, false) refreshAll() end)
        return
      end
      root:CreateButton(look.on == false and L["PRE_ROW_ON"] or L["PRE_ROW_OFF"], function()
        look.on = look.on == false
        changed("places")
      end)
      root:CreateButton(L["PL_M_OPEN"], function() openEditor(look) end)
      root:CreateButton(L["LE_DUPLICATE"], function()
        local c = UI.DeepCopy(look)
        c.id = ns.NewID("l")
        local style = R.ActiveStyle()
        local at = #style.looks + 1
        for i, l in ipairs(style.looks) do if l == look then at = i + 1 end end
        table.insert(style.looks, at, c)
        changed("places")
        openEditor(c)
      end)
      root:CreateButton(L["PL_M_COPY"], function()
        ns.valueClip = { absolute = look.absolute and true or false, values = UI.DeepCopy(look.values or {}) }
      end)
      if ns.valueClip then
        root:CreateButton(L["PL_M_PASTE_INTO"], function() applyClip(look) changed("places") end)
      end
      root:CreateDivider()
      root:CreateButton(L["BTN_DELETE"], function()
        UI.Confirm(L["LOOK_DELETE_CONFIRM"]:format(look.name or "?"), function()
          local style = R.ActiveStyle()
          for i, l in ipairs(style.looks) do
            if l == look then table.remove(style.looks, i) break end
          end
          if selLook == look then selLook = nil end
          changed("places")
        end)
      end)
    end)
  end

  local function pasteHere(key)
    local clip = ns.valueClip
    if not clip then return end
    selectPlace(key)
    local style, every = R.ActiveStyle(), key == EVERY
    local look = ns.FindLook(style, (not every) and key or nil, {})
    if not look then
      look = { id = ns.NewID("l"), name = placeName(key), on = true, scope = { global = true }, absolute = false,
               where = every and {} or { key }, when = {}, values = {}, stack = every or nil }
      table.insert(style.looks, look)
    end
    applyClip(look)
    changed("places")
    openEditor(look)
  end

  -- Right-click on a place (1.4.0, Dukul; Forget since 1.0): Open in Simple mode, new settings here,
  -- paste, forget. The game's own menu (MenuUtil), as the other menus.
  local function forgetMenu(owner, e)
    if not (MenuUtil and MenuUtil.CreateContextMenu) or e.row ~= "place" then return end
    local every = e.key == EVERY
    local all = countIn(ns.db.styles)
    local used = all[e.key] or 0
    if kindOf(e.key) == "zone" then
      local id = e.key:match("^zone:(%d+)$")
      for k, n in pairs(all) do
        if subParts(k) == id then used = used + n end
      end
    end
    UI.ContextMenu(owner, function(_, root)
      root:CreateTitle(e.name)
      root:CreateButton(L["PL_M_SIMPLE"], function()
        W.SetAdvanced(false)
        if ns.SimplePlaces.PickPlace then ns.SimplePlaces.PickPlace({ key = (not every) and e.key or nil }) end
      end)
      root:CreateButton(L["PL_M_NEW"], function() selectPlace(e.key) quickAdd({}, nil, every) end)
      root:CreateButton(L["PL_M_NEW_NIGHT"], function()
        selectPlace(e.key)
        quickAdd({ "time:night" }, every and "SP_AT_NIGHT" or "PL_NAME_NIGHT", every)
      end)
      if ns.valueClip then root:CreateButton(L["PL_M_PASTE"], function() pasteHere(e.key) end) end
      if e.fixed then return end
      root:CreateDivider()
      local label = L["PL_FORGET"]
      if used == 1 then label = L["PL_FORGET_USED_ONE"] elseif used > 1 then label = L["PL_FORGET_USED_MANY"]:format(used) end
      local b = root:CreateButton(label, function()
        local places = ns.db.places
        places[e.key] = nil
        if kindOf(e.key) == "zone" then
          local id = e.key:match("^zone:(%d+)$")
          for k in pairs(places) do
            if subParts(k) == id then places[k] = nil end
          end
        end
        if selKey == e.key or (selKey and zoneKeyOf(selKey) == e.key) then selKey, selLook = nil, nil end
        refreshAll()
      end)
      if used > 0 and b and b.SetEnabled then pcall(b.SetEnabled, b, false) end
    end)
  end

  local view = CreateScrollBoxListLinearView()
  -- The divider under the pinned Here group is a short row of its own (as in simple mode)
  local DIVIDER_H = 12
  if view.SetElementExtentCalculator then
    view:SetElementExtentCalculator(function(_, e) return e.row == "divider" and DIVIDER_H or ROW_H end)
  else
    view:SetElementExtent(ROW_H)
  end
  view:SetElementInitializer("Button", function(row, e)
    if not row.div then
      -- Blue at both ends, gold in the middle (as on About and in simple mode)
      row.div = CreateFrame("Frame", nil, row)
      row.div:SetHeight(1)
      row.div:SetPoint("LEFT", row, "LEFT", 10, 0)
      row.div:SetPoint("RIGHT", row, "RIGHT", -10, 0)
      local B = { UI.RING_BLUE[1], UI.RING_BLUE[2], UI.RING_BLUE[3], 0.7 }
      local G = { UI.RING_GOLD[1], UI.RING_GOLD[2], UI.RING_GOLD[3], 0.7 }
      local l = row.div:CreateTexture(nil, "ARTWORK")
      l:SetPoint("TOPLEFT")
      l:SetPoint("BOTTOMRIGHT", row.div, "BOTTOM")
      UI.Gradient(l, "HORIZONTAL", B, G)
      local rr = row.div:CreateTexture(nil, "ARTWORK")
      rr:SetPoint("TOPLEFT", row.div, "TOP")
      rr:SetPoint("BOTTOMRIGHT")
      UI.Gradient(rr, "HORIZONTAL", G, B)
    end
    local isDiv = e.row == "divider"
    row.div:SetShown(isDiv)
    row:EnableMouse(not isDiv)
    if row.name then
      for _, part in ipairs({ row.name, row.count, row.arrow, row.sel, row.bar, row.dot }) do part:SetShown(not isDiv) end
    end
    if isDiv then
      row.data = nil
      return
    end
    if not row.name then
      row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
      row.sel = UI.SelBox(row)
      UI.HoverBox(row)
      row.bar = row:CreateTexture(nil, "ARTWORK")
      row.bar:SetSize(3, ROW_H - 4)
      row.bar:SetColorTexture(0.62, 0.71, 1, 1)
      row.bar:SetPoint("LEFT", row, "LEFT", 1, 0)
      -- The green dot of simple mode: in the Here group, a setting for this place is in effect
      row.dot = row:CreateTexture(nil, "ARTWORK")
      row.dot:SetSize(9, 9)
      UI.Gradient(row.dot, "VERTICAL", { 0.05, 0.55, 0.1 }, { 0.55, 1, 0.5 }, UI.ART .. "Shapes\\dot")
      row.arrow = CreateFrame("Button", nil, row)
      row.arrow:SetSize(14, 14)
      -- Our own gold disclosure chevron (Assets/chevron): right = closed, down = open (Dukul)
      row.arrowTex = row.arrow:CreateTexture(nil, "ARTWORK")
      row.arrowTex:SetAllPoints()
      row.arrowTex:SetTexture(UI.ART .. "Buttons\\chevron")
      row.arrowTex:SetVertexColor(1, 0.82, 0)
      local arrowHL = row.arrow:CreateTexture(nil, "HIGHLIGHT")
      arrowHL:SetAllPoints()
      arrowHL:SetTexture(UI.ART .. "Buttons\\chevron")
      arrowHL:SetBlendMode("ADD")
      arrowHL:SetVertexColor(1, 0.9, 0.5, 0.6)
      row.arrowHL = arrowHL
      row.count = UI.Label(row, "", "GameFontHighlightSmall")
      row.count:SetPoint("RIGHT", row, "RIGHT", -6, 0)
      row.count:SetJustifyH("RIGHT")
      row.name = UI.Label(row, "", "GameFontHighlightSmall")
      row.name:SetPoint("RIGHT", row.count, "LEFT", -4, 0)
      row.name:SetWordWrap(false)
      row:SetScript("OnEnter", function(self)
        local d = self.data
        if not d or d.row ~= "place" then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(d.name, 1, 1, 1)
        if d.key == EVERY then GameTooltip:AddLine(L["PL_EVERY_TIP"], 0.8, 0.8, 0.8, true)
        else GameTooltip:AddLine(KIND_TEXT[kindOf(d.key)] or "", 0.8, 0.8, 0.8) end
        -- Its Looks (Dukul, 1.4.0): which is in effect, which matches but is outranked
        local active, matching = liveSets()
        local SP, shown = ns.SimplePlaces, 0
        for _, look in ipairs(R.ActiveStyle().looks) do
          local uses, off = usesPlace(look, d.key)
          if uses and not off and shown < 10 then
            if shown == 0 then GameTooltip:AddLine(" ") end
            shown = shown + 1
            local name = (SP and SP.LookLabel and SP.LookLabel(look)) or look.name or "?"
            if look.on == false then
              GameTooltip:AddLine(name, 0.5, 0.5, 0.5)
            elseif active[look] then
              GameTooltip:AddDoubleLine(name, L["PL_TAG_ACTIVE"], 1, 1, 1, 0.25, 1, 0.25)
            elseif matching[look] then
              GameTooltip:AddDoubleLine(name, L["PL_TAG_MATCHES"], 1, 1, 1, 0.6, 0.6, 0.6)
            else
              GameTooltip:AddLine(name, 0.8, 0.8, 0.8)
            end
            -- An Advanced setting's name does not say its conditions, so the icons in words
            local words = not (SP and SP.IsSimple and SP.IsSimple(look)) and whenWords(look) or ""
            if words ~= "" then GameTooltip:AddLine("   " .. words, 0.6, 0.6, 0.6, true) end
          end
        end
        if not d.fixed then GameTooltip:AddLine(L["PL_FORGET_TIP"], 0.6, 0.6, 0.6) end
        GameTooltip:Show()
      end)
      row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end
    row.data = e
    local x = 4 + (e.depth or 0) * 14
    row.arrow:ClearAllPoints()
    row.arrow:SetPoint("LEFT", row, "LEFT", x, 0)
    row.arrow:SetShown(e.open ~= nil)
    if e.open ~= nil then
      local turn = e.open and -math.pi / 2 or 0
      row.arrowTex:SetRotation(turn)
      row.arrowHL:SetRotation(turn)
    end
    row.arrow:SetScript("OnClick", function()
      if e.row == "group" then collapsed[e.key] = (not collapsed[e.key]) or nil
      else expanded[e.key] = (not expanded[e.key]) or nil end
      refreshAll()
    end)
    row.name:ClearAllPoints()
    row.name:SetPoint("LEFT", row, "LEFT", x + 18, 0)
    row.name:SetPoint("RIGHT", row.count, "LEFT", -4, 0)
    row.dot:ClearAllPoints()
    row.dot:SetPoint("LEFT", row, "LEFT", x + 3, 0)
    row.dot:SetShown(e.pinned and e.live or false)
    if e.row == "group" then
      row.name:SetFontObject("GameFontNormal")
      row.name:SetText(e.name)
      row.count:SetText("")
      row.sel:Hide()
      row.bar:Hide()
    else
      row.name:SetFontObject("GameFontHighlightSmall")
      local tag = (e.live and e.pinned) and liveTag(e.key) or ""
      if tag ~= "" then tag = "  " .. tag end   -- cut first when the row is narrow
      if e.n > 0 then row.name:SetText(e.name .. tag) else row.name:SetText(GREY .. e.name .. "|r") end
      if e.n > 0 then
        if e.live then row.count:SetText("|cff40ff40(" .. e.n .. ")|r")
        else row.count:SetText("(" .. e.n .. ")") end
      else
        row.count:SetText("")
      end
      row.sel:SetShown(e.key == selKey)
      row.bar:SetShown(e.here and not e.pinned)   -- in the Here group everything is here
    end
    row:SetScript("OnClick", function(self, button)
      if e.row == "group" then
        collapsed[e.key] = (not collapsed[e.key]) or nil
        refreshAll()
      elseif button == "RightButton" then
        forgetMenu(self, e)
      else
        if e.open ~= nil and selKey == e.key then expanded[e.key] = (not expanded[e.key]) or nil
        elseif e.open == false then expanded[e.key] = true end
        selectPlace(e.key)
      end
    end)
  end)
  ScrollUtil.InitScrollBoxListWithScrollBar(box, scroll, view)
  UI.AutoHideScroll(box, scroll)

  -- The rows of the list, filtered and sorted.
  local function buildRows()
    local style = R.ActiveStyle()
    local n = countIn({ style })
    local live = {}
    local activeL = liveSets()
    for look in pairs(activeL) do
      for _, s in ipairs(look.where or {}) do
        if s:sub(1, 1) ~= "~" then live[s] = true end
      end
    end
    local env = D.state.env
    local q = (search:GetText() or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
    local function passes(key, name, ignoreQuery)
      if activeOnly and (n[key] or 0) <= 0 then return false end
      if not ignoreQuery and q ~= "" and not name:lower():find(q, 1, true) then return false end
      return true
    end
    local function entry(key, name, depth)
      return { row = "place", key = key, name = name, depth = depth, n = n[key] or 0,
               live = live[key] and isHere(key, env), here = isHere(key, env) }
    end
    local rows = {}

    -- Here, pinned at the top (1.3.0, Dukul): the instance (and its type), or the zone and the part
    -- of it you are in. Search and Active leave it alone.
    local pinned = {}
    local function pin(key, name, depth, fixed)
      local e = entry(key, name, depth)
      e.pinned, e.here, e.fixed = true, true, fixed
      e.live = live[key] or false
      pinned[#pinned + 1] = e
    end
    if env and env.instance then
      local ik = S.PlaceKey("instance", env)
      local p = ns.db.places[ik]
      pin(ik, (p and p.name) or env.instanceName or ik, 1)
      local tk = env.itype and ("itype:" .. env.itype)
      if tk and ITYPE_NAME[tk] then pin(tk, ITYPE_NAME[tk], 1, true) end
    elseif env then
      local zk, sk = S.PlaceKey("zone", env), S.PlaceKey("sub", env)
      if zk then pin(zk, zoneName(zk), 1) end
      if sk then pin(sk, placeName(sk), zk and 2 or 1) end
    end
    if #pinned > 0 then
      rows[#rows + 1] = { row = "group", key = "g:here", name = L["PL_HERE"], depth = 0, open = not collapsed["g:here"] }
      -- Closed, Here still shows the place in effect (the green dot; Dukul, 1.3.4): never hidden
      for _, e in ipairs(pinned) do
        if not collapsed["g:here"] or e.live then rows[#rows + 1] = e end
      end
    end
    -- Everywhere: always shown (search and Active leave it alone, as Here); green dot and count
    -- when one of its Looks is in effect
    local everyLive = false
    for look in pairs(activeL) do if isEverywhere(look) then everyLive = true end end
    local ev = entry(EVERY, L["EVERYWHERE"], 0)
    ev.pinned, ev.fixed, ev.live, ev.here = true, true, everyLive, true
    rows[#rows + 1] = ev
    rows[#rows + 1] = { row = "divider", key = "g:div" }

    -- Instances
    local inst = {}
    for _, it in ipairs(ITYPES) do
      if passes(it.key, it.name) then
        local e = entry(it.key, it.name, 1)
        e.fixed = true
        inst[#inst + 1] = e
      end
    end
    -- Instance places the active Style's settings use but that have no place record: added from the
    -- editor's Add instance and never visited, or an old arena / scenario setting (1.4.1, Dukul)
    local used, seenIT = {}, {}
    for _, look in ipairs(style.looks) do
      for _, w in ipairs(look.where or {}) do
        local k = stripOff(w)
        if kindOf(k) == "instance" and not ns.db.places[k] then used[k] = true
        elseif kindOf(k) == "itype" and ITYPE_NAME[k] and not seenIT[k] then
          seenIT[k] = true
          local listed = false
          for _, it in ipairs(ITYPES) do if it.key == k then listed = true end end
          if not listed and passes(k, ITYPE_NAME[k]) then
            local e = entry(k, ITYPE_NAME[k], 1)
            e.fixed = true
            inst[#inst + 1] = e
          end
        end
      end
    end
    local named = {}
    for key, p in pairs(ns.db.places) do
      if kindOf(key) == "instance" then
        local name = p.name or key
        if passes(key, name) then named[#named + 1] = entry(key, name, 1) end
      end
    end
    for key in pairs(used) do
      local name = placeName(key)
      if passes(key, name) then named[#named + 1] = entry(key, name, 1) end
    end
    table.sort(named, function(a, b) return a.name < b.name end)
    for _, e in ipairs(named) do inst[#inst + 1] = e end

    -- Zones and their subzones
    local zones = {}
    local function zone(zkey)
      if not zones[zkey] then zones[zkey] = { key = zkey, name = zoneName(zkey), subs = {} } end
      return zones[zkey]
    end
    for key, p in pairs(ns.db.places) do
      local k = kindOf(key)
      if k == "zone" then zone(key)
      elseif k == "sub" then
        local z = zone(zoneKeyOf(key))
        z.subs[#z.subs + 1] = { key = key, name = p.name or select(2, subParts(key)) or key }
      end
    end
    local zlist = {}
    for _, z in pairs(zones) do zlist[#zlist + 1] = z end
    table.sort(zlist, function(a, b) return a.name < b.name end)
    local zrows = {}
    zonesWithSubs = {}
    local zoneOpen, zoneClosed = false, false
    for _, z in ipairs(zlist) do
      if #z.subs > 0 then zonesWithSubs[#zonesWithSubs + 1] = z.key end
      local zoneHit = passes(z.key, z.name)
      table.sort(z.subs, function(a, b) return a.name < b.name end)
      local subs = {}
      for _, s in ipairs(z.subs) do
        if passes(s.key, s.name, zoneHit) then subs[#subs + 1] = s end
      end
      -- A zone with active subzones stays in the Active list, greyed if it has no Look itself
      if zoneHit or #subs > 0 then
        local e = entry(z.key, z.name, 1)
        if #subs > 0 then
          local open = expanded[z.key] or (q ~= "" and not zoneHit)
          e.open = open and true or false
          if open then zoneOpen = true else zoneClosed = true end
          zrows[#zrows + 1] = e
          if open then
            for _, s in ipairs(subs) do zrows[#zrows + 1] = entry(s.key, s.name, 2) end
          end
        else
          zrows[#zrows + 1] = e
        end
      end
    end

    local filtering = activeOnly or q ~= ""
    if #inst > 0 or not filtering then
      rows[#rows + 1] = { row = "group", key = "g:inst", name = L["PL_INSTANCES"], depth = 0, open = not collapsed["g:inst"] }
      if not collapsed["g:inst"] then for _, e in ipairs(inst) do rows[#rows + 1] = e end end
    end
    if #zrows > 0 or not filtering then
      rows[#rows + 1] = { row = "group", key = "g:zones", name = L["PL_ZONES"], depth = 0, open = not collapsed["g:zones"] }
      if not collapsed["g:zones"] then for _, e in ipairs(zrows) do rows[#rows + 1] = e end end
    end
    -- Only the groups that are in the list count (Here is there while you stand somewhere known)
    local shown, shut = 0, 0
    for _, r in ipairs(rows) do
      if r.row == "group" then
        shown = shown + 1
        if not r.open then shut = shut + 1 end
      end
    end
    listState.groupClosed = shut > 0
    listState.allGroupsClosed = shown > 0 and shut == shown
    listState.zoneOpen, listState.zoneClosed = zoneOpen, zoneClosed
    local step = nextStep()
    canOpen = step == "openGroups" or step == "openZones"
    allLook(allBtn:IsMouseOver())
    return rows
  end

  local function refreshTree()
    local rows = buildRows()
    local ok = pcall(box.SetDataProvider, box, CreateDataProvider(rows), ScrollBoxConstants and ScrollBoxConstants.RetainScrollPosition)
    if not ok then box:SetDataProvider(CreateDataProvider(rows)) end
    return rows
  end

  local function scrollTo(key)
    if not (box.ScrollToElementDataByPredicate and ScrollBoxConstants) then return end
    pcall(box.ScrollToElementDataByPredicate, box, function(e) return e.key == key end,
      ScrollBoxConstants.AlignCenter, ScrollBoxConstants.NoScrollInterpolation)
  end

  local function refreshHere()
    local main, zone = ns.HereParts()   -- the part first (1.4.0, Dukul)
    local text = main .. (zone and ("  |cff9d9d9d" .. zone .. "|r") or "")
    -- Dukul's here icon in place of "Here:" (1.4.0; the row's hover names it)
    here.text:SetText(UI.IconText("here", 0.62, 0.71, 1) .. " " .. text)   --noloc
  end

  -- Right --------------------------------------------------------------------------------------
  local right = CreateFrame("Frame", nil, page)
  right:SetPoint("TOPLEFT", page, "TOPLEFT", LEFT_W + 14, 0)
  right:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", -8, 0)

  local empty = UI.Label(right, L["PL_PICK"], "GameFontHighlight")
  empty:SetPoint("CENTER")

  local detail = CreateFrame("Frame", nil, right)
  detail:SetAllPoints()

  local title = UI.Header(detail, "")
  title:SetFontObject("GameFontNormalLarge")
  UI.Slug(title)
  title:SetPoint("TOPLEFT", detail, "TOPLEFT", 4, -12)
  title:SetPoint("RIGHT", detail, "RIGHT", -4, 0)
  title:SetWordWrap(false)
  local kindLine = UI.Label(detail, "")
  kindLine:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -4)
  kindLine:SetTextColor(0.7, 0.7, 0.7)
  -- Hover over the line: what the style icon in it means (1.4.0, Dukul)
  local kindHover = CreateFrame("Frame", nil, detail)
  kindHover:SetAllPoints(kindLine)
  kindHover:EnableMouse(true)
  UI.Tooltip(kindHover, L["WIN_STRIP_STYLE"], L["WIN_STRIP_STYLE_TIP"])

  local listHead = UI.Header(detail, L["PL_LOOKS_HEAD"])
  listHead:SetPoint("TOPLEFT", detail, "TOPLEFT", 4, -60)

  local lookArea = CreateFrame("Frame", nil, detail)
  lookArea:SetPoint("TOPLEFT", detail, "TOPLEFT", 0, -78)
  lookArea:SetPoint("BOTTOMRIGHT", detail, "BOTTOMRIGHT", -16, 42)
  shade(lookArea)
  local lookBox = CreateFrame("Frame", nil, lookArea, "WowScrollBoxList")
  lookBox:SetAllPoints()
  local lookScroll = CreateFrame("EventFrame", nil, detail, "MinimalScrollBar")
  lookScroll:SetPoint("TOPLEFT", lookArea, "TOPRIGHT", 4, 0)
  lookScroll:SetPoint("BOTTOMLEFT", lookArea, "BOTTOMRIGHT", 4, 0)
  local noLooks = UI.Label(lookArea, L["PL_NO_LOOKS"])
  noLooks:SetPoint("CENTER")
  noLooks:SetTextColor(0.7, 0.7, 0.7)

  local refreshRight
  local lookView = CreateScrollBoxListLinearView()
  lookView:SetElementExtent(LOOK_H)
  lookView:SetElementInitializer("Button", function(row, e)
    if not row.name then
      row.sel = row:CreateTexture(nil, "BACKGROUND", nil, 2)
      row.sel:SetAllPoints()
      row.sel:SetColorTexture(1, 0.82, 0, 0.2)
      UI.HoverBox(row)
      row.on = UI.Switch(row, {})
      row.on:SetPoint("LEFT", row, "LEFT", 6, 0)
      UI.Tooltip(row.on, L["ON_OFF"], L["LOOK_OFF_TIP"])
      -- Delete: Dukul's icon, only while the mouse is on the row (1.4.0); also in the right-click menu
      row.del = UI.Button(row, "", 26, nil, 22)
      row.del:SetKind("danger")
      row.del:SetGlyph("delete", 14, UI.ICONS .. "delete")
      row.del:SetPoint("RIGHT", row, "RIGHT", -6, 0)
      UI.Tooltip(row.del, L["BTN_DELETE"])
      -- The conditions' icons in words (1.4.0)
      row:HookScript("OnEnter", function(self)
        local words = self.look and whenWords(self.look) or ""
        if words == "" then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(self.look.name or "?", 1, 1, 1)
        GameTooltip:AddLine(words, 0.8, 0.8, 0.8, true)
        GameTooltip:Show()
      end)
      row:HookScript("OnLeave", function(self) if GameTooltip:IsOwned(self) then GameTooltip:Hide() end end)
      row.hover = function() row.del:SetAlpha(row:IsMouseOver() and 1 or 0) end
      for _, w in ipairs({ row, row.on, row.del }) do
        w:HookScript("OnEnter", row.hover)
        w:HookScript("OnLeave", row.hover)
      end
      row.tag = UI.Label(row, "", "GameFontHighlightSmall")
      row.tag:SetPoint("TOPRIGHT", row, "TOPRIGHT", -40, -4)
      row.tag:SetJustifyH("RIGHT")
      row.name = UI.Label(row, "", "GameFontHighlight")
      row.name:SetPoint("TOPLEFT", row, "TOPLEFT", 48, -3)
      row.name:SetPoint("RIGHT", row.tag, "LEFT", -6, 0)
      row.name:SetWordWrap(false)
      row.info = UI.Label(row, "", "GameFontHighlightSmall")
      row.info:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -2)
      row.info:SetPoint("RIGHT", row.del, "LEFT", -8, 0)
      row.info:SetWordWrap(false)
      row.info:SetTextColor(0.75, 0.75, 0.75)
    end
    local look = e.look
    row.look = look
    -- "+" before a setting that adds on top (1.4.0, Dukul): it never wins or loses, it adds
    local plus = look.stack and "|cffffd100+|r " or ""
    row.on:SetShown(not e.preset)
    row.del:SetShown(not e.preset)
    row.hover()
    if e.preset then
      -- A preset's setting: grey, no switch / Delete; a click copies it into your settings
      -- the preset's icon in place of "Recommended:" (Dukul, 1.4.0)
      row.name:SetText(plus .. UI.IconText(look.preset, 0.62, 0.62, 0.62, 14) .. " " .. GREY .. (look.label or look.name or "?") .. "|r")
      row.info:SetText(detailText(look, selKey))
      local ptag = GREY .. L["PL_TAG_PRESET"] .. "|r"
      if ns.Presets.OwnedBy(look) then ptag = GREY .. L["PRE_ROW_YOURS"] .. "|r"   -- your copy replaces it
      elseif e.active then ptag = "|cff40ff40" .. L["PL_TAG_ACTIVE"] .. "|r  " .. ptag end
      row.tag:SetText(ptag)
      row.sel:Hide()
      row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
      row:SetScript("OnClick", function(self, button)
        if button == "RightButton" then lookMenu(self, look, true) return end
        UI.Confirm(ns.Presets.OwnQuestion(look), function()
          local mine = ns.Presets.MakeOwn(look)
          changed("places")
          openEditor(mine)
        end)
      end)
      return
    end
    local name = plus .. (look.name or "?")
    if e.placeOff then name = name .. GREY .. "  " .. L["PL_PLACE_OFF"] .. "|r" end
    row.name:SetText(name)
    if look.on == false then row.name:SetTextColor(0.6, 0.6, 0.6) else row.name:SetTextColor(1, 1, 1) end
    row.info:SetText(detailText(look, selKey))
    local tag = ""
    if look.on == false then tag = GREY .. L["PL_TAG_OFF"] .. "|r"
    elseif e.active then tag = "|cff40ff40" .. L["PL_TAG_ACTIVE"] .. "|r"
    elseif e.matching then tag = GREY .. L["PL_TAG_MATCHES"] .. "|r" end
    row.tag:SetText(tag)
    row.sel:SetShown(false)   -- no selected look here (Dukul, 1.4.0: a click opens it; gold after Back looked odd)
    row.on:SetChecked(look.on ~= false, true)
    row.on.onToggle = function(self)
      look.on = self:GetChecked() and true or false
      changed("places")
    end
    row.del:SetScript("OnClick", function()
      UI.Confirm(L["LOOK_DELETE_CONFIRM"]:format(look.name or "?"), function()
        local style = R.ActiveStyle()
        for i, l in ipairs(style.looks) do
          if l == look then table.remove(style.looks, i) break end
        end
        if selLook == look then selLook = nil end
        changed("places")
      end)
    end)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row:SetScript("OnClick", function(self, button)
      if button == "RightButton" then lookMenu(self, look) return end
      openEditor(look)
    end)
  end)
  ScrollUtil.InitScrollBoxListWithScrollBar(lookBox, lookScroll, lookView)
  UI.AutoHideScroll(lookBox, lookScroll)

  -- Quick-add: values = what is on screen where it differs from what Duskfall shows (as /dusk save).
  -- stack: the new Look adds on top (1.4.0: the Everywhere buttons)
  quickAdd = function(when, nameKey, stack)
    if not selKey then return end
    local style = R.ActiveStyle()
    local every = selKey == EVERY
    local existing = ns.FindLook(style, (not every) and selKey or nil, when)
    if existing then
      ns.Print(L["PL_EXISTS"], existing.name or "?")
      openEditor(existing)
      return
    end
    local values, n = {}, 0
    local cur, base = C.ReadAll(), ns.db.baseline
    if cur and base then
      local target = D.state.target or base
      for _, ch in ipairs(C.list) do
        local k = ch.key
        if not C.Same(k, cur[k], target[k]) then
          values[k] = tonumber(C.Format(k, cur[k] - base[k]))
          n = n + 1
        end
      end
    end
    local name = nameKey and L[nameKey]:format(placeName(selKey)) or placeName(selKey)
    local look = { id = ns.NewID("l"), name = name, on = true, scope = { global = true }, absolute = false,
                   where = every and {} or { selKey }, when = when, values = values, stack = stack or nil }
    table.insert(style.looks, look)
    if n > 0 then ns.Print(L["PL_ADDED"], name) end
    changed("places")
    openEditor(look)
  end

  local addAny = UI.Button(detail, L["PL_ADD_ANY"], 120, function() quickAdd({}, nil) end)
  addAny:SetPoint("BOTTOMLEFT", detail, "BOTTOMLEFT", 0, 10)
  UI.Tooltip(addAny, L["PL_ADD_ANY"], L["PL_ADD_ANY_TIP"])
  local addIn = UI.Button(detail, L["PL_ADD_IN"], 120, function() quickAdd({ "indoors" }, "PL_NAME_INDOORS") end)
  addIn:SetPoint("LEFT", addAny, "RIGHT", 8, 0)
  UI.Tooltip(addIn, L["PL_ADD_IN"], L["PL_ADD_IN_TIP"])
  local addNight = UI.Button(detail, L["PL_ADD_NIGHT"], 120, function() quickAdd({ "time:night" }, "PL_NAME_NIGHT") end)
  addNight:SetPoint("LEFT", addIn, "RIGHT", 8, 0)
  UI.Tooltip(addNight, L["PL_ADD_NIGHT"], L["PL_ADD_NIGHT_TIP"])

  -- The Everywhere page has its own four (1.3.2, Dukul): bad weather, rain, snow, night; named as
  -- simple mode names them ("Everywhere in rain"), so rain / snow / night also show there
  local everyAdd, EVERY_ADD_KEYS = {}, {}
  for i, a in ipairs({
    -- 1.4.0 (Dukul): Always, no conditions; adds on top like the others (a plain Everywhere that
    -- competed would lose to every place and stop presets for its values everywhere)
    { {}, "PL_EVERY_ALWAYS", "PL_EVERY_ALWAYS_TIP", nil },
    { { "weather" }, "PL_EVERY_BAD", "PL_EVERY_BAD_TIP", "PL_EVERY_NAME_BAD" },
    { { "weather:rain" }, "PL_EVERY_RAIN", "PL_EVERY_RAIN_TIP", "SP_WX_RAIN" },
    { { "weather:snow" }, "PL_EVERY_SNOW", "PL_EVERY_SNOW_TIP", "SP_WX_SNOW" },
    { { "time:night" }, "PL_EVERY_NIGHT", "PL_EVERY_NIGHT_TIP", "SP_AT_NIGHT" },
  }) do
    EVERY_ADD_KEYS[i] = a[2]
    local b = UI.Button(detail, L[a[2]], 90, function() quickAdd(a[1], a[4], true) end)
    if i == 1 then b:SetPoint("BOTTOMLEFT", detail, "BOTTOMLEFT", 0, 10)
    else b:SetPoint("LEFT", everyAdd[i - 1], "RIGHT", 8, 0) end
    UI.Tooltip(b, L[a[2]], L[a[3]])
    b:Hide()
    everyAdd[i] = b
  end

  -- The buttons share the width of the Looks list above (it stops 16 px short of the right: scrollbar)
  local function sizeAdd()
    local w = (detail:GetWidth() or 0) - 16
    if w <= 0 then return end
    local each = math.floor((w - 2 * 8) / 3)
    for _, b in ipairs({ addAny, addIn, addNight }) do b:SetWidth(each) end
    -- Five buttons (1.4.0): each as wide as its label needs, the room left shared out evenly, so
    -- "+ Schlechtes Wetter" fits beside "+ Regen" (Dukul: worried it would not fit)
    local need, total = {}, 0
    for i, b in ipairs(everyAdd) do
      -- measured at full size: wide first, so the label is not shrunk from an earlier fit
      b:SetWidth(400)
      b:SetText(L[EVERY_ADD_KEYS[i]])
      local fs = b:GetFontString()
      need[i] = math.ceil((fs and fs:GetUnboundedStringWidth() or 60) + 24)
      total = total + need[i]
    end
    local spare = math.max(0, (w - (#everyAdd - 1) * 8) - total)
    for i, b in ipairs(everyAdd) do
      local bw = need[i] + math.floor(spare / #everyAdd)
      if total > w - (#everyAdd - 1) * 8 then bw = math.floor((w - (#everyAdd - 1) * 8) * need[i] / total) end
      b:SetWidth(bw)
      b:SetText(L[EVERY_ADD_KEYS[i]])   -- fitted again to its final width
    end
  end
  detail:HookScript("OnSizeChanged", sizeAdd)
  sizeAdd()

  local clickTip = UI.Label(detail, L["PL_CLICK_TIP"])
  clickTip:SetPoint("LEFT", listHead, "RIGHT", 10, 0)
  clickTip:SetTextColor(0.65, 0.65, 0.65)

  refreshRight = function()
    if not selKey then
      detail:Hide()
      empty:Show()
      return
    end
    empty:Hide()
    detail:Show()
    title:SetText(placeName(selKey))
    local k = kindOf(selKey)
    local every = selKey == EVERY
    local kind = KIND_TEXT[k] or ""
    if k == "sub" then kind = L["PL_SUB_OF"]:format(kind, zoneName(zoneKeyOf(selKey))) end
    if every then kind = L["PL_EVERY_KIND"] end
    for _, b in ipairs({ addAny, addIn, addNight }) do b:SetShown(not every) end
    for _, b in ipairs(everyAdd) do b:SetShown(every) end
    listHead:SetText(every and L["PL_EVERY_HEAD"] or L["PL_LOOKS_HEAD"])
    local style = R.ActiveStyle()
    kindLine:SetText(kind .. "     " .. UI.IconText("style", 0.7, 0.7, 0.7) .. " |cffffffff" .. (style.name or "?") .. "|r")   --noloc

    local activeL, matching = liveSets()
    local rows = {}
    local stillThere = false
    for _, look in ipairs(style.looks) do
      local uses, off = usesPlace(look, selKey)
      if uses then
        rows[#rows + 1] = { look = look, placeOff = off, active = activeL[look], matching = matching[look] }
        if look == selLook then stillThere = true end
      end
    end
    -- The presets' settings for this place, grey, after yours (C-09 step D): click = Make it my own
    for _, look in ipairs(ns.Presets and ns.Presets.Looks() or {}) do
      local uses, off = usesPlace(look, selKey)
      if uses and not off then
        rows[#rows + 1] = { look = look, preset = true, active = activeL[look], matching = matching[look] }
      end
    end
    if selLook and not stillThere then selLook = nil end
    local ok = pcall(lookBox.SetDataProvider, lookBox, CreateDataProvider(rows), ScrollBoxConstants and ScrollBoxConstants.RetainScrollPosition)
    if not ok then lookBox:SetDataProvider(CreateDataProvider(rows)) end
    noLooks:SetShown(#rows == 0)
    -- Indoors never counts in instances (IsIndoors is false there, A7)
    addIn:SetEnabled(k == "sub" or k == "zone")
  end

  -- The editor covers the whole tab; Back (or ESC) comes back to the list.
  local editor = ns.LookEditor.Create(page, { onClose = function()
    left:Show()
    right:Show()
    refreshAll()
  end })
  openEditor = function(look)
    selLook = look
    left:Hide()
    right:Hide()
    editor:Open(look, selKey)
  end
  page.Back = function()
    if editor:IsShown() then
      editor:Close()
      return true
    end
    return false
  end

  selectPlace = function(key)
    if selKey ~= key then selLook = nil end
    selKey = key
    refreshAll()
  end

  refreshAll = function()
    if not page:IsVisible() then return end
    if editor:IsShown() then
      editor:RefreshNow()
      return
    end
    refreshHere()
    refreshTree()
    refreshRight()
  end

  -- Select a place, open what hides it, clear the filters if they hide it, and scroll to it.
  local function reveal(key, look)
    selKey, selLook = key, look
    collapsed[groupOf(key)] = nil
    local z = zoneKeyOf(key)
    if z then expanded[z] = true end
    local rows = refreshTree()
    local found = false
    for _, e in ipairs(rows) do if e.key == key then found = true break end end
    if not found then
      activeOnly = false
      active:Refresh()
      search:SetText("")
    end
    refreshAll()
    scrollTo(key)
  end

  local function jump(useWinner)
    local env = D.state.env or S.Snapshot()
    local key, look
    if useWinner then key, look = winnerPlace(env) end
    if not key then key = currentKey(env) end
    if not key then refreshAll() return end
    reveal(key, look)
  end

  here:SetScript("OnClick", function() jump(false) end)

  page:SetScript("OnShow", function()
    if wantJump then
      wantJump = false
      -- An open editor stays open (close the window to look at the world, open it again)
      if editor:IsShown() then refreshAll() else jump(true) end
    else
      refreshAll()
    end
  end)
  W.frame:HookScript("OnHide", function() wantJump = true end)
  ns.Listen("EVALUATED", function() refreshAll() end)
  refreshRight()

  -- Simple mode, and the switch between the two -------------------------------------------------
  -- A Look simple mode can't show opens here, in the editor.
  local function openLook(look)
    W.SetAdvanced(true)
    local key
    for _, s in ipairs(look.where or {}) do
      if s:sub(1, 1) ~= "~" then key = s break end
    end
    if key then reveal(key, look) end
    openEditor(look)
  end
  local simple = ns.SimplePlaces.Create(tab, { openAdvanced = openLook })
  local function showMode()
    local adv = ns.cfg.advanced and true or false
    simple:SetShown(not adv)
    page:SetShown(adv)
  end
  tab.Back = function()
    if page:IsShown() and page.Back then return page.Back() end
    return false
  end
  -- Switching to Advanced while a setting is open in simple mode opens that setting (Dukul)
  local opening = false
  ns.Listen("MODE", function(adv)
    if adv and not opening and simple:IsShown() and simple.CurrentLook then
      local look = simple.CurrentLook()
      if look then
        opening = true
        ns.Safe(openLook, "open advanced", look)
        opening = false
      end
    end
    showMode()
  end)
  showMode()
end, "left")
