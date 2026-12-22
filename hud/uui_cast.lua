-- /uup uuioff 总开关：开了就完全不碰 UnrealUI
if Uplus and Uplus.DB and Uplus.DB.uuiOff then return end
-- Uplus/uui_cast.lua：Modern WoW 风格的施法条文字放进条内，并去掉条下黑底
--
-- UnrealUI 的 Modern WoW 施法条把法术名/倒计时放在进度条下方，靠下面那条
-- 黑阴影当背景（modules/modernwow.lua 的 mw.cast.textGap = 6，bed 上挂着
-- castShadow 贴图，向下延伸到条底 19.5 像素）。这里按用户要求改成：
--   * 名字/倒计时/被推后提示都垂直居中放到进度条内；
--   * 隐藏 bed（它只承载条下黑阴影），条下面不再留一条黑色背景。
-- 只改锚点和显隐，不动 UUI 文件；`uuiTimeY` 同步为 0，因为
-- modules/castbar.lua 的 ApplyPushback 会读它重新锚定倒计时。
--
-- 只对 Modern WoW 生效；扁平（Modern）和 Classic 的施法条不动。
-- 开关：/uup uuicast（切换）、/uup uuicast on|off

Uplus = Uplus or {}
local U = Uplus

local BARS = { "UnrealUICastBar", "UnrealUICastBarTarget", "UnrealUICastBarPet" }

local TEXT_INSET = 5    -- 文字离条左右边的距离（同 UUI 的 textInset）
local TEXT_SIZE = 12    -- UUI 默认字号
local DEFAULT_GAP = 6   -- UUI 默认 textGap，关掉本功能时按原样还原
local PUSHBACK_GAP = 4  -- 延迟提示离施法条右边缘的距离（放在条右侧外部）

local function Enabled()
  return (U.DB == nil) or (U.DB.uuiCastGap ~= false)
end

-- 只动 Modern WoW 的施法条；Modern（扁平）和 Classic 的施法条保持 UUI 原样
local function ThemeIsModernWow()
  local t = rawget(_G, "UnrealUI")
  if type(t) ~= "table" or type(t.GetActiveThemeStyle) ~= "function" then return false end
  local ok, v = pcall(t.GetActiveThemeStyle)
  return ok and (v == "modern-wow")
end

-- 字要用 UUI 的 SetFont 才生效（这个客户端直接 FontString:SetFont 会静默失败）
local function SetSize(label, size)
  if not label then return end
  local t = rawget(_G, "UnrealUI")
  if type(t) == "table" and type(t.SetFont) == "function" then
    if pcall(t.SetFont, label, size) then return end
  end
  pcall(label.SetFont, label, size, "OUTLINE")
end

-- 读标签当前实际字号（“原字体”选项下 U.SetFont 不带 exactSize 不改字号，
-- 所以基准字号要从 GetFont 实际读出来）
local function GetFontSize(label)
  if type(label) ~= "table" and type(label) ~= "userdata" then return nil end
  if type(label.GetFont) ~= "function" then return nil end
  local ok, _, size = pcall(label.GetFont, label)
  if ok then return tonumber(size) end
  return nil
end

-- 强制把字号设到这个值：exactSize=true 才会在“原字体”选项下生效
local function SetExactSize(label, size)
  if not label then return end
  local t = rawget(_G, "UnrealUI")
  if type(t) == "table" and type(t.SetFont) == "function" then
    if pcall(t.SetFont, label, size, nil, nil, nil, true) then return true end
  end
  local okF, path, _, flags = pcall(label.GetFont, label)
  if okF and type(path) == "string" then
    pcall(label.SetFont, label, path, size, flags or "OUTLINE")
  end
  return false
end

local function Get(name)
  local f = rawget(_G, name)
  if type(f) ~= "table" then return nil end
  return f
end

local function Size(f, method)
  if type(f[method]) ~= "function" then return nil end
  local ok, v = pcall(f[method], f)
  if ok and tonumber(v) then return tonumber(v) end
  return nil
end

-- 目标施法条法术名太长时缩小字号，保证整行排得下。
-- 只缩名字：倒计时是固定格式，不会超宽；可用宽度和 UUI modern-wow 的
-- 名字宽度一致（uuiNameWidth = 条宽 - 50，给右侧倒计时留位置）。
local MIN_FIT_SIZE = 6

-- 客户端有 GetStringWidth 时按真实宽度量；万一接口缺失/量不出来，
-- 按 UTF-8 字符估算（中文约 1 个字号宽，ASCII 约半个字号）。
local function EstimateWidth(text, size)
  local i, n = 1, 0
  local len = string.len(text)
  while i <= len do
    local b = string.byte(text, i)
    local step = 1
    if b >= 240 then step = 4
    elseif b >= 224 then step = 3
    elseif b >= 192 then step = 2 end
    n = n + ((step >= 3) and 1.0 or 0.55)
    i = i + step
  end
  return n * size
end

local function FitTargetName(widget)
  local label = widget and widget.name
  local bar = widget and widget.bar
  if (type(label) ~= "table" and type(label) ~= "userdata") or type(bar) ~= "table" then return end
  local barW = Size(bar, "GetWidth")
  local budget = tonumber(widget.uuiNameWidth) or (barW and (barW - 50))
  local labelW = Size(label, "GetWidth")
  if labelW and labelW > 0 and (not budget or labelW < budget) then budget = labelW end
  if not budget or budget <= 0 then return end
  budget = budget - 2
  if budget < 1 then return end

  local baseSize = widget.__uupBaseFontSize
  if not baseSize then
    baseSize = GetFontSize(label) or TEXT_SIZE
    widget.__uupBaseFontSize = baseSize
  end
  local text = nil
  if type(label.GetText) == "function" then
    local okT, v = pcall(label.GetText, label)
    if okT then text = v end
  end
  if text == nil then text = widget.__uupFitLastText end
  if text == nil then text = "" end
  text = tostring(text)
  -- 名字和可用宽度都没变就不重复量/写字体；每 0.1 秒巡检也就没有开销
  if widget.__uupFitText == text and widget.__uupFitBudget == budget and widget.__uupFitSize then
    return
  end
  widget.__uupFitText = text
  widget.__uupFitBudget = budget
  if text == "" then
    if widget.__uupFitSize and widget.__uupFitSize ~= baseSize then
      SetExactSize(label, baseSize)
    end
    widget.__uupFitSize = baseSize
    return
  end

  -- 先按基准字号量；若当前还停留在上次缩小后的字号，先恢复再量，
  -- 这样换了个短名字也能涨回基准字号。
  local currentSize = GetFontSize(label) or widget.__uupFitSize or baseSize
  if currentSize ~= baseSize then
    SetExactSize(label, baseSize)
    widget.__uupFitSize = baseSize
  end
  local width = nil
  if type(label.GetStringWidth) == "function" then
    local okW, w = pcall(label.GetStringWidth, label)
    w = okW and tonumber(w) or nil
    if w and w > 0 then width = w end
  end
  local estimate = EstimateWidth(text, baseSize)
  if not width then width = estimate end
  -- 这个客户端 GetStringWidth 可能按缩放后的单位返回；估算值更大时取估算，
  -- 宁可略缩也不让目标施法条名字折成两行。
  if estimate > width then width = estimate end

  local target = baseSize
  if width > budget then
    target = math.floor(baseSize * budget / width)
    if target < MIN_FIT_SIZE then target = MIN_FIT_SIZE end
    if target < 1 then target = 1 end
    -- 比例取整后再量一次，若还差一点就继续缩到真正排下
    SetExactSize(label, target)
    for _ = 1, 8 do
      local w2 = nil
      if type(label.GetStringWidth) == "function" then
        local ok2, v2 = pcall(label.GetStringWidth, label)
        v2 = ok2 and tonumber(v2) or nil
        if v2 and v2 > 0 then w2 = v2 end
      end
      if not w2 then w2 = EstimateWidth(text, target) end
      if w2 <= budget or target <= MIN_FIT_SIZE then break end
      target = target - 1
      if target < MIN_FIT_SIZE then target = MIN_FIT_SIZE end
      SetExactSize(label, target)
    end
  end
  widget.__uupFitSize = target
end

-- 目标施法条的名字每次 SetText 都会换（开新施法），单靠 2 秒巡检会来不及，
-- 所以在名字的 SetText 上包一层，写完立刻按当前宽度重新缩放。
local function InstallFit(widget)
  local label = widget and widget.name
  if type(label) ~= "table" or type(label.SetText) ~= "function" then return end
  if widget.__uupFitInstalled and widget.__uupFitLabel == label then return end
  widget.__uupFitInstalled = true
  widget.__uupFitLabel = label
  widget.__uupBaseFontSize = nil
  widget.__uupFitSize = nil
  widget.__uupFitText = nil
  widget.__uupFitBudget = nil
  local orig = label.SetText
  label.SetText = function(self, text, ...)
    local r = orig(self, text, ...)
    if type(text) == "string" then widget.__uupFitLastText = text end
    if Enabled() and ThemeIsModernWow() then
      pcall(FitTargetName, widget)
    end
    return r
  end
end

-- 把三条施法条的文字摆到条内/条下，并同步隐藏/恢复条下黑影
local function Apply(widget, inside, fitName)
  if type(widget) ~= "table" then return false end
  local bar = widget.bar
  if type(bar) ~= "table" then return false end
  local h = Size(bar, "GetHeight")
  if not h or h <= 0 then return false end

  local drop = inside and 0 or -(h / 2 + DEFAULT_GAP)
  if widget.name then
    pcall(widget.name.ClearAllPoints, widget.name)
    pcall(widget.name.SetPoint, widget.name, "LEFT", bar, "LEFT", TEXT_INSET, drop)
  end
  if widget.time then
    pcall(widget.time.ClearAllPoints, widget.time)
    pcall(widget.time.SetPoint, widget.time, "RIGHT", bar, "RIGHT", -TEXT_INSET, drop)
  end
  if widget.pushback then
    if inside then
      -- 延迟提示放在施法条右侧外部，贴着条右边往右显示
      -- （左对齐后文本才会挨着条；UUI 默认是右对齐留在条内）
      if widget.pushback.SetJustifyH then
        pcall(widget.pushback.SetJustifyH, widget.pushback, "LEFT")
      end
      pcall(widget.pushback.ClearAllPoints, widget.pushback)
      pcall(widget.pushback.SetPoint, widget.pushback, "LEFT", bar, "RIGHT", PUSHBACK_GAP, 0)
    else
      -- 关闭功能：还原成 UUI modern-wow 默认（条下、右对齐）
      if widget.pushback.SetJustifyH then
        pcall(widget.pushback.SetJustifyH, widget.pushback, "RIGHT")
      end
      pcall(widget.pushback.ClearAllPoints, widget.pushback)
      pcall(widget.pushback.SetPoint, widget.pushback, "RIGHT", bar, "RIGHT", -TEXT_INSET, drop)
    end
  end
  -- 字号只在首次/切换状态时写，避免每 2 秒重复调 SetFont
  if widget.__uupTextSize ~= TEXT_SIZE then
    if widget.name then SetSize(widget.name, TEXT_SIZE) end
    if widget.time then SetSize(widget.time, TEXT_SIZE) end
    if widget.pushback then SetSize(widget.pushback, TEXT_SIZE) end
    widget.__uupTextSize = TEXT_SIZE
  end
  if fitName then
    if inside then InstallFit(widget) end
    FitTargetName(widget)
  elseif widget.name and widget.__uupFitSize and
         widget.__uupFitSize ~= (widget.__uupBaseFontSize or TEXT_SIZE) then
    SetExactSize(widget.name, widget.__uupBaseFontSize or TEXT_SIZE)
  end
  if not inside then
    widget.__uupFitSize = nil
    widget.__uupFitText = nil
    widget.__uupFitBudget = nil
    widget.__uupBaseFontSize = nil
  end

  -- modules/castbar.lua 的 ApplyPushback 用这个值重新锚倒计时，必须同步
  widget.uuiTimeY = drop

  -- bed 只承载条下黑色阴影（modernwow.lua 里 castShadow 挂在它上面）
  local state = widget.uuiModernWow
  local bed = (type(state) == "table") and state.bed or nil
  if type(bed) == "table" then
    if inside then
      if bed.Hide then pcall(bed.Hide, bed) end
    else
      if bed.Show then pcall(bed.Show, bed) end
    end
  end

  local changed = (widget.__uupCastInside ~= inside)
  widget.__uupCastInside = inside
  return changed
end

function U.UUICastTextNudge()
  if not Enabled() then return 0 end
  if not ThemeIsModernWow() then return 0 end
  local n = 0
  local i
  for i = 1, table.getn(BARS) do
    local w = Get(BARS[i])
    if w then
      local okA, changed = pcall(Apply, w, true, BARS[i] == "UnrealUICastBarTarget")
      if okA and changed then n = n + 1 end
    end
  end
  return n
end

local function RestoreAll()
  local i
  for i = 1, table.getn(BARS) do
    local w = Get(BARS[i])
    if w then pcall(Apply, w, false, false) end
  end
end

function U.UUICastTextOn()
  return Enabled()
end

function U.UUICastTextSet(on)
  U.DB.uuiCastGap = on and true or false
  if U.Save then pcall(U.Save) end
  if U.DB.uuiCastGap then
    pcall(U.UUICastTextNudge)
  else
    RestoreAll()
  end
  return U.DB.uuiCastGap
end

function U.UUICastTextStatus()
  local parts = {}
  local i
  for i = 1, table.getn(BARS) do
    local w = Get(BARS[i])
    local mode = w and (w.__uupCastInside and U.L("条内") or U.L("条下")) or U.L("未调")
    parts[#parts + 1] = BARS[i] .. "=" .. mode
  end
  U.Say(string.format(U.L("施法条文字：%s（去条下黑底）· %s"),
    (Enabled() and U.L("开") or U.L("关")), table.concat(parts, " ")))
end

-- 施法条可能在登录后重建，隔 2 秒核对一次（只碰三条帧）
U.TickEvery("uui_cast", 2, function()
  if not Enabled() then return end
  pcall(U.UUICastTextNudge)
end)

-- 目标施法条经常只持续 1 秒多，2 秒巡检抓不到；单独用快一点的节拍
-- 盯它的名字，文字/宽度没变时 FitTargetName 会直接返回，开销很小。
U.TickEvery("uui_cast_targetfit", 0.1, function()
  if not Enabled() then return end
  if not ThemeIsModernWow() then return end
  local w = Get("UnrealUICastBarTarget")
  if w then pcall(FitTargetName, w) end
end)

U.On("PLAYER_ENTERING_WORLD", function() pcall(U.UUICastTextNudge) end)

-- ---------------------------------------------------------------------------
-- 诊断：/uup castdiag [秒]
-- UUI 的宠物/目标施法条是它自己按战斗文字重建的，属性被反复重写时看起来就是「闪」。
-- 这里每 0.05 秒给三条施法条拍一次快照，只打印真正在变的属性，用来分辨：
--   * shown 在变  -> 显示/隐藏来回切（谁在盖它 / 谁在反复 Show、Hide）
--   * alpha 在变  -> 主题的完成闪光或淡出在重复播放
--   * value 在变  -> 进度值被反复重置（占位符每 tick 重写）
--   * point/level/strata 在变 -> 被重新锚定或抬降层级（会和别的框抢位置）
-- 全 0 说明 UUI 的框属性根本没动，闪的是贴图/动画或别的框。
local DIAG_BARS = { "UnrealUICastBarPet", "UnrealUICastBarTarget", "UnrealUICastBar" }
local DIAG_KEYS = { "shown", "alpha", "strata", "level", "width", "height",
                    "point", "value", "maxv", "name", "time", "icon", "finish" }

local function Call1(owner, method, ...)
  if type(owner) ~= "table" or type(owner[method]) ~= "function" then return nil end
  local ok, v = pcall(owner[method], owner, ...)
  return ok and v or nil
end

local function LabelText(label)
  if type(label) ~= "table" then return "-" end
  local v = Call1(label, "GetText")
  if v == nil then return "-" end
  return tostring(v)
end

local function TexPath(tex)
  if type(tex) ~= "table" then return "-" end
  local v = Call1(tex, "GetTexture")
  if v == nil then return "-" end
  return tostring(v)
end

local function PointKey(frame)
  if type(frame) ~= "table" or type(frame.GetPoint) ~= "function" then return "-" end
  local ok, a, rel, c, x, y = pcall(U.Method(frame, "GetPoint"), frame, 1)
  if not ok then return "-" end
  local relName = "?"
  if type(rel) == "table" then relName = tostring(Call1(rel, "GetName") or "?") end
  return table.concat({ tostring(a), relName, tostring(c), tostring(x), tostring(y) }, "/")
end

local function CastSnap(w)
  if type(w) ~= "table" then return nil end
  local bar = w.bar
  local snap = {
    shown = (Call1(w, "IsShown") and 1) or 0,
    alpha = tostring(Call1(w, "GetAlpha")),
    strata = tostring(Call1(w, "GetFrameStrata")),
    level = tostring(Call1(w, "GetFrameLevel")),
    width = tostring(Call1(w, "GetWidth")),
    height = tostring(Call1(w, "GetHeight")),
    point = PointKey(w),
    name = LabelText(w.name),
    time = LabelText(w.time),
    icon = TexPath(w.icon),
    finish = tostring(w.uuiFinishUntil),
  }
  if type(bar) == "table" then
    snap.value = tostring(Call1(bar, "GetValue"))
    snap.maxv = tostring(Call1(bar, "GetMaxValue"))
  else
    snap.value = "-"
    snap.maxv = "-"
  end
  return snap
end


-- 谁在调用 Show/Hide：抓一层调用栈（这台客户端的报错弹窗说明 traceback 可用）
local function StackKey(tag)
  local text
  local d = rawget(_G, "debugstack")
  if type(d) == "function" then
    local ok, v = pcall(d, 3, 6, 8)
    if ok and type(v) == "string" then text = v end
  end
  if not text then
    local db = rawget(_G, "debug")
    if type(db) == "table" and type(db.traceback) == "function" then
      local ok2, v2 = pcall(db.traceback, "", 2)
      if ok2 and type(v2) == "string" then text = v2 end
    end
  end
  if not text then return tag end
  local keep, i = {}, 0
  local line = nil
  for line in string.gmatch(text, "[^\n]+") do
    if not string.find(line, "stack traceback") and
       not string.find(line, "uui_cast.lua") and
       not string.find(line, "Uplus/core/") then
      if i < 3 then
        keep[i + 1] = string.gsub(string.gsub(line, "^%s+", ""), "%s+$", "")
        i = i + 1
      end
    end
  end
  if i == 0 then return tag end
  return tag .. ": " .. table.concat(keep, " | ")
end

local function HookCalls(list, rec, restore)
  local i = 1
  while i <= table.getn(list) do
    local f = list[i].f
    local key = list[i].name
    if type(f) == "table" and not f.__uupTraced and
       type(f.Show) == "function" and type(f.Hide) == "function" then
      f.__uupTraced = true
      local oShow, oHide = f.Show, f.Hide
      local function bump(kind)
        local k = StackKey(key .. " " .. kind)
        if rec[k] == nil and table.getn(rec) >= 40 then return end
        rec[k] = (rec[k] or 0) + 1
      end
      f.Show = function(self, ...) bump("Show") return oShow(self, ...) end
      f.Hide = function(self, ...) bump("Hide") return oHide(self, ...) end
      restore[table.getn(restore) + 1] = { f = f, Show = oShow, Hide = oHide }
    end
    i = i + 1
  end
end

local function Unhook(restore)
  local i = 1
  while i <= table.getn(restore) do
    local e = restore[i]
    e.f.Show = e.Show
    e.f.Hide = e.Hide
    e.f.__uupTraced = nil
    i = i + 1
  end
end

-- UUI 自己的宠物施法条状态（只在 UUI 提供 U.CastbarReport 时可用）
local function TrackerSnap()
  local t = rawget(_G, "UnrealUI")
  if type(t) ~= "table" or type(t.CastbarReport) ~= "function" then return nil end
  local ok, rep = pcall(t.CastbarReport)
  if not ok or type(rep) ~= "table" or type(rep.pet) ~= "table" then return nil end
  local p = rep.pet
  return {
    casting = (p.casting and 1) or 0,
    starts = tonumber(p.starts) or 0,
    unknown = tonumber(p.unknown) or 0,
    spell = tostring(p.spell),
    source = tostring(p.source),
    lastEvent = tostring(p.lastEvent),
  }
end

local function UnlockedSnap()
  local t = rawget(_G, "UnrealUI")
  if type(t) ~= "table" or type(t.IsUnlocked) ~= "function" then return "-" end
  local ok, v = pcall(t.IsUnlocked)
  if not ok then return "-" end
  return (v and "edit" or "locked")
end

function U.CastDiag(sec)
  sec = tonumber(sec) or 5
  if sec < 1 then sec = 1 elseif sec > 15 then sec = 15 end

  local list, i = {}, 1
  while i <= table.getn(DIAG_BARS) do
    local f = rawget(_G, DIAG_BARS[i])
    if type(f) == "table" then
      list[table.getn(list) + 1] = {
        name = DIAG_BARS[i], f = f,
        prev = CastSnap(f), count = {}, first = {},
      }
    end
    i = i + 1
  end
  if table.getn(list) == 0 then
    U.Say(U.L("施法条诊断：找不到 UnrealUICastBar* 框（UUI 未加载或已关）"))
    return false
  end

  U.TickStop("castdiag")

  -- 顺手记下 Show/Hide 是谁调的（采样期间挂上，结束后还原）
  local calls, restore = {}, {}
  HookCalls(list, calls, restore)

  local t = 0
  local samples = 0
  local unlockedPrev = UnlockedSnap()
  local unlockedChanges = 0
  local trackerPrev = TrackerSnap()
  local trackerChanges = 0
  local startsStart = trackerPrev and trackerPrev.starts or 0
  local unknownStart = trackerPrev and trackerPrev.unknown or 0
  local trackerLast = trackerPrev
  U.Say(string.format(U.L("施法条诊断开始：%.1f 秒，每 0.05 秒采样"), sec))

  local function Report()
    local j = 1
    while j <= table.getn(list) do
      local e = list[j]
      local parts, k = {}, 1
      while k <= table.getn(DIAG_KEYS) do
        local key = DIAG_KEYS[k]
        local c = e.count[key] or 0
        if c > 0 then
          parts[table.getn(parts) + 1] = string.format("%s×%d(%s)", key, c, tostring(e.first[key]))
        end
        k = k + 1
      end
      if table.getn(parts) == 0 then
        U.Say(e.name .. U.L("：属性 0 变化 —— 闪的不是这个框的属性（贴图/动画或别的框在盖）"))
      else
        U.Say(e.name .. "：" .. table.concat(parts, " "))
      end
      j = j + 1
    end
    U.Say(string.format(U.L("（采样 %d 次）"), samples))
  end

  U.TickEvery("castdiag", 0.05, function()
    t = t + 0.05
    samples = samples + 1
    local j = 1
    while j <= table.getn(list) do
      local e = list[j]
      local cur = CastSnap(e.f)
      if cur then
        local k = 1
        while k <= table.getn(DIAG_KEYS) do
          local key = DIAG_KEYS[k]
          local v = cur[key]
          if e.prev[key] ~= v then
            e.count[key] = (e.count[key] or 0) + 1
            if e.first[key] == nil then
              e.first[key] = tostring(e.prev[key]) .. "→" .. tostring(v)
            end
            e.prev[key] = v
          end
          k = k + 1
        end
      end
      j = j + 1
    end
    local unlockedNow = UnlockedSnap()
    if unlockedNow ~= unlockedPrev then
      unlockedChanges = unlockedChanges + 1
      unlockedPrev = unlockedNow
    end
    local trackerNow = TrackerSnap()
    if trackerNow and trackerPrev then
      if trackerNow.casting ~= trackerPrev.casting then
        trackerChanges = trackerChanges + 1
      end
      trackerLast = trackerNow
      trackerPrev = trackerNow
    elseif trackerNow then
      trackerPrev = trackerNow
      trackerLast = trackerNow
    end
    if t >= sec - 0.001 then
      U.TickStop("castdiag")
      Unhook(restore)
      Report()
      if trackerLast then
        U.Say(string.format(
          U.L("宠物 tracker：casting×%d · starts +%d · unknown +%d · spell=%s · source=%s · lastEvent=%s"),
          trackerChanges, trackerLast.starts - startsStart,
          trackerLast.unknown - unknownStart, trackerLast.spell,
          trackerLast.source, trackerLast.lastEvent))
      else
        U.Say(U.L("宠物 tracker：读不到 UUI 的 CastbarReport（UUI 未加载？）"))
      end
      U.Say(string.format(U.L("编辑模式：%s（采样中变化 %d 次）"), unlockedNow, unlockedChanges))
      local keys, k = {}, 1
      for key in pairs(calls) do
        keys[table.getn(keys) + 1] = key
      end
      table.sort(keys, function(x, y) return (calls[x] or 0) > (calls[y] or 0) end)
      if table.getn(keys) == 0 then
        U.Say(U.L("Show/Hide 调用：采样期间没有调用（不是显隐在闪）"))
      else
        local shown = 0
        while shown < table.getn(keys) and shown < 5 do
          local key = keys[shown + 1]
          U.Say(string.format("Show/Hide ×%d  %s", calls[key], key))
          shown = shown + 1
        end
      end
    end
  end)
  return true
end
