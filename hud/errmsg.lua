-- 屏幕错误提示（UIErrorsFrame）开关：「距离太远」这类红字
--   /up errhide [on|off]   隐藏，不显示
--   /up errchat [on|off]   改到聊天框，只留最新一条单行提示
--   /up err                查看当前状态
-- 屏幕显示模式也会先清掉旧红字，只留最新一条。
-- 默认正常显示。设置存在 U.DB.errMode（hide/chat，nil 表示正常）。
Uplus = Uplus or {}
local U = Uplus

local LINE_SECONDS = 5

local function BigFont(fs, size)
  if not fs then return end
  local ok, path, _, flags = pcall(fs.GetFont, fs)
  if ok and type(path) == "string" and path ~= "" then
    pcall(fs.SetFont, fs, path, size, flags or "")
  end
end

local function Frame()
  return rawget(_G, "UIErrorsFrame")
end

local function Now()
  if type(U.Now) == "function" then
    local ok, v = pcall(U.Now)
    if ok and tonumber(v) then return tonumber(v) end
  end
  if type(GetTime) == "function" then
    local ok, v = pcall(GetTime)
    if ok and tonumber(v) then return tonumber(v) end
  end
  return 0
end

function U.ErrorMode()
  local m = U.DB and U.DB.errMode
  if m ~= "hide" and m ~= "chat" then return "show" end
  return m
end

-- 放在聊天消息区下方：和黄色聊天气泡同一水平线，从气泡右侧开始。
local function PlaceLine(f, parent)
  if not f or not parent then return end
  local menu = rawget(_G, "ChatFrameMenuButton")
  f:ClearAllPoints()
  if menu then
    local pw = tonumber(parent.GetWidth and parent:GetWidth()) or 0
    if pw <= 0 then pw = 300 end
    local mh = tonumber(menu.GetHeight and menu:GetHeight()) or 0
    if mh <= 0 then mh = 42 end
    local fh = tonumber(f.GetHeight and f:GetHeight()) or 30
    pcall(f.SetPoint, f, "TOPLEFT", parent, "BOTTOMLEFT", 0, -(mh - fh) / 2)
    pcall(f.SetWidth, f, pw)
    if f.lbl then
      local bw = tonumber(menu.GetWidth and menu:GetWidth()) or 0
      if bw <= 0 then bw = 42 end
      -- 文字在灰色提示条内居中（提示条从气泡右边开始，到聊天框右边结束）
      pcall(f.lbl.ClearAllPoints, f.lbl)
      pcall(f.lbl.SetPoint, f.lbl, "CENTER", f, "CENTER", bw / 2, 0)
      pcall(f.lbl.SetWidth, f.lbl, math.max(60, pw - bw - 8))
    end
  else
    pcall(f.SetPoint, f, "TOPLEFT", parent, "BOTTOMLEFT", 4, -2)
    pcall(f.SetPoint, f, "TOPRIGHT", parent, "BOTTOMRIGHT", -4, -2)
  end
end

-- 聊天框里的单行最新错误（不是聊天记录，不会越刷越多）
local function ChatLine()
  if U.errLine then return U.errLine end
  local parent = rawget(_G, "ChatFrame1") or rawget(_G, "DEFAULT_CHAT_FRAME")
  if not parent then return nil end
  local ok, f = pcall(CreateFrame, "Frame", "UplusErrLine", parent)
  if not ok or not f then return nil end
  U.errLine = f
  if f.EnableMouse then pcall(f.EnableMouse, f, false) end
  if f.SetFrameLevel and parent.GetFrameLevel then
    local okL, lv = pcall(parent.GetFrameLevel, parent)
    if okL and tonumber(lv) then pcall(f.SetFrameLevel, f, tonumber(lv) + 20) end
  end
  pcall(f.SetHeight, f, 30)
  PlaceLine(f, parent)
  local bg = f:CreateTexture(nil, "BACKGROUND")
  if bg then
    local menu = rawget(_G, "ChatFrameMenuButton")
    if menu then
      local bw = tonumber(menu.GetWidth and menu:GetWidth()) or 0
      if bw <= 0 then bw = 42 end
      pcall(bg.SetPoint, bg, "TOPLEFT", f, "TOPLEFT", bw + 4, 0)
      pcall(bg.SetPoint, bg, "BOTTOMRIGHT", f, "BOTTOMRIGHT", -4, 0)
    else
      pcall(bg.SetAllPoints, bg, f)
    end
    pcall(bg.SetTexture, bg, 0.14, 0.14, 0.15, 0.55)
  end
  local lbl = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  if lbl then
    local pw = tonumber(parent.GetWidth and parent:GetWidth()) or 0
    if pw <= 0 then pw = 300 end
    local menu = rawget(_G, "ChatFrameMenuButton")
    local bw = tonumber(menu and menu.GetWidth and menu:GetWidth()) or 0
    if bw <= 0 then bw = 42 end
    pcall(lbl.SetPoint, lbl, "CENTER", f, "CENTER", menu and (bw / 2) or 0, 0)
    pcall(lbl.SetWidth, lbl, math.max(60, pw - (menu and (bw + 8) or 8)))
    pcall(lbl.SetJustifyH, lbl, "CENTER")
    pcall(lbl.SetTextColor, lbl, 1, 0.25, 0.25, 1)
    BigFont(lbl, 22)
  end
  f.lbl = lbl
  pcall(f.Hide, f)
  return f
end

local function HideLine()
  U.__errLineUntil = nil
  if U.errLine and U.errLine.Hide then pcall(U.errLine.Hide, U.errLine) end
end

local function ShowLine(msg)
  if type(msg) ~= "string" or msg == "" then return end
  local f = ChatLine()
  if not f then
    -- 找不到聊天框就退回一条普通聊天消息
    local cf = rawget(_G, "DEFAULT_CHAT_FRAME")
    if cf and cf.AddMessage then
      pcall(cf.AddMessage, cf, "|cffff5555" .. msg .. "|r")
    end
    return
  end
  if f.lbl then pcall(f.lbl.SetText, f.lbl, msg) end
  local parent = rawget(_G, "ChatFrame1") or rawget(_G, "DEFAULT_CHAT_FRAME")
  if parent then PlaceLine(f, parent) end
  if f.Show then pcall(f.Show, f) end
  U.__errLineUntil = Now() + LINE_SECONDS
end

-- 把模式写到 UIErrorsFrame 上。返回 true 表示成功找到帧并处理。
function U.ApplyErrorMode()
  local f = Frame()
  if not f or type(f.AddMessage) ~= "function" then return false end
  if not f.__uupErrOrigAdd then
    f.__uupErrOrigAdd = f.AddMessage
    if type(f.Show) ~= "function" then f.__uupErrOrigShow = nil
    else f.__uupErrOrigShow = f.Show end
  end
  local mode = U.ErrorMode()
  if f.__uupErrMode == mode then return true end

  if mode == "show" then
    -- 只留最新一条：每次显示前清掉旧红字
    f.AddMessage = function(self, msg, ...)
      if type(self.Clear) == "function" then pcall(self.Clear, self) end
      return f.__uupErrOrigAdd(self, msg, ...)
    end
    if f.__uupErrOrigShow then f.Show = f.__uupErrOrigShow end
    if f.__uupErrHidByUs and f.Show then pcall(f.Show, f) end
    f.__uupErrHidByUs = nil
  else
    if not f.__uupErrHidByUs and type(f.IsShown) == "function" then
      local ok, shown = pcall(f.IsShown, f)
      if ok and shown then f.__uupErrHidByUs = true end
    end
    if mode == "chat" then
      f.AddMessage = function(self, msg) ShowLine(msg) end
    else
      f.AddMessage = function() end
    end
    -- 客户端可能在事件里自己 Show；连 Show 一起挡掉，离开模式时再还原
    f.Show = function() end
    if f.Hide then pcall(f.Hide, f) end
  end
  f.__uupErrMode = mode
  if mode ~= "chat" then HideLine() end
  return true
end

function U.ErrorModeSet(mode)
  if mode ~= "hide" and mode ~= "chat" then mode = "show" end
  if mode == "show" then U.DB.errMode = nil else U.DB.errMode = mode end
  if U.Save then pcall(U.Save) end
  U.ApplyErrorMode()
  return mode
end

function U.ErrorModeStatus()
  local mode = U.ErrorMode()
  local text = U.L("屏幕错误提示：")
  if mode == "hide" then text = text .. U.L("隐藏")
  elseif mode == "chat" then text = text .. U.L("转到聊天框（只留最新一条）")
  else text = text .. U.L("屏幕显示（只留最新一条）") end
  if not Frame() then text = text .. U.L("（找不到 UIErrorsFrame，当前客户端可能不提供）") end
  U.Say(text)
end

-- 帧可能晚建/被重建，低频补一次；模式没变时 Apply 直接返回
U.TickEvery("errmsg", 2, function()
  pcall(U.ApplyErrorMode)
end)

-- 聊天框单行提示到时间后收起
U.TickEvery("errline", 0.25, function()
  if U.__errLineUntil and Now() >= U.__errLineUntil then
    HideLine()
  end
end)

U.On("PLAYER_ENTERING_WORLD", function() pcall(U.ApplyErrorMode) end)

pcall(U.ApplyErrorMode)
