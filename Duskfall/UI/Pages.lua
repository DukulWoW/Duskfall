-- Duskfall UI/Pages.lua: the tabs of the settings window.
--   left:  Places (UI/Places.lua, loads first so it is the first tab), Styles (UI/Styles.lua, also before this file)
--   right: Settings (an overview of sub-pages, like BigNoteBox's Modules tab: General, Time of day,
--          Baseline, Characters), About (logo, version, links, commands)
local ADDON, ns = ...
local L = ns.L
local UI, W, C, D = ns.UI, ns.Window, ns.Channels, ns.Detect

ns.LINKS = {
  { key = "dukul", name = "Dukul.net", url = "https://dukul.net", sub = L["LINK_DUKUL_SUB"] },   --noloc
  { key = "github", name = "GitHub", url = "https://github.com/DukulWoW/Duskfall" },   --noloc
  { key = "curseforge", name = "CurseForge", url = "https://www.curseforge.com/wow/addons/duskfall" },   --noloc
  { key = "wago", name = "Wago", url = "https://addons.wago.io/addons/duskfall" },   --noloc
  { key = "discord", name = "Discord", url = "https://discord.gg/eDsQQkEPvU" },   --noloc
  { key = "bugs", name = L["LINK_BUGS"], url = "https://github.com/DukulWoW/Duskfall/issues/new/choose", sub = L["LINK_BUGS_SUB"] },
}

-- An hour in the chosen clock format: 21 -> "21:00" or "9 PM".
function ns.FormatHour(h, m)
  m = m or 0
  if ns.cfg.clock24 then return string.format("%02d:%02d", h, m) end
  local pm = h >= 12
  local h12 = h % 12
  if h12 == 0 then h12 = 12 end
  if m == 0 then return (pm and L["TIME_PM"] or L["TIME_AM"]):format(h12) end
  return (pm and L["TIME_PM_MIN"] or L["TIME_AM_MIN"]):format(h12, m)
end

-- Settings: sub-page builders ----------------------------------------------------------------------
local FULL_W = 728        -- the whole width of a sub-page (752) less its 12 px margins
local GAME_DEFAULT = { gamma = 1.0, brightness = 50, contrast = 50, bloom = 1.0 }

-- Stacks widgets from the top of a frame; every widget with :Refresh() is refreshed on show.
local function stacker(parent, y)
  local controls = {}
  y = y or -12
  local add = function(widget, h, gap, x)
    widget:SetPoint("TOPLEFT", parent, "TOPLEFT", 12 + (x or 0), y)
    y = y - (h or 26) - (gap or 8)
    controls[#controls + 1] = widget
    return widget
  end
  local refresh = function()
    for _, c in ipairs(controls) do
      if c.Refresh then c:Refresh() end
    end
  end
  return add, refresh
end

-- A card: a rounded, softly shaded box with a title and an optional line under it, as on Time of
-- day and Baseline (Dukul). Returns the card and add(widget, h, gap, x) that stacks widgets inside.
local function card(p, x, y, w, h, title, desc, controls)
  local c = CreateFrame("Frame", nil, p)
  c:SetPoint("TOPLEFT", p, "TOPLEFT", x, y)
  c:SetSize(w, h)
  -- At the page's own level: the controls (children of the page) always draw over it
  c:SetFrameLevel(p:GetFrameLevel())
  UI.RoundBox(c, { radius = 10, bottom = { 0, 0, 0, 0.45 }, top = { 0.2, 0.15, 0.09, 0.4 },
    border = { 1, 0.82, 0, 0.22 } })
  local t = UI.Label(c, title, "GameFontNormalLarge")
  t:SetPoint("TOPLEFT", c, "TOPLEFT", 16, -14)
  local cy = -42
  if desc then
    local d = UI.Label(c, desc)
    d:SetPoint("TOPLEFT", t, "BOTTOMLEFT", 0, -6)
    d:SetWidth(w - 32)
    d:SetTextColor(0.68, 0.68, 0.68)
    cy = -42 - math.max(14, d:GetStringHeight()) - 4
  end
  local function add(widget, wh, gap, wx)
    widget:SetPoint("TOPLEFT", c, "TOPLEFT", 16 + (wx or 0), cy)
    cy = cy - (wh or 26) - (gap or 8)
    controls[#controls + 1] = widget
    return widget
  end
  return c, add
end

local function refresher(controls)
  return function()
    for _, c in ipairs(controls) do
      if c.Refresh then c:Refresh() end
    end
  end
end

local function buildGeneral(p)
  local controls = {}
  -- Top row (Dukul, 2026-11-27): Duskfall on the left, Sound on the right
  local HALF = math.floor((FULL_W - 12) / 2)
  local _, top = card(p, 12, -50, HALF, 108, "Duskfall", nil, controls)   --noloc
  -- A switch's label fitted to the room it has (smaller, then cut with a hover)
  local function fit(sw, w)
    local _, size = sw.Text:GetFont()
    UI.FitText(sw.Text, w, size)
    sw:SetLabel(sw.Text:GetText())
    return sw
  end
  -- "Keep this for here?" (1.3.2), then Open on what's true now (1.4.0, in the place of Duskfall on,
  -- which is the big switch on the overview; Dukul); Debug is on Advanced since 1.4.0
  local INNER = HALF - 32
  top(fit(UI.Check(p, { label = L["KH_SET"], tip = L["KH_SET_TIP"],
    get = function() return ns.cfg.keepAsk ~= false end,
    set = function(v) ns.cfg.keepAsk = v end }), INNER - 42), 26, 4)
  top(fit(UI.Check(p, { label = L["GEN_OPEN_NOW"], tip = L["GEN_OPEN_NOW_TIP"],
    get = function() return ns.cfg.openNow ~= false end,
    set = function(v) ns.cfg.openNow = v end }), INNER - 42), 26, 4)

  -- Sound (Core/Sound.lua): two sounds, each on / off with its own choice and a Play button; the
  -- channel on the title line
  local SND = ns.Sound
  local sc = card(p, 12 + HALF + 12, -50, HALF, 108, L["GEN_SOUND"], nil, controls)
  local chan = UI.Dropdown(p, 132, { tip = L["GEN_CHANNEL_TIP"],
    items = function()
      local out = {}
      for _, c in ipairs(SND.CHANNELS) do out[#out + 1] = { c[1], c[2] } end
      return out
    end,
    get = function() return ns.cfg.soundChannel end,
    set = function(v) ns.cfg.soundChannel = v end })
  chan:SetPoint("TOPRIGHT", sc, "TOPRIGHT", -14, 6)
  controls[#controls + 1] = chan
  local function soundRow(y, label, tip, onKey, nameKey)
    local sw = UI.Check(p, { label = label, tip = tip,
      get = function() return ns.cfg[onKey] end,
      set = function(v) ns.cfg[onKey] = v end })
    sw:SetPoint("TOPLEFT", sc, "TOPLEFT", 16, y)
    controls[#controls + 1] = sw
    -- The sound dropdowns line up with the channel's on the right, Play to their left (Dukul)
    local dd = UI.Dropdown(p, 132, { tip = L["GEN_SOUND_TIP"],
      items = function()
        local out = {}
        for _, n in ipairs(SND.List()) do out[#out + 1] = { n, SND.Label(n) } end
        return out
      end,
      get = function() return ns.cfg[nameKey] end,
      set = function(v) ns.cfg[nameKey] = v SND.Play(v) end })
    dd:SetPoint("TOPRIGHT", sc, "TOPRIGHT", -14, y + 16)
    controls[#controls + 1] = dd
    -- Play as an icon in every language (Dukul, 1.2.0: "Abspielen" ran into the switch's label)
    local play = UI.Button(p, "", 26, function() SND.Play(ns.cfg[nameKey]) end, 22)
    play:SetGlyph("play", 12)
    play:SetPoint("RIGHT", dd._dd, "LEFT", -6, 0)
    UI.Tooltip(play, L["GEN_PLAY"], L["GEN_PLAY_TIP"])
  end
  soundRow(-42, L["GEN_NEW_PLACE"], L["GEN_NEW_PLACE_TIP"],
    "soundNew", "soundNewName")
  soundRow(-72, L["GEN_SETTING_STARTS"], L["GEN_SETTING_STARTS_TIP"],
    "soundActive", "soundActiveName")

  local SL_W = FULL_W - 32
  -- Timing and keys (Dukul, 2026-11-27): the two timings side by side, Hold to brighten under them
  local _, timing = card(p, 12, -170, FULL_W, 166, L["GEN_TIMING"], L["GEN_TIMING_DESC"], controls)
  local HALF_SL = math.floor((SL_W - 24) / 2)
  local door = timing(UI.Slider(p, HALF_SL, { label = L["GEN_DOORWAY"], min = 0, max = 2, step = 0.1, default = 0.5,
    fmt = function(v) return L["SECS_FMT"]:format(v) end,
    tip = L["GEN_DOORWAY_TIP"],
    get = function() return ns.cfg.debounce end,
    onChange = function(v) ns.cfg.debounce = v end }), UI.SLIDER_H, 10)
  local gap = UI.Slider(p, HALF_SL, { label = L["GEN_GAP"], min = 0, max = 10, step = 0.5, default = 2,
    fmt = function(v) return L["SECS_FMT"]:format(v) end,
    tip = L["GEN_GAP_TIP"],
    get = function() return ns.cfg.adaptGap end,
    onChange = function(v) ns.cfg.adaptGap = v end })
  gap:SetPoint("TOPLEFT", door, "TOPLEFT", HALF_SL + 24, 0)
  controls[#controls + 1] = gap
  timing(UI.Slider(p, SL_W, { label = L["BIND_PEEK"], min = 0, max = 1, step = 0.05, default = 0.5,
    fmt = function(v) return L["PCT_FMT"]:format(math.floor(v * 100 + 0.5)) end,
    tip = L["GEN_PEEK_TIP"],
    get = function() return ns.cfg.peekLift end,
    onChange = function(v) ns.cfg.peekLift = v end }), UI.SLIDER_H, 10)

  -- Key bindings (Dukul, 1.4.0): set here or in the game's Key Bindings, the same bindings. Two
  -- columns where Factory reset was (it moved to Advanced).
  local kc = card(p, 12, -348, FULL_W, 136, L["GEN_KEYS"], nil, controls)
  local kDesc = UI.Label(kc, L["GEN_KEYS_DESC"])
  kDesc:SetPoint("TOPLEFT", kc, "TOPLEFT", 200, -17)   -- on the title's line, right of it
  kDesc:SetPoint("RIGHT", kc, "RIGHT", -16, 0)
  kDesc:SetWordWrap(false)
  kDesc:SetJustifyH("RIGHT")
  kDesc:SetTextColor(0.68, 0.68, 0.68)
  local BINDS = {
    { "DUSKFALL_OPEN", L["BIND_OPEN"] }, { "DUSKFALL_MINI", L["BIND_MINI"] }, { "DUSKFALL_TOGGLE", L["BIND_TOGGLE"] },
    { "DUSKFALL_PRESETS", L["BIND_PRESETS"] }, { "DUSKFALL_COMPARE", L["BIND_COMPARE"] }, { "DUSKFALL_PEEK", L["BIND_PEEK"] },
  }
  local COL_W, KEY_W = math.floor((FULL_W - 32 - 24) / 2), 130
  for i, bd in ipairs(BINDS) do
    local col, row = (i - 1) % 2, math.floor((i - 1) / 2)
    local x, y = 16 + col * (COL_W + 24), -44 - row * 30
    local kb = UI.KeyBind(p, KEY_W, bd[1], bd[2])
    kb:SetPoint("TOPRIGHT", kc, "TOPLEFT", x + COL_W, y)
    controls[#controls + 1] = kb
    local lab = UI.Label(kc, bd[2], "GameFontHighlight")
    -- Both ends on the key button: one on the card's LEFT pinned every label to the card's middle
    lab:SetPoint("RIGHT", kb, "LEFT", -10, 0)
    lab:SetPoint("LEFT", kb, "LEFT", -(COL_W - KEY_W), 0)
    lab:SetWordWrap(false)
    local _, size = lab:GetFont()
    UI.FitText(lab, COL_W - KEY_W - 10, size)
  end
  return refresher(controls)
end

-- Advanced (Dukul, 1.4.0): Debug output, and Factory reset (moved from General)
local function buildAdvanced(p)
  local controls = {}
  local _, tools = card(p, 12, -50, FULL_W, 76, L["ADV_TROUBLE"], nil, controls)
  local dbg = UI.Check(p, { label = L["GEN_DEBUG"], tip = L["GEN_DEBUG_TIP"],
    get = function() return ns.cfg.debug end,
    set = function(v) ns.cfg.debug = v end })
  tools(dbg, 26, 4)

  -- Try a report (1.4.0, Siveon's idea; Core/TryReport.lua): paste a Share my values report and see
  -- its settings where you stand. Only in memory: Stop or a reload ends it.
  local TRY_H = 176   -- the description takes two lines
  local tc = card(p, 12, -138, FULL_W, TRY_H, L["TRY_TITLE"], nil, controls)
  -- The HDR badge beside the title when the pasted report was made with HDR on (Dukul, 1.4.0)
  local hdrMark = CreateFrame("Frame", nil, p)
  hdrMark:SetSize(36, 18)
  hdrMark:SetPoint("TOPLEFT", tc, "TOPLEFT", 16, -14)
  local hdrTex = hdrMark:CreateTexture(nil, "ARTWORK")
  hdrTex:SetAllPoints()
  hdrTex:SetTexture(UI.ICONS .. "hdr")
  hdrTex:SetTexCoord(0, 1, 16 / 64, 48 / 64)
  hdrMark:EnableMouse(true)
  hdrMark:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine(L["TRY_HDR"], 1, 1, 1)
    GameTooltip:AddLine(L["TRY_HDR_TIP"], 0.8, 0.8, 0.8, true)
    if not UI.HDROn() then GameTooltip:AddLine(L["TRY_HDR_YOURS_OFF"], 1, 0.62, 0.25, true) end
    GameTooltip:AddLine(ns.OSL("TRY_HDR_WINDOWS"), 0.62, 0.71, 1, true)
    GameTooltip:Show()
  end)
  hdrMark:SetScript("OnLeave", function() GameTooltip:Hide() end)
  hdrMark:Hide()
  local tDesc = UI.Label(tc, L["TRY_DESC"], "GameFontHighlightSmall")
  tDesc:SetPoint("TOPLEFT", tc, "TOPLEFT", 16, -40)
  tDesc:SetWidth(FULL_W - 32)
  tDesc:SetTextColor(0.68, 0.68, 0.68)
  -- The paste box: a dark field, the text clipped to it (only pasted into, never read here)
  local BOX_W = FULL_W - 32 - 200
  local field = CreateFrame("Frame", nil, p)
  field:SetPoint("TOPLEFT", tDesc, "BOTTOMLEFT", 0, -8)
  field:SetSize(BOX_W, 56)
  field:SetClipsChildren(true)
  UI.RoundBox(field, { radius = 6, bottom = { 0, 0, 0, 0.6 }, top = { 0.05, 0.05, 0.05, 0.6 },
    border = { 1, 0.82, 0, 0.25 } })
  -- Scrolls with the mouse wheel and follows the cursor (Dukul: a long report could not be seen)
  local scroller = CreateFrame("ScrollFrame", nil, field)
  scroller:SetPoint("TOPLEFT", field, "TOPLEFT", 8, -6)
  scroller:SetPoint("BOTTOMRIGHT", field, "BOTTOMRIGHT", -8, 6)
  local edit = CreateFrame("EditBox", nil, scroller)
  edit:SetWidth(BOX_W - 16)
  edit:SetHeight(20)
  scroller:SetScrollChild(edit)
  local function maxScroll() return math.max(0, edit:GetHeight() - scroller:GetHeight()) end
  scroller:EnableMouseWheel(true)
  scroller:SetScript("OnMouseWheel", function(self, delta)
    self:SetVerticalScroll(math.max(0, math.min(maxScroll(), self:GetVerticalScroll() - delta * 28)))
  end)
  edit:SetScript("OnCursorChanged", function(_, _, y, _, h)
    local top, view = scroller:GetVerticalScroll(), scroller:GetHeight()
    y = -y
    if y < top then scroller:SetVerticalScroll(y)
    elseif y + h > top + view then scroller:SetVerticalScroll(math.min(maxScroll(), y + h - view)) end
  end)
  edit:SetMultiLine(true)
  edit:SetAutoFocus(false)
  edit:SetMaxLetters(0)
  edit:SetFontObject(GameFontHighlightSmall)
  edit:SetTextColor(0.8, 0.8, 0.8)
  edit:SetScript("OnEscapePressed", edit.ClearFocus)
  local hint = UI.Label(field, L["TRY_PASTE"], "GameFontHighlightSmall")
  hint:SetPoint("TOPLEFT", field, "TOPLEFT", 8, -6)
  hint:SetTextColor(0.45, 0.45, 0.45)
  -- What the pasted report holds at a glance (Dukul, 1.4.0): settings by kind with our icons, how many
  -- add on top, and the reporter's day hours. The details are in Places (Show in Places).
  local summary = UI.Label(tc, "", "GameFontHighlightSmall")
  summary:SetPoint("TOPLEFT", field, "BOTTOMLEFT", 2, -6)
  summary:SetWidth(BOX_W)
  summary:SetJustifyH("LEFT")
  summary:SetWordWrap(false)
  -- The day hours drop to a line of their own when everything does not fit on one (Dukul, 1.4.0)
  local hoursLine = UI.Label(tc, "", "GameFontHighlightSmall")
  hoursLine:SetPoint("TOPLEFT", summary, "BOTTOMLEFT", 0, -3)
  hoursLine:SetWidth(BOX_W)
  hoursLine:SetJustifyH("LEFT")
  hoursLine:SetWordWrap(false)
  hoursLine:SetTextColor(0.73, 0.73, 0.73)
  local SEP = "   |cff666666\194\183|r   "   -- a middle dot between the parts
  local function summaryText(r)
    if not r then return "", "" end
    local nPlace, nTime, nInside, nWeather, nTop = 0, 0, 0, 0, 0
    for _, look in ipairs(r.looks) do
      if #(look.where or {}) > 0 then nPlace = nPlace + 1 end
      local t, i, w = false, false, false
      for _, s in ipairs(look.when or {}) do
        s = s:gsub("^[~!]+", "")
        if s:find("^time:") then t = true
        elseif s == "indoors" or s == "outdoors" then i = true   --noloc
        elseif s == "weather" or s:find("^weather:") then w = true end   --noloc
      end
      if t then nTime = nTime + 1 end
      if i then nInside = nInside + 1 end
      if w then nWeather = nWeather + 1 end
      if look.stack then nTop = nTop + 1 end
    end
    local gold = function(key) return UI.IconText(key, 1, 0.82, 0) end
    local parts = { L["TRY_SUM"]:format(#r.looks) }
    local kinds = {}
    if nPlace > 0 then kinds[#kinds + 1] = gold("place") .. " " .. nPlace end   --noloc
    if nTime > 0 then kinds[#kinds + 1] = gold("time") .. " " .. nTime end   --noloc
    if nInside > 0 then kinds[#kinds + 1] = gold("inside") .. " " .. nInside end   --noloc
    if nWeather > 0 then kinds[#kinds + 1] = gold("weather") .. " " .. nWeather end   --noloc
    if #kinds > 0 then parts[#parts + 1] = table.concat(kinds, "  ") end
    if nTop > 0 then parts[#parts + 1] = L["TRY_SUM_ONTOP"]:format(nTop) end
    if r.hours then
      local hrs = {}
      for _, p in ipairs({ "dawn", "day", "dusk", "night" }) do   --noloc
        local v = r.hours[p]
        if v then
          local h = math.floor(v)
          local m = math.floor((v - h) * 60 + 0.5)
          hrs[#hrs + 1] = "|T" .. UI.ART .. "Day\\ui-" .. p .. "-small:14|t " .. ns.FormatHour(h % 24, m)
        end
      end
      local s = table.concat(hrs, "  ")
      if r.clock == "local" then s = s .. " " .. L["TRY_SUM_LOCAL"] end   --noloc
      return table.concat(parts, SEP), s
    end
    return table.concat(parts, SEP), ""
  end
  local function setSummary(r)
    local main, hours = summaryText(r)
    summary:SetText((hours ~= "") and (main .. SEP .. hours) or main)
    if hours ~= "" and summary:GetUnboundedStringWidth() > BOX_W - 4 then
      summary:SetText(main)
      hoursLine:SetText(hours)
    else
      hoursLine:SetText("")
    end
  end
  summary:SetTextColor(0.73, 0.73, 0.73)
  local function placeMark(on)
    hdrMark:SetShown(on)
    if on then
      -- after the title's text
      local regions = { tc:GetRegions() }
      for _, r in ipairs(regions) do
        if r.GetText and r:GetText() == L["TRY_TITLE"] then
          hdrMark:ClearAllPoints()
          hdrMark:SetPoint("LEFT", r, "RIGHT", 10, 0)
        end
      end
    end
  end
  edit:SetScript("OnTextChanged", function(self)
    local t = self:GetText() or ""
    hint:SetShown(t == "")
    local a = ns.TryReport.Active()
    -- the summary follows the field; while a report is on and the field is empty, the one on
    setSummary((t ~= "" and ns.TryReport.Parse(t)) or (t == "" and a) or nil)
    placeMark((a and a.hdr) or t:find("HDROutput=1", 1, true) ~= nil)   --noloc
  end)
  field:EnableMouse(true)
  field:SetScript("OnMouseDown", function() edit:SetFocus() end)
  scroller:SetScript("OnMouseDown", function() edit:SetFocus() end)
  local TR = ns.TryReport
  local status = UI.Label(tc, "", "GameFontHighlightSmall")
  -- in the middle between the summary (or the hours line under it) and the card's bottom edge (Dukul)
  status:SetPoint("TOPLEFT", hoursLine, "BOTTOMLEFT", 0, 0)
  status:SetPoint("BOTTOM", tc, "BOTTOM", 0, 2)
  status:SetWidth(BOX_W)
  status:SetJustifyV("MIDDLE")
  status:SetWordWrap(false)
  local tryBtn, stopBtn, theirs
  tryBtn = UI.Button(p, L["TRY_BTN"], 84, function()
    local r, err = TR.Parse(edit:GetText())
    if not r then status:SetText("|cffff6060" .. err .. "|r") return end
    edit:ClearFocus()
    TR.Start(r)
  end, 24)
  tryBtn:SetKind("main")
  tryBtn:SetPoint("TOPLEFT", field, "TOPRIGHT", 16, 0)
  stopBtn = UI.Button(p, L["TRY_STOP"], 84, function() TR.Stop() end, 24)
  stopBtn:SetPoint("LEFT", tryBtn, "RIGHT", 8, 0)
  theirs = UI.Switch(p, { label = L["TRY_THEIRS"], tip = L["TRY_THEIRS_TIP"],
    get = function() return TR.Theirs() end,
    set = function(v) TR.UseTheirs(v) end })
  theirs:SetPoint("TOPLEFT", tryBtn, "BOTTOMLEFT", 0, -12)
  controls[#controls + 1] = theirs
  -- Show in Places (Dukul, 1.4.0): the tried settings are rows in Advanced Places, with all details
  local showBtn = UI.Button(p, L["TRY_SHOW"], 176, function()
    ns.Window.SetAdvanced(true)
    ns.OpenWindow("places", true)
  end, 22)
  showBtn:SetPoint("TOPLEFT", theirs, "BOTTOMLEFT", 0, -8)
  UI.Tooltip(showBtn, L["TRY_SHOW"], L["TRY_SHOW_TIP"])
  local function showState()
    local r = TR.Active()
    stopBtn:SetEnabled(r ~= nil)
    showBtn:SetEnabled(r ~= nil)
    if r and (edit:GetText() or "") == "" then setSummary(r) end
    if r then status:SetText("|cffff6060" .. L["TRY_ON"]:format(#r.looks) .. "|r")
    elseif not (status:GetText() or ""):find("|cffff6060", 1, true) or not edit:HasFocus() then status:SetText("") end
  end
  controls[#controls + 1] = { Refresh = showState }
  ns.Listen("TRYREPORT", function() ns.Safe(showState, "try report") end)

  -- Factory reset (Dukul, 2026-11-26): a red box at the bottom, one button per kind of reset, each
  -- asks first. None of them can be undone.
  local danger = CreateFrame("Frame", nil, p)
  danger:SetPoint("TOPLEFT", p, "TOPLEFT", 12, -138 - TRY_H - 12)
  danger:SetSize(FULL_W, 136)
  danger:SetFrameLevel(p:GetFrameLevel())
  UI.RoundBox(danger, { radius = 10, bottom = { 0.12, 0.02, 0.01, 0.55 }, top = { 0.3, 0.06, 0.04, 0.45 },
    border = { 0.95, 0.35, 0.22, 0.5 } })
  local dTitle = UI.Label(danger, L["GEN_FACTORY"], "GameFontNormalLarge")
  dTitle:SetPoint("TOPLEFT", danger, "TOPLEFT", 16, -14)
  dTitle:SetTextColor(1, 0.55, 0.4)
  local dDesc = UI.Label(danger, L["GEN_FACTORY_DESC"])
  dDesc:SetPoint("LEFT", dTitle, "RIGHT", 12, -1)
  dDesc:SetTextColor(0.75, 0.65, 0.6)

  local function after()
    D.ClearHolds()
    D.state.target = nil
    D.Evaluate("edit")
    W.UpdateStatus()
  end
  -- { button, tooltip, question, action, caption under the button }
  local RESETS = {
    { L["TAB_SETTINGS"], L["RS_SETTINGS_TIP"], L["RS_SETTINGS_Q"], function()
        local mm = ns.cfg.minimap   -- the minimap button library keeps this very table
        wipe(ns.cfg)
        for k, v in pairs(ns.DEFAULTS) do ns.cfg[k] = UI.DeepCopy(v) end
        if type(mm) == "table" then
          wipe(mm)
          for k, v in pairs(ns.cfg.minimap) do mm[k] = v end
          ns.cfg.minimap = mm
        end
        D.SetEnabled(ns.cfg.enabled)
        W.SetAdvanced(false)
        if ns.Moon then ns.Moon.Apply() ns.Moon.UpdateRings() end
        if ns.UpdateMinimapButton then ns.UpdateMinimapButton() end
        if ns.UpdateBroker then ns.UpdateBroker() end
        if ns.StatusDisplay then ns.StatusDisplay.ResetPosition() ns.StatusDisplay.Refresh() end
        if ns.CursorLight then ns.CursorLight.Refresh() end
        after()
      end, L["RS_SETTINGS_CAP"] },
    { L["RS_PLACES"], L["RS_PLACES_TIP"], L["RS_PLACES_Q"], function()
        wipe(ns.Resolver.ActiveStyle().looks)
        after()
      end, L["RS_PLACES_CAP"] },
    { L["RS_FOUND"], L["RS_FOUND_TIP"], L["RS_FOUND_Q"], function()
        wipe(ns.db.places)
        after()
      end, L["RS_FOUND_CAP"] },
    { L["RS_SCREEN"], L["RS_SCREEN_TIP"], L["RS_SCREEN_Q"], function()
        ns.Transition.Cancel()
        C.WriteAll(GAME_DEFAULT)
        D.SaveBaseline()
        after()
      end, L["RS_SCREEN_CAP"] },
    { L["RS_ALL"], L["RS_ALL_TIP"], L["RS_ALL_Q"], function()
        ns.Transition.Cancel()
        if ns.db and ns.db.baseline then C.WriteAll(ns.db.baseline) end
        DuskfallDB = nil
        ReloadUI()
      end, L["RS_ALL_CAP"] },
  }
  local BW = math.floor((FULL_W - 32 - (#RESETS - 1) * 8) / #RESETS)
  for i, r in ipairs(RESETS) do
    local b = UI.Button(danger, r[1], BW, function()
      UI.Confirm(L["GEN_CANT_UNDO"]:format(r[3]), function() ns.Safe(r[4], "reset " .. r[1]) end)
    end, 24)
    b:SetKind("danger")
    b:SetPoint("TOPLEFT", danger, "TOPLEFT", 16 + (i - 1) * (BW + 8), -54)
    UI.Tooltip(b, L["GEN_RESET_TIP"]:format(r[1]), r[2])
    local cap = UI.Label(danger, r[5])
    cap:SetPoint("TOP", b, "BOTTOM", 0, -8)
    cap:SetWidth(BW)
    cap:SetJustifyH("CENTER")
    cap:SetTextColor(0.78, 0.66, 0.6)
  end
  return refresher(controls)
end

local function buildTime(p)
  local add, refresh = stacker(p, -48)
  -- The two dropdowns as wide as the day cards below and over them (Dukul): (FULL_W - 12) / 2, 12 apart
  local DD_W = math.floor((FULL_W - 12) / 2)
  local bar
  local src = UI.Dropdown(p, DD_W, { label = L["TM_SOURCE"],
    tip = L["TM_SOURCE_TIP"],
    items = { { "server", L["TM_SERVER"] }, { "local", L["TM_LOCAL"] } },
    get = function() return ns.cfg.clock end,
    set = function(v) ns.cfg.clock = v D.Evaluate("settings") if bar then bar:Refresh() end end })
  add(src, UI.DROPDOWN_H, 8)
  local fmt = UI.Dropdown(p, DD_W, { label = L["TM_FORMAT"],
    items = { { true, L["TM_24"] }, { false, L["TM_12"] } },
    get = function() return ns.cfg.clock24 end,
    set = function(v) ns.cfg.clock24 = v if bar then bar:Refresh() end end })
  fmt:SetPoint("TOPLEFT", src, "TOPRIGHT", 12, 0)
  local partsHead = UI.Header(p, L["TM_PARTS"])
  add(partsHead, 14, 4)
  local partsHelp = UI.HelpIcon(p, "time", L["TM_PARTS"], L["TM_PARTS_TIP"])
  partsHelp:SetPoint("LEFT", partsHead, "RIGHT", 6, 0)
  local help = UI.Label(p, L["TM_HELP"])
  help:SetWidth(FULL_W)
  add(help, 14, 12)
  bar = UI.DayBar(p, FULL_W)
  add(bar, bar:GetHeight(), 8)
  -- Bottom card (Dukul): what happens when a part of the day begins
  local tc = UI.Card(p, 12, 0, FULL_W, 96)
  tc:ClearAllPoints()
  tc:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, -12)
  local tcTitle = UI.Label(tc, L["TM_BEGINS"], "GameFontNormalLarge")
  tcTitle:SetPoint("TOPLEFT", tc, "TOPLEFT", 16, -14)
  local fade = UI.Slider(p, FULL_W - 32, { label = L["TM_FADE"], min = 0, max = 120, step = 5, default = 45,
    fmt = function(v) return L["SECS_INT"]:format(v) end,
    tip = L["TM_FADE_TIP"],
    get = function() return ns.cfg.timeFade end,
    onChange = function(v) ns.cfg.timeFade = v end })
  fade:SetPoint("TOPLEFT", tc, "TOPLEFT", 16, -44)
  if bar.resetBtn then
    bar.resetBtn:SetParent(p)
    bar.resetBtn:ClearAllPoints()
    -- On the Parts of the day line, over the bar it resets (Dukul, 1.4.0: in the fade card it read as
    -- a reset of the fade). The header's line: the stacker's -48, then the dropdown and its gap.
    local headY = -(48 + UI.DROPDOWN_H + 8)
    bar.resetBtn:SetPoint("RIGHT", p, "TOPRIGHT", -12, headY - 7)
    UI.Tooltip(bar.resetBtn, L["DAY_RESET"], L["TM_RESET_TIP"])
  end
  local r = refresh
  return function() r() fmt:Refresh() fade:Refresh() end
end

-- Baseline: the four values as cards in 2 x 2 (as Time of day), each with its value large and a
-- slider on the game's own range, the mark at the game's default. Moving one changes the
-- baseline at once, and the screen with it (settings are changes from it) (Dukul, 2026-11-26).
local BASE_STEP = { gamma = 0.01, brightness = 1, contrast = 1, bloom = 0.05 }

local function buildBaseline(p)
  local text = UI.Label(p, L["BL_TEXT"])
  text:SetPoint("TOPLEFT", p, "TOPLEFT", 12, -50)
  text:SetWidth(FULL_W)
  text:SetSpacing(2)

  local GAP, CARD_H = 12, 155   -- tall enough to fill down to the actions box (Dukul)
  local cardW = math.floor((FULL_W - GAP) / 2)
  local cards = {}
  local pending = false
  local function apply()
    if pending then return end
    pending = true
    C_Timer.After(0.04, function()
      pending = false
      -- Off: the screen is the baseline itself, so it is written straight away
      if not ns.cfg.enabled then
        if ns.db.baseline then C.WriteAll(ns.db.baseline) end
        W.UpdateStatus()
        return
      end
      D.ClearHolds()
      D.state.target = nil
      D.Evaluate("edit")
    end)
  end
  for i, ch in ipairs(C.list) do
    local k = ch.key
    local g = UI.CHANNEL_GRADIENT[k]
    local card = CreateFrame("Frame", nil, p)
    card:SetSize(cardW, CARD_H)
    card:SetPoint("TOPLEFT", p, "TOPLEFT", 12 + ((i - 1) % 2) * (cardW + GAP), -92 - math.floor((i - 1) / 2) * (CARD_H + GAP))
    local t = g.to
    UI.RoundBox(card, { radius = 10, bottom = { 0, 0, 0, 0.5 }, top = { t[1] * 0.3, t[2] * 0.3, t[3] * 0.3, 0.55 },
      border = { t[1], t[2], t[3], 0.35 } })
    -- The value's icon before its name, gold, as tall as the title (Dukul, 1.4.0)
    local icon = card:CreateTexture(nil, "ARTWORK")
    icon:SetSize(18, 18)
    icon:SetPoint("TOPLEFT", card, "TOPLEFT", 16, -14)
    icon:SetTexture(UI.ICONS .. k)
    icon:SetVertexColor(1, 0.82, 0)
    local name = UI.Label(card, ch.label, "GameFontNormalLarge")
    name:SetPoint("LEFT", icon, "RIGHT", 6, 0)
    local def = UI.Label(card, L["BL_GAME_DEFAULT"]:format(C.Format(k, GAME_DEFAULT[k])), "GameFontHighlightSmall")
    def:SetPoint("TOPLEFT", icon, "BOTTOMLEFT", 0, -4)
    def:SetTextColor(0.6, 0.6, 0.6)
    local big = UI.Label(card, "", "GameFontHighlightHuge")
    big:SetPoint("TOPRIGHT", card, "TOPRIGHT", -16, -14)
    big:SetJustifyH("RIGHT")
    -- The game's Gamma slider shows one decimal (Dukul, 1.4.0: 1.06 read "1.1" there): say so when
    -- the baseline has more
    local shows = UI.Label(card, "", "GameFontHighlightSmall")
    shows:SetPoint("TOPRIGHT", big, "BOTTOMRIGHT", 0, -2)
    shows:SetJustifyH("RIGHT")
    shows:SetTextColor(1, 0.62, 0.25)
    local sl = UI.LightSlider(card, cardW - 24, { label = ch.label, labelW = 0, valueW = 0,
      min = ch.min, max = ch.max, step = BASE_STEP[k], mid = GAME_DEFAULT[k], from = g.from, to = g.to,
      get = function() return ns.db.baseline and ns.db.baseline[k] or GAME_DEFAULT[k] end,
      set = function(v)
        if not ns.db.baseline then return end
        ns.db.baseline[k] = tonumber(C.Format(k, C.Clamp(k, v)))
        big:SetText(C.Format(k, ns.db.baseline[k]))
        apply()
      end })
    sl:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", 12, 10)
    cards[i] = { big = big, slider = sl, key = k, shows = shows }
    if k == "gamma" then
      -- Black-lift tint (1.3.0, Dukul): for screens where Gamma does nothing (UI/BlackLift.lua)
      local lift = UI.Switch(card, { label = L["BL_LIFT"], tip = L["BL_LIFT_TIP"],
        get = function() return ns.cfg.blackLift == true end,
        set = function(v)
          ns.cfg.blackLift = v
          if ns.BlackLift then ns.BlackLift.Update() end
        end })
      lift:SetPoint("TOPLEFT", def, "BOTTOMLEFT", 0, -12)
      local _, size = lift.Text:GetFont()
      UI.FitText(lift.Text, cardW - 32 - 42, size)
      lift:SetLabel(lift.Text:GetText())
      cards[i].lift = lift
    end
  end

  local function refreshCards()
    for _, c in ipairs(cards) do
      c.slider:Refresh()
      if c.lift then c.lift:Refresh() end
      local v = ns.db.baseline and ns.db.baseline[c.key]
      c.big:SetText(v and C.Format(c.key, v) or "-")
      local one = v and c.key == "gamma" and string.format("%.1f", v)
      c.shows:SetText((one and math.abs(tonumber(one) - v) > 0.004) and L["BL_GAME_SHOWS"]:format(one) or "")
    end
  end

  -- Actions in a rounded box at the bottom, the hint just above, as on Places (Dukul)
  local actions = CreateFrame("Frame", nil, p)
  actions:SetPoint("BOTTOMLEFT", p, "BOTTOMLEFT", 12, 8)
  actions:SetSize(FULL_W, 46)
  actions:SetFrameLevel(p:GetFrameLevel())
  UI.RoundBox(actions, { radius = 10, bottom = { 0, 0, 0, 0.5 }, top = { 0.22, 0.17, 0.1, 0.4 },
    border = { 1, 0.82, 0, 0.12 } })
  local save = UI.Button(p, L["BL_USE_SCREEN"], 190, function()
    UI.Confirm(L["BL_USE_SCREEN_Q"], function()
      D.SaveBaseline()
      refreshCards()
      W.UpdateStatus()
    end)
  end)
  save:SetPoint("LEFT", actions, "LEFT", 10, 0)
  UI.Tooltip(save, L["BL_USE_SCREEN"], L["BL_USE_SCREEN_TIP"])
  local reset = UI.Button(p, L["BL_GAME_DEFAULTS"], 150, function()
    UI.Confirm(L["BL_GAME_DEFAULTS_Q"], function()
      if not ns.db.baseline then return end
      for k, v in pairs(GAME_DEFAULT) do ns.db.baseline[k] = v end
      refreshCards()
      apply()
    end)
  end)
  reset:SetPoint("LEFT", save, "RIGHT", 8, 0)
  local tip = UI.Label(p, L["BL_TIP"])
  tip:SetPoint("BOTTOMLEFT", actions, "TOPLEFT", 4, 6)
  tip:SetTextColor(0.7, 0.7, 0.7)
  -- Calibrate (Dukul, 2026-11-27): grey squares to set the baseline by (UI/Calibrate.lua)
  local calib = UI.Button(p, L["BL_CALIBRATE"], 120, function() if ns.Calibrate then ns.Calibrate.Open() end end)
  calib:SetKind("main")
  calib:SetPoint("LEFT", reset, "RIGHT", 8, 0)
  UI.Tooltip(calib, L["BL_CALIBRATE"], L["BL_CALIBRATE_TIP"])
  local help = UI.HelpIcon(p, "own", L["SET_BASELINE"], L["BL_HELP_TIP"])
  help:SetPoint("LEFT", calib, "RIGHT", 10, 0)
  -- The row centred in its box (Dukul, 1.3.1)
  local row = save:GetWidth() + 8 + reset:GetWidth() + 8 + calib:GetWidth() + 10 + help:GetWidth()
  save:ClearAllPoints()
  save:SetPoint("LEFT", actions, "LEFT", math.max(10, math.floor((FULL_W - row) / 2 + 0.5)), 0)
  -- Whatever changed the baseline elsewhere (calibration, Keep this for here, an import, the game's
  -- sliders while Duskfall is off): show it here too (1.3.3 fix; Dukul, a player's report)
  ns.Listen("BASELINE", refreshCards)
  return refreshCards
end

-- Characters (1.3.4, Dukul): a fixed Global line, then a table of characters (race, class and faction
-- icons, name, last seen, Style, own Looks); the card under it lists what is only for the picked
-- character, ticked, with Move to / Copy to (Global or another character) and the round X that
-- removes the character. The list and the card scroll inside; the page does not.
local CH_RACES = { human = true, dwarf = true, nightelf = true, gnome = true, orc = true, scourge = true,
                   tauren = true, troll = true, skyborne = true }
local GAME_ICON = "Interface\\Icons\\"
local COL = { icons = 6, name = 82, seen = 300, style = 400, own = 600 }
local GREY_C = "|cff9d9d9d"

local function setIcon(tex, path, trim)
  tex:SetTexture(path)
  tex:SetShown(path ~= nil)
  if trim then tex:SetTexCoord(0.08, 0.92, 0.08, 0.92) else tex:SetTexCoord(0, 1, 0, 1) end
end

local function charIcons(row, c)
  local race = c.race and c.race:lower()
  setIcon(row.race, (race and CH_RACES[race]) and (UI.ART .. "Races\\" .. race .. "-"
    .. (c.sex == 3 and "female" or "male")) or nil, true)
  setIcon(row.class, c.class and (GAME_ICON .. "ClassIcon_" .. c.class) or nil, true)
  local f = c.faction == "Alliance" and "UI_AllianceIcon" or c.faction == "Horde" and "UI_HordeIcon" or nil
  setIcon(row.faction, f and (GAME_ICON .. f) or nil, false)
end

local function looksText(n)
  return n == 1 and L["CH_LOOKS_ONE"] or L["CH_LOOKS_MANY"]:format(n)
end

local function buildCharacters(p)
  local sel = ns.charKey
  local refresh, refreshCard

  -- The Global line, fixed on top
  local gl = CreateFrame("Frame", nil, p)
  gl:SetPoint("TOPLEFT", p, "TOPLEFT", 12, -50)
  gl:SetPoint("TOPRIGHT", p, "TOPRIGHT", -12, -50)
  gl:SetHeight(32)
  gl:SetFrameLevel(p:GetFrameLevel())
  UI.RoundBox(gl, { radius = 8, bottom = { 0, 0, 0, 0.45 }, top = { 0.2, 0.15, 0.09, 0.4 },
    border = { 1, 0.82, 0, 0.22 } })
  local glIcon = p:CreateTexture(nil, "ARTWORK")
  glIcon:SetSize(20, 20)
  glIcon:SetPoint("LEFT", gl, "LEFT", COL.icons + 4, 0)
  glIcon:SetTexture(UI.ART .. "icon")
  local glName = UI.Label(p, L["SCOPE_GLOBAL"], "GameFontNormal")
  glName:SetPoint("LEFT", gl, "LEFT", COL.name + 4, 0)
  local glStyle = UI.Label(p, "", "GameFontHighlight")
  glStyle:SetPoint("LEFT", gl, "LEFT", COL.style + 4, 0)
  glStyle:SetWidth(COL.own - COL.style - 8)
  glStyle:SetJustifyH("LEFT")
  glStyle:SetWordWrap(false)
  local glOwn = UI.Label(p, "", "GameFontHighlight")
  glOwn:SetPoint("LEFT", gl, "LEFT", COL.own + 4, 0)
  gl:EnableMouse(true)
  UI.Tooltip(gl, L["SCOPE_GLOBAL"], L["CH_GLOBAL_TIP"])

  -- Column heads
  local heads = { { "name", L["CH_COL_NAME"] }, { "seen", L["CH_COL_SEEN"] }, { "style", L["CH_COL_STYLE"] },
                  { "own", L["CH_COL_OWN"] } }
  for _, h in ipairs(heads) do
    local t = UI.Label(p, h[2], "GameFontNormalSmall")
    t:SetPoint("TOPLEFT", p, "TOPLEFT", 12 + COL[h[1]] + 4, -92)
    t:SetTextColor(0.6, 0.6, 0.6)
  end

  local box = CreateFrame("Frame", nil, p, "WowScrollBoxList")
  box:SetPoint("TOPLEFT", p, "TOPLEFT", 12, -108)
  box:SetPoint("TOPRIGHT", p, "TOPRIGHT", -30, -108)
  box:SetHeight(160)
  local scroll = CreateFrame("EventFrame", nil, p, "MinimalScrollBar")
  scroll:SetPoint("TOPLEFT", box, "TOPRIGHT", 8, 0)
  scroll:SetPoint("BOTTOMLEFT", box, "BOTTOMRIGHT", 8, 0)

  local view = CreateScrollBoxListLinearView()
  view:SetElementExtent(32)
  view:SetElementInitializer("Button", function(row, e)
    if not row.name then
      row.shade = row:CreateTexture(nil, "BACKGROUND")
      row.shade:SetAllPoints()
      row.shade:SetColorTexture(0, 0, 0, 0.25)
      row.hl = UI.SelBox(row, { color = { 1, 0.82, 0, 0.12 } })
      row.hover = UI.HoverBox(row)
      local x = COL.icons
      for _, k in ipairs({ "race", "class", "faction" }) do
        local t = row:CreateTexture(nil, "ARTWORK")
        t:SetSize(20, 20)
        t:SetPoint("LEFT", row, "LEFT", x, 0)
        row[k] = t
        x = x + 24
      end
      local function col(key, w)
        local fs = UI.Label(row, "", "GameFontHighlight")
        fs:SetPoint("LEFT", row, "LEFT", COL[key] + 4, 0)
        fs:SetWidth(w)
        fs:SetJustifyH("LEFT")
        fs:SetWordWrap(false)
        return fs
      end
      row.name = col("name", COL.seen - COL.name - 8)
      row.seen = col("seen", COL.style - COL.seen - 8)
      row.style = col("style", COL.own - COL.style - 8)
      row.own = col("own", 100)
      row:SetScript("OnClick", function(self)
        sel = self.guid
        refresh()
      end)
    end
    local c = e.c
    row.guid = e.guid
    charIcons(row, c)
    local name = UI.CharColored(e.guid)
    if e.guid == ns.charKey then name = name .. "  " .. GREY_C .. L["SL_YOU"] .. "|r" end
    row.name:SetText(name)
    row.seen:SetText(e.guid == ns.charKey and L["CH_NOW"] or date("%Y-%m-%d", c.last or 0))
    local st = ns.StyleOf(e.guid)
    local stName = st and st.name or "?"
    if st and ns.ScopeOf(st.scope, e.guid, true) ~= "char" then
      row.style:SetText(GREY_C .. stName .. " (" .. L["SCOPE_GLOBAL"] .. ")|r")
    else
      row.style:SetText(stName)
    end
    local _, looks = ns.CharUse(e.guid)
    row.own:SetText(looks > 0 and looksText(looks) or (GREY_C .. "-|r"))
    row.shade:SetShown(e.index % 2 == 0)
    row.hl:SetShown(e.guid == sel)
  end)
  ScrollUtil.InitScrollBoxListWithScrollBar(box, scroll, view)
  UI.AutoHideScroll(box, scroll)

  -- The card: what is only for the picked character
  local cardF = CreateFrame("Frame", nil, p)
  cardF:SetPoint("TOPLEFT", box, "BOTTOMLEFT", 0, -10)
  cardF:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", -12, 10)
  cardF:SetFrameLevel(p:GetFrameLevel())
  UI.RoundBox(cardF, { radius = 10, bottom = { 0, 0, 0, 0.45 }, top = { 0.2, 0.15, 0.09, 0.4 },
    border = { 1, 0.82, 0, 0.22 } })
  local cTitle = UI.Label(p, "", "GameFontNormalLarge")
  cTitle:SetPoint("TOPLEFT", cardF, "TOPLEFT", 16, -14)
  local removeX = UI.ClearX(p, 22, nil, L["BTN_REMOVE"], L["CH_NOTE"])
  removeX:SetPoint("TOPRIGHT", cardF, "TOPRIGHT", -10, -10)
  local none = UI.Label(p, "", "GameFontHighlight")
  none:SetPoint("TOPLEFT", cardF, "TOPLEFT", 16, -44)
  none:SetPoint("RIGHT", cardF, "RIGHT", -16, 0)
  none:SetTextColor(0.68, 0.68, 0.68)

  local items, ticked = {}, {}
  local ibox = CreateFrame("Frame", nil, p, "WowScrollBoxList")
  ibox:SetPoint("TOPLEFT", cardF, "TOPLEFT", 12, -40)
  ibox:SetPoint("BOTTOMRIGHT", cardF, "BOTTOMRIGHT", -26, 44)
  local iscroll = CreateFrame("EventFrame", nil, p, "MinimalScrollBar")
  iscroll:SetPoint("TOPLEFT", ibox, "TOPRIGHT", 6, 0)
  iscroll:SetPoint("BOTTOMLEFT", ibox, "BOTTOMRIGHT", 6, 0)
  local iview = CreateScrollBoxListLinearView()
  iview:SetElementExtent(26)
  local moveB, copyB
  local function buttons()
    local on = false
    for _, it in ipairs(items) do if ticked[it] then on = true end end
    moveB:SetEnabled(on)
    copyB:SetEnabled(on)
  end
  iview:SetElementInitializer("Frame", function(row, it)
    if not row.sw then
      -- The switch reads and writes row.item, so a reused row always ticks its current item
      row.sw = UI.Switch(row, { label = "",
        get = function() return row.item and ticked[row.item] or false end,
        set = function(v) if row.item then ticked[row.item] = v end buttons() end })
      row.sw:SetPoint("LEFT", row, "LEFT", 0, 0)
      row.where = UI.Label(row, "", "GameFontHighlightSmall")
      row.where:SetPoint("RIGHT", row, "RIGHT", -6, 0)
      row.where:SetJustifyH("RIGHT")
      row.where:SetTextColor(0.6, 0.6, 0.6)
    end
    row.item = it
    local label
    if it.look then
      local SP = ns.SimplePlaces
      label = (SP and SP.LookLabel and SP.LookLabel(it.look)) or it.look.name or "?"
      local sn = it.style.name or "?"
      row.where:SetText(it.used and L["CH_IN_STYLE"]:format(sn) or L["CH_NOT_USED"]:format(sn, ns.CharName(sel)))
    else
      label = L["CH_ITEM_STYLE"]:format(it.style.name or "?")
      row.where:SetText("")
    end
    if not it.used then label = GREY_C .. label .. "|r" end
    row.sw:SetLabel(label)
    row.sw:SetChecked(ticked[it] and true or false, true)
  end)
  ScrollUtil.InitScrollBoxListWithScrollBar(ibox, iscroll, iview)
  UI.AutoHideScroll(ibox, iscroll)

  local function apply(to, copy)
    local list = {}
    for _, it in ipairs(items) do if ticked[it] then list[#list + 1] = it end end
    if #list == 0 then return end
    local function go()
      for _, n in ipairs(ns.MoveOwn(list, sel, to, copy)) do ns.Print(n) end
      D.ClearHolds()
      D.state.target = nil
      D.Evaluate("chars")
      refresh()
    end
    -- Ask first when a Style made Global takes the place of the Global Style now, or when a Look goes
    -- to a character whose Style does not hold it (it would never apply to them)
    local ask = {}
    if to == "global" then
      local cur
      for _, st in ipairs(ns.db.styles) do
        if ns.IsGlobalStyle(st) then cur = st break end
      end
      for _, it in ipairs(list) do
        if not it.look and cur and cur ~= it.style then
          ask[#ask + 1] = L["CH_GLOBAL_Q"]:format(it.style.name or "?", cur.name or "?")
          break
        end
      end
    else
      -- A Style in this same move counts: it becomes the target's Style first
      local theirs = ns.StyleOf(to)
      for _, it in ipairs(list) do
        if not it.look then theirs = it.style end
      end
      for _, it in ipairs(list) do
        if it.look and it.style ~= theirs then
          ask[#ask + 1] = L["CH_UNUSED_Q"]:format(ns.CharName(to))
          break
        end
      end
    end
    if #ask > 0 then UI.Confirm(table.concat(ask, "\n\n"), go) else go() end
  end
  local function targetMenu(owner, copy)
    if not (MenuUtil and MenuUtil.CreateContextMenu) then return end
    UI.ContextMenu(owner, function(_, root)
      if not copy then root:CreateButton(L["SCOPE_GLOBAL"], function() apply("global") end) end
      local list = {}
      for guid, c in pairs(ns.db.chars) do
        if guid ~= sel then list[#list + 1] = { guid = guid, name = c.name or "" } end
      end
      table.sort(list, function(a, b) return a.name < b.name end)
      for _, e in ipairs(list) do
        root:CreateButton(UI.CharColored(e.guid), function() apply(e.guid, copy) end)
      end
    end)
  end
  moveB = UI.Button(p, L["CH_MOVE"], 120, function(self) targetMenu(self, false) end, 24)
  copyB = UI.Button(p, L["CH_COPY"], 120, function(self) targetMenu(self, true) end, 24)
  copyB:SetPoint("BOTTOMRIGHT", cardF, "BOTTOMRIGHT", -14, 12)
  moveB:SetPoint("RIGHT", copyB, "LEFT", -8, 0)
  UI.Tooltip(moveB, L["CH_MOVE"], L["CH_MOVE_TIP"])
  UI.Tooltip(copyB, L["CH_COPY"], L["CH_COPY_TIP"])

  removeX:SetScript("OnClick", function()
    local c = ns.db.chars[sel]
    if not c or sel == ns.charKey then return end
    UI.Confirm(L["CH_REMOVE_Q"]:format(c.name or "?"), function()
      local emptied = ns.RemoveCharacter(sel)
      if emptied and emptied > 0 then
        ns.Print("|cffff9f40" .. L["SL_SCOPES_EMPTIED"] .. "|r", emptied)
      end
      sel = ns.charKey
      D.state.target = nil
      D.Evaluate("chars")
      refresh()
    end)
  end)

  refreshCard = function()
    if not (sel and ns.db.chars[sel]) then sel = ns.charKey end
    cTitle:SetText(L["CH_OWN_TITLE"]:format(sel and UI.CharColored(sel) or "?"))
    removeX:SetShown(sel ~= nil and sel ~= ns.charKey and ns.db.chars[sel] ~= nil)
    items = sel and ns.CharOwn(sel) or {}
    ticked = {}
    for _, it in ipairs(items) do ticked[it] = true end
    none:SetText(#items == 0 and L["CH_OWN_NONE"]:format(sel and ns.CharName(sel) or "?") or "")
    ibox:SetDataProvider(CreateDataProvider(items))
    buttons()
  end

  refresh = function()
    local g
    for _, st in ipairs(ns.db.styles) do
      if ns.IsGlobalStyle(st) then g = st break end
    end
    g = g or ns.db.styles[1]
    glStyle:SetText(g and g.name or "?")
    local n = 0
    for _, look in ipairs(g and g.looks or {}) do
      if ns.ScopeOf(look.scope) == "global" then n = n + 1 end
    end
    glOwn:SetText(looksText(n))
    local list = {}
    for guid, c in pairs(ns.db.chars) do list[#list + 1] = { guid = guid, c = c } end
    table.sort(list, function(a, b) return (a.c.name or "") < (b.c.name or "") end)
    for i, e in ipairs(list) do e.index = i end
    box:SetDataProvider(CreateDataProvider(list), ScrollBoxConstants and ScrollBoxConstants.RetainScrollPosition)
    refreshCard()
  end
  return refresh
end

local function buildDisplay(p)
  local controls = {}
  local HALF = math.floor((FULL_W - 12) / 2)
  local DD_W = HALF - 32

  local _, mm = card(p, 12, -50, HALF, 262, L["DS_MINIMAP"], nil, controls)
  -- The indicator: off, or on with the icon that goes round it (1.4.2, Dukul; was a switch). Two
  -- settings behind it: moon (on / off, as before) and moonIcon, so old settings read as they are.
  local indicator = mm(UI.Dropdown(p, DD_W, { label = L["HELP_INDICATOR"],
    tip = L["DS_MOON_TIP"],
    items = { { "off", L["WIN_OFF"] }, { "dynamic", L["DS_MOON_DYNAMIC"] }, { "time", L["SET_TIME"] },
              { "weather", L["DS_MOON_WEATHER"] }, { "duskfall", L["DS_MOON_DUSKFALL"] } },
    get = function() return ns.cfg.moon == false and "off" or (ns.cfg.moonIcon or "dynamic") end,
    set = function(v)
      local was = ns.cfg.moon ~= false
      ns.cfg.moon = v ~= "off"
      if v ~= "off" then ns.cfg.moonIcon = v end
      ns.Moon.Apply()
      if ns.Moon.UpdateBadge then ns.Moon.UpdateBadge() end
      if v ~= "off" and not was and not ns.Moon.Found() then ns.Print(L["DS_NO_MOON"]) end
    end }), UI.DROPDOWN_H, 10)
  -- "?" to the Help page about the indicator and its glow (Dukul, 1.3.0): beside the label
  local indicatorHelp = UI.HelpIcon(p, "indicator", L["HELP_INDICATOR"], L["DS_MOON_HELP_TIP"])
  indicatorHelp:SetPoint("LEFT", indicator.label, "RIGHT", 6, 0)
  mm(UI.Check(p, { label = L["DS_GLOW"],
    tip = L["DS_GLOW_TIP"],
    get = function() return ns.cfg.ringGlow ~= false end,
    set = function(v)
      ns.cfg.ringGlow = v
      ns.Moon.UpdateRings()
    end }), 26, 10)
  mm(UI.Dropdown(p, DD_W, { label = L["DS_BUTTON"],
    tip = L["DS_BUTTON_TIP"],
    items = { { "auto", L["DS_AUTO"] }, { "always", L["DS_ALWAYS"] }, { "never", L["DS_NEVER"] } },
    get = function() return ns.cfg.minimapButton or "auto" end,
    set = function(v) ns.cfg.minimapButton = v ns.UpdateMinimapButton() end }), UI.DROPDOWN_H, 10)
  -- Several parts at once (1.3.3, Dukul): ticks, shown in this order
  local BR_PARTS = { { "style", L["DS_BR_STYLE"], L["DS_BR_S_STYLE"] }, { "look", L["DS_BR_LOOK"], L["DS_BR_S_LOOK"] },
                     { "values", L["DS_BR_VALUES"], L["DS_BR_S_VALUES"] }, { "change", L["DS_BR_CHANGE"], L["DS_BR_S_CHANGE"] },
                     { "light", L["DS_BR_LIGHT"], L["DS_BR_S_LIGHT"] }, { "time", L["DS_BR_TIME"], L["DS_BR_S_TIME"] },
                     { "blend", L["DS_BR_BLEND"], L["DS_BR_S_BLEND"] }, { "next", L["DS_BR_NEXT"], L["DS_BR_S_NEXT"] } }
  mm(UI.Dropdown(p, DD_W, { label = L["DS_BROKER"],
    tip = L["DS_BROKER_TIP"], multi = true, items = BR_PARTS,
    isOn = function(v) return ns.cfg.brokerParts[v] == true end,
    toggle = function(v)
      ns.cfg.brokerParts[v] = not ns.cfg.brokerParts[v]
      ns.UpdateBroker()
    end,
    summary = function()
      local on = {}
      for _, it in ipairs(BR_PARTS) do if ns.cfg.brokerParts[it[1]] then on[#on + 1] = it[3] end end   -- short names
      if #on == 0 then return L["DS_BR_NONE"] end
      return table.concat(on, L["KH_SEP"])
    end }), UI.DROPDOWN_H, 8)

  -- The game's own colorblind filter (Options > Accessibility), here for quick switching (Dukul).
  -- colorblindSimulator 0-3 and colorblindWeaknessFactor 0-1 exist on Forever (Dukul, 2026-11-26:
  -- "0 0.5"). Read from the game each time, never stored by Duskfall.
  local function cvarNum(name, d) return tonumber(GetCVar(name)) or d end
  local _, cb = card(p, 12 + HALF + 12, -50, HALF, 262, L["DS_CB"], L["DS_CB_DESC"], controls)
  cb(UI.Dropdown(p, DD_W, { label = L["DS_FILTER"],
    items = { { 0, L["WIN_OFF"] }, { 1, L["DS_PROT"] }, { 2, L["DS_DEUT"] }, { 3, L["DS_TRIT"] } },
    get = function() return cvarNum("colorblindSimulator", 0) end,
    set = function(v) SetCVar("colorblindSimulator", v) end }), UI.DROPDOWN_H, 10)
  cb(UI.Slider(p, DD_W, { label = L["DS_STRENGTH"], min = 0, max = 1, step = 0.05, default = 0.5,
    fmt = function(v) return L["PCT_FMT"]:format(math.floor(v * 100 + 0.5)) end,
    tip = L["DS_STRENGTH_TIP"],
    get = function() return cvarNum("colorblindWeaknessFactor", 0.5) end,
    onChange = function(v) SetCVar("colorblindWeaknessFactor", v) end }), UI.SLIDER_H, 8)
  cb(UI.Check(p, { label = L["DS_CURSOR"],
    tip = L["DS_CURSOR_TIP"],
    get = function() return ns.cfg.cursorLight ~= false end,
    set = function(v) ns.cfg.cursorLight = v end }), 26, 4)
  cb(UI.Slider(p, DD_W, { label = L["DS_LIGHT"], min = 0.25, max = 3, step = 0.05, default = 1,
    fmt = function(v) return L["PCT_FMT"]:format(math.floor(v * 100 + 0.5)) end,
    tip = L["DS_LIGHT_TIP"],
    get = function() return tonumber(ns.cfg.cursorLightStrength) or 1 end,
    onChange = function(v)
      ns.cfg.cursorLightStrength = v
      if ns.CursorLight then ns.CursorLight.Refresh() end
    end }), UI.SLIDER_H, 8)

  local _, sd = card(p, 12, -324, FULL_W, 150, L["DS_STATUS"], L["DS_STATUS_DESC"], controls)
  -- Four in a row (1.3.0): Show, Stays, the Light slider, what it saves for
  local QW = math.floor((FULL_W - 32 - 3 * 12) / 4)
  local show = sd(UI.Dropdown(p, QW, { label = L["DS_SHOW"],
    items = { { "off", L["DS_NEVER"] }, { "change", L["DS_ON_CHANGE"] }, { "always", L["DS_ALWAYS"] } },
    get = function() return ns.cfg.statusDisplay end,
    set = function(v)
      ns.cfg.statusDisplay = v
      ns.StatusDisplay.Refresh(v == "change")
    end }), UI.DROPDOWN_H, 10)
  -- Stays (Dukul, 2026-11-27): as long as the change runs, or some seconds after it
  local stays = UI.Dropdown(p, QW, { label = L["DS_STAYS"],
    tip = L["DS_STAYS_TIP"],
    items = { { "change", L["DS_AS_LONG"] }, { 2, L["DS_AFTER"]:format(2) }, { 4, L["DS_AFTER"]:format(4) },
              { 6, L["DS_AFTER"]:format(6) }, { 10, L["DS_AFTER"]:format(10) }, { 15, L["DS_AFTER"]:format(15) } },
    get = function()
      if ns.cfg.statusStay == "change" then return "change" end
      return tonumber(ns.cfg.statusSeconds) or 4
    end,
    set = function(v)
      if v == "change" then
        ns.cfg.statusStay = "change"
      else
        ns.cfg.statusStay = "seconds"
        ns.cfg.statusSeconds = v
      end
    end })
  stays:SetPoint("TOPLEFT", show, "TOPLEFT", QW + 12, 0)
  controls[#controls + 1] = stays
  local function sdRefresh() if ns.StatusDisplay then ns.StatusDisplay.Refresh() end end
  local ql = UI.Dropdown(p, QW, { label = L["QL_SHOW"], tip = L["QL_SHOW_TIP"],
    items = { { "status", L["QL_WITH_STATUS"] }, { "off", L["WIN_OFF"] } },
    get = function() return ns.cfg.quickLight or "status" end,
    set = function(v) ns.cfg.quickLight = v sdRefresh() end })
  ql:SetPoint("TOPLEFT", show, "TOPLEFT", 2 * (QW + 12), 0)
  controls[#controls + 1] = ql
  local qlFor = UI.Dropdown(p, QW, { label = L["QL_FOR"], tip = L["QL_FOR_TIP"],
    items = { { "place", L["QL_FOR_PLACE"] }, { "io", L["QL_FOR_IO"] }, { "iotime", L["QL_FOR_IOTIME"] } },
    get = function() return ns.cfg.quickLightFor or "place" end,
    set = function(v) ns.cfg.quickLightFor = v sdRefresh() end })
  qlFor:SetPoint("TOPLEFT", show, "TOPLEFT", 3 * (QW + 12), 0)
  controls[#controls + 1] = qlFor
  local move = UI.Button(p, L["DS_MOVE"], 120, function() ns.StatusDisplay.Unlock(20) end)
  UI.Tooltip(move, L["DS_MOVE"], L["DS_MOVE_TIP"])
  -- Centred in the card (Dukul, 1.3.1): Move 120 + Reset position 120 + Test 90, 8 apart
  sd(move, 22, 8, math.floor((FULL_W - (120 + 8 + 120 + 8 + 90)) / 2 + 0.5) - 16)
  local reset = UI.Button(p, L["DS_RESET_POS"], 120, function() ns.StatusDisplay.ResetPosition() end)
  reset:SetPoint("LEFT", move, "RIGHT", 8, 0)
  local test = UI.Button(p, L["DS_TEST"], 90, function() ns.StatusDisplay.Test() end)
  test:SetPoint("LEFT", reset, "RIGHT", 8, 0)
  UI.Tooltip(test, L["DS_TEST"], L["DS_TEST_TIP"])
  return refresher(controls)
end

-- Share my values (H, 1.4.0, Dukul): a plain text report players paste on GitHub or Discord, so the
-- presets can be tuned from real setups. Never names, realm or guild; places by ID. "key: value" lines.
local REPORT_CVARS = { "uiScale", "useUiScale", "gxWindow", "gxMaximize", "graphicsQuality", "renderScale",   --noloc
  "Gamma", "Brightness", "Contrast", "bloomUserMult", "HDROutput", "HDRPeakBrightness", "useHDRPeakBrightness",   --noloc
  "HDRBrightness", "useHDRBrightness", "HDRFactor", "RenderFormat" }   --noloc
local function reportLines()
  local out = {}
  local function add(s) out[#out + 1] = s end
  local function cv(n)
    local ok, v = pcall(C_CVar.GetCVar, n)
    return ok and v or nil
  end
  add("Duskfall report 1")   --noloc
  local ver, build = GetBuildInfo()
  add("duskfall: " .. tostring(ns.VERSION))   --noloc
  add("client: " .. tostring(ver) .. " " .. tostring(build) .. " " .. tostring(GetLocale and GetLocale() or "?"))   --noloc
  local pw, ph = GetPhysicalScreenSize()
  add("screen: " .. tostring(pw) .. "x" .. tostring(ph))   --noloc
  local cvs = {}
  for _, n in ipairs(REPORT_CVARS) do
    local v = cv(n)
    if v ~= nil then cvs[#cvs + 1] = n .. "=" .. v end
  end
  add("cvars: " .. table.concat(cvs, " "))   --noloc
  local b, parts = ns.db.baseline or {}, {}
  for _, ch in ipairs(C.list) do parts[#parts + 1] = ch.key .. "=" .. (b[ch.key] and C.Format(ch.key, b[ch.key]) or "?") end
  add("baseline: " .. table.concat(parts, " "))   --noloc
  local P, pre = ns.Presets, {}
  for _, id in ipairs(ns.PRESET_ORDER or {}) do pre[#pre + 1] = id .. "=" .. (P.IsOn(id) and "on" or "off") end   --noloc
  for _, g in ipairs(P.GROUPS or {}) do pre[#pre + 1] = g.id .. "=" .. (P.GroupOn(g.id) and "on" or "off") end   --noloc
  add("presets: " .. table.concat(pre, " ") .. " all=" .. (P.AllOn() and "on" or "off")   --noloc
    .. " headroom=" .. (ns.cfg.presetHeadroom ~= false and "on" or "off")   --noloc
    -- Your setup: what it comes to, and the choices behind it ("-" = no room picked)
    .. string.format(" strength=%.2f bloom=%.2f room=%s taste=%+d%%", P.Strength(), P.BloomCut(),   --noloc
      ns.cfg.presetRoom or "-", P.Pct(ns.cfg.presetTaste)))   --noloc
  for id, keys in pairs(ns.db.presetOff or {}) do
    for k in pairs(keys) do add("preset off: " .. id .. " " .. k) end   --noloc
  end
  for k, v in pairs(ns.db.presetScale or {}) do add("strength here: " .. k .. " " .. string.format("%+d%%", P.Pct(v))) end   --noloc
  local style = ns.Resolver.ActiveStyle()
  local tr = style.transition or {}
  local bk = ns.cfg.buckets or {}
  add("style: mode=" .. tostring(tr.mode) .. " clarity=" .. tostring(style.clarity or 0)   --noloc
    .. " between=" .. tostring(style.between or "blend"))   --noloc
  -- The hours each part of the day starts, on their own line so a reader sees them (Dukul, 1.4.0)
  add("time: clock=" .. tostring(ns.cfg.clock)   --noloc
    .. " dawn=" .. tostring(bk.dawn) .. " day=" .. tostring(bk.day)   --noloc
    .. " dusk=" .. tostring(bk.dusk) .. " night=" .. tostring(bk.night))   --noloc
  for _, look in ipairs(style.looks or {}) do
    local vals = {}
    for _, ch in ipairs(C.list) do
      local x = look.values and tonumber(look.values[ch.key])
      if x then vals[#vals + 1] = ch.key .. "=" .. ((not look.absolute and x > 0) and "+" or "") .. C.Format(ch.key, x) end
    end
    local flags = {}
    if look.absolute then flags[#flags + 1] = "fixed" end   --noloc
    if look.stack then flags[#flags + 1] = "ontop" end   --noloc
    if type(look.ignore) == "table" and look.ignore.time then flags[#flags + 1] = "notime" end   --noloc
    if type(look.ignore) == "table" and look.ignore.weather then flags[#flags + 1] = "noweather" end   --noloc
    if look.on == false then flags[#flags + 1] = "off" end   --noloc
    if not UI.ScopeIsGlobal(look.scope) then flags[#flags + 1] = "char" end   --noloc
    add("set: where=" .. (#(look.where or {}) > 0 and table.concat(look.where, ",") or "-")   --noloc
      .. " when=" .. (#(look.when or {}) > 0 and table.concat(look.when, ",") or "-")   --noloc
      .. " " .. table.concat(vals, " ") .. (#flags > 0 and (" [" .. table.concat(flags, ",") .. "]") or ""))   --noloc
  end
  return out
end
ns.ReportLines = reportLines

local function buildReport(p)
  local desc = UI.Label(p, L["REP_DESC"], "GameFontHighlight")
  desc:SetPoint("TOPLEFT", p, "TOPLEFT", 14, -52)
  desc:SetWidth(FULL_W - 4)
  desc:SetSpacing(2)
  desc:SetTextColor(0.88, 0.86, 0.82)
  local never = UI.Label(p, L["REP_NEVER"], "GameFontHighlightSmall")
  never:SetPoint("TOPLEFT", desc, "BOTTOMLEFT", 0, -8)
  never:SetWidth(FULL_W - 4)
  never:SetTextColor(0.5, 0.85, 0.5)
  -- The report itself, one row per line, scrolling inside its card (the page does not)
  local area = UI.Card(p, 12, 0, FULL_W, 10)
  area:ClearAllPoints()
  area:SetPoint("TOPLEFT", never, "BOTTOMLEFT", -2, -10)
  area:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", -12, 50)
  local box = CreateFrame("Frame", nil, p, "WowScrollBoxList")
  box:SetPoint("TOPLEFT", area, "TOPLEFT", 12, -8)
  box:SetPoint("BOTTOMRIGHT", area, "BOTTOMRIGHT", -26, 8)
  local bar = CreateFrame("EventFrame", nil, p, "MinimalScrollBar")
  bar:SetPoint("TOPLEFT", box, "TOPRIGHT", 6, 0)
  bar:SetPoint("BOTTOMLEFT", box, "BOTTOMRIGHT", 6, 0)
  local view = CreateScrollBoxListLinearView()
  view:SetElementExtent(16)
  view:SetElementInitializer("Frame", function(row, line)
    if not row.t then
      row.t = UI.Label(row, "", "GameFontHighlightSmall")
      row.t:SetAllPoints()
      row.t:SetWordWrap(false)
      row.t:SetTextColor(0.8, 0.8, 0.8)
    end
    row.t:SetText(line)
  end)
  ScrollUtil.InitScrollBoxListWithScrollBar(box, bar, view)
  UI.AutoHideScroll(box, bar)
  local lines = {}
  -- Three numbered steps (Dukul, 1.4.0): the links first, Copy second. The links use the same copy
  -- box (addons cannot open a browser), so a link copied after the report would replace it.
  --   1. Go to: [GitHub] [Discord] | 2. Copy your values: [Copy] | 3. Paste them in a new post there.
  local function step(key, fitW)
    local fs = UI.Label(p, L[key], "GameFontNormal")
    if fitW then
      local _, size = fs:GetFont()
      UI.FitText(fs, fitW, size)
    end
    return fs
  end
  -- One screen pixel wide at any UI scale (1 UI unit came out as 1 or 2 pixels: Dukul's screenshot)
  local dividers = {}
  local function pixelWide()
    local u = 1
    if PixelUtil and PixelUtil.GetPixelToUIUnitFactor then
      u = PixelUtil.GetPixelToUIUnitFactor() / math.max(0.01, p:GetEffectiveScale())   -- UI units per pixel
    end
    for _, t in ipairs(dividers) do t:SetWidth(u) end
  end
  local function divider(after)
    local t = p:CreateTexture(nil, "ARTWORK")
    t:SetColorTexture(1, 0.82, 0, 0.28)
    t:SetSize(1, 22)
    t:SetPoint("LEFT", after, "RIGHT", 12, 0)
    dividers[#dividers + 1] = t
    return t
  end
  p:HookScript("OnShow", pixelWide)
  local s1 = step("REP_STEP1", 150)
  s1:SetPoint("LEFT", p, "BOTTOMLEFT", 14, 27)
  local inviteURL
  for _, l in ipairs(ns.LINKS) do if l.key == "discord" then inviteURL = l.url end end
  -- GitHub: straight to a new post in the Preset data category
  local gh = UI.Button(p, "GitHub", 88, function(self)   --noloc
    UI.Copy("GitHub", "https://github.com/DukulWoW/Duskfall/discussions/new?category=preset-data", self)   --noloc
  end, 26)
  gh:SetPoint("LEFT", s1, "RIGHT", 8, 0)
  UI.Tooltip(gh, "GitHub", L["REP_LINK_TIP"])   --noloc
  -- Discord: the #duskfall-presets thread channel (opens for members); right-click = the invite
  local dc = UI.Button(p, "Discord", 88, nil, 26)   --noloc
  dc:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  dc:SetScript("OnClick", function(self, mb)
    if mb == "RightButton" then UI.Copy("Discord", inviteURL or "", self) return end   --noloc
    UI.Copy("#duskfall-presets", "https://discord.com/channels/1575861430367027392/1577672778834780361", self)   --noloc
  end)
  dc:SetPoint("LEFT", gh, "RIGHT", 8, 0)
  UI.Tooltip(dc, "Discord", L["REP_DISCORD_TIP"])   --noloc
  local d1 = divider(dc)
  local s2 = step("REP_STEP2", 170)
  s2:SetPoint("LEFT", d1, "RIGHT", 12, 0)
  local copy = UI.Button(p, L["REP_COPY"], 96, function(self)
    -- In a code block (Dukul, 1.4.0): Discord and GitHub show it as plain lines, nothing to add by hand.
    -- Above it, only in the copied text, a few lines to fill in (English: the posts are read in English)
    local head = "**Monitor:** OLED / LED / other\n"   --noloc
      .. "**HDR:** " .. (UI.HDROn() and "On" or "Off") .. "\n"   --noloc
      .. "**Room:** " .. (ns.cfg.presetRoom or "dark / dim / bright") .. "\n"   --noloc
      .. "**What looked wrong without Duskfall:** \n\n"   --noloc
    UI.Copy(L["REP_BTN"], head .. "```\n" .. table.concat(lines, "\n") .. "\n```", self)   --noloc
  end, 26)
  copy:SetKind("main")
  copy:SetPoint("LEFT", s2, "RIGHT", 8, 0)
  UI.Tooltip(copy, L["REP_COPY"], L["REP_COPY_TIP"])
  local d2 = divider(copy)
  -- the last step takes the rest of the row, on two lines where it needs them (never cut)
  local s3 = step("REP_STEP3")
  s3:SetPoint("LEFT", d2, "RIGHT", 12, 0)
  s3:SetPoint("RIGHT", p, "RIGHT", -12, 0)
  s3:SetJustifyH("LEFT")
  s3:SetWordWrap(true)
  s3:SetMaxLines(2)
  return function()
    if ns.ShareNudge then ns.ShareNudge.Opened() end   -- no more nudges: the player found it
    pixelWide()
    lines = reportLines()
    box:SetDataProvider(CreateDataProvider(lines))
  end
end

local SUBPAGES = {
  { key = "general", title = L["SET_GENERAL"], build = buildGeneral, icon = "Interface\\Icons\\Trade_Engineering",
    desc = L["SET_GENERAL_DESC"],
    summary = function()
      if not ns.cfg.enabled then return "|cffff6060" .. L["SET_SWITCHED_OFF"] .. "|r" end
      return L["SET_GENERAL_SUM"]:format(ns.cfg.debounce or 0.5)
    end },
  { key = "time", title = L["SET_TIME"], build = buildTime,
    desc = L["SET_TIME_DESC"],
    iconFn = function() return UI.ART .. "Day\\ui-" .. ns.Situations.Snapshot().period end,
    summary = function()
      local env = ns.Situations.Snapshot()
      local name = { dawn = L["PERIOD_DAWN"], day = L["PERIOD_DAY"], dusk = L["PERIOD_DUSK"], night = L["PERIOD_NIGHT"] }
      return L[ns.cfg.clock == "local" and "SET_TIME_SUM_LOCAL" or "SET_TIME_SUM_SERVER"]:format(
        ns.FormatHour(env.hour, env.min), name[env.period] or "?")
    end },
  { key = "display", title = L["SET_DISPLAY"], build = buildDisplay, icon = "Interface\\Icons\\INV_Misc_Spyglass_03",
    desc = L["SET_DISPLAY_DESC"],
    summary = function()
      local btn = { auto = L["SET_BTN_AUTO"], always = L["SET_BTN_ALWAYS"], never = L["SET_BTN_NEVER"] }
      return L[ns.cfg.moon ~= false and "SET_MOON_ON" or "SET_MOON_OFF"]:format(btn[ns.cfg.minimapButton or "auto"] or "")
    end },
  { key = "baseline", title = L["SET_BASELINE"], build = buildBaseline, icon = "Interface\\Icons\\Spell_Holy_HolyBolt",
    desc = L["SET_BASELINE_DESC"],
    summary = function()
      local b, parts = ns.db.baseline or {}, {}
      for _, ch in ipairs(C.list) do
        if b[ch.key] then parts[#parts + 1] = UI.ShortIcon(ch.key, 0.85, 0.75, 0.5) .. " " .. C.Format(ch.key, b[ch.key]) end
      end
      return table.concat(parts, "  ")
    end },
  { key = "advanced", title = L["SET_ADVANCED"], build = buildAdvanced, icon = "Interface\\Icons\\INV_Misc_Wrench_01",
    desc = L["SET_ADVANCED_DESC"],
    summary = function()
      return L["SET_ADVANCED_SUM"]:format(ns.cfg.debug and L["SL_ON"] or L["SL_OFF"])
    end },
  { key = "report", title = L["REP_BTN"], build = buildReport, noTile = true },
  { key = "chars", title = L["SET_CHARS"], build = buildCharacters, icon = "Interface\\Icons\\INV_Misc_Head_Human_01",
    portrait = true,   -- the character you play (race and gender), as on the unit frame (Dukul)
    desc = L["SET_CHARS_DESC"],
    summary = function()
      local n = 0
      for _ in pairs(ns.db.chars) do n = n + 1 end
      return n == 1 and L["SET_CHARS_ONE"] or L["SET_CHARS_MANY"]:format(n)
    end },
}

-- Open the window on a Settings page (key: general, time, display, baseline, chars, advanced; nil = the overview).
function ns.OpenSettingsPage(key)
  if not ns.OpenWindow then return end
  W.CloseOverlays(true)
  ns.OpenWindow("settings", true)
  local pg = W.PageOf("settings")
  if key and pg and pg.OpenSub then pg.OpenSub(key) end
end

-- Settings tab ------------------------------------------------------------------------------------
W.AddTab("settings", L["TAB_SETTINGS"], function(page)
  UI.Glow(page, nil, 0.8)
  local overview = CreateFrame("Frame", nil, page)
  overview:SetAllPoints()
  local open

  -- The overview (Dukul: less boring): a header with a quick on / off switch, then one rounded tile
  -- per page in two columns, each with a round icon, its name, what is in it and a live summary.
  -- The whole tile opens the page.
  local title = UI.Label(overview, L["TAB_SETTINGS"], "GameFontNormalHuge")
  title:SetPoint("TOPLEFT", overview, "TOPLEFT", 14, -14)
  -- The main on / off: the big switch with the moon's glow while on (Dukul)
  local quick = UI.Switch(overview, { label = "Duskfall", big = true, labelLeft = true,   --noloc
    tip = L["SET_ON_TIP"],
    get = function() return ns.cfg.enabled end,
    set = function(v) D.SetEnabled(v) W.UpdateStatus() end })
  UI.AlignToTitle(quick, title, -24)   -- the label on the title's line (Dukul, 1.4.0)
  -- Refresh, left of the big switch (Dukul): clears anything stuck and writes the settings for here
  local refresh = UI.Button(overview, L["SET_REFRESH"], 96, function()
    D.Refresh()
    W.UpdateStatus()
  end, 24)
  refresh:SetPoint("RIGHT", quick, "LEFT", -28, 0)
  UI.Tooltip(refresh, L["SET_REFRESH"], L["SET_REFRESH_TIP"])
  -- Language, left of Refresh (Dukul, 1.2.0; BNB's selector): the game's language first, then each
  -- language in its own name with its flag; the ones not shipped yet greyed. A pick asks, saves
  -- db.lang (as /dusk lang) and reloads. On a client of another script the whole game's font changes
  -- (Locales/enUS.lua), and the question says so. Away from English, "Game language" keeps its
  -- English name too, so a player who cannot read the language finds the way back.
  local FLAG = UI.ART .. "Flags\\flag-"
  local LANG_FLAG = { enUS = "en", zhCN = "cn", zhTW = "tw", deDE = "de", frFR = "fr", esES = "es", koKR = "ko",
                      jaJP = "ja", ukUA = "ua" }
  local function langText(code)
    local f = LANG_FLAG[code]
    return (f and ("|T" .. FLAG .. f .. ":14:20:0:0:32:32|t ") or "") .. ns.LANG_NAMES[code]   --noloc
  end
  local lang
  lang = UI.Dropdown(overview, 150, { tipTitle = L["SET_LANG"], tip = L["SET_LANG_TIP"],
    items = function()
      local client = L["SET_LANG_CLIENT"]
      if ns.locale ~= "enUS" then client = client .. " (Game language)" end   --noloc
      local out = { { "client", client } }
      for _, code in ipairs(ns.LANGS) do
        if ns.LANG_READY[code] then
          out[#out + 1] = { code, langText(code) }
        else
          out[#out + 1] = { code, "|cff888888" .. langText(code) .. "  " .. L["SET_LANG_SOON"] .. "|r", true }
        end
      end
      return out
    end,
    get = function() return ns.db.lang or "client" end,
    set = function(v)
      if v == (ns.db.lang or "client") then return end
      local code = v ~= "client" and v or nil
      local q = L["SET_LANG_Q"]:format(code and ns.LANG_NAMES[code] or L["SET_LANG_CLIENT"])
      if code and code ~= GetLocale() and ns.LANG_FONT[code] then q = q .. "\n\n" .. L["SET_LANG_FONT"] end
      UI.Confirm(q, function()
        ns.db.lang = code
        ReloadUI()
      end)
      lang:Refresh()
    end })
  lang:SetPoint("RIGHT", refresh, "LEFT", -10, 0)
  lang._dd:ClearAllPoints()
  lang._dd:SetPoint("RIGHT", refresh, "LEFT", -10, 0)
  -- Share my values (H, 1.4.0), left of the language menu: opens its page
  local share = UI.Button(overview, L["REP_BTN"], 140, function() open("report") end, 24)
  share:SetPoint("RIGHT", lang._dd, "LEFT", -10, 0)
  UI.Tooltip(share, L["REP_BTN"], L["REP_BTN_TIP"])
  local tiles = {}
  -- Layout (Dukul, 1.4.0): General | Time of day, Baseline | Display, Characters | Advanced, tall
  -- enough to fill the page. TILE_SPOT = key -> { column (0, 1 or "full"), row }.
  local TILE_GAP, TILE_H = 12, 128
  local tileW = math.floor((FULL_W - TILE_GAP) / 2)
  local TILE_SPOT = { general = { 0, 0 }, time = { 1, 0 }, baseline = { 0, 1 }, display = { 1, 1 }, chars = { 0, 2 },
    advanced = { 1, 2 } }
  local subs = {}
  for _, def in ipairs(SUBPAGES) do
    local sub = CreateFrame("Frame", nil, page)
    sub:SetAllPoints()
    sub:Hide()
    local back = UI.BackButton(sub, 24, { tip = L["BTN_BACK"], onClick = function() page.Back() end })
    back:SetPoint("TOPLEFT", sub, "TOPLEFT", 12, -12)
    local h = UI.Header(sub, def.title)
    h:SetFontObject("GameFontNormalLarge")
    UI.Slug(h)
    h:SetPoint("LEFT", back, "RIGHT", 8, 0)
    local rule = sub:CreateTexture(nil, "ARTWORK")
    rule:SetColorTexture(1, 0.82, 0, 0.25)
    rule:SetHeight(1)
    rule:SetPoint("TOPLEFT", sub, "TOPLEFT", 12, -40)
    rule:SetPoint("TOPRIGHT", sub, "TOPRIGHT", -12, -40)
    sub.def = def
    subs[def.key] = sub
    if not def.noTile then   -- a page reached from a button, not a tile (Share my values, 1.4.0)

      local n = #tiles
      local spot = TILE_SPOT[def.key] or { n % 2, math.floor(n / 2) }
      local tile = CreateFrame("Button", nil, overview)
      if spot[1] == "full" then
        tile:SetSize(FULL_W, TILE_H)
        tile:SetPoint("TOPLEFT", overview, "TOPLEFT", 12, -62 - spot[2] * (TILE_H + TILE_GAP))
      else
        tile:SetSize(tileW, TILE_H)
        tile:SetPoint("TOPLEFT", overview, "TOPLEFT", 12 + spot[1] * (tileW + TILE_GAP), -62 - spot[2] * (TILE_H + TILE_GAP))
      end
      UI.RoundBox(tile, { radius = 12, bottom = { 0, 0, 0, 0.45 }, top = { 0.2, 0.15, 0.09, 0.42 },
        border = { 1, 0.82, 0, 0.22 } })
      UI.HoverBox(tile, { radius = 10, inset = 3, color = { 1, 0.85, 0.4, 0.07 } })
      -- A round icon (cropped and masked)
      local icon = tile:CreateTexture(nil, "ARTWORK")
      icon:SetSize(46, 46)
      icon:SetPoint("LEFT", tile, "LEFT", 16, 0)
      if def.icon then icon:SetTexture(def.icon) icon:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
      local round
      if tile.CreateMaskTexture then
        local mask = tile:CreateMaskTexture()
        mask:SetAllPoints(icon)
        if pcall(mask.SetTexture, mask, "Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE") then
          icon:AddMaskTexture(mask)
          round = mask
        end
      end
      -- Fixed icons catch the cursor light too (not the ones that change: portrait, moon phase).
      -- The copy gets the same round mask, or its square corners light up (Dukul's screenshot).
      if def.icon and not def.iconFn and not def.portrait and ns.CursorLight then
        local lit = ns.CursorLight.Copy(icon, "art")
        if lit and round then lit:AddMaskTexture(round) end
      end
      -- BigNoteBox's "Simple Glass Orb" frame round the icon (Dukul): ui-glyphframe-2, file 237655
      -- (1024 x 1024), the frame at 946,0 63 x 63 with its round hole at 950.5,3.5 56 x 56. Not on
      -- Time of day: its icons have a border of their own.
      if not def.iconFn then
        local F = 46 * 63 / 56
        local orb = tile:CreateTexture(nil, "OVERLAY")
        orb:SetSize(F, F)
        orb:SetPoint("CENTER", icon, "CENTER", -F / 63, 0)
        orb:SetTexture(237655)
        orb:SetTexCoord(946 / 1024, 1009 / 1024, 0, 63 / 1024)
        if ns.CursorLight then ns.CursorLight.Copy(orb, "edge") end
      end
      local name = UI.Label(tile, def.title, "GameFontNormalLarge")
      name:SetPoint("TOPLEFT", icon, "TOPRIGHT", 16, 2)
      local desc = UI.Label(tile, def.desc)
      desc:SetPoint("TOPLEFT", name, "BOTTOMLEFT", 0, -4)
      desc:SetPoint("RIGHT", tile, "RIGHT", -30, 0)
      desc:SetTextColor(0.72, 0.72, 0.72)
      local sum = UI.Label(tile, "", "GameFontHighlightSmall")
      sum:SetPoint("TOPLEFT", desc, "BOTTOMLEFT", 0, -6)
      sum:SetPoint("RIGHT", tile, "RIGHT", -30, 0)
      sum:SetWordWrap(false)
      sum:SetTextColor(0.85, 0.75, 0.5)
      local arrow = UI.Label(tile, ">", "GameFontNormalLarge")
      arrow:SetPoint("RIGHT", tile, "RIGHT", -14, 0)
      arrow:SetTextColor(1, 0.82, 0, 0.6)
      tile:SetScript("OnClick", function() open(def.key) end)
      tile.Refresh = function()
        if def.iconFn then icon:SetTexture(def.iconFn()) icon:SetTexCoord(0, 1, 0, 1) end
        if def.portrait and SetPortraitTexture then
          SetPortraitTexture(icon, "player")
          icon:SetTexCoord(0, 1, 0, 1)
        end
        sum:SetText(def.summary and def.summary() or "")
      end
      tiles[#tiles + 1] = tile
    end
  end

  open = function(key)
    local sub = subs[key]
    if not sub.refresh then sub.refresh = sub.def.build(sub) end
    overview:Hide()
    for _, s in pairs(subs) do s:Hide() end
    sub:Show()
    if sub.refresh then sub.refresh() end
    page.openSub = key
  end
  page.OpenSub = function(key) if subs[key] then open(key) end end
  page.Back = function()
    if not page.openSub then return false end
    subs[page.openSub]:Hide()
    page.openSub = nil
    overview:Show()
    return true
  end
  -- Leaving the tab (or closing the window) goes back to the overview: coming back starts there (Dukul)
  page:SetScript("OnHide", function() page.Back() end)
  local function refreshTiles()
    quick:Refresh()
    for _, t in ipairs(tiles) do ns.Safe(t.Refresh, "settings tile") end
  end
  -- Winter (UI/Winter.lua): the snowflake switch in the bottom right corner, only in season
  if ns.Winter then
    local flake = ns.Winter.Switch(overview)
    flake:SetPoint("BOTTOMRIGHT", W.frame, "BOTTOMRIGHT", -10, 10)   -- 10 px from the window's corner (Dukul)
    flake:SetFrameLevel(W.frame:GetFrameLevel() + 21)   -- over the border and the status strip, under overlays (+40)
  end
  overview:SetScript("OnShow", refreshTiles)
  ns.Listen("ONOFF", function() if overview:IsVisible() then refreshTiles() end end)
  refreshTiles()
  ns.OpenSettingsPage = function(key)
    ns.OpenWindow("settings", true)
    open(key)
  end
end, "right")

-- About tab ---------------------------------------------------------------------------------------
-- One calm centred column (Dukul: "think Apple"): icon, name, version, one line on what it does, the
-- links, and the commands folded away behind a button.
W.AddTab("about", L["TAB_ABOUT"], function(page)
  UI.Glow(page, nil, 0.8)
  -- Winter (UI/Winter.lua): snow falling behind the content; the column goes above it
  local snow
  if ns.Winter then
    snow = CreateFrame("Frame", nil, page)
    snow:SetAllPoints()
    snow:EnableMouse(false)
  end
  local col = CreateFrame("Frame", nil, page)
  col:SetPoint("TOP", page, "TOP", 0, -18)
  col:SetSize(560, 440)
  if snow then
    col:SetFrameLevel(snow:GetFrameLevel() + 2)
    ns.Winter.AddFalling(snow)
  end

  -- The name block (Dukul, 2026-11-27): bigger, one line each: Duskfall / Version / by / Dukul
  local logo = col:CreateTexture(nil, "ARTWORK")
  logo:SetSize(128, 128)
  logo:SetPoint("TOP", col, "TOP", 0, 0)
  logo:SetTexture(UI.ART .. "icon")
  -- The minimap icon's glow behind the logo (Dukul, 1.3.2): the sun glare's turning rays, always on
  -- while About shows (its animation stops with the page)
  local logoGlow = UI.GlowRing(col, logo, 300, { breath = 1.0 })
  logoGlow.Set(true)

  local name = col:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge3")
  local path, _, flags = name:GetFont()
  if path then name:SetFont(path, 44, flags or "") end
  UI.Slug(name)
  name:SetPoint("TOP", logo, "BOTTOM", 0, -8)
  name:SetText("|cff3355ccD|cff506ac5u|cff6d7fbes|cff8a94b7k|cffa8a9aff|cffc5bea8a|cffe2d3a1l|cffffe89al|r")
  -- A shadow for 44 px (Dukul, 1.3.2: the font's 1 px one was meant for small text and the pale letters
  -- sat on the glow): its own hard shadow 2 px out, and a soft dark copy a little further under it
  name:SetShadowOffset(2, -2)
  name:SetShadowColor(0, 0, 0, 0.85)
  local soft = col:CreateFontString(nil, "ARTWORK", "GameFontNormalHuge3")
  soft:SetDrawLayer("ARTWORK", 7)   -- over the glow and the logo, under the name
  soft:SetFont(name:GetFont())
  soft:SetText("Duskfall")   --noloc
  soft:SetTextColor(0, 0, 0, 0.35)
  soft:SetShadowOffset(0, 0)
  soft:SetPoint("CENTER", name, "CENTER", 3, -4)
  local ver = UI.Label(col, L["VERSION_FMT"]:format(ns.VERSION), "GameFontHighlightLarge")
  ver:SetPoint("TOP", name, "BOTTOM", 0, -6)
  ver:SetTextColor(0.75, 0.75, 0.75)
  local by = UI.Label(col, L["AB_BY"], "GameFontHighlight")
  by:SetPoint("TOP", ver, "BOTTOM", 0, -6)
  by:SetTextColor(0.45, 0.45, 0.45)
  -- "Dukul" in Duskfall blue (UI.RING_BLUE, the blue of the frame and the icon's ring; Dukul)
  local who = UI.Label(col, "|cff5c80ffDukul|r", "GameFontNormalLarge")
  who:SetPoint("TOP", by, "BOTTOM", 0, -4)

  local desc = UI.Label(col, L["AB_DESC"], "GameFontHighlight")
  desc:SetPoint("TOP", who, "BOTTOM", 0, -18)
  desc:SetWidth(460)
  desc:SetJustifyH("CENTER")
  desc:SetSpacing(3)
  desc:SetTextColor(0.88, 0.86, 0.82)

  -- Link buttons (BigNoteBox's icon buttons); a site without a url is left out
  local SZ, GAP = 32, 10
  local shown = {}
  for _, l in ipairs(ns.LINKS) do if l.url then shown[#shown + 1] = l end end
  local rowW = #shown * SZ + (#shown - 1) * GAP
  for i, l in ipairs(shown) do
    local b = UI.IconButton(col, SZ, l.key, {
      tip = l.name, tipSub = l.sub or L["LINK_COPY"]:format(l.name),
      onClick = function(self) UI.Copy(l.name, l.url, self) end,
    })
    b:SetPoint("TOPLEFT", desc, "BOTTOM", -math.floor(rowW / 2) + (i - 1) * (SZ + GAP), -18)
  end

  -- Commands, Help and Patch Notes in one row (Dukul): Commands opens Help on its Commands topic
  local BW, BG = 130, 10
  local row = {
    { L["AB_COMMANDS"], L["AB_COMMANDS_TIP"], function() if ns.Help then ns.Help.Open("commands") end end },
    { L["BTN_HELP"], L["WIN_HELP_TIP"], function() if ns.Help then ns.Help.Open("start") end end },
    { L["AB_PATCH"], L["AB_PATCH_TIP"], function() if ns.PatchNotes then ns.PatchNotes.Open() end end },
  }
  local total = #row * BW + (#row - 1) * BG
  local midBtn   -- the middle button: the row is centred on it
  for i, r in ipairs(row) do
    local b = UI.Button(col, r[1], BW, r[3], 26)
    b:SetPoint("TOPLEFT", desc, "BOTTOM", -math.floor(total / 2) + (i - 1) * (BW + BG), -(18 + SZ + 18))
    UI.Tooltip(b, r[1], r[2])
    if i == math.ceil(#row / 2) then midBtn = b end
  end

  -- The bottom (Dukul, 2026-11-27): the status strip is hidden on this tab (W.UpdateStrip) and the
  -- solidarity line from all of Dukul's addons (as BigNoteBox's General tab) takes its place; a gold
  -- rule above it, and the fan project note centred between the buttons and the rule. The flags line
  -- is kept as written in every language (as in BigNoteBox). Own frame above the page's glow.
  local FLAG = UI.ART .. "Flags\\"
  local solFrame = CreateFrame("Frame", nil, page)
  solFrame:SetPoint("BOTTOMLEFT", W.frame, "BOTTOMLEFT", 16, 10)
  solFrame:SetPoint("BOTTOMRIGHT", W.frame, "BOTTOMRIGHT", -16, 10)
  solFrame:SetHeight(16)
  solFrame:SetFrameLevel(page:GetFrameLevel() + 20)
  local sol = UI.Label(solFrame, "LGBTQIA+ |T" .. FLAG .. "flag-pride:14:20|t Pride  \226\128\148"   --noloc
    .. "  Trans |T" .. FLAG .. "flag-trans:14:20|t Rights  \226\128\148"   --noloc
    .. "  Slava |T" .. FLAG .. "flag-ua:14:20|t Ukraini  \226\128\148"   --noloc
    .. "  Free |T" .. FLAG .. "flag-ps:14:20|t Palestine", "GameFontHighlightSmall")   --noloc
  sol:SetPoint("CENTER", solFrame, "CENTER", 0, 0)
  sol:SetJustifyH("CENTER")
  sol:SetTextColor(0.85, 0.85, 0.85)
  -- The rule: Duskfall blue at both ends, gold in the middle (Dukul), as two gradient halves
  local rule = CreateFrame("Frame", nil, solFrame)
  rule:SetHeight(1)
  rule:SetPoint("BOTTOMLEFT", solFrame, "TOPLEFT", 8, 10)
  rule:SetPoint("BOTTOMRIGHT", solFrame, "TOPRIGHT", -8, 10)
  local blue, gold = UI.RING_BLUE, UI.RING_GOLD
  local ruleL = rule:CreateTexture(nil, "ARTWORK")
  ruleL:SetPoint("TOPLEFT", rule, "TOPLEFT")
  ruleL:SetPoint("BOTTOMRIGHT", rule, "BOTTOM")
  UI.Gradient(ruleL, "HORIZONTAL", { blue[1], blue[2], blue[3], 0.7 }, { gold[1], gold[2], gold[3], 0.7 })
  local ruleR = rule:CreateTexture(nil, "ARTWORK")
  ruleR:SetPoint("TOPLEFT", rule, "TOP")
  ruleR:SetPoint("BOTTOMRIGHT", rule, "BOTTOMRIGHT")
  UI.Gradient(ruleR, "HORIZONTAL", { gold[1], gold[2], gold[3], 0.7 }, { blue[1], blue[2], blue[3], 0.7 })
  -- The note, centred in the gap between the buttons and the rule
  local gap = CreateFrame("Frame", nil, page)
  gap:SetPoint("TOP", midBtn, "BOTTOM", 0, 0)
  gap:SetPoint("BOTTOM", rule, "TOP", 0, 0)
  gap:SetWidth(700)
  gap:SetFrameLevel(page:GetFrameLevel() + 20)
  -- The note as far above the rule as the flags line is below it (Dukul, 1.4.0)
  local foot = UI.Label(gap, L["AB_FOOT"], "GameFontDisableSmall")
  foot:SetPoint("BOTTOM", rule, "TOP", 0, 12)
  -- Thanks (Dukul, 1.4.0): people who helped, names as they write them, in Duskfall blue; hover tells
  -- what each helped with. More names later: maybe a page of its own.
  local THANKS = { { "Siveon", "AB_THANKS_SIVEON" } }   --noloc
  local names = {}
  for _, t in ipairs(THANKS) do names[#names + 1] = t[1] end
  local thanksF = CreateFrame("Frame", nil, gap)
  local thanks = UI.Label(thanksF, L["AB_THANKS"]:format("|cff5c80ff" .. table.concat(names, ", ") .. "|r"), "GameFontHighlightSmall")
  thanks:SetPoint("CENTER", thanksF, "CENTER", 0, 0)
  thanks:SetTextColor(0.6, 0.6, 0.6)
  thanksF:SetSize(thanks:GetUnboundedStringWidth() + 8, 16)
  thanksF:SetPoint("BOTTOM", foot, "TOP", 0, 6)
  thanksF:EnableMouse(true)
  thanksF:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine(L["AB_THANKS_TITLE"], 1, 1, 1)
    for _, t in ipairs(THANKS) do GameTooltip:AddDoubleLine(t[1], L[t[2]], 0.36, 0.5, 1, 0.8, 0.8, 0.8) end
    GameTooltip:Show()
  end)
  thanksF:SetScript("OnLeave", function() GameTooltip:Hide() end)
end, "right")
