-- Duskfall: Share my values nudges (1.4.0, Dukul).
-- Players who set the light for places have the values that make the presets better, but may never
-- find the Share my values page. Three nudges, spread out, and none once the page has been opened:
--   * 5 settings of their own: a chat line (after login or when the window closes, never in combat)
--   * 10: the raven in the title bar glows and an arrow points at it the next time the window opens
--     (gone on hover, click or close)
--   * 10 more than at the first chat line: the chat line once more, the last one
-- Saved in db.shareNudge = { chat1 = count then, chat2, arrow, opened } (no DB version: a new table).
-- Public: ns.ShareNudge.Opened() (the report page), .Count(), .Check(), .WindowShown(btn)

local ADDON, ns = ...
local L = ns.L
local UI = ns.UI
local SN = {}
ns.ShareNudge = SN

local CHAT_AT, ARROW_AT, AGAIN_AFTER = 5, 10, 10
local LOGIN_DELAY = 8   -- after the welcome / update toast have had their turn
local BOB, BOB_SPEED = 6, 4.5

local function rec()
  if not ns.db then return nil end
  ns.db.shareNudge = type(ns.db.shareNudge) == "table" and ns.db.shareNudge or {}
  return ns.db.shareNudge
end

-- The player's own settings that change something, in every Style (presets are not in the Styles)
function SN.Count()
  local n = 0
  for _, st in ipairs(ns.db and ns.db.styles or {}) do
    for _, look in ipairs(st.looks or {}) do
      if type(look.values) == "table" and next(look.values) ~= nil then n = n + 1 end
    end
  end
  return n
end

-- The chat lines -------------------------------------------------------------------------------
function SN.Check()
  local r = rec()
  if not r or r.opened or InCombatLockdown() then return end
  local n = SN.Count()
  if not r.chat1 then
    if n < CHAT_AT then return end
    r.chat1 = n
  elseif not r.chat2 then
    if n < r.chat1 + AGAIN_AFTER then return end
    r.chat2 = n
  else
    return
  end
  ns.Print(L["SHR_CHAT"], n)
end

-- The arrow at the title bar's raven ---------------------------------------------------------------
local pointer, glow

local function hideArrow()
  if pointer and pointer:IsShown() then pointer:FadeHide() end
  if glow then glow:Hide() end
end
SN.HideArrow = hideArrow

local function build(btn)
  -- The raven's glow: its disc again, added light, breathing
  glow = btn:CreateTexture(nil, "OVERLAY", nil, 2)
  glow:SetPoint("CENTER")
  glow:SetSize(btn:GetWidth() * 1.9, btn:GetHeight() * 1.9)
  glow:SetTexture(UI.ART .. "Buttons\\tb-disc")
  glow:SetBlendMode("ADD")
  glow:SetVertexColor(1, 0.82, 0.3)
  glow:Hide()

  local p = CreateFrame("Button", nil, UIParent)
  p:SetFrameStrata("DIALOG")
  p:SetFrameLevel(60)
  p:SetClampedToScreen(true)
  p:RegisterForClicks("LeftButtonUp")
  local W = 236
  local arrow = p:CreateTexture(nil, "OVERLAY")
  arrow:SetSize(30, 30)
  arrow:SetTexture(UI.ART .. "Shapes\\arrow")
  arrow:SetVertexColor(1, 0.82, 0)
  arrow:SetRotation(math.pi / 2)   -- the art points right: up
  arrow:SetPoint("TOP", p, "TOP", 0, 0)
  local box = CreateFrame("Frame", nil, p)
  box:SetWidth(W)
  box:SetPoint("TOP", arrow, "BOTTOM", 0, 4)
  UI.RoundBox(box, { radius = 10, bottom = { 0.03, 0.02, 0.01, 0.92 }, top = { 0.14, 0.11, 0.07, 0.92 },
    border = { 1, 0.82, 0, 0.85 }, sweep = true })
  local head = UI.Label(box, L["REP_BTN"], "GameFontNormal")
  head:SetPoint("TOPLEFT", box, "TOPLEFT", 12, -10)
  head:SetWidth(W - 24)
  local sub = UI.Label(box, "", "GameFontHighlightSmall")
  sub:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 0, -4)
  sub:SetWidth(W - 24)
  sub:SetJustifyH("LEFT")
  sub:SetSpacing(2)
  sub:SetTextColor(0.85, 0.83, 0.78)
  local hl = box:CreateTexture(nil, "HIGHLIGHT")
  hl:SetPoint("TOPLEFT", 3, -3)
  hl:SetPoint("BOTTOMRIGHT", -3, 3)
  hl:SetColorTexture(1, 1, 1, 0.05)
  function p.Fit(n)
    sub:SetText(L["SHR_POINT_SUB"]:format(n))
    local h = math.max(48, (head:GetStringHeight() or 14) + 4 + (sub:GetStringHeight() or 28) + 22)
    box:SetHeight(h)
    p:SetSize(W, h + 26)
  end
  local clock = 0
  p:SetScript("OnUpdate", function(self, dt)
    clock = clock + dt
    if not btn:IsVisible() then hideArrow() return end
    local s = 0.5 + 0.5 * math.sin(clock * BOB_SPEED)
    self:ClearAllPoints()
    self:SetPoint("TOP", btn, "BOTTOM", 0, -(2 + BOB * s))
    if glow:IsShown() then glow:SetAlpha(0.25 + 0.45 * s) end
  end)
  p:SetScript("OnClick", function()
    hideArrow()
    ns.OpenSettingsPage("report")
  end)
  UI.Fader(p, {})
  p:Hide()
  btn:HookScript("OnEnter", hideArrow)
  btn:HookScript("OnClick", hideArrow)
  pointer = p
end

-- The window opened (UI/Window.lua): the arrow once, from ARROW_AT settings on
function SN.WindowShown(btn)
  local r = rec()
  if not r or r.opened or r.arrow or not btn then return end
  local n = SN.Count()
  if n < ARROW_AT then return end
  r.arrow = n
  if not pointer then build(btn) end
  pointer.Fit(n)
  C_Timer.After(0, function() if pointer:IsShown() then pointer.Fit(n) end end)   -- text measured again
  glow:Show()
  pointer:Show()
end

-- The page was opened: the player knows it is there, no more nudges
function SN.Opened()
  local r = rec()
  if r then r.opened = true end
  hideArrow()
end

ns.Listen("ENABLE", function()
  C_Timer.After(LOGIN_DELAY, function() ns.Safe(SN.Check, "share nudge") end)
end)
