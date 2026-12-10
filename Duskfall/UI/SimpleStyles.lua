-- Duskfall UI/SimpleStyles.lua: the Styles tab in simple mode, the default (Dukul, 2026-11-26). One
-- question: how should changes feel? Three cards (Instant, Smooth, Like your eyes), each with a
-- small drawing of what the light does over time; one Speed slider that scales every duration;
-- Try it; Share and Import. It changes the Style this character uses. The Style list, scopes and
-- the separate timings are Advanced mode (UI/Styles.lua).
-- Speed: factor = 2 ^ (speed * 1.3), speed -1 .. 1 (0.4x .. 2.5x). Fade 1.5 s, Adapt 4.0 s darker and
-- 1.0 s brighter at 1x (the defaults); all three are set together, so switching mode keeps the pace.
-- The Style dropdown (Dukul): every Style, and New / Duplicate / Rename / Delete, without Advanced mode.
-- Picking a Style uses it: for every character while all Styles are Global or unused, else for
-- this character only (ns.StyleClaim takes it out of the others, as the Advanced scope does).
-- Public: ns.SimpleStyles.Create(parent) -> frame
local ADDON, ns = ...
local L = ns.L
local UI, R = ns.UI, ns.Resolver
local SS = {}
ns.SimpleStyles = SS

local GREY = "|cff9d9d9d"
local CARD_H, CARD_GAP = 246, 14   -- the cards fill the page down to the Speed box (Dukul)
-- Columns of 5 + 2 (bar + gap). Laid out in real screen pixels when shown (1.4.0, Dukul: whole UI
-- units are only whole pixels at 100 % UI scale, so bars and gaps came out uneven again)
local COL_W, BAR_W, COLS = 7, 5, 30
local GRAPH_W, GRAPH_H = COL_W * COLS - (COL_W - BAR_W), 92
local SPEED_H = 112   -- Speed, then Clarity (1.3.0)
local BASE = { fade = 1.5, dark = 4.0, light = 1.0 }
local K = 1.3

local CARDS = {
  { mode = "instant", name = L["SS_INSTANT"], desc = L["SS_INSTANT_DESC"] },
  { mode = "fade", name = L["SS_SMOOTH"], desc = L["SS_SMOOTH_DESC"] },
  { mode = "adapt", name = L["SS_EYES"], desc = L["SS_EYES_DESC"] },
}

-- Light over time for a step from bright to dark at t = 0.3 (0 .. 1).
local function ease(u) u = math.max(0, math.min(1, u)) return u * u * (3 - 2 * u) end
local CURVES = {
  instant = function(t) if t < 0.3 then return 1 end return 0.3 end,
  fade = function(t) if t < 0.3 then return 1 end return 1 - 0.7 * ease((t - 0.3) / 0.45) end,
  adapt = function(t)
    if t < 0.3 then return 1 end
    local u = (t - 0.3) / 0.7
    if u < 0.3 then return 1 - 0.9 * ease(u / 0.3) end
    return 0.1 + 0.2 * ease((u - 0.3) / 0.7)
  end,
}

local function log2(x) return math.log(x) / math.log(2) end
local function round1(x) return math.floor(x * 10 + 0.5) / 10 end

-- Does any Style name characters (a per-character setup)?
local function perCharacter()
  for _, st in ipairs(ns.db.styles) do
    if type(st.scope) == "table" and not st.scope.global and type(st.scope.chars) == "table" and next(st.scope.chars) then
      return true
    end
  end
  return false
end

local function changed()
  ns.Detect.ClearHolds()
  ns.Detect.state.target = nil
  ns.Detect.Evaluate("style")
end

local function use(st)
  local me = ns.charKey
  if perCharacter() and me then
    if UI.ScopeIsGlobal(st.scope, true) then
      -- A Global Style: this character leaves the Style naming it, so the Global one applies
      for _, o in ipairs(ns.db.styles) do
        if o ~= st and type(o.scope) == "table" and type(o.scope.chars) == "table" then o.scope.chars[me] = nil end
      end
    else
      local chars = (type(st.scope) == "table" and type(st.scope.chars) == "table") and st.scope.chars or {}
      chars[me] = true
      st.scope = { chars = chars }
      ns.StyleClaim(st)
    end
  else
    st.scope = { global = true }
    ns.StyleClaim(st)
  end
  changed()
end

-- Picking a Style, the one way (the import and the starter Style use it too: with per-character
-- Styles a Global one never won over this character's own, so the new Style did not show, Dukul)
ns.UseStyle = use

StaticPopupDialogs["DUSKFALL_RENAME_STYLE"] = {
  text = L["SS_RENAME"],
  button1 = OKAY,
  button2 = CANCEL,
  hasEditBox = true,
  OnShow = function(self, data)
    local eb = self.editBox or self.EditBox
    if eb and data then
      eb:SetText(data.st.name or "")
      eb:HighlightText()
      eb:SetFocus()
    end
  end,
  OnAccept = function(self, data)
    local eb = self.editBox or self.EditBox
    local t = eb and (eb:GetText() or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if data and t and t ~= "" then
      data.st.name = t
      if data.done then data.done() end
    end
  end,
  EditBoxOnEnterPressed = function(self)
    local parent = self:GetParent()
    local accept = StaticPopupDialogs["DUSKFALL_RENAME_STYLE"].OnAccept
    accept(parent, parent.data)
    parent:Hide()
  end,
  EditBoxOnEscapePressed = function(self) self:GetParent():Hide() end,
  timeout = 0,
  whileDead = true,
  hideOnEscape = true,
  noCancelOnEscape = true,
  preferredIndex = 3,
}

function SS.Create(parent)
  local f = CreateFrame("Frame", nil, parent)
  f:SetAllPoints()
  f:Hide()
  local refresh

  local function style() return R.ActiveStyle() end
  local function tr() return ns.StyleTransition(style()) end

  local title = UI.Label(f, L["SS_TITLE"], "GameFontNormalHuge")
  title:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -14)
  local titleHelp = UI.HelpIcon(f, "feel", L["SS_TITLE_HELP"], L["SS_TITLE_HELP_TIP"])
  titleHelp:SetPoint("LEFT", title, "RIGHT", 8, 0)
  local sub = UI.Label(f, L["SS_SUB"], "GameFontHighlight")
  sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -8)
  sub:SetTextColor(0.7, 0.7, 0.7)

  -- The Style dropdown, top right
  local ddLabel = UI.Label(f, L["STYLE_DEFAULT"], "GameFontNormal")
  local dd = CreateFrame("DropdownButton", nil, f, "WowStyle1DropdownTemplate")
  dd:SetWidth(220)
  dd:SetPoint("TOPRIGHT", f, "TOPRIGHT", -14, -18)
  ddLabel:SetPoint("RIGHT", dd, "LEFT", -8, 0)
  UI.Tooltip(dd, L["STYLE_DEFAULT"], L["SS_STYLE_TIP"])
  local function ddText() pcall(dd.OverrideText, dd, style().name or "?") end
  local function deleteStyle(st)
    if #ns.db.styles <= 1 then return end
    local n = #(st.looks or {})
    local ask = n == 1 and L["SS_DELETE_ONE"]:format(st.name or "?") or L["SS_DELETE_MANY"]:format(st.name or "?", n)
    UI.Confirm(ask, function()
      local wasGlobal = UI.ScopeIsGlobal(st.scope, true)
      for i, o in ipairs(ns.db.styles) do
        if o == st then table.remove(ns.db.styles, i) break end
      end
      -- A Global Style gone: the first one left takes over, so nobody is without one
      if wasGlobal then
        local any = false
        for _, o in ipairs(ns.db.styles) do if UI.ScopeIsGlobal(o.scope, true) then any = true end end
        if not any then ns.db.styles[1].scope = { global = true } end
      end
      changed()
      refresh()
    end)
  end
  -- A round X on a Style's line in the list, shown while the mouse is on that line (Dukul): deletes it
  -- without picking it first. Menu lines are pooled and reused, so every line sets (or clears) its
  -- Style, and the X and its hover hooks are made once per line frame.
  local function rowX(button, st)
    if not button.duskX then
      local x = UI.ClearX(button, 14, nil, L["SS_DELETE_STYLE"])
      x:SetPoint("RIGHT", button, "RIGHT", -4, 0)
      x:SetFrameLevel(button:GetFrameLevel() + 5)
      x:Hide()
      x:SetScript("OnClick", function()
        local target = button.duskStyle
        if not target then return end
        if dd.CloseMenu then pcall(dd.CloseMenu, dd) end
        deleteStyle(target)
      end)
      -- A watcher on the line: the X shows while the mouse is on the line or on the X itself
      local watch = CreateFrame("Frame", nil, button)
      watch:SetScript("OnUpdate", function()
        local on = button.duskStyle ~= nil and #ns.db.styles > 1 and (button:IsMouseOver() or x:IsMouseOver())
        if on ~= x:IsShown() then x:SetShown(on) end
      end)
      button.duskX = x
    end
    button.duskStyle = st
    button.duskX:Hide()
  end
  local function noX(desc)
    if desc and desc.AddInitializer then
      desc:AddInitializer(function(button) if button.duskX then button.duskStyle = nil button.duskX:Hide() end end)
    end
    return desc
  end
  dd:SetupMenu(function(_, root)
    for _, st in ipairs(ns.db.styles) do
      local line = root:CreateRadio(st.name or "?", function() return R.ActiveStyle() == st end, function()
        use(st)
        refresh()
      end)
      if line.AddInitializer then line:AddInitializer(function(button) rowX(button, st) end) end
    end
    root:CreateDivider()
    local nb = root:CreateButton(L["SS_NEW_STYLE"], function()
      local st = ns.NewStyle(L["SL_STYLE_NEW_NAME"]:format(#ns.db.styles + 1))
      st.scope = { chars = {} }
      table.insert(ns.db.styles, st)
      use(st)
      refresh()
    end)
    local db = root:CreateButton(L["SS_DUP_STYLE"], function()
      local c = ns.StyleCopy(style())
      table.insert(ns.db.styles, c)
      use(c)
      refresh()
    end)
    local rb = root:CreateButton(L["SS_RENAME_MENU"], function()
      StaticPopup_Show("DUSKFALL_RENAME_STYLE", nil, nil, { st = style(), done = function() refresh() end })
    end)
    local del = root:CreateButton(L["SS_DELETE_STYLE"], function() deleteStyle(style()) end)
    noX(nb) noX(db) noX(rb) noX(del)
    if #ns.db.styles <= 1 and del and del.SetEnabled then pcall(del.SetEnabled, del, false) end
  end)

  -- Cards ----------------------------------------------------------------------------------------
  local cards = {}
  local cardW = math.floor((728 - 2 * CARD_GAP) / 3)
  for i, def in ipairs(CARDS) do
    local c = CreateFrame("Button", nil, f)
    c:SetSize(cardW, CARD_H)
    c:SetPoint("TOPLEFT", f, "TOPLEFT", 12 + (i - 1) * (cardW + CARD_GAP), -78)
    c.normal = UI.RoundBox(c, { radius = 12, bottom = { 0, 0, 0, 0.5 }, top = { 0.16, 0.12, 0.08, 0.45 },
      border = { 1, 0.82, 0, 0.25 } })
    local on = CreateFrame("Frame", nil, c)
    on:SetAllPoints()
    c.picked = UI.RoundBox(on, { radius = 12, sub = 3, bottom = { 0.3, 0.2, 0.04, 0.55 }, top = { 0.62, 0.46, 0.12, 0.55 },
      border = { 1, 0.85, 0.3, 0.9 } })
    UI.HoverBox(c, { radius = 10, inset = 3, color = { 1, 1, 1, 0.05 } })

    -- The drawing: light over time
    local graph = CreateFrame("Frame", nil, on)
    graph:SetSize(GRAPH_W, GRAPH_H)
    graph:SetPoint("TOPLEFT", c, "TOPLEFT", math.floor((cardW - GRAPH_W) / 2), -26)
    local floor = graph:CreateTexture(nil, "ARTWORK")
    floor:SetColorTexture(1, 0.82, 0, 0.25)
    floor:SetPoint("BOTTOMLEFT", graph, "BOTTOMLEFT", 0, -2)
    floor:SetPoint("BOTTOMRIGHT", graph, "BOTTOMRIGHT", 0, -2)
    floor:SetHeight(1)
    local curve = CURVES[def.mode]
    local bars = {}
    for n = 0, COLS - 1 do
      local v = curve((n + 0.5) / COLS)
      local bar = graph:CreateTexture(nil, "ARTWORK", nil, 1)
      if bar.SetSnapToPixelGrid then bar:SetSnapToPixelGrid(false) bar:SetTexelSnappingBias(0) end
      UI.Gradient(bar, "VERTICAL", { 0.35 * v + 0.1, 0.25 * v + 0.08, 0.1 * v + 0.06, 0.95 },
        { 0.55 + 0.45 * v, 0.42 + 0.45 * v, 0.2 + 0.4 * v, 0.95 })
      bars[n + 1] = { tex = bar, v = v }
    end
    -- Whole screen pixels for every bar and gap: one UI unit is u pixels at this scale; the bar and the
    -- gap get the nearest whole pixel counts (at least 1), each bar starts on a whole pixel from the left
    local function layoutBars()
      local u = 1
      if PixelUtil and PixelUtil.GetPixelToUIUnitFactor then
        u = PixelUtil.GetPixelToUIUnitFactor() / math.max(0.01, graph:GetEffectiveScale())   -- UI units per pixel
      end
      local barPx = math.max(1, math.floor(BAR_W / u + 0.5))
      local gapPx = math.max(1, math.floor((COL_W - BAR_W) / u + 0.5))
      for j, b in ipairs(bars) do
        b.tex:ClearAllPoints()
        b.tex:SetSize(barPx * u, math.floor((3 + b.v * (GRAPH_H - 3)) / u + 0.5) * u)
        b.tex:SetPoint("BOTTOMLEFT", graph, "BOTTOMLEFT", (j - 1) * (barPx + gapPx) * u, 0)
      end
    end
    graph:SetScript("OnShow", layoutBars)
    layoutBars()

    local name = UI.Label(on, def.name, "GameFontNormalLarge")
    name:SetPoint("TOP", graph, "BOTTOM", 0, -22)
    local desc = UI.Label(on, def.desc, "GameFontHighlight")
    desc:SetPoint("TOP", name, "BOTTOM", 0, -10)
    desc:SetWidth(cardW - 28)
    desc:SetJustifyH("CENTER")
    desc:SetSpacing(2)
    desc:SetTextColor(0.8, 0.8, 0.8)

    c:SetScript("OnClick", function()
      tr().mode = def.mode
      refresh()
    end)
    c.def = def
    cards[i] = c
  end

  -- Speed --------------------------------------------------------------------------------------
  local function speedOf()
    local t = tr()
    local x
    if t.mode == "fade" then x = (tonumber(t.fade.duration) or BASE.fade) / BASE.fade
    else x = (tonumber(t.adapt.toDark.duration) or BASE.dark) / BASE.dark end
    if x <= 0 then return -1 end
    return math.max(-1, math.min(1, log2(x) / K))
  end
  local function summary(sp)
    local t = tr()
    local x = 2 ^ (sp * K)
    if t.mode == "fade" then return L["SECS_FMT"]:format(round1(BASE.fade * x)) end
    return L["SECS_PAIR"]:format(round1(BASE.dark * x), round1(BASE.light * x))
  end
  -- Speed and Try it in a rounded box at the bottom, above Share / Import (Dukul)
  local speedBox = CreateFrame("Frame", nil, f)
  speedBox:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 12, 42)
  speedBox:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -12, 42)
  speedBox:SetHeight(SPEED_H)
  UI.RoundBox(speedBox, { radius = 10, bottom = { 0, 0, 0, 0.5 }, top = { 0.22, 0.17, 0.1, 0.4 },
    border = { 1, 0.82, 0, 0.12 } })   -- soft: strong gold is for controls (Dukul)
  local speed = UI.LightSlider(speedBox, 550, { label = L["SS_SPEED"], icon = "speed", labelW = 40, min = -1, max = 1, step = 0.1,
    from = { 1, 0.84, 0.45 }, to = { 0.2, 0.24, 0.5 },
    tip = L["SS_SPEED_TIP"],
    fmt = function(v) return summary(v) end,
    zero = function() return GREY .. summary(0) .. "|r" end,
    get = function() return speedOf() end,
    set = function(v)
      local x = 2 ^ (v * K)
      local t = tr()
      t.fade.duration = round1(BASE.fade * x)
      t.adapt.toDark.duration = round1(BASE.dark * x)
      t.adapt.toLight.duration = round1(BASE.light * x)
    end })
  -- The note hangs below the slider (Dukul)
  -- Both sliders as long as the box (1.4.0, Dukul): Try it sits between them at the right
  speed:SetPoint("TOPLEFT", speedBox, "TOPLEFT", 14, -8)
  speed:SetPoint("TOPRIGHT", speedBox, "TOPRIGHT", -8, -8)
  local speedNote = UI.Label(speedBox, "")
  speedNote:SetPoint("TOPLEFT", speed, "BOTTOMLEFT", 46, -2)
  speedNote:SetTextColor(0.6, 0.6, 0.6)

  local tryBtn
  tryBtn = UI.Button(speedBox, L["TRY_IT"], 120, function()
    local total = ns.TryStyle(style())
    if not total then return end
    tryBtn:SetEnabled(false)
    C_Timer.After(total, function() tryBtn:SetEnabled(true) end)
  end, 26)
  tryBtn:SetKind("main")
  tryBtn:SetPoint("RIGHT", speedBox, "RIGHT", -16, 0)
  UI.Tooltip(tryBtn, L["TRY_IT"], L["SS_TRY_TIP"])

  -- Clarity (1.3.0): Contrast rises with the light, under the speed
  local clarity = UI.LightSlider(speedBox, 550, { label = L["CLARITY"], icon = "clarity", labelW = 40, min = 0, max = 1, step = 0.05, mid = 0.5,
    from = { 0.45, 0.45, 0.48 }, to = { 0.96, 0.62, 0.2 },
    tip = L["CLARITY_TIP"],
    fmt = function(v) return math.floor(v * 100 + 0.5) .. "%" end,
    zero = function() return "50%" end,   -- the mark is the default here, not "no change"   --noloc
    get = function() return tonumber(style().clarity) or 0 end,
    set = function(v)
      style().clarity = v
      if style() == R.ActiveStyle() then ns.Detect.Evaluate("edit") end
    end })
  clarity:SetPoint("BOTTOMLEFT", speedBox, "BOTTOMLEFT", 14, 8)
  clarity:SetPoint("BOTTOMRIGHT", speedBox, "BOTTOMRIGHT", -8, 8)

  -- Share --------------------------------------------------------------------------------------
  local share
  share = UI.Button(f, L["SS_SHARE"], 150, function()
    UI.Copy(style().name, ns.Share.ExportStyle(style()), share)
  end)
  share:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 12, 8)
  UI.Tooltip(share, L["SS_SHARE"], L["SS_SHARE_TIP"])
  local import = UI.Button(f, L["BTN_IMPORT"], 100, function() ns.Share.ImportDialog(function() refresh() end) end)
  import:SetPoint("LEFT", share, "RIGHT", 8, 0)
  UI.Tooltip(import, L["BTN_IMPORT"], L["SS_IMPORT_TIP"])
  -- Import from another lighting addon (Core/AddonImport.lua), only while its data is loaded
  local fromAddon = UI.Button(f, "", 170, function()
    local AI = ns.AddonImport
    local src = AI and AI.FirstAvailable()
    if not src then return end
    local st, matched, skipped, own = AI.Run(src)
    AI.Report(st, matched, skipped, src.name, own)
    refresh()
  end)
  -- (The Starter Style button left in 1.4.0, Dukul: the Presets tab replaces it; Dark Places Styles stay)
  fromAddon:SetPoint("LEFT", import, "RIGHT", 8, 0)
  UI.Tooltip(fromAddon, L["SS_FROM_ADDON"], L["SS_FROM_ADDON_TIP"])
  fromAddon:Hide()
  local foot = UI.Label(f, "")
  foot:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -12, 14)
  foot:SetJustifyH("RIGHT")
  foot:SetTextColor(0.6, 0.6, 0.6)

  refresh = function()
    if not f:IsVisible() then return end
    local mode = tr().mode
    for _, c in ipairs(cards) do c.picked:SetShown(c.def.mode == mode) end
    speed:Refresh()
    clarity:Refresh()
    speed:SetEnabled(mode ~= "instant")
    if mode == "instant" then speedNote:SetText(L["SS_NO_SPEED"])
    elseif mode == "fade" then speedNote:SetText(L["SS_FADE_SPEED"])
    else speedNote:SetText(L["SS_ADAPT_SPEED"]) end
    ddText()
    local src = ns.AddonImport and ns.AddonImport.FirstAvailable()
    fromAddon:SetShown(src ~= nil)
    if src then fromAddon:SetText(L["SS_FROM_NAME"]:format(src.name)) end
    foot:SetShown(src == nil)   -- no room for both on the row
    if perCharacter() then foot:SetText(GREY .. L["SS_PER_CHAR"] .. "|r")
    else foot:SetText(GREY .. L["SS_FOR_ALL"] .. "|r") end
  end

  f:SetScript("OnShow", function() refresh() end)
  ns.Listen("MODE", function() refresh() end)
  return f
end
