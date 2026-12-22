-- Uplus 配置面板：360 宽、三页（动作条 / 资源条 / 控件）
Uplus = Uplus or {}
local U = Uplus
local function L(s)
  if type(U.L) == "function" then return U.L(s) end
  return s
end

local PADX, ROW, SEC, TOP = 14, 37, 26, -85
local X1, X2, X3, BW = 14, 128, 242, 104
local BTN_LEVEL = 0
local function FooterGap(tab)
  return ROW - 30
end
local TABS = { U.L("动作条"), U.L("资源条"), U.L("控件") }
local TAB_H = { 536, 472, 300, 510, 300 }
local curTab = 1
local p, pages, tabBtns = nil, {}, {}
local PAGE_END = {}
local buildingPage = false
local pageBottom = nil
local positionFooter
local widgetsByTab = { {}, {}, {}, {} }   -- 每页各自一份刷新回调，重建时整页丢弃
local syn, scaleLbl
local panelShown = false

-- 和动作条同一套金框（2px 纯色细边，四边各一条）
local GOLD = { 0.85, 0.70, 0.35, 0.95 }

local GOLD_TXT = "|cffd9a441"
local GREY_TXT = "|cff7a7a7a"
local function tint(s, on)
  return (on and GOLD_TXT or GREY_TXT) .. tostring(s) .. "|r"
end

local function goldEdge(parent, edge)
  local top = parent:CreateTexture(nil, "OVERLAY")
  top:SetTexture(GOLD[1], GOLD[2], GOLD[3], GOLD[4])
  top:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, 0)
  top:SetPoint("TOPRIGHT", parent, "TOPRIGHT", 0, 0)
  top:SetHeight(edge)

  local bot = parent:CreateTexture(nil, "OVERLAY")
  bot:SetTexture(GOLD[1], GOLD[2], GOLD[3], GOLD[4])
  bot:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", 0, 0)
  bot:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", 0, 0)
  bot:SetHeight(edge)

  local left = parent:CreateTexture(nil, "OVERLAY")
  left:SetTexture(GOLD[1], GOLD[2], GOLD[3], GOLD[4])
  left:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, 0)
  left:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", 0, 0)
  left:SetWidth(edge)

  local right = parent:CreateTexture(nil, "OVERLAY")
  right:SetTexture(GOLD[1], GOLD[2], GOLD[3], GOLD[4])
  right:SetPoint("TOPRIGHT", parent, "TOPRIGHT", 0, 0)
  right:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", 0, 0)
  right:SetWidth(edge)

  U.Shadow(parent, 2)   -- 金线外面 2px 黑色阴影
  return { top, bot, left, right }
end


-- 面板以「标题（顶边）」为锚点：
--   panelPos = { cx, ty }，都是屏幕单位，cx 是顶边中点相对屏幕中心的横向偏移，
--   ty 是顶边相对屏幕中心的高度偏移。
-- 缩放改 SetScale、切页改高度，都只让面板向下长，标题不动。
-- 这个客户端的 SetPoint 偏移会被再乘一次帧缩放，所以真正下锚时除以缩放。
local pDrag, pMoveTo, placePanel

local function PanelScale()
  local s = tonumber(p and p:GetScale()) or tonumber(U.DB.panelScale) or 1
  if s <= 0 then s = 1 end
  return s
end

local function PanelCx()
  local pos = U.DB.panelPos
  if type(pos) == "table" and tonumber(pos.cx) then return tonumber(pos.cx) end
  return 0
end

-- 旧存档只有 {cx, cy}（当时的中心偏移）：按第 1 页高度换算成顶边偏移，只做一次
local function PanelTy()
  local pos = U.DB.panelPos
  if type(pos) == "table" and tonumber(pos.ty) then return tonumber(pos.ty) end
  local cy = (type(pos) == "table" and tonumber(pos.cy)) or 30
  local s = PanelScale()
  return cy * s + (TAB_H[1] or 532) / 2 * s
end
local function pDragEnd(d)
  if not d then return end
  local gx, gy = GetCursorPosition()
  local sc = (UIParent:GetEffectiveScale()) or 1
  if sc <= 0 then sc = 1 end
  pMoveTo((d.cx or 0) + (gx / sc - (d.sx or 0)), (d.ty or 0) + (gy / sc - (d.sy or 0)))
end

local function ClampPanelPos(cx, ty)
  if not p then return cx, ty end
  local uw, uh = U.ScreenSize()
  local s = PanelScale()
  local w = (tonumber(p:GetWidth()) or 0) * s
  local h = (tonumber(p:GetHeight()) or 0) * s
  local mx = math.max(0, (uw - w) / 2)
  local topMax = math.max(0, uh / 2)          -- 顶边最多顶到屏幕上边
  local topMin = -uh / 2 + h                  -- 底边至少留在屏幕内
  if topMin > topMax then topMin = topMax end
  if cx > mx then cx = mx elseif cx < -mx then cx = -mx end
  if ty > topMax then ty = topMax elseif ty < topMin then ty = topMin end
  return cx, ty
end

-- 只夹取、不换算：cx/ty 都是屏幕单位
function pMoveTo(cx, ty)
  if not p then return end
  cx, ty = ClampPanelPos(cx, ty)
  U.DB.panelPos = { cx = cx, ty = ty }
  placePanel()
  if U.Save then U.Save() end
end

function placePanel()
  if not p then return end
  local s = PanelScale()
  p:ClearAllPoints()
  -- 偏移除回来：客户端会把 SetPoint 的偏移再乘一次帧缩放
  p:SetPoint("TOP", UIParent, "CENTER", PanelCx() / s, PanelTy() / s)
end

U.Tick(function()
  if not pDrag or not p then return end
  local down = true
  if type(IsMouseButtonDown) == "function" then
    local ok, v = pcall(IsMouseButtonDown, "LeftButton")
    if ok then down = v end
  end
  if not down then
    local d = pDrag
    pDrag = nil
    pDragEnd(d)
    return
  end
  local gx, gy = GetCursorPosition()
  local sc = (UIParent:GetEffectiveScale()) or 1
  if sc <= 0 then sc = 1 end
  gx, gy = gx / sc, gy / sc
  local nx = (pDrag.cx or 0) + (gx - (pDrag.sx or 0))
  local ny = (pDrag.ty or 0) + (gy - (pDrag.sy or 0))
  pDrag.lx, pDrag.ly = nx, ny
  nx, ny = ClampPanelPos(nx, ny)
  pDrag.lx, pDrag.ly = nx, ny
  local s = PanelScale()
  p:ClearAllPoints()
  p:SetPoint("TOP", UIParent, "CENTER", nx / s, ny / s)
end)

local function fmtNum(v, dec)
  if dec and dec > 0 then return string.format("%." .. dec .. "f", v) end
  return tostring(math.floor(v + 0.5))
end

-- 控件复用池：重建页面时不新建帧，回收后按种类再取
local pool = {}

local function PoolTake(kind)
  local list = pool[kind]
  if list and #list > 0 then
    local o = list[#list]
    list[#list] = nil
    return o
  end
  return nil
end

local function PoolGive(kind, o)
  if not kind or not o then return end
  local list = pool[kind]
  if not list then list = {} pool[kind] = list end
  if o.Hide then pcall(o.Hide, o) end
  list[#list + 1] = o
end

local function reg(o)
  if o then pages[curTab][#pages[curTab] + 1] = o end
  return o
end

local function FitButtonLabel(b, text)
  local lbl = b and b.lbl
  if not lbl or type(text) ~= "string" then return end
  if not b.__baseFont and type(lbl.GetFont) == "function" then
    local ok, path, size, flags = pcall(lbl.GetFont, lbl)
    if ok and path and tonumber(size) then
      b.__baseFont = { path, tonumber(size), flags or "" }
    end
  end
  if not b.__baseFont or type(lbl.SetFont) ~= "function" or type(lbl.GetStringWidth) ~= "function" then return end
  local path, size, flags = b.__baseFont[1], b.__baseFont[2], b.__baseFont[3]
  pcall(lbl.SetFont, lbl, path, size, flags)
  local ok, width = pcall(lbl.GetStringWidth, lbl, text)
  local maxWidth = (tonumber(b.__w) or 100) - 12
  if ok and tonumber(width) and width > maxWidth and maxWidth > 0 then
    local nextSize = math.max(8, math.floor(size * maxWidth / width))
    if nextSize < size then pcall(lbl.SetFont, lbl, path, nextSize, flags) end
  end
end

local function mkBtn(text, x, y, w, h, fn, noReg)
  local b = PoolTake("btn")
  if not b then
    b = CreateFrame("Button", nil, p)
    b.lbl = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    b.lbl:SetPoint("CENTER", b, "CENTER")
    if type(U.StyleButton) == "function" then
      U.StyleButton(b, 18)
    else
      b:SetBackdrop({
        bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = true, tileSize = 16, edgeSize = 10,
        insets = { left = 2, right = 2, top = 2, bottom = 2 },
      })
    end
    b:SetScript("OnEnter", function() b:SetBackdropColor(0.24, 0.22, 0.19, 0.98) end)
    b:SetScript("OnLeave", function()
      if b.isSel or b.__disabled then return end
      b:SetBackdropColor(0.16, 0.15, 0.14, 0.95)
    end)
  end
  b.__poolKind = "btn"
  b.isSel = nil
  b.__disabled = nil
  if b.SetFrameLevel and p and p.GetFrameLevel then
    local lv = tonumber(p:GetFrameLevel())
    if lv then b:SetFrameLevel(lv + BTN_LEVEL) end
  end
  b:ClearAllPoints()
  b:SetWidth(w)
  b:SetHeight(h)
  b.__w, b.__h = w, h      -- 记住显式尺寸：这个客户端的 GetWidth 不可靠
  b:SetPoint("TOPLEFT", p, "TOPLEFT", x, y)
  if buildingPage then
    local bottom = (tonumber(y) or 0) - (tonumber(h) or 30)
    if not pageBottom or bottom < pageBottom then pageBottom = bottom end
  end
  b:SetBackdropColor(0.16, 0.15, 0.14, 0.95)
  b:SetBackdropBorderColor(0.62, 0.52, 0.30, 1)
  b.lbl:SetTextColor(0.87, 0.73, 0.42)
  text = L(text)
  b.lbl:SetText(tint(text, true))
  FitButtonLabel(b, text)
  b:SetScript("OnClick", function()
    if fn then pcall(fn) end
  end)
  if b.Show then pcall(b.Show, b) end
  if not noReg then reg(b) end
  return b
end

local TOGGLE_ON = { 0.25, 0.95, 0.45 }
local TOGGLE_OFF = { 0.4, 0.37, 0.33 }

local function setToggle(b, name, on)
  if not b then return end
  name = L(name)
  b.lbl:SetText(tint(name, true))
  FitButtonLabel(b, name)
  local c = on and TOGGLE_ON or TOGGLE_OFF
  b:SetBackdropBorderColor(c[1], c[2], c[3], 1)
end

local function TextHeight(fs, fallback)
  if fs and type(fs.GetStringHeight) == "function" then
    local ok, v = pcall(fs.GetStringHeight, fs)
    if ok and tonumber(v) and tonumber(v) > 0 then return tonumber(v) end
  end
  return fallback or 16
end

local function section(text, y, gap)
  text = L(text)
  local fs = PoolTake("sec")
  if not fs then
    fs = p:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  end
  fs.__poolKind = "sec"
  fs:ClearAllPoints()
  fs:SetPoint("TOPLEFT", p, "TOPLEFT", PADX, y)
  fs:SetText("|cffb99a55" .. text .. "|r")
  SEC = TextHeight(fs, 16) + (type(gap) == "number" and gap or (ROW - 30))
  if fs.Show then pcall(fs.Show, fs) end
  reg(fs)
  return fs
end

-- 数值行：名字左、数值右、−/+ 在 x=246/290
local function stepper(y, label, get, set, min, max, step, dec, suffix)
  local lb = PoolTake("slbl")
  if not lb then
    lb = p:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  end
  lb.__poolKind = "slbl"
  lb:ClearAllPoints()
  label = L(label)
  lb:SetText(label)
  local lh = TextHeight(lb, 16)
  lb:SetPoint("TOPLEFT", p, "TOPLEFT", PADX, y - (8 + (30 - lh) / 2))
  if lb.Show then pcall(lb.Show, lb) end
  reg(lb)
  local val = PoolTake("sval")
  if not val then
    val = p:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  end
  val.__poolKind = "sval"
  val:ClearAllPoints()
  val:SetText(fmtNum(tonumber(get()) or 0, dec))
  local vh = TextHeight(val, 16)
  val:SetPoint("TOPRIGHT", p, "TOPRIGHT", -124, y - (8 + (30 - vh) / 2))
  if val.Show then pcall(val.Show, val) end
  reg(val)

  local function nudge(d)
    local v = tonumber(get()) or 0
    v = v + d * step
    if v < min then v = min elseif v > max then v = max end
    set(v)
    if U.Save then U.Save() end
    if syn then syn() end
  end

  mkBtn("-", 242, y - 8, 48, 30, function() nudge(-1) end)
  mkBtn("+", 298, y - 8, 48, 30, function() nudge(1) end)
  local wl = widgetsByTab[curTab]
  wl[#wl + 1] = function()
    val:SetText(fmtNum(tonumber(get()) or 0, dec) .. (suffix or ""))
  end
end

-- can：可选，返回 false 时这个开关灰掉且点不动（比如没宠物、不是术士）
local function toggleRow(x, y, label, get, set, w, can)
  local initial
  if type(label) == "function" then
    local okL, v = pcall(label, get())
    initial = L((okL and v) and v or "")
  else
    initial = L(label)
  end
  local b = mkBtn(initial, x, y, w or BW, 30, function()
    if can and not can() then return end
    set(not get())
    if U.Save then U.Save() end
    if syn then syn() end
  end)
  local wl = widgetsByTab[curTab]
  wl[#wl + 1] = function()
    local usable = (not can) or (can() and true or false)
    local on = usable and (get() and true or false)
    if not usable then
      b:SetBackdropColor(0.11, 0.11, 0.11, 0.95)
      if b.lbl.SetTextColor then b.lbl:SetTextColor(1, 1, 1) end
      b.lbl:SetText(tint(L(type(label) == "function" and label(false) or label), false))
      b.__disabled = true
    else
      b.__disabled = nil
      b:SetBackdropColor(0.16, 0.15, 0.14, 0.95)
      b.lbl:SetTextColor(0.87, 0.73, 0.42)
    end
    -- 最后设边框颜色，免得被上面的灰/金覆盖（绿边就是这里的 backdrop 边框）
    if type(label) == "function" then
      setToggle(b, L(label(on)), on)
    else
      setToggle(b, L(label), on)
    end
    if not usable then b:SetBackdropBorderColor(0.3, 0.3, 0.3, 1) end
  end
  return b
end

syn = function()
  local i
  local n
  for n = 1, #widgetsByTab do
    local list = widgetsByTab[n]
    for i = 1, #list do pcall(list[i]) end
  end
end

-- ==== 切换（原生 / 自绘）没即时生效时，弹窗提示重载 ====
local reloadTip, tipMsg
local function BuildReloadTip()
  if reloadTip then return reloadTip end
  reloadTip = CreateFrame("Frame", "UplusReloadTip", UIParent)
  reloadTip:SetWidth(300)
  reloadTip:SetHeight(160)
  if reloadTip.SetFrameStrata then reloadTip:SetFrameStrata("HIGH") end
  if reloadTip.SetFrameLevel then
    local lv = tonumber(p and p:GetFrameLevel()) or 1
    reloadTip:SetFrameLevel(lv + 40)
  end
  reloadTip:SetBackdrop({
    bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = true, tileSize = 16, edgeSize = 10,
    insets = { left = 3, right = 3, top = 3, bottom = 3 },
  })
  reloadTip:SetBackdropColor(0.06, 0.06, 0.08, 0.97)
  reloadTip:SetBackdropBorderColor(0.85, 0.70, 0.35, 1)
  goldEdge(reloadTip, 2)
  local t = reloadTip:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  t:SetPoint("TOPLEFT", reloadTip, "TOPLEFT", 12, -12)
  t:SetText(L("|cffd9a441切换没有立刻生效|r"))
  tipMsg = reloadTip:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  tipMsg:SetPoint("TOPLEFT", reloadTip, "TOPLEFT", 12, -40)
  tipMsg:SetWidth(276)
  if tipMsg.SetJustifyH then tipMsg:SetJustifyH("LEFT") end
  tipMsg:SetText("")
  local ok
  ok = CreateFrame("Button", nil, reloadTip)
  ok:SetWidth(124); ok:SetHeight(32)
  ok:SetPoint("BOTTOMLEFT", reloadTip, "BOTTOMLEFT", 12, 12)
  ok:SetBackdrop({
    bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = true, tileSize = 16, edgeSize = 10,
    insets = { left = 2, right = 2, top = 2, bottom = 2 },
  })
  ok:SetBackdropColor(0.16, 0.15, 0.14, 0.95)
  ok:SetBackdropBorderColor(0.62, 0.52, 0.30, 1)
  local okLbl = ok:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  okLbl:SetPoint("CENTER", ok, "CENTER")
  okLbl:SetText(L("|cffd9a441重载界面|r"))
  ok.lbl = okLbl
  ok:SetScript("OnClick", function()
    reloadTip:Hide()
    if type(ReloadUI) == "function" then pcall(ReloadUI) end
  end)

  local no = CreateFrame("Button", nil, reloadTip)
  no:SetWidth(124); no:SetHeight(32)
  no:SetPoint("BOTTOMRIGHT", reloadTip, "BOTTOMRIGHT", -12, 12)
  no:SetBackdrop({
    bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = true, tileSize = 16, edgeSize = 10,
    insets = { left = 2, right = 2, top = 2, bottom = 2 },
  })
  no:SetBackdropColor(0.16, 0.15, 0.14, 0.95)
  no:SetBackdropBorderColor(0.62, 0.52, 0.30, 1)
  local noLbl = no:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  noLbl:SetPoint("CENTER", no, "CENTER")
  noLbl:SetText(L("|cff7a7a7a以后再说|r"))
  no.lbl = noLbl
  no:SetScript("OnClick", function() reloadTip:Hide() end)
  reloadTip:Hide()
  return reloadTip
end

function U.ReloadPrompt(msg)
  local f = BuildReloadTip()
  if tipMsg then tipMsg:SetText(L(msg or "")) end
  f:ClearAllPoints()
  f:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
  f:Show()
  if f.Raise then pcall(f.Raise, f) end
end

-- 切换后 0.6 秒复核：没到位就弹窗，让人重载
local checks = {}
function U.AskReloadIfStuck(check, msg)
  if type(check) ~= "function" then return end
  checks[#checks + 1] = { t = 0, check = check, msg = msg }
end

U.Tick(function(dt)
  if #checks == 0 then return end
  local i = 1
  while i <= #checks do
    local c = checks[i]
    c.t = c.t + (dt or 0)
    if c.t >= 0.6 then
      local okRun, good = pcall(c.check)
      if not okRun or not good then U.ReloadPrompt(c.msg) end
      table.remove(checks, i)
    else
      i = i + 1
    end
  end
end)

local function applyScale(v)
  v = math.max(0.6, math.min(1.6, v))
  v = math.floor(v * 10 + 0.5) / 10
  U.DB.panelScale = v
  p:SetScale(v)   -- 中心锚定，缩放不会动位置
  if placePanel then pcall(placePanel) end
  if scaleLbl then scaleLbl:SetText(string.format("%.1f", v)) end
  if U.Save then U.Save() end
  if syn then syn() end
end

local function switchTab(i)
  if U.HideResPopup then pcall(U.HideResPopup) end
  curTab = i
  p:SetHeight(TAB_H[i] or 520)
  if positionFooter then pcall(positionFooter) end
  placePanel()   -- 高度变了，按新高度补偿，顶边不动
  local n, k
  for n = 1, #TABS do
    local list = pages[n]
    for k = 1, (list and #list or 0) do
      local o = list[k]
      if n == i then
        if o.Show then pcall(o.Show, o) end
      else
        if o.Hide then pcall(o.Hide, o) end
      end
    end
    local tb = tabBtns[n]
    if tb then
      if n == i then tb:SetBackdropColor(0.32, 0.27, 0.15, 0.98)
      else tb:SetBackdropColor(0.14, 0.13, 0.12, 0.95) end
    end
  end
end

-- ===== 第 3 页：控件（轮盘 / 界面 / 缩放）=====
local function pageCtrl()
  local y = TOP

  section(U.L("移动轮盘"), y)
  y = y - SEC
  stepper(y, U.L("透明度"), function() return U.DB.wheel.alpha or 1 end,
    function(v)
      U.DB.wheel.alpha = v
      if U.WheelAlpha then pcall(U.WheelAlpha) end
    end, 0.2, 1.0, 0.1, 1); y = y - ROW

  section(U.L("界面"), y)
  y = y - SEC
  toggleRow(X1, y, U.L("自动站立"), function() return U.AutoStandEnabled and U.AutoStandEnabled() end, function(v)
    if U.AutoStandSet then pcall(U.AutoStandSet, v) end
  end, BW)
  toggleRow(X2, y, U.L("拾取确认"), function() return U.DB.lootConfirm ~= false end, function(v)
    U.DB.lootConfirm = v
  end, BW)
  local locOpen = U.DB.locExpanded == true
  local locHdr = mkBtn(U.L("失控警报"), X3, y, BW, 30, function()
    U.DB.locExpanded = not (U.DB.locExpanded == true)
    if U.Save then pcall(U.Save) end
    if U.RebuildCtrlPage then pcall(U.RebuildCtrlPage) end
  end)
  if locHdr then
    if U.DB.locAlert ~= false then
      pcall(locHdr.SetBackdropBorderColor, locHdr, 0.30, 0.92, 0.48, 1)
    else
      pcall(locHdr.SetBackdropBorderColor, locHdr, 0.40, 0.37, 0.33, 1)
    end
  end
  y = y - ROW
  if locOpen then
    toggleRow(X3, y, U.L("启用警报"), function() return U.DB.locAlert ~= false end, function(v)
      U.DB.locAlert = v
      if U.LocApply then pcall(U.LocApply) end
      if U.RebuildCtrlPage then pcall(U.RebuildCtrlPage) end
    end, BW)
    y = y - ROW
    stepper(y, U.L("警报大小"), function() return tonumber(U.DB.locSize) or 92 end,
      function(v)
        U.DB.locSize = math.floor(v + 0.5)
        if U.LocApply then pcall(U.LocApply) end
      end, 48, 160, 4); y = y - ROW

    stepper(y, U.L("警报透明度"), function() return tonumber(U.DB.locAlpha) or 1 end,
      function(v)
        U.DB.locAlpha = v
        if U.LocApply then pcall(U.LocApply) end
      end, 0.2, 1.0, 0.1, 1); y = y - ROW
    y = y - 8
  end
  toggleRow(X1, y, U.L("隐藏错误提示"),
    function() return U.ErrorMode and U.ErrorMode() == "hide" end,
    function(v)
      if U.ErrorModeSet then U.ErrorModeSet(v and "hide" or "show") end
      if U.RebuildCtrlPage then pcall(U.RebuildCtrlPage) end
    end, 160)
  toggleRow(178, y, U.L("错误提示转聊天"),
    function() return U.ErrorMode and U.ErrorMode() == "chat" end,
    function(v)
      if U.ErrorModeSet then U.ErrorModeSet(v and "chat" or "show") end
      if U.RebuildCtrlPage then pcall(U.RebuildCtrlPage) end
  end, 160)
  y = y - ROW

  section(U.L("缩放"), y)
  y = y - SEC

  -- 一行：开关按钮 + 后面的缩放控件。开关关掉时直接不画缩放控件（避免和别页的
  -- 池化控件打架：以前用 Show/Hide，切页后会残留在别的页面上）
  local function scaleRow(yy, label, getOn, setOn, getV, setV)
    toggleRow(X1, yy, label, getOn, function(v)
      setOn(v)
      if U.Save then pcall(U.Save) end
      if U.RebuildCtrlPage then pcall(U.RebuildCtrlPage) end
    end, BW)
    if not getOn() then return end

    local val = p:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    val:SetText(fmtNum(tonumber(getV()) or 1, 1) .. "x")
    local vh = TextHeight(val, 16)
    -- 与左侧“聊天栏/标记栏”开关按钮同一条水平中线
    val:SetPoint("TOPRIGHT", p, "TOPRIGHT", -124, yy - (15 - vh / 2))
    reg(val)

    local function nudge(d)
      local v = (tonumber(getV()) or 1) + d * 0.1
      if v < 0.6 then v = 0.6 elseif v > 1.6 then v = 1.6 end
      setV(v)
      if U.Save then U.Save() end
      if syn then syn() end
    end
    mkBtn("-", 242, yy, 48, 30, function() nudge(-1) end)
    mkBtn("+", 298, yy, 48, 30, function() nudge(1) end)

    local wl = widgetsByTab[curTab]
    wl[#wl + 1] = function()
      val:SetText(fmtNum(tonumber(getV()) or 1, 1) .. "x")
    end
  end

  scaleRow(y, U.L("聊天栏"),
    function() return U.DB.chatBar ~= false end,
    function(v)
      U.DB.chatBar = v
      if U.ApplyChatBar then pcall(U.ApplyChatBar) end
    end,
    function()
      local v = tonumber(U.DB.chatbarScale) or 1
      if v < 0.6 then v = 0.6 elseif v > 1.6 then v = 1.6 end
      return v
    end,
    function(v)
      U.DB.chatbarScale = v
      if U.ChatBarRescale then pcall(U.ChatBarRescale) end
    end)
  y = y - ROW

  scaleRow(y, U.L("标记栏"),
    function() return U.DB.marks ~= false end,
    function(v)
      U.DB.marks = v
      if U.ApplyMarks then pcall(U.ApplyMarks) end
    end,
    function()
      local v = tonumber(U.DB.marksScale) or 1
      if v < 0.6 then v = 0.6 elseif v > 1.6 then v = 1.6 end
      return v
    end,
    function(v)
      U.DB.marksScale = v
      if U.MarksRescale then pcall(U.MarksRescale) end
    end)
  y = y - ROW

  return y
end

-- ===== 第 3 页：动作条（默认关闭，用客户端自带的）=====
local function pageExtraBody(y)
  local function selKey()
    local k = U.DB.editExtra
    if k ~= "target" and k ~= "mount" then k = "jump" end
    return k
  end

  stepper(y, U.L("大小"), function()
      local actual
    if selKey() == "mount" then actual = tonumber(U.DB.dmSize) or 40
    else actual = (U.ExtraSize and U.ExtraSize(selKey())) or 44 end
      local minSize, maxSize = U.EXTRA_SIZE_MIN or 58, U.EXTRA_SIZE_MAX or 154
      if actual < minSize then actual = minSize elseif actual > maxSize then actual = maxSize end
      return U.ExtraSizeToOffset(actual)
    end,
    function(v)
      local actual = U.ExtraOffsetToSize(math.floor(v + 0.5))
      local minSize, maxSize = U.EXTRA_SIZE_MIN or 58, U.EXTRA_SIZE_MAX or 154
      if actual < minSize then actual = minSize elseif actual > maxSize then actual = maxSize end
      local k = selKey()
      if k == "mount" then
        U.DB.dmSize = actual
        if U.DismountApply then pcall(U.DismountApply) end
        return
      end
      -- 吸附只管位置和间距，不再联动大小
      U.DB.extra[k .. "Size"] = actual
      if U.ApplyExtra then pcall(U.ApplyExtra) end
    end, (U.EXTRA_SIZE_MIN_OFFSET or -32), (U.EXTRA_SIZE_MAX_OFFSET or 64), 2, 0); y = y - ROW

  stepper(y, U.L("间距"), function() return U.DB.extra.snapGap or 8 end,
    function(v)
      U.DB.extra.snapGap = math.floor(v + 0.5)
      -- 只改吸附间距，不主动移动任何已经摆好的框体。
      if syn then syn() end
    end, 0, 40, 2); y = y - ROW

  stepper(y, U.L("透明度"), function()
      if selKey() == "mount" then return tonumber(U.DB.dmAlpha) or 1 end
      return tonumber(U.DB.extra[selKey() .. "Alpha"]) or 1
    end,
    function(v)
      local k = selKey()
      if k == "mount" then
        U.DB.dmAlpha = v
        if U.DismountApply then pcall(U.DismountApply) end
        return
      end
      U.DB.extra[k .. "Alpha"] = v
      if U.ApplyExtra then pcall(U.ApplyExtra) end
    end, 0.2, 1.0, 0.1, 1); y = y - ROW

  -- 选中「马」时，下马助手的设置也在这里：
  --   自动下马 | 显示图标 | 图标复位
  --   当前坐骑：xxx        | 贴合
  if selKey() == "mount" then
    -- 马页：图标复位这一行及下方内容整体下移 8px
    y = y - 8
    toggleRow(X1, y, U.L("自动下马"), function() return U.DB.dmAuto ~= false end, function(v)
      if U.DismountAuto then pcall(U.DismountAuto, v)
      else U.DB.dmAuto = v end
      if U.DismountApply then pcall(U.DismountApply) end
    end, BW)
    toggleRow(X2, y, U.L("显示图标"), function() return U.DB.dmShow ~= false end, function(v)
      if U.DismountSetShow then pcall(U.DismountSetShow, v)
      else U.DB.dmShow = v end
      if U.DismountApply then pcall(U.DismountApply) end
    end, BW)
    mkBtn(U.L("图标复位"), X3, y, BW, 30, function()
      U.DB.dmPos = nil
      if U.DismountApply then pcall(U.DismountApply) end
      if U.Save then U.Save() end
    end)
    y = y - ROW
    mkBtn(L("当前坐骑：") .. tostring(U.DB.dmMount or L("未设置")), X1, y, 218, 30, function()
      if U.DismountCycleMount then pcall(U.DismountCycleMount) else U.Say(L("下马助手未加载")) end
    end)
    mkBtn(U.L("贴合"), X3, y, BW, 30, function()
      if U.TuckExtras then pcall(U.TuckExtras) end
      if syn then syn() end
    end)
    y = y - ROW
    return y
  end

  -- 跳/目页：贴合 / 重置 / 改用原生 这一排整体下移 8px，下面内容随之一起下移
  y = y - 8
  -- 这一排：贴合 / 重置 / 改用原生
  mkBtn(U.L("贴合"), X1, y, BW, 30, function()
    if U.TuckExtras then pcall(U.TuckExtras) end
    if syn then syn() end
  end)
  mkBtn(U.L("重置"), X2, y, BW, 30, function()
    local k = selKey()
    if k == "mount" then
      U.DB.dmPos = nil
      U.DB.dmSize = 40
      U.DB.dmAlpha = 1
      if U.DismountApply then pcall(U.DismountApply) end
    else
      U.DB.extra[k .. "Pos"] = nil
      U.DB.extra[k .. "Size"] = 44
      U.DB.extra[k .. "Alpha"] = 1
      if U.ApplyExtra then pcall(U.ApplyExtra) end
    end
    if U.Save then U.Save() end
    if syn then syn() end
  end)
  mkBtn(U.L("改用原生"), X3, y, BW, 30, function()
    U.DB.extraOff = true
    if U.Save then U.Save() end
    if U.ApplyExtra then pcall(U.ApplyExtra) end
    if U.RebuildBarPage then pcall(U.RebuildBarPage) end
    if U.AskReloadIfStuck then
      U.AskReloadIfStuck(function() return U.ExtraApplied and U.ExtraApplied() end,
        U.L("跳跃/目标没按预期切换。\n重载界面后会按现在选的状态显示。"))
    end
    if syn then syn() end
  end)
  y = y - ROW
  if selKey() == "target" then
    section(U.L("附近目标列表（长按目标按钮打开）"), y)
    y = y - SEC
    toggleRow(X1, y, U.L("玩家"), function() return U.DB.extra.tlPlayers ~= false end, function(v)
      U.DB.extra.tlPlayers = v
      if U.RefreshTargetList then pcall(U.RefreshTargetList) end
    end, BW)
    toggleRow(X2, y, U.L("怪物"), function() return U.DB.extra.tlMobs ~= false end, function(v)
      U.DB.extra.tlMobs = v
      if U.RefreshTargetList then pcall(U.RefreshTargetList) end
    end, BW)
    toggleRow(X3, y, U.L("宠物图腾"), function() return U.DB.extra.tlPets ~= false end, function(v)
      U.DB.extra.tlPets = v
      if U.RefreshTargetList then pcall(U.RefreshTargetList) end
    end, BW)
    y = y - ROW
    toggleRow(X1, y, U.L("中立怪"), function() return U.DB.extra.tlNeutral ~= false end, function(v)
      U.DB.extra.tlNeutral = v
      if U.RefreshTargetList then pcall(U.RefreshTargetList) end
    end, BW)
    toggleRow(X3, y, U.L("锁定窗口"), function() return U.DB.extra.tlLocked == true end, function(v)
      U.DB.extra.tlLocked = v
      if U.RefreshTargetList then pcall(U.RefreshTargetList) end
    end, BW)
    y = y - ROW
    stepper(y, U.L("透明度"), function() return tonumber(U.DB.extra.tlAlpha) or 40 end,
      function(v)
        U.DB.extra.tlAlpha = math.floor(v + 0.5)
        if U.RefreshTargetList then pcall(U.RefreshTargetList) end
      end, 10, 100, 10, 0, "%")
    y = y - ROW
  end
  return y
end

local function pageExtras(y)
  section(U.L("跳跃 / 目标 / 上马"), y)
  y = y - SEC
  if U.DB.extraOff == true then
    -- 用客户端原生的（常显）：只留恢复入口
    mkBtn(U.L("恢复 Uplus 跳跃/目标"), X1, y - 6, 218, 34, function()
      U.DB.extraOff = false
      if U.Save then U.Save() end
      if U.ApplyExtra then pcall(U.ApplyExtra) end
      if U.RebuildBarPage then pcall(U.RebuildBarPage) end
      if U.AskReloadIfStuck then
        U.AskReloadIfStuck(function() return U.ExtraApplied and U.ExtraApplied() end,
          U.L("跳跃/目标没按预期切换。\n重载界面后会按现在选的状态显示。"))
      end
      if syn then syn() end
    end)
    mkBtn(U.L("当前为原生常显"), X3, y - 4, 104, 30, nil)
    y = y - ROW
  else
    -- 选择要调的对象：跳跃 / 目标 / 上马（和动作条页选条一个用法）
    local function selKey()
      local k = U.DB.editExtra
      if k ~= "target" and k ~= "mount" then k = "jump" end
      return k
    end
    local selBtns = {}
    local selDefs = { { "jump", U.L("跳跃") }, { "target", U.L("目标") }, { "mount", U.L("上马") } }
    local si
    for si = 1, 3 do
      local key, desc = selDefs[si][1], selDefs[si][2]
      local sx = (si == 1) and X1 or ((si == 2) and X2 or X3)
      local b = mkBtn(desc, sx, y, BW, 30, function()
        U.DB.editExtra = key
        if U.RebuildBarPage then pcall(U.RebuildBarPage) end
      end)
      b.__ekey = key
      selBtns[si] = b
    end
    local wlSel = widgetsByTab[curTab]
    wlSel[#wlSel + 1] = function()
      local cur = selKey()
      local k
      for k = 1, 3 do
        local b = selBtns[k]
        if b.__ekey == cur then
          b:SetBackdropColor(0.32, 0.27, 0.15, 0.98)
          b:SetBackdropBorderColor(0.85, 0.7, 0.35, 1)
        else
          b:SetBackdropColor(0.16, 0.15, 0.14, 0.95)
          b:SetBackdropBorderColor(0.4, 0.37, 0.33, 1)
        end
      end
    end
    y = y - ROW
    return pageExtraBody(y)
  end
  return y
end

local function pageBar()
  local y = TOP

  if U.DB.barsOff == true then
    section(U.L("动作条"), y)
    y = y - SEC
    mkBtn(U.L("恢复 Uplus 动作条"), X1, y - 6, 218, 34, function()
      U.DB.barsOff = false
      if U.RebuildBag then pcall(U.RebuildBag) end
      if U.Save then U.Save() end
      if U.LayoutBar then pcall(U.LayoutBar) end
      if U.ApplyBar then pcall(U.ApplyBar) end
      if U.RefreshBar then pcall(U.RefreshBar) end
      if U.RebuildBarPage then pcall(U.RebuildBarPage) end
      if U.AskReloadIfStuck then
        U.AskReloadIfStuck(function()
          local b = U.G and U.G("UplusBar1")
          if U.DB.barsOff then return (not b) or (not b:IsShown()) end
          return b ~= nil and b:IsShown()
        end, U.L("动作条没按预期切换。\n重载界面后会按现在选的状态显示。"))
      end
      if syn then syn() end
    end)
    mkBtn(U.L("当前用客户端自带"), X3, y - 4, 104, 30, nil)
    y = y - ROW
    mkBtn(U.L("位置 / 布局存档保留，移动模式可拖动"), X1, y, 332, 30, nil)
    y = y - ROW
    return pageExtras(y)
  end

  section(U.L("选择要调的条 / 按钮"), y)
  y = y - SEC
  local sel = {}
  local EXK = { "jump", "target", "mount" }
  local EXS = { U.L("跳"), U.L("目"), U.L("马") }
  local i
  for i = 1, 7 do
    local sid = i
    local label
    if sid <= 4 then label = tostring(sid) else label = EXS[sid - 4] end
    sel[sid] = mkBtn(label, 14 + (sid - 1) * 48, y - 4, 38, 30, function()
      if sid <= 4 then
        U.DB.editKind = "bar"
        U.DB.editBar = sid
      else
        U.DB.editKind = "extra"
        U.DB.editExtra = EXK[sid - 4]
      end
      if U.RebuildBarPage then pcall(U.RebuildBarPage) end
    end)
  end
  local wl = widgetsByTab[curTab]
  wl[#wl + 1] = function()
    local k
    for k = 1, 7 do
      local on
      if k <= 4 then
        on = (U.DB.editKind ~= "extra" and U.DB.editBar == k)
      else
        on = (U.DB.editKind == "extra" and U.DB.editExtra == EXK[k - 4])
      end
      local b = sel[k]
      if on then
        b:SetBackdropColor(0.32, 0.27, 0.15, 0.98)
        b:SetBackdropBorderColor(0.85, 0.7, 0.35, 1)
        b.isSel = true
      else
        b:SetBackdropColor(0.16, 0.15, 0.14, 0.95)
        b:SetBackdropBorderColor(0.4, 0.37, 0.33, 1)
        b.isSel = nil
      end
    end
  end
  y = y - ROW

  if U.DB.editKind == "extra" then
    if U.DB.extraOff == true then
      mkBtn(U.L("恢复 Uplus 跳跃/目标"), X1, y - 6, 218, 34, function()
        U.DB.extraOff = false
        if U.Save then U.Save() end
        if U.ApplyExtra then pcall(U.ApplyExtra) end
        if U.RebuildBarPage then pcall(U.RebuildBarPage) end
        if U.AskReloadIfStuck then
          U.AskReloadIfStuck(function() return U.ExtraApplied and U.ExtraApplied() end,
            U.L("跳跃/目标没按预期切换。\n重载界面后会按现在选的状态显示。"))
        end
        if syn then syn() end
      end)
      y = y - ROW
      return y
    end
    return pageExtraBody(y)
  end

  local function conf() return U.BarConf(U.DB.editBar or 1) end

  section(U.L("布局"), y - 5)
  y = y - SEC + 10
  stepper(y, U.L("格子总数"), function() return conf().slots or 12 end,
    function(v)
      local slots = math.floor(v + 0.5)
      if slots < 1 then slots = 1 elseif slots > 12 then slots = 12 end
      if U.SyncBarSize then pcall(U.SyncBarSize, U.DB.editBar) end
      conf().slots = slots
      if U.KeepBarCorner then pcall(U.KeepBarCorner, U.DB.editBar) end
      if U.ApplyBar then pcall(U.ApplyBar) end
    end, 1, 12, 1); y = y - ROW
  stepper(y, U.L("每行数量"), function() return conf().cols end,
    function(v)
      if U.SyncBarSize then pcall(U.SyncBarSize, U.DB.editBar) end
      conf().cols = math.floor(v + 0.5)
      if U.KeepBarCorner then pcall(U.KeepBarCorner, U.DB.editBar) end
      if U.ApplyBar then pcall(U.ApplyBar) end
    end, 1, 12, 1); y = y - ROW
  stepper(y, U.L("格子大小"), function() return U.ExtraSizeToOffset(conf().size) end,
    function(v)
      local actual = U.ExtraOffsetToSize(math.floor(v + 0.5))
      local minSize, maxSize = U.EXTRA_SIZE_MIN or 58, U.EXTRA_SIZE_MAX or 154
      if actual < minSize then actual = minSize elseif actual > maxSize then actual = maxSize end
      if U.SyncBarSize then pcall(U.SyncBarSize, U.DB.editBar) end
      conf().size = actual
      if U.KeepBarCorner then pcall(U.KeepBarCorner, U.DB.editBar) end
      if U.ApplyBar then pcall(U.ApplyBar) end
    end, (U.EXTRA_SIZE_MIN_OFFSET or -32), (U.EXTRA_SIZE_MAX_OFFSET or 64), 2); y = y - ROW
  stepper(y, U.L("间距"), function() return conf().gap end,
    function(v)
      if U.SyncBarSize then pcall(U.SyncBarSize, U.DB.editBar) end
      conf().gap = math.floor(v + 0.5)
      if U.KeepBarCorner then pcall(U.KeepBarCorner, U.DB.editBar) end
      if U.ApplyBar then pcall(U.ApplyBar) end
    end, 0, 20, 2); y = y - ROW
  stepper(y, U.L("透明度"), function() return conf().alpha or 1 end,
    function(v)
      conf().alpha = v
      if U.ApplyBar then pcall(U.ApplyBar) end
    end, 0.2, 1.0, 0.1, 1); y = y - ROW
  y = y - 6

  section(U.L("显示"), y)
  y = y - SEC
  toggleRow(X1, y, U.L("简洁"), function() return U.DB.simple == true end, function(v)
    U.DB.simple = v
    if U.RefreshBar then pcall(U.RefreshBar) end
  end, BW)
  toggleRow(X2, y, U.L("锁定"), function() return U.DB.lock == true end, function(v)
    U.DB.lock = v
    if U.MarkManualActionBarLock then pcall(U.MarkManualActionBarLock) end
    if U.RebuildBag then pcall(U.RebuildBag) end
  end, BW)
  toggleRow(X3, y, function(on) return on and U.L("显示") or U.L("隐藏") end, function()
    return U.DB.bars[U.DB.editBar] ~= false
  end, function(v)
    U.DB.bars[U.DB.editBar] = v
    if U.ApplyBar then pcall(U.ApplyBar) end
  end, BW)
  y = y - ROW

  section(U.L("操作"), y)
  y = y - SEC
  mkBtn(U.L("重置位置"), X1, y, BW, 30, function()
    U.DB.anchors[U.DB.editBar] = nil
    if U.Save then U.Save() end
    if U.LayoutBar then pcall(U.LayoutBar) end
  end)
  mkBtn(U.L("贴合动作条"), X2, y, BW, 30, function()
    if U.StackBars then pcall(U.StackBars) end
    if syn then syn() end
  end)
  mkBtn(U.L("改用原生"), X3, y, BW, 30, function()
    U.DB.barsOff = true
    if U.RebuildBag then pcall(U.RebuildBag) end
    -- 原生动作条与独立按钮互不联动：切原生动作条后，跳跃/目标仍用 Uplus 的。
    U.DB.extraOff = false
    if U.Save then U.Save() end
    if U.ApplyBar then pcall(U.ApplyBar) end
    if U.ApplyExtra then pcall(U.ApplyExtra) end
    if U.RebuildBarPage then pcall(U.RebuildBarPage) end
      if U.AskReloadIfStuck then
        U.AskReloadIfStuck(function()
          local b = U.G and U.G("UplusBar1")
          if U.DB.barsOff then return (not b) or (not b:IsShown()) end
          return b ~= nil and b:IsShown()
        end, U.L("动作条没按预期切换。\n重载界面后会按现在选的状态显示。"))
      end
    if syn then syn() end
  end)

  return y
end

-- ===== 第 1 页：资源条 =====
local RES_LABEL = { power = U.L("能量"), combo = U.L("连击"), self = U.L("自己"),
                    target = U.L("目标"), pet = U.L("宠物"), shard = U.L("碎片"),
                    swing = U.L("平砍"), swingranged = U.L("远程") }
local resSel
local resPop, resPopKey
local function HideResPop() if resPop then resPop:Hide() end end
U.HideResPopup = HideResPop
local resPopTitle, resPopVal, resPopText, resPopOff

-- 这一行当前行高：单独设置优先，否则用基准（连击/碎片 +2）
local function ResRowH(k)
  local h = U.DB.resH
  if type(h) == "table" and tonumber(h[k]) then return tonumber(h[k]) end
  local base = tonumber(U.DB.resHBase) or 12
  if k == "combo" or k == "shard" then base = base + 2 end
  if (k == "swing" or k == "swingoff") and base > 4 then base = 4 end
  return base
end

local function ResPopRefresh()
  if not resPop or not resPopKey then return end
  local k = resPopKey
  resPopTitle:SetText(L(RES_LABEL[k] or k))
  resPopVal:SetText(tostring(ResRowH(k)))
  local txt = (U.ResTxtOn and U.ResTxtOn(k)) and U.L("开") or U.L("关")
  local textLabel = L("文字：" .. txt)
  resPopText.lbl:SetText(textLabel)
  setToggle(resPopText, textLabel, txt == U.L("开"))
  local on = (U.ResPartOn and U.ResPartOn(k)) and true or false
  local offLabel = L(on and U.L("关闭这一行") or U.L("打开这一行"))
  resPopOff.lbl:SetText(offLabel)
  setToggle(resPopOff, offLabel, on)
end

local function ResPopShow(key, btn, rowY)
  if not resPop then return end
  if (U.ResCanPart and not U.ResCanPart(key)) then
    if U.Say then U.Say(L("这一项当前不可用")) end
    return
  end
  resPopKey = key
  ResPopRefresh()
  resPop:ClearAllPoints()
  -- 固定在面板外侧：面板在左半边就靠右边显示，在右半边就靠左边显示
  if PanelCx() <= 0 then
    resPop:SetPoint("TOPLEFT", p, "TOPRIGHT", 10, -96)
  else
    resPop:SetPoint("TOPRIGHT", p, "TOPLEFT", -10, -96)
  end
  resPop:Show()
  if resPop.Raise then pcall(resPop.Raise, resPop) end
end

local function pageRes()
  local y = TOP

  section(U.L("显示"), y)
  y = y - SEC
  toggleRow(X1, y, U.L("显示"), function() return U.DB.resOn ~= false end, function(v)
    U.DB.resOn = v
    if U.ApplyRes then pcall(U.ApplyRes) end
  end, BW)
  toggleRow(X2, y, U.L("背景"), function() return U.DB.resBg ~= false end, function(v)
    U.DB.resBg = v
    if U.LayoutRes then pcall(U.LayoutRes) end
  end, BW)
  toggleRow(X3, y, U.L("仅战斗"), function() return U.DB.resCombatOnly == true end, function(v)
    U.DB.resCombatOnly = v
    if U.ApplyRes then pcall(U.ApplyRes) end
  end, BW)
  y = y - ROW

  section(U.L("尺寸"), y)
  y = y - SEC
  stepper(y, U.L("宽度"), function() return U.DB.resWidth or 200 end, function(v)
    U.DB.resWidth = math.floor(v + 0.5)
    if U.ApplyRes then pcall(U.ApplyRes) end
  end, 120, 320, 10); y = y - ROW
  stepper(y, U.L("缩放"), function() return U.DB.resScale or 1 end, function(v)
    U.DB.resScale = v
    if U.ApplyRes then pcall(U.ApplyRes) end
  end, 0.8, 1.6, 0.1, 1); y = y - ROW
  stepper(y, U.L("透明度"), function() return U.DB.resAlpha or 1 end, function(v)
    U.DB.resAlpha = v
    if U.ApplyRes then pcall(U.ApplyRes) end
  end, 0.3, 1, 0.1, 1); y = y - ROW

  y = y - 3
  section(U.L("组件（点开可单独调行高 / 文字 / 开关）"), y)
  y = y - SEC
  local function part(key, label, x)
    local b
    b = mkBtn(label, x, y, BW, 30, function()
      if U.ResCanPart and not U.ResCanPart(key) then
        if U.Say then U.Say(L(label) .. L("：当前不可用")) end
        return
      end
      if resSel == key then resSel = nil else resSel = key end   -- 注意不能写成 a and nil or b
      if U.ResPreview then pcall(U.ResPreview, resSel) end
      if U.RebuildResPage then pcall(U.RebuildResPage) end
    end)
    local wl = widgetsByTab[curTab]
  wl[#wl + 1] = function()
      local usable = (not U.ResCanPart) or (U.ResCanPart(key) and true or false)
      local on = usable and ((U.ResPartOn and U.ResPartOn(key)) and true or false)
      setToggle(b, L(label), on)
      -- 绿边只表示「这一行开着」；被选中调参的按钮用金边区分
      if resSel == key then b:SetBackdropBorderColor(0.85, 0.70, 0.35, 1) end
      if not usable then
        b:SetBackdropBorderColor(0.3, 0.3, 0.3, 1)
        b:SetBackdropColor(0.11, 0.11, 0.11, 0.95)
        b.lbl:SetText(tint(label, false))
        b.__disabled = true
      else
        b.__disabled = nil
        b.lbl:SetTextColor(1, 1, 1)
      end
    end
    return b
  end
  part("power", U.L("能量"), X1)
  part("combo", U.L("连击"), X2)
  part("self", U.L("自己"), X3)
  y = y - ROW
  part("target", U.L("目标"), X1)
  part("pet", U.L("宠物"), X2)
  part("shard", U.L("碎片"), X3)
  y = y - ROW
  part("swing", U.L("平砍"), X1)
  part("swingranged", U.L("远程"), X2)
  y = y - ROW

  -- 选中组件后，选项直接展示在按钮下方（不再弹右侧小窗）
  if resSel and RES_LABEL[resSel] then
    section(L("「" .. (RES_LABEL[resSel] or resSel) .. U.L("」选项")), y)
    y = y - SEC
    -- 平砍那两条要能做得更薄（下限 4），其它行沿用 8
    local hMin = 8
    if resSel == "swing" then hMin = 4
    elseif resSel == "swingranged" then hMin = 6 end
    stepper(y + 10, U.L("行高"), function() return ResRowH(resSel) end, function(v)
      U.DB.resH = U.DB.resH or {}
      U.DB.resH[resSel] = v
      if U.UpdateRes then pcall(U.UpdateRes) end
    end, hMin, 20, 1, 0); y = y - ROW
    -- 行高控件和上移/下移这一排按钮之间留一点额外间距
    -- 位置：和上一条 / 下一条交换（主手副手一起挪，不会分开）
    -- 上移 / 下移 / 文字 / 显示 放在同一排（4 个小按钮），少占一行
    local SW = 76
    mkBtn(U.L("上移"), X1, y, SW, 30, function()
      if U.ResMove then pcall(U.ResMove, resSel, -1) end
    end)
    mkBtn(U.L("下移"), X1 + 80, y, SW, 30, function()
      if U.ResMove then pcall(U.ResMove, resSel, 1) end
    end)
    toggleRow(X1 + 160, y, U.L("文字"), function()
      return (U.ResTxtOn and U.ResTxtOn(resSel)) and true or false
    end, function(v)
      if U.ResTxtSet then U.ResTxtSet(resSel, v)
      else
        U.DB.resTxt = U.DB.resTxt or {}
        U.DB.resTxt[resSel] = v
      end
      if U.LayoutRes then pcall(U.LayoutRes) end
    end, SW, function()
      return (not U.ResCanText) or U.ResCanText(resSel)
    end)
    toggleRow(X1 + 240, y, function(on) return (on and U.L("显示") or U.L("隐藏")) end, function()
      return (U.ResPartOn and U.ResPartOn(resSel)) and true or false
    end, function(v)
      if U.SetResPart then pcall(U.SetResPart, resSel, v)
      else
        U.DB.resParts = U.DB.resParts or {}
        U.DB.resParts[resSel] = v
        if U.UpdateRes then pcall(U.UpdateRes) end
      end
    end, SW)
  end
  return y
end

local function BuildResPop()
  if resPop then return resPop end
  resPop = CreateFrame("Frame", "UplusResPopup", UIParent)
  resPop:SetWidth(200)
  resPop:SetHeight(176)
  if resPop.SetFrameStrata then resPop:SetFrameStrata("HIGH") end
  if resPop.SetFrameLevel then resPop:SetFrameLevel((tonumber(p:GetFrameLevel()) or 1) + 20) end
  resPop:SetBackdrop({
    bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = true, tileSize = 16, edgeSize = 10,
    insets = { left = 3, right = 3, top = 3, bottom = 3 },
  })
  resPop:SetBackdropColor(0.05, 0.05, 0.07, 0.96)
  resPop:SetBackdropBorderColor(0.62, 0.52, 0.30, 1)
  goldEdge(resPop, 2)

  resPopTitle = resPop:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  resPopTitle:SetPoint("TOPLEFT", resPop, "TOPLEFT", 10, -8)
  resPopTitle:SetText(L("组件"))
  if resPopTitle.SetTextColor then resPopTitle:SetTextColor(0.85, 0.70, 0.35) end

  local hdLbl = resPop:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  hdLbl:SetPoint("TOPLEFT", resPop, "TOPLEFT", 12, -38)
  hdLbl:SetText(L("行高"))
  resPopVal = resPop:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  resPopVal:SetPoint("TOPRIGHT", resPop, "TOPRIGHT", -92, -38)
  resPopVal:SetText("12")

  local function popBtn(text, w, h, x, y, fn)
    local b = CreateFrame("Button", nil, resPop)
    b:SetWidth(w)
    b:SetHeight(h)
    b:SetPoint("TOPLEFT", resPop, "TOPLEFT", x, y)
    b:SetBackdrop({
      bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
      edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
      tile = true, tileSize = 16, edgeSize = 10,
      insets = { left = 2, right = 2, top = 2, bottom = 2 },
    })
    b:SetBackdropColor(0.16, 0.15, 0.14, 0.95)
    b:SetBackdropBorderColor(0.62, 0.52, 0.30, 1)
    b.lbl = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    b.lbl:SetPoint("CENTER", b, "CENTER")
    b.__w = w
    text = L(text)
    b.lbl:SetText(tint(text, true))
    FitButtonLabel(b, text)
    b:SetScript("OnClick", function() if fn then pcall(fn) end end)
    return b
  end

  local function editH(d)
    local k = resPopKey
    if not k then return end
    local v = ResRowH(k) + d
    if v < 8 then v = 8 elseif v > 20 then v = 20 end
    U.DB.resH = U.DB.resH or {}
    U.DB.resH[k] = v
    if U.UpdateRes then pcall(U.UpdateRes) end
    if U.Save then U.Save() end
    ResPopRefresh()
  end

  popBtn("-", 34, 26, 118, -32, function() editH(-1) end)
  popBtn("+", 34, 26, 156, -32, function() editH(1) end)

  resPopText = popBtn(U.L("文字：开"), 176, 28, 12, -66, function()
    local k = resPopKey
    if not k then return end
    local cur = (U.ResTxtOn and U.ResTxtOn(k)) and true or false
    U.DB.resTxt = U.DB.resTxt or {}
    U.DB.resTxt[k] = not cur
    if U.LayoutRes then pcall(U.LayoutRes) end
    if U.Save then U.Save() end
    ResPopRefresh()
  end)

  resPopOff = popBtn(U.L("关闭这一行"), 176, 28, 12, -100, function()
    local k = resPopKey
    if not k then return end
    local on = (U.ResPartOn and U.ResPartOn(k)) and true or false
    if U.SetResPart then pcall(U.SetResPart, k, not on)
    else
      U.DB.resParts = U.DB.resParts or {}
      U.DB.resParts[k] = not on
      if U.UpdateRes then pcall(U.UpdateRes) end
    end
    if U.Save then U.Save() end
    ResPopRefresh()
  end)

  popBtn(U.L("收起"), 176, 26, 12, -134, function() resPop:Hide() end)
  resPop:Hide()
  return resPop
end

-- 页内状态变了（比如动作条从「关」变「开」），要重建这一页的控件，
-- 否则面板上还显示旧状态的那套按钮
-- 用页构建函数返回的最终 y 精确设页高（底部固定按钮留 96px）
local function MeasurePage(n, builder)
  if type(builder) ~= "function" then return end
  local oldBuilding = buildingPage
  buildingPage = true
  pageBottom = nil
  local ok, yEnd = pcall(builder)
  buildingPage = oldBuilding
  if not ok then error(yEnd) end
  local bottom = pageBottom
  if type(bottom) ~= "number" then
    if type(yEnd) ~= "number" or yEnd >= 0 then return end
    bottom = yEnd - 30
  end
  PAGE_END[n] = bottom
  local h = math.floor(-bottom + FooterGap(n) + 34 + 7)
  if h < 300 then h = 300 end
  TAB_H[n] = h
end

local function RebuildPage(n, builder)
  if not p or type(builder) ~= "function" then return end
  local list = pages[n]
  if list then
    local k
    for k = 1, #list do
      local o = list[k]
      if o then
        if o.__poolKind then PoolGive(o.__poolKind, o)
        elseif o.Hide then pcall(o.Hide, o) end
      end
    end
  end
  pages[n] = {}
  widgetsByTab[n] = {}
  local stay = curTab
  curTab = n
  MeasurePage(n, builder)
  curTab = stay
  switchTab(stay)
  if syn then syn() end
end

function U.PanelTabHeight(n) return TAB_H[tonumber(n) or 0] end

function U.RebuildBarPage() RebuildPage(1, pageBar) end
function U.RebuildResPage() RebuildPage(2, pageRes) end
function U.RebuildCtrlPage() RebuildPage(3, pageCtrl) end
function U.RefreshPanel()
  if not p or not panelShown then return end
  if curTab == 1 then RebuildPage(1, pageBar)
  elseif curTab == 2 then RebuildPage(2, pageRes)
  elseif curTab == 3 then RebuildPage(3, pageCtrl) end
end

local function Build()
  if p then return p end
  p = CreateFrame("Frame", "UplusConfig", UIParent)
  p:SetWidth(360)
  p:SetHeight(TAB_H[1])
  curTab = 1
  placePanel()
  -- 配置面板在动作条之上、游戏菜单等对话框之下；按钮和背景保持同一层。
  p:SetFrameStrata("HIGH")
  if p.SetFrameLevel then pcall(p.SetFrameLevel, p, 1) end
  p:SetMovable(true)
  p:EnableMouse(true)
  p:SetScript("OnMouseDown", function()
    local cx, cy = GetCursorPosition()
    local sc = (UIParent:GetEffectiveScale()) or 1
    if sc <= 0 then sc = 1 end
    pDrag = { sx = cx / sc, sy = cy / sc, cx = PanelCx(), ty = PanelTy() }
  end)
  p:SetScript("OnMouseUp", function()
    local d = pDrag
    pDrag = nil
    pDragEnd(d)
  end)
  if type(U.RoundEdge) == "function" then
    U.RoundEdge(p, 28)
    p:SetBackdropBorderColor(0.44, 0.36, 0.22, 1)
    local fill = U.RoundFill(p)
    if fill then fill:SetColor(0.10, 0.11, 0.14, 0.94) end
    p.__uiFill = fill
  else
    p:SetBackdrop({
      bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
      edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
      tile = true, tileSize = 16, edgeSize = 12,
      insets = { left = 4, right = 4, top = 4, bottom = 4 },
    })
    p:SetBackdropColor(0.04, 0.04, 0.06, 0.82)
    p:SetBackdropBorderColor(0.28, 0.24, 0.16, 1)
    goldEdge(p, 2)
    local bgtex = p:CreateTexture(nil, "BACKGROUND")
    bgtex:SetAllPoints(p)
    bgtex:SetTexture(0, 0, 0, 0.15)
  end
  p:Hide()

  -- 插件自己的图标（自己画的，见 media/uup_icon.tga）
  local logo = p:CreateTexture(nil, "ARTWORK")
  logo:SetTexture("Interface\\AddOns\\Uplus\\media\\uup_icon")
  logo:SetWidth(30)
  logo:SetHeight(30)
  logo:SetPoint("TOPLEFT", p, "TOPLEFT", 12, -6)
  p.logo = logo

  local title = p:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  title:SetPoint("LEFT", logo, "RIGHT", 8, 0)
  title:SetText(L("|cffd8c081Uplus|r |cff888888设置|r  |cff888888by Hxy|r"))

  scaleLbl = p:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  scaleLbl:SetPoint("RIGHT", p, "TOPRIGHT", -78, -19)
  scaleLbl:SetText(string.format("%.1f", U.DB.panelScale or 1))
  p:SetScale(U.DB.panelScale or 1)
  placePanel()

  local bM = mkBtn("-", 0, 0, 28, 26, function()
    applyScale((U.DB.panelScale or 1) - 0.1)
  end, true)
  bM:ClearAllPoints(); bM:SetPoint("TOPRIGHT", p, "TOPRIGHT", -48, -6)
  local bP = mkBtn("+", 0, 0, 28, 26, function()
    applyScale((U.DB.panelScale or 1) + 0.1)
  end, true)
  bP:ClearAllPoints(); bP:SetPoint("TOPRIGHT", p, "TOPRIGHT", -14, -6)

  pages[1], pages[2], pages[3] = {}, {}, {}

  local ti
  -- 顶部的页签铺满整行：左右各留 10，中间 6 的缝
  local TW, TSTEP = 110, 116
  for ti = 1, #TABS do
    local mi = ti
    tabBtns[ti] = mkBtn(TABS[ti], 10 + (mi - 1) * TSTEP, -46, TW, 32, function()
      switchTab(mi)
    end, true)
  end

  curTab = 1; MeasurePage(1, pageBar)
  curTab = 2; MeasurePage(2, pageRes)
  curTab = 3; MeasurePage(3, pageCtrl)

  -- 底部固定一行：移动模式 + 关闭（切页也一直在，不随页签藏）
  local moveBtn = mkBtn(U.L("移动模式"), 0, 0, 110, 34, function()
    U.SetMove(not U.move)
    if syn then syn() end
  end, true)
  moveBtn:ClearAllPoints()
  moveBtn:SetPoint("BOTTOMLEFT", p, "BOTTOMLEFT", 10, 7)
  local wl = widgetsByTab[curTab]
  wl[#wl + 1] = function()
    local on = U.move and true or false
    local txt = L(on and U.L("退出移动") or U.L("移动模式"))
    setToggle(moveBtn, txt, on)
  end

  -- 吸附：公共按钮（所有页都在），放移动模式后面、关闭前面
  local snapBtn = mkBtn(U.L("吸附"), 0, 0, 110, 34, function()
    local v = not (U.DB.extra and U.DB.extra.snap ~= false)
    U.DB.extra.snap = v
    if U.ApplyExtra then pcall(U.ApplyExtra) end
    if U.Save then U.Save() end
    if syn then syn() end
  end, true)
  snapBtn:ClearAllPoints()
  snapBtn:SetPoint("BOTTOMLEFT", p, "BOTTOMLEFT", 126, 7)
  wl[#wl + 1] = function()
    local on = (U.DB.extra and U.DB.extra.snap ~= false) and true or false
    setToggle(snapBtn, L("吸附"), on)
  end

  local close = mkBtn(U.L("关闭"), 0, 0, 110, 34, function()
    if U.HideResPopup then pcall(U.HideResPopup) end
    panelShown = false
    if U.ResPreview then pcall(U.ResPreview, nil) end
    p:Hide()
    if U.move then U.SetMove(false) end
  end, true)
  close:ClearAllPoints()
  close:SetPoint("BOTTOMLEFT", p, "BOTTOMLEFT", 242, 7)

  positionFooter = function()
    local tab = curTab
    local bottom = PAGE_END[tab]
    if type(bottom) ~= "number" then return end
    local fg = FooterGap(tab)
    p:SetHeight(math.max(300, -bottom + fg + 34 + 7))
    local top = bottom - fg
    local btns = { { moveBtn, 10 }, { snapBtn, 126 }, { close, 242 } }
    local i
    for i = 1, #btns do
      local b, x = btns[i][1], btns[i][2]
      b:ClearAllPoints()
      b:SetPoint("TOPLEFT", p, "TOPLEFT", x, top)
    end
  end
  positionFooter()

  switchTab(1)
  if syn then syn() end
  return p
end

function U.OpenPanel()
  local ok, panel = pcall(Build)
  if not ok then
    p = nil            -- 半成品丢掉，下次打开重新构建
    U.Say(L("面板构建失败：") .. tostring(panel))
    return
  end
  if panelShown then
    panelShown = false
    panel:Hide()
    if U.HideResPopup then pcall(U.HideResPopup) end
    if U.move then U.SetMove(false) end
  else
    panelShown = true
    panel:Show()
    if syn then pcall(syn) end
  end
end

-- 收纳袋里的「Uplus」入口用的是旧名字
function U.OpenConfig()
  if U.OpenPanel then U.OpenPanel() end
end

-- 面板改成第一次打开时才建（进图时别把三页控件全建出来，明显拖慢加载）
-- U.OpenPanel 里已经会 pcall(Build)
