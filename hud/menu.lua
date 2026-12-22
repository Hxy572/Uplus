-- Uplus：小地图下沿的自绘时间（≡ 菜单按钮已删；UnrealUI 自带的时间被永久隐藏）
Uplus = Uplus or {}
local U = Uplus

-- ===== 小地图下方横线上的「时间」：长按显示服务器时间，弹窗在小地图内 =====
local clockBtn, clockWin, clockAt, clockHideAt

-- 时间格式跟着 UnrealUI 的设置走（/uui → 界面 → 时间格式 24 / 12 小时制），
-- 它存在 UnrealUIMobile.minimap.Use24() 里；没有就退回客户端自己的 TwentyFourHourTime
local function Use24()
  local m = rawget(_G, "UnrealUIMobile")
  local mm = m and m.minimap
  if mm and type(mm.Use24) == "function" then
    local ok, v = pcall(mm.Use24)
    if ok and v ~= nil then return v and true or false end
  end
  local f = rawget(_G, "TwentyFourHourTime")
  -- 1 = 24 小时制（原来写反了：1 被当成 12 小时制）
  if f == nil then return true end
  return (f ~= 0 and f ~= "0" and f ~= "" and f ~= false) and true or false
end

-- 按当前格式拼 HH:MM（12 小时制用客户端的 TIME_TWELVEHOURAM/PM 文本）
local function Stamp(h, mi)
  h, mi = tonumber(h), tonumber(mi)
  if not h or not mi then return nil end
  if Use24() then
    return string.format("%02d:%02d", h, mi)
  end
  local pm = h >= 12
  local hour = h % 12
  if hour == 0 then hour = 12 end
  local key = pm and "TIME_TWELVEHOURPM" or "TIME_TWELVEHOURAM"
  local pattern = rawget(_G, key)
  if type(pattern) == "string" then
    local ok, out = pcall(string.format, pattern, hour, mi)
    if ok and type(out) == "string" then return out end
  end
  return string.format("%d:%02d %s", hour, mi, pm and "PM" or "AM")
end

-- 横线上默认显示「本地时间」；长按弹窗显示「服务器时间」
local function LocalHM()
  local okH, h = pcall(date, "%H")
  local okM, mi = pcall(date, "%M")
  if not okH or not okM then return nil end
  return Stamp(h, mi)
end

local function ServerHM()
  local ok, h, m = pcall(GetGameTime)
  if ok then return Stamp(h, m) end
  return nil
end

-- 横线上那行：本地时间
local function ClockHM()
  return LocalHM() or ServerHM() or "--:--"
end


-- 弹窗：服务器时间（拿不到就退回本地并标明）
local function ServerText()
  local hm = ServerHM()
  if hm then return U.L("服务器时间 ") .. hm end
  local lh = LocalHM()
  if lh then return U.L("本地时间 ") .. lh .. U.L("（服务器时间不可用）") end
  return U.L("时间 --:--")
end

local function BuildClockWin()
  if clockWin then return clockWin end
  clockWin = CreateFrame("Frame", "UplusClockWin", UIParent)
  clockWin:SetWidth(150)
  clockWin:SetHeight(60)
  clockWin:SetPoint("CENTER", Minimap, "CENTER", 0, 0)   -- 弹在小地图里面
  clockWin:SetFrameStrata("DIALOG")
  clockWin:SetBackdrop({
    bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = true, tileSize = 16, edgeSize = 10,
    insets = { left = 2, right = 2, top = 2, bottom = 2 },
  })
  clockWin:SetBackdropColor(0.05, 0.05, 0.06, 0.92)
  clockWin:SetBackdropBorderColor(0.85, 0.70, 0.35, 1)
  local fs = clockWin:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  fs:SetPoint("CENTER", clockWin, "CENTER", 0, 10)
  clockWin.lbl = fs
  -- 小地图上不再显示延迟：这行连同自绘数字一起去掉了
  clockWin:Hide()
  return clockWin
end

local function ShowClock()
  local w = BuildClockWin()
  if not w then return end
  w.lbl:SetText(ServerText())
  w:Show()
  clockHideAt = nil
end

local function HideClock()
  if clockWin then clockWin:Hide() end
end

-- 小地图上的延迟数字已删除（用客户端/UnrealUI 自带的延迟显示）。
-- 这里只保留一个读取函数给诊断用。
local function PingMs()
  local gns = rawget(_G, "GetNetStats")
  if type(gns) == "function" then
    local ok, a, b, home, world = pcall(gns)
    if ok and (type(home) == "number" or type(world) == "number") then
      local ms = (tonumber(home) or 0) + (tonumber(world) or 0)
      if ms > 0 then return ms end
    end
  end
  return nil
end
U.PingMs = PingMs

-- ===== 让 UnrealUI 知道「HUD 是显示的」=====
-- UnrealUI 的 HUD 延迟图标（mobile/hudlatency.lua）在非编辑模式下用
-- hudExtra.HudVisible() 判断 HUD 是否显示，而它只认 ActionButton1 / BonusActionButton1
-- 的 IsVisible。Uplus 是自绘动作条，原生按钮被藏了，于是 UUI 认为 HUD 不存在，
-- 直接把延迟图标收起来 —— 这就是「装了 Uplus 就看不见延迟图标」的真正原因。
-- 这里包一层：原生按钮不可见但 Uplus 自己的动作条在显示时，照样算 HUD 可见。
local function HookHudVisible()
  local m = rawget(_G, "UnrealUIMobile")
  local extra = m and m.hudExtra
  if type(extra) ~= "table" or type(extra.HudVisible) ~= "function" then return false end
  if extra.__uupOrigHudVisible then return true end
  local orig = extra.HudVisible
  extra.__uupOrigHudVisible = orig
  extra.HudVisible = function()
    local ok, v = pcall(orig)
    if ok and v then return true end
    -- 原生按钮被我们藏起来了：看我们自己的动作条在不在
    local b = rawget(_G, "UplusBar1")
    if b and type(b.IsShown) == "function" then
      local oks, shown = pcall(U.Method(b, "IsShown"), b)
      if oks and shown then return true end
    end
    return false
  end
  return true
end

U.On("PLAYER_ENTERING_WORLD", function() pcall(HookHudVisible) end)

U.TickEvery("menu_hud", 2, function()
  -- UnrealUI 可能比我们晚建好 hudExtra，所以补钩几次（钩上后立即返回）
  pcall(HookHudVisible)
end)

-- 原生延迟图标（MainMenuBarPerformanceBarFrame）归 UnrealUI 自己管：
-- 它在 /uui 里有显隐开关，开着的时候 UnrealUI 会显示它。
-- Uplus 一律不碰（不认父、不 Hide、不刷贴图、不改状态条），只留一个只读诊断。
function U.NativeLatencyDiag()
  local f = rawget(_G, "MainMenuBarPerformanceBarFrame")
  if f then
    local parts = {}
    local okp, parent = pcall(U.Method(f, "GetParent"), f)
    local pname = "?"
    if okp and type(parent) == "table" and type(parent.GetName) == "function" then
      local okn, n = pcall(U.Method(parent, "GetName"), parent)
      pname = (okn and n and n ~= "") and tostring(n) or U.L("(无名父框)")
    end
    parts[#parts + 1] = U.L("父框=") .. pname
    if type(parent) == "table" and type(parent.IsShown) == "function" then
      local ok, v = pcall(U.Method(parent, "IsShown"), parent)
      parts[#parts + 1] = U.L("父框显示=") .. (ok and tostring(v) or "?")
    end
    local ok1, shown = pcall(U.Method(f, "IsShown"), f)
    local ok2, alpha = pcall(U.Method(f, "GetAlpha"), f)
    parts[#parts + 1] = string.format(U.L("自身 显示=%s alpha=%s"),
      tostring(ok1 and shown), tostring(ok2 and alpha))
    local fill = rawget(_G, "MainMenuBarPerformanceBar")
    if fill then
      local okf, fshown = pcall(U.Method(fill, "IsShown"), fill)
      parts[#parts + 1] = U.L("贴图 显示=") .. tostring(okf and fshown)
    end
    U.Say(table.concat(parts, "  "))
  else
    U.Say(U.L("客户端延迟条：MainMenuBarPerformanceBarFrame 不存在"))
  end

  -- UnrealUI 的 HUD 延迟图标（金条 + 毫秒数字），这才是玩家看到的那个
  local m = rawget(_G, "UnrealUIMobile")
  local hl = m and m.hudLatency
  local parts2 = {}
  parts2[#parts2 + 1] = "hudLatency=" .. (hl and U.L("有") or U.L("无"))
  if hl then
    if type(hl.Enabled) == "function" then
      local ok, v = pcall(hl.Enabled)
      parts2[#parts2 + 1] = U.L("开关=") .. (ok and tostring(v) or "?")
    end
    local anchor = rawget(_G, "UnrealUIMobileLatencyAnchor")
    local icon = rawget(_G, "UnrealUIMobileLatency")
    if anchor then
      local ok1, shown = pcall(U.Method(anchor, "IsShown"), anchor)
      local ok2, alpha = pcall(U.Method(anchor, "GetAlpha"), anchor)
      local ok3, strata = pcall(U.Method(anchor, "GetFrameStrata"), anchor)
      parts2[#parts2 + 1] = string.format(U.L("锚点 显示=%s alpha=%s 层级=%s"),
        tostring(ok1 and shown), tostring(ok2 and alpha), tostring(ok3 and strata))
      if type(anchor.GetPoint) == "function" then
        local ok4, pt, rel, relTo, x, y = pcall(U.Method(anchor, "GetPoint"), anchor, 1)
        if ok4 and pt then
          parts2[#parts2 + 1] = string.format(U.L("位置=%s (%s,%s)"), tostring(pt), tostring(x), tostring(y))
        end
      end
      if type(anchor.GetWidth) == "function" then
        local ok5, w = pcall(U.Method(anchor, "GetWidth"), anchor)
        local ok6, h = pcall(U.Method(anchor, "GetHeight"), anchor)
        parts2[#parts2 + 1] = string.format(U.L("大小=%sx%s"), tostring(ok5 and w), tostring(ok6 and h))
      end
    else
      parts2[#parts2 + 1] = U.L("锚点=无")
    end
    if icon then
      local ok1, shown = pcall(U.Method(icon, "IsShown"), icon)
      parts2[#parts2 + 1] = U.L("图标显示=") .. tostring(ok1 and shown)
    else
      parts2[#parts2 + 1] = U.L("图标=无")
    end
    if hl.icon then
      local oka, a = pcall(U.Method(hl.icon, "GetAlpha"), hl.icon)
      parts2[#parts2 + 1] = U.L("贴图alpha=") .. tostring(oka and a)
    end
    if hl.text then
      local okt, t = pcall(U.Method(hl.text, "GetText"), hl.text)
      local oka, a = pcall(U.Method(hl.text, "GetAlpha"), hl.text)
      parts2[#parts2 + 1] = string.format(U.L("文字=%s alpha=%s"), tostring(okt and t), tostring(oka and a))
    end
  end
  U.Say(table.concat(parts2, "  "))
end

local function BuildClockBtn()
  if clockBtn then return clockBtn end
  if not Minimap then return nil end
  clockBtn = CreateFrame("Button", "UplusClockBtn", UIParent)
  clockBtn:SetWidth(84)
  clockBtn:SetHeight(22)
  -- 就在小地图下沿那条横线上（≡ 的左上方），直接显示时间
  -- 正对菜单图标上方，中心压在地图下沿那条横边上
  clockBtn:SetPoint("CENTER", Minimap, "BOTTOM", 0, 0)
  clockBtn:SetFrameStrata("MEDIUM")
  local fs = clockBtn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  fs:SetPoint("CENTER", clockBtn, "CENTER", 0, 0)
  -- 字大一圈（原来的 Small 太小）
  pcall(function()
    local fn, sz = fs:GetFont()
    if fn then fs:SetFont(fn, (tonumber(sz) or 10) + 4, "OUTLINE") end
  end)
  fs:SetText("|cffd8c081" .. (ClockHM()) .. "|r")
  clockBtn.lbl = fs
  clockBtn:SetScript("OnMouseDown", function()
    clockAt = GetTime()
  end)
  clockBtn:SetScript("OnMouseUp", function()
    clockAt = nil
    if clockBtn and clockBtn.lbl then
    pcall(function() clockBtn.lbl:SetText("|cffd8c081" .. (ClockHM()) .. "|r") end)
  end
  if clockWin and clockWin:IsShown() then clockHideAt = GetTime() + 1.5 end
  end)
  return clockBtn
end

function U.RefreshClockBtn()
  local b = BuildClockBtn()
  if not b then return end
  -- /uup uuioff：时钟交还给 UUI，自己的时钟收起
  if U.DB and U.DB.uuiOff then b:Hide() return end
  -- 位置固定在横线上，这里只刷文字
  if b.lbl then b.lbl:SetText("|cffd8c081" .. (ClockHM()) .. "|r") end
  if Minimap and Minimap.IsShown then
    local ok, v = pcall(U.Method(Minimap, "IsShown"), Minimap)
    if ok and not v then b:Hide() return end
  end
  b:Show()
end

-- ===== 永久隐藏 UnrealUI 自带的小地图时间，改用 Uplus 自己的 =====
-- UnrealUI 0.15.1 的 mobile/minimap.lua 把时间画成 Minimap 上的一个无名 FontString，
-- 存在 UnrealUIMobile.minimap.time 里，由 mm.UpdateTime 更新。这里把它的 Show 挡回去，
-- 并每次刷新把文字清空，避免和我们自己的时间叠在一起。
function U.HideUuiClock()
  if U.DB and U.DB.uuiOff then return false end
  local m = rawget(_G, "UnrealUIMobile")
  local mm = m and m.minimap
  if not mm then return false end
  local fs = mm.time
  if not fs then return false end
  if not fs.__uupHide then
    fs.__uupHide = fs.Hide
    local realHide = fs.__uupHide
    fs.Hide = function(self) if self.__uupAllow then return realHide(self) end end
    fs.Show = function() end
  end
  local text = nil
  if type(fs.GetText) == "function" then
    local okT, v = pcall(fs.GetText, fs)
    if okT then text = v end
  end
  if text ~= "" and fs.SetText then pcall(fs.SetText, fs, "") end
  local shown = false
  if type(fs.IsShown) == "function" then
    local okS, v = pcall(fs.IsShown, fs)
    shown = okS and v and true or false
  end
  if shown and fs.__uupHide then pcall(fs.__uupHide, fs) end
  return true
end

-- 接管 UnrealUI 的「时间格式」设置：它一改就立刻刷我们自己的时间
function U.HookUuiClockSetting()
  if U.DB and U.DB.uuiOff then return false end
  local m = rawget(_G, "UnrealUIMobile")
  local mm = m and m.minimap
  if not mm or type(mm.SetUse24) ~= "function" or mm.__uupSetUse24 then return false end
  local orig = mm.SetUse24
  mm.__uupSetUse24 = orig
  mm.SetUse24 = function(value)
    local r = orig(value)
    pcall(U.RefreshClockBtn)
    return r
  end
  return true
end

local tick = CreateFrame("Frame")
tick:SetScript("OnUpdate", function()
  -- 没有长按/待隐藏时直接返回，不每帧查 GetTime
  if not clockAt and not clockHideAt then return end
  -- 长按检测：按住 0.6 秒弹时间
  local gt = rawget(_G, "GetTime")
  local now = 0
  if type(gt) == "function" then local ok, v = pcall(gt) if ok and tonumber(v) then now = tonumber(v) end end
  if clockAt and (now - clockAt) >= 0.6 then
    clockAt = nil
    pcall(ShowClock)
  end
  if clockHideAt and now >= clockHideAt then
    clockHideAt = nil
    pcall(HideClock)
  end
end)

-- 时钟文字一秒刷一次就够，不要每帧拼字符串
U.TickEvery("clock_text", 1, function()
  if clockWin and clockWin:IsShown() then
    pcall(function()
      clockWin.lbl:SetText(ServerText())
    end)
  end
end)

-- 客户端时钟设置每 0.5 秒核对一次
U.TickEvery("clock_hook", 0.5, function()
  pcall(U.HookUuiClockSetting)
  pcall(U.RefreshClockBtn)
  pcall(U.HideUuiClock)
end)
