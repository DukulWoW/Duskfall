-- Duskfall UI/LookEditor.lua: the Look editor (B-04c). Opens over the whole Places tab when a
-- Look is clicked (Back / ESC returns to the list). Two columns:
--   left:  Values (set checkbox, slider, number box, L["LE_CURRENT"] per channel; Absolute; Copy /
--          Paste), actions (Preview, Revert, Duplicate, Up, Down, Delete), Where list
--   right: When (Any / Yes / No per condition, Time with Custom From / To), what the Look does here now
-- Every edit saves at once and re-evaluates (instant, throttled to 25 a second), so a Look that
-- matches where you stand changes the screen while you drag. Revert = back to how it was on open.
-- Scope: UI.ScopeDropdown (Global or characters, Copy / Paste scope, Apply to all Looks).
-- Public: E.Create(parent, hooks) -> editor; editor:Open(look, placeKey), editor:Close(),
--         editor:RefreshNow(). hooks = { onClose = fn(), onOpen = fn(look) }
local ADDON, ns = ...
local UI, C, S, D, R = ns.UI, ns.Channels, ns.Situations, ns.Detect, ns.Resolver
local L = ns.L
local E = {}
ns.LookEditor = E

local COL_W = 350
local COL2_X = 386
local PREVIEW_SECONDS = 10
local STEP = { gamma = 0.01, brightness = 1, contrast = 1, bloom = 0.01 }
local GREY = "|cff9d9d9d"

-- Icon file per row (Assets/Icons, Dukul, 1.4.0), before the word
local FLAG_ICON = { indoors = "inside-icon", combat = "in-combat" }
local function iconLabel(key, text) return UI.IconText(key, 1, 0.82, 0, 18) .. " " .. text end
local FLAGS = {
  { "indoors", L["INDOORS"] }, { "resting", L["LE_RESTING"], L["LE_RESTING_TIP"] }, { "combat", L["LE_COMBAT"], L["LE_COMBAT_TIP"] },
  { "mounted", L["LE_MOUNTED"], L["LE_MOUNTED_TIP"] }, { "swimming", L["LE_SWIMMING"], L["LE_SWIMMING_TIP"] },
  { "underwater", L["UNDERWATER"], L["LE_UNDERWATER_TIP"] }, { "ghost", L["LE_GHOST"], L["LE_GHOST_TIP"] },
  { "torch", L["LE_TORCH"], L["LE_TORCH_TIP"] },   -- 1.3.2
  { "fishing", L["LE_FISHING"], L["LE_FISHING_TIP"] }, { "camping", L["LE_CAMPING"], L["LE_CAMPING_TIP"] },   -- 1.4.0
}
-- Weather (1.3.2): any bad weather, one kind, or clear ("weather", "weather:<kind>", "!weather")
local WEATHERS = { { "any", L["LE_ANY"] }, { "bad", L["WX_BAD"] }, { "rain", L["WX_RAIN"] }, { "snow", L["WX_SNOW"] },
                   { "sand", L["WX_SAND"] }, { "other", L["WX_OTHER"] }, { "clear", L["WX_CLEAR"] } }
local ANY_YES_NO = { { "any", L["LE_ANY"] }, { "yes", L["LE_YES"] }, { "no", L["LE_NO"] } }
local TIMES = { { "any", L["LE_ANY"] }, { "dawn", L["PERIOD_DAWN"] }, { "day", L["PERIOD_DAY"] }, { "dusk", L["PERIOD_DUSK"] },
                { "night", L["PERIOD_NIGHT"] }, { "custom", L["LE_CUSTOM"] } }
-- No arenas or scenarios on Forever (Dukul checked, 1.4.1): not offered; old settings with them still load
local ITYPES = { "itype:party", "itype:raid", "itype:pvp" }
local KIND_LABEL = { sub = L["KIND_SUB"], zone = L["KIND_ZONE"], instance = L["KIND_INSTANCE"] }

-- Helpers ----------------------------------------------------------------------------------------
local deepCopy = UI.DeepCopy

local function round(k, v) return tonumber(C.Format(k, v)) end

local function baseOf(k)
  local b = ns.db.baseline or {}
  return b[k] or C.Read(k) or 0
end

-- The slider range of a channel: the channel's own range, or as offsets from the baseline.
local function range(k, absolute)
  local ch = C.byKey[k]
  if absolute then return ch.min, ch.max end
  local b = baseOf(k)
  return round(k, ch.min - b), round(k, ch.max - b)
end

local function bare(s) return (s:gsub("^[~!]+", "")) end

-- When: one flag as "any" / "yes" / "no" ("outdoors" counts as indoors: no).
local function flagState(look, f)
  for _, s in ipairs(look.when or {}) do
    if s:sub(1, 1) ~= "~" then
      local neg = s:sub(1, 1) == "!"
      local b = bare(s)
      if b == f then if neg then return "no" end return "yes" end
      if f == "indoors" and b == "outdoors" then if neg then return "yes" end return "no" end
    end
  end
  return "any"
end

local function setFlag(look, f, v)
  local keep = {}
  for _, s in ipairs(look.when or {}) do
    local b = bare(s)
    if not (b == f or (f == "indoors" and b == "outdoors")) then keep[#keep + 1] = s end
  end
  if v == "yes" then keep[#keep + 1] = f elseif v == "no" then keep[#keep + 1] = "!" .. f end
  look.when = keep
end

local function isWeather(b) return b == "weather" or b:find("^weather:") ~= nil end

local function weatherState(look)
  for _, s in ipairs(look.when or {}) do
    if s:sub(1, 1) ~= "~" then
      local neg = s:sub(1, 1) == "!"
      local b = bare(s)
      if b == "weather" then return neg and "clear" or "bad" end
      local kind = b:match("^weather:(%a+)$")
      if kind and not neg then return kind end
    end
  end
  return "any"
end

local function setWeather(look, v)
  local keep = {}
  for _, s in ipairs(look.when or {}) do
    if not isWeather(bare(s)) then keep[#keep + 1] = s end
  end
  if v == "bad" then keep[#keep + 1] = "weather"
  elseif v == "clear" then keep[#keep + 1] = "!weather"
  elseif v ~= "any" then keep[#keep + 1] = "weather:" .. v end
  look.when = keep
end

local function timeEntry(look)
  for _, s in ipairs(look.when or {}) do
    if s:sub(1, 1) ~= "~" then
      local neg = s:sub(1, 1) == "!"
      local rest = bare(s):match("^time:(.+)$")
      if rest then return rest, neg end
    end
  end
  return nil
end

-- "any", a period, "custom", or "other" (a negated time from /dusk save, shown as it is).
local function timeState(look)
  local rest, neg = timeEntry(look)
  if not rest then return "any" end
  if neg then return "other" end
  if rest:find("-", 1, true) then return "custom" end
  return rest
end

local function customRange(look)
  local rest = timeEntry(look)
  local h1, m1, h2, m2 = (rest or ""):match("^(%d+):(%d+)%-(%d+):(%d+)$")
  if h1 then return tonumber(h1), tonumber(m1), tonumber(h2), tonumber(m2) end
  local b = ns.cfg.buckets
  return b.night, 0, b.dawn, 0
end

local function setTime(look, str)
  local keep = {}
  for _, s in ipairs(look.when or {}) do
    if not bare(s):match("^time:") then keep[#keep + 1] = s end
  end
  if str then keep[#keep + 1] = str end
  look.when = keep
end

local function customString(h1, m1, h2, m2)
  return string.format("time:%02d:%02d-%02d:%02d", h1, m1, h2, m2)
end

-- "Raven Hill (Duskwood)", "Duskwood (zone)", "The Deadmines (instance)", "All dungeons".
-- The kind of place as an icon before the name (1.4.1, Dukul), gold as in the Presets list; so no
-- "(zone)" after it. A part of a zone still names its zone.
local function whereLabel(key)
  local P = ns.PlaceUI
  local k = P.kindOf(key)
  local icon = P.placeIcon(key)
  icon = icon ~= "" and (icon .. " ") or ""
  if k == "sub" then return icon .. P.placeName(key) .. GREY .. "  (" .. P.zoneName(P.zoneKeyOf(key)) .. ")|r" end
  return icon .. P.placeName(key)
end

-- Create -----------------------------------------------------------------------------------------
function E.Create(parent, hooks)
  hooks = hooks or {}
  local ed = CreateFrame("Frame", nil, parent)
  ed:SetAllPoints()
  ed:Hide()

  -- An empty stand-in until the first Open: the widgets read their getters while being built
  local look = { where = {}, when = {}, values = {}, scope = { global = true } }
  local placeKey, snapshot
  local previewEnd, previewTicker
  local controls = {}            -- everything with :Refresh()
  local loading = false          -- true while the controls are filled from the Look
  local function add(c) controls[#controls + 1] = c return c end

  -- Saving and re-evaluating -----------------------------------------------------------------
  local pending = false
  local refreshNow, refreshPreviewButton

  local function previewTarget()
    local target, _, _, cands = R.Resolve(D.state.env or S.Snapshot())
    -- Adds on top (1.4.0): what wins here plus this Look's change at full strength
    local mine
    if look.stack then
      for _, c in ipairs(cands or {}) do if c.look == look then mine = c end end
    end
    for _, ch in ipairs(C.list) do
      local k = ch.key
      local v = look.values and tonumber(look.values[k])
      if v ~= nil then
        if look.stack then target[k] = C.Clamp(k, target[k] - (mine and v * (mine.share or 1) or 0) + v)
        else
          -- the add-ons that count here go on top, as R.Resolve does (1.5.0: Nothing on top changes them)
          local add = R.Adds(cands, k)
          if look.absolute then target[k] = C.Clamp(k, v + add) else target[k] = C.Clamp(k, baseOf(k) + v + add) end
        end
      end
    end
    return target
  end

  local function startPreview(keepTime)
    local left = PREVIEW_SECONDS
    if keepTime and previewEnd then left = math.max(0.5, previewEnd - GetTime()) end
    previewEnd = GetTime() + left
    D.Preview(previewTarget(), left)
    if not previewTicker then
      previewTicker = C_Timer.NewTicker(0.25, function()
        if not D.state.preview or not previewEnd or GetTime() >= previewEnd then
          previewEnd = nil
          if previewTicker then previewTicker:Cancel() previewTicker = nil end
        end
        refreshPreviewButton()
      end)
    end
    refreshPreviewButton()
  end

  local function stopPreview()
    if previewTicker then previewTicker:Cancel() previewTicker = nil end
    if previewEnd then
      previewEnd = nil
      D.Preview(nil)
    end
    refreshPreviewButton()
  end

  local function apply()
    if loading or pending then return end
    pending = true
    C_Timer.After(0.04, function()
      pending = false
      if previewEnd then
        startPreview(true)
      else
        D.ClearHolds()
        D.state.target = nil
        D.Evaluate("edit")
      end
    end)
  end

  local function refreshAll()
    loading = true
    for _, c in ipairs(controls) do ns.Safe(c.Refresh, "editor", c) end
    loading = false
    refreshNow()
  end

  -- Header -------------------------------------------------------------------------------------
  local back = UI.BackButton(ed, 24, { tip = L["BTN_BACK"], tipSub = L["LE_BACK_TIP"], onClick = function() ed:Close() end })
  back:SetPoint("TOPLEFT", ed, "TOPLEFT", 12, -10)
  local title = UI.Header(ed, L["LE_TITLE"])
  title:SetFontObject("GameFontNormalLarge")
  UI.Slug(title)
  title:SetPoint("LEFT", back, "RIGHT", 8, 0)
  local from = UI.Label(ed, "")
  from:SetPoint("LEFT", title, "RIGHT", 12, 0)
  from:SetPoint("RIGHT", ed, "RIGHT", -12, 0)
  from:SetWordWrap(false)
  from:SetTextColor(0.7, 0.7, 0.7)

  local nameLbl = UI.Label(ed, L["LE_NAME"], "GameFontNormalSmall")
  nameLbl:SetPoint("TOPLEFT", ed, "TOPLEFT", 12, -48)
  local name = CreateFrame("EditBox", nil, ed, "InputBoxTemplate")
  -- The box starts after the label, and gives up what a long translated label takes
  local nameX = math.max(44, math.ceil(nameLbl:GetUnboundedStringWidth()) + 10)
  name:SetSize(220 - (nameX - 44), 20)
  name:SetPoint("LEFT", nameLbl, "LEFT", nameX, 0)
  name:SetAutoFocus(false)
  name:SetMaxLetters(60)
  name:SetScript("OnTextChanged", function(self, user)
    if not user or loading then return end
    local t = (self:GetText() or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if t ~= "" then look.name = t end
  end)
  name:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
  name:SetScript("OnEscapePressed", function(self)
    self:SetText(look.name or "")
    self:ClearFocus()
  end)
  name:SetScript("OnEditFocusLost", function(self) self:SetText(look.name or "") end)
  add({ Refresh = function() name:SetText(look.name or "") name:SetCursorPosition(0) end })

  local onCheck = add(UI.Check(ed, { label = L["LE_ON"], tip = L["LOOK_OFF_TIP"],
    get = function() return look.on ~= false end,
    set = function(v) look.on = v apply() end }))
  onCheck:SetPoint("LEFT", name, "RIGHT", 14, 0)

  local scopeLbl = UI.Label(ed, L["LE_SCOPE"], "GameFontNormalSmall")
  scopeLbl:SetPoint("LEFT", onCheck, "RIGHT", 50, 0)
  local scopeDD = add(UI.ScopeDropdown(ed, 220, {
    tip = L["LE_SCOPE_TIP"],
    get = function() return look.scope end,
    set = function(sc)
      look.scope = sc
      apply()
    end,
    extra = function(root)
      root:CreateButton(L["LE_SCOPE_ALL"], function()
        local style = R.ActiveStyle()
        UI.Confirm(L["LE_SCOPE_ALL_CONFIRM"]:format(style.name or "?", UI.ScopeText(look.scope)), function()
          for _, l in ipairs(style.looks) do l.scope = UI.DeepCopy(look.scope) end
          apply()
        end)
      end)
    end }))
  scopeDD:SetPoint("LEFT", scopeLbl, "RIGHT", 8, 0)

  local rule = ed:CreateTexture(nil, "ARTWORK")
  rule:SetColorTexture(1, 0.82, 0, 0.25)
  rule:SetHeight(1)
  rule:SetPoint("TOPLEFT", ed, "TOPLEFT", 12, -70)
  rule:SetPoint("TOPRIGHT", ed, "TOPRIGHT", -12, -70)

  -- Values (left column) ---------------------------------------------------------------------
  local col1 = CreateFrame("Frame", nil, ed)
  col1:SetPoint("TOPLEFT", ed, "TOPLEFT", 12, -78)
  col1:SetPoint("BOTTOMLEFT", ed, "BOTTOMLEFT", 12, 6)
  col1:SetWidth(COL_W)

  local valHead = UI.Header(col1, L["LE_VALUES"])
  valHead:SetPoint("TOPLEFT", col1, "TOPLEFT", 0, -4)

  local absCheck = add(UI.Check(col1, { label = L["LE_ABSOLUTE"],
    tip = L["LE_ABSOLUTE_TIP"],
    get = function() return look.absolute end,
    set = function(v)
      -- Converted so the screen stays the same
      look.values = look.values or {}
      for _, ch in ipairs(C.list) do
        local k = ch.key
        local x = tonumber(look.values[k])
        if x ~= nil then
          if v and not look.absolute then look.values[k] = round(k, C.Clamp(k, baseOf(k) + x))
          elseif not v and look.absolute then look.values[k] = round(k, x - baseOf(k)) end
        end
      end
      look.absolute = v and true or false
      refreshAll()
      apply()
    end }))
  absCheck:SetPoint("LEFT", valHead, "RIGHT", 16, 0)
  -- Adds on top always uses offsets (1.4.0)
  add({ Refresh = function() absCheck:SetEnabled(not look.stack) end })

  local paste
  local copy = UI.Button(col1, L["BTN_COPY"], 56, function()
    ns.valueClip = { absolute = look.absolute and true or false, values = deepCopy(look.values or {}) }
    paste:SetEnabled(true)
  end, 20)
  copy:SetPoint("TOPRIGHT", col1, "TOPRIGHT", -62, -2)
  UI.Tooltip(copy, L["COPY_VALUES"], L["LE_COPY_TIP"])
  paste = UI.Button(col1, L["BTN_PASTE"], 56, function()
    local clip = ns.valueClip
    if not clip then return end
    local out = {}
    for k, x in pairs(clip.values) do
      x = tonumber(x)
      if x ~= nil and C.byKey[k] then
        if clip.absolute == (look.absolute and true or false) then out[k] = x
        elseif look.absolute then out[k] = round(k, C.Clamp(k, baseOf(k) + x))
        else out[k] = round(k, x - baseOf(k)) end
      end
    end
    look.values = out
    refreshAll()
    apply()
  end, 20)
  paste:SetPoint("TOPRIGHT", col1, "TOPRIGHT", 0, -2)
  UI.Tooltip(paste, L["PASTE_VALUES"], L["LE_PASTE_TIP"])
  add({ Refresh = function() paste:SetEnabled(ns.valueClip ~= nil) end })

  local function channelRow(ch, y)
    local k = ch.key
    local row = CreateFrame("Frame", nil, col1)
    row:SetPoint("TOPLEFT", col1, "TOPLEFT", 0, y)
    row:SetSize(COL_W, 28)
    local set = UI.Switch(row, {})
    set:SetPoint("LEFT", row, "LEFT", 0, 0)
    UI.Tooltip(set, ch.label, L["LE_SETS_TIP"]:format(ch.label))
    -- The value's icon in place of its name, so the slider is longer (1.4.0, Dukul); the hover names it
    local lbl = UI.IconLabel(row, k, 18, ch.label, ns.HasL("SP_TIP_" .. k:upper()) and L["SP_TIP_" .. k:upper()] or nil)
    lbl:SetPoint("LEFT", set, "RIGHT", 6, 0)
    local cur = UI.Button(row, L["LE_CURRENT"], 60, nil, 20)
    cur:SetPoint("RIGHT", row, "RIGHT", 0, 0)
    UI.Tooltip(cur, L["LE_USE_CURRENT"], L["LE_USE_CURRENT_TIP"]:format(ch.label))
    local box = CreateFrame("EditBox", nil, row, "InputBoxTemplate")
    box:SetSize(44, 20)
    box:SetPoint("RIGHT", cur, "LEFT", -8, 0)
    box:SetAutoFocus(false)
    box:SetJustifyH("CENTER")
    local muted = false
    local lo, hi = 0, 1
    local slVal = 0
    local setValue
    -- Our own slider (Dukul): the channel's gradient, < > steppers, the mark at "no change"
    -- (0 for offsets, your baseline for fixed values)
    local g = UI.CHANNEL_GRADIENT[k]
    local sl = UI.LightSlider(row, 10, { labelW = 0, valueW = 0, min = lo, max = hi, step = STEP[k],
      from = g.from, to = g.to, steppers = true, lineH = 12,
      get = function() return slVal end,
      set = function(v)
        slVal = v
        if muted or loading then return end
        local n = round(k, lo + math.floor((v - lo) / STEP[k] + 0.5) * STEP[k])
        -- Moving a greyed slider switches its value on (1.4.1, Dukul: saves the click on the switch)
        if look.values == nil or look.values[k] == nil then
          setValue(n)
          row:Refresh()
          return
        end
        if n == look.values[k] then return end
        setValue(n)
      end })
    sl:SetPoint("LEFT", lbl, "RIGHT", 4, 0)
    sl:SetPoint("RIGHT", box, "LEFT", -8, 0)
    local function show(v)
      if v == nil then
        box:SetText("-")
        return
      end
      local s = C.Format(k, v)
      if not look.absolute and v >= 0 then s = "+" .. s end
      box:SetText(s)
    end
    setValue = function(v)
      look.values = look.values or {}
      if v ~= nil then v = round(k, math.max(lo, math.min(hi, v))) end
      look.values[k] = v
      show(v)
      apply()
    end
    set.onToggle = function(self)
      if self:GetChecked() then
        local start = 0
        if look.absolute then start = round(k, baseOf(k)) end
        setValue(start)
      else
        setValue(nil)
      end
      row:Refresh()
    end
    cur:SetScript("OnClick", function()
      local v = C.Read(k)
      if v == nil then return end
      if not look.absolute then v = v - baseOf(k) end
      setValue(v)
      row:Refresh()
    end)
    box:SetScript("OnEnterPressed", function(self)
      local v = tonumber(((self:GetText() or ""):gsub("^%+", "")))
      self:ClearFocus()
      if v == nil then row:Refresh() return end
      setValue(v)
      row:Refresh()
    end)
    box:SetScript("OnEscapePressed", function(self) self:ClearFocus() row:Refresh() end)
    box:SetScript("OnEditFocusLost", function() row:Refresh() end)

    function row:Refresh()
      lo, hi = range(k, look.absolute)
      local v = look.values and tonumber(look.values[k])
      local on = v ~= nil
      set:SetChecked(on, true)
      muted = true
      local start = v
      if start == nil then
        if look.absolute then start = baseOf(k) else start = 0 end
      end
      start = math.max(lo, math.min(hi, start))
      sl:SetRange(lo, hi, look.absolute and baseOf(k) or 0)
      slVal = start
      sl:SetValue(start, true)
      sl:SetDimmed(not on)   -- greyed while off, but a drag / click / arrow switches it on
      muted = false
      pcall(box.SetEnabled, box, on)
      show(v)
      lbl:SetAlpha(on and 1 or 0.4)
    end
    return row
  end

  for i, ch in ipairs(C.list) do
    add(channelRow(ch, -26 - (i - 1) * 30))
  end

  local baseNote = UI.Label(col1, "")
  baseNote:SetPoint("TOPLEFT", col1, "TOPLEFT", 0, -26 - #C.list * 30 - 2)
  baseNote:SetPoint("RIGHT", col1, "RIGHT", 0, 0)
  baseNote:SetTextColor(0.65, 0.65, 0.65)
  add({ Refresh = function()
    if look.absolute then
      baseNote:SetText(L["LE_FIXED_NOTE"])
    else
      local b = {}
      for _, ch in ipairs(C.list) do b[#b + 1] = ch.short .. " " .. C.Format(ch.key, baseOf(ch.key)) end
      baseNote:SetText(L["LE_OFFSETS_NOTE"]:format(table.concat(b, "  ")))
    end
  end })

  -- Actions ----------------------------------------------------------------------------------
  local actY = -26 - #C.list * 30 - 26
  local previewBtn = UI.Button(col1, L["LE_PREVIEW"], 110, function()
    if previewEnd then stopPreview() else startPreview(false) end
  end)
  previewBtn:SetPoint("TOPLEFT", col1, "TOPLEFT", 0, actY)
  UI.Tooltip(previewBtn, L["LE_PREVIEW"], L["LE_PREVIEW_TIP"]:format(PREVIEW_SECONDS))
  refreshPreviewButton = function()
    if previewEnd then
      previewBtn:SetText(L["LE_STOP"]:format(math.max(0, math.ceil(previewEnd - GetTime()))))
    else
      previewBtn:SetText(L["LE_PREVIEW"])
    end
  end

  local revert = UI.Button(col1, L["LE_REVERT"], 110, function()
    if not snapshot then return end
    for kk in pairs(look) do look[kk] = nil end
    for kk, v in pairs(deepCopy(snapshot)) do look[kk] = v end
    refreshAll()
    apply()
  end)
  revert:SetPoint("LEFT", previewBtn, "RIGHT", 10, 0)
  UI.Tooltip(revert, L["LE_REVERT"], L["LE_REVERT_TIP"])

  local function styleIndex()
    local style = R.ActiveStyle()
    for i, l in ipairs(style.looks) do if l == look then return i, style end end
    return nil, style
  end

  local dup = UI.Button(col1, L["LE_DUPLICATE"], 110, function()
    local i, style = styleIndex()
    local copyLook = deepCopy(look)
    copyLook.id = ns.NewID("l")
    copyLook.name = L["LE_COPY_NAME"]:format(look.name or L["LE_LOOK"])
    table.insert(style.looks, (i or #style.looks) + 1, copyLook)
    ed:Open(copyLook, placeKey)
    apply()
  end)
  dup:SetPoint("LEFT", revert, "RIGHT", 10, 0)
  UI.Tooltip(dup, L["LE_DUPLICATE"], L["LE_DUPLICATE_TIP"])

  local orderLbl
  local function move(dir)
    local i, style = styleIndex()
    if not i then return end
    local j = i + dir
    if j < 1 or j > #style.looks then return end
    style.looks[i], style.looks[j] = style.looks[j], style.looks[i]
    refreshAll()
    apply()
  end
  local up = UI.Button(col1, L["LE_UP"], 52, function() move(-1) end)
  up:SetPoint("TOPLEFT", previewBtn, "BOTTOMLEFT", 0, -8)
  local down = UI.Button(col1, L["LE_DOWN"], 52, function() move(1) end)
  down:SetPoint("LEFT", up, "RIGHT", 6, 0)
  UI.Tooltip(up, L["LE_MOVE_UP"], L["LE_ORDER_TIP"])
  UI.Tooltip(down, L["LE_MOVE_DOWN"], L["LE_ORDER_TIP"])
  orderLbl = UI.Label(col1, "")
  orderLbl:SetPoint("LEFT", down, "RIGHT", 8, 0)
  orderLbl:SetTextColor(0.65, 0.65, 0.65)
  add({ Refresh = function()
    local i, style = styleIndex()
    up:SetEnabled(i ~= nil and i > 1)
    down:SetEnabled(i ~= nil and i < #style.looks)
    orderLbl:SetText(i and L["LE_ORDER"]:format(i, #style.looks) or "")
  end })

  local del = UI.Button(col1, L["BTN_DELETE"], 110, function()
    UI.Confirm(L["LOOK_DELETE_CONFIRM"]:format(look.name or "?"), function()
      local i, style = styleIndex()
      if i then table.remove(style.looks, i) end
      stopPreview()
      D.ClearHolds()
      D.state.target = nil
      D.Evaluate("edit")
      ed:Close()
    end)
  end)
  del:SetKind("danger")
  del:SetPoint("TOPLEFT", dup, "BOTTOMLEFT", 0, -8)

  -- Where (left column, bottom) --------------------------------------------------------------
  local whereY = actY - 68
  local whereHead = UI.Header(col1, L["LE_WHERE"])
  whereHead:SetPoint("TOPLEFT", col1, "TOPLEFT", 0, whereY)
  local whereTip = UI.Label(col1, L["LE_ANY_OF"])
  whereTip:SetPoint("LEFT", whereHead, "RIGHT", 8, 0)
  whereTip:SetTextColor(0.65, 0.65, 0.65)

  -- Nothing on top (1.5.0, Siveon's idea): this setting turns off the time-of-day and / or weather
  -- settings that add on top for less specific places (Core/Resolver.lua ignoreAdds). Ticks in one
  -- dropdown at the header's right (no room for two switches); greyed while Where has no place.
  local IGNORE_ITEMS = { { "time", L["LE_IGNORE_TIME"] }, { "weather", L["LE_IGNORE_WEATHER"] } }
  local function hasPlace()
    for _, s in ipairs(look.where or {}) do if s:sub(1, 1) ~= "~" then return true end end
    return false
  end
  local ignoreDD = add(UI.Dropdown(col1, 190, { label = "", tipTitle = L["LE_IGNORE"], tip = L["LE_IGNORE_TIP"],
    multi = true, items = IGNORE_ITEMS,
    isOn = function(v) return type(look.ignore) == "table" and look.ignore[v] == true end,
    toggle = function(v)
      local ig = type(look.ignore) == "table" and look.ignore or {}
      if ig[v] then ig[v] = nil else ig[v] = true end
      look.ignore = next(ig) and ig or nil
      apply()
    end,
    summary = function()
      local on = {}
      for _, it in ipairs(IGNORE_ITEMS) do
        if type(look.ignore) == "table" and look.ignore[it[1]] then on[#on + 1] = it[2] end
      end
      if #on == 0 then return L["LE_IGNORE_NONE"] end
      return L["LE_IGNORE_FMT"]:format(table.concat(on, L["KH_SEP"]))
    end }))
  -- the box level with the header, 20 high so it stays inside the card above the places box
  ignoreDD._dd:SetHeight(20)
  -- the template places its text for its own height: centre it again in the lower box (Dukul,
  -- 1.5.0: it sat off-centre), up to the arrow on the right, the template's left inset kept
  do
    local dd = ignoreDD._dd
    if dd.Text and dd.Arrow then
      local _, _, _, x = dd.Text:GetPoint(1)
      dd.Text:ClearAllPoints()
      dd.Text:SetPoint("LEFT", dd, "LEFT", x or 9, 0)
      dd.Text:SetPoint("RIGHT", dd.Arrow, "LEFT", -2, 0)
    end
  end
  ignoreDD:SetPoint("TOPRIGHT", col1, "TOPRIGHT", 0, whereY + 16 + 4)
  function ignoreDD:RefreshState()
    local on = hasPlace()
    self._dd:SetEnabled(on)
    self:SetAlpha(on and 1 or 0.45)
  end

  local wArea = CreateFrame("Frame", nil, col1)
  wArea:SetPoint("TOPLEFT", col1, "TOPLEFT", 0, whereY - 18)
  wArea:SetPoint("RIGHT", col1, "RIGHT", 0, 0)   -- the scroll bar inside the box (1.4.1, Dukul)
  -- 5 rows (1.4.0: the cards reach down to the page's bottom margin), plus room around them so the
  -- switches' glow is not cut off (1.4.1, Dukul): rows 21 high, 3 px above and below, 6 px left
  local W_ROW, W_PAD, W_LEFT = 21, 3, 6
  wArea:SetHeight(W_ROW * 5 + 2 * W_PAD)
  UI.RoundBox(wArea, { radius = 8, bottom = { 0, 0, 0, 0.32 }, top = { 0, 0, 0, 0.22 } })
  local wBox = CreateFrame("Frame", nil, wArea, "WowScrollBoxList")
  -- Inside the box, its right edge; the list makes room for it only while it shows (Dukul: empty
  -- space on the right when there was no bar)
  local wScroll = CreateFrame("EventFrame", nil, wArea, "MinimalScrollBar")
  wScroll:SetPoint("TOPRIGHT", wArea, "TOPRIGHT", -6, -6)
  wScroll:SetPoint("BOTTOMRIGHT", wArea, "BOTTOMRIGHT", -6, 6)
  local function fitBox()
    wBox:ClearAllPoints()
    wBox:SetPoint("TOPLEFT", wArea, "TOPLEFT", 0, 0)
    wBox:SetPoint("BOTTOMRIGHT", wArea, "BOTTOMRIGHT", wScroll:IsShown() and -18 or 0, 0)
  end
  fitBox()
  wScroll:HookScript("OnShow", fitBox)
  wScroll:HookScript("OnHide", fitBox)
  local wEmpty = UI.Label(wArea, L["LE_NO_PLACES"])
  wEmpty:SetPoint("CENTER")
  wEmpty:SetTextColor(1, 0.62, 0.25)

  local refreshWhere
  local wView = CreateScrollBoxListLinearView(W_PAD, W_PAD, W_LEFT, 0, 0)
  wView:SetElementExtent(W_ROW)
  wView:SetElementInitializer("Frame", function(row, e)
    if not row.name then
      row.on = UI.Switch(row, {})
      row.on:SetPoint("LEFT", row, "LEFT", 2, 0)
      UI.Tooltip(row.on, L["ON_OFF"], L["LE_PLACE_OFF_TIP"])
      row.x = UI.ClearX(row, 16)   -- the search box's round X (Dukul)
      row.x:SetPoint("RIGHT", row, "RIGHT", -4, 0)
      UI.Tooltip(row.x, L["BTN_REMOVE"], L["LE_REMOVE_PLACE_TIP"])
      row.now = UI.NowDot(row)   -- 1.3.2: you stand in this place
      row.now:SetPoint("RIGHT", row.x, "LEFT", -4, 0)
      row.name = UI.Label(row, "", "GameFontHighlightSmall")
      row.name:SetPoint("LEFT", row.on, "RIGHT", 6, 0)
      row.name:SetPoint("RIGHT", row.now, "LEFT", -4, 0)
      row.name:SetWordWrap(false)
      -- The X only while the mouse is on the row (1.4.1, Dukul), as Delete in Advanced Places; faded,
      -- not hidden, so it keeps its place and is there the moment the mouse arrives
      row:EnableMouse(true)
      -- Never on the only place (1.4.1, Dukul): without a place a setting counts everywhere, which is
      -- not what removing it means here; its switch pauses the setting, Delete removes it
      row.hover = function() row.x:SetAlpha((row.canRemove and row:IsMouseOver()) and 1 or 0) end
      for _, w in ipairs({ row, row.on, row.x }) do
        w:HookScript("OnEnter", row.hover)
        w:HookScript("OnLeave", row.hover)
      end
      row.x:HookScript("OnShow", row.hover)   -- ClearX greys itself to 0.55 on hide; shown again, hover decides
    end
    row.canRemove = #look.where > 1
    row.x:EnableMouse(row.canRemove)
    row.hover()
    local key, off = e.str, false
    if key:sub(1, 1) == "~" then key, off = key:sub(2), true end
    row.name:SetText(whereLabel(key))
    row.key, row.off = key, off
    row.now:SetShown(not off and S.WhereScore(key, D.state.env or S.Snapshot()) ~= nil)
    row.name:SetAlpha(off and 0.5 or 1)
    row.on:SetChecked(not off, true)
    row.on.onToggle = function(self)
      look.where[e.index] = (self:GetChecked() and "" or "~") .. key
      refreshWhere()
      apply()
    end
    row.x:SetScript("OnClick", function()
      if #look.where <= 1 then return end
      table.remove(look.where, e.index)
      refreshWhere()
      apply()
    end)
  end)
  ScrollUtil.InitScrollBoxListWithScrollBar(wBox, wScroll, wView)
  UI.AutoHideScroll(wBox, wScroll)

  refreshWhere = function()
    local list = {}
    for i, s in ipairs(look.where or {}) do list[#list + 1] = { index = i, str = s } end
    wBox:SetDataProvider(CreateDataProvider(list))
    local any = false
    for _, s in ipairs(look.where or {}) do if s:sub(1, 1) ~= "~" then any = true end end
    wEmpty:SetShown(not any)
    if #list > 0 and not any then wEmpty:SetText(L["LE_ALL_OFF"])
    else wEmpty:SetText(L["LE_NO_PLACES"]) end
    ignoreDD:RefreshState()
  end
  add({ Refresh = function() refreshWhere() end })

  local function addWhere(key)
    look.where = look.where or {}
    for i, s in ipairs(look.where) do
      if s == key then return end
      if s == "~" .. key then
        look.where[i] = key
        refreshWhere()
        apply()
        return
      end
    end
    look.where[#look.where + 1] = key
    refreshWhere()
    apply()
  end

  local addHere = UI.Button(col1, L["LE_ADD_HERE"], 150, function(self)
    if not (MenuUtil and MenuUtil.CreateContextMenu) then return end
    UI.ContextMenu(self, function(_, root)
      local env = S.Snapshot()
      local any = false
      for _, kind in ipairs({ "sub", "zone", "instance" }) do
        local key = S.PlaceKey(kind, env)
        if key then
          any = true
          root:CreateButton(L["LE_ADD_PLACE"]:format(KIND_LABEL[kind], S.PlaceName(kind, env) or key), function() addWhere(key) end)
        end
      end
      if not any then root:CreateTitle(L["LE_NO_PLACE_HERE"]) end
    end)
  end)
  addHere:SetPoint("TOPLEFT", wArea, "BOTTOMLEFT", 0, -6)
  -- Add instance (1.4.1, Dukul): the instance types, then every dungeon, raid and battleground (the
  -- classic ones by ID, Forever's once visited), each kind in its own submenu, by name
  local addType = UI.Button(col1, L["LE_ADD_INSTANCE"], 150, function(self)
    if not (MenuUtil and MenuUtil.CreateContextMenu) then return end
    local PU = ns.PlaceUI
    UI.ContextMenu(self, function(_, root)
      for _, key in ipairs(ITYPES) do
        root:CreateButton(PU.placeIcon(key) .. " " .. PU.placeName(key), function() addWhere(key) end)
      end
      root:CreateDivider()
      local lists = { party = {}, raid = {}, pvp = {} }
      local seen = {}
      for kind, ids in pairs(PU.INSTANCES) do
        for _, id in ipairs(ids) do
          local name = PU.instanceName(id)
          if name then
            lists[kind][#lists[kind] + 1] = { key = "instance:" .. id, name = name }
            seen["instance:" .. id] = true
          end
        end
      end
      for key in pairs(ns.db.places or {}) do
        local kind = key:match("^instance:%d+$") and PU.instanceKind(key)
        if kind and lists[kind] and not seen[key] then
          lists[kind][#lists[kind] + 1] = { key = key, name = PU.placeName(key) }
        end
      end
      for _, kind in ipairs({ "party", "raid", "pvp" }) do
        local list = lists[kind]
        table.sort(list, function(a, b) return a.name < b.name end)
        if #list > 0 then
          local sub = root:CreateButton(PU.placeIcon("itype:" .. kind) .. " " .. L["LE_INST_" .. kind:upper()])
          for _, it in ipairs(list) do sub:CreateButton(it.name, function() addWhere(it.key) end) end
        end
      end
    end)
  end)
  -- The two buttons share the box's width (1.4.1, Dukul)
  addHere:SetPoint("TOPRIGHT", wArea, "BOTTOM", -4, -6)
  addType:SetPoint("TOPLEFT", wArea, "BOTTOM", 4, -6)
  addType:SetPoint("TOPRIGHT", wArea, "BOTTOMRIGHT", 0, -6)

  -- Rounded cards behind the sections (Dukul): Values + actions, Where (left), When (right). On
  -- ed, under the columns; the cards replace the rule under the name line.
  rule:Hide()
  -- (the columns start 78 px down: Values rows and actions end at col1 -224, Where at -374)
  -- Where and When reach down to 12 px above the page's bottom (1.4.0, Dukul: room was left unused)
  UI.Card(ed, 4, -74, COL_W + 16, 234)
  local whereCard = UI.Card(ed, 4, -312, COL_W + 16, 146)
  whereCard:SetPoint("BOTTOMLEFT", ed, "BOTTOMLEFT", 4, 12)
  local whenCard = UI.Card(ed, COL2_X - 8, -74, 10, 384)
  whenCard:SetPoint("RIGHT", ed, "RIGHT", -4, 0)
  whenCard:SetPoint("BOTTOM", ed, "BOTTOM", 0, 12)

  -- When (right column) ----------------------------------------------------------------------
  local col2 = CreateFrame("Frame", nil, ed)
  col2:SetPoint("TOPLEFT", ed, "TOPLEFT", COL2_X, -78)
  col2:SetPoint("BOTTOMRIGHT", ed, "BOTTOMRIGHT", -12, 6)

  local whenHead = UI.Header(col2, L["LE_WHEN"])
  whenHead:SetPoint("TOPLEFT", col2, "TOPLEFT", 0, -4)
  local whenTip = UI.Label(col2, L["LE_ALL_OF"])
  whenTip:SetPoint("LEFT", whenHead, "RIGHT", 8, 0)
  whenTip:SetTextColor(0.65, 0.65, 0.65)

  -- Adds on top (1.4.0, Dukul): the change goes on top of whatever wins, instead of competing. Here
  -- for room (the Values line is full). Switching on turns fixed values into offsets, screen unchanged.
  local stackCheck = add(UI.Check(col2, { label = L["LE_STACK"], tip = L["LE_STACK_TIP"],
    get = function() return look.stack end,
    set = function(v)
      if v and look.absolute then
        look.values = look.values or {}
        for _, ch in ipairs(C.list) do
          local x = tonumber(look.values[ch.key])
          if x ~= nil then look.values[ch.key] = round(ch.key, x - baseOf(ch.key)) end
        end
        look.absolute = false
      end
      look.stack = v and true or nil
      refreshAll()
      apply()
    end }))
  -- level with the header's middle, as the Absolute switch is with Values
  stackCheck:SetPoint("RIGHT", col2, "TOPRIGHT", 0, -4 - math.floor((whenHead:GetStringHeight() or 14) / 2 + 0.5))

  -- Rows (1.3.2: Torch and Weather added, rows 2 px tighter so "Here now" still fits the card):
  -- 0-4 the yes / no switches (Torch beside Ghost, Fishing beside Camping: 1.4.0), 5 Weather | Time,
  -- 6 custom time, 7 Here now
  -- Bigger labels and icons, and more air between the rows while the custom hours are hidden (1.4.0,
  -- Dukul): DD_AIR apart then, DD_STEP with the custom row; Here now never moves
  -- Six rows since Fishing / Camping (1.4.0): 50 apart, 44 with the custom hours (Dukul's screenshot: Here
  -- now ran out of the card at 60); Here now follows the last row
  local DD_W, DD_STEP, DD_AIR, DD_Y = 166, 44, 50, -26
  local DD_H = 48   -- a big dropdown: label and box
  local nowHead, nowSub   -- made further down, placed by layoutWhen
  local whenDD = {}   -- row ("indoors", ..., "time", "weather") -> its dropdown (now dots, red edges)
  for i, f in ipairs(FLAGS) do
    local c = (i - 1) % 2
    local r = math.floor((i - 1) / 2)
    local dd = add(UI.Dropdown(col2, DD_W, { label = iconLabel(FLAG_ICON[f[1]] or f[1], f[2]), tipTitle = f[2], big = true, items = ANY_YES_NO,
      -- every row says what it is and what Any / Yes / No mean (Dukul, 1.4.0); Indoors says it itself
      tip = (f[1] == "indoors") and L["LE_INDOORS_TIP"] or ((f[3] or "") .. "\n\n" .. L["LE_YESNO_TIP"]),
      get = function() return flagState(look, f[1]) end,
      set = function(v) setFlag(look, f[1], v) apply() end }))
    dd.col, dd.row = c, r   -- placed by layoutWhen
    whenDD[f[1]] = dd
  end

  local custom
  local timeDD = add(UI.Dropdown(col2, DD_W, { label = iconLabel("time", L["SP_TIME"]), tipTitle = L["SP_TIME"], big = true,
    tip = L["LE_TIME_TIP"],
    items = function()
      local list = {}
      for _, t in ipairs(TIMES) do list[#list + 1] = t end
      if look and timeState(look) == "other" then
        list[#list + 1] = { "other", L["LE_NOT_TIME"]:format(timeEntry(look) or "?") }
      end
      return list
    end,
    get = function() return timeState(look) end,
    set = function(v)
      if v == "any" then setTime(look, nil)
      elseif v == "custom" then setTime(look, customString(customRange(look)))
      elseif v ~= "other" then setTime(look, "time:" .. v) end
      custom:Refresh()
      apply()
    end }))
  timeDD.col, timeDD.row = 1, 5
  whenDD.time = timeDD

  local weatherDD = add(UI.Dropdown(col2, DD_W, { label = iconLabel("weather", L["LE_WEATHER"]), tipTitle = L["LE_WEATHER"], big = true, tip = L["LE_WEATHER_TIP"], items = WEATHERS,
    get = function() return weatherState(look) end,
    set = function(v) setWeather(look, v) apply() end }))
  weatherDD.col, weatherDD.row = 0, 5
  whenDD.weather = weatherDD
  local function layoutWhen(withCustom)
    local step = withCustom and DD_STEP or DD_AIR
    for _, dd in pairs(whenDD) do
      dd:ClearAllPoints()
      dd:SetPoint("TOPLEFT", col2, "TOPLEFT", dd.col * (DD_W + 20), DD_Y - dd.row * step)
    end
    if nowHead then
      -- under the last row, or under the custom hours; with the hours only the first line (room)
      local y = withCustom and (DD_Y - 6 * step - UI.DROPDOWN_H - 6) or (DD_Y - 5 * step - DD_H - 6)
      nowHead:ClearAllPoints()
      nowHead:SetPoint("TOPLEFT", col2, "TOPLEFT", 0, y)
      nowSub:SetShown(not withCustom)
    end
  end
  layoutWhen(false)

  -- Custom From / To: hour + minute, as BNB's alarm picker
  custom = CreateFrame("Frame", nil, col2)
  custom:SetPoint("TOPLEFT", col2, "TOPLEFT", 0, DD_Y - 6 * DD_STEP)
  custom:SetSize(COL_W, UI.DROPDOWN_H)
  local HOURS, MINS = {}, {}
  local function hourItems()
    wipe(HOURS)
    for h = 0, 23 do HOURS[#HOURS + 1] = { h, ns.FormatHour(h) } end
    return HOURS
  end
  for m = 0, 55, 5 do MINS[#MINS + 1] = { m, string.format(":%02d", m) } end
  local function part(i)
    return function()
      local v = { customRange(look) }
      return v[i]
    end
  end
  local function setPart(i)
    return function(val)
      local v = { customRange(look) }
      v[i] = val
      setTime(look, customString(v[1], v[2], v[3], v[4]))
      apply()
    end
  end
  local pickers = {
    UI.Dropdown(custom, 84, { label = L["LE_FROM_TIME"], items = hourItems, get = part(1), set = setPart(1) }),
    UI.Dropdown(custom, 64, { label = " ", items = MINS, get = part(2), set = setPart(2) }),
    UI.Dropdown(custom, 84, { label = L["LE_TO_TIME"], items = hourItems, get = part(3), set = setPart(3) }),
    UI.Dropdown(custom, 64, { label = " ", items = MINS, get = part(4), set = setPart(4) }),
  }
  local px = 0
  for i, p in ipairs(pickers) do
    p:SetPoint("TOPLEFT", custom, "TOPLEFT", px, 0)
    px = px + p:GetWidth() + ((i % 2 == 0) and 18 or 6)
  end
  function custom:Refresh()
    local on = timeState(look) == "custom"
    self:SetShown(on)
    layoutWhen(on)
    if on then for _, p in ipairs(pickers) do p:Refresh() end end
  end
  add(custom)

  -- What the Look does where you stand
  nowHead = UI.Header(col2, L["LE_HERE_NOW"])
  local nowText = UI.Label(col2, "", "GameFontHighlight")
  nowText:SetPoint("TOPLEFT", nowHead, "BOTTOMLEFT", 0, -6)
  nowText:SetPoint("RIGHT", col2, "RIGHT", 0, 0)
  nowSub = UI.Label(col2, "")
  nowSub:SetPoint("TOPLEFT", nowText, "BOTTOMLEFT", 0, -4)
  nowSub:SetPoint("RIGHT", col2, "RIGHT", 0, 0)
  layoutWhen(false)
  nowSub:SetTextColor(0.65, 0.65, 0.65)

  -- What is true where you stand (1.3.2, Dukul): a now dot after each When label that is true here (Time
  -- and Weather always, with the time of day / weather), a faint red edge on a box whose setting
  -- is not true here (why the Look does not apply), and a now dot on the Where rows you stand in.
  -- Runs with refreshNow: on open, after every edit and on every change Detect notices.
  local function refreshLive()
    local env = D.state.env or S.Snapshot()
    for f, dd in pairs(whenDD) do
      if S.FLAGS[f] then dd:SetLive(S.FLAGS[f](env)) end
    end
    whenDD.time:SetLive(true, L["PERIOD_" .. env.period:upper()])
    whenDD.weather:SetLive(true, env.weather and (L["WX_" .. env.weather:upper()] or L["WX_BAD"]) or L["WX_CLEAR"])
    local fails = {}
    for _, str in ipairs(look.when or {}) do
      if str:sub(1, 1) ~= "~" then
        local b = bare(str)
        local row = (b == "outdoors" and "indoors") or (isWeather(b) and "weather") or (b:find("^time:") and "time") or b
        if whenDD[row] and S.WhenMatch(str, env) ~= true then fails[row] = true end
      end
    end
    for row, dd in pairs(whenDD) do dd:SetWarn(fails[row]) end
    if wBox.ForEachFrame then
      wBox:ForEachFrame(function(row)
        if row.now and row.key then row.now:SetShown(not row.off and S.WhereScore(row.key, env) ~= nil) end
      end)
    end
  end

  refreshNow = function()
    if not look then return end
    refreshLive()
    local active, matching = ns.PlaceUI.liveSets()
    local text, sub
    if previewEnd then
      text = "|cffffd100" .. L["LE_PREVIEWING"] .. "|r"
      sub = L["LE_PREVIEWING_SUB"]
    elseif look.on == false then
      text = GREY .. L["LE_OFF"] .. "|r"
      sub = L["LE_OFF_SUB"]
    elseif not ns.ScopeOf(look.scope, ns.charKey) then
      text = GREY .. L["LE_NOT_CHAR"] .. "|r"
      sub = L["LE_NOT_CHAR_SUB"]
    elseif active[look] then
      text = "|cff40ff40" .. L["LE_IN_EFFECT"] .. "|r"
      sub = L["LE_IN_EFFECT_SUB"]
      -- the add-ons it turns off here (1.5.0), at most two by name
      local names = {}
      for _, c in ipairs(ns.Resolver.Skipped(D.state.cands)) do
        if c.skipped == look then names[#names + 1] = ns.SimplePlaces.FullName(c.look) end
      end
      if #names > 2 then names = { names[1], names[2], "..." } end   --noloc
      if #names > 0 then sub = sub .. " " .. L["LE_SKIPS"]:format(table.concat(names, ", ")) end
    elseif matching[look] then
      text = "|cffffd100" .. L["LE_MATCHES"] .. "|r"
      sub = L["LE_MATCHES_SUB"]
    else
      text = GREY .. L["LE_NO_MATCH"] .. "|r"
      sub = L["LE_NO_MATCH_SUB"]
    end
    nowText:SetText(text)
    nowSub:SetText(sub)
  end

  -- Open / close -----------------------------------------------------------------------------
  function ed:Open(l, key)
    if previewEnd then stopPreview() end
    look, placeKey = l, key
    look.where = look.where or {}
    look.when = look.when or {}
    look.values = look.values or {}
    snapshot = deepCopy(look)
    if key then from:SetText(L["LE_FROM"]:format(ns.PlaceUI.placeName(key))) else from:SetText("") end
    self:Show()
    refreshAll()
    if hooks.onOpen then ns.Safe(hooks.onOpen, "editor open", look) end
  end

  function ed:Close()
    stopPreview()
    name:ClearFocus()
    self:Hide()
    if hooks.onClose then ns.Safe(hooks.onClose, "editor close", look) end
  end

  function ed:RefreshNow() if self:IsShown() then refreshNow() end end
  function ed:Look() return look end

  -- Closing the window ends a preview
  ed:SetScript("OnHide", function()
    if previewEnd then stopPreview() end
  end)

  return ed
end
