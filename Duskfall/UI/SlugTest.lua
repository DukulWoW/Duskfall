-- Duskfall UI/SlugTest.lua: /dusk slugtest (testing, not in help; Dukul 2026-11-28). Every script
-- Duskfall ships, in the font that language uses, at several sizes: plain on top, Slug under it, so
-- the Slug renderer can be checked before it goes further than the large text (UI.Slug).
-- The samples are written as Lua escapes: code files stay ASCII.
local ADDON, ns = ...
local UI = ns.UI
local ST = {}
ns.SlugTest = ST

local SAMPLES = {   -- code, font file (nil = the game's normal font), text
  { "enUS", nil, "Duskfall Gamma 1.10 Ag" },   --noloc
  { "zhCN", "Fonts\\ARKai_T.ttf", "\230\152\188\229\164\156\230\140\135\231\164\186\229\153\168 \232\174\190\231\189\174 \228\188\189\233\169\172" },
  { "zhTW", "Fonts\\bKAI00M.TTF", "\230\153\157\229\164\156\230\140\135\231\164\186\229\153\168 \232\168\173\229\174\154 \228\188\189\231\145\170" },
  { "koKR", "Fonts\\2002.TTF", "\235\130\174/\235\176\164 \237\145\156\236\139\156\234\184\176 \236\132\164\236\160\149 \234\176\144\235\167\136" },
  { "jaJP", "Fonts\\ARKai_T.ttf", "\230\152\188\229\164\156\227\130\164\227\131\179\227\130\184\227\130\177\227\131\188\227\130\191\227\131\188 \232\168\173\229\174\154" },
  { "ukUA", "Fonts\\FRIZQT___CYR.TTF", "\208\134\208\189\208\180\208\184\208\186\208\176\209\130\208\190\209\128 \208\180\208\189\209\143/\208\189\208\190\209\135\209\150 \210\145 \209\150 \209\151 \209\148" },
}
local SIZES = { 12, 16, 22, 32 }
local frame

local function build()
  local f = CreateFrame("Frame", "DuskfallSlugTest", UIParent)
  frame = f
  f:SetSize(1000, 600)
  f:SetPoint("CENTER")
  f:SetFrameStrata("DIALOG")
  f:EnableMouse(true)
  f:SetMovable(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", f.StartMoving)
  f:SetScript("OnDragStop", f.StopMovingOrSizing)
  UI.RoundBox(f, { radius = 10, bottom = { 0.02, 0.02, 0.01, 0.96 }, top = { 0.12, 0.09, 0.06, 0.96 },
    border = { 1, 0.82, 0, 0.85 }, sweep = true })
  local head = UI.Label(f, "Slug test: each row plain (top) and SLUG (bottom), sizes 12 / 16 / 22 / 32. Drag to move, ESC closes.")   --noloc
  head:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -12)
  local base = GameFontNormal:GetFont()
  local y = -36
  for _, s in ipairs(SAMPLES) do
    local code = UI.Label(f, s[1], "GameFontNormal")
    code:SetPoint("TOPLEFT", f, "TOPLEFT", 14, y - 10)
    for pass = 1, 2 do
      local x = 70
      for _, size in ipairs(SIZES) do
        local fs = f:CreateFontString(nil, "OVERLAY")
        fs:SetFont(s[2] or base, size, pass == 2 and "SLUG" or "")   --noloc
        fs:SetText(s[3])
        fs:SetTextColor(1, 1, 1)
        fs:SetPoint("TOPLEFT", f, "TOPLEFT", x, y)
        x = x + math.max(60, fs:GetUnboundedStringWidth()) + 24
      end
      y = y - 38
    end
    y = y - 10
  end
  local close = UI.Button(f, CLOSE or "Close", 90, function() f:Hide() end, 22)   --noloc
  close:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -12, 10)
  tinsert(UISpecialFrames, "DuskfallSlugTest")
  f:Hide()
end

function ST.Toggle()
  if not frame then build() end
  frame:SetShown(not frame:IsShown())
end
