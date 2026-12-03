-- Duskfall UI/Help.lua: how Duskfall works, in short topics (Dukul, 2026-11-26). Opened by the help
-- button between Advanced and the close button; it lies over the tabs until closed (the button
-- again, Close, or ESC). Topics on the left, the text on the right. The text scrolls when a topic is
-- longer than the box (1.3.2, Dukul: Commands ran off the bottom; Help is the one place that may scroll):
-- a one-row WowScrollBoxList (the template the place lists use) with our scrollbar, hidden when it fits.
-- Public: ns.Help.Toggle(), ns.Help.Open(key), ns.Help.Shown(), ns.Help.Hide()
local ADDON, ns = ...
local UI, W = ns.UI, ns.Window
local L = ns.L
local H = {}
ns.Help = H

-- Links (Dukul, 2026-11-27, as BNB's help): Duskfall blue text that opens what it names (gold stays for
-- names that only stand out, Dukul). Targets:
-- settings:<page>, tab:<id>, calibrate, notes (the OnHyperlinkClick in build)
local function LINK(target, text) return "|cff5c80ff|Hdusk:" .. target .. "|h" .. text .. "|h|r" end
-- Pictures in the text (Dukul): our own art, inline
local ART = "Interface\\AddOns\\Duskfall\\Assets\\"
-- Dukul's white icons (Assets/Icons) in the colour they are most often seen in (1.4.1, Dukul): gold as
-- labels and in the editor, grey as on the status strip, blue for Recommended, light grey for the
-- conditions as in the Places rows. Not listed: gold. Day / Weather pictures keep their own colours.
local ICON_TINT = {
  here = { 0.75, 0.75, 0.75 }, style = { 0.75, 0.75, 0.75 },   --noloc
  recommended = { 0.36, 0.5, 1 },   --noloc   (UI.RING_BLUE)
}
for _, k in ipairs({ "inside-icon", "outside", "underwater", "resting", "in-combat", "mounted", "swimming",   --noloc
                     "ghost", "torch", "fishing", "camping" }) do   --noloc
  ICON_TINT[k] = { 0.85, 0.85, 0.85 }
end
local function PIC(file, size)
  size = size or 16
  local icon = file:match("^Icons\\(.+)$")
  if icon then
    local c = ICON_TINT[icon] or { 1, 0.82, 0 }
    return string.format("|T%s%s:%d:%d:0:0:64:64:0:64:0:64:%d:%d:%d|t", ART, file, size, size,
      math.floor(c[1] * 255), math.floor(c[2] * 255), math.floor(c[3] * 255))
  end
  return "|T" .. ART .. file .. ":" .. size .. "|t"
end
-- Topic keys for ns.Help.Open (the "?" icons next to features)
-- Order (1.3.2, Dukul): first steps, then everyday use, then extras, Commands last
-- (1.4.0: presets took the place of "starter", A head start)
local KEYS = { start = 1, presets = 2, modes = 3, wins = 4, time = 5, own = 6, feel = 7, compare = 8, hdr = 9,
               indicator = 10, sounds = 11, sharing = 12, others = 13, commands = 14 }
local PITCH, ROW_H = 32, 28   -- topic rows (14 topics fit the window: pages never scroll)

-- The topics in KEYS order, from Locales/enUS.lua: HELP_<KEY> (the title) and HELP_<KEY>_1, _2, ...
-- (the paragraphs). In the text, [[target|text]] is a link and {pic:file} a picture (Assets/file).
-- Link targets: settings:<page>, tab:<id>, calibrate, notes, help:<topic key>.
local function expand(s)
  s = s:gsub("%[%[([^|%]]+)|([^%]]+)%]%]", function(target, text) return LINK(target, text) end)
  return (s:gsub("{pic:([^}]+)}", function(file) return PIC(file) end))
end
local TOPICS = {}
do
  local order = {}
  for key, i in pairs(KEYS) do order[i] = key end
  for i, key in ipairs(order) do
    local K = "HELP_" .. key:upper()
    local paras = {}
    local n = 1
    while ns.HasL(K .. "_" .. n) do
      paras[#paras + 1] = expand(ns.OSL(K .. "_" .. n))   -- a Mac text where there is one (1.4.0)
      n = n + 1
    end
    TOPICS[i] = { L[K], paras, key = key }
  end
end

local frame, buttons, heading = nil, {}, nil
local textArea, textBox, measure, contentH = nil, nil, nil, 0
-- A picture on the first line ({pic:...}, 16 px) is taller than the text and reached above the row,
-- where the scroll box cut it off (Dukul, 1.3.3: the Compare icon): the text starts this much lower
local TOP_PAD = 4
local current = 1
local demos = {}   -- topic key -> live sample frame (above the text)

-- The Day/Night indicator topic's live sample (Dukul, 1.3.0): the game's own indicator art as it is
-- now (sun by day, moon by night; from the client, not copied), Duskfall's badge on its rim at the
-- hour, as on the minimap, and the glow ring breathing behind it.
local SAMPLE = 1.7
local function indicatorDemo(parent)
  local d = CreateFrame("Frame", nil, parent)
  d:SetSize(120, 76)
  local disc = d:CreateTexture(nil, "ARTWORK")
  local ring = d:CreateTexture(nil, "ARTWORK", nil, 1)
  local badge = d:CreateTexture(nil, "OVERLAY")
  badge:SetTexture(ART .. "icon")
  badge:SetSize(15 * SAMPLE, 15 * SAMPLE)
  local glow = UI.GlowRing(d, badge, 36 * SAMPLE)
  function d.Refresh()
    local art = ns.Moon and ns.Moon.Art and ns.Moon.Art() or {}
    local env = ns.Situations.Snapshot()
    local atlas = art.disc
    if not atlas then
      atlas = (env.period == "night") and "UI-HUD-Minimap-NightCycle" or "UI-HUD-Minimap-DayCycle"   --noloc
    end
    local dw = (art.discW and art.discW > 4 and art.discW or 30) * SAMPLE
    disc:SetSize(dw, dw)
    disc:ClearAllPoints()
    disc:SetPoint("CENTER", d, "LEFT", 14 + dw / 2, 0)
    if not pcall(disc.SetAtlas, disc, atlas) then disc:SetTexture(nil) end
    local rw = (art.ringW and art.ringW > 4 and art.ringW or dw / SAMPLE + 6) * SAMPLE
    ring:SetSize(rw, rw)
    ring:ClearAllPoints()
    ring:SetPoint("CENTER", disc, "CENTER")
    if not pcall(ring.SetAtlas, ring, art.ring or "UI-HUD-Minimap-Frame-Cycle") then ring:SetTexture(nil) end   --noloc
    local a = ((env.hour % 12) + env.min / 60) / 12 * 2 * math.pi
    local r = dw / 2 + SAMPLE
    badge:ClearAllPoints()
    badge:SetPoint("CENTER", disc, "CENTER", r * math.sin(a), r * math.cos(a))
  end
  d:SetScript("OnShow", function() ns.Safe(d.Refresh, "help sample") glow.Set(true) end)
  d:SetScript("OnHide", function() glow.Set(false) end)
  d:Hide()
  return d
end
-- The Time of day and weather topic's live sample (1.3.2, Dukul): the simple Time and Weather rows,
-- Any picked (gold), the now dots on what is true where you stand; it follows changes while shown.
-- 1.3.3: Night shows a sample "has a setting" dot (blue, or a blue ring when it is night).
-- Clicks change nothing (the pick stays Any).
local DOT_W = 176
local function dotsDemo(parent)
  local d = CreateFrame("Frame", nil, parent)
  d:SetSize(DOT_W * 2 + 12, 60)
  local function env() return ns.Detect.state.env or ns.Situations.Snapshot() end
  local PERIODS, WEATHERS = { "dawn", "day", "dusk", "night" }, { "rain", "snow", "sand", "clear" }
  local timeRow = UI.Segmented(d, DOT_W, {
    items = function()
      local out = { { "any", L["SP_ANY_T"] } }
      for _, p in ipairs(PERIODS) do out[#out + 1] = { p, L["PERIOD_" .. p:upper()], ART .. "Day\\ui-" .. p .. "-small", nil, true } end
      return out
    end,
    get = function() return "any" end, set = function() end,
    now = function() return env().period end,
    saved = function(v) return v == "night" end })   -- 1.3.3: a sample "has a setting" dot
  timeRow:SetPoint("TOPLEFT", d, "TOPLEFT", 0, -12)
  local wxRow = UI.Segmented(d, DOT_W, {
    items = function()
      local out = { { "any", L["SP_ANY_W"] } }
      for _, w in ipairs(WEATHERS) do out[#out + 1] = { w, L["WX_" .. w:upper()], ART .. "Weather\\ui-" .. w, nil, true } end
      return out
    end,
    get = function() return "any" end, set = function() end,
    now = function() return env().weather or "clear" end })
  wxRow:SetPoint("LEFT", timeRow, "RIGHT", 12, 0)
  local cap = UI.Label(d, L["HELP_DOTS_CAPTION"]:format(L["SP_ANY_T"]), "GameFontHighlightSmall")
  cap:SetPoint("TOPLEFT", timeRow, "BOTTOMLEFT", 0, -6)
  cap:SetWidth(DOT_W * 2 + 12)
  cap:SetWordWrap(true)
  cap:SetTextColor(0.75, 0.75, 0.75)
  local cap2 = UI.Label(d, L["HELP_DOTS_SET"]:format(L["PERIOD_NIGHT"]), "GameFontHighlightSmall")
  cap2:SetPoint("TOPLEFT", cap, "BOTTOMLEFT", 0, -4)
  cap2:SetWidth(DOT_W * 2 + 12)
  cap2:SetWordWrap(true)
  cap2:SetTextColor(0.75, 0.75, 0.75)
  local function layout()
    d:SetHeight(12 + 24 + 6 + math.ceil(cap:GetStringHeight()) + 4 + math.ceil(cap2:GetStringHeight()))
  end
  function d.Refresh()
    timeRow:Refresh()
    wxRow:Refresh()
    layout()
  end
  d:SetScript("OnShow", function() ns.Safe(d.Refresh, "help dots") end)
  ns.Listen("EVALUATED", function() if d:IsVisible() then ns.Safe(d.Refresh, "help dots") end end)
  d.Refresh()
  d:Hide()
  return d
end
local DEMO = { indicator = indicatorDemo, time = dotsDemo }

local TEXT_W_FALLBACK = 640

local function show(i)
  current = i
  heading:SetText(TOPICS[i][1])
  local text = table.concat(TOPICS[i][2], "\n\n")
  -- A live sample above the text, for the topics that have one
  local key = TOPICS[i].key
  for k, d in pairs(demos) do d:SetShown(k == key) end
  -- On the indicator page, the welcome's arrow points at the real one too (Dukul, 1.3.0)
  if ns.Welcome and ns.Welcome.Point then ns.Safe(ns.Welcome.Point, "help arrow", key == "indicator") end
  -- The row is as tall as the sample plus the text at the box's width; a new topic starts at the top
  local w = textArea:GetWidth()
  if not w or w < 50 then w = TEXT_W_FALLBACK end
  measure:SetWidth(w)
  measure:SetText(text)
  local demoH = demos[key] and (demos[key]:GetHeight() + 8) or 0
  contentH = math.ceil(demoH + measure:GetStringHeight() + 8 + TOP_PAD)
  textBox:SetDataProvider(CreateDataProvider({ { text = text, key = key, w = w } }))
  for n, b in ipairs(buttons) do
    b.pick:SetShown(n == i)
    -- Dark on the gold, without the drop shadow (it smeared the letters, Dukul)
    if n == i then
      b.text:SetTextColor(0.14, 0.08, 0)
      b.text:SetShadowOffset(0, 0)
    else
      b.text:SetTextColor(1, 0.82, 0)
      b.text:SetShadowOffset(1, -1)
    end
  end
end

local function build()
  -- An overlay over the pages (W.NewOverlay: wood, title, Close, fades, hides the page and strip)
  local f = W.NewOverlay(L["HELP_TITLE"])
  -- Patch Notes next to Close (Dukul)
  local notes = UI.Button(f, L["AB_PATCH"], 120, function() if ns.PatchNotes then ns.PatchNotes.Open() end end)
  notes:SetPoint("RIGHT", f.closeBtn, "LEFT", -8, 0)

  -- Topics
  local list = CreateFrame("Frame", nil, f)
  list:SetPoint("TOPLEFT", f, "TOPLEFT", 20, -56)
  list:SetSize(200, #TOPICS * PITCH + 10)
  UI.RoundBox(list, { radius = 10, bottom = { 0, 0, 0, 0.45 }, top = { 0.14, 0.11, 0.07, 0.4 },
    border = { 1, 0.82, 0, 0.25 } })
  for i, t in ipairs(TOPICS) do
    local b = CreateFrame("Button", nil, list)
    b:SetSize(184, ROW_H)
    b:SetPoint("TOPLEFT", list, "TOPLEFT", 8, -6 - (i - 1) * PITCH)
    local inner = CreateFrame("Frame", nil, b)
    inner:SetAllPoints()
    b.pick = UI.RoundBox(inner, { radius = 8, bottom = { 0.5, 0.33, 0.05, 0.95 }, top = { 0.93, 0.72, 0.24, 0.95 } })
    UI.HoverBox(b, { radius = 8 })
    local top = CreateFrame("Frame", nil, b)
    top:SetAllPoints()
    top:SetFrameLevel(inner:GetFrameLevel() + 2)
    b.text = UI.Label(top, t[1], "GameFontNormal")
    b.text:SetPoint("LEFT", b, "LEFT", 12, 0)
    b.text:SetPoint("RIGHT", b, "RIGHT", -8, 0)
    b.text:SetWordWrap(false)
    -- A long translated topic gets a smaller font, then two lines
    local _, base = b.text:GetFont()
    if UI.FitText(b.text, 164, base) then
      b.text:SetWordWrap(true)
      if b.text.SetMaxLines then b.text:SetMaxLines(2) end
    end
    b:SetScript("OnClick", function() show(i) end)
    buttons[i] = b
  end

  -- Text
  local page = CreateFrame("Frame", nil, f)
  page:SetPoint("TOPLEFT", list, "TOPRIGHT", 20, 0)
  page:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -20, 20)
  UI.RoundBox(page, { radius = 12, bottom = { 0, 0, 0, 0.4 }, top = { 0.16, 0.12, 0.08, 0.35 },
    border = { 1, 0.82, 0, 0.2 } })
  heading = UI.Label(page, "", "GameFontNormalLarge")
  heading:SetPoint("TOPLEFT", page, "TOPLEFT", 20, -18)
  -- Blue links open what they name (LINK above)
  local function onLink(_, link)
    local target = type(link) == "string" and link:match("^dusk:(.+)$")
    if not target then return end
    local setting = target:match("^settings:(.+)$")
    local tab = target:match("^tab:(.+)$")
    if setting then
      if ns.OpenSettingsPage then ns.OpenSettingsPage(setting) end
    elseif tab then
      W.CloseOverlays(true)
      ns.OpenWindow(tab, true)
    elseif target == "calibrate" then
      if ns.OpenSettingsPage then ns.OpenSettingsPage("baseline") end
      if ns.Calibrate then ns.Calibrate.Open() end
    elseif target:match("^help:") then
      local i = KEYS[target:match("^help:(.+)$")]
      if i then show(i) end
    elseif target == "notes" then
      W.CloseOverlays(true)
      if ns.PatchNotes then ns.PatchNotes.Open() end
    end
  end
  local function onLinkEnter(self, _, text)
    local name = tostring(text or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    GameTooltip:SetOwner(self, "ANCHOR_CURSOR")
    GameTooltip:AddLine(L["HELP_OPEN"]:format(name), 1, 1, 1)
    GameTooltip:Show()
  end
  local function onLinkLeave() GameTooltip:Hide() end

  -- The text box: under the heading to the bottom of the card, the scrollbar inside its right edge
  textArea = CreateFrame("Frame", nil, page)
  textArea:SetPoint("TOPLEFT", heading, "BOTTOMLEFT", 0, -14)
  textArea:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", -30, 12)
  textBox = CreateFrame("Frame", nil, textArea, "WowScrollBoxList")
  textBox:SetAllPoints()
  local bar = CreateFrame("EventFrame", nil, page, "MinimalScrollBar")
  bar:SetPoint("TOPLEFT", textArea, "TOPRIGHT", 10, 0)
  bar:SetPoint("BOTTOMLEFT", textArea, "BOTTOMRIGHT", 10, 0)
  -- Measures the text at the box's width (hidden), so the row knows its height
  measure = page:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  measure:SetSpacing(4)
  measure:SetJustifyH("LEFT")
  measure:SetWordWrap(true)
  measure:SetPoint("TOPLEFT", textArea, "TOPLEFT")
  measure:SetAlpha(0)   -- shown but clear: a hidden string may not report its height
  for key, make in pairs(DEMO) do demos[key] = make(page) end

  local view = CreateScrollBoxListLinearView()
  view:SetElementExtentCalculator(function() return math.max(1, contentH) end)
  view:SetElementInitializer("Frame", function(row, e)
    if not row.body then
      if row.SetHyperlinksEnabled then row:SetHyperlinksEnabled(true) end
      row:SetScript("OnHyperlinkClick", onLink)
      row:SetScript("OnHyperlinkEnter", onLinkEnter)
      row:SetScript("OnHyperlinkLeave", onLinkLeave)
      row.body = UI.Label(row, "", "GameFontHighlight")
      row.body:SetJustifyV("TOP")
      row.body:SetJustifyH("LEFT")
      row.body:SetSpacing(4)
      row.body:SetTextColor(0.9, 0.88, 0.84)
    end
    local d = demos[e.key]
    if d then
      d:SetParent(row)
      d:ClearAllPoints()
      d:SetPoint("TOPLEFT", row, "TOPLEFT", 0, 0)
      d:Show()
    end
    row.body:ClearAllPoints()
    if d then row.body:SetPoint("TOPLEFT", d, "BOTTOMLEFT", 0, -8)
    else row.body:SetPoint("TOPLEFT", row, "TOPLEFT", 0, -TOP_PAD) end
    row.body:SetWidth(e.w)
    row.body:SetText(e.text)
  end)
  ScrollUtil.InitScrollBoxListWithScrollBar(textBox, bar, view)
  UI.AutoHideScroll(textBox, bar)
  -- The width is known once the window is laid out: measure again then
  textArea:SetScript("OnSizeChanged", function() if frame and frame:IsShown() then show(current) end end)

  frame = f
  f:HookScript("OnHide", function()
    if ns.Welcome and ns.Welcome.Point then ns.Safe(ns.Welcome.Point, "help arrow", false) end
  end)
  f:HookScript("OnShow", function() show(current) end)
  show(current)
end

function H.Shown() return frame ~= nil and frame:IsOpen() end
function H.Open(key)
  if not W.frame then return end
  if not frame then build() end
  frame:Show()
  show(KEYS[key] or current)
end
function H.Hide() if frame then frame:FadeHide() end end
function H.Toggle()
  if not W.frame then return end
  if not frame then build() end
  if frame:IsOpen() then frame:FadeHide() else frame:Show() end
end
