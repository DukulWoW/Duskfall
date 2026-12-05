-- Duskfall UI/PresetsTab.lua: the Presets tab, between Styles and HDR (C-09 step C, 1.4.0, Dukul).
-- One card per preset (switch, what it holds, what it changes where you stand), a notice when one of
-- the player's own settings stops presets for a value everywhere ("Make it add on top"), and the
-- Your setup card (room, atmosphere or visibility, headroom). The presets themselves:
-- Core/Presets.lua; the layer: Core/Resolver.lua.
local ADDON, ns = ...
local L = ns.L
local UI, W, C, D = ns.UI, ns.Window, ns.Channels, ns.Detect
local P = ns.Presets

-- "G +0.08  B +2" for a preset setting, after headroom (what it really adds)
local function valuesText(look)
  local out = {}
  for _, ch in ipairs(C.list) do
    local x = look.values and tonumber(look.values[ch.key])
    if x then
      local d = tonumber(C.Format(ch.key, P.Adjust(ch.key, x))) or 0
      if d ~= 0 then out[#out + 1] = UI.ShortIcon(ch.key) .. " " .. (d > 0 and "+" or "") .. C.Format(ch.key, d) end
    end
  end
  return table.concat(out, "  ")
end

-- One value of a preset setting after headroom, "+0.08", or "" when it does not set it (or rounds to 0)
local function valueOne(look, k)
  local x = look.values and tonumber(look.values[k])
  if not x then return "" end
  local d = tonumber(C.Format(k, P.Adjust(k, x))) or 0
  if d == 0 then return "" end
  return (d > 0 and "+" or "") .. C.Format(k, d)
end
local VAL_COL = 62   -- the Advanced list's value columns (Dukul: icons in line, air between values)

-- A player setting's name as the places list gives it
local function lookName(look)
  local SP = ns.SimplePlaces
  return (SP and SP.LookLabel and SP.LookLabel(look)) or look.name or "?"
end

-- The player's own settings that stop presets for a value everywhere: on, for this character, not
-- adding on top, no Where and no active When (places all off = paused, not everywhere). Returns
-- { look, channels = { labels } } or nil.
local function blocker()
  local style = ns.Resolver.ActiveStyle()
  for _, look in ipairs(style.looks) do
    if look.on ~= false and not look.stack and ns.ScopeOf(look.scope, ns.charKey) then
      local scoped = look.where ~= nil and #look.where > 0
      for _, s in ipairs(look.when or {}) do if s:sub(1, 1) ~= "~" then scoped = true end end
      if not scoped then
        local chans = {}
        for _, ch in ipairs(C.list) do
          if look.values and look.values[ch.key] ~= nil then chans[#chans + 1] = ch.label end
        end
        if #chans > 0 then return { look = look, channels = chans } end
      end
    end
  end
  return nil
end

-- Turn a setting into one that adds on top (fixed values become changes, the screen stays the same
-- where it wins), as the Look editor's switch does.
local function makeStack(look)
  if look.absolute then
    local base = ns.db.baseline or {}
    for _, ch in ipairs(C.list) do
      local x = look.values and tonumber(look.values[ch.key])
      if x ~= nil then look.values[ch.key] = tonumber(C.Format(ch.key, x - (base[ch.key] or 0))) end
    end
    look.absolute = false
  end
  look.stack = true
  D.Evaluate("edit")
end

-- "+0.08" values in green with their icons (the Here now card: what is in effect, as the live rows)
local function greenValues(look)
  local out = {}
  for _, ch in ipairs(C.list) do
    local x = look.values and tonumber(look.values[ch.key])
    if x then
      local d = tonumber(C.Format(ch.key, P.Adjust(ch.key, x))) or 0
      if d ~= 0 then
        out[#out + 1] = UI.ShortIcon(ch.key, 0.25, 1, 0.25) .. " |cff40ff40" .. (d > 0 and "+" or "") .. C.Format(ch.key, d) .. "|r"
      end
    end
  end
  return table.concat(out, "  ")
end

-- The kind of place a preset setting is for, as an icon (Dukul's art, 1.4.1): zone, cave (the presets'
-- parts of zones are caves), dungeon, raid. "" for one with no place (Night, Indoors: their own icons)
local PLACE_ICON = { zone = "zone", sub = "cave" }   --noloc
local ITYPE_ICON = { party = "dungeon", raid = "raid" }   --noloc
local function placeIcon(look, r, g, b)
  local w = look.where and look.where[1]
  if not w then return "" end
  local kind, rest = w:match("^(%a+):(.+)$")
  local key = PLACE_ICON[kind] or (kind == "itype" and ITYPE_ICON[rest])
  return key and UI.IconText(key, r or 1, g or 0.82, b or 0, 14) or ""
end

-- Where you stand: what preset `id` changes (its settings, as "Name +0.08"), and which of its values
-- your own settings decide ({ [your look] = { value labels } })
local function hereInfo(id)
  local st = D.state
  local src, parts, yours = st.source or {}, {}, {}
  local names, totals = {}, {}   -- the settings' names, and what they add together per value
  for _, c in ipairs(st.cands or {}) do
    local look = c.look
    if c.preset and look.preset == id and c.skipped then
      -- turned off by a setting that ignores such add-ons here (1.5.0): in the hover, orange
      parts[#parts + 1] = "|cffff9f40" .. L["PRE_SKIPPED"]:format(look.label or look.name or "?", lookName(c.skipped)) .. "|r"
    elseif c.preset and look.preset == id then
      local counts = false
      if c.stack then
        counts = (c.share or 1) > 0
      else
        for _, ch in ipairs(C.list) do
          local k = ch.key
          if look.values[k] ~= nil then
            if src[k] == look then counts = true
            elseif src[k] and not src[k].preset then yours[src[k]] = yours[src[k]] or {} table.insert(yours[src[k]], ch.label) end
          end
        end
      end
      if counts then
        local v = greenValues(look)
        if v ~= "" then
          -- Indoors, Night...: the condition's icon before the word (Dukul, 1.4.0); the place's kind
          -- first (1.4.1), so every name starts with an icon and needs no bullet between them
          -- gold as in the Advanced list (1.4.1, Dukul); the preset's own icon in front is blue
          local _, icons = ns.SimplePlaces.Parts(look, 1, 0.82, 0)
          local pi = placeIcon(look, 1, 0.82, 0)
          if pi ~= "" then icons = pi .. (icons ~= "" and (" " .. icons) or "") end
          local label = (icons ~= "" and (icons .. " ") or "") .. look.label
          parts[#parts + 1] = "|cffffffff" .. label .. "|r  " .. v
          names[#names + 1] = label
          for _, ch in ipairs(C.list) do
            local k = ch.key
            local x = look.values and tonumber(look.values[k])
            if x and (c.stack or src[k] == look) then
              totals[k] = (totals[k] or 0) + P.Adjust(k, x) * (c.stack and (c.share or 1) or 1)
            end
          end
        end
      end
    end
  end
  return parts, yours, names, totals
end

-- What the presets add here together, green with the icons ("" when it rounds to nothing)
local function greenTotals(totals)
  local out = {}
  for _, ch in ipairs(C.list) do
    local d = tonumber(C.Format(ch.key, totals[ch.key] or 0)) or 0
    if d ~= 0 then
      out[#out + 1] = UI.ShortIcon(ch.key, 0.25, 1, 0.25) .. " |cff40ff40" .. (d > 0 and "+" or "") .. C.Format(ch.key, d) .. "|r"
    end
  end
  return table.concat(out, "   ")
end

-- Preset id's settings that change something where you stand (the Advanced list shows them green)
local function liveSet(id)
  local st, set = D.state, {}
  local src = st.source or {}
  for _, c in ipairs(st.cands or {}) do
    if c.preset and c.look.preset == id then
      if c.stack then
        if (c.share or 1) > 0 then set[c.look] = true end
      else
        for k in pairs(c.look.values or {}) do if src[k] == c.look then set[c.look] = true end end
      end
    end
  end
  return set
end

W.AddTab("presets", L["TAB_PRESETS"], function(page)
  UI.Glow(page, nil, 0.8)
  local FULL_W = 728
  local controls = {}
  local function refresh() for _, c in ipairs(controls) do if c.Refresh then c:Refresh() end end end

  local title = UI.Label(page, L["TAB_PRESETS"], "GameFontNormalHuge")
  title:SetPoint("TOPLEFT", page, "TOPLEFT", 14, -14)
  -- "?" beside the title, as on HDR: opens Help on Presets (Dukul)
  local help = UI.HelpIcon(page, "presets", L["TAB_PRESETS"], L["PRE_INTRO"])
  help:SetPoint("LEFT", title, "RIGHT", 8, 0)
  local intro = UI.Label(page, L["PRE_INTRO"])
  intro:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -8)
  intro:SetWidth(FULL_W)
  intro:SetTextColor(0.7, 0.7, 0.7)
  -- under the title and the intro, the same in both modes (1.4.1, Dukul: the intro in Advanced too, so
  -- the cards line up between the modes); the main switch's "On" reaches down to about -60
  local function top() return -72 end
  -- The main switch, top right as on Settings (Dukul): every preset on / off, each keeps its own
  local all = UI.Switch(page, { label = L["TAB_PRESETS"], big = true, labelLeft = true, tip = L["PRE_ALL_TIP"],
    get = function() return P.AllOn() end,
    set = function(v) P.SetAll(v) refresh() end })
  -- Right edge in line with the card switches (card edge 12 + 24), label on the title's line (Dukul)
  UI.AlignToTitle(all, title, -36)
  controls[#controls + 1] = all

  -- The notice (only when one of your settings stops presets for a value everywhere)
  local notice = CreateFrame("Frame", nil, page)
  notice:SetPoint("TOPLEFT", page, "TOPLEFT", 12, -72)
  notice:SetSize(FULL_W, 40)
  notice:SetFrameLevel(page:GetFrameLevel())
  UI.RoundBox(notice, { radius = 8, bottom = { 0.12, 0.05, 0.01, 0.55 }, top = { 0.3, 0.14, 0.04, 0.45 },
    border = { 1, 0.6, 0.25, 0.5 } })
  local nText = UI.Label(notice, "", "GameFontHighlight")
  nText:SetPoint("LEFT", notice, "LEFT", 14, 0)
  nText:SetPoint("RIGHT", notice, "RIGHT", -190, 0)
  nText:SetWordWrap(true)
  nText:SetTextColor(1, 0.8, 0.6)
  local current
  local nBtn = UI.Button(notice, L["PRE_MAKE_STACK"], 168, function()
    local look = current and current.look
    if not look then return end
    UI.Confirm(L["PRE_STACK_Q"]:format(lookName(look)), function() makeStack(look) refresh() end)
  end, 24)
  nBtn:SetPoint("RIGHT", notice, "RIGHT", -12, 0)
  UI.Tooltip(nBtn, L["PRE_MAKE_STACK"], L["PRE_MAKE_STACK_TIP"])
  notice.Refresh = function()
    current = blocker()
    notice:SetShown(current ~= nil)
    if current then
      nText:SetText(L["PRE_BLOCKED"]:format(lookName(current.look), table.concat(current.channels, ", ")))
    end
  end
  controls[#controls + 1] = notice

  -- Here now (1.4.0, Siveon: the presets felt hidden): where you stand, what the presets give you
  -- here in green, and Strength here for this zone or instance. The Places box's look.
  local HERE_H = 80
  local hcard = CreateFrame("Frame", nil, page)
  hcard:SetSize(FULL_W, HERE_H)
  hcard:SetFrameLevel(page:GetFrameLevel())
  UI.RoundBox(hcard, { radius = 10, bottom = { 0, 0, 0, 0.5 }, top = { 0.22, 0.17, 0.1, 0.4 },
    border = { 1, 0.82, 0, 0.12 } })
  local pct = function(v) local n = P.Pct(v) return (n > 0 and "+" or "") .. n .. "%" end
  local scale = UI.Slider(page, 300, { label = L["PRE_SCALE"], min = -1, max = 1, step = 0.05, default = 0,
    fmt = pct, tip = L["PRE_SCALE_TIP"],
    get = function() return P.Scale() end,
    onChange = function(v) P.SetScale(nil, v) end })
  scale:SetPoint("RIGHT", hcard, "RIGHT", -16, -2)
  controls[#controls + 1] = scale
  local hIcon = hcard:CreateTexture(nil, "ARTWORK")
  hIcon:SetSize(22, 22)
  hIcon:SetPoint("TOPLEFT", hcard, "TOPLEFT", 14, -11)   -- content centred top to bottom (Dukul)
  hIcon:SetTexture(UI.ICONS .. "here")
  hIcon:SetVertexColor(1, 0.82, 0)
  local hPlace = UI.Label(hcard, "", "GameFontNormalHuge")
  hPlace:SetPoint("LEFT", hIcon, "RIGHT", 8, 0)
  local hZone = UI.Label(hcard, "", "GameFontDisable")   -- the zone, after its part
  local hGives = UI.Label(hcard, "", "GameFontHighlight")
  hGives:SetPoint("TOPLEFT", hIcon, "BOTTOMLEFT", 2, -5)   -- 1.4.1, Dukul: even gaps between the three lines
  hGives:SetPoint("RIGHT", scale, "LEFT", -16, 0)
  -- Line 1: the preset and its settings here by name; line 2: what they add together (Dukul: the
  -- breakdown per setting is in the hover)
  hGives:SetWordWrap(false)
  local hTotals = UI.Label(hcard, "", "GameFontHighlight")
  hTotals:SetPoint("TOPLEFT", hGives, "BOTTOMLEFT", 0, -5)
  hTotals:SetPoint("RIGHT", scale, "LEFT", -16, 0)
  hTotals:SetWordWrap(false)
  local breakdown = {}   -- the hover's lines: each setting with its own values
  local hYours = UI.Label(hcard, "", "GameFontHighlightSmall")
  hYours:SetPoint("TOPLEFT", hTotals, "BOTTOMLEFT", 0, -4)
  hYours:SetPoint("RIGHT", scale, "LEFT", -16, 0)
  hYours:SetWordWrap(false)
  hYours:SetTextColor(1, 0.62, 0.25)
  local hHover = CreateFrame("Frame", nil, hcard)
  hHover:SetPoint("TOPLEFT", hcard, "TOPLEFT", 0, 0)
  hHover:SetPoint("BOTTOMRIGHT", scale, "BOTTOMLEFT", -8, 0)
  hHover:EnableMouse(true)
  hHover:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine(ns.HereText(), 1, 1, 1)   -- in full, when the card cuts it off
    for _, line in ipairs(breakdown) do GameTooltip:AddLine(line, 1, 0.82, 0) end
    GameTooltip:AddLine(L["PRE_HERE_TIP"], 0.8, 0.8, 0.8, true)
    GameTooltip:Show()
  end)
  hHover:SetScript("OnLeave", function() GameTooltip:Hide() end)
  hcard.Refresh = function()
    local main, zone = ns.HereParts()
    UI.SetPlaceTitle(hPlace, hZone, main, zone, FULL_W - 300 - 16 - 16 - 44)
    local anyOn, lines, yoursAll, sum = false, {}, {}, {}
    wipe(breakdown)
    for _, id in ipairs(ns.PRESET_ORDER) do
      if P.IsOn(id) then
        anyOn = true
        local parts, yours, names, totals = hereInfo(id)
        if #names == 0 and #parts > 0 then   -- only skipped ones (1.5.0): the hover still names them
          breakdown[#breakdown + 1] = L[ns.PRESETS[id].nameKey]
          for _, part in ipairs(parts) do breakdown[#breakdown + 1] = "   " .. part end
        elseif #parts > 0 then
          -- the preset's icon in place of its name (Dukul, 1.4.0: Assets/Icons/<id>; the name is in the
          -- hover), then the names, each after its own icon (1.4.1: no bullet between them)
          local B = UI.RING_BLUE   -- Duskfall blue (1.4.1, Dukul), so it does not read as one of the names' icons
          lines[#lines + 1] = UI.IconText(id, B[1], B[2], B[3], 16) .. "      |cffffffff"   -- room after it
            .. table.concat(names, "     ") .. "|r"
          breakdown[#breakdown + 1] = L[ns.PRESETS[id].nameKey]
          for _, part in ipairs(parts) do breakdown[#breakdown + 1] = "   " .. part end
          for k, v in pairs(totals) do sum[k] = (sum[k] or 0) + v end
        end
        for look, chans in pairs(yours) do
          yoursAll[#yoursAll + 1] = L["PRE_YOURS_HERE"]:format(lookName(look), table.concat(chans, ", "))
        end
      end
    end
    hTotals:SetText("")
    if not P.AllOn() or not anyOn then
      wipe(breakdown)
      hGives:SetText("|cff9d9d9d" .. L["PRE_OFF_HERE"] .. "|r")
    elseif #lines == 0 then hGives:SetText("|cff9d9d9d" .. L["PRE_NOTHING_HERE"] .. "|r")
    else
      hGives:SetText(table.concat(lines, "     "))
      hTotals:SetText(greenTotals(sum))
    end
    hYours:SetText((P.AllOn() and anyOn) and table.concat(yoursAll, "   ") or "")
    local yh = (hYours:GetText() or "") ~= "" and (hYours:GetStringHeight() + 4) or 0
    hcard:SetHeight(HERE_H + yh)
    scale:SetEnabled(P.AllOn() and anyOn and P.Here() ~= nil)
  end
  controls[#controls + 1] = hcard

  -- One card per preset. Advanced mode (C2, Dukul): the card grows and lists every setting of the
  -- preset with its own switch; the list scrolls inside the card, the page does not.
  local SIMPLE_H = 124   -- the parts' switches (Strength here is on the Here now card); Advanced stretches
  local cards, lastCard = {}, nil
  local y = -124
  for _, id in ipairs(ns.PRESET_ORDER) do
    local pre = ns.PRESETS[id]
    local card = UI.Card(page, 12, y, FULL_W, SIMPLE_H)
    if lastCard then   -- each next card under the one before, whatever its height
      card:ClearAllPoints()
      card:SetPoint("TOPLEFT", lastCard, "BOTTOMLEFT", 0, -12)
    end
    cards[#cards + 1] = card
    lastCard = card
    local name = UI.Label(card, L[pre.nameKey], "GameFontNormalLarge")
    name:SetPoint("TOPLEFT", card, "TOPLEFT", 16, -14)
    local tip = UI.Label(card, L[pre.tipKey])
    tip:SetPoint("TOPLEFT", name, "BOTTOMLEFT", 0, -6)
    tip:SetPoint("RIGHT", card, "RIGHT", -150, 0)
    tip:SetTextColor(0.82, 0.82, 0.82)
    local note = UI.Label(card, pre.noteKey and L[pre.noteKey] or "")
    note:SetPoint("TOPLEFT", tip, "BOTTOMLEFT", 0, -3)
    note:SetTextColor(0.6, 0.6, 0.6)
    -- Its parts, one switch each (Dukul, 2026-12-02: Simple mode switches parts, Advanced single
    -- settings); hover lists what the part holds. Advanced shows them as the list's sections instead.
    local holds = CreateFrame("Frame", nil, card)
    holds:SetPoint("TOPLEFT", note, "BOTTOMLEFT", 0, -8)
    holds:SetSize(FULL_W - 32, 26)
    local gsw = {}
    for _, g in ipairs(P.GROUPS) do
      local sw = UI.Switch(holds, { label = L[g.nameKey],
        get = function() return P.GroupOn(g.id) end,
        set = function(v) P.SetGroup(g.id, v) refresh() end })
      sw:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(L[g.nameKey], 1, 1, 1)
        local offN = 0
        for _, look in ipairs(P.LooksOf(id)) do
          if look.group == g.id then
            GameTooltip:AddLine(look.label .. "  |cff9d9d9d" .. valuesText(look) .. "|r", 0.85, 0.85, 0.85)
            if not P.RowOn(id, look.key) then offN = offN + 1 end
          end
        end
        if offN > 0 then GameTooltip:AddLine(L["PRE_N_OFF"]:format(offN), 1, 0.62, 0.25) end
        GameTooltip:Show()
      end)
      sw:HookScript("OnLeave", function() GameTooltip:Hide() end)
      gsw[#gsw + 1] = sw
      controls[#controls + 1] = sw
    end
    -- The part switches in a grid of three equal columns (1.4.1, Dukul: Weather made six, and a row
    -- that wraps by text width left them out of line)
    local PART_COLS, PART_ROW = 3, 30
    local function partRows()
      -- in line with the Advanced list's switches (after its chevrons: list -4, switch +24; Dukul)
      local IN = 20
      local colW = (holds:GetWidth() - IN) / PART_COLS
      local rows = math.max(1, math.ceil(#gsw / PART_COLS))
      for i, s in ipairs(gsw) do
        local col, row = (i - 1) % PART_COLS, math.floor((i - 1) / PART_COLS)
        s:ClearAllPoints()
        s:SetPoint("TOPLEFT", holds, "TOPLEFT", IN + col * colW, -row * PART_ROW)
      end
      card.simpleH = SIMPLE_H + 18 + (rows - 1) * PART_ROW   -- 18: the line over the switches
      return rows
    end
    -- "Use it", not the name again (Dukul: the name showed twice); greyed while the main switch is off
    local sw = UI.Switch(page, { label = L["HDR_USE"], big = true, labelLeft = true, tip = L["PRE_SWITCH_TIP"],
      get = function() return P.IsOn(id) end,
      set = function(v) P.Set(id, v) refresh() end })
    sw:SetPoint("TOPRIGHT", card, "TOPRIGHT", -24, -16)
    controls[#controls + 1] = sw

    -- The Advanced list: one row per setting (switch + where / when on the left, values on the right,
    -- green while it changes something here)
    local box = CreateFrame("Frame", nil, page, "WowScrollBoxList")
    box:SetPoint("TOPLEFT", holds, "BOTTOMLEFT", -4, -8)
    box:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -30, 12)
    -- On the card, not the list: the list clips its children, which cut the bar off (Dukul's screenshot)
    local bar = CreateFrame("EventFrame", nil, card, "MinimalScrollBar")
    bar:SetPoint("TOPLEFT", box, "TOPRIGHT", 8, 0)
    bar:SetPoint("BOTTOMLEFT", box, "BOTTOMRIGHT", 8, 0)
    -- Room above the first row: its switch's glow was cut off (Dukul); a line parts the list from the text
    local view = CreateScrollBoxListLinearView(12, 6, 0, 0, 0)
    view:SetElementExtent(24)
    local listRule = UI.FadeRule(card)
    listRule:SetPoint("LEFT", card, "LEFT", 16, 0)
    listRule:SetPoint("RIGHT", card, "RIGHT", -16, 0)
    listRule:SetPoint("BOTTOM", box, "TOP", 0, 4)
    local live = {}
    -- The settings live here first, then a divider, then the sections (Dukul, 1.4.0: as Places lists
    -- the places in effect first); a live setting is not repeated in its section. Sections (Dukul,
    -- 2026-12-02): one per group, broad to narrow; closed ones show only their header; open for the session.
    local open = {}
    local function entries()
      local out, byGroup, top = {}, {}, {}
      for _, look in ipairs(P.LooksOf(id)) do
        if live[look] then
          top[#top + 1] = look
        else
          local g = look.group or "zones"
          byGroup[g] = byGroup[g] or {}
          table.insert(byGroup[g], look)
        end
      end
      for _, look in ipairs(top) do out[#out + 1] = { look = look, top = true } end
      local rest = {}
      for _, g in ipairs(P.GROUPS) do
        local list = byGroup[g.id]
        if list then
          rest[#rest + 1] = { header = g, n = #list }
          if open[g.id] then for _, look in ipairs(list) do rest[#rest + 1] = { look = look } end end
        end
      end
      if #top > 0 and #rest > 0 then out[#out + 1] = { divider = true } end
      for _, e in ipairs(rest) do out[#out + 1] = e end
      return out
    end
    local fill
    view:SetElementInitializer("Frame", function(row, e)
      -- A section header: chevron, the group's switch, its name and count. Only the switch switches;
      -- a click anywhere else on the row (name too) opens / closes it, and no row highlight (Dukul)
      if not row.head then
        row.head = CreateFrame("Button", nil, row)
        row.head:SetAllPoints()
        row.head.chev = row.head:CreateTexture(nil, "ARTWORK")
        row.head.chev:SetSize(12, 12)
        row.head.chev:SetPoint("LEFT", row.head, "LEFT", 6, 0)
        row.head.chev:SetTexture(UI.ART .. "Buttons\\chevron")
        row.head.chev:SetVertexColor(1, 0.82, 0)
        row.head.sw = UI.Switch(row.head, { label = "",
          get = function() return row.group and P.GroupOn(row.group.id) or false end,
          set = function(v) if row.group then P.SetGroup(row.group.id, v) refresh() end end })
        row.head.sw:SetPoint("LEFT", row.head, "LEFT", 24, 0)
        UI.HoverBox(row.head)   -- a click on the row opens / closes it, so it lights up (Dukul, 1.4.0)
        -- the name is the row's text, not the switch's label (a label click would switch it)
        row.head.name = row.head:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        row.head.name:SetPoint("LEFT", row.head.sw, "RIGHT", 8, 0)
        row.head:SetScript("OnClick", function()
          if not row.group then return end
          open[row.group.id] = not open[row.group.id] or nil
          fill()
        end)
      end
      -- The divider under the live settings: blue at both ends, gold in the middle (as in Places)
      if not row.div then
        row.div = UI.FadeRule(row)
        row.div:SetPoint("LEFT", row, "LEFT", 10, 0)
        row.div:SetPoint("RIGHT", row, "RIGHT", -10, 0)
      end
      local isDiv = e.divider == true
      row.div:SetShown(isDiv)
      if isDiv then
        row.group, row.look = nil, nil
        row.head:Hide()
        row:EnableMouse(false)
        if row.sw then
          row.sw:Hide()
          row.vals:Hide()
          for _, c in ipairs(row.cols) do c:Hide() end
          row.own:SetAlpha(0)
          row.own:Hide()
        end
        return
      end
      local isHead = e.header ~= nil
      row.head:SetShown(isHead)
      if row.sw then
        row.sw:SetShown(not isHead)
        row.vals:SetShown(not isHead)
        for _, c in ipairs(row.cols) do c:SetShown(not isHead) end
        if isHead then row.own:SetAlpha(0) row.own:Hide() else row.own:Show() end
      end
      if isHead then
        row.group, row.look = e.header, nil
        row.head.chev:SetRotation(open[e.header.id] and -math.pi / 2 or 0)
        local on = P.GroupOn(e.header.id)
        local name = L[e.header.nameKey] .. "  (" .. e.n .. ")"
        row.head.name:SetText(on and ("|cffffd100" .. name .. "|r") or ("|cff9d9d9d" .. name .. "|r"))
        row.head.sw:SetChecked(on, true)
        return
      end
      row.group = nil
      local look = e.look
      if not row.sw then
        -- The switch reads and writes row.look, so a reused row always switches its current setting
        row.sw = UI.Switch(row, { label = "", tip = L["PRE_ROW_TIP"],
          get = function() return row.look and P.RowOn(id, row.look.key) or false end,
          set = function(v) if row.look then P.SetRow(id, row.look.key, v) end end })
        row.sw:SetPoint("LEFT", row, "LEFT", 44, 0)   -- under its section's name
        -- Make it my own (step D): a small copy icon, only while the row is under the mouse (Dukul), and
        -- in the right-click menu. Copies the setting into yours, which then wins and stops following updates.
        local function makeOwn()
          local look = row.look
          if not look then return end
          UI.Confirm(ns.Presets.OwnQuestion(look), function() ns.Presets.MakeOwn(look) end)
        end
        row.own = UI.Button(row, "", 24, makeOwn, 20)
        row.own:SetGlyph("copy", 12)
        row.own:SetPoint("RIGHT", row, "RIGHT", -4, 0)
        UI.Tooltip(row.own, L["PRE_OWN"], L["PRE_OWN_TIP"])
        row.own:SetAlpha(0)
        -- One column per value, Gamma .. Bloom from left to right, each its icon and number
        row.cols = {}
        local nextRight = row.own
        for i = #C.list, 1, -1 do
          local col = UI.Label(row, "", "GameFontHighlightSmall")
          col:SetWidth(VAL_COL)
          col:SetJustifyH("LEFT")
          col:SetPoint("RIGHT", nextRight, "LEFT", nextRight == row.own and -8 or 0, 0)
          row.cols[i] = col
          nextRight = col
        end
        -- "replaced by yours" across the columns
        row.vals = UI.Label(row, "", "GameFontHighlightSmall")
        row.vals:SetPoint("RIGHT", row.own, "LEFT", -8, 0)
        row.vals:SetJustifyH("RIGHT")
        -- Hover: the row, or anything on it (the switch, the icon), shows the icon
        local function hover() row.own:SetAlpha((row:IsMouseOver() and not row.owned) and 1 or 0) end
        row:EnableMouse(true)
        row:SetScript("OnEnter", hover)
        row:SetScript("OnLeave", hover)
        row.sw:HookScript("OnEnter", hover)
        row.sw:HookScript("OnLeave", hover)
        row.own:HookScript("OnEnter", hover)
        row.own:HookScript("OnLeave", hover)
        -- Right-click: Make it my own, switch it on / off
        row:SetScript("OnMouseUp", function(self, button)
          if button ~= "RightButton" or not row.look or not (MenuUtil and MenuUtil.CreateContextMenu) then return end
          local look = row.look
          UI.ContextMenu(self, function(_, root)
            root:CreateTitle(look.label or "?")
            root:CreateButton(L["PRE_OWN"], makeOwn)
            local on = P.RowOn(id, look.key)
            root:CreateButton(on and L["PRE_ROW_OFF"] or L["PRE_ROW_ON"], function() P.SetRow(id, look.key, not on) end)
          end)
        end)
      end
      row.look = look
      row:EnableMouse(true)
      -- live rows at the top line up with the section switches; rows in a section sit under its name
      row.sw:ClearAllPoints()
      row.sw:SetPoint("LEFT", row, "LEFT", e.top and 24 or 44, 0)
      local gOn = P.GroupOn(look.group)
      local on = P.RowOn(id, look.key) and gOn
      -- Made your own (Dukul): grey, "replaced by yours", no switch or copy icon while your copy exists
      row.owned = P.OwnedBy(look) ~= nil
      -- Night, Indoors...: the condition's icon before the word, as on the Here now card (Dukul)
      local lit = on and not row.owned
      local shade = lit and 0.85 or 0.5
      -- the icons gold while the row is on (1.4.1, Dukul: white looked unfinished), grey when off
      local ir, ig, ib = 1, 0.82, 0
      if not lit then ir, ig, ib = shade, shade, shade end
      local _, icons = ns.SimplePlaces.Parts(look, ir, ig, ib)
      local pi = placeIcon(look, ir, ig, ib)   -- the place's kind first (1.4.1), as on Here now
      if pi ~= "" then icons = pi .. (icons ~= "" and (" " .. icons) or "") end
      local text = (icons ~= "" and (icons .. " ") or "") .. look.label
      row.sw:SetLabel(lit and text or ("|cff9d9d9d" .. text .. "|r"))
      row.sw:SetChecked(on, true)
      row.sw:SetEnabled(not row.owned and gOn)   -- a part that is off: its rows greyed, not hidden
      row.own:SetAlpha(0)
      local green = live[look] and on and not row.owned
      for i, ch in ipairs(C.list) do
        local v = (not row.owned) and valueOne(look, ch.key) or ""
        local c = row.cols[i]
        if v == "" then c:SetText("")
        elseif green then c:SetText(UI.ShortIcon(ch.key, 0.25, 1, 0.25) .. " " .. v) c:SetTextColor(0.25, 1, 0.25)
        else c:SetText(UI.ShortIcon(ch.key, 0.7, 0.7, 0.7) .. " " .. v) c:SetTextColor(0.6, 0.6, 0.6) end
      end
      if row.owned then
        row.vals:SetText(L["PRE_ROW_YOURS"])
        row.vals:SetTextColor(0.5, 0.5, 0.5)
      else
        row.vals:SetText("")
      end
    end)
    ScrollUtil.InitScrollBoxListWithScrollBar(box, bar, view)
    UI.AutoHideScroll(box, bar)
    -- The bar is on the card (not the list), so the game's auto-show could bring it back in Simple
    -- mode (Dukul's screenshot): never shown while the list is hidden
    bar:HookScript("OnShow", function(self) if not box:IsShown() then self:Hide() end end)
    box:HookScript("OnHide", function() bar:Hide() end)
    local filled = false
    fill = function()
      if not box:IsShown() then return end
      local dp = CreateDataProvider(entries())
      if not filled then box:SetDataProvider(dp) filled = true
      else box:SetDataProvider(dp, ScrollBoxConstants and ScrollBoxConstants.RetainScrollPosition) end
    end

    card.Layout = function(adv)
      local rows = partRows()
      if not adv then card:SetHeight(card.simpleH) end   -- Advanced: stretched by place()
      for _, sw in ipairs(gsw) do sw:SetShown(not adv) end
      holds:SetHeight(adv and 1 or (26 + (rows - 1) * PART_ROW))
      -- The line under the text in both modes (1.4.1, Dukul): over the list in Advanced, over the
      -- part switches in Simple, at the same height
      holds:SetPoint("TOPLEFT", note, "BOTTOMLEFT", 0, adv and -8 or -26)
      listRule:ClearAllPoints()
      listRule:SetPoint("LEFT", card, "LEFT", 16, 0)
      listRule:SetPoint("RIGHT", card, "RIGHT", -16, 0)
      if adv then listRule:SetPoint("BOTTOM", box, "TOP", 0, 4)
      else listRule:SetPoint("BOTTOM", holds, "TOP", 0, 12) end   -- holds spans the card: centred
      box:SetShown(adv)
      if not adv then bar:Hide() end
    end
    card.Refresh = function()
      sw:SetEnabled(P.AllOn())
      for _, g in ipairs(gsw) do g:SetEnabled(P.AllOn() and P.IsOn(id)) end
      if box:IsShown() then
        live = (P.AllOn() and P.IsOn(id)) and liveSet(id) or {}
        fill()
      end
    end
    controls[#controls + 1] = card
    y = y - SIMPLE_H - 12
  end

  -- The first card moves up when there is no notice (Dukul: too much room under the title). In
  -- Advanced mode Your setup sits at the page's bottom and the last card stretches down to it (Dukul:
  -- the list had room to grow); in Simple mode it follows the cards.
  local hc
  local SETUP_H, SETUP_PICS_H, PIC = 92, 138, 66   -- Your setup's height without / with the room pictures
  local PAGE_BOTTOM = 12   -- content ends this far above the page's bottom (the status strip)
  local function place()
    local first = cards[1]
    if not first or not hc then return end
    notice:ClearAllPoints()
    notice:SetPoint("TOPLEFT", page, "TOPLEFT", 12, top())
    hcard:ClearAllPoints()
    hcard:SetPoint("TOPLEFT", page, "TOPLEFT", 12, top() - (notice:IsShown() and 52 or 0))
    first:ClearAllPoints()
    first:SetPoint("TOPLEFT", hcard, "BOTTOMLEFT", 0, -12)
    first:SetWidth(FULL_W)
    hc:ClearAllPoints()
    -- Simple mode shows the room as Dukul's pictures (1.4.1) when the page has room for them (not
    -- with the notice); else the Dark / Dim / Bright row
    local pics = not ns.cfg.advanced and not notice:IsShown()
    hc:SetHeight(pics and SETUP_PICS_H or SETUP_H)
    if hc.ShowPics then hc.ShowPics(pics) end
    -- Simple too sits at the bottom with the last card stretched to it, so Your setup lines up between
    -- the modes (1.4.1, Dukul), as long as the card keeps the room its switches need
    local spare = page:GetHeight() + top() - (notice:IsShown() and 52 or 0) - hcard:GetHeight() - 12
      - hc:GetHeight() - 12 - PAGE_BOTTOM
    if ns.cfg.advanced or (lastCard == first and spare >= (first.simpleH or SIMPLE_H)) then
      hc:SetPoint("BOTTOMLEFT", page, "BOTTOMLEFT", 12, PAGE_BOTTOM)
      lastCard:SetPoint("BOTTOM", hc, "TOP", 0, 12)
    else
      if lastCard == first then first:SetHeight(first.simpleH or SIMPLE_H) end
      hc:SetPoint("TOPLEFT", lastCard, "BOTTOMLEFT", 0, -12)
    end
  end
  controls[#controls + 1] = { Refresh = place }

  -- Your setup (step G, Dukul 2026-12-03), under the last card whatever its height: the room,
  -- atmosphere or visibility and headroom, with what they let through. Two rows, in both modes.
  hc = UI.Card(page, 12, y, FULL_W, 92)
  hc:ClearAllPoints()
  hc:SetPoint("TOPLEFT", lastCard, "BOTTOMLEFT", 0, -12)
  local function edited() D.Evaluate("edit") refresh() end
  local hT = UI.Label(hc, L["PRE_SETUP"], "GameFontNormalLarge")
  hT:SetPoint("TOPLEFT", hc, "TOPLEFT", 16, -12)
  local hsw = UI.Switch(page, { label = L["PRE_HEADROOM"], labelLeft = true, tip = L["PRE_HEADROOM_TIP"],
    get = function() return ns.cfg.presetHeadroom ~= false end,
    set = function(v) ns.cfg.presetHeadroom = v and true or false edited() end })
  hsw:SetPoint("TOPRIGHT", hc, "TOPRIGHT", -24, -8)
  controls[#controls + 1] = hsw
  local hLine = UI.Label(hc, "", "GameFontHighlightSmall")
  hLine:SetPoint("LEFT", hT, "RIGHT", 14, -1)
  hLine:SetPoint("RIGHT", hsw.Text, "LEFT", -14, 0)
  hLine:SetWordWrap(false)
  hLine:SetTextColor(0.85, 0.75, 0.5)
  local hHot = CreateFrame("Frame", nil, hc)
  hHot:SetPoint("TOPLEFT", hT, "TOPLEFT", 0, 2)
  hHot:SetPoint("BOTTOMRIGHT", hLine, "BOTTOMRIGHT", 0, -2)
  hHot:EnableMouse(true)
  UI.Tooltip(hHot, L["PRE_SETUP"], L["PRE_SETUP_TIP"])

  local rT = UI.Label(hc, L["PRE_ROOM"], "GameFontNormalSmall")
  rT:SetPoint("TOPLEFT", hc, "TOPLEFT", 16, -40)
  local room = UI.Segmented(page, 230, {
    items = function()
      return { { "dark", L["PRE_ROOM_DARK"], nil, L["PRE_ROOM_DARK_TIP"] },
               { "dim", L["PRE_ROOM_DIM"], nil, L["PRE_ROOM_DIM_TIP"] },
               { "bright", L["PRE_ROOM_BRIGHT"], nil, L["PRE_ROOM_BRIGHT_TIP"] } }
    end,
    get = function() return P.Room() end,
    set = function(v) ns.cfg.presetRoom = v edited() end })
  room:SetPoint("TOPLEFT", hc, "TOPLEFT", 16, -55)   -- level with the slider's track
  controls[#controls + 1] = room
  -- The room as pictures (Dukul's screenshots, Assets/Room; 1.4.1): click one to pick it. The picked
  -- one in full colour with a gold edge, the others grey and faded (brighter under the mouse).
  local tiles = {}
  for i, key in ipairs({ "dark", "dim", "bright" }) do
    local name = L["PRE_ROOM_" .. key:upper()]
    local t = CreateFrame("Button", nil, page)
    t:SetSize(PIC, PIC)
    t:SetPoint("TOPLEFT", hc, "TOPLEFT", 16 + (i - 1) * (PIC + 10), -58)
    t.pic = t:CreateTexture(nil, "ARTWORK")
    t.pic:SetPoint("TOPLEFT", 2, -2)
    t.pic:SetPoint("BOTTOMRIGHT", -2, 2)
    t.pic:SetTexture(UI.ART .. "Room\\" .. key)
    local edge = CreateFrame("Frame", nil, t)
    edge:SetAllPoints()
    edge:SetFrameLevel(t:GetFrameLevel() + 2)
    t.edge = UI.RoundBox(edge, { radius = 8, layer = "OVERLAY", unlit = true, bottom = { 0, 0, 0, 0 },
      border = { 1, 0.82, 0, 1 } })
    t.label = edge:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    t.label:SetPoint("BOTTOM", t, "BOTTOM", 0, 6)
    t.label:SetText(name)
    t.key = key
    function t:Look()
      local picked = P.Room() == self.key
      local on = picked or self:IsMouseOver()
      self.pic:SetDesaturated(not picked)
      self.pic:SetAlpha(picked and 1 or (on and 0.85 or 0.5))
      self.edge:SetShown(picked)
      if picked then self.label:SetTextColor(1, 0.82, 0) else self.label:SetTextColor(0.85, 0.85, 0.85) end
    end
    t:SetScript("OnClick", function(self)
      ns.cfg.presetRoom = self.key
      edited()
    end)
    t:SetScript("OnEnter", function(self)
      self:Look()
      GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
      GameTooltip:AddLine(name, 1, 1, 1)
      GameTooltip:AddLine(L["PRE_ROOM_" .. key:upper() .. "_TIP"], 0.8, 0.8, 0.8, true)
      GameTooltip:Show()
    end)
    t:SetScript("OnLeave", function(self) self:Look() GameTooltip:Hide() end)
    t.Refresh = function(self) self:Look() end
    tiles[#tiles + 1] = t
    controls[#controls + 1] = t
  end
  local taste = UI.Slider(page, 300, { label = L["PRE_TASTE"], min = -0.3, max = 0.3, step = 0.05, default = 0,
    fmt = pct, tip = L["PRE_TASTE_TIP"],
    get = function() return tonumber(ns.cfg.presetTaste) or 0 end,
    onChange = function(v) ns.cfg.presetTaste = P.Pct(v) / 100 edited() end })
  taste:SetPoint("TOPLEFT", hc, "TOPLEFT", 270, -40)
  controls[#controls + 1] = taste
  local calib = UI.Button(page, L["BL_CALIBRATE"], 118, function() if ns.Calibrate then ns.Calibrate.Open() end end)
  calib:SetPoint("RIGHT", hc, "TOPRIGHT", -20, -67)
  UI.Tooltip(calib, L["BL_CALIBRATE"], L["BL_CALIBRATE_TIP"])
  -- With the pictures the slider's track, Reset and Calibrate sit level with their middle; the
  -- slider's label stays on the "Room lighting" line (Dukul)
  local PIC_DROP = 24
  hc.ShowPics = function(on)
    taste:SetTrackDrop(on and PIC_DROP or 0)
    calib:ClearAllPoints()
    calib:SetPoint("RIGHT", hc, "TOPRIGHT", -20, on and (-67 - PIC_DROP) or -67)
    room:SetShown(not on)
    for _, t in ipairs(tiles) do t:SetShown(on) end
  end
  hc.Refresh = function()
    local parts = {}
    for _, k in ipairs({ "gamma", "brightness" }) do
      parts[#parts + 1] = C.byKey[k].label .. " " .. math.floor(P.Lift(k) * 100 + 0.5) .. "%"
    end
    local text = L["PRE_LIFTS"]:format(table.concat(parts, ", "))
    if P.BloomCut() ~= 1 then
      text = text .. "     " .. L["PRE_BLOOM_CUTS"]:format(math.floor(P.BloomCut() * 100 + 0.5))
    end
    hLine:SetText(text)
  end
  controls[#controls + 1] = hc

  local function layout()
    local adv = ns.cfg.advanced and true or false
    for _, c in ipairs(cards) do c.Layout(adv) end
    refresh()
  end
  ns.Listen("MODE", function() layout() end)
  page:HookScript("OnShow", function()
    refresh()
  end)
  ns.Listen("EVALUATED", function() if page:IsVisible() then refresh() end end)
  ns.Listen("PRESETS", function() if page:IsVisible() then refresh() end end)   -- the key binding, row switches
  layout()
end)
