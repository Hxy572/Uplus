-- 聊天快捷栏（照 AIbar 的聊天按钮搬过来的）
-- 一排频道按钮，点一下把频道前缀填进输入框，不直接发言，防误触。
-- 位置存屏幕中心偏移 DB.chatPos = {cx, cy}；/uup move 里拖金色把手，不吸附不锚点。
local U = Uplus
local function L(s)
  if type(U.L) == "function" then return U.L(s) end
  return s
end

-- 尺寸都按缩放系数算（不用 SetScale：这台客户端 SetScale 会把 SetPoint 偏移再乘一次）
-- 间距收紧：原来 40/44（4px 缝），现在 36/38（2px 缝），整条短一截
local BASE_W, BASE_H, BASE_STEP = 36, 30, 38
local BTN_W, BTN_H, STEP = BASE_W, BASE_H, BASE_STEP
local GOLD = { 0.85, 0.70, 0.35, 0.95 }

local function ChatScale()
  local v = tonumber(U.DB and U.DB.chatbarScale) or 1
  if v < 0.6 then v = 0.6 elseif v > 1.6 then v = 1.6 end
  return v
end

local function ChatDims()
  local sc = ChatScale()
  local w = math.floor(BASE_W * sc + 0.5)
  local h = math.floor(BASE_H * sc + 0.5)
  local st = math.floor(BASE_STEP * sc + 0.5)
  if st < w + 2 then st = w + 2 end
  return w, h, st
end

BTN_W, BTN_H, STEP = ChatDims()

-- 文字跟着缩放：记住第一次拿到的字体与字号，之后按比例算
local function ScaleFont(fs, sc)
  if not fs or not fs.GetFont then return end
  local base = fs.__uupFontBase
  if not base then
    local ok, path, size, flags = pcall(fs.GetFont, fs)
    if not ok or not path then return end
    base = { path = path, size = tonumber(size) or 12, flags = flags }
    fs.__uupFontBase = base
  end
  local sz = math.floor(base.size * sc + 0.5)
  if sz < 6 then sz = 6 end
  pcall(fs.SetFont, fs, base.path, sz, base.flags or "")
end

-- 频道号按游戏里的实际列表：3 本地防务、4 世界防务、5 寻求组队
U.ChatButtons = {
  { U.L("说"), "/s ", nil, U.L("说话  /s") },
  { U.L("喊"), "/y ", nil, U.L("呼喊  /y") },
  { U.L("会"), "/g ", nil, U.L("公会  /g") },
  { U.L("队"), "/p ", nil, U.L("小队  /p") },
  { U.L("团"), "/ra ", nil, U.L("团队  /ra") },
  { U.L("综"), "/1 ", nil, U.L("综合  /1") },
  { U.L("交"), "/2 ", nil, U.L("交易  /2") },
  { U.L("本"), "/3 ", nil, U.L("本地防务  /3") },
  { U.L("世"), "/4 ", nil, U.L("世界防务  /4") },
  { U.L("组"), "/5 ", nil, U.L("寻求组队  /5") },
  { U.L("骰"), nil, "roll", U.L("掷骰  /random 100") },
}

local bar, handle
local items = {}

local function Say(t)
  if U.Say then U.Say(t) end
end

-- 找客户端的聊天输入框：这个手机客户端叫 ChatFrameEditBox（没有 1），
-- 老名字 ChatFrame1EditBox 等也兜一下
local function FindEdit()
  local names = { "ChatFrameEditBox", "ChatFrame1EditBox", "ChatFrame2EditBox", "ChatEditBox" }
  local i
  for i = 1, 4 do
    local eb = rawget(_G, names[i])
    if eb then return eb end
  end
end

-- 显示 + 拿焦点：手机上的输入法跟焦点走；ChatEdit_ActivateChat 是客户端自己的激活函数
local function FocusEdit(eb)
  if not eb then return end
  if type(ChatEdit_ActivateChat) == "function" then pcall(ChatEdit_ActivateChat, eb) end
  if eb.Show then pcall(eb.Show, eb) end
  if eb.EnableKeyboard then pcall(eb.EnableKeyboard, eb, true) end
  if eb.SetFocus then pcall(eb.SetFocus, eb) end
end

local function ChatOpen(cmd)
  -- ChatFrame_OpenChat 成功返回不代表手机键盘会弹，所以后面聚焦一律再走一遍
  if type(ChatFrame_OpenChat) == "function" then
    local ok = pcall(ChatFrame_OpenChat, cmd)
    if ok then
      FocusEdit(FindEdit())
      -- 刚显示那一帧客户端还没把输入框摆上屏，焦点可能丢；稍后补一次
      if U.TickEvery and U.TickStop then
        U.TickEvery("chatbar_focus", 0.15, function()
          U.TickStop("chatbar_focus")
          FocusEdit(FindEdit())
        end)
      end
      return
    end
  end
  local eb = FindEdit()
  if not eb then return end
  if eb.SetText then pcall(eb.SetText, eb, cmd) end
  FocusEdit(eb)
end

local function ChatRoll()
  if type(RandomRoll) == "function" then
    local ok = pcall(RandomRoll, 1, 100)
    if ok then return end
  end
  ChatOpen("/random 100 ")
end

local function ShowTip(b, txt)
  if type(GameTooltip) ~= "table" or type(GameTooltip.SetOwner) ~= "function" then return end
  pcall(GameTooltip.SetOwner, GameTooltip, b, "ANCHOR_TOP")
  if type(GameTooltip.SetText) == "function" then pcall(GameTooltip.SetText, GameTooltip, txt) end
  if type(GameTooltip.Show) == "function" then pcall(GameTooltip.Show, GameTooltip) end
end

local function HideTip()
  if type(GameTooltip) == "table" and type(GameTooltip.Hide) == "function" then
    pcall(GameTooltip.Hide, GameTooltip)
  end
end

-- 位置
local function Width()
  if bar and bar.GetWidth then return tonumber(bar:GetWidth()) or 0 end
  local _, _, st = ChatDims()
  return (#U.ChatButtons) * st
end

local function ClampPos(cx, cy)
  local uw, uh = U.ScreenSize()
  if uw <= 0 or uh <= 0 then return cx, cy end
  local mx = math.max(0, (uw - Width()) / 2)
  local my = math.max(0, (uh - BTN_H) / 2)
  if cx > mx then cx = mx elseif cx < -mx then cx = -mx end
  if cy > my then cy = my elseif cy < -my then cy = -my end
  return cx, cy
end

local function GetPos()
  local p = U.DB.chatPos
  if type(p) == "table" and tonumber(p.cx) and tonumber(p.cy) then
    return tonumber(p.cx), tonumber(p.cy)
  end
  return nil
end

local function SetPos(cx, cy, save)
  cx, cy = ClampPos(cx or 0, cy or 0)
  U.DB.chatPos = { cx = cx, cy = cy }
  if bar then
    bar:ClearAllPoints()
    bar:SetPoint("CENTER", UIParent, "CENTER", cx, cy)
  end
  if save and U.Save then U.Save() end
end

local function ApplyPos()
  if not bar or not U.ScreenReady() then return end
  local cx, cy = GetPos()
  if not cx then
    -- 默认：左下角、聊天框上方一带
    local uw, uh = U.ScreenSize()
    cx = -uw / 2 + 24 + Width() / 2
    cy = -uh / 2 + 210
  end
  SetPos(cx, cy, false)
end

local function Build()
  if bar then return bar end
  BTN_W, BTN_H, STEP = ChatDims()
  bar = CreateFrame("Frame", "UplusChatBar", UIParent)
  bar:SetHeight(BTN_H + 2)
  bar:SetWidth(#U.ChatButtons * STEP)
  if bar.SetFrameStrata then bar:SetFrameStrata("MEDIUM") end

  -- 和标记栏统一：圆角外框
  if U.RoundBarBg then
    U.RoundBarBg(bar, math.min(20, math.floor((BTN_H + 2) / 3)))
  else
    local e = 1
    local function edge(pt1, pt2, w, h, pt3, pt4)
      local t = bar:CreateTexture(nil, "OVERLAY")
      t:SetTexture(GOLD[1], GOLD[2], GOLD[3], GOLD[4])
      if pt2 then t:SetPoint(pt1); t:SetPoint(pt2); t:SetHeight(h) else
        t:SetPoint(pt1); t:SetPoint(pt3); t:SetWidth(w)
      end
      return t
    end
    edge("TOPLEFT", "TOPRIGHT", nil, e)
    edge("BOTTOMLEFT", "BOTTOMRIGHT", nil, e)
    edge("TOPLEFT", nil, e, nil, "BOTTOMLEFT")
    edge("TOPRIGHT", nil, e, nil, "BOTTOMRIGHT")
  end
  U.Shadow(bar, 1)

  local i
  for i = 1, #U.ChatButtons do
    local d = U.ChatButtons[i]
    local b = CreateFrame("Button", "UplusChatBarBtn" .. i, bar)
    b:SetWidth(BTN_W)
    b:SetHeight(BTN_H)
    b:SetPoint("LEFT", bar, "LEFT", (i - 1) * STEP, 0)
    b:SetBackdrop({
      bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
      edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
      tile = true, tileSize = 16, edgeSize = 8,
      insets = { left = 2, right = 2, top = 2, bottom = 2 },
    })
    b:SetBackdropColor(0.16, 0.15, 0.14, 0.9)
    b:SetBackdropBorderColor(0.42, 0.39, 0.34, 1)
    if b.SetBackdrop then pcall(b.SetBackdrop, b, nil) end
    if U.RoundButtonChrome then U.RoundButtonChrome(b, 2) end
    local t = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    t:SetPoint("CENTER", b, "CENTER", 0, 0)
    t:SetText(L(d[1]))
    ScaleFont(t, ChatScale())
    b.lbl = t
    local tip = L(d[4] or d[1])
    b:SetScript("OnClick", function()
      if U.move then return end
      if d[3] == "roll" then ChatRoll() else ChatOpen(d[2] or "/s ") end
      HideTip()
    end)
    b:SetScript("OnEnter", function()
      b:SetBackdropColor(0.26, 0.24, 0.20, 0.98)
      ShowTip(b, tip)
    end)
    b:SetScript("OnLeave", function()
      b:SetBackdropColor(0.16, 0.15, 0.14, 0.9)
      HideTip()
    end)
    b:SetScript("OnMouseDown", function() ShowTip(b, tip) end)
    b:SetScript("OnMouseUp", function() HideTip() end)
    items[i] = b
  end

  -- 不再有把手：整条盖一层透明拖动层
  handle = CreateFrame("Button", "UplusChatHandle", bar)
  pcall(handle.SetAllPoints, handle, bar)
  if handle.SetFrameStrata then pcall(handle.SetFrameStrata, handle, "HIGH") end
  if handle.SetFrameLevel then
    local lv = tonumber(bar:GetFrameLevel()) or 1
    pcall(handle.SetFrameLevel, handle, lv + 40)
  end
  U.MakeCenterDrag(bar, handle, GetPos, SetPos)
  handle:Hide()
  return bar
end

-- 改缩放后重排：条的尺寸、按钮尺寸/位置、字号一起变
function U.ChatBarRescale()
  if not bar then return end
  BTN_W, BTN_H, STEP = ChatDims()
  local sc = ChatScale()
  bar:SetHeight(BTN_H + 2)
  bar:SetWidth(#U.ChatButtons * STEP)
  if bar.roundBg and bar.roundBg.layout then
    bar.roundBg.layout(math.min(20, math.floor((BTN_H + 2) / 3)))
  end
  local i
  for i = 1, #U.ChatButtons do
    local b = items[i]
    if b then
      b:SetWidth(BTN_W)
      b:SetHeight(BTN_H)
      b:ClearAllPoints()
      b:SetPoint("LEFT", bar, "LEFT", (i - 1) * STEP, 0)
      ScaleFont(b.lbl, sc)
    end
  end
  ApplyPos()
end

function U.ApplyChatBar()
  if U.DB.chatBar == false then
    if bar then bar:Hide() end
    return
  end
  Build()
  bar:Show()
  ApplyPos()
  if handle then
    if U.move then handle:Show() else handle:Hide() end
  end
end

function U.ChatBarToggle()
  U.DB.chatBar = (U.DB.chatBar == false) and true or false
  if U.Save then U.Save() end
  ApplyPos()
  U.ApplyChatBar()
  Say(U.DB.chatBar and U.L("聊天栏：开") or U.L("聊天栏：关"))
end

function U.ChatBarMoveChanged()
  if handle then
    if U.move and U.DB.chatBar ~= false then handle:Show() else handle:Hide() end
  end
end

U.On("PLAYER_ENTERING_WORLD", function()
  U.Defer("chatbar", function() pcall(U.ApplyChatBar) end)
end)

-- 屏幕尺寸刚就绪时补摆一次
local placed = false
U.TickEvery("chatbar_place", 0.2, function()
  if placed or not U.ScreenReady() then return end
  placed = true
  if U.TickStop then U.TickStop("chatbar_place") end
  if U.DB.chatBar ~= false then pcall(U.ApplyChatBar) end
end)
