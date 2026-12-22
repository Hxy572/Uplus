-- Uplus 小地图收纳袋
-- 只放 Uplus 自己的功能入口；不再扫描、收集、隐藏第三方插件的小地图图标。
Uplus = Uplus or {}
local U = Uplus

local ICON, COLS, PAD, GAP = 34, 4, 6, 9
-- 点击区域：比图标本体大一圈，手指好按；图标本体仍是 22×27
local TOGGLE_W, TOGGLE_H = 30, 36
local BAG_ICON_W, BAG_ICON_H = 22, 27

local panel   -- 收纳袋面板
local toggle
local lastTouch = 0
local entries = {}
local proxies = {}

-- 和配置面板同一套：2px 金色细边，四边各一条
local GOLD = { 0.85, 0.70, 0.35, 0.95 }

local function goldEdge(parent, edge)
  local function tex()
    local t = parent:CreateTexture(nil, "OVERLAY")
    t:SetTexture(GOLD[1], GOLD[2], GOLD[3], GOLD[4])
    return t
  end
  local top = tex()
  top:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, 0)
  top:SetPoint("TOPRIGHT", parent, "TOPRIGHT", 0, 0)
  top:SetHeight(edge)
  local bot = tex()
  bot:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", 0, 0)
  bot:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", 0, 0)
  bot:SetHeight(edge)
  local left = tex()
  left:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, 0)
  left:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", 0, 0)
  left:SetWidth(edge)
  local right = tex()
  right:SetPoint("TOPLEFT", parent, "TOPRIGHT", 0, 0)
  right:SetPoint("BOTTOMLEFT", parent, "BOTTOMRIGHT", 0, 0)
  right:SetWidth(edge)
end

local function G(n) return _G[n] end

local function touch()
  lastTouch = GetTime()
end

local function BuildPanel()
  if panel then return panel end
  if not G("Minimap") then return nil end
  panel = CreateFrame("Frame", "UplusBagPanel", UIParent)
  panel:SetFrameStrata("DIALOG")
  panel:SetBackdrop({
    bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = true, tileSize = 16, edgeSize = 10,
    insets = { left = 3, right = 3, top = 3, bottom = 3 },
  })
  -- 和控制面板一致：深底 + 暗金内边 + 2px 金色外框
  panel:SetBackdropColor(0.04, 0.04, 0.06, 0.82)
  panel:SetBackdropBorderColor(0.28, 0.24, 0.16, 1)
  local bg = panel:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints(panel)
  bg:SetTexture(0, 0, 0, 0.15)
  goldEdge(panel, 2)
  panel:EnableMouse(true)
  panel:SetScript("OnMouseDown", touch)
  panel:SetScript("OnMouseUp", touch)
  panel:SetScript("OnMouseWheel", touch)
  panel:SetWidth(PAD * 2 + COLS * ICON + (COLS - 1) * GAP)
  panel:SetHeight(PAD * 2 + ICON)
  panel:Hide()

  -- 固定贴着「图」按钮弹出来（按钮还没建就退回小地图左下），不可拖动
  local tg = G("UplusBagBtn")
  if tg then
    panel:SetPoint("TOPRIGHT", tg, "TOPLEFT", -6, 4)
  else
    panel:SetPoint("TOPRIGHT", G("Minimap"), "BOTTOMLEFT", -46, 0)
  end
  return panel
end

local function Layout()
  if not panel then return end
  local n = #entries
  local cols = math.min(COLS, math.max(1, n))
  local rows = math.ceil(n / cols)
  if rows < 1 then rows = 1 end
  panel:EnableMouse(true)
  panel:SetWidth(PAD * 2 + cols * ICON + (cols - 1) * GAP)
  panel:SetHeight(PAD * 2 + rows * ICON + (rows - 1) * GAP)
  local i
  for i = 1, #proxies do proxies[i]:Hide() end
  for i = 1, n do
    local e = entries[i]
    local p = e.proxy
    if not p then
      p = CreateFrame("Button", nil, panel)
      p.__uupBagProxy = true
      proxies[#proxies + 1] = p
      p:SetWidth(ICON)
      p:SetHeight(ICON)
      local tex = p:CreateTexture(nil, "ARTWORK")
      tex:SetAllPoints(p)
      tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
      p.icon = tex
      p.lbl = p:CreateFontString(nil, "OVERLAY", "GameFontNormal")
      p.lbl:SetPoint("CENTER", p, "CENTER", 0, 0)
      p.entry = e
      p:SetScript("OnClick", function()
        lastTouch = GetTime()
        local en = p.entry
        if en and en.onclick then pcall(en.onclick) end
      end)
      p:SetScript("OnMouseDown", touch)
      p:SetScript("OnMouseUp", touch)
      e.proxy = p
    end
    p.entry = e
    p:ClearAllPoints()
    p:SetPoint("TOPLEFT", panel, "TOPLEFT",
      PAD + ((i - 1) % cols) * (ICON + GAP),
      -(PAD + math.floor((i - 1) / cols) * (ICON + GAP)))
    if e.iconOf then e.icon = e.iconOf() end
    if e.icon then
      p.icon:SetTexture(e.icon)
      p.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
      p.icon:Show()
      p.lbl:SetText("")
    elseif e.badge then
      p.icon:Hide()
      if not p.badgeBg then
        local bb = p:CreateTexture(nil, "BACKGROUND")
        bb:SetAllPoints(p)
        bb:SetTexture("Interface\\AddOns\\Uplus\\tex\\btn_round_fill")
        bb:SetVertexColor(0.06, 0.06, 0.07)
        bb:SetAlpha(0.55)
        p.badgeBg = bb
        local ring = p:CreateTexture(nil, "OVERLAY")
        ring:SetAllPoints(p)
        ring:SetTexture("Interface\\AddOns\\Uplus\\tex\\btn_round")
        p.badgeRing = ring
      end
      p.lbl:SetText("|cffd9a441" .. e.badge .. "|r")
      if p.lbl.SetFont then pcall(p.lbl.SetFont, p.lbl, "Fonts\\FZLBJW.TTF", e.badgeSize or 16, "OUTLINE") end
    else
      p.icon:Hide()
      p.lbl:SetText(e.name and string.sub(e.name, 1, 1) or "?")
    end
    p:Show()
  end
end

local function BarLockAvailable()
  return U.DB ~= nil and U.DB.barsOff ~= true and U.DB.modBar ~= false
end

local autoLockedByCombat = false

local function SetLock(locked, silent)
  if not U.DB then return end
  if not silent then autoLockedByCombat = false end
  locked = locked and true or false
  if (U.DB.lock == true) == locked then return end
  U.DB.lock = locked
  if U.Save then pcall(U.Save) end
  if U.RefreshBar then pcall(U.RefreshBar) end
  if not silent and U.Say then
    U.Say(locked and U.L("动作条已锁定") or U.L("动作条已解锁"))
  end
  local function refresh()
    if U.RebuildBag then pcall(U.RebuildBag) end
    if U.RefreshPanel then pcall(U.RefreshPanel) end
  end
  if U.Defer then U.Defer("baglock", refresh) else refresh() end
end

-- 设置面板/小地图按钮手动改锁定时，战斗结束后保留这个手动状态。
function U.MarkManualActionBarLock()
  autoLockedByCombat = false
end

-- 固定入口：全部是 Uplus 自己的功能
local fixed = {
  {
    name = "Uplus",
    icon = "Interface\\AddOns\\Uplus\\media\\uup_icon",   -- 用插件自己的图标
    onclick = function() if U.OpenConfig then U.OpenConfig() end end,
  },
  {
    name = U.L("目标 debuff"),
    badge = U.L("监"),
    onclick = function()
      -- 先收起收纳袋，免得挡住参数面板
      if panel then pcall(panel.Hide, panel) end
      if type(UP_DT_CFG_OPEN) == "function" then pcall(UP_DT_CFG_OPEN)
      else U.Say(U.L("debuff 计时未加载")) end
    end,
  },
  {
    name = U.L("重载"),
    badge = "R",
    onclick = function()
      if panel then pcall(panel.Hide, panel) end
      if type(ReloadUI) == "function" then pcall(ReloadUI) end
    end,
  },
  {
    -- 最后一个：动作条锁（锁定后点格子不弹选择器）
    name = U.L("动作条锁"),
    needsBar = true,
    iconOf = function()
      local locked = U.DB and U.DB.lock
      return "Interface\\AddOns\\Uplus\\tex\\" .. (locked and "barlock" or "barunlock")
    end,
    onclick = function()
      SetLock(not (U.DB and U.DB.lock), false)
    end,
  },
}

-- 客户端主菜单（GameMenuFrame）一打开，收纳袋要让开
local menuHooked = false
local function YieldToGameMenu()
  if panel and panel:IsShown() then pcall(panel.Hide, panel) end
end

local function HookGameMenu()
  if menuHooked then return end
  local m = G("GameMenuFrame")
  if not m then return end
  menuHooked = true
  if m.HookScript then
    pcall(m.HookScript, m, "OnShow", YieldToGameMenu)
  elseif m.SetScript then
    local old = m.GetScript and m:GetScript("OnShow")
    pcall(m.SetScript, m, "OnShow", function(...)
      if old then pcall(old, ...) end
      YieldToGameMenu()
    end)
  end
end
HookGameMenu()
if U.TickEvery then U.TickEvery("bagmenuhook", 2, HookGameMenu) end

function U.RebuildBag()
  entries = {}
  local i
  local lockEntry = BarLockAvailable()
  for i = 1, #fixed do
    local e = fixed[i]
    if not e.needsBar or lockEntry then entries[#entries + 1] = e end
  end
  Layout()
end

function U.OpenBag()
  HookGameMenu()
  local p = BuildPanel()
  if not p then return end
  -- 锚点：收纳袋按钮（小地图左边那个），不是小地图本身
  if toggle then
    p:ClearAllPoints()
    p:SetPoint("TOPRIGHT", toggle, "BOTTOMLEFT", 6, -6)
  end
  if p:IsShown() then p:Hide() return end
  U.RebuildBag()
  lastTouch = GetTime()
  p:Show()
end

function U.RefreshBag()
  if not toggle then
    if not G("Minimap") then return end
    toggle = CreateFrame("Button", "UplusBagBtn", UIParent)
    toggle:SetWidth(TOGGLE_W)
    toggle:SetHeight(TOGGLE_H)
    -- 固定在小地图左边框中心（跟着地图走，地图移动也跟着）
    toggle:SetPoint("CENTER", G("Minimap"), "LEFT", 0, 0)
    toggle:SetFrameStrata("HIGH")
    -- 不要边框：金线和底色都不要，只留图标本体
    local ic = toggle:CreateTexture(nil, "ARTWORK")
    ic:SetWidth(BAG_ICON_W)
    ic:SetHeight(BAG_ICON_H)
    ic:SetPoint("CENTER", toggle, "CENTER", 0, 0)
    ic:SetTexture("Interface\\AddOns\\Uplus\\media\\bag_icon")
    -- 贴图 64×64 里有效像素是 x 9–55、y 7–64，四周有透明留白，裁掉才会真正撑满
    ic:SetTexCoord(0.14, 0.86, 0.11, 1.00)
    toggle.icon = ic
    toggle:SetScript("OnClick", function() U.OpenBag() end)
  end
  toggle:Show()
end

-- 打开后 5 秒没动就自动收起（1 秒查一次就够）
U.TickEvery("minibag_autohide", 1, function()
  if not panel or not panel:IsShown() then return end
  if GetTime() - (lastTouch or 0) > 5 then
    panel:Hide()
  end
end)

U.On("PLAYER_ENTERING_WORLD", function() pcall(U.RefreshBag) end)

-- 左下角的原生语音/延迟按钮整块关掉：不显示、不接鼠标（与收纳无关，沿用原逻辑）
local HIDDEN_NATIVE = {
  "VoiceTransmitButton", "VoiceTransmitFrame", "VoiceTransmitIcon", "VoiceTransmitBorder",
  "MainMenuBarPerformanceBarFrame", "MainMenuBarPerformanceBarFrameButton",
  "MainMenuBarPerformanceBar", "MainMenuBarPerformanceBarBorder",
}

local function GuardNative(f)
  if type(f) ~= "table" then return end
  if not f.__uupKilled then
    local oShow, oAlpha, oMouse = f.Show, f.SetAlpha, f.EnableMouse
    if oShow then
      f.Show = function(self)
        if self.__uupAllowShow then return oShow(self) end
      end
    end
    if oAlpha then
      f.SetAlpha = function(self, a)
        if self.__uupAllowShow then return oAlpha(self, a) end
        return oAlpha(self, 0)
      end
    end
    if oMouse then
      f.EnableMouse = function(self, on)
        if self.__uupAllowShow then return oMouse(self, on) end
        return oMouse(self, false)
      end
    end
    f.__uupKilled = true
  end
  if type(f.SetAlpha) == "function" then pcall(f.SetAlpha, f, 0) end
  if type(f.Hide) == "function" then pcall(f.Hide, f) end
end

local function KillHiddenNative()
  local i
  for i = 1, #HIDDEN_NATIVE do
    local f = G(HIDDEN_NATIVE[i])
    if f then GuardNative(f) end
  end
end

U.On("PLAYER_ENTERING_WORLD", function() if U.Defer then U.Defer("killnative", function() pcall(KillHiddenNative) end) end end)

U.TickEvery("minibag_kill", 5, function()
  pcall(KillHiddenNative)
end)

-- 小地图锁头：状态变了就重画；原生动作条时 RebuildBag 会直接去掉这一项。
local lastBarLock, lastLocked
U.TickEvery("minibag_lock_sync", 0.5, function()
  if not U.DB then return end
  local show = BarLockAvailable()
  local locked = U.DB.lock and true or false
  if show ~= lastBarLock or locked ~= lastLocked then
    lastBarLock, lastLocked = show, locked
    if U.RebuildBag then pcall(U.RebuildBag) end
  end
end)

-- 战斗自动锁定 / 解锁（静默，不刷聊天）。
-- 战斗前本来就锁着的保持锁着；只有自动锁上的才在退出战斗时解开。
local function CombatLockOn()
  if not U.DB then return end
  if U.DB.lock ~= true then
    autoLockedByCombat = true
    SetLock(true, true)
  end
end
local function CombatLockOff()
  if autoLockedByCombat then
    autoLockedByCombat = false
    SetLock(false, true)
  end
end

U.On("PLAYER_REGEN_DISABLED", CombatLockOn)
U.On("PLAYER_REGEN_ENABLED", CombatLockOff)
U.On("PLAYER_ENTERING_WORLD", function()
  autoLockedByCombat = false
  if type(UnitAffectingCombat) == "function" then
    local ok, inCombat = pcall(UnitAffectingCombat, "player")
    if ok and inCombat then CombatLockOn() end
  end
end)

U.RefreshBag()
