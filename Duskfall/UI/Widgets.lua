-- Duskfall UI/Widgets.lua: the building blocks of the settings window.
-- Patterns from BigNoteBox (UI/Widgets.lua, UI/Chrome.lua) and Kahoof (UI/Theme.lua):
--   * every slider is our own (UI.LightSlider: gradient track, gold diamond; Dukul 2026-11-26);
--     UI.Slider puts a label + default above it, the value right and a Reset button
--   * dropdowns are WowStyle1DropdownTemplate + SetupMenu (SetupMenu runs its function at once)
--   * the Forever look: wood background tiled on the window's Bg, soft glow on panels
-- Public: UI.ART, UI.Wood(f), UI.Glow(host, region), UI.Header(parent, text), UI.Label(...),
--         UI.Button(parent, text, w, onClick), UI.Check(parent, o), UI.Slider(parent, width, o),
--         UI.Dropdown(parent, width, o), UI.Confirm(text, onAccept), UI.SLIDER_H,
--         UI.IconButton(parent, size, symbol, o), UI.Copy(title, text, anchor),
--         UI.ScopeDropdown(parent, width, o), UI.ScopeText(scope, style), UI.ScopeIsGlobal(scope, style),
--         UI.DeepCopy(t), UI.CharColored(guid), UI.scopeClip, UI.Gradient(tex, orient, a, b),
--         UI.Border(f, r, g, b, a), UI.RoundBox(f, o), UI.AutoHideScroll(box, bar), UI.ClearX(parent, size, onClick, tip, tipSub),
--         UI.SearchBox(parent, width, o), UI.HelpIcon(parent, topic, title, text), UI.Segmented(parent, width, o), UI.LightSlider(parent, width, o)
local ADDON, ns = ...
local L = ns.L
local UI = {}
ns.UI = UI

UI.ART = "Interface\\AddOns\\Duskfall\\Assets\\"
UI.SLIDER_H = 40
UI.DROPDOWN_H = 44
-- The icon's ring: gold at the top left, Duskfall blue at the bottom right (window frame, sweeps)
UI.RING_GOLD, UI.RING_BLUE = { 1, 0.85, 0.4 }, { 0.36, 0.5, 1 }

-- Forever look ---------------------------------------------------------------------------------
-- The window's background, tiled: Dukul's slate (Assets/bg-slate, 2026-11-26, on trial; was "wood",
-- Kahoof's, still in Assets to go back)
UI.BACKGROUND = "Backgrounds\\bg-slate"
function UI.Wood(f)
  local bg = f.Bg
  if not bg then
    bg = f:CreateTexture(nil, "BACKGROUND", nil, 0)
    bg:SetAllPoints(f)
  end
  bg:SetTexture(UI.ART .. UI.BACKGROUND, "REPEAT", "REPEAT")
  bg:SetHorizTile(true)
  bg:SetVertTile(true)
  bg:SetVertexColor(1, 1, 1, 1)
  return bg
end

-- Soft glow that lifted a panel off the wood. Off since the cursor light (Dukul, 2026-11-26):
-- UI.GLOW = true brings it back everywhere. Returns the texture (hidden when off).
UI.GLOW = false
function UI.Glow(host, region, alpha)
  local glow = host:CreateTexture(nil, "BACKGROUND", nil, 7)
  glow:SetAllPoints(region or host)
  glow:SetTexture(UI.ART .. "Backgrounds\\glow")
  if alpha then glow:SetAlpha(alpha) end
  glow:SetShown(UI.GLOW)
  return glow
end

-- Text -----------------------------------------------------------------------------------------
function UI.Header(parent, text)
  local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  fs:SetText(text)
  fs:SetJustifyH("LEFT")
  return fs
end

-- Slug (Dukul, 1.3.2): the game's vector text renderer, crisp at any size and UI scale. Forever has
-- it (Blizzard's SystemFont_Outline_Slug_Large2 = FRIZQT__ 18 "OUTLINE, SLUG"). UI.Slug(fs) adds the
-- flag to a font string's own font (path and size as they are, so the language font swap stays);
-- Blizzard's shared font objects are never changed. Large text first: UI.Label does it for the
-- Large / Huge fonts; call it again after a SetFontObject. UI.SLUG = false switches it off.
UI.SLUG = true
function UI.Slug(fs)
  if not UI.SLUG or not fs or not fs.GetFont then return fs end
  local path, size, flags = fs:GetFont()
  if not path or not size then return fs end
  flags = flags or ""
  if flags:find("SLUG", 1, true) then return fs end
  pcall(fs.SetFont, fs, path, size, flags ~= "" and (flags .. ", SLUG") or "SLUG")   --noloc
  return fs
end

function UI.Label(parent, text, font)
  local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
  fs:SetText(text or "")
  fs:SetJustifyH("LEFT")
  if font and (font:find("Large", 1, true) or font:find("Huge", 1, true)) then UI.Slug(fs) end   --noloc
  return fs
end

local function tooltip(frame, title, tip)
  if not title and not tip then return end
  frame.hasTip = true   -- a fitted button label shows its full text only when there is no tooltip
  frame:HookScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    if title then GameTooltip:AddLine(title, 1, 1, 1) end
    if tip then GameTooltip:AddLine(tip, 0.8, 0.8, 0.8, true) end
    GameTooltip:Show()
  end)
  frame:HookScript("OnLeave", function() GameTooltip:Hide() end)
end
UI.Tooltip = tooltip

-- Button ---------------------------------------------------------------------------------------
-- Our own button (Dukul, 2026-11-26: the red Blizzard ones looked borrowed): a rounded box like the
-- cards, dark and warm with a gold edge and gold text. Kinds (b:SetKind):
--   "normal"  as above
--   "main"    gold filled, dark text: the one main action on a page (Open Duskfall, Try it, Paste)
--   "danger"  dark with a faint red edge: Reset, Delete, Remove
-- Hover brightens it, pressing moves the text 1 px down-right, disabled greys it. :SetText,
-- :SetEnabled, :GetFontString work as on any button. A label too wide for its button (long
-- translations) gets a smaller font, down to FIT_MIN of its size; still too wide, it ends in "..."
-- and the hover shows the whole text (BNB's button fit). b:SetGlyph(name) shows an icon
-- (Assets/Buttons/glyph-<name>, white, tinted like the text) instead of a label.
local BUTTON_LOOK = {
  normal = { bottom = { 0.09, 0.06, 0.03, 0.92 }, top = { 0.26, 0.19, 0.1, 0.92 }, border = { 1, 0.82, 0, 0.75 },
             text = { 1, 0.82, 0 }, shadow = true, sweep = true },   -- edge gold to blue, as the window (Dukul, 1.3.0)
  main   = { bottom = { 0.5, 0.33, 0.05, 1 }, top = { 0.95, 0.75, 0.26, 1 }, border = { 1, 0.92, 0.55, 0.95 },
             text = { 0.14, 0.08, 0 }, shadow = false },
  danger = { bottom = { 0.1, 0.03, 0.02, 0.92 }, top = { 0.27, 0.09, 0.06, 0.92 }, border = { 0.95, 0.35, 0.22, 0.6 },
             text = { 1, 0.72, 0.55 }, shadow = true },
  -- Disabled, whatever the kind: grey (Dukul: the beige disabled Paste didn't read as "not now")
  off    = { bottom = { 0.08, 0.08, 0.08, 0.85 }, top = { 0.18, 0.18, 0.18, 0.85 }, border = { 0.55, 0.55, 0.55, 0.4 },
             text = { 0.5, 0.5, 0.5 }, shadow = true },
}
-- Hover (Dukul): the button fills, fading in over HOVER_FADE seconds, so it shows even under the cursor
-- light: normal fills gold, main gets brighter, danger fills red; the text turns to match.
local BUTTON_HOT = {
  normal = { bottom = { 0.55, 0.37, 0.06, 1 }, top = { 0.98, 0.79, 0.3, 1 }, border = { 1, 0.92, 0.55, 0.95 },
             text = { 0.14, 0.08, 0 } },
  main   = { bottom = { 0.72, 0.52, 0.12, 1 }, top = { 1, 0.9, 0.5, 1 }, border = { 1, 0.97, 0.75, 1 },
             text = { 0.14, 0.08, 0 } },
  danger = { bottom = { 0.4, 0.06, 0.03, 1 }, top = { 0.85, 0.24, 0.14, 1 }, border = { 1, 0.55, 0.4, 0.95 },
             text = { 1, 0.94, 0.88 } },
}
local HOVER_FADE = 0.15
local FIT_MIN, FIT_PAD = 0.8, 6

-- Shrinks fs (a label anchored left and right inside its frame) to fit width w, down to FIT_MIN of
-- base; returns true when it is still cut. fs must be shown in its font at base size or smaller.
function UI.FitText(fs, w, base)
  local path, cur, flags = fs:GetFont()
  if not path or not cur or cur <= 0 or not w or w <= 0 then return false end
  local need = fs:GetUnboundedStringWidth() * base / cur
  local size = base
  if need > w then size = math.max(math.ceil(base * FIT_MIN * 2) / 2, math.floor(base * w / need * 2) / 2) end
  if size ~= cur then fs:SetFont(path, size, flags or "") end
  return need * size / base > w + 0.5
end

function UI.Button(parent, text, w, onClick, h)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(w or 120, h or 22)
  -- Drawn on the button itself (textures, not child frames), so the text is always on top
  local boxes, hots = {}, {}
  for k, L in pairs(BUTTON_LOOK) do
    boxes[k] = UI.RoundBox(b, { radius = 7, bottom = L.bottom, top = L.top, border = L.border, sweep = L.sweep })
    boxes[k]:SetShown(false)
  end
  for k, L in pairs(BUTTON_HOT) do
    hots[k] = UI.RoundBox(b, { radius = 7, sub = 3, unlit = true, bottom = L.bottom, top = L.top, border = L.border })
    hots[k]:SetShown(false)
  end
  local fs = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  fs:SetPoint("LEFT", b, "LEFT", FIT_PAD, 0)
  fs:SetPoint("RIGHT", b, "RIGHT", -FIT_PAD, 0)
  fs:SetWordWrap(false)
  b:SetFontString(fs)
  b:SetPushedTextOffset(1, -1)
  local _, baseSize = fs:GetFont()
  local cut = false
  local function fit()
    local t = fs:GetText()
    if not t or t == "" then cut = false return end
    cut = UI.FitText(fs, b:GetWidth() - 2 * FIT_PAD, baseSize)
  end
  local setText = b.SetText
  function b:SetText(t)
    setText(self, t)
    fit()
  end
  b:HookScript("OnSizeChanged", fit)
  local glyph
  function b:SetGlyph(name, size, file)   -- file: another white icon (UI.ICONS .. name)
    glyph = glyph or b:CreateTexture(nil, "OVERLAY")
    glyph:SetSize(size or 14, size or 14)
    glyph:SetPoint("CENTER")
    glyph:SetTexture(file or UI.ART .. "Buttons\\glyph-" .. name)
    setText(self, "")
    cut = false
  end
  b:HookScript("OnMouseDown", function() if glyph then glyph:SetPoint("CENTER", 1, -1) end end)
  b:HookScript("OnMouseUp", function() if glyph then glyph:SetPoint("CENTER", 0, 0) end end)
  local kind, heat, want = "normal", 0, 0
  local function paint()
    local on = b:IsEnabled()
    local L = BUTTON_LOOK[on and kind or "off"]
    local H = BUTTON_HOT[kind]
    for k, box in pairs(boxes) do box:SetShown(k == (on and kind or "off")) end
    for k, box in pairs(hots) do
      box:SetShown(on and k == kind and heat > 0)
      box:SetAlpha(heat)
    end
    local e = on and heat or 0
    local t1, t2 = L.text, H.text
    fs:SetTextColor(t1[1] + (t2[1] - t1[1]) * e, t1[2] + (t2[2] - t1[2]) * e, t1[3] + (t2[3] - t1[3]) * e)
    if glyph then glyph:SetVertexColor(t1[1] + (t2[1] - t1[1]) * e, t1[2] + (t2[2] - t1[2]) * e, t1[3] + (t2[3] - t1[3]) * e) end
    local shadow = L.shadow and e < 0.5
    fs:SetShadowOffset(shadow and 1 or 0, shadow and -1 or 0)
  end
  local function step(self, dt)
    if heat < want then heat = math.min(want, heat + dt / HOVER_FADE)
    elseif heat > want then heat = math.max(want, heat - dt / HOVER_FADE) end
    paint()
    if heat == want then self:SetScript("OnUpdate", nil) end
  end
  local function hover(on)
    want = (on and b:IsEnabled()) and 1 or 0
    if heat ~= want then b:SetScript("OnUpdate", step) end
  end
  function b:SetKind(k)
    kind = BUTTON_HOT[k] and k or "normal"
    paint()
  end
  b:SetScript("OnEnter", function(self)
    hover(true)
    if cut and not self.hasTip then
      GameTooltip:SetOwner(self, "ANCHOR_TOP")
      GameTooltip:AddLine(fs:GetText(), 1, 1, 1, true)
      GameTooltip:Show()
    end
  end)
  b:SetScript("OnLeave", function(self)
    hover(false)
    if cut and not self.hasTip and GameTooltip:IsOwned(self) then GameTooltip:Hide() end
  end)
  b:SetScript("OnEnable", paint)
  b:SetScript("OnDisable", function(self)
    want, heat = 0, 0
    self:SetScript("OnUpdate", nil)
    paint()
  end)
  b:HookScript("OnHide", function(self)
    want, heat = 0, 0
    self:SetScript("OnUpdate", nil)
    paint()
  end)
  b:SetText(text)
  paint()
  if onClick then b:SetScript("OnClick", function(self) ns.Safe(onClick, "button", self) end) end
  return b
end

-- Glow ring ------------------------------------------------------------------------------------
-- The moon's glow (Dukul): a sun glare (Interface/Glues/Models/UI_Tauren/UI_Goblin_Sunglare, file
-- 1063590, from the login screen) turning slowly and breathing slowly, fading in and out over
-- GLOW_FADE seconds. A soft gold disc (Assets/dot) where the image is missing. Its animation runs
-- only while it shows. Used by the moon badge, the minimap button (UI/Moon.lua M.AddRing) and the
-- big on / off switch. host: the frame it lives on (it draws under host's children); anchor:
-- the region it centres on; size: its width and height; o = { turn, breath } (radians a second).
-- Returns { Set(on) }.
local GLOW_FILE = 1063590
local GLOW_PATH = "Interface\\Glues\\Models\\UI_Tauren\\UI_Goblin_Sunglare"
local GLOW_TURN = 2 * math.pi / 60   -- one turn a minute
local GLOW_BREATH = 0.7              -- about 9 s a breath
local GLOW_FADE = 0.8

function UI.GlowRing(host, anchor, size, o)
  o = o or {}
  local glow = host:CreateTexture(nil, "ARTWORK", nil, -1)
  glow:SetSize(size, size)
  glow:SetPoint("CENTER", anchor, "CENTER")
  glow:SetBlendMode("ADD")
  glow:Hide()
  local turn, breath = o.turn or GLOW_TURN, o.breath or GLOW_BREATH
  local glare = pcall(glow.SetTexture, glow, GLOW_FILE) and glow:GetTexture()
  if not glare then glare = pcall(glow.SetTexture, glow, GLOW_PATH) and glow:GetTexture() end
  local body, bodyShare   -- the pill's soft base under its rays, at a share of the glow's alpha
  if o.pill then
    -- The big switch's glow (Dukul, 2026-11-28): the round halo did not fit the pill, and a plain
    -- gradient pill had no life (Dukul: strands and godrays). The sun glare's rays turn behind a
    -- pill-shaped soft mask (Assets/Shapes/glow-pill, own, PIL: a 54 x 28 switch with 30 px of glow
    -- round it), over a faint pill of the same shape. o.pill = { width, height } of the whole glow.
    local w, h = o.pill[1], o.pill[2]
    local PILL = UI.ART .. "Shapes\\glow-pill"
    body = host:CreateTexture(nil, "ARTWORK", nil, -2)
    body:SetTexture(PILL)
    body:SetSize(w, h)
    body:SetPoint("CENTER", anchor, "CENTER")
    body:SetBlendMode("ADD")
    body:SetVertexColor(1, 0.78, 0.36)
    body:Hide()
    bodyShare = glare and 0.45 or 1
    if glare and host.CreateMaskTexture then
      -- square, so the turning rays always cover the pill's corners
      local side = math.ceil(math.sqrt(w * w + h * h))
      glow:SetSize(side, side)
      local mask = host:CreateMaskTexture()
      mask:SetSize(w, h)
      mask:SetPoint("CENTER", anchor, "CENTER")
      if pcall(mask.SetTexture, mask, PILL, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE") then
        glow:AddMaskTexture(mask)
      else
        glare = nil
      end
    else
      glare = nil
    end
    if not glare then glow:SetAlpha(0) end   -- no rays: the soft pill alone (as in 1.3.1)
  elseif not glare then
    glow:SetTexture(UI.ART .. "Shapes\\dot")
    glow:SetVertexColor(1, 0.8, 0.35)
  end
  local function setAlpha(a)
    if not o.pill or glare then glow:SetAlpha(a) end
    if body then body:SetAlpha(a * bodyShare) end
  end
  local function setShown(on)
    glow:SetShown(on)
    if body then body:SetShown(on) end
  end
  local anim = CreateFrame("Frame", nil, host)
  local clock, level, want = 0, 0, 0
  anim:SetScript("OnUpdate", function(self, dt)
    clock = clock + dt
    if level < want then level = math.min(want, level + dt / GLOW_FADE)
    elseif level > want then level = math.max(want, level - dt / GLOW_FADE) end
    if level <= 0 and want == 0 then
      setShown(false)
      self:Hide()
      return
    end
    setAlpha(level * (0.65 + 0.35 * math.sin(clock * breath)))
    if turn ~= 0 then pcall(glow.SetRotation, glow, clock * turn) end
  end)
  anim:Hide()
  local r = {}
  function r.Set(on)
    want = on and 1 or 0
    if on then
      setAlpha(level * 0.65)
      setShown(true)
      anim:Show()
    elseif level > 0 then
      anim:Show()   -- fades out, then hides itself
    end
  end
  return r
end

-- Switch ---------------------------------------------------------------------------------------
-- An iOS-style on / off switch in place of every checkbox (Dukul, 2026-11-26). A pill, a gold
-- gradient when on and Duskfall blue to dark blue when off, with a white knob that slides across
-- while the colours crossfade. o.big: larger, "On" / "Off" under the label and the moon's glow
-- behind it while on (only the main Duskfall on / off). The label is part of the button.
-- o = { label, tip, get = fn() -> bool, set = fn(bool), onClick = fn(self, on), big, labelLeft }.
-- o.labelLeft (1.4.0, Dukul): the label left of the switch, so switches anchored by their right
-- edge line up in a column (cards, the main switches in tab corners).
-- Returns the button: :Refresh(), :SetChecked(on, instant), :GetChecked(), :SetEnabled(on),
-- :SetLabel(text), .Text, .onToggle = fn(self, on) (for list rows that are reused; never set
-- OnClick, it does the toggling).
local SWITCH_TIME = 0.2
local GOLD_LO, GOLD_HI = { 0.6, 0.4, 0.04, 1 }, { 1, 0.86, 0.36, 1 }
local BLUE_LO, BLUE_HI = { 0.03, 0.05, 0.2, 1 }, { 0.2, 0.33, 0.8, 1 }   -- 0x3355cc: the D in the title

-- A big switch's label on the same line as a page title (Dukul, 1.4.0): the label's bottom level
-- with the title's. The label's top sits 5 above the track, the track is centred in the button.
function UI.AlignToTitle(sw, title, rightX)
  local th = title:GetStringHeight() or 24
  local lh = sw.Text:GetStringHeight() or 16
  local _, ty = select(4, title:GetPoint(1))
  local cy = (ty or -14) - th + lh - 5 - 14
  sw:ClearAllPoints()
  sw:SetPoint("RIGHT", title:GetParent(), "TOPRIGHT", rightX, cy)
end

function UI.Switch(parent, o)
  local big = o.big
  local W, H = big and 54 or 34, big and 28 or 18
  local R = H / 2
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(W, big and 34 or 26)
  b:RegisterForClicks("LeftButtonUp")
  local track = CreateFrame("Frame", nil, b)
  track:SetSize(W, H)
  track:SetPoint(o.labelLeft and "RIGHT" or "LEFT", b, o.labelLeft and "RIGHT" or "LEFT", 0, 0)
  local L = b:GetFrameLevel()
  local layers = {}
  local function layer(n, inset)
    local f = CreateFrame("Frame", nil, track)
    f:SetPoint("TOPLEFT", track, "TOPLEFT", -inset, inset)
    f:SetPoint("BOTTOMRIGHT", track, "BOTTOMRIGHT", inset, -inset)
    f:SetFrameLevel(L + n)
    layers[#layers + 1] = { f, n }
    return f
  end
  UI.RoundBox(layer(1, 1), { radius = R + 1, bottom = { 0, 0, 0, 0.75 }, top = { 0, 0, 0, 0.55 } })
  local off = layer(2, 0)
  UI.RoundBox(off, { radius = R, bottom = BLUE_LO, top = BLUE_HI })
  local on = layer(3, 0)
  UI.RoundBox(on, { radius = R, bottom = GOLD_LO, top = GOLD_HI })
  -- A soft shine over the top half
  local shine = CreateFrame("Frame", nil, track)
  shine:SetPoint("TOPLEFT", track, "TOPLEFT", 2, -1)
  shine:SetPoint("TOPRIGHT", track, "TOPRIGHT", -2, -1)
  shine:SetHeight(math.floor(H / 2))
  layers[#layers + 1] = { shine, 4 }
  UI.RoundBox(shine, { radius = math.floor(H / 2) - 1, bottom = { 1, 1, 1, 0 }, top = { 1, 1, 1, 0.22 } })
  -- The knob, with a soft shadow
  local K = H - 4
  local knob = CreateFrame("Frame", nil, track)
  knob:SetSize(K, K)
  layers[#layers + 1] = { knob, 5 }
  local shadow = knob:CreateTexture(nil, "BACKGROUND")
  shadow:SetTexture(UI.ART .. "Shapes\\dot")
  shadow:SetVertexColor(0, 0, 0, 0.45)
  shadow:SetSize(K + 2, K + 2)
  shadow:SetPoint("CENTER", knob, "CENTER", 0.5, -1)
  local disc = knob:CreateTexture(nil, "ARTWORK")
  disc:SetAllPoints()
  UI.Gradient(disc, "VERTICAL", { 0.8, 0.8, 0.84, 1 }, { 1, 1, 1, 1 }, UI.ART .. "Shapes\\dot")
  if ns.CursorLight then
    local lit = ns.CursorLight.NewTwin(knob, "ARTWORK", 2, "art")
    lit:SetAllPoints(disc)
    UI.Gradient(lit, "VERTICAL", { 0.8, 0.8, 0.84, 1 }, { 1, 1, 1, 1 }, UI.ART .. "Shapes\\dot")
  end
  local hover = knob:CreateTexture(nil, "OVERLAY")
  hover:SetAllPoints()
  hover:SetTexture(UI.ART .. "Shapes\\dot")
  hover:SetBlendMode("ADD")
  hover:SetVertexColor(1, 0.9, 0.6, 0.3)
  hover:Hide()
  -- Frame levels follow the button's (it may be raised after it is made)
  local function levels()
    local base = b:GetFrameLevel()
    track:SetFrameLevel(base)
    for _, l in ipairs(layers) do l[1]:SetFrameLevel(base + l[2]) end
  end
  levels()
  hooksecurefunc(b, "SetFrameLevel", levels)

  local text = b:CreateFontString(nil, "OVERLAY", big and "GameFontNormalLarge" or "GameFontHighlight")
  if big then UI.Slug(text) end
  b.Text = text
  local state
  if big and o.labelLeft then
    text:SetPoint("TOPRIGHT", track, "TOPLEFT", -10, 5)
    text:SetJustifyH("RIGHT")
    state = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    state:SetPoint("TOPRIGHT", text, "BOTTOMRIGHT", 0, -2)
    state:SetJustifyH("RIGHT")
  elseif big then
    text:SetPoint("TOPLEFT", track, "TOPRIGHT", 10, 5)
    state = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    state:SetPoint("TOPLEFT", text, "BOTTOMLEFT", 0, -2)
  elseif o.labelLeft then
    text:SetPoint("RIGHT", track, "LEFT", -8, 0)
  else
    text:SetPoint("LEFT", track, "RIGHT", 8, 0)
  end
  local glow = big and UI.GlowRing(b, track, W * 2.2, { breath = 1.2, pill = { W + 60, H + 60 } }) or nil
  -- Hover (1.4.0, Dukul / Siveon: no switch showed the mouse): a soft gold glow round the track, the
  -- big switch's pill shape (Assets/Shapes/glow-pill: the switch plus 30 px of glow at 54 x 28) scaled
  local hoverGlow = b:CreateTexture(nil, "BACKGROUND")
  local pad = math.floor(30 * W / 54 + 0.5) * 2
  hoverGlow:SetSize(W + pad, H + pad)
  hoverGlow:SetPoint("CENTER", track, "CENTER")
  hoverGlow:SetTexture(UI.ART .. "Shapes\\glow-pill")
  hoverGlow:SetBlendMode("ADD")
  hoverGlow:SetVertexColor(1, 0.78, 0.36, 0.55)
  hoverGlow:Hide()

  local checked, pos, enabled = false, 0, true
  local function place()
    local e = pos * pos * (3 - 2 * pos)
    knob:ClearAllPoints()
    knob:SetPoint("LEFT", track, "LEFT", 2 + e * (W - H), 0)
    on:SetAlpha(e)
    off:SetAlpha(1 - e)
  end
  local function look()
    if state then state:SetText(checked and "|cff40ff40On|r" or "|cff9d9d9dOff|r") end
    if glow then glow.Set(checked and enabled) end
  end
  local function step(self, dt)
    local want = checked and 1 or 0
    if pos < want then pos = math.min(want, pos + dt / SWITCH_TIME)
    elseif pos > want then pos = math.max(want, pos - dt / SWITCH_TIME) end
    place()
    if pos == want then self:SetScript("OnUpdate", nil) end
  end
  local function animate()
    if not b:IsVisible() then
      pos = checked and 1 or 0
      place()
      return
    end
    b:SetScript("OnUpdate", step)
  end

  local function fit()
    local w = text:GetStringWidth() or 0
    if state then w = math.max(w, state:GetStringWidth() or 0, 24) end
    b:SetWidth(W + (w > 0 and (big and 10 or 8) + w or 0))
  end
  function b:SetLabel(t)
    text:SetText(t or "")
    fit()
  end
  function b:SetChecked(v, instant)
    v = v and true or false
    if v == checked then return end
    checked = v
    look()
    if instant then
      self:SetScript("OnUpdate", nil)
      pos = checked and 1 or 0
      place()
    else
      animate()
    end
  end
  function b:GetChecked() return checked end
  function b:SetEnabled(v)
    enabled = v and true or false
    if enabled then self:Enable() else self:Disable() end
    self:SetAlpha(enabled and 1 or 0.45)
    look()
  end
  function b:Refresh()
    if o.get then self:SetChecked(o.get()) end
  end
  b:SetScript("OnClick", function(self)
    if not enabled then return end
    self:SetChecked(not checked)
    if PlaySound and SOUNDKIT then
      pcall(PlaySound, checked and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON or SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_OFF)
    end
    if o.set then ns.Safe(o.set, "switch", checked) end
    if o.onClick then ns.Safe(o.onClick, "switch", self, checked) end
    if self.onToggle then ns.Safe(self.onToggle, "switch", self, checked) end
  end)
  b:SetScript("OnEnter", function() if enabled then hover:Show() hoverGlow:Show() end end)
  b:SetScript("OnLeave", function() hover:Hide() hoverGlow:Hide() end)
  b:HookScript("OnShow", function()
    levels()
    pos = checked and 1 or 0
    place()
    look()
  end)
  tooltip(b, o.tipTitle or o.label, o.tip)   -- tipTitle: a label with an icon named in words (1.4.1)

  b:SetLabel(o.label)
  if o.get then checked = o.get() and true or false end
  pos = checked and 1 or 0
  place()
  look()
  return b
end

-- The old checkbox name: every checkbox is a switch now (Dukul)
function UI.Check(parent, o) return UI.Switch(parent, o) end

-- Slider ---------------------------------------------------------------------------------------
--   Label  Default: 0.5 s                          0.5 s
--   <----------------|---------------->  [ Reset ]
-- o = { label, min, max, step, value | get, default, fmt = fn(v) -> text, onChange(v), tip }
-- Drawn with UI.LightSlider (steppers on, the mark at the default; right-click = default). No
-- mouse wheel (it scrolls the page, as in BNB). Returns a holder: :SetValue(v, silent),
-- :GetValue(), :SetEnabled(on), :Refresh() (reads o.get).

function UI.Slider(parent, width, o)
  local step = o.step or 1
  local fmt = o.fmt or function(v)
    if step < 1 then return string.format("%.2f", v) end
    return tostring(v)
  end
  local function snap(v)
    v = math.max(o.min, math.min(o.max, tonumber(v) or o.min))
    if step == 1 then return math.floor(v + 0.5) end
    return o.min + math.floor((v - o.min) / step + 0.5) * step
  end
  local function same(a, b) return a ~= nil and b ~= nil and math.abs(a - b) < step / 2 end

  local h = CreateFrame("Frame", nil, parent)
  h:SetSize(width, UI.SLIDER_H)

  local val = h:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  val:SetPoint("TOPRIGHT", h, "TOPRIGHT", 0, 0)
  val:SetJustifyH("RIGHT")

  local lbl = h:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  lbl:SetPoint("TOPLEFT", h, "TOPLEFT", 0, 0)
  lbl:SetPoint("RIGHT", val, "LEFT", -8, 0)
  lbl:SetJustifyH("LEFT")
  lbl:SetWordWrap(false)
  local text = o.noLabel and "" or o.label or ""   -- noLabel (1.4.0): a header above names it already; the tooltip still does
  if o.default ~= nil then text = text .. (text ~= "" and "  " or "") .. "|cff888888" .. L["W_DEFAULT"]:format(fmt(o.default)) .. "|r" end
  lbl:SetText(text)

  -- Reset as an icon (Dukul, 1.2.0: the word ran out of the button in German, and the icon leaves the
  -- slider more room); the tooltip names it
  local reset = UI.Button(h, "", 24, nil, 20)
  reset:SetGlyph("reset")
  reset:SetPoint("TOPRIGHT", h, "TOPRIGHT", 0, -16)
  tooltip(reset, L["BTN_RESET"], L["W_RESET_TIP"])

  -- Our own slider (Dukul): gold track, the diamond, < > steppers; the mark is the default
  local enabled = true
  local sync
  local cur = snap(o.get and o.get() or o.value)
  local light = UI.LightSlider(h, 10, { labelW = 0, valueW = 0, min = o.min, max = o.max, step = step,
    mid = o.default or o.min, lineH = 14, steppers = true,
    -- Duskfall blue (less) to gold (more), as the window (Dukul, 1.3.0); the channel sliders keep theirs
    from = UI.RING_BLUE, to = { 1, 0.85, 0.45 }, stepColors = { UI.RING_BLUE, UI.RING_GOLD },
    get = function() return cur end,
    set = function(v)
      local n = snap(v)
      if same(n, cur) then return end
      cur = n
      sync()
      if o.onChange then ns.Safe(o.onChange, "slider", n) end
    end })
  light:SetPoint("TOPLEFT", h, "TOPLEFT", 0, -12)
  light:SetPoint("RIGHT", reset, "LEFT", -6, 0)
  -- The track and Reset dy px lower, the label and value where they are (1.4.1, Dukul: level with
  -- the room pictures on Presets). The frame does not grow; the caller leaves room under it.
  function h:SetTrackDrop(dy)
    reset:SetPoint("TOPRIGHT", h, "TOPRIGHT", 0, -16 - (dy or 0))
    light:SetPoint("TOPLEFT", h, "TOPLEFT", 0, -12 - (dy or 0))
  end

  sync = function()
    val:SetText(fmt(cur))
    local atDef = o.default == nil or same(cur, o.default)
    reset:SetEnabled(enabled and not atDef)
  end

  -- silent: no onChange. Otherwise the slider's own set updates cur and calls onChange.
  local function setValue(v, silent)
    if silent then
      cur = snap(v)
      light:SetValue(cur, true)
      sync()
    else
      light:SetValue(snap(v))
    end
  end
  reset:SetScript("OnClick", function() if o.default ~= nil then setValue(o.default) end end)
  if o.tip then
    local hot = CreateFrame("Frame", nil, h)
    hot:SetPoint("TOPLEFT", h, "TOPLEFT", 0, 0)
    hot:SetPoint("BOTTOMRIGHT", h, "TOPRIGHT", 0, -14)
    hot:EnableMouse(true)
    tooltip(hot, o.label, o.tip)
  end

  function h:SetValue(v, silent) setValue(v, silent) end
  function h:GetValue() return cur end
  function h:SetEnabled(on)
    enabled = on and true or false
    light:SetEnabled(enabled)
    sync()
  end
  function h:Refresh() if o.get then setValue(o.get(), true) end end
  setValue(cur, true)
  return h
end

-- Dropdown -------------------------------------------------------------------------------------
-- Label above, WowStyle1DropdownTemplate below.
-- o = { label, tip, items = { {value, text}, ... } or fn() -> items, get = fn() -> value,
--       set = fn(value) }. Returns a holder: :Refresh().
function UI.Dropdown(parent, width, o)
  local h = CreateFrame("Frame", nil, parent)
  -- o.big (1.4.0, the editor's When card): a bigger label, room for an 18 px icon
  local LABEL_H = o.big and 20 or 16
  h:SetSize(width, UI.DROPDOWN_H + LABEL_H - 16)
  local lbl = h:CreateFontString(nil, "OVERLAY", o.big and "GameFontNormal" or "GameFontNormalSmall")
  lbl:SetPoint("TOPLEFT", h, "TOPLEFT", 0, 0)
  lbl:SetText(o.label or "")
  h.label = lbl   -- for an icon beside it (Settings > Display's "?")
  if o.big then
    local _, base = lbl:GetFont()
    UI.FitText(lbl, width - 20, base)   -- clear of the now dot
  end
  local dd = CreateFrame("DropdownButton", nil, h, "WowStyle1DropdownTemplate")
  dd:SetPoint("TOPLEFT", h, "TOPLEFT", 0, -LABEL_H)
  dd:SetWidth(width)
  tooltip(dd, o.tipTitle or o.label, o.tip)
  -- The label (icon and word) shows the same tooltip (Dukul, 1.4.0: "what is Torch?" had no answer there)
  if o.big and o.tip then
    local hot = CreateFrame("Frame", nil, h)
    hot:SetPoint("TOPLEFT", lbl, "TOPLEFT", -2, 2)
    hot:SetPoint("BOTTOMRIGHT", lbl, "BOTTOMRIGHT", 2, -2)
    hot:EnableMouse(true)
    tooltip(hot, o.tipTitle or o.label, o.tip)
  end
  local function items()
    if type(o.items) == "function" then return o.items() end
    return o.items
  end
  -- o.multi (1.3.3): ticks instead of one pick; o.isOn(value), o.toggle(value), and o.summary() for
  -- the closed box's text (the menu stays open while ticking, as the scope dropdown)
  local function multiText()
    if o.multi and o.summary then pcall(dd.OverrideText, dd, o.summary()) end
  end
  local function build()
    dd:SetupMenu(function(_, root)
      local list = items()
      -- Long lists (other addons' sounds) scroll inside the menu instead of running off the screen
      if #list > 20 and root.SetScrollMode then pcall(root.SetScrollMode, root, 20 * 20) end
      for _, it in ipairs(list) do
        if o.multi then
          root:CreateCheckbox(it[2], function() return o.isOn(it[1]) and true or false end, function()
            ns.Safe(o.toggle, "dropdown", it[1])
            multiText()
            return MenuResponse and MenuResponse.Refresh
          end)
        else
        local r = root:CreateRadio(it[2],
          function(v) return o.get() == v end,
          function(v) ns.Safe(o.set, "dropdown", v) end,
          it[1])
        if it[3] and r and r.SetEnabled then r:SetEnabled(false) end   -- it[3]: shown, not pickable
        end
      end
    end)
    multiText()
  end
  h._dd = dd

  -- Live state (1.3.2, Dukul; the Look editor's When): h:SetLive(on, value) puts the now dot at the
  -- right end of the label line (the dots stand in a column), value just left of it (small, grey:
  -- the time of day, the weather); h:SetWarn(on) gives the box a faint red edge (Dukul: red = stops it; the dots are orange): its condition is
  -- not true here, so the Look does not apply where you stand. Both add a line to the box's tooltip.
  local liveDot = UI.NowDot(h)
  liveDot:SetPoint("TOPRIGHT", h, "TOPRIGHT", -4, 0)
  local liveText = h:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  liveText:SetPoint("RIGHT", liveDot, "LEFT", 0, 0)
  liveText:SetJustifyH("RIGHT")
  liveText:SetTextColor(0.85, 0.85, 0.85)
  local warnBox = CreateFrame("Frame", nil, h)
  warnBox:SetPoint("TOPLEFT", dd, "TOPLEFT", -2, 2)
  warnBox:SetPoint("BOTTOMRIGHT", dd, "BOTTOMRIGHT", 2, -2)
  warnBox:SetFrameLevel(math.max(0, dd:GetFrameLevel() - 1))
  UI.RoundBox(warnBox, { radius = 6, bottom = { 1, 0.22, 0.18, 0.07 }, top = { 1, 0.22, 0.18, 0.07 },
    border = { 0.95, 0.3, 0.25, 0.75 }, unlit = true })
  warnBox:Hide()
  function h:SetLive(on, value)
    liveDot:SetShown(on and true or false)
    liveText:SetText((on and value) or "")
  end
  function h:SetWarn(on)
    warnBox:SetShown(on and true or false)
  end
  dd:HookScript("OnEnter", function(self)
    if not GameTooltip:IsOwned(self) then GameTooltip:SetOwner(self, "ANCHOR_RIGHT") end
    local added = false
    if liveDot:IsShown() then
      GameTooltip:AddLine(UI.NOW_TIP_COLOR .. ns.L["NOW_HERE"] .. "|r", 1, 1, 1, true)
      added = true
    end
    if warnBox:IsShown() then
      GameTooltip:AddLine("|cffff6050" .. ns.L["NOW_BLOCKS"] .. "|r", 1, 1, 1, true)
      added = true
    end
    if added then GameTooltip:Show() end
  end)
  dd:HookScript("OnLeave", function(self) if GameTooltip:IsOwned(self) then GameTooltip:Hide() end end)

  function h:Refresh()
    build()
    if dd.GenerateMenu then pcall(dd.GenerateMenu, dd) end
    multiText()
  end
  build()
  return h
end

-- Scope dropdown -------------------------------------------------------------------------------
-- Multi-select: Global, then every known character (class colours). Ticking a character unticks
-- Global; unticking the last one gives Global (a Look) or Unused (a Style, o.style). Below a
-- divider: Copy scope, Paste scope, then o.extra(root) adds more. Checkbox clicks answer
-- MenuResponse.Refresh so the menu stays open.
-- o = { get = fn() -> scope, set = fn(scope), style = bool, extra = fn(root), tip }. :Refresh().
function UI.DeepCopy(t)
  if type(t) ~= "table" then return t end
  local out = {}
  for k, v in pairs(t) do out[k] = UI.DeepCopy(v) end
  return out
end

function UI.CharColored(guid)
  local c = ns.db.chars[guid]
  local name = (c and c.name) or tostring(guid)
  local col = c and c.class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[c.class]
  if col and col.colorStr then return "|c" .. col.colorStr .. name .. "|r" end
  return name
end

local function scopeChars(scope)
  if type(scope) == "table" and not scope.global and type(scope.chars) == "table" then return scope.chars end
  return nil
end

-- style: an empty character list means Unused, not Global.
function UI.ScopeIsGlobal(scope, style)
  if type(scope) ~= "table" or scope.global then return true end
  if style then return false end
  local chars = scopeChars(scope)
  return chars == nil or next(chars) == nil
end

function UI.ScopeText(scope, style)
  if UI.ScopeIsGlobal(scope, style) then return L["SCOPE_GLOBAL"] end
  local names = {}
  for guid in pairs(scopeChars(scope) or {}) do names[#names + 1] = ns.CharName(guid) end
  if #names == 0 then return L["SCOPE_UNUSED"] end
  table.sort(names)
  return table.concat(names, ", ")
end

function UI.ScopeDropdown(parent, width, o)
  local dd = CreateFrame("DropdownButton", nil, parent, "WowStyle1DropdownTemplate")
  dd:SetWidth(width)
  if o.tip then tooltip(dd, L["LE_SCOPE"], o.tip) end
  local function refreshText() pcall(dd.OverrideText, dd, UI.ScopeText(o.get(), o.style)) end
  local function done(sc)
    ns.Safe(o.set, "scope", sc)
    refreshText()
    return MenuResponse and MenuResponse.Refresh
  end
  dd:SetupMenu(function(_, root)
    root:CreateCheckbox(L["SCOPE_GLOBAL"], function() return UI.ScopeIsGlobal(o.get(), o.style) end, function()
      if UI.ScopeIsGlobal(o.get(), o.style) then
        if o.style then return done({ chars = {} }) end
        return MenuResponse and MenuResponse.Refresh
      end
      return done({ global = true })
    end)
    local list = {}
    for guid, c in pairs(ns.db.chars) do list[#list + 1] = { guid = guid, name = c.name or "" } end
    table.sort(list, function(a, b) return a.name < b.name end)
    for _, e in ipairs(list) do
      root:CreateCheckbox(UI.CharColored(e.guid), function()
        local chars = scopeChars(o.get())
        return chars ~= nil and chars[e.guid] == true
      end, function()
        local chars = {}
        for g in pairs(scopeChars(o.get()) or {}) do chars[g] = true end
        if chars[e.guid] then chars[e.guid] = nil else chars[e.guid] = true end
        if next(chars) == nil and not o.style then return done({ global = true }) end
        return done({ chars = chars })
      end)
    end
    root:CreateDivider()
    root:CreateButton(L["W_COPY_SCOPE"], function() UI.scopeClip = UI.DeepCopy(o.get() or { global = true }) end)
    local paste = root:CreateButton(L["W_PASTE_SCOPE"], function()
      if not UI.scopeClip then return end
      local sc = UI.DeepCopy(UI.scopeClip)
      if not o.style and UI.ScopeIsGlobal(sc) then sc = { global = true } end
      done(sc)
    end)
    if not UI.scopeClip and paste and paste.SetEnabled then pcall(paste.SetEnabled, paste, false) end
    if o.extra then o.extra(root) end
  end)
  function dd:Refresh()
    if self.GenerateMenu then pcall(self.GenerateMenu, self) end
    refreshText()
  end
  refreshText()
  return dd
end

-- Icon button ----------------------------------------------------------------------------------
-- A square link button in our buttons' normal look (rounded, dark, gold edge; Dukul) with
-- BigNoteBox's coloured symbol on top (Assets/bt-<symbol>-normal, -press when pressed, 1 px down).
-- Hover brightens it, disabled greys the symbol. o = { onClick, tip, tipSub }. The button owns its
-- mouse scripts; add behaviour with HookScript.
function UI.IconButton(parent, size, symbol, o)
  o = o or {}
  local btn = CreateFrame("Button", nil, parent)
  btn:SetSize(size, size)
  UI.RoundBox(btn, { radius = 7, bottom = { 0.09, 0.06, 0.03, 0.92 }, top = { 0.26, 0.19, 0.1, 0.92 },
    border = { 1, 0.82, 0, 0.75 }, sweep = true })
  local hover = UI.RoundBox(btn, { radius = 7, layer = "ARTWORK", unlit = true, bottom = { 1, 1, 1, 0.03 },
    top = { 1, 1, 1, 0.14 } })
  hover:SetShown(false)
  local sym = btn:CreateTexture(nil, "OVERLAY")
  sym:SetSize(size - 4, size - 4)
  local over, down = false, false
  local function refresh()
    local dim = not btn:IsEnabled()
    local pressed = down and not dim
    sym:SetTexture(UI.ART .. "Buttons\\bt-" .. symbol .. (pressed and "-press" or "-normal"))
    sym:ClearAllPoints()
    sym:SetPoint("CENTER", pressed and 1 or 0, pressed and -1 or 0)
    sym:SetDesaturated(dim)
    sym:SetAlpha(dim and 0.45 or 1)
    hover:SetShown(over and not pressed and not dim)
  end
  if o.onClick then btn:SetScript("OnClick", function(self, mb) ns.Safe(o.onClick, "icon button", self, mb) end) end
  btn:SetScript("OnEnter", function(self)
    over = true
    refresh()
    if o.tip then
      GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
      GameTooltip:AddLine(o.tip, 1, 1, 1)
      if o.tipSub then GameTooltip:AddLine(o.tipSub, 0.78, 0.78, 0.78, true) end
      GameTooltip:Show()
    end
  end)
  btn:SetScript("OnLeave", function(self)
    over, down = false, false
    refresh()
    if GameTooltip:IsOwned(self) then GameTooltip:Hide() end
  end)
  btn:SetScript("OnMouseDown", function() down = true refresh() end)
  btn:SetScript("OnMouseUp", function() down = false refresh() end)
  btn:SetScript("OnEnable", refresh)
  btn:SetScript("OnDisable", refresh)
  btn:HookScript("OnHide", function() over, down = false, false refresh() end)
  refresh()
  return btn
end

-- Title bar button (Dukul, 2026-11-27: the scaled-down link-button art looked low-res): our own round
-- disc with a gold ring (Assets/Buttons/tb-disc) and a white glyph tinted gold (tb-x, tb-help), drawn
-- 8x and scaled to 64 px. Hover lights the disc and the glyph, press darkens it and moves the glyph
-- 1 px down. glyph = "x" or "help"; o = { tip, tipSub, onClick }.
function UI.TitleButton(parent, size, glyph, o)
  o = o or {}
  local btn = CreateFrame("Button", nil, parent)
  btn:SetSize(size, size)
  local disc = btn:CreateTexture(nil, "ARTWORK")
  disc:SetAllPoints()
  disc:SetTexture(UI.ART .. "Buttons\\tb-disc")
  local shine = btn:CreateTexture(nil, "ARTWORK", nil, 1)
  shine:SetAllPoints()
  shine:SetTexture(UI.ART .. "Buttons\\tb-disc")
  shine:SetBlendMode("ADD")
  shine:SetAlpha(0)
  local sym = btn:CreateTexture(nil, "OVERLAY")
  sym:SetSize(size, size)
  sym:SetTexture(UI.ART .. "Buttons\\tb-" .. glyph)
  local over, down = false, false
  local function refresh()
    local pressed = down and over
    sym:ClearAllPoints()
    sym:SetPoint("CENTER", btn, "CENTER", 0, pressed and -1 or 0)
    if pressed then
      disc:SetVertexColor(0.7, 0.7, 0.7)
      sym:SetVertexColor(0.85, 0.68, 0)
      shine:SetAlpha(0)
    elseif over then
      disc:SetVertexColor(1, 1, 1)
      sym:SetVertexColor(1, 0.94, 0.62)
      shine:SetAlpha(0.35)
    else
      disc:SetVertexColor(1, 1, 1)
      sym:SetVertexColor(1, 0.82, 0)
      shine:SetAlpha(0)
    end
  end
  -- o.onRightClick: a right-click does that instead (the close button: back to the middle)
  if o.onRightClick then btn:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
  btn:SetScript("OnClick", function(self, mb)
    if mb == "RightButton" and o.onRightClick then ns.Safe(o.onRightClick, "title button", self)
    elseif mb ~= "RightButton" and o.onClick then ns.Safe(o.onClick, "title button", self, mb) end
  end)
  btn:SetScript("OnEnter", function(self)
    over = true
    refresh()
    if o.tip then
      GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
      GameTooltip:AddLine(o.tip, 1, 1, 1)
      if o.tipSub then GameTooltip:AddLine(o.tipSub, 0.78, 0.78, 0.78, true) end
      GameTooltip:Show()
    end
  end)
  btn:SetScript("OnLeave", function(self)
    over = false
    refresh()
    if GameTooltip:IsOwned(self) then GameTooltip:Hide() end
  end)
  btn:SetScript("OnMouseDown", function() down = true refresh() end)
  btn:SetScript("OnMouseUp", function() down = false refresh() end)
  btn:HookScript("OnHide", function() over, down = false, false refresh() end)
  refresh()
  return btn
end

-- Gradient and border --------------------------------------------------------------------------
-- A plain texture shaded from colour a to colour b ({ r, g, b, a }). "HORIZONTAL": a = left,
-- b = right; "VERTICAL": a = bottom, b = top. The modern form takes ColorMixins; older clients
-- had SetGradientAlpha with numbers. file: shade a white texture (a round corner) instead of a plain one.
function UI.Gradient(tex, orient, a, b, file)
  if file then tex:SetTexture(file) else tex:SetColorTexture(1, 1, 1, 1) end
  local ok = CreateColor and pcall(tex.SetGradient, tex, orient,
    CreateColor(a[1], a[2], a[3], a[4] or 1), CreateColor(b[1], b[2], b[3], b[4] or 1))
  if not ok and tex.SetGradientAlpha then
    pcall(tex.SetGradientAlpha, tex, orient, a[1], a[2], a[3], a[4] or 1, b[1], b[2], b[3], b[4] or 1)
  end
end

-- A 1 px frame around f, in its own colour.
function UI.Border(f, r, g, b, a)
  local function line()
    local t = f:CreateTexture(nil, "BORDER", nil, 7)
    t:SetColorTexture(r, g, b, a or 1)
    return t
  end
  local top, bottom, left, right = line(), line(), line(), line()
  top:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
  top:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, 0)
  top:SetHeight(1)
  bottom:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 0, 0)
  bottom:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
  bottom:SetHeight(1)
  left:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
  left:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 0, 0)
  left:SetWidth(1)
  right:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, 0)
  right:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
  right:SetWidth(1)
end

-- Rounded box ----------------------------------------------------------------------------------
-- A rectangle with rounded corners (Assets/round-corner, a quarter disc), shaded from o.bottom to
-- o.top, with an optional 1 px rounded frame (o.border, Assets/round-ring; for boxes rounded on all
-- four corners). Corners can be square: :SetCorners(tl, tr, bl, br).
-- o = { radius, bottom = {r,g,b,a}, top = {r,g,b,a}, border = {r,g,b,a}, layer, sub, unlit,
--       sweep = true: the border sweeps from gold (top left) to Duskfall blue (bottom right), as the
--       icon's ring and the main window's frame; border[4] is its alpha }.
-- Returns a box with :SetCorners(...), :SetShown(on), :Layout() (also on the frame's size change).
local CORNERS = { tl = { 0, 1, 0, 1 }, tr = { 1, 0, 0, 1 }, bl = { 0, 1, 1, 0 }, br = { 1, 0, 1, 0 } }
local CORNER_POINT = { tl = "TOPLEFT", tr = "TOPRIGHT", bl = "BOTTOMLEFT", br = "BOTTOMRIGHT" }
local function lerp(a, b, t)
  return { a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t, a[3] + (b[3] - a[3]) * t,
           (a[4] or 1) + ((b[4] or 1) - (a[4] or 1)) * t }
end

function UI.RoundBox(f, o)
  local R = o.radius or 6     -- 6, 7, 8, 10 or 12 with a border (Assets/round-ring-<R>)
  local layer, sub = o.layer or "BACKGROUND", o.sub or 1
  local box = { round = { tl = true, tr = true, bl = true, br = true } }
  local all = {}
  -- Every piece has a twin for the cursor light (UI/CursorLight.lua), painted the same way;
  -- o.unlit = none (the light's own haze, hover overlays)
  local twins = {}
  local CL = not o.unlit and layer ~= "HIGHLIGHT" and ns.CursorLight or nil
  local function tex(level, kind)
    local t = f:CreateTexture(nil, layer, nil, level)
    all[#all + 1] = t
    if CL then
      local w = CL.NewTwin(f, layer, level + 3, kind)
      w:SetAllPoints(t)
      twins[t] = w
    end
    return t
  end
  local function both(t, method, ...)
    t[method](t, ...)
    local w = twins[t]
    if w then w[method](w, ...) end
  end
  local c = {}
  local I = o.inset or 0   -- the fill inset from the frame's edges (hover boxes; not with a border)
  local INSET_XY = { TOPLEFT = { I, -I }, TOPRIGHT = { -I, -I }, BOTTOMLEFT = { I, I }, BOTTOMRIGHT = { -I, I } }
  for k, point in pairs(CORNER_POINT) do
    c[k] = tex(sub)
    c[k]:SetSize(R, R)
    c[k]:SetPoint(point, f, point, INSET_XY[point][1], INSET_XY[point][2])
  end
  local top, mid, bot = tex(sub), tex(sub), tex(sub)
  top:SetPoint("TOPLEFT", c.tl, "TOPRIGHT")
  top:SetPoint("BOTTOMRIGHT", c.tr, "BOTTOMLEFT")
  mid:SetPoint("TOPLEFT", c.tl, "BOTTOMLEFT")
  mid:SetPoint("BOTTOMRIGHT", c.br, "TOPRIGHT")
  bot:SetPoint("TOPLEFT", c.bl, "TOPRIGHT")
  bot:SetPoint("BOTTOMRIGHT", c.br, "BOTTOMLEFT")

  if o.border then
    local col = o.border
    -- Corner colours: one colour, or the gold-to-blue sweep
    local cc = { tl = col, tr = col, bl = col, br = col }
    if o.sweep then
      local A = col[4] or 1
      local g, b2 = UI.RING_GOLD, UI.RING_BLUE
      local m = { (g[1] + b2[1]) / 2, (g[2] + b2[2]) / 2, (g[3] + b2[3]) / 2 }
      cc = { tl = { g[1], g[2], g[3], A }, br = { b2[1], b2[2], b2[3], A }, tr = { m[1], m[2], m[3], A },
             bl = { m[1], m[2], m[3], A } }
    end
    local function solid()
      local t = tex(sub + 1, "edge")
      both(t, "SetColorTexture", col[1], col[2], col[3], col[4] or 1)
      return t
    end
    -- A line shaded between two corner colours (only with sweep)
    local function shadeLine(t, orient, a, b)
      if not o.sweep then return end
      UI.Gradient(t, orient, a, b)
      if twins[t] then UI.Gradient(twins[t], orient, a, b) end
    end
    for k, point in pairs(CORNER_POINT) do
      local t = tex(sub + 1, "edge")
      t:SetSize(R, R)
      t:SetPoint(point, f, point, 0, 0)
      both(t, "SetTexture", UI.ART .. "Shapes\\round-ring-" .. R)
      both(t, "SetTexCoord", unpack(CORNERS[k]))
      local c = cc[k]
      both(t, "SetVertexColor", c[1], c[2], c[3], c[4] or 1)
    end
    local tl = solid()
    tl:SetPoint("TOPLEFT", f, "TOPLEFT", R, 0)
    tl:SetPoint("TOPRIGHT", f, "TOPRIGHT", -R, 0)
    tl:SetHeight(1)
    local bl = solid()
    bl:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", R, 0)
    bl:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -R, 0)
    bl:SetHeight(1)
    local ll = solid()
    ll:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -R)
    ll:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 0, R)
    ll:SetWidth(1)
    local rl = solid()
    rl:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, -R)
    rl:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, R)
    rl:SetWidth(1)
    shadeLine(tl, "HORIZONTAL", cc.tl, cc.tr)
    shadeLine(bl, "HORIZONTAL", cc.bl, cc.br)
    shadeLine(ll, "VERTICAL", cc.bl, cc.tl)
    shadeLine(rl, "VERTICAL", cc.br, cc.tr)
  end

  -- The fill is shaded per piece, each with its own slice of the bottom-to-top gradient
  -- o.orient = "HORIZONTAL": bottom = the left colour, top = the right one (a selection fading out)
  local HORIZ = o.orient == "HORIZONTAL"
  function box:Layout()
    local H = ((HORIZ and f:GetWidth() or f:GetHeight()) or 0) - 2 * I
    if not H or H < 2 * R then H = 2 * R end
    local a, b = R / H, (H - R) / H
    local lo, hi = o.bottom, o.top or o.bottom
    local orient = HORIZ and "HORIZONTAL" or "VERTICAL"
    local function shade(t, from, to, file)
      UI.Gradient(t, orient, lerp(lo, hi, from), lerp(lo, hi, to), file)
      if twins[t] then UI.Gradient(twins[t], orient, lerp(lo, hi, from), lerp(lo, hi, to), file) end
    end
    for k, t in pairs(c) do
      local file = box.round[k] and (UI.ART .. "Shapes\\round-corner") or nil
      if HORIZ then
        if k == "tl" or k == "bl" then shade(t, 0, a, file) else shade(t, b, 1, file) end
      elseif k == "tl" or k == "tr" then shade(t, b, 1, file) else shade(t, 0, a, file) end
      if file then both(t, "SetTexCoord", unpack(CORNERS[k])) else both(t, "SetTexCoord", 0, 1, 0, 1) end
    end
    if HORIZ then
      shade(top, a, b)
      shade(mid, 0, 1)
      shade(bot, a, b)
    else
      shade(top, b, 1)
      shade(mid, a, b)
      shade(bot, 0, a)
    end
  end
  function box:SetCorners(tl, tr, bl, br)
    box.round = { tl = tl and true or false, tr = tr and true or false, bl = bl and true or false, br = br and true or false }
    box:Layout()
  end
  function box:SetAlpha(v)
    for _, t in ipairs(all) do t:SetAlpha(v) end
  end
  function box:SetShown(on)
    for _, t in ipairs(all) do t:SetShown(on) end
    if CL then for _, w in pairs(twins) do CL.Want(w, on) end end
  end
  function box:Show() box:SetShown(true) end
  function box:Hide() box:SetShown(false) end
  f:HookScript("OnSizeChanged", function() box:Layout() end)
  box:Layout()
  return box
end

-- A row's or card's hover (1.4.0, Dukul: rounded like everything else, one strength for every row).
-- Not the HIGHLIGHT layer: that goes out when the mouse moves onto a button in the row (Dukul: Delete
-- took the row's highlight away). Shown on the row's OnEnter and kept while the mouse is anywhere
-- over the row, checked each frame only while it is shown. o = { radius (6), inset (0), color }
UI.ROW_HOVER = { 1, 1, 1, 0.07 }
-- A row's selected look, rounded as the hover (1.4.0, Dukul). o = { color, right (fades to it
-- left to right), radius (6) }. Has SetShown / Show / Hide like a texture.
function UI.SelBox(f, o)
  o = o or {}
  return UI.RoundBox(f, { radius = o.radius or 6, layer = "BACKGROUND", sub = 2, unlit = true,
    bottom = o.color or { 1, 0.82, 0, 0.2 }, top = o.right, orient = o.right and "HORIZONTAL" or nil })
end
function UI.HoverBox(f, o)
  o = o or {}
  local box = UI.RoundBox(f, { radius = o.radius or 6, inset = o.inset, layer = "BACKGROUND", sub = 3,
    unlit = true, bottom = o.color or UI.ROW_HOVER })
  local shownNow = false
  box:SetShown(false)
  local watch = CreateFrame("Frame", nil, f)
  local function check()
    local on = f:IsVisible() and f:IsMouseOver() and true or false
    if on ~= shownNow then
      shownNow = on
      box:SetShown(on)
    end
    if not on then watch:SetScript("OnUpdate", nil) end
  end
  local function enter()
    check()
    watch:SetScript("OnUpdate", check)
  end
  f:HookScript("OnEnter", enter)
  -- The mouse may come in straight onto a button in the row: its children (made after this) too
  C_Timer.After(0, function()
    for _, c in ipairs({ f:GetChildren() }) do
      if c ~= watch and c.HookScript and c.IsMouseEnabled and c:IsMouseEnabled() then c:HookScript("OnEnter", enter) end
    end
  end)
  f:HookScript("OnHide", function()
    shownNow = false
    box:SetShown(false)
    watch:SetScript("OnUpdate", nil)
  end)
  return box
end

-- Back button: round, in the buttons' normal look (dark, gold edge) with our gold chevron
-- pointing left (Dukul). o = { tip, tipSub, onClick }. Same size rules as UI.IconButton.
function UI.BackButton(parent, size, o)
  o = o or {}
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(size, size)
  local R = math.min(12, math.floor(size / 2))
  UI.RoundBox(b, { radius = R, bottom = { 0.09, 0.06, 0.03, 0.92 }, top = { 0.26, 0.19, 0.1, 0.92 },
    border = { 1, 0.82, 0, 0.75 }, sweep = true })
  local hover = UI.RoundBox(b, { radius = R, layer = "ARTWORK", unlit = true, bottom = { 1, 1, 1, 0.03 }, top = { 1, 1, 1, 0.14 } })
  hover:SetShown(false)
  local arrow = b:CreateTexture(nil, "OVERLAY")
  arrow:SetSize(size - 8, size - 8)
  arrow:SetPoint("CENTER", -1, 0)
  arrow:SetTexture(UI.ART .. "Buttons\\chevron")
  arrow:SetVertexColor(1, 0.82, 0)
  arrow:SetRotation(math.pi)
  b:SetScript("OnMouseDown", function() arrow:SetPoint("CENTER", 0, -1) end)
  b:SetScript("OnMouseUp", function() arrow:SetPoint("CENTER", -1, 0) end)
  b:SetScript("OnEnter", function(self)
    hover:SetShown(true)
    if o.tip then
      GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
      GameTooltip:AddLine(o.tip, 1, 1, 1)
      if o.tipSub then GameTooltip:AddLine(o.tipSub, 0.78, 0.78, 0.78, true) end
      GameTooltip:Show()
    end
  end)
  b:SetScript("OnLeave", function(self)
    hover:SetShown(false)
    arrow:SetPoint("CENTER", -1, 0)
    if GameTooltip:IsOwned(self) then GameTooltip:Hide() end
  end)
  if o.onClick then b:SetScript("OnClick", function(self, mb) ns.Safe(o.onClick, "back", self, mb) end) end
  return b
end

-- Card: a rounded, softly shaded box with a faint gold edge (the Settings pages' look), placed on
-- host at host's own frame level, so everything in host's child frames draws over it.
-- Returns the card frame.
function UI.Card(host, x, y, w, h)
  local c = CreateFrame("Frame", nil, host)
  c:SetPoint("TOPLEFT", host, "TOPLEFT", x, y)
  c:SetSize(w, h)
  c:SetFrameLevel(host:GetFrameLevel())
  UI.RoundBox(c, { radius = 10, bottom = { 0, 0, 0, 0.45 }, top = { 0.2, 0.15, 0.09, 0.4 },
    border = { 1, 0.82, 0, 0.22 } })
  return c
end

-- Now dot -------------------------------------------------------------------------------------
-- A small round light for what is true where you stand right now (1.3.2, Dukul): above the time /
-- weather / inside choice in simple Places, after a When label and on a Where row in the Look editor.
-- Not the "picked" fill: a dot with a dark edge above the choice. Darker at the bottom (Dukul, 1.3.2:
-- green = in effect, red = off, orange = true here; gradient, green, white and blue were tried then).
-- Hover: "In effect where you are right now". (A slow pulse in the middle was tried and dropped,
-- Dukul: not visible, not needed.)
-- 1.3.3 trial (Dukul: "two states, let's use our colors"): Duskfall gold for true here, blue for
-- has a setting. Orange (NOW_LO_ORANGE / NOW_HI_ORANGE) comes back if gold does not mesh.
-- UI.NowDot(parent, size) -> frame (hidden; :SetShown)
local NOW_LO_ORANGE, NOW_HI_ORANGE = { 0.95, 0.42, 0.05 }, { 1, 0.68, 0.22 }   -- luacheck: ignore
local NOW_LO, NOW_HI = { 0.85, 0.58, 0.05 }, { 1, 0.86, 0.3 }
UI.NOW_TIP_COLOR = "|cff40ff40"
UI.SET_BLUE, UI.SET_TIP_COLOR = { 0.3, 0.42, 0.95 }, "|cff7f9cff"   -- "has a setting here" (1.3.3)
local function paintNow(d)
  local lo, hi = NOW_LO, NOW_HI
  local file = UI.ART .. "Shapes\\dot"
  UI.Gradient(d.core, "VERTICAL", lo, hi, file)
  UI.Gradient(d.halo, "VERTICAL", { lo[1], lo[2], lo[3], 0.25 }, { hi[1], hi[2], hi[3], 0.25 }, file)
end
-- Size 5 (Dukul: 7 with a wide halo looked too big): a 1 px dark edge and a faint glow just around it.
function UI.NowDot(parent, size)
  size = size or 5
  local d = CreateFrame("Frame", nil, parent)
  d:SetSize(size + 6, size + 6)
  d.halo = d:CreateTexture(nil, "ARTWORK", nil, 0)
  d.halo:SetSize(size * 1.8, size * 1.8)
  d.halo:SetPoint("CENTER")
  d.halo:SetBlendMode("ADD")
  d.rim = d:CreateTexture(nil, "ARTWORK", nil, 1)   -- dark edge: stands out on gold and on slate
  d.rim:SetTexture(UI.ART .. "Shapes\\dot")
  d.rim:SetVertexColor(0, 0, 0, 0.6)
  d.rim:SetSize(size + 1, size + 1)
  d.rim:SetPoint("CENTER")
  d.core = d:CreateTexture(nil, "ARTWORK", nil, 2)
  d.core:SetSize(size, size)
  d.core:SetPoint("CENTER")
  paintNow(d)
  d.now, d.set = true, false
  -- What the dot says (1.3.3, Dukul's sketch): now = true where you stand (gold, dark edge);
  -- set = that choice already has a setting here (a blue dot alone, or a blue ring round the gold
  -- when both). One dot in one spot, so the rows' gaps never hold two.
  function d:SetState(now, set)
    self.now, self.set = now and true or false, set and true or false
    if self.now then
      paintNow(self)
      self.core:SetSize(size, size)
      self.halo:Show()
      if self.set then
        self.rim:SetVertexColor(UI.RING_BLUE[1], UI.RING_BLUE[2], UI.RING_BLUE[3], 1)
        self.rim:SetSize(size + 3, size + 3)
      else
        self.rim:SetVertexColor(0, 0, 0, 0.6)
        self.rim:SetSize(size + 1, size + 1)
      end
    else
      -- Set only: the gold dot's size and glow, in blue with a lighter blue edge (Dukul, 1.3.3 trial)
      local b = UI.SET_BLUE
      local file = UI.ART .. "Shapes\\dot"
      UI.Gradient(self.core, "VERTICAL", { b[1] * 0.7, b[2] * 0.7, b[3] * 0.8 }, { b[1] * 1.2, b[2] * 1.2, 1 }, file)
      UI.Gradient(self.halo, "VERTICAL", { b[1], b[2], b[3], 0.25 }, { b[1], b[2], b[3], 0.25 }, file)
      self.core:SetSize(size, size)
      self.halo:Show()
      self.rim:SetVertexColor(UI.RING_BLUE[1], UI.RING_BLUE[2], UI.RING_BLUE[3], 1)
      self.rim:SetSize(size + 1, size + 1)
    end
    self:SetShown(self.now or self.set)
  end
  d:EnableMouse(true)
  d:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    if self.now then GameTooltip:AddLine(UI.NOW_TIP_COLOR .. ns.L["NOW_HERE"] .. "|r", 1, 1, 1, true) end
    if self.set then GameTooltip:AddLine(UI.SET_TIP_COLOR .. ns.L["SET_HERE"] .. "|r", 1, 1, 1, true) end
    GameTooltip:Show()
  end)
  d:SetScript("OnLeave", function(self) if GameTooltip:IsOwned(self) then GameTooltip:Hide() end end)
  d:Hide()
  return d
end
-- Segmented control ----------------------------------------------------------------------------
--   [ Canals | Undercity | Everywhere ]
-- A row of joined buttons, one of them picked (as macOS). Widths follow the texts.
-- o = { items = fn() -> { { value, text, icon, tip }, ... }, get = fn() -> value, set = fn(value),
--       height, now = fn() -> value or { value = true }, saved = fn(value) -> has a setting }. Returns a frame with :Refresh() (reads items and value again), :SetEnabled(on).
-- Items: { key, label, icon, tip, iconOnly }. iconOnly (1.3.2, Dukul): only the icon shows (20 px), and
-- the label becomes the tooltip's title (Time and Weather in simple Places). Art for it: 32 x 32,
-- about 1:1 on screen (Dukul: 128 shrunk to 18 px looked blurred).
local ICON_ONLY_W = 28
function UI.Segmented(parent, width, o)
  local H = o.height or 24
  local f = CreateFrame("Frame", nil, parent)
  f:SetSize(width, H)
  UI.RoundBox(f, { radius = 7, sub = 2, bottom = { 0, 0, 0, 0.6 }, top = { 0.14, 0.11, 0.07, 0.6 },
    border = { 1, 0.82, 0, 0.6 }, sweep = true })   -- gold to blue, as the window (Dukul, 1.3.0)
  local buttons, items = {}, {}
  local enabled = true

  local function button(i)
    local b = CreateFrame("Button", nil, f)
    -- The picked look, inside the frame line; only the outer ends of the row are rounded
    local inner = CreateFrame("Frame", nil, b)
    inner:SetPoint("TOPLEFT", b, "TOPLEFT", 1, -1)
    inner:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -1, 1)
    b.pick = UI.RoundBox(inner, { radius = 6, sub = 4, bottom = { 0.5, 0.33, 0.05, 0.95 }, top = { 0.93, 0.72, 0.24, 0.95 } })
    b.hover = UI.HoverBox(b, { inset = 1 })   -- rounded at the row's outer ends only, as the pick
    b.sep = b:CreateTexture(nil, "BORDER")
    b.sep:SetColorTexture(1, 0.82, 0, 0.3)
    b.sep:SetPoint("TOPLEFT", b, "TOPLEFT", 0, -3)
    b.sep:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 0, 3)
    b.sep:SetWidth(1)
    local top = CreateFrame("Frame", nil, b)
    top:SetAllPoints(b)
    top:SetFrameLevel(inner:GetFrameLevel() + 2)
    b.text = top:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.text:SetWordWrap(false)
    b.icon = top:CreateTexture(nil, "OVERLAY")
    b.icon:SetSize(14, 14)
    b:SetScript("OnClick", function(self)
      local it = items[self.index]
      if it and it[1] ~= o.get() then ns.Safe(o.set, "segment", it[1]) end
      f:Refresh()
    end)
    b:SetScript("OnEnter", function(self)
      local it = items[self.index]
      local shown = self.nowDot:IsShown()
      local now, set = shown and self.nowDot.now, shown and self.nowDot.set
      if not it or not (it[4] or it[5] or shown or self.text:IsTruncated()) then return end
      GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
      GameTooltip:AddLine(it[2], 1, 1, 1)
      if it[4] then GameTooltip:AddLine(it[4], 0.8, 0.8, 0.8, true) end
      if now then GameTooltip:AddLine(UI.NOW_TIP_COLOR .. ns.L["NOW_HERE"] .. "|r", 1, 1, 1, true) end
      if set then GameTooltip:AddLine(UI.SET_TIP_COLOR .. ns.L["SET_HERE"] .. "|r", 1, 1, 1, true) end
      GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function(self) if GameTooltip:IsOwned(self) then GameTooltip:Hide() end end)
    -- What is true where you stand (o.now): a dot just above the choice, in the gap between the rows
    b.nowDot = UI.NowDot(f)
    b.nowDot:SetFrameLevel(f:GetFrameLevel() + 6)
    b.nowDot:SetPoint("CENTER", b, "TOP", 0, 8)
    b.nowDot.owner = b
    buttons[i] = b
    return b
  end

  -- Room a choice needs besides its text
  local function pad(it)
    if it[5] then return ICON_ONLY_W end
    return 22 + (it[3] and 17 or 0)
  end

  function f:Refresh()
    items = o.items() or {}
    local cur = o.get()
    local now = o.now and o.now()
    if type(now) ~= "table" then now = now and { [now] = true } or {} end
    -- Each choice gets room by the length of its label; when the labels need more than the row has
    -- (long translations), they all get a smaller font first, down to FIT_MIN (then "...")
    local need, total, textW, fixed = {}, 0, 0, 0
    local font, base, flags
    for i, it in ipairs(items) do
      local b = buttons[i] or button(i)
      b.index = i
      if not font then font, base, flags = GameFontHighlightSmall:GetFont() end
      b.text:SetFont(font, base, flags or "")
      b.text:SetText(it[5] and "" or it[2])
      need[i] = it[5] and 0 or b.text:GetUnboundedStringWidth()
      textW = textW + need[i]
      fixed = fixed + pad(it)
    end
    local scale = 1
    if textW + fixed > width and textW > 0 then scale = math.max(FIT_MIN, (width - fixed) / textW) end
    local size = base and math.floor(base * scale * 2) / 2
    for i, it in ipairs(items) do
      if scale < 1 then buttons[i].text:SetFont(font, size, flags or "") end
      need[i] = need[i] * scale + pad(it)
      total = total + need[i]
    end
    local x = 0
    for i, it in ipairs(items) do
      local b = buttons[i]
      local w = math.floor(need[i] * width / math.max(1, total) + 0.5)
      if i == #items then w = width - x end
      b:ClearAllPoints()
      b:SetPoint("TOPLEFT", f, "TOPLEFT", x, 0)
      b:SetSize(w, H)
      x = x + w
      -- No divider next to the picked choice: its gold edge is the divider (Dukul)
      local prevPicked = i > 1 and items[i - 1][1] == cur
      b.sep:SetShown(i > 1 and it[1] ~= cur and not prevPicked)
      b.icon:SetShown(it[3] ~= nil)
      -- Smoothed shrinking (mipmaps): small icons from bigger art stay clean, not pixelated (Dukul)
      if it[3] and not pcall(b.icon.SetTexture, b.icon, it[3], nil, nil, "TRILINEAR") then b.icon:SetTexture(it[3]) end
      b.text:ClearAllPoints()
      b.icon:ClearAllPoints()
      if it[5] then
        b.icon:SetSize(20, 20)   -- the row is 24 tall: 2 px clear above and below
        b.icon:SetPoint("CENTER", b, "CENTER", 0, 0)
        b.text:SetPoint("CENTER", b, "CENTER", 0, 0)
        b.text:SetWidth(1)
      else
        b.icon:SetSize(14, 14)
        b.icon:SetPoint("RIGHT", b.text, "LEFT", -3, 0)
        b.text:SetPoint("CENTER", b, "CENTER", it[3] and 8 or 0, 0)
        b.text:SetWidth(math.max(10, w - 10 - (it[3] and 17 or 0)))
      end
      local on = it[1] == cur
      local first, last = i == 1, i == #items
      b.pick:SetCorners(first, last, first, last)
      b.hover:SetCorners(first, last, first, last)
      b.pick:SetShown(on)
      -- Dark on the gold, without the drop shadow (it smeared the letters, Dukul)
      if on then
        b.text:SetTextColor(0.14, 0.08, 0)
        b.text:SetShadowOffset(0, 0)
      else
        b.text:SetTextColor(1, 0.82, 0)
        b.text:SetShadowOffset(1, -1)
      end
      b:SetEnabled(enabled)
      -- o.saved(value) (1.3.3): that choice already has a setting; the same dot says it
      b.nowDot:SetState(now[it[1]], o.saved and o.saved(it[1]))
      b:Show()
    end
    for i = #items + 1, #buttons do
      buttons[i]:Hide()
      buttons[i].nowDot:Hide()
    end
    f:SetAlpha(enabled and 1 or 0.4)
  end
  function f:SetEnabled(on)
    enabled = on and true or false
    f:Refresh()
  end
  return f
end

-- The colours of each channel's slider track: dark to light, as the value works on the picture.
UI.CHANNEL_GRADIENT = {
  gamma = { from = { 0.05, 0.05, 0.09 }, to = { 0.96, 0.93, 0.82 } },
  brightness = { from = { 0.13, 0.1, 0.07 }, to = { 1, 0.93, 0.66 } },
  contrast = { from = { 0.4, 0.4, 0.43 }, to = { 0.96, 0.56, 0.16 } },
  bloom = { from = { 0.2, 0.18, 0.26 }, to = { 1, 0.87, 0.56 } },
}

-- Light slider ---------------------------------------------------------------------------------
--   Gamma      [ dark ======|=====O====== light ]    +0.10
-- Simple mode's slider: the track is a gradient (what the value does to the picture), the mark in
-- the middle is 0 ("no change"), a line under the track runs from the mark to the thumb: gold above
-- the mark, Duskfall blue below it, fading out towards the mark (Dukul, 2026-11-27).
-- Right-click puts it back to 0. The range should be symmetric around 0.
-- o = { label, min, max, step, from = { r, g, b }, to = { r, g, b }, get = fn() -> v,
--       mid = the mark's value (default 0), labelW / valueW = column widths (0 = none),
--       set = fn(v), fmt = fn(v) -> text, tip, lineH = height of the middle mark (the row
--       spacing joins stacked sliders' marks into one line), steppers = true for < > buttons at
--       the ends (one step each; Advanced and Settings, Dukul) }. :Refresh(), :SetEnabled(on),
--       :SetRange(min, max, mid), :SetValue(v, silent), :GetValue().
-- A slider stepper arrow on its own (1.4.0, Dukul): the game's Minimal slider arrow, greyed and
-- tinted (blue < and gold > on our sliders), a text < > where the atlas is missing; 1 px in while
-- pressed. UI.LightSlider's steppers and Strength here on Simple Places. dir < 0 = left.
-- The caller sets the point and OnClick.
function UI.StepArrow(parent, dir, tint, w)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(w or 16, 18)
  local atlas = dir < 0 and "Minimal_SliderBar_Button_Left" or "Minimal_SliderBar_Button_Right"
  local has = C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(atlas)
  local t = b:CreateTexture(nil, "ARTWORK")
  t:SetPoint("CENTER")
  if has then
    t:SetAtlas(atlas, true)
    if tint then t:SetDesaturated(true) t:SetVertexColor(tint[1], tint[2], tint[3]) end
  else
    t:Hide()
    local fs = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    fs:SetPoint("CENTER")
    fs:SetText(dir < 0 and "<" or ">")   --noloc
    if tint then fs:SetTextColor(tint[1], tint[2], tint[3]) end
  end
  local hl = b:CreateTexture(nil, "HIGHLIGHT")
  hl:SetAllPoints(t)
  if has then hl:SetAtlas(atlas) hl:SetBlendMode("ADD") hl:SetAlpha(0.4) end
  b:SetScript("OnMouseDown", function() t:SetPoint("CENTER", 1, -1) end)
  b:SetScript("OnMouseUp", function() t:SetPoint("CENTER", 0, 0) end)
  return b
end

function UI.LightSlider(parent, width, o)
  local LABEL_W, VALUE_W, H = o.labelW or 84, o.valueW or 96, 30
  local MID = o.mid or 0      -- the mark: "no change" (0) or, for fixed values, the game default
  local INSET   -- half the thumb width, set once the thumb is known
  local h = CreateFrame("Frame", nil, parent)
  h:SetSize(width, H)
  local lbl = UI.Label(h, o.label, "GameFontNormal")
  lbl:SetPoint("LEFT", h, "LEFT", 0, 0)
  lbl:SetWidth(LABEL_W)
  -- A long translated name (French "Flou lumineux") gets a smaller font, then two lines
  if LABEL_W > 0 and o.label then
    lbl:SetWordWrap(false)
    local _, base = lbl:GetFont()
    if UI.FitText(lbl, LABEL_W - 8, base) then
      lbl:SetWordWrap(true)
      if lbl.SetMaxLines then lbl:SetMaxLines(2) end
    end
  end
  -- o.icon (1.4.0, Dukul): the value's icon instead of its name (UI.IconLabel; hover: name and tip)
  if o.icon then
    lbl:Hide()
    h.icon = UI.IconLabel(h, o.icon, 20, o.label, o.tip)
    h.icon:SetPoint("LEFT", h, "LEFT", 2, 0)
  end
  local val = UI.Label(h, "", "GameFontHighlight")
  val:SetPoint("RIGHT", h, "RIGHT", 0, 0)
  val:SetWidth(VALUE_W)
  -- o.sub = fn(v) -> text: a small grey second line under the value (Dukul, 1.3.2: simple Places puts
  -- the change "(+0.20)" there, so the value column is narrow and the track long). The value moves
  -- up while the line has text.
  local sub
  if o.sub then
    sub = UI.Label(h, "", "GameFontDisableSmall")
    sub:SetPoint("TOPLEFT", val, "BOTTOMLEFT", 0, -1)
    sub:SetWidth(VALUE_W)
  end
  val:SetJustifyH("LEFT")   -- right next to the track, so the track can be long (Dukul)
  if VALUE_W == 0 then val:Hide() end
  if LABEL_W == 0 then lbl:Hide() end   -- no label column: the name would sit under the track
  if o.tip then
    local hot = CreateFrame("Frame", nil, h)
    hot:SetPoint("LEFT", h, "LEFT", 0, 0)
    hot:SetSize(LABEL_W, H)
    hot:EnableMouse(true)
    tooltip(hot, o.label, o.tip .. "\n\n" .. L["W_RCLICK_MID"])
  end

  local STEP_W = o.steppers and 16 or 0
  local sl = CreateFrame("Slider", nil, h)
  sl:SetPoint("LEFT", h, "LEFT", (LABEL_W > 0 and LABEL_W - 6 or 0) + STEP_W, 0)
  sl:SetPoint("RIGHT", h, "RIGHT", -VALUE_W + 2 - STEP_W, 0)
  sl:SetHeight(H)
  sl:SetOrientation("HORIZONTAL")
  sl:SetMinMaxValues(o.min, o.max)
  sl:SetValueStep(o.step)
  pcall(sl.SetObeyStepOnDrag, sl, true)
  sl:EnableMouse(true)
  pcall(sl.EnableMouseWheel, sl, false)
  -- Duskfall's own gold diamond (Assets/diamond: gem facets lit from the top left). The slider
  -- moves its thumb to a layer of its choosing, so the layer is set again afterwards: on top of
  -- the middle line (Dukul)
  local thumb = sl:CreateTexture(nil, "OVERLAY", nil, 7)
  thumb:SetTexture(UI.ART .. "Shapes\\diamond")
  thumb:SetSize(22, 22)
  sl:SetThumbTexture(thumb)
  thumb:SetDrawLayer("OVERLAY", 7)
  -- The cursor light catches the diamond (UI/CursorLight.lua); it follows the thumb
  if ns.CursorLight then
    local lit = ns.CursorLight.NewTwin(sl, "OVERLAY", 7, "edge")
    lit:SetAllPoints(thumb)
    lit:SetTexture(UI.ART .. "Shapes\\diamond")
  end
  -- The thumb's centre travels from half its width to the other end minus that: the track too
  INSET = 11

  -- Rounded ends (Dukul, 2026-11-28): half circles (Shapes/dot cut in half) in the end colours, just
  -- outside the straight part, so the track keeps its length and the well stays 2 px around it
  local DOT = UI.ART .. "Shapes\\dot"
  local function cap(rel, side, w, hgt, layer, sub, y0, y1)
    local t = sl:CreateTexture(nil, layer, nil, sub)
    t:SetTexture(DOT)
    t:SetSize(w, hgt)
    if side == "LEFT" then
      t:SetPoint("TOPRIGHT", rel, "TOPLEFT", 0, 0)
      t:SetTexCoord(0, 0.5, y0 or 0, y1 or 1)
    else
      t:SetPoint("TOPLEFT", rel, "TOPRIGHT", 0, 0)
      t:SetTexCoord(0.5, 1, y0 or 0, y1 or 1)
    end
    return t
  end
  local well = sl:CreateTexture(nil, "BACKGROUND")
  well:SetPoint("LEFT", sl, "LEFT", INSET, 0)
  well:SetPoint("RIGHT", sl, "RIGHT", -INSET, 0)
  well:SetHeight(12)
  well:SetColorTexture(0, 0, 0, 0.85)
  for _, side in ipairs({ "LEFT", "RIGHT" }) do
    cap(well, side, 6, 12, "BACKGROUND", 0):SetVertexColor(0, 0, 0, 0.85)
  end
  local track = sl:CreateTexture(nil, "ARTWORK")
  track:SetPoint("LEFT", sl, "LEFT", INSET, 0)
  track:SetPoint("RIGHT", sl, "RIGHT", -INSET, 0)
  track:SetHeight(8)
  UI.Gradient(track, "HORIZONTAL", o.from, o.to)
  local capL, capR = cap(track, "LEFT", 4, 8, "ARTWORK", 0), cap(track, "RIGHT", 4, 8, "ARTWORK", 0)
  capL:SetVertexColor(o.from[1], o.from[2], o.from[3])
  capR:SetVertexColor(o.to[1], o.to[2], o.to[3])
  if ns.CursorLight then
    local lit = ns.CursorLight.NewTwin(sl, "ARTWORK", 1, "fill")
    lit:SetAllPoints(track)
    UI.Gradient(lit, "HORIZONTAL", o.from, o.to)
    ns.CursorLight.Copy(capL, "fill", sl)
    ns.CursorLight.Copy(capR, "fill", sl)
  end
  local shine = sl:CreateTexture(nil, "ARTWORK", nil, 2)
  shine:SetPoint("TOPLEFT", track, "TOPLEFT", 0, 0)
  shine:SetPoint("TOPRIGHT", track, "TOPRIGHT", 0, 0)
  shine:SetHeight(4)
  UI.Gradient(shine, "VERTICAL", { 1, 1, 1, 0 }, { 1, 1, 1, 0.3 })
  -- The shine over the caps' top halves too
  for _, side in ipairs({ "LEFT", "RIGHT" }) do
    local s = cap(shine, side, 4, 4, "ARTWORK", 2, 0, 0.5)
    UI.Gradient(s, "VERTICAL", { 1, 1, 1, 0 }, { 1, 1, 1, 0.3 }, DOT)
    s:SetTexCoord(side == "LEFT" and 0 or 0.5, side == "LEFT" and 0.5 or 1, 0, 0.5)
  end
  local mark = sl:CreateTexture(nil, "ARTWORK", nil, 5)
  mark:SetColorTexture(1, 0.86, 0.55, 0.4)
  mark:SetSize(2, o.lineH or 16)
  local fill = sl:CreateTexture(nil, "ARTWORK", nil, 3)
  fill:SetHeight(2)
  local FILL_UP = { 1, 0.82, 0 }
  local FILL_DOWN = UI.RING_BLUE
  local FILL_A, FILL_A0 = 0.85, 0.12   -- at the thumb, at the mark
  local fillDir   -- "up" / "down": the gradient is set again only when the side changes
  local function paintFill(dir)
    if dir == fillDir then return end
    fillDir = dir
    local c = dir == "up" and FILL_UP or FILL_DOWN
    local strong, faint = { c[1], c[2], c[3], FILL_A }, { c[1], c[2], c[3], FILL_A0 }
    -- Left to right: above the mark the thumb is on the right, below it on the left
    if dir == "up" then UI.Gradient(fill, "HORIZONTAL", faint, strong)
    else UI.Gradient(fill, "HORIZONTAL", strong, faint) end
  end

  local cur, muted = 0, false
  local function snap(v) return math.floor(v / o.step + 0.5) * o.step end
  local function xOf(v)
    local w = sl:GetWidth() - 2 * INSET
    return INSET + (v - o.min) / (o.max - o.min) * w
  end
  local function show()
    local zero = math.abs(cur - MID) < o.step / 2
    if zero then val:SetText(o.zero and o.zero() or ("|cff9d9d9d" .. L["W_NO_CHANGE"] .. "|r"))
    else val:SetText(o.fmt and o.fmt(cur) or tostring(cur)) end
    if sub then
      local t = (not zero) and o.sub(cur) or ""
      sub:SetText(t)
      val:ClearAllPoints()
      val:SetPoint("RIGHT", h, "RIGHT", 0, t ~= "" and 6 or 0)
    end
    local x0, x1 = xOf(MID), xOf(cur)
    mark:ClearAllPoints()
    mark:SetPoint("CENTER", sl, "LEFT", x0, 0)
    fill:ClearAllPoints()
    if math.abs(x1 - x0) < 1 then
      fill:Hide()
    else
      paintFill(x1 > x0 and "up" or "down")
      fill:SetPoint("TOPLEFT", sl, "LEFT", math.min(x0, x1), -6)
      fill:SetWidth(math.abs(x1 - x0))
      fill:Show()
    end
  end
  sl:SetScript("OnValueChanged", function(_, v)
    v = snap(v)
    if math.abs(v - cur) < o.step / 2 then return end
    cur = v
    show()
    if not muted then ns.Safe(o.set, "slider", v) end
  end)
  -- Hover (1.4.0, Siveon: the arrows lit up, the middle did not): the diamond brightens and the
  -- track glows faintly while the mouse is on the slider or drags it
  local thumbHot = sl:CreateTexture(nil, "OVERLAY", nil, 7)
  thumbHot:SetAllPoints(thumb)
  thumbHot:SetTexture(UI.ART .. "Shapes\\diamond")
  thumbHot:SetBlendMode("ADD")
  thumbHot:SetAlpha(0.45)
  local trackHot = sl:CreateTexture(nil, "ARTWORK", nil, 4)
  trackHot:SetAllPoints(track)
  trackHot:SetColorTexture(1, 0.9, 0.6, 0.14)
  trackHot:SetBlendMode("ADD")
  -- and over the rounded ends (Dukul's screenshot: the caps stayed dark)
  local hotCaps = {}
  for _, side in ipairs({ "LEFT", "RIGHT" }) do
    local c = cap(trackHot, side, 4, 8, "ARTWORK", 4)
    c:SetVertexColor(1, 0.9, 0.6, 0.14)
    c:SetBlendMode("ADD")
    hotCaps[#hotCaps + 1] = c
  end
  local dragging = false
  local function hot()
    local on = sl:IsEnabled() and (dragging or sl:IsMouseOver())
    thumbHot:SetShown(on)
    trackHot:SetShown(on)
    for _, c in ipairs(hotCaps) do c:SetShown(on) end
  end
  hot()
  sl:SetScript("OnEnter", hot)
  sl:SetScript("OnLeave", hot)
  sl:SetScript("OnMouseDown", function(_, button)
    if button == "LeftButton" then dragging = true end
    hot()
  end)
  sl:SetScript("OnMouseUp", function(self, button)
    dragging = false
    hot()
    if button == "RightButton" and self:IsEnabled() then self:SetValue(MID) end
  end)
  sl:SetScript("OnSizeChanged", show)

  -- Steppers: the game's own slider arrows (atlas), "<" ">" where the atlas is missing
  local steppers = {}
  if o.steppers then
    local function stepper(dir)
      -- o.stepColors = { left, right }: the arrows greyed, then tinted (blue < and gold >)
      local b = UI.StepArrow(h, dir, o.stepColors and o.stepColors[dir < 0 and 1 or 2], STEP_W)
      if dir < 0 then b:SetPoint("RIGHT", sl, "LEFT", 1, 0) else b:SetPoint("LEFT", sl, "RIGHT", -1, 0) end
      b:SetScript("OnClick", function()
        if not sl:IsEnabled() then return end
        local lo, hi = sl:GetMinMaxValues()
        sl:SetValue(math.max(lo, math.min(hi, cur + dir * o.step)))
      end)
      steppers[#steppers + 1] = b
    end
    stepper(-1)
    stepper(1)
  end

  local function setValue(v, silent)
    v = tonumber(v) or 0
    muted = silent and true or false
    sl:SetValue(v)
    muted = false
    cur = v
    show()
  end
  function h:Refresh() setValue(o.get(), true) end
  function h:SetValue(v, silent) setValue(v, silent) end
  function h:GetValue() return cur end
  function h:SetRange(lo, hi, mid)
    o.min, o.max = lo, hi
    if mid ~= nil then MID = mid end
    muted = true
    sl:SetMinMaxValues(lo, hi)
    muted = false
    show()
  end
  function h:SetEnabled(on)
    pcall(sl.SetEnabled, sl, on and true or false)
    sl:EnableMouse(on and true or false)
    for _, b in ipairs(steppers) do b:SetEnabled(on and true or false) end
    h:SetAlpha(on and 1 or 0.45)
  end
  -- Looks off but still takes the mouse (1.4.1, Dukul: the editor's sliders switch their value on at
  -- the first drag, track click or arrow click; o.set is called as usual). The wheel was never on.
  function h:SetDimmed(dim)
    pcall(sl.SetEnabled, sl, true)
    sl:EnableMouse(true)
    for _, b in ipairs(steppers) do b:SetEnabled(true) end
    h:SetAlpha(dim and 0.45 or 1)
  end
  h:Refresh()
  return h
end

-- Clear X, search box, help icon ----------------------------------------------------------------
-- The round clear / remove X (1.3.2, Dukul: the last borrowed art, BigNoteBox's red X, did not fit):
-- the title bar's round button with its X (Close), quiet and grey at rest like the help "?", its
-- colours back while the mouse is on it. Search boxes, the Look editor's Where rows, simple Styles.
-- Callers may still SetScript("OnClick") on it.
local CLEAR_REST = 0.55
function UI.ClearX(parent, size, onClick, tip, tipSub)
  local btn = UI.TitleButton(parent, size, "x", { tip = tip, tipSub = tipSub, onClick = onClick })
  local function grey(on)
    for _, r in ipairs({ btn:GetRegions() }) do
      if r.SetDesaturated then r:SetDesaturated(on) end
    end
    btn:SetAlpha(on and CLEAR_REST or 1)
  end
  grey(true)
  btn:HookScript("OnEnter", function() grey(false) end)
  btn:HookScript("OnLeave", function() grey(true) end)
  btn:HookScript("OnHide", function() grey(true) end)
  return btn
end

-- A search box: grey placeholder while empty, the clear X only once something is typed.
-- o = { placeholder, onChange = fn(text), height }. Returns the edit box (:GetText, :SetText).
function UI.SearchBox(parent, width, o)
  local eb = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
  eb:SetSize(width - 6, o.height or 22)
  -- Taller than the template: its 8 px end caps skew when stretched (Dukul), so our own rounded
  -- box instead, covering the frame exactly, and the text moved in off its edge.
  local inset = 0
  if o.height then
    for _, k in ipairs({ "Left", "Middle", "Right" }) do
      local t = eb[k]
      if t and t.Hide then t:Hide() end
    end
    UI.RoundBox(eb, { radius = 6, bottom = { 0, 0, 0, 0.7 }, top = { 0.04, 0.03, 0.02, 0.7 },
      border = { 0.8, 0.72, 0.55, 0.6 } })
    -- Hover (1.4.0, Siveon): a gold edge over the plain one while the mouse is on the box
    local hot = UI.RoundBox(eb, { radius = 6, layer = "BORDER", unlit = true, bottom = { 1, 1, 1, 0.03 },
      border = { 1, 0.82, 0, 0.75 } })
    hot:SetShown(false)
    eb:HookScript("OnEnter", function() hot:SetShown(true) end)
    eb:HookScript("OnLeave", function() hot:SetShown(false) end)
    inset = 9
  end
  eb:SetAutoFocus(false)
  eb:SetTextInsets(inset, o.height and 24 or 22, 0, 0)
  local ph = eb:CreateFontString(nil, "OVERLAY", "GameFontDisable")
  ph:SetPoint("LEFT", eb, "LEFT", inset, 0)
  ph:SetText(o.placeholder or L["PL_SEARCH"])
  local x = UI.ClearX(eb, 16, function()
    eb:SetText("")
    eb:ClearFocus()
  end, L["W_CLEAR"])
  x:SetPoint("RIGHT", eb, "RIGHT", o.height and -7 or -2, 0)
  x:Hide()
  local function sync()
    local t = eb:GetText() or ""
    x:SetShown(t ~= "")
    ph:SetShown(t == "" and not eb:HasFocus())
  end
  eb:SetScript("OnTextChanged", function(self)
    sync()
    if o.onChange then ns.Safe(o.onChange, "search", self:GetText() or "") end
  end)
  eb:SetScript("OnEditFocusGained", sync)
  eb:SetScript("OnEditFocusLost", sync)
  eb:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  eb:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
  sync()
  return eb
end

-- A small, quiet "?" next to a feature: a tooltip on hover, and a click opens that topic in Help
-- (ns.Help.Open). Since 1.3.2 (Dukul) it is the title bar's round "?" (UI.TitleButton), muted at rest
-- and full on hover, in place of BigNoteBox's help art. Defined after UI.TitleButton is (call time).
-- At rest grey and faint, so it never stands out (Dukul); its colours come back on hover.
local HELP_REST = 0.35
-- Icons for the four values and the Simple rows (1.4.0, Dukul's art, Assets/Icons/<key>: gamma,
-- brightness, contrast, bloom, place, time, inside, weather; white, tinted here).
UI.ICONS = UI.ART .. "Icons\\"
-- Inline in text, as tall as the line: "|T...|t", tinted r, g, b (0-1; default light grey)
function UI.IconText(key, r, g, b, size)   -- size: px, or 0 / nil = the text's height
  return string.format("|T%s%s:%d:%d:0:0:64:64:0:64:0:64:%d:%d:%d|t", UI.ICONS, key, size or 0, size or 0,
    math.floor((r or 0.85) * 255), math.floor((g or 0.85) * 255), math.floor((b or 0.85) * 255))
end
-- HDR (1.4.0, Dukul's badge Assets/Icons/hdr: gold on dark, 2:1, drawn as it is). UI.HDROn(): the
-- game's HDR output is on. UI.HDRText(h): the badge in text, h px high.
function UI.HDROn()
  local ok, v = pcall(C_CVar.GetCVar, "HDROutput")   --noloc
  return ok and tonumber(v) ~= nil and tonumber(v) ~= 0
end
function UI.HDRText(h)
  h = h or 12
  return string.format("|T%shdr:%d:%d:0:0:64:64:0:64:16:48|t", UI.ICONS, h, h * 2)
end
-- A place title (1.4.0, Dukul: the part first): the part big, its zone smaller and grey after it.
-- big, small = font strings, big placed by the caller without a right edge; maxW = room for both.
function UI.SetPlaceTitle(big, small, main, zone, maxW)
  big:SetWordWrap(false)
  small:SetWordWrap(false)
  big:SetWidth(0)
  big:SetText(main or "?")
  small:SetText(zone or "")
  local w = math.ceil(big:GetStringWidth())
  if w > maxW then big:SetWidth(maxW) w = maxW end
  small:ClearAllPoints()
  small:SetPoint("BOTTOMLEFT", big, "BOTTOMRIGHT", 8, 2)
  local left = maxW - w - 8
  small:SetShown((zone or "") ~= "" and left >= 30)
  if left >= 30 then small:SetWidth(left) end
end
-- The gradient line between parts of a list: blue at both ends, gold in the middle (as in Places)
function UI.FadeRule(parent)
  local f = CreateFrame("Frame", nil, parent)
  f:SetHeight(1)
  local B = { UI.RING_BLUE[1], UI.RING_BLUE[2], UI.RING_BLUE[3], 0.7 }
  local G = { UI.RING_GOLD[1], UI.RING_GOLD[2], UI.RING_GOLD[3], 0.7 }
  local l = f:CreateTexture(nil, "ARTWORK")
  l:SetPoint("TOPLEFT")
  l:SetPoint("BOTTOMRIGHT", f, "BOTTOM")
  UI.Gradient(l, "HORIZONTAL", B, G)
  local r = f:CreateTexture(nil, "ARTWORK")
  r:SetPoint("TOPLEFT", f, "TOP")
  r:SetPoint("BOTTOMRIGHT")
  UI.Gradient(r, "HORIZONTAL", G, B)
  return f
end
-- What the value icons mean, for a tooltip (1.4.0, Dukul: new players will not know them): one line per
-- value, its icon and name, then what it does; the HDR badge last while HDR is on
function UI.ValueLegend(tt)
  local C, L = ns.Channels, ns.L
  for _, ch in ipairs(C.list) do
    tt:AddLine(UI.IconText(ch.key, 1, 0.82, 0) .. "  " .. ch.label, 1, 0.82, 0)
    local tip = ns.HasL("SP_TIP_" .. ch.key:upper()) and L["SP_TIP_" .. ch.key:upper()]
    if tip then tt:AddLine(tip, 0.75, 0.75, 0.75, true) end
  end
  if UI.HDROn() then tt:AddLine(UI.HDRText(12) .. "  " .. L["HDR_ON_LEGEND"], 1, 0.82, 0, true) end
end
-- A value's short name for value text: its icon (ch.short stays for chat and broker bars)
function UI.ShortIcon(key, r, g, b) return UI.IconText(key, r, g, b) end

-- An icon in place of a label: gold, the name and tip on hover; topic = a Help topic it opens on click
function UI.IconLabel(parent, key, size, title, tip, topic)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(size or 20, size or 20)
  local t = b:CreateTexture(nil, "ARTWORK")
  t:SetAllPoints()
  t:SetTexture(UI.ICONS .. key)
  t:SetVertexColor(1, 0.82, 0)
  b:SetScript("OnEnter", function(self)
    t:SetVertexColor(1, 0.93, 0.55)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine(title or "", 1, 1, 1)
    if tip then GameTooltip:AddLine(tip, 0.8, 0.8, 0.8, true) end
    if topic then GameTooltip:AddLine(L["W_MORE_HELP"], 0.62, 0.71, 1) end
    GameTooltip:Show()
  end)
  b:SetScript("OnLeave", function(self)
    t:SetVertexColor(1, 0.82, 0)
    if GameTooltip:IsOwned(self) then GameTooltip:Hide() end
  end)
  if topic then b:SetScript("OnClick", function() if ns.Help then ns.Help.Open(topic) end end) end
  b.tex = t
  return b
end

-- Right-click menus (1.4.0): every Duskfall menu opens here, the game's own (MenuUtil). A rounded
-- gold-to-blue border laid over it was tried and dropped (Dukul: the game's square background showed
-- around it); a menu of our own (BigNoteBox's) may come later, and then only this changes.
function UI.ContextMenu(owner, gen)
  if not (MenuUtil and MenuUtil.CreateContextMenu) then return nil end
  return MenuUtil.CreateContextMenu(owner, gen)
end

function UI.HelpIcon(parent, topic, title, text)
  local b = UI.TitleButton(parent, 16, "help", { onClick = function() if ns.Help then ns.Help.Open(topic) end end })
  local function grey(on)
    for _, r in ipairs({ b:GetRegions() }) do
      if r.SetDesaturated then r:SetDesaturated(on) end
    end
  end
  b:SetAlpha(HELP_REST)
  grey(true)
  b:HookScript("OnLeave", function() grey(true) end)
  b:HookScript("OnEnter", function(self)
    grey(false)
    self:SetAlpha(1)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine(title, 1, 1, 1)
    if text then GameTooltip:AddLine(text, 0.8, 0.8, 0.8, true) end
    GameTooltip:AddLine(L["W_MORE_HELP"], 0.62, 0.71, 1)
    GameTooltip:Show()
  end)
  b:HookScript("OnLeave", function(self)
    self:SetAlpha(HELP_REST)
    if GameTooltip:IsOwned(self) then GameTooltip:Hide() end
  end)
  return b
end

-- Scroll bars ----------------------------------------------------------------------------------
-- A list's scroll bar shows only when there is something to scroll (Dukul).
-- Duskfall's colours on the game's MinimalScrollBar (Dukul, 1.3.2): the thumb greyed, then gold at the
-- top to Duskfall blue at the bottom (the window frame's sweep), the track a dark well, the up arrow
-- gold and the down arrow blue (as the sliders' < and >). A piece the client names differently is
-- simply left as it is. Hover highlights are left alone.
local function scrollTextures(f, fn)
  if not f or not f.GetRegions then return end
  for _, r in ipairs({ f:GetRegions() }) do
    if r.GetObjectType and r:GetObjectType() == "Texture" and r:GetDrawLayer() ~= "HIGHLIGHT" then fn(r) end
  end
end

function UI.SkinScroll(bar)
  if not bar or bar.duskSkinned then return end
  bar.duskSkinned = true
  local G, B = UI.RING_GOLD, UI.RING_BLUE
  -- 10 px wide (1.3.4, Dukul; the template's is narrower): room for the outline and gloss
  bar:SetWidth(10)
  local track = bar.Track
  local thumb = track and track.Thumb
  -- The track (1.3.4, Dukul: "flat and boring"): the game's grey line hidden, the sliders' dark
  -- rounded well in its place, with a faint gold edge, so the thumb runs in a groove
  if track then
    scrollTextures(track, function(t) t:SetAlpha(0) end)
    local well = CreateFrame("Frame", nil, track)
    well:SetPoint("TOPLEFT", track, "TOPLEFT", -1, 1)
    well:SetPoint("BOTTOMRIGHT", track, "BOTTOMRIGHT", 1, -1)
    well:SetFrameLevel(math.max(0, track:GetFrameLevel() - 1))
    -- radius 6: a full half circle on the 12 px well (and RoundBox has ring art for 6, not 5)
    UI.RoundBox(well, { radius = 6, bottom = { 0, 0, 0, 0.7 }, top = { 0, 0, 0, 0.5 },
      border = { 1, 0.82, 0, 0.18 }, unlit = true })
  end
  if thumb then
    -- Our own thumb (Dukul: tinting the game's dark art only gave brown): its art hidden, a bright pill
    -- gold at the top to blue at the bottom with round ends (Shapes/dot halves), as the slider tracks;
    -- since 1.3.4 a dark 1 px outline and a gloss down its left half (a diamond grip was tried and
    -- dropped, Dukul); a soft light while the mouse is on it
    scrollTextures(thumb, function(t) t:SetAlpha(0) end)
    local DOT = UI.ART .. "Shapes\\dot"
    local function pill(inset, sub, cTop, cBottom)
      local p = { inset = inset }
      p.top = thumb:CreateTexture(nil, "ARTWORK", nil, sub)
      p.top:SetTexture(DOT)
      p.top:SetTexCoord(0, 1, 0, 0.5)
      p.top:SetVertexColor(cTop[1], cTop[2], cTop[3], cTop[4] or 1)
      p.bottom = thumb:CreateTexture(nil, "ARTWORK", nil, sub)
      p.bottom:SetTexture(DOT)
      p.bottom:SetTexCoord(0, 1, 0.5, 1)
      p.bottom:SetVertexColor(cBottom[1], cBottom[2], cBottom[3], cBottom[4] or 1)
      p.body = thumb:CreateTexture(nil, "ARTWORK", nil, sub)
      UI.Gradient(p.body, "VERTICAL", cBottom, cTop)
      return p
    end
    local function place(p, w0)
      local w = w0 - 2 * p.inset
      if w <= 0 then return nil end
      local r = w / 2
      p.top:SetSize(w, r)
      p.top:SetPoint("TOP", thumb, "TOP", 0, -p.inset)
      p.bottom:SetSize(w, r)
      p.bottom:SetPoint("BOTTOM", thumb, "BOTTOM", 0, p.inset)
      p.body:ClearAllPoints()
      p.body:SetPoint("TOPLEFT", thumb, "TOPLEFT", p.inset, -p.inset - r)
      p.body:SetPoint("BOTTOMRIGHT", thumb, "BOTTOMRIGHT", -p.inset, p.inset + r)
      return r
    end
    local DARK = { 0.04, 0.03, 0.02, 0.95 }
    local edge = pill(0, 1, DARK, DARK)
    local fill = pill(1, 2, G, B)
    -- Gloss: white fading out from the left edge over the left half of the body
    local gloss = thumb:CreateTexture(nil, "ARTWORK", nil, 3)
    UI.Gradient(gloss, "HORIZONTAL", { 1, 1, 1, 0.38 }, { 1, 1, 1, 0 })
    local lit = thumb:CreateTexture(nil, "ARTWORK", nil, 4)
    lit:SetColorTexture(1, 1, 1, 1)
    lit:SetBlendMode("ADD")
    lit:SetAlpha(0)
    local function layout()
      local w0 = thumb:GetWidth() or 0
      place(edge, w0)
      local r = place(fill, w0)
      if not r then return end
      gloss:ClearAllPoints()
      gloss:SetPoint("TOPLEFT", fill.body, "TOPLEFT", 0, 0)
      gloss:SetPoint("BOTTOMLEFT", fill.body, "BOTTOMLEFT", 0, 0)
      gloss:SetWidth(math.max(1, (w0 - 2) / 2))
      lit:SetAllPoints(fill.body)
    end
    thumb:HookScript("OnSizeChanged", layout)
    thumb:HookScript("OnEnter", function() lit:SetAlpha(0.18) end)
    thumb:HookScript("OnLeave", function() lit:SetAlpha(0) end)
    layout()
  end
  -- The arrows: our own chevron (Assets/Buttons/chevron, as on Places), gold up and blue down, in
  -- place of the game's art (Dukul: the tinted ones looked out of place next to the new thumb);
  -- lighter on hover, faint where the list ends, 1 px down while pressed
  local function arrow(btn, turn, c, hi)
    if not btn then return end
    scrollTextures(btn, function(t) t:SetAlpha(0) end)
    local hl = btn.GetHighlightTexture and btn:GetHighlightTexture()
    if hl then hl:SetAlpha(0) end
    local t = btn:CreateTexture(nil, "OVERLAY")
    t:SetSize(12, 12)
    t:SetPoint("CENTER", btn, "CENTER", 0, 0)
    t:SetTexture(UI.ART .. "Buttons\\chevron")
    pcall(t.SetRotation, t, turn)
    local function look(down)
      local on = not btn.IsEnabled or btn:IsEnabled()
      local col = (on and btn:IsMouseOver()) and hi or c
      t:SetVertexColor(col[1], col[2], col[3])
      t:SetAlpha(on and 1 or 0.3)
      t:SetPoint("CENTER", btn, "CENTER", 0, (down and on) and -1 or 0)
    end
    btn:HookScript("OnEnter", function() look() end)
    btn:HookScript("OnLeave", function() look() end)
    btn:HookScript("OnEnable", function() look() end)
    btn:HookScript("OnDisable", function() look() end)
    btn:HookScript("OnMouseDown", function() look(true) end)
    btn:HookScript("OnMouseUp", function() look() end)
    look()
  end
  arrow(bar.Back, math.pi / 2, G, { 1, 0.94, 0.62 })
  arrow(bar.Forward, -math.pi / 2, B, { 0.62, 0.72, 1 })
end

-- Smooth scrolling (1.3.4, Dukul: "a nice smooth scroll" as in BigNoteBox; BNB's glide, ALL-593,
-- ported from its scroll frames to the client's scroll lists):
--   * A wheel notch adds 1.5 rows (1.5 x the list's pan extent, Dukul) to a target; the next notch counts from the
--     target, so a fast spin adds up.
--   * Each frame the view covers a share of what is left (elapsed x 14: BNB's glide at 100%; its 0.7
--     default felt slow here, Dukul),
--     the last half pixel snaps. One driver frame, shown only while something glides.
--   * Anything else that moves the view (the thumb dragged, a refresh) stops the glide: the view is
--     then no longer where the glide put it.
local GLIDE = 14
local ROWS_PER_NOTCH = 1.5
local glideTo, glideSet, glideDriver = {}, {}, nil

local function stopGlide(box) glideTo[box], glideSet[box] = nil, nil end

local function glideFrame(_, elapsed)
  local k = math.min(1, elapsed * GLIDE)
  for box, target in pairs(glideTo) do
    local cur = box:GetDerivedScrollOffset() or 0
    local set = glideSet[box]
    if not box:IsVisible() or (set and math.abs(cur - set) > 0.5) then
      stopGlide(box)
    else
      local range = box:GetDerivedScrollRange() or 0
      if target > range then target = range glideTo[box] = range end
      local left = target - cur
      if math.abs(left) < 0.5 then
        box:ScrollToOffset(target)
        stopGlide(box)
      else
        box:ScrollToOffset(cur + left * k)
        glideSet[box] = box:GetDerivedScrollOffset()
      end
    end
  end
  if not next(glideTo) then glideDriver:Hide() end
end

function UI.SmoothScroll(box)
  if not box or box.duskGlide or not (box.GetDerivedScrollOffset and box.ScrollToOffset
    and box.GetDerivedScrollRange) then return end
  box.duskGlide = true
  local native = box:GetScript("OnMouseWheel")
  box:SetScript("OnMouseWheel", function(self, delta)
    local range = self:GetDerivedScrollRange() or 0
    if range <= 0 or (self.IsScrollAllowed and not self:IsScrollAllowed()) then
      if native then native(self, delta) end
      return
    end
    local cur = self:GetDerivedScrollOffset() or 0
    local set = glideSet[self]
    if set and math.abs(cur - set) > 0.5 then stopGlide(self) end
    local step = (self.GetPanExtent and self:GetPanExtent()) or 30
    if not step or step <= 0 then step = 30 end
    step = step * ROWS_PER_NOTCH
    local target = math.max(0, math.min(range, (glideTo[self] or cur) + (delta > 0 and -1 or 1) * step))
    if math.abs(target - cur) < 0.5 then stopGlide(self) return end
    glideTo[self], glideSet[self] = target, cur
    if not glideDriver then
      glideDriver = CreateFrame("Frame")
      glideDriver:Hide()
      glideDriver:SetScript("OnUpdate", glideFrame)
    end
    glideDriver:Show()
  end)
end

function UI.AutoHideScroll(box, bar)
  if ScrollUtil and ScrollUtil.AddManagedScrollBarVisibilityBehavior then
    pcall(ScrollUtil.AddManagedScrollBarVisibilityBehavior, box, bar)
  end
  ns.Safe(UI.SmoothScroll, "smooth scroll", box)
  ns.Safe(UI.SkinScroll, "scroll skin", bar)
end

-- Copy box -------------------------------------------------------------------------------------
-- Addons cannot write the clipboard (C_System.SetClipboard is nil on Forever): BigNoteBox's way.
-- The text sits selected in a hidden edit box with the keyboard focus, and a small box near the
-- button (or the pointer) says "Press Ctrl+C to copy". Ctrl+C copies and closes it, Esc or a click
-- closes it. The box is TOOLTIP strata and must never take the keyboard itself, or Ctrl+C would
-- go to it instead of the edit box (BNB). It closes with the frame it is anchored to.
-- UI.Copy(title, text, anchor): title is shown as the preview's label.
local copyHelper, copyHint

local function propagate(f, on)
  if InCombatLockdown() then return end
  pcall(f.SetPropagateKeyboardInput, f, on)
end

-- Keyboard on, keys passed on (for ESC handling). EnableKeyboard and SetPropagateKeyboardInput are
-- protected in combat (ADDON_ACTION_BLOCKED even inside pcall; Dukul 2026-11-27: the window first
-- opened while the pet fought): in combat it waits for combat to end.
local keyWait
-- A key binding button (Dukul, 1.4.0; BigNoteBox's capture): click, then press a key (Shift, Ctrl and
-- Alt count) to bind it; Esc or a second click cancels; right-click clears. Saved in the game's own key
-- bindings, so Options > Key Bindings shows the same key. A key bound to something else moves here and
-- chat says what it did before (Dukul: no question). SetBinding is blocked in combat.
local MOD_KEYS = { LSHIFT = true, RSHIFT = true, LCTRL = true, RCTRL = true, LALT = true, RALT = true,
  LMETA = true, RMETA = true }
-- The keys' own labels, as printed on keyboards (not translated)
local MOD_NAME = { SHIFT = "Shift", CTRL = "Ctrl", ALT = "Alt", META = "Cmd" }   --noloc
local capturing   -- the key button waiting for a key, if any
local kbEvents = CreateFrame("Frame")
kbEvents:RegisterEvent("PLAYER_REGEN_DISABLED")   -- still allowed to stop it here
kbEvents:SetScript("OnEvent", function() if capturing then capturing:StopCapture() end end)

function UI.KeyBind(parent, w, action, tipTitle)
  local b = UI.Button(parent, "", w, nil, 22)
  b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  function b:Refresh()
    if capturing == b then return end
    local k = GetBindingKey(action)
    local t = k and GetBindingText(k)
    -- Modifiers written out: "SHIFT--" -> "Shift + -" (Dukul: the minus vanished in the dashes)
    local mods = {}
    while t do
      local m, rest = t:match("^(%u+)%-(.+)$")
      if not (m and MOD_NAME[m]) then break end
      mods[#mods + 1] = MOD_NAME[m]
      t = rest
    end
    if t and #mods > 0 then t = table.concat(mods, " + ") .. " + " .. t end
    b:SetText(t or ("|cff9d9d9d" .. ns.L["KEY_NONE"] .. "|r"))
    -- A key that is one character on its own ("." or "-") is a speck at the normal size: 1.8 x.
    -- SetText fits the label at its base size again, so this only lasts until the next text.
    if t and #t == 1 then
      local fs = b:GetFontString()
      local font, size, flags = fs:GetFont()
      if font then fs:SetFont(font, size * 1.8, flags) end
    end
  end
  function b:StopCapture()
    if capturing == b then capturing = nil end
    b:SetScript("OnKeyDown", nil)
    if not InCombatLockdown() then b:EnableKeyboard(false) end
    b:Refresh()
  end
  local function unbind()
    local k1, k2 = GetBindingKey(action)
    if k1 then SetBinding(k1, nil) end
    if k2 then SetBinding(k2, nil) end
    return k1 or k2
  end
  local function apply(key)
    local was = GetBindingAction(key)
    unbind()
    SetBinding(key, action)
    SaveBindings(GetCurrentBindingSet())
    if was and was ~= "" and was ~= action then
      ns.Print(ns.L["KEY_MOVED"], GetBindingText(key), GetBindingName(was) or was)
    end
  end
  b:SetScript("OnClick", function(_, button)
    if InCombatLockdown() then ns.Print(ns.L["KEY_COMBAT"]) return end
    if capturing and capturing ~= b then capturing:StopCapture() end
    if button == "RightButton" then
      if capturing == b then b:StopCapture() end
      if unbind() then SaveBindings(GetCurrentBindingSet()) end
      b:Refresh()
      return
    end
    if capturing == b then b:StopCapture() return end
    capturing = b
    b:SetText(ns.L["KEY_PRESS"])
    b:EnableKeyboard(true)
    b:SetPropagateKeyboardInput(false)
    b:SetScript("OnKeyDown", function(_, key)
      if MOD_KEYS[key] or InCombatLockdown() then return end
      if key == "ESCAPE" then b:StopCapture() return end
      local full = key
      if IsShiftKeyDown() then full = "SHIFT-" .. full end
      if IsControlKeyDown() then full = "CTRL-" .. full end
      if IsAltKeyDown() then full = "ALT-" .. full end
      b:StopCapture()
      ns.Safe(apply, "key binding", full)
      b:Refresh()
    end)
  end)
  b:HookScript("OnHide", function() if capturing == b then b:StopCapture() end end)
  tooltip(b, tipTitle, ns.L["KEY_TIP"])
  b:Refresh()
  return b
end

function UI.KeyboardOn(f)
  if not InCombatLockdown() then
    f:EnableKeyboard(true)
    pcall(f.SetPropagateKeyboardInput, f, true)
    return
  end
  if not keyWait then
    keyWait = { frames = {}, ev = CreateFrame("Frame") }
    keyWait.ev:SetScript("OnEvent", function(self)
      self:UnregisterEvent("PLAYER_REGEN_ENABLED")
      local list = keyWait.frames
      keyWait.frames = {}
      for _, w in ipairs(list) do UI.KeyboardOn(w) end
    end)
  end
  table.insert(keyWait.frames, f)
  keyWait.ev:RegisterEvent("PLAYER_REGEN_ENABLED")
end

local function buildCopy()
  copyHelper = CreateFrame("EditBox", nil, UIParent)
  copyHelper:SetSize(1, 1)
  copyHelper:SetAlpha(0)
  copyHelper:SetPoint("CENTER")
  copyHelper:SetAutoFocus(false)
  copyHelper:SetMultiLine(true)
  copyHelper:SetMaxLetters(0)
  copyHelper:Hide()

  local f = CreateFrame("Frame", nil, UIParent)
  f:SetFrameStrata("TOOLTIP")
  f:SetFrameLevel(200)
  f:SetSize(260, 64)
  f:Hide()
  UI.RoundBox(f, { radius = 10, bottom = { 0.04, 0.03, 0.02, 0.97 }, top = { 0.14, 0.11, 0.07, 0.97 },
    border = { 1, 0.82, 0, 0.45 } })
  local icon = f:CreateTexture(nil, "ARTWORK")
  icon:SetSize(24, 24)
  icon:SetPoint("LEFT", f, "LEFT", 12, 8)
  if not pcall(icon.SetAtlas, icon, "groupfinder-icon-keyboard", true) then icon:Hide() end
  local lbl = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  lbl:SetPoint("TOPLEFT", f, "TOPLEFT", 46, -10)
  lbl:SetPoint("RIGHT", f, "RIGHT", -10, 0)
  lbl:SetJustifyH("LEFT")
  lbl:SetText(L["W_CTRL_C"])
  local sub = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  sub:SetPoint("TOPLEFT", lbl, "BOTTOMLEFT", 0, -3)
  sub:SetTextColor(0.55, 0.55, 0.55)
  sub:SetText(L["W_ESC_CANCEL"])
  local prev = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  prev:SetPoint("TOPLEFT", sub, "BOTTOMLEFT", 0, -4)
  prev:SetPoint("RIGHT", f, "RIGHT", -10, 0)
  prev:SetJustifyH("LEFT")
  prev:SetWordWrap(false)
  prev:SetTextColor(0.78, 0.78, 0.78)
  f.preview = prev

  -- Breathes gently so it is seen
  local ag = f:CreateAnimationGroup()
  ag:SetLooping("REPEAT")
  local a1 = ag:CreateAnimation("Alpha")
  a1:SetFromAlpha(1)
  a1:SetToAlpha(0.8)
  a1:SetDuration(0.7)
  a1:SetSmoothing("IN_OUT")
  a1:SetOrder(1)
  local a2 = ag:CreateAnimation("Alpha")
  a2:SetFromAlpha(0.8)
  a2:SetToAlpha(1)
  a2:SetDuration(0.7)
  a2:SetSmoothing("IN_OUT")
  a2:SetOrder(2)
  f.pulse = ag

  function f.Dismiss()
    f.pulse:Stop()
    f:Hide()
    copyHelper:ClearFocus()
    copyHelper:Hide()
  end
  f:SetScript("OnUpdate", function(self)
    if self.anchor and not self.anchor:IsVisible() then self.Dismiss() end
  end)
  f:EnableMouse(true)
  f:SetScript("OnMouseDown", function(self) self.Dismiss() end)

  copyHelper:SetScript("OnKeyDown", function(self, key)
    if key == "C" and IsControlKeyDown() then
      propagate(self, false)       -- the copy is done by the edit box; keep "C" from opening the character pane
      copyHint.Dismiss()
    elseif key == "ESCAPE" then
      propagate(self, false)
      copyHint.Dismiss()
    else
      propagate(self, true)
    end
  end)
  copyHelper:SetScript("OnEditFocusLost", function()
    if copyHint:IsShown() then copyHint.Dismiss() end
  end)
  copyHint = f
end

function UI.Copy(title, text, anchor)
  if not copyHelper then buildCopy() end
  copyHint.preview:SetText((title and (title .. ":  ") or "") .. "|cffffffff" .. tostring(text or ""):gsub("[\r\n]+", " ") .. "|r")
  copyHint:ClearAllPoints()
  copyHint.anchor = anchor
  if anchor then
    copyHint:SetPoint("TOP", anchor, "BOTTOM", 0, -6)
  else
    local scale = UIParent:GetEffectiveScale()
    local cx, cy = GetCursorPosition()
    cx, cy = cx / scale, cy / scale
    local w, h = copyHint:GetSize()
    local x, y = cx + 16, cy + 16
    if x + w > GetScreenWidth() then x = cx - w - 4 end
    if y + h > GetScreenHeight() then y = cy - h - 4 end
    copyHint:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", x, y)
  end
  copyHelper:Show()
  copyHelper:SetText(tostring(text or ""))
  copyHint:Show()
  copyHint:Raise()
  copyHint.pulse:Play()
  -- A tick later: the click that opened it must not take the focus back
  C_Timer.After(0, function()
    if copyHint:IsShown() then
      copyHelper:SetFocus()
      copyHelper:HighlightText()
    end
  end)
end

-- Confirm popup --------------------------------------------------------------------------------
-- Esc and No do nothing (BNB lesson: a popup's cancel must never do the action).
StaticPopupDialogs["DUSKFALL_CONFIRM"] = {
  text = "%s",
  button1 = YES,
  button2 = NO,
  OnAccept = function(_, data)
    if type(data) == "table" then data = data.yes end
    if data then ns.Safe(data, "confirm") end
  end,
  -- Only the No button runs onNo (1.3.3), never Esc or another popup pushing this one away
  OnCancel = function(_, data, reason)
    if type(data) == "table" and data.no and reason == "clicked" then ns.Safe(data.no, "confirm no") end
  end,
  timeout = 0,
  whileDead = true,
  hideOnEscape = true,
  noCancelOnEscape = true,
  preferredIndex = 3,
}

-- onNo (optional): runs when No is pressed
function UI.Confirm(text, onAccept, onNo)
  StaticPopup_Show("DUSKFALL_CONFIRM", text, nil, onNo and { yes = onAccept, no = onNo } or onAccept)
end

-- Gentle fade in / out for our windows (Dukul, 2026-11-27: "all windows fade gently, but not too long").
-- UI.Fader(f, o): f fades in on every show (from its alpha at attach time, or o.alpha) and gets
--   f:FadeHide([seconds])  fade out, then the real Hide (OnHide fires at the end)
--   f:IsOpen()             shown and not fading out (use this for toggles)
--   f:FadeSkip()           end a running fade in at once (full alpha)
--   f:Show()               during a fade-out it turns back and fades in from where it is
-- Hide() itself is left alone (secure code calls it through UISpecialFrames: wrapping it would carry
-- our taint into the game menu), so ESC in combat still closes at once. Out of combat, o.esc = true
-- catches ESC on the frame and fades it instead; a second ESC while it fades closes it at once and
-- passes on (the game menu opens as usual).
UI.FADE_IN, UI.FADE_OUT = 0.3, 0.3   -- Dukul, 2026-11-27
local function smooth(t) return t * t * (3 - 2 * t) end
function UI.Fader(f, o)
  o = o or {}
  local target = o.alpha or f:GetAlpha()
  local from, to, dur, t0, closing = 0, target, 1, 0, false
  local driver = CreateFrame("Frame", nil, f)
  driver:Hide()
  local function run(a, b, seconds)
    from, to, dur, t0 = a, b, math.max(0.01, seconds), GetTime()
    f:SetAlpha(a)
    driver:Show()
  end
  driver:SetScript("OnUpdate", function(self)
    local p = math.min(1, (GetTime() - t0) / dur)
    f:SetAlpha(from + (to - from) * smooth(p))
    if p < 1 then return end
    self:Hide()
    if closing then
      closing = false
      f:Hide()
      f:SetAlpha(target)
    end
  end)
  f:HookScript("OnShow", function()
    closing = false
    run(0, target, o.fadeIn or UI.FADE_IN)
  end)
  f:HookScript("OnHide", function()
    closing = false
    driver:Hide()
    f:SetAlpha(target)
  end)
  local show = f.Show
  function f:Show()
    if closing then
      closing = false
      run(self:GetAlpha(), target, (o.fadeIn or UI.FADE_IN) * (1 - self:GetAlpha() / math.max(target, 0.01)))
    end
    show(self)
  end
  function f:FadeHide(seconds)
    if not self:IsShown() or closing then return end
    if not self:IsVisible() then self:Hide() return end   -- its parent is hidden: nothing to see
    closing = true
    local a = self:GetAlpha()
    run(a, 0, (seconds or o.fadeOut or UI.FADE_OUT) * a / math.max(target, 0.01))
  end
  function f:IsOpen() return self:IsShown() and not closing end
  function f:FadeSkip()
    if closing then return end
    driver:Hide()
    self:SetAlpha(target)
  end
  function f:IsClosing() return closing end
  if o.esc then
    UI.KeyboardOn(f)
    f:HookScript("OnKeyDown", function(self, key)
      if key ~= "ESCAPE" or InCombatLockdown() then return end
      if self.escHandled then self.escHandled = nil return end   -- a page used this ESC (Window.lua)
      if closing then self:Hide() return end
      self:FadeHide()
      pcall(self.SetPropagateKeyboardInput, self, false)
      C_Timer.After(0, function()
        if not InCombatLockdown() then pcall(self.SetPropagateKeyboardInput, self, true) end
      end)
    end)
  end
  return f
end
