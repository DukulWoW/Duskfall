-- Duskfall UI/KeepHere.lua: "Keep this for here?" (1.3.2, Dukul 2026-11-28). When the player moves the
-- game's own Gamma / Brightness / Contrast / Bloom slider, Core/Detect.lua holds the value while they
-- stay. Once they are done (the game's Settings window closed, or 2 s without a change), a small
-- toast asks what to do with it:
--   Keep for here       the same setting the Light slider saves (UI/StatusDisplay.lua, its "Saves
--                       for" choice), as the change from the baseline
--   Make it my default  the value set on the slider becomes the baseline, exactly (1.4.0, Dukul:
--                       it was the change less what Duskfall added here, so a slider set to 1.1 gave
--                       a baseline of 1.06, which the game's one-decimal label still showed as 1.1)
--   Not now             as before: kept only while they stay here
-- Only while the game's Settings window is open or was closed moments ago: other addons fire the
-- same CVAR_UPDATE, and those changes keep Detect's chat hint. settings.keepAsk (default on,
-- Settings > General). Closes itself after 30 s (= Not now).
-- Public: KH.OnHeld(key) -> true when it will ask (Detect then leaves out its chat hint), KH.Show()
local ADDON, ns = ...
local UI, C, D, L = ns.UI, ns.Channels, ns.Detect, ns.L
local KH = {}
ns.KeepHere = KH

local RECENT = 5    -- seconds after the game's Settings window closed that a change still counts
local IDLE = 2      -- seconds without a change before asking (Settings window not open)
local LINGER = 30   -- the toast closes on its own after this (= Not now)
local DONE = 2      -- the "Kept for ..." line stays this long
local W, H = 400, 112

local pending = {}           -- channel key -> true: moved by hand since the last answer
local idleTimer, lingerTimer
local settingsHidAt = -100
local acting = false         -- our own answer is clearing the holds (the toast stays for its line)
local frame

local function settingsOpen() return SettingsPanel and SettingsPanel:IsShown() end
local function settingsRecent() return settingsOpen() or (GetTime() - settingsHidAt) < RECENT end

local function cancel(t) if t then t:Cancel() end return nil end

-- The game's Settings window: asks when it closes
local hooked = false
local function hookSettings()
  if hooked or not SettingsPanel then return end
  hooked = true
  SettingsPanel:HookScript("OnHide", function()
    settingsHidAt = GetTime()
    if next(pending) then C_Timer.After(0.3, function() KH.Show() end) end
  end)
end
hookSettings()
ns.On("PLAYER_ENTERING_WORLD", hookSettings)

-- The channels still held that were moved by hand, in the channels' order
local function heldChannels()
  local out = {}
  for _, ch in ipairs(C.list) do
    if pending[ch.key] and D.state.held[ch.key] ~= nil then out[#out + 1] = ch end
  end
  return out
end

local function close()
  wipe(pending)
  idleTimer = cancel(idleTimer)
  lingerTimer = cancel(lingerTimer)
  if frame and frame:IsShown() then frame:FadeHide() end
end

-- After an answer: one short line in place of the question, then away
local function done(text)
  lingerTimer = cancel(lingerTimer)
  frame.text:Hide()
  for _, b in ipairs(frame.buttons) do b:Hide() end
  frame.done:SetText(text)
  frame.done:Show()
  lingerTimer = C_Timer.NewTimer(DONE, function()
    lingerTimer = nil
    if frame:IsShown() then frame:FadeHide() end
  end)
end

local function evaluate(why)
  acting = true
  wipe(pending)
  D.ClearHolds()
  D.state.target = nil
  D.Evaluate(why)
  acting = false
end

-- Keep for here: the Light slider's setting for where you are, with each moved channel as its
-- change from the baseline (the same as simple mode saves). Back at the baseline = that value goes.
local function keep()
  local SP, SD = ns.SimplePlaces, ns.StatusDisplay
  local base = ns.db and ns.db.baseline
  local chs = heldChannels()
  if #chs == 0 or not base or not (SP and SD and SD.LightShape) then return close() end
  local sh = SD.LightShape()
  local look = SP.FindLook(sh) or SP.NewLook(sh)
  look.values = look.values or {}
  for _, ch in ipairs(chs) do
    local v = D.state.held[ch.key]
    if C.Same(ch.key, v, base[ch.key]) then look.values[ch.key] = nil
    else look.values[ch.key] = tonumber(C.Format(ch.key, v - base[ch.key])) end
  end
  if next(look.values) == nil then SP.RemoveLook(look) end
  evaluate("edit")
  done(L["KH_KEPT"]:format(SP.Describe(sh)))
end

-- Make it my default: the value on the game's slider becomes the baseline as it is; presets and the
-- player's settings for here still add on top, so here may move by what they add
local function makeDefault()
  local base = ns.db and ns.db.baseline
  local chs = heldChannels()
  if #chs == 0 or not base then return close() end
  local parts = {}
  for _, ch in ipairs(chs) do
    local k = ch.key
    base[k] = C.Clamp(k, tonumber(C.Format(k, D.state.held[k])) or base[k])
    parts[#parts + 1] = ch.label .. " " .. C.Format(k, base[k])
  end
  evaluate("baseline")
  ns.Fire("BASELINE")   -- the Baseline page shows the new values
  done(L["KH_DEFAULTED_V"]:format(table.concat(parts, L["KH_SEP"])))
end

local function build()
  local f = CreateFrame("Frame", "DuskfallKeepHere", UIParent)
  frame = f
  f:SetSize(W, H)
  f:SetPoint("TOP", UIParent, "TOP", 0, -120)
  f:SetFrameStrata("DIALOG")
  f:SetClampedToScreen(true)
  f:EnableMouse(true)
  -- Rounded with the gold-to-blue edge, as the status display and the mini panel
  UI.RoundBox(f, { radius = 10, bottom = { 0.02, 0.02, 0.01, 0.85 }, top = { 0.14, 0.11, 0.07, 0.85 },
    border = { 1, 0.82, 0, 0.85 }, sweep = true })
  local icon = f:CreateTexture(nil, "ARTWORK")
  icon:SetSize(34, 34)
  icon:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -10)
  icon:SetTexture(UI.ART .. "icon")
  f.text = UI.Label(f, "", "GameFontHighlight")
  f.text:SetPoint("TOPLEFT", icon, "TOPRIGHT", 10, -2)
  f.text:SetPoint("RIGHT", f, "RIGHT", -14, 0)
  f.text:SetJustifyH("LEFT")
  f.text:SetWordWrap(true)
  f.text:SetSpacing(2)
  f.done = UI.Label(f, "", "GameFontNormalLarge")
  f.done:SetPoint("CENTER", f, "CENTER", 0, 0)
  f.done:Hide()
  -- Three buttons, centred along the bottom
  local GAP = 8
  local BW = math.floor((W - 24 - 2 * GAP) / 3)
  local defs = {
    { L["KH_KEEP"], L["KH_KEEP_TIP"], keep },
    { L["KH_DEFAULT"], L["KH_DEFAULT_TIP2"], makeDefault },
    { L["KH_NOT_NOW"], L["KH_NOT_NOW_TIP"], close },
  }
  f.buttons = {}
  local rowW = 3 * BW + 2 * GAP
  for i, d in ipairs(defs) do
    local b = UI.Button(f, d[1], BW, function() ns.Safe(d[3], "keep here") end, 24)
    b:SetPoint("BOTTOMLEFT", f, "BOTTOM", -math.floor(rowW / 2) + (i - 1) * (BW + GAP), 12)
    UI.Tooltip(b, d[1], d[2])
    f.buttons[i] = b
  end
  UI.Fader(f)
  f:Hide()
end

function KH.Show()
  idleTimer = cancel(idleTimer)
  local chs = heldChannels()
  if #chs == 0 then return close() end
  local SP, SD = ns.SimplePlaces, ns.StatusDisplay
  if not (SP and SD and SD.LightShape) then return end
  if not frame then build() end
  local names = {}
  for i, ch in ipairs(chs) do names[i] = ch.label end
  frame.text:SetText(L["KH_ASK"]:format(table.concat(names, L["KH_SEP"]), SP.Describe(SD.LightShape())))
  frame.text:Show()
  frame.done:Hide()
  for _, b in ipairs(frame.buttons) do b:Show() end
  frame:Show()
  lingerTimer = cancel(lingerTimer)
  lingerTimer = C_Timer.NewTimer(LINGER, function() lingerTimer = nil close() end)
end

-- Detect: a channel was moved by hand. true = the toast will ask (no chat hint).
function KH.OnHeld(key)
  if not ns.cfg or ns.cfg.keepAsk == false or not settingsRecent() then return false end
  hookSettings()
  pending[key] = true
  idleTimer = cancel(idleTimer)
  if frame and frame:IsShown() and frame.text:IsShown() then
    KH.Show()   -- already asking: the new channel joins the question
  elseif not settingsOpen() then
    idleTimer = C_Timer.NewTimer(IDLE, function() idleTimer = nil KH.Show() end)
  end
  return true
end

-- The holds went (walked somewhere else, Refresh, another setting saved): nothing left to ask about
hooksecurefunc(D, "ClearHolds", function()   --noloc
  if acting then return end
  if next(pending) or (frame and frame:IsShown() and frame.text:IsShown()) then close() end
end)
