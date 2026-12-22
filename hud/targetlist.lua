-- 附近目标列表：长按目标按钮打开，点一行直接切目标。
Uplus = Uplus or {}
local U = Uplus
local function L(s)
  if type(U.L) == "function" then return U.L(s) end
  return s
end

local WIDTH_DOUBLE = 360
local WIDTH_SINGLE = 220
local TITLE_H = 36
local TITLE_GAP = 6
local toolbarH = 44
local TILE = 166
local TILE_H = 28
local TILE_GAP = 8
local MAX_TILES = 40
local VIEW_ROWS = 5
local PAD_X = 8

local frame, title, closeBtn, emptyText, rows = nil, nil, nil, nil, {}
local scrollFrame, scrollChild, scrollBody, scroller = nil, nil, nil, nil
local dragHandle, colBtn, foldBtn, lockBtn, divider = nil, nil, nil, nil, nil
local ApplyLayout = nil
local ApplyLocked = nil
local lastLayoutCols, lastLayoutCollapsed = nil, nil
local scrollOffset, contentH, viewH = 0, 0, 0
local filterBtns, sortBtn = {}, nil
local SORT_MODES = { "default", "hp", "rank" }
local SORT_LABEL = { default = U.L("默认"), hp = U.L("血量"), rank = U.L("稀有度") }

local function Columns()
  local conf = U.DB and U.DB.extra or {}
  return tonumber(conf.tlCols) == 1 and 1 or 2
end

local function WinWidth()
  return Columns() == 1 and WIDTH_SINGLE or WIDTH_DOUBLE
end

local function Collapsed()
  local conf = U.DB and U.DB.extra or {}
  return conf.tlCollapsed == true
end

local function Locked()
  local conf = U.DB and U.DB.extra or {}
  return conf.tlLocked == true
end

local function Pos()
  local conf = U.DB and U.DB.extra or {}
  return tonumber(conf.tlX) or 0, tonumber(conf.tlY) or 20
end

local function ApplyPos()
  if not frame then return end
  local x, y = Pos()
  if type(U.ClampCenterOf) == "function" then
    local ok, cx, cy = pcall(U.ClampCenterOf, frame, x, y)
    if ok then x, y = cx, cy end
  end
  frame:ClearAllPoints()
  frame:SetPoint("CENTER", UIParent, "CENTER", x, y)
end

local function ScrollTo(offset)
  local max = math.max(0, (contentH or 0) - (viewH or 0))
  offset = math.max(0, math.min(max, tonumber(offset) or 0))
  scrollOffset = offset
  if scrollBody and scrollChild then
    scrollBody:ClearAllPoints()
    scrollBody:SetPoint("TOPLEFT", scrollChild, "TOPLEFT", 0, offset)
  end
  local i
  for i = 1, MAX_TILES do
    local row = rows[i]
    if row then
      local top = math.floor((i - 1) / Columns()) * (TILE_H + TILE_GAP)
      local center = top + TILE_H / 2
      local on = row.entry and center >= offset and center <= offset + (viewH or 0)
      if row.EnableMouse then pcall(row.EnableMouse, row, on and true or false) end
    end
  end
end

local function BigFont(fs, size)
  if not fs then return end
  local ok, path, _, flags
  if type(U.Method) == "function" then
    ok, path, _, flags = pcall(U.Method(fs, "GetFont"), fs)
  else
    ok, path, _, flags = pcall(fs.GetFont, fs)
  end
  if ok and type(path) == "string" and path ~= "" then
    pcall(fs.SetFont, fs, path, size, flags or "")
  end
end

local function OldBackdrop(b, edgeSize)
  b:SetBackdrop({
    bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = true, tileSize = 16, edgeSize = edgeSize or 10,
    insets = { left = 2, right = 2, top = 2, bottom = 2 },
  })
end

local function StyleControl(b, edgeSize)
  if type(U.StyleButton) == "function" then
    U.StyleButton(b, edgeSize or 18)
  else
    OldBackdrop(b, edgeSize or 10)
  end
end

local function StyleWindow(f)
  if type(U.RoundEdge) == "function" then
    U.RoundEdge(f, 28)
    f:SetBackdropBorderColor(0.44, 0.36, 0.22, 1)
    local fill = U.RoundFill(f)
    if fill then fill:SetColor(0.10, 0.11, 0.14, 0.94) end
    f.__uiFill = fill
  else
    f:SetBackdrop({
      bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
      edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
      tile = true, tileSize = 16, edgeSize = 10,
      insets = { left = 3, right = 3, top = 3, bottom = 3 },
    })
    f:SetBackdropColor(0.09, 0.09, 0.10, 0.97)
    f:SetBackdropBorderColor(0.55, 0.46, 0.30, 1)
  end
end

local function UnitNameSafe(unit)
  if type(UnitName) ~= "function" then return tostring(unit) end
  local ok, name = pcall(UnitName, unit)
  if ok and type(name) == "string" and name ~= "" then return name end
  return tostring(unit)
end

local function UnitHealthPct(unit)
  if type(UnitHealth) ~= "function" or type(UnitHealthMax) ~= "function" then return nil end
  local ok1, hp = pcall(UnitHealth, unit)
  local ok2, max = pcall(UnitHealthMax, unit)
  if not ok1 or not ok2 then return nil end
  hp, max = tonumber(hp), tonumber(max)
  if not hp or not max or max <= 0 then return nil end
  return math.floor(hp / max * 100 + 0.5)
end

local CLASS_COLORS = {
  WARRIOR = { 0.78, 0.61, 0.43 }, PALADIN = { 0.96, 0.55, 0.73 },
  HUNTER = { 0.67, 0.83, 0.45 }, ROGUE = { 1.00, 0.96, 0.41 },
  PRIEST = { 1.00, 1.00, 1.00 }, SHAMAN = { 0.00, 0.44, 0.87 },
  MAGE = { 0.41, 0.80, 0.94 }, WARLOCK = { 0.58, 0.51, 0.79 },
  DRUID = { 1.00, 0.49, 0.04 }, DEATHKNIGHT = { 0.77, 0.12, 0.23 },
  [U.L("战士")] = { 0.78, 0.61, 0.43 }, [U.L("圣骑士")] = { 0.96, 0.55, 0.73 },
  [U.L("猎人")] = { 0.67, 0.83, 0.45 }, [U.L("盗贼")] = { 1.00, 0.96, 0.41 },
  [U.L("潜行者")] = { 1.00, 0.96, 0.41 }, [U.L("牧师")] = { 1.00, 1.00, 1.00 },
  [U.L("萨满祭司")] = { 0.00, 0.44, 0.87 }, [U.L("法师")] = { 0.41, 0.80, 0.94 },
  [U.L("术士")] = { 0.58, 0.51, 0.79 }, [U.L("德鲁伊")] = { 1.00, 0.49, 0.04 },
  [U.L("死亡骑士")] = { 0.77, 0.12, 0.23 },
}
local MOB_COLOR = { 1.00, 0.30, 0.26 }
local PET_COLOR = { 0.74, 0.46, 1.00 }
local NEUTRAL_COLOR = { 1.00, 0.82, 0.35 }
local PLAYER_FALLBACK = { 0.85, 0.92, 1.00 }
local RANK_BORDER = {
  rare = { 0.42, 0.68, 1.00 },
  elite = { 1.00, 0.78, 0.25 },
  boss = { 0.86, 0.36, 1.00 },
}

local function ShortName(name)
  if type(name) ~= "string" then return "" end
  local chars, i = {}, 1
  while i <= #name do
    local b = string.byte(name, i)
    local len = (b >= 240 and 4) or (b >= 224 and 3) or (b >= 192 and 2) or 1
    chars[#chars + 1] = string.sub(name, i, i + len - 1)
    i = i + len
  end
  if #chars <= 6 then return name end
  -- 保留开头归属和末尾关键字，例如：血色十字军大法师 → 血色…大法师
  return chars[1] .. chars[2] .. "…" ..
    chars[#chars - 2] .. chars[#chars - 1] .. chars[#chars]
end

local function PlayerColor(entry)
  local token = entry and entry.class
  if (not token or token == "") and entry and entry.unit and type(UnitClass) == "function" then
    local ok, loc, tok = pcall(UnitClass, entry.unit)
    if ok then
      token = tok or loc
      if type(token) == "string" and token == "" then token = loc end
    end
  end
  local key = type(token) == "string" and string.upper(token) or ""
  local uui = rawget(_G, "UnrealUI")
  if key ~= "" and uui and uui.media and type(uui.media.ClassColor) == "function" then
    local ok, r, g, b = pcall(uui.media.ClassColor, token)
    if ok and tonumber(r) and tonumber(g) and tonumber(b) then
      return tonumber(r), tonumber(g), tonumber(b)
    end
  end
  local c = CLASS_COLORS[key]
  if c then return c[1], c[2], c[3] end
  return PLAYER_FALLBACK[1], PLAYER_FALLBACK[2], PLAYER_FALLBACK[3]
end

local function NameColor(entry)
  local kind = entry and (entry.kind or "mob") or "mob"
  if kind == "player" then
    return PlayerColor(entry)
  elseif kind == "pet" then
    return PET_COLOR[1], PET_COLOR[2], PET_COLOR[3]
  elseif kind == "neutral" then
    return NEUTRAL_COLOR[1], NEUTRAL_COLOR[2], NEUTRAL_COLOR[3]
  end
  return MOB_COLOR[1], MOB_COLOR[2], MOB_COLOR[3]
end

local function BorderColor(entry)
  local c = entry and RANK_BORDER[entry.rank]
  if c then return c[1], c[2], c[3] end
  return 0.38, 0.35, 0.31
end

local function SortList(list, mode)
  if mode == "default" or not mode then return end
  local rankOrder = { boss = 1, elite = 2, rare = 3 }
  local function less(a, b)
    if mode == "hp" then
      local ha, hb = a.hp or 101, b.hp or 101
      if ha ~= hb then return ha < hb end
    elseif mode == "rank" then
      local ra, rb = rankOrder[a.rank] or 9, rankOrder[b.rank] or 9
      if ra ~= rb then return ra < rb end
    end
    if a.d ~= b.d then return a.d < b.d end
    return (a.name or "") < (b.name or "")
  end
  table.sort(list, less)
end

local function UpdateToolbar(conf)
  local keys = { "tlPlayers", "tlMobs", "tlNeutral", "tlPets" }
  local i
  for i = 1, #keys do
    local b = filterBtns[keys[i]]
    if b then
      local on = conf[keys[i]] ~= false
      if on then
        pcall(b.SetBackdropBorderColor, b, 0.30, 0.92, 0.48, 1)
        if b.lbl and b.lbl.SetTextColor then pcall(b.lbl.SetTextColor, b.lbl, 0.70, 1.00, 0.76) end
      else
        pcall(b.SetBackdropBorderColor, b, 0.38, 0.35, 0.31, 0.95)
        if b.lbl and b.lbl.SetTextColor then pcall(b.lbl.SetTextColor, b.lbl, 0.62, 0.60, 0.56) end
      end
    end
  end
  if sortBtn and sortBtn.lbl then
    sortBtn.lbl:SetText(L("排序:") .. L(SORT_LABEL[conf.tlSort] or U.L("默认")))
  end
end

local function UnitInfo(entry)
  if not entry then return "", "" end
  local name = entry.name
  if (not name or name == "") and entry.unit then name = UnitNameSafe(entry.unit) end
  local hp = entry.hp
  if hp == nil and entry.unit then hp = UnitHealthPct(entry.unit) end
  return name or "", (hp and (hp .. "%") or "")
end

local function IsCurrentTarget(entry)
  if not entry then return false end
  if type(U.TargetEntryIsCurrent) == "function" then
    local ok, current = pcall(U.TargetEntryIsCurrent, entry)
    if ok then return current and true or false end
  end
  if entry.unit and type(UnitIsUnit) == "function" then
    local ok, same = pcall(UnitIsUnit, entry.unit, "target")
    if ok then return same and true or false end
  end
  if entry.name and type(UnitName) == "function" then
    local ok, name = pcall(UnitName, "target")
    if ok and name == entry.name then return true end
  end
  return false
end

local function Refresh()
  if not frame then return end
  if ApplyLayout then ApplyLayout() end
  if ApplyLocked then ApplyLocked() end
  local list = {}
  if type(U.TargetList) == "function" then
    local ok, got = pcall(U.TargetList)
    if ok and type(got) == "table" then list = got end
  end
  local conf = U.DB and U.DB.extra or {}
  if not SORT_LABEL[conf.tlSort] then conf.tlSort = "default" end
  local visible = {}
  local i
  for i = 1, #list do
    local e = list[i]
    local kind = e.kind or "mob"
    local kindOK = (kind == "player" and conf.tlPlayers ~= false)
      or (kind == "mob" and conf.tlMobs ~= false)
      or (kind == "neutral" and conf.tlNeutral ~= false)
      or (kind == "pet" and conf.tlPets ~= false)
    if kindOK then
      visible[#visible + 1] = e
    end
  end
  list = visible
  SortList(list, conf.tlSort)
  UpdateToolbar(conf)
  local n = #list
  local shown = n < MAX_TILES and n or MAX_TILES
  local baseTitle = L("附近目标")
  if Columns() == 1 then
    title:SetText(n > MAX_TILES and "40+" or tostring(n))
  elseif n > MAX_TILES then
    title:SetText(baseTitle .. " " .. MAX_TILES .. "/" .. n)
  else
    title:SetText(baseTitle .. " " .. n)
  end
  for i = 1, MAX_TILES do
    local row = rows[i]
    local e = list[i]
    if row then
      if e then
        local name, info = UnitInfo(e)
        row.entry = e
        row.name:SetText(ShortName(name))
        local r, g, b = NameColor(e)
        if row.name.SetTextColor then pcall(row.name.SetTextColor, row.name, r, g, b) end
        local hp = e.hp
        if hp == nil and e.unit then hp = UnitHealthPct(e.unit) end
        if hp ~= nil then
          hp = tonumber(hp) or 0
          if hp < 0 then hp = 0 elseif hp > 100 then hp = 100 end
          row.hpBg:Show()
          row.hpFill:Show()
          row.hpFill:SetWidth((TILE - 8) * hp / 100)
        else
          row.hpBg:Hide()
          row.hpFill:Hide()
        end
        local current = IsCurrentTarget(e)
        row.mark:SetText(current and "●" or "")
        local br, bg, bb = BorderColor(e)
        pcall(row.SetBackdropBorderColor, row, br, bg, bb, 1)
        if current then
          pcall(row.SetBackdropColor, row, 0.18, 0.24, 0.16, 0.98)
          row.mark:Show()
        else
          pcall(row.SetBackdropColor, row, 0.14, 0.13, 0.12, 0.96)
          if row.mark:GetText() == "" then row.mark:Hide() end
        end
        row:Show()
      else
        row.entry = nil
        row:Hide()
      end
    end
  end
  if emptyText then
    emptyText:SetText(L("附近没有可显示的目标"))
    if n == 0 then emptyText:Show() else emptyText:Hide() end
  end
  local gridRows = shown > 0 and math.floor((shown - 1) / Columns()) + 1 or 0
  contentH = gridRows > 0 and (gridRows * TILE_H + (gridRows - 1) * TILE_GAP) or 0
  local visibleRows = math.min(gridRows, VIEW_ROWS)
  viewH = visibleRows > 0 and (visibleRows * TILE_H + (visibleRows - 1) * TILE_GAP) or 64
  if scrollFrame then
    scrollFrame:SetHeight(viewH)
    scrollChild:SetHeight(viewH)
    scrollBody:SetHeight(math.max(contentH, viewH))
    ScrollTo(scrollOffset)
  end
  frame:SetHeight(TITLE_H + TITLE_GAP + toolbarH + viewH + 10)
  ApplyPos()
end

function U.RefreshTargetList()
  if frame and frame:IsShown() then Refresh() end
end

local function HideList()
  if frame then frame:Hide() end
end

local function ShowList()
  if not frame then return end
  Refresh()
  frame:Show()
end

local function Build()
  if frame then return end

  frame = CreateFrame("Frame", "UplusTargetList", UIParent)
  frame:SetWidth(WIDTH_DOUBLE)
  frame:SetHeight(TITLE_H + TITLE_GAP + toolbarH + 64 + 10)
  frame:SetFrameStrata("DIALOG")
  if frame.SetFrameLevel then pcall(frame.SetFrameLevel, frame, 30) end
  StyleWindow(frame)
  if frame.EnableMouse then pcall(frame.EnableMouse, frame, true) end
  ApplyPos()

  title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  title:SetPoint("TOPLEFT", frame, "TOPLEFT", 14, -8)
  title:SetText(L("附近目标"))
  BigFont(title, 18)

  closeBtn = CreateFrame("Button", "UplusTargetListClose", frame)
  closeBtn:SetWidth(34)
  closeBtn:SetHeight(32)
  closeBtn:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -6, -2)
  StyleControl(closeBtn, 18)
  closeBtn:SetBackdropColor(0.15, 0.14, 0.13, 0.95)
  closeBtn:SetBackdropBorderColor(0.4, 0.37, 0.33, 0.95)
  local closeTxt = closeBtn:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  closeTxt:SetPoint("CENTER", closeBtn, "CENTER", 0, 0)
  closeTxt:SetText("×")
  BigFont(closeTxt, 18)
  closeBtn:SetScript("OnClick", function() HideList() end)

  dragHandle = CreateFrame("Button", "UplusTargetListDrag", frame)
  dragHandle:SetWidth(WIDTH_DOUBLE - 178)
  dragHandle:SetHeight(32)
  dragHandle:SetPoint("TOPLEFT", frame, "TOPLEFT", 8, -2)
  if dragHandle.EnableMouse then pcall(dragHandle.EnableMouse, dragHandle, true) end
  if type(U.MakeCenterDrag) == "function" then
    U.MakeCenterDrag(frame, dragHandle, Pos, function(cx, cy, save)
      local conf = U.DB and U.DB.extra
      if not conf then return end
      conf.tlX, conf.tlY = cx, cy
      ApplyPos()
      if save and U.Save then pcall(U.Save) end
    end)
  end
  frame.dragHandle = dragHandle

  lockBtn = CreateFrame("Button", "UplusTargetListLock", frame)
  lockBtn:SetWidth(34)
  lockBtn:SetHeight(32)
  lockBtn:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -132, -2)
  StyleControl(lockBtn, 18)
  lockBtn:SetBackdropColor(0.15, 0.14, 0.13, 0.95)
  lockBtn:SetBackdropBorderColor(0.4, 0.37, 0.33, 0.95)
  if lockBtn.EnableMouse then pcall(lockBtn.EnableMouse, lockBtn, true) end
  lockBtn.lbl = lockBtn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  lockBtn.lbl:SetPoint("CENTER", lockBtn, "CENTER", 0, 0)
  lockBtn.lbl:SetText(L("锁"))
  BigFont(lockBtn.lbl, 14)
  lockBtn:SetScript("OnClick", function()
    U.DB.extra.tlLocked = not (U.DB.extra.tlLocked == true)
    if U.Save then pcall(U.Save) end
    Refresh()
  end)
  frame.lockBtn = lockBtn

  foldBtn = CreateFrame("Button", "UplusTargetListFold", frame)
  foldBtn:SetWidth(34)
  foldBtn:SetHeight(32)
  foldBtn:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -90, -2)
  StyleControl(foldBtn, 18)
  foldBtn:SetBackdropColor(0.15, 0.14, 0.13, 0.95)
  foldBtn:SetBackdropBorderColor(0.4, 0.37, 0.33, 0.95)
  if foldBtn.EnableMouse then pcall(foldBtn.EnableMouse, foldBtn, true) end
  foldBtn.lbl = foldBtn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  foldBtn.lbl:SetPoint("CENTER", foldBtn, "CENTER", 0, 0)
  foldBtn.lbl:SetText(L("折"))
  BigFont(foldBtn.lbl, 16)
  foldBtn:SetScript("OnClick", function()
    U.DB.extra.tlCollapsed = not (U.DB.extra.tlCollapsed == true)
    if U.Save then pcall(U.Save) end
    Refresh()
  end)
  frame.foldBtn = foldBtn

  colBtn = CreateFrame("Button", "UplusTargetListColumns", frame)
  colBtn:SetWidth(34)
  colBtn:SetHeight(32)
  colBtn:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -48, -2)
  StyleControl(colBtn, 18)
  colBtn:SetBackdropColor(0.15, 0.14, 0.13, 0.95)
  colBtn:SetBackdropBorderColor(0.4, 0.37, 0.33, 0.95)
  if colBtn.EnableMouse then pcall(colBtn.EnableMouse, colBtn, true) end
  colBtn.lbl = colBtn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  colBtn.lbl:SetPoint("CENTER", colBtn, "CENTER", 0, 0)
  colBtn.lbl:SetText(L("双列"))
  BigFont(colBtn.lbl, 13)
  colBtn:SetScript("OnClick", function()
    U.DB.extra.tlCols = Columns() == 1 and 2 or 1
    if U.Save then pcall(U.Save) end
    if ApplyLayout then ApplyLayout() end
    Refresh()
  end)

  local function toolBtn(name, text, x, w, onClick)
    local b = CreateFrame("Button", "UplusTargetList" .. name, frame)
    b:SetWidth(w)
    b:SetHeight(32)
    b:SetPoint("TOPLEFT", frame, "TOPLEFT", x, -(TITLE_H + TITLE_GAP))
    StyleControl(b, 16)
    b:SetBackdropColor(0.14, 0.13, 0.12, 0.95)
    b:SetBackdropBorderColor(0.38, 0.35, 0.31, 0.95)
    if b.EnableMouse then pcall(b.EnableMouse, b, true) end
    b.lbl = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    b.lbl:SetPoint("CENTER", b, "CENTER", 0, 0)
    b.lbl:SetText(L(text))
    if b.lbl.SetJustifyH then b.lbl:SetJustifyH("CENTER") end
    BigFont(b.lbl, 16)
    b:SetScript("OnClick", onClick)
    return b
  end

  filterBtns.tlPlayers = toolBtn("FilterPlayers", U.L("玩"), 8, 40, function()
    U.DB.extra.tlPlayers = not (U.DB.extra.tlPlayers ~= false)
    if U.Save then pcall(U.Save) end
    Refresh()
  end)
  filterBtns.tlMobs = toolBtn("FilterMobs", U.L("怪"), 54, 40, function()
    U.DB.extra.tlMobs = not (U.DB.extra.tlMobs ~= false)
    if U.Save then pcall(U.Save) end
    Refresh()
  end)
  filterBtns.tlNeutral = toolBtn("FilterNeutral", U.L("中"), 100, 40, function()
    U.DB.extra.tlNeutral = not (U.DB.extra.tlNeutral ~= false)
    if U.Save then pcall(U.Save) end
    Refresh()
  end)
  filterBtns.tlPets = toolBtn("FilterPets", U.L("宠"), 146, 40, function()
    U.DB.extra.tlPets = not (U.DB.extra.tlPets ~= false)
    if U.Save then pcall(U.Save) end
    Refresh()
  end)
  sortBtn = toolBtn("Sort", U.L("排序:默认"), 194, 158, function()
    local mode = U.DB.extra.tlSort
    local idx = 1
    local i
    for i = 1, #SORT_MODES do
      if SORT_MODES[i] == mode then idx = i end
    end
    idx = idx % #SORT_MODES + 1
    U.DB.extra.tlSort = SORT_MODES[idx]
    if U.Save then pcall(U.Save) end
    Refresh()
  end)

  divider = frame:CreateTexture(nil, "ARTWORK")
  divider:SetTexture(0.55, 0.46, 0.30, 0.38)
  divider:SetHeight(1)

  scrollFrame = CreateFrame("ScrollFrame", "UplusTargetListScroll", frame)
  scrollFrame:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -(TITLE_H + TITLE_GAP + toolbarH))
  scrollFrame:SetWidth(WIDTH_DOUBLE)
  scrollFrame:SetHeight(64)
  if scrollFrame.SetScrollChild then
    scrollChild = CreateFrame("Frame", nil, scrollFrame)
    pcall(scrollFrame.SetScrollChild, scrollFrame, scrollChild)
    scrollChild:SetWidth(WIDTH_DOUBLE)
    scrollChild:SetHeight(64)
    scrollBody = CreateFrame("Frame", "UplusTargetListBody", scrollChild)
    scrollBody:SetWidth(WIDTH_DOUBLE)
    scrollBody:SetHeight(64)
    scrollBody:SetPoint("TOPLEFT", scrollChild, "TOPLEFT", 0, 0)
  else
    scrollChild = scrollFrame
    scrollBody = scrollFrame
  end
  if scrollFrame.EnableMouse then pcall(scrollFrame.EnableMouse, scrollFrame, true) end
  scrollFrame:SetScript("OnMouseWheel", function(_, delta)
    ScrollTo((scrollOffset or 0) - (tonumber(delta) or 0) * (TILE_H + TILE_GAP))
  end)
  local SC = rawget(_G, "UnrealUIMobile") and rawget(_G, "UnrealUIMobile").scroll
  if SC and type(SC.New) == "function" and type(SC.Over) == "function" then
    scroller = SC.New({
      over = function(x, y) return SC.Over(scrollFrame, x, y) end,
      pixels = function() return (UIParent:GetEffectiveScale() or 1) end,
      get = function() return scrollOffset or 0 end,
      set = function(off) ScrollTo(off) end,
    })
  end

  emptyText = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  emptyText:SetPoint("CENTER", frame, "CENTER", 0, -25)
  emptyText:SetTextColor(0.8, 0.78, 0.7)
  emptyText:SetText(L("附近没有可显示的目标"))
  BigFont(emptyText, 16)
  emptyText:Hide()
  frame.emptyText = emptyText

  local i
  for i = 1, MAX_TILES do
    local row = CreateFrame("Button", "UplusTargetListRow" .. i, scrollBody)
    row:SetWidth(TILE)
    row:SetHeight(TILE_H)
    row:SetPoint("TOPLEFT", scrollBody, "TOPLEFT",
      PAD_X + ((i - 1) % Columns()) * (TILE + TILE_GAP),
      -math.floor((i - 1) / Columns()) * (TILE_H + TILE_GAP))
    StyleControl(row, 16)
    row:SetBackdropColor(0.14, 0.13, 0.12, 0.96)
    row:SetBackdropBorderColor(0.38, 0.35, 0.31, 0.95)
    if row.EnableMouse then pcall(row.EnableMouse, row, true) end

    row.name = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    row.name:SetPoint("CENTER", row, "CENTER", 0, 2)
    row.name:SetWidth(TILE - 10)
    row.name:SetHeight(24)
    if row.name.SetJustifyH then row.name:SetJustifyH("CENTER") end
    if row.name.SetJustifyV then row.name:SetJustifyV("MIDDLE") end
    BigFont(row.name, 20)

    row.hpBg = row:CreateTexture(nil, "ARTWORK")
    row.hpBg:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 4, 1)
    row.hpBg:SetWidth(TILE - 8)
    row.hpBg:SetHeight(2)
    row.hpBg:SetTexture(0, 0, 0, 0.85)

    row.hpFill = row:CreateTexture(nil, "OVERLAY")
    row.hpFill:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 4, 1)
    row.hpFill:SetHeight(2)
    row.hpFill:SetWidth(0)
    row.hpFill:SetTexture(0.25, 0.85, 0.35, 1)

    row.mark = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    row.mark:SetPoint("TOPRIGHT", row, "TOPRIGHT", -3, -3)
    row.mark:SetTextColor(0.62, 0.95, 0.58)
    BigFont(row.mark, 7)
    row.mark:Hide()

    row:SetScript("OnClick", function()
      if scroller and scroller.TapBlocked then
        local ok, blocked = pcall(scroller.TapBlocked, scroller)
        if ok and blocked then return end
      end
      local e = row.entry
      if e then
        if type(U.SelectTargetEntry) == "function" then
          pcall(U.SelectTargetEntry, e)
        elseif e.unit and type(TargetUnit) == "function" then
          pcall(TargetUnit, e.unit)
        elseif e.name and type(TargetByName) == "function" then
          pcall(TargetByName, e.name, true)
        end
      end
    end)
    rows[i] = row
  end
  if ApplyLayout then ApplyLayout() end
  frame:Hide()
end

ApplyLocked = function()
  if not frame then return end
  local locked = Locked()
  local conf = U.DB and U.DB.extra or {}
  local pct = tonumber(conf.tlAlpha) or 40
  if pct < 0 then pct = 0 elseif pct > 100 then pct = 100 end
  frame:SetAlpha(locked and pct / 100 or 1)
  if frame.__uiFill then
    frame.__uiFill:SetColor(0.10, 0.11, 0.14, 0.94)
    if frame.__uupEdge then
      frame.__uupEdge:SetColor(0.44, 0.36, 0.22, 1)
    end
  end
  if dragHandle and dragHandle.EnableMouse then
    pcall(dragHandle.EnableMouse, dragHandle, not locked)
  end
  if lockBtn then
    if lockBtn.lbl then lockBtn.lbl:SetText(L(locked and U.L("解") or U.L("锁"))) end
    pcall(lockBtn.SetBackdropBorderColor, lockBtn,
      locked and 0.30 or 0.40, locked and 0.92 or 0.37,
      locked and 0.48 or 0.33, 1)
  end
end

ApplyLayout = function()
  if not frame then return end
  local cols = Columns()
  local collapsed = Collapsed()
  if lastLayoutCols == cols and lastLayoutCollapsed == collapsed then return end
  lastLayoutCols, lastLayoutCollapsed = cols, collapsed
  local single = cols == 1
  local width = single and WIDTH_SINGLE or WIDTH_DOUBLE
  toolbarH = collapsed and 0 or (single and 82 or 44)
  frame:SetWidth(width)
  if dragHandle then dragHandle:SetWidth(width - 178) end
  if title then BigFont(title, single and 14 or 18) end
  if foldBtn and foldBtn.lbl then
    foldBtn.lbl:SetText(L(collapsed and U.L("展") or U.L("折")))
  end
  if colBtn and colBtn.lbl then
    colBtn.lbl:SetText(L(single and U.L("单列") or U.L("双列")))
  end
  local function place(b, x, y, w)
    if not b then return end
    b:ClearAllPoints()
    b:SetPoint("TOPLEFT", frame, "TOPLEFT", x, y)
    b:SetWidth(w)
  end
  if filterBtns.tlPlayers then
    if single then
      place(filterBtns.tlPlayers, 10, -(TITLE_H + TITLE_GAP), 44)
      place(filterBtns.tlMobs, 62, -(TITLE_H + TITLE_GAP), 44)
      place(filterBtns.tlNeutral, 114, -(TITLE_H + TITLE_GAP), 44)
      place(filterBtns.tlPets, 166, -(TITLE_H + TITLE_GAP), 44)
      place(sortBtn, 10, -(TITLE_H + TITLE_GAP) - 40, 200)
    else
      place(filterBtns.tlPlayers, 8, -(TITLE_H + TITLE_GAP), 40)
      place(filterBtns.tlMobs, 54, -(TITLE_H + TITLE_GAP), 40)
      place(filterBtns.tlNeutral, 100, -(TITLE_H + TITLE_GAP), 40)
      place(filterBtns.tlPets, 146, -(TITLE_H + TITLE_GAP), 40)
      place(sortBtn, 194, -(TITLE_H + TITLE_GAP), 158)
    end
  end
  local key, b
  for key, b in pairs(filterBtns) do
    if b then
      if collapsed then b:Hide() else b:Show() end
    end
  end
  if sortBtn then
    if collapsed then sortBtn:Hide() else sortBtn:Show() end
  end
  if divider then
    if collapsed then
      divider:Hide()
    else
      divider:Show()
      local y = -(TITLE_H + TITLE_GAP + toolbarH - 6)
      divider:ClearAllPoints()
      divider:SetPoint("TOPLEFT", frame, "TOPLEFT", 8, y)
      divider:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -8, y)
    end
  end
  if scrollFrame then
    scrollFrame:ClearAllPoints()
    scrollFrame:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -(TITLE_H + TITLE_GAP + toolbarH))
    scrollFrame:SetWidth(width)
  end
  if scrollChild then scrollChild:SetWidth(width) end
  if scrollBody then scrollBody:SetWidth(width) end
  local pad = single and math.floor((width - TILE) / 2) or PAD_X
  local i
  for i = 1, MAX_TILES do
    local row = rows[i]
    if row and scrollBody then
      row:ClearAllPoints()
      row:SetPoint("TOPLEFT", scrollBody, "TOPLEFT",
        pad + ((i - 1) % cols) * (TILE + TILE_GAP),
        -math.floor((i - 1) / cols) * (TILE_H + TILE_GAP))
    end
  end
  ApplyPos()
end

local function Ensure()
  if not frame then Build() end
end

-- 长按目标按钮时由 extra.lua 调 ToggleTargetList；首次打开时才建界面。
function U.HideTargetList()
  HideList()
end

function U.ToggleTargetList()
  Ensure()
  if frame:IsShown() then
    HideList()
  else
    ShowList()
  end
end

U.Tick(function()
  if frame and frame:IsShown() and scroller then
    pcall(scroller.Step, scroller)
  end
end)

U.TickEvery("target_list", 0.2, function()
  if frame and frame:IsShown() then
    Refresh()
  end
end)
