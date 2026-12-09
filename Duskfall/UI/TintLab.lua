-- Duskfall UI/TintLab.lua: /dusk tintlab (testing for the 1.6.0 UI dimmer, not in help; Dukul
-- 2026-12-06). Colours the UI's own art per weather / night to find values that look right:
-- border (a frame's NineSlice) and inside art each Off / Tint (multiply) / Colorize (grey out, then
-- tint), grey-out for tinted art, icons kept or not. Blizzard frames by tick, any other frame (other
-- addons) with Pick frame. Copy box = the values to hand over. /dusk tintlab reset (or /reload)
-- puts every texture back as it was. Remove before 1.5.0 ships, or turn into the 1.6.0 feature.
-- Saved while testing in ns.db.tintLab (temporary: goes with this file, no DB version).
local ADDON, ns = ...
local UI = ns.UI
local TL = {}
ns.TintLab = TL

local WEATHERS = { { "rain", "Rain" }, { "snow", "Snow" }, { "sand", "Sand" }, { "night", "Night" } }   --noloc
local MODES = { { "off", "Off" }, { "tint", "Tint" }, { "colorize", "Colorize" } }   --noloc
local BLIZZ = {   -- tick key, label, frame names
  { "char", "Character window", { "CharacterFrame" } },   --noloc
  { "bar", "Action bar", { "MainActionBar" } },   --noloc
  { "unit", "Player / target", { "PlayerFrame", "TargetFrame" } },   --noloc
}
local DEFAULTS = {
  rain = { border = { "colorize", 0.55, 0.70, 1 }, inside = { "tint", 0.85, 0.90, 1 }, grey = 0.3 },
  snow = { border = { "colorize", 0.80, 0.90, 1 }, inside = { "tint", 0.92, 0.95, 1 }, grey = 0.4 },
  sand = { border = { "colorize", 1, 0.75, 0.40 }, inside = { "tint", 1, 0.85, 0.60 }, grey = 0.2 },
  night = { border = { "tint", 0.60, 0.60, 0.70 }, inside = { "tint", 0.60, 0.60, 0.70 }, grey = 0.5 },
}

local function copy(t)
  if type(t) ~= "table" then return t end
  local o = {}
  for k, v in pairs(t) do o[k] = copy(v) end
  return o
end

local function db()
  ns.db.tintLab = ns.db.tintLab or {}
  local d = ns.db.tintLab
  d.sets = d.sets or {}
  for k, v in pairs(DEFAULTS) do if not d.sets[k] then d.sets[k] = copy(v) end end
  d.weather = d.weather or "rain"
  d.ticks = d.ticks or { char = true, bar = true, unit = false }
  d.picked = d.picked or {}
  d.excluded = d.excluded or {}
  return d
end

-- Textures -----------------------------------------------------------------------------------------
local orig = {}   -- texture -> { r, g, b, a, desat } before our first change
local session = {}   -- picked frames without a global name (this session only)
local sessionEx = {}   -- excluded frames without a global name (this session only)
local excluded = {}   -- frame -> true, built by TL.Apply from d.excluded + sessionEx

local function remember(x)
  if orig[x] then return orig[x] end
  local r, g, b, a = x:GetVertexColor()
  local o = { r or 1, g or 1, b or 1, a or 1, x.GetDesaturation and x:GetDesaturation() or 0 }
  orig[x] = o
  return o
end

local function restore(x)
  local o = orig[x]
  if not o then return end
  x:SetVertexColor(o[1], o[2], o[3], o[4])
  if x.SetDesaturation then x:SetDesaturation(o[5]) end
end

function TL.Reset()
  for x in pairs(orig) do pcall(restore, x) end
  wipe(orig)
end

local function isIcon(x)
  local p = x:GetParent()
  if p and (p.icon == x or p.Icon == x or p.IconTexture == x) then return true end
  local n = x:GetName()
  return n ~= nil and (n:match("Icon$") ~= nil or n:match("IconTexture$") ~= nil)
end

local function paint(x, part, grey)
  local mode = part[1]
  if mode == "off" then restore(x) return end
  local o = remember(x)
  x:SetVertexColor(o[1] * part[2], o[2] * part[3], o[3] * part[4], o[4])
  if x.SetDesaturation then
    if mode == "colorize" then x:SetDesaturation(1) else x:SetDesaturation(math.max(o[5], grey)) end
  end
end

-- Every texture under f; inBorder = under a NineSlice
local function walk(f, set, iconsFollow, inBorder, seen)
  if not f or seen[f] or (f.IsForbidden and f:IsForbidden()) then return end
  seen[f] = true
  if excluded[f] then return end   -- Exclude frame: it and everything under it
  -- Bars (health, mana, energy, cast...) and everything under them keep their look: grey-out made
  -- the fills white, and bar addons (Smooth Animated Bars) draw fills of their own there (Dukul)
  if f:IsObjectType("StatusBar") then return end
  local border = inBorder or (f:GetParent() and f:GetParent().NineSlice == f)
  for _, x in ipairs({ f:GetRegions() }) do
    if x:IsObjectType("Texture") then
      if border then paint(x, set.border, set.grey)
      elseif iconsFollow or not isIcon(x) then paint(x, set.inside, set.grey)
      else restore(x) end
    end
  end
  for _, c in ipairs({ f:GetChildren() }) do walk(c, set, iconsFollow, border, seen) end
end

local function frames()
  local d, out = db(), {}
  for _, b in ipairs(BLIZZ) do
    if d.ticks[b[1]] then
      for _, n in ipairs(b[3]) do if _G[n] then out[#out + 1] = _G[n] end end
    end
  end
  for _, n in ipairs(d.picked) do if _G[n] then out[#out + 1] = _G[n] end end
  for _, f in ipairs(session) do out[#out + 1] = f end
  return out
end

function TL.Apply()
  if InCombatLockdown() then ns.Print("Tint lab: not in combat.") return end   --noloc
  local d = db()
  TL.Reset()
  local set, seen = d.sets[d.weather], {}
  wipe(excluded)
  for _, n in ipairs(d.excluded) do if _G[n] then excluded[_G[n]] = true end end
  for _, f in ipairs(sessionEx) do excluded[f] = true end
  for _, f in ipairs(frames()) do walk(f, set, d.iconsFollow, false, seen) end
end

-- Pick frame: the next left click anywhere names the top frame under the mouse ----------------------
local picker = CreateFrame("Frame")
local panel
local function topFrame(f)
  while f and f:GetParent() and f:GetParent() ~= UIParent do f = f:GetParent() end
  if f == UIParent or f == WorldFrame then return nil end
  return f
end

local function disarm()
  picker:UnregisterEvent("GLOBAL_MOUSE_DOWN")
  if panel and panel.hint then panel.hint:SetText("") end
end

picker:SetScript("OnEvent", function(self, _, button)
  disarm()
  if button ~= "LeftButton" or not (panel and panel:IsShown()) then return end
  local foci = GetMouseFoci and GetMouseFoci() or {}
  -- Pick frame takes the window the click is in; Exclude frame the exact part under the mouse
  local ex = self.mode == "exclude"
  local f = ex and foci[1] or topFrame(foci[1])
  if f == UIParent or f == WorldFrame then f = nil end
  if not f or f == panel or (panel and f:GetParent() and topFrame(f) == panel) then
    ns.Print("Tint lab: nothing picked (clicked the world or this panel).") return   --noloc
  end
  local name = f:GetName()
  local list = ex and db().excluded or db().picked
  if name then
    for _, n in ipairs(list) do if n == name then TL.Apply() return end end
    list[#list + 1] = name
  elseif ex then
    sessionEx[#sessionEx + 1] = f
    ns.Print("Tint lab: %s has no name, excluded until /reload only.", f:GetDebugName() or "?")   --noloc
  else
    session[#session + 1] = f
    ns.Print("Tint lab: %s has no name, kept until /reload only.", f:GetDebugName() or "?")   --noloc
  end
  if panel then panel:RefreshAll() end
  TL.Apply()
end)

-- Panel ----------------------------------------------------------------------------------------------
local function fmt3(p) return string.format("%s %.2f,%.2f,%.2f", p[1], p[2], p[3], p[4]) end
local function output()
  local d, lines = db(), {}
  for _, w in ipairs(WEATHERS) do
    local s = d.sets[w[1]]
    lines[#lines + 1] = string.format("%s: border=%s inside=%s grey=%.2f icons=%s", w[1], fmt3(s.border),   --noloc
      fmt3(s.inside), s.grey, d.iconsFollow and "follow" or "keep")   --noloc
  end
  local names = {}
  for _, f in ipairs(frames()) do names[#names + 1] = f:GetName() or f:GetDebugName() or "?" end
  lines[#lines + 1] = "frames: " .. table.concat(names, ", ")   --noloc
  if #db().excluded > 0 then lines[#lines + 1] = "excluded: " .. table.concat(db().excluded, ", ") end   --noloc
  return table.concat(lines, "\n")
end

local function build()
  local f = CreateFrame("Frame", "DuskfallTintLab", UIParent)
  panel = f
  f:SetSize(660, 620)
  f:SetPoint("CENTER", UIParent, "CENTER", 260, 0)
  f:SetFrameStrata("DIALOG")
  f:EnableMouse(true)
  f:SetMovable(true)
  f:SetClampedToScreen(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", f.StartMoving)
  f:SetScript("OnDragStop", f.StopMovingOrSizing)
  UI.RoundBox(f, { radius = 10, bottom = { 0.02, 0.02, 0.01, 0.96 }, top = { 0.12, 0.09, 0.06, 0.96 },
    border = { 1, 0.82, 0, 0.85 }, sweep = true })
  tinsert(UISpecialFrames, "DuskfallTintLab")
  local controls = {}
  local function ctl(c) controls[#controls + 1] = c return c end
  local function changed()
    if not f.out then return end   -- controls being built
    TL.Apply()
    f.out:SetText(output())
  end

  local head = UI.Label(f, "Tint lab (testing)  -  drag to move, ESC closes, /dusk tintlab reset = normal", "GameFontNormal")   --noloc
  head:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -12)

  local wx = ctl(UI.Segmented(f, 300, { items = function()
      local t = {}
      for _, w in ipairs(WEATHERS) do t[#t + 1] = { w[1], w[2] } end
      return t
    end,
    get = function() return db().weather end,
    set = function(v) db().weather = v f:RefreshAll() changed() end }))
  wx:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -38)

  local function cur() local x = db() return x.sets[x.weather] end
  local function partColumn(key, title, x)
    local h = UI.Label(f, title, "GameFontNormal")
    h:SetPoint("TOPLEFT", f, "TOPLEFT", x, -76)
    local seg = ctl(UI.Segmented(f, 220, { items = function()
        local t = {}
        for _, m in ipairs(MODES) do t[#t + 1] = { m[1], m[2] } end
        return t
      end,
      get = function() return cur()[key][1] end,
      set = function(v) cur()[key][1] = v changed() end }))
    seg:SetPoint("TOPLEFT", h, "BOTTOMLEFT", 0, -6)
    local prev = seg
    for i, c in ipairs({ "Red", "Green", "Blue" }) do   --noloc
      local s = ctl(UI.Slider(f, 300, { label = c, min = 0, max = 1, step = 0.05,
        get = function() return cur()[key][i + 1] end,
        onChange = function(v) cur()[key][i + 1] = v changed() end }))
      s:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", 0, -8)
      prev = s
    end
  end
  partColumn("border", "Border (outer frame)", 14)   --noloc
  partColumn("inside", "Inside art", 340)   --noloc

  local grey = ctl(UI.Slider(f, 300, { label = "Grey-out (tinted art)", min = 0, max = 1, step = 0.05,   --noloc
    get = function() return cur().grey end,
    onChange = function(v) cur().grey = v changed() end }))
  grey:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -278)
  local icons = ctl(UI.Switch(f, { label = "Icons follow the inside art", tip = "Off: item and spell icons keep their colour.",   --noloc
    get = function() return db().iconsFollow end,
    set = function(v) db().iconsFollow = v and true or nil changed() end }))
  icons:SetPoint("TOPLEFT", f, "TOPLEFT", 340, -290)

  -- Frames: Blizzard ticks, then the picked ones with an X
  local fh = UI.Label(f, "Frames", "GameFontNormal")   --noloc
  fh:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -334)
  local prev = fh
  for _, b in ipairs(BLIZZ) do
    local sw = ctl(UI.Switch(f, { label = b[2],
      get = function() return db().ticks[b[1]] end,
      set = function(v) db().ticks[b[1]] = v and true or nil changed() end }))
    sw:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", 0, -4)
    prev = sw
  end
  local pick = UI.Button(f, "Pick frame", 120, function()   --noloc
    f.hint:SetText("Click any part of the UI (right-click cancels)")   --noloc
    picker.mode = "pick"
    picker:RegisterEvent("GLOBAL_MOUSE_DOWN")
  end)
  pick:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", 0, -8)
  local exclude = UI.Button(f, "Exclude frame", 120, function()   --noloc
    f.hint:SetText("Click the part to leave alone (right-click cancels)")   --noloc
    picker.mode = "exclude"
    picker:RegisterEvent("GLOBAL_MOUSE_DOWN")
  end)
  exclude:SetPoint("TOPLEFT", pick, "BOTTOMLEFT", 0, -6)
  UI.Tooltip(exclude, "Exclude frame", "The exact part you click, and everything under it, is never tinted.")   --noloc
  f.hint = UI.Label(f, "", "GameFontHighlightSmall")
  f.hint:SetPoint("LEFT", fh, "RIGHT", 12, 0)
  f.hint:SetTextColor(1, 0.62, 0.25)

  local rows = {}
  local function refreshPicked()
    for _, r in ipairs(rows) do r:Hide() end
    local list = {}
    for i, n in ipairs(db().picked) do list[#list + 1] = { n, function() table.remove(db().picked, i) end } end
    for i, fr in ipairs(session) do
      list[#list + 1] = { (fr:GetDebugName() or "?") .. " (until reload)", function() table.remove(session, i) end }   --noloc
    end
    for i, n in ipairs(db().excluded) do
      list[#list + 1] = { "|cffff9f40" .. n .. " (excluded)|r", function() table.remove(db().excluded, i) end }   --noloc
    end
    for i, fr in ipairs(sessionEx) do
      list[#list + 1] = { "|cffff9f40" .. (fr:GetDebugName() or "?") .. " (excluded, until reload)|r", function() table.remove(sessionEx, i) end }   --noloc
    end
    -- two columns of 6 (Dukul: the 7th and later were not shown); the last row says how many more
    local MAX = 12
    for i, it in ipairs(list) do
      if i > MAX then break end
      local r = rows[i]
      if not r then
        r = CreateFrame("Frame", nil, f)
        r:SetSize(220, 18)
        r:SetPoint("TOPLEFT", f, "TOPLEFT", 190 + math.floor((i - 1) / 6) * 230, -352 - ((i - 1) % 6) * 20)
        r.x = UI.ClearX(r, 14)
        r.x:SetPoint("LEFT", r, "LEFT", 0, 0)
        r.text = UI.Label(r, "", "GameFontHighlightSmall")
        r.text:SetPoint("LEFT", r.x, "RIGHT", 6, 0)
        rows[i] = r
      end
      r.text:SetText(it[1])
      if i == MAX and #list > MAX then r.text:SetText(it[1] .. string.format("  (+%d more)", #list - MAX)) end   --noloc
      r.text:SetWidth(196)
      r.text:SetWordWrap(false)
      r.x:SetScript("OnClick", function() it[2]() refreshPicked() changed() end)
      r:Show()
    end
  end

  -- Copy box: the values per weather, to hand over
  local oh = UI.Label(f, "Copy (Ctrl+C)", "GameFontNormal")   --noloc
  oh:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -510)
  local out = CreateFrame("EditBox", nil, f)
  out:SetMultiLine(true)
  out:SetAutoFocus(false)
  out:SetFontObject("GameFontHighlightSmall")
  out:SetPoint("TOPLEFT", oh, "BOTTOMLEFT", 0, -4)
  out:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -14, 10)
  out:SetScript("OnEscapePressed", out.ClearFocus)
  out:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)
  out:SetScript("OnTextChanged", function(self, user) if user then self:SetText(output()) self:HighlightText() end end)
  f.out = out

  local apply = UI.Button(f, "Apply again", 110, changed)   --noloc
  apply:SetPoint("TOPRIGHT", f, "TOPRIGHT", -14, -36)
  local reset = UI.Button(f, "Normal", 90, function() TL.Reset() end)   --noloc
  reset:SetPoint("RIGHT", apply, "LEFT", -8, 0)
  local defaults = UI.Button(f, "Defaults", 90, function()   --noloc
    db().sets[db().weather] = copy(DEFAULTS[db().weather])
    f:RefreshAll()
    changed()
  end)
  defaults:SetPoint("RIGHT", reset, "LEFT", -8, 0)

  function f:RefreshAll()
    for _, c in ipairs(controls) do if c.Refresh then ns.Safe(c.Refresh, "tintlab", c) end end
    refreshPicked()
    out:SetText(output())
  end
  f:SetScript("OnHide", disarm)   -- ESC, the toggle and reset all close it: no armed picker left behind
  f:Hide()
end

function TL.Toggle()
  if not panel then build() end
  if panel:IsShown() then panel:Hide() return end
  panel:Show()
  panel:RefreshAll()
  TL.Apply()
end

function TL.Command(arg)
  if arg == "reset" or arg == "off" or arg == "normal" then
    TL.Reset()
    if panel then panel:Hide() end
    ns.Print("Tint lab: back to normal.")   --noloc
  else
    TL.Toggle()
  end
end
