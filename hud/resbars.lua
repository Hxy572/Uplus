-- 职业资源条（照 AIbar 的资源监控做的，行为对齐）
-- 能量 / 连击点 / 自己血 / 目标血 / 宠物血 / 术士碎片，竖排一列。
-- 每行可单独开关（外观）与单独显示文字；支持仅战斗显示、宽度/缩放/透明度，
-- 自己血按 60%/30% 变绿黄红，连击点橙红。
-- 移动模式下整框可拖（位移超过阈值才算拖），位置存中心偏移 DB.resPos = {cx, cy}，不吸附不锚点。
local U = Uplus

local ORDER = { "power", "combo", "self", "target", "pet", "shard", "swing", "swingoff", "swingranged" }

local POWER_COLOR = {
  MANA   = { 0.30, 0.55, 0.95 },
  RAGE   = { 0.85, 0.20, 0.18 },
  ENERGY = { 0.98, 0.86, 0.20 },
  FOCUS  = { 0.95, 0.60, 0.20 },
}
local COMBO_ON = { 1.00, 0.42, 0.15 }
local COMBO_OFF = { 0.18, 0.18, 0.18 }
local SELF_G, SELF_Y, SELF_R = { 0.25, 0.80, 0.35 }, { 0.95, 0.80, 0.18 }, { 0.90, 0.22, 0.18 }
local TARGET_COL = { 0.90, 0.30, 0.25 }
local PET_COL = { 0.85, 0.65, 0.20 }
local SHARD_COL = { 0.60, 0.35, 0.85 }

local DRAG_START = 6

local bar, rows
local pending
local shardCount, shardNext = 0, 0

local function Num(k, def)
  local v = tonumber(U.DB[k])
  if v then return v end
  return def
end

-- 缩放：不用 SetScale（这客户端会把 SetPoint 的偏移也乘上缩放，位置会漂），
-- 直接把宽度/行高按倍率算进去
local function Scale() return Num("resScale", 1) end
local function Width() return Num("resWidth", 200) end
local function RowBase() return Num("resHBase", 12) end
local function Alpha() return Num("resAlpha", 1) end

-- 默认只开「能量」和「自己血」两条，其余（连击/目标/宠物/碎片）默认关闭
local DEF_PARTS = { power = true, self = true, swing = true, swingranged = true }

local GroupKeyFwd

-- 主手 / 副手是两个条，但共用一套设置（开关 / 行高 / 文字）：
-- 面板里只有「平砍」一项，副手的键统一折回主手的键
local function GroupKey(k)
  if k == "swingoff" then return "swing" end
  return k
end

GroupKeyFwd = GroupKey

local function PartOn(k)
  k = GroupKey(k)
  local p = U.DB.resParts
  if type(p) ~= "table" or p[k] == nil then return DEF_PARTS[k] == true end
  return p[k] ~= false
end

U.ResPartOn = PartOn

function U.ResTxtOn(k)
  local t = U.DB.resTxt
  if type(t) ~= "table" then return true end
  return t[GroupKeyFwd and GroupKeyFwd(k) or k] ~= false
end

local ClassToken

-- 这个组件在当前职责/状态下有没有意义：没意义的在面板里灰掉、点不动
function U.ResCanPart(k)
  if k == "combo" then
    local c = ClassToken()
    return c == "rogue" or c == "druid"
  end
  if k == "shard" then
    return ClassToken() == "warlock"
  end
  if k == "pet" then
    local has = false
    if type(UnitExists) == "function" then
      local ok, v = pcall(UnitExists, "pet")
      has = ok and v and true or false
    end
    return has
  end
  return true
end

-- 平砍那两条不画文字（面板里「文字」按钮也就灰掉、点不动）
local NO_TEXT_KEY = { swing = true, swingoff = true, swingranged = true }

function U.ResCanText(k)
  return NO_TEXT_KEY[GroupKeyFwd and GroupKeyFwd(k) or k] ~= true
end

function U.ResTxtSet(k, v)
  U.DB.resTxt = U.DB.resTxt or {}
  U.DB.resTxt[GroupKeyFwd and GroupKeyFwd(k) or k] = v and true or false
end

local TxtOn = U.ResTxtOn   -- 同一判断只留一份

-- 行高：面板里的「行高」是所有行的基准；连击点/碎片自动比它高 2
local SWING_KEYS = { swing = true, swingoff = true }

local function RowH(k)
  k = GroupKeyFwd and GroupKeyFwd(k) or k
  local h = U.DB.resH
  if type(h) == "table" and tonumber(h[k]) then return tonumber(h[k]) * Scale() end
  local base = RowBase()
  if k == "combo" or k == "shard" then base = base + 2 end
  if SWING_KEYS[k] and base > 4 then base = 4 end   -- 平砍默认 4，两条同一套设置
  return base * Scale()
end

-- 行的上下顺序：面板里「上移 / 下移」调，存 DB.resOrder（第一项在最上面）。
-- 老存档没有这张表时按默认 ORDER；表里缺的键自动补回末尾。
local VALID_KEY = {}
do
  local i
  for i = 1, #ORDER do VALID_KEY[ORDER[i]] = true end
end

-- 主手后面永远跟着副手，挪动时两条一起走
local GROUP_NEXT = { swing = "swingoff" }

local function CurrentOrder()
  local o = U.DB.resOrder
  local out, seen = {}, {}
  if type(o) == "table" then
    local i
    for i = 1, #o do
      local k = o[i]
      if type(k) == "string" and VALID_KEY[k] and not seen[k] then
        seen[k] = true
        out[#out + 1] = k
      end
    end
  end
  local i
  for i = 1, #ORDER do
    local k = ORDER[i]
    if not seen[k] then
      seen[k] = true
      out[#out + 1] = k
    end
  end
  -- 主副手保证相邻
  for i = 1, #out do
    if out[i] == "swing" then
      local j
      for j2 = 1, #out do if out[j2] == "swingoff" then j = j2 end end
      if j and j ~= i + 1 then
        table.remove(out, j)
        for j2 = 1, #out do if out[j2] == "swing" then i = j2 end end
        table.insert(out, i + 1, "swingoff")
      end
      break
    end
  end
  return out
end

function U.ResOrder() return CurrentOrder() end

-- dir: -1 往上挪一位，+1 往下挪一位（和相邻的一条互换位置）
function U.ResMove(k, dir)
  dir = tonumber(dir)
  if not dir or dir == 0 then return false end
  local o = CurrentOrder()
  local idx
  local i
  for i = 1, #o do if o[i] == k then idx = i end end
  if not idx then return false end
  local partner = GROUP_NEXT[k]
  local span = partner and 2 or 1
  if partner then
    local j
    for i = 1, #o do if o[i] == partner then j = i end end
    if j ~= idx + 1 then return false end
  end
  if dir < 0 and idx <= 1 then return false end
  if dir > 0 and idx + span - 1 >= #o then return false end
  local block = {}
  for i = 1, span do block[i] = table.remove(o, idx) end
  local at = (dir < 0) and idx - 1 or idx + 1
  for i = span, 1, -1 do table.insert(o, at, block[i]) end
  U.DB.resOrder = o
  if U.Save then pcall(U.Save) end
  if U.LayoutRes then pcall(U.LayoutRes) end
  return true
end

function U.ResRowH(k) return RowH(k) end

local function TextSize()
  local n = math.floor(12 * Scale() + 0.5)
  if n < 10 then n = 10 elseif n > 22 then n = 22 end
  return n
end

local function Pad() return math.max(3, math.floor(5 * Scale())) end
local function Gap() return math.max(1, math.floor(2 * Scale())) end

-- 主手和副手之间只留 1，贴在一起看
local function GapFor(k)
  if k == "swingoff" then return 1 end
  return Gap()
end

-- 职业一律按英文 token 比（UnitClass 的第二个返回值）：
-- 只取第一个返回值拿到的是本地化名字（“盗贼”），永远匹配不上 rogue
local CLASS_ALIAS = {
  [U.L("盗贼")] = "rogue", [U.L("潜行者")] = "rogue",
  [U.L("德鲁伊")] = "druid", [U.L("术士")] = "warlock", [U.L("战士")] = "warrior",
}
ClassToken = function()
  if U.__resClass ~= nil then return U.__resClass end
  local c = ""
  if type(UnitClass) == "function" then
    local ok, loc, token = pcall(UnitClass, "player")
    if ok then
      if type(token) == "string" and token ~= "" then
        c = token
      elseif type(loc) == "string" then
        c = loc
      end
    end
  end
  c = string.lower(c or "")
  if CLASS_ALIAS[c] then c = CLASS_ALIAS[c] end
  -- 只有真拿到职业才缓存：登录早期可能是空的
  if c ~= "" then U.__resClass = c end
  return c
end

local function PowerToken()
  local a, b
  if type(UnitPowerType) == "function" then
    local ok, x, y = pcall(UnitPowerType, "player")
    if ok then a, b = x, y end
  end
  local PWR = { [0] = "MANA", [1] = "RAGE", [2] = "FOCUS", [3] = "ENERGY" }
  local token
  if type(a) == "string" then token = a
  elseif type(b) == "string" then token = b
  elseif type(a) == "number" then token = PWR[a] end
  if not token then token = "MANA" end
  local c = ClassToken()
  if c == "warrior" then return "RAGE" end
  if c == "rogue" then return "ENERGY" end
  return string.upper(token)
end

local function CountShards()
  local n = 0
  if type(GetContainerNumSlots) ~= "function" then return 0 end
  local bag, slot
  for bag = 0, 4 do
    local okS, slots = pcall(GetContainerNumSlots, bag)
    if okS and tonumber(slots) then
      for slot = 1, tonumber(slots) do
        local okL, link = pcall(GetContainerItemLink, bag, slot)
        if okL and type(link) == "string" then
          if string.find(link, "item:6265", 1, true) or string.find(link, U.L("灵魂碎片"), 1, true) then
            n = n + 1
          end
        end
      end
    end
  end
  return n
end

-- 位置
local function TotalH()
  local h, n = Pad() * 2, 0
  local i
  for i = 1, #ORDER do
    local k = ORDER[i]
    if PartOn(k) and rows[k] and rows[k].visible then
      n = n + 1
      h = h + RowH(k)
    end
  end
  if n > 1 then h = h + (n - 1) * Gap() end
  return h
end

local function ClampPos(cx, cy)
  local uw, uh = U.ScreenSize()
  if uw <= 0 or uh <= 0 then return cx, cy end
  local mx = math.max(0, (uw - Width() * Scale()) / 2)
  local my = math.max(0, (uh - TotalH()) / 2)
  if cx > mx then cx = mx elseif cx < -mx then cx = -mx end
  if cy > my then cy = my elseif cy < -my then cy = -my end
  return cx, cy
end

local function GetPos()
  local p = U.DB.resPos
  if type(p) == "table" and tonumber(p.cx) and tonumber(p.cy) then
    return tonumber(p.cx), tonumber(p.cy)
  end
  return nil
end

-- clamp=false 时不夹取：显示期间屏幕可视区会变（开聊天、弹键盘），
-- 那时按当时的可视区夹一次就会被永久写进存档，看起来就是「自己往下跑」。
local function SetPos(cx, cy, save, clamp)
  cx, cy = cx or 0, cy or 0
  if clamp ~= false then cx, cy = ClampPos(cx, cy) end
  U.DB.resPos = { cx = cx, cy = cy }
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
    local _, uh = U.ScreenSize()
    cx = 0
    cy = -uh / 2 + 240
  end
  SetPos(cx, cy, false, false)   -- 显示期间只还原，不夹取
end

local function CursorSave()
  local gx, gy = GetCursorPosition()
  local sc = UIParent:GetEffectiveScale() or 1
  if sc <= 0 then sc = 1 end
  return gx / sc, gy / sc
end

-- ===== 自动回复节拍（重写版，2026-12-10）=====
-- 只有两种模式：
--   fsr    : 法力的 5 秒规则窗口（扣蓝起算，窗口内不回蓝）
--   cycle  : 固定周期网格（法力窗口结束后 2 秒；能量一直是 2 秒）
-- 三条铁律，之前的 bug 都是违反它们来的：
--   1) 竖线位置**只在这里写**，布局重排不许碰它
--   2) 周期推进用 anchor += period 保持相位，绝不用 now 重锚（重锚就跳）
--   3) 坐标用小数，不取整（取整就会一格一格地顿）
local FSR_PERIOD = 5
local CYCLE_PERIOD = { MANA = 2, ENERGY = 2 }

local regen = {
  mode = "off",       -- off / fsr / cycle
  anchor = nil,
  period = nil,
  tok = nil,
  lastPower = nil,
  lastSample = 0,
  lastX = nil,
  flashUntil = 0,
  drawnTok = nil,
}

local function regenNow()
  if type(GetTime) ~= "function" then return 0 end
  local ok, v = pcall(GetTime)
  return (ok and tonumber(v)) or 0
end

local function tickWidth()
  local w = math.floor(3 * Scale())
  if w < 2 then w = 2 elseif w > 6 then w = 6 end
  return w
end

local function regenOff()
  regen.mode, regen.anchor, regen.period = "off", nil, nil
  regen.lastX = nil
end

local function regenCycle(now, period)
  regen.mode, regen.anchor, regen.period = "cycle", now, period
end

local function regenFsr(now)
  regen.mode, regen.anchor, regen.period = "fsr", now, FSR_PERIOD
end

-- 0.1 秒采样一次，只用来“重新锚定”，不负责画面
local function regenSample(now)
  if type(UnitMana) ~= "function" then return end
  local okc, cur = pcall(UnitMana, "player")
  cur = okc and tonumber(cur) or nil
  if not cur then return end
  local mx = 0
  if type(UnitManaMax) == "function" then
    local okm, v = pcall(UnitManaMax, "player")
    mx = (okm and tonumber(v)) or 0
  end

  local tok = PowerToken()
  regen.tok = tok
  local period = tok and CYCLE_PERIOD[tok]
  local prev = regen.lastPower
  regen.lastPower = cur

  if not period then regenOff() return end          -- 怒气/符文等：不画节拍
  if mx > 0 and cur >= mx then regenOff() return end -- 满值：不画

  if not prev then
    if tok == "ENERGY" then regenCycle(now, period) end
    return
  end

  local diff = cur - prev
  if diff < 0 then
    if tok == "MANA" then
      regenFsr(now)                                 -- 扣蓝：重新起 5 秒窗口
    elseif regen.mode ~= "cycle" then
      regenCycle(now, period)                       -- 扣能量不打断节拍
    end
  elseif diff > 0 then
    if tok == "MANA" then
      if regen.mode ~= "fsr" then
        regenCycle(now, period)                     -- 真实回蓝：锚到这一刻
      end
      -- 窗口内回蓝（还没满 5 秒）忽略，规则窗口优先
    else
      regenCycle(now, period)                       -- 每次真实回能：锚到这一刻
    end
  end
end

-- 诊断：/uup resdiag
function U.ResRegenDiag()
  local now = regenNow()
  local elapsed = (regen.anchor and (now - regen.anchor)) or -1
  U.Say(string.format(U.L("回蓝节拍：资源=%s 模式=%s 周期=%s 已走=%.2f 秒 当前值=%s"),
    tostring(regen.tok), tostring(regen.mode), tostring(regen.period),
    elapsed, tostring(regen.lastPower)))
end

-- 每帧只做这一件事：按 anchor 和 period 把竖线摆到该在的位置
local function RegenTick()
  local r = rows and rows.power
  if not (r and r.tick) then return end
  local now = regenNow()

  if now - regen.lastSample >= 0.1 then
    regen.lastSample = now
    pcall(regenSample, now)
  end

  local tok = regen.tok
  local period = tok and CYCLE_PERIOD[tok]

  -- 颜色按资源类型
  if period and regen.drawnTok ~= tok then
    regen.drawnTok = tok
    local c = (tok == "MANA") and { 0.78, 0.90, 1.00 } or { 1.00, 0.95, 0.65 }
    pcall(r.tick.SetTexture, r.tick, c[1], c[2], c[3], 0.9)
  end

  if regen.mode == "off" or not regen.anchor or not regen.period then
    pcall(r.tick.SetAlpha, r.tick, 0)
    regen.lastX = nil
    return
  end

  -- 5 秒窗口到期：相位连续地并入 2 秒网格（从窗口起点 + 5 秒算起）
  if regen.mode == "fsr" and (now - regen.anchor) >= regen.period then
    regen.anchor = regen.anchor + regen.period
    regen.period = period or 2
    regen.mode = "cycle"
    regen.flashUntil = now + 0.15
  end

  -- 周期推进：保持相位，不重锚
  local guard = 0
  while (now - regen.anchor) >= regen.period and guard < 8 do
    regen.anchor = regen.anchor + regen.period
    regen.flashUntil = now + 0.15
    guard = guard + 1
  end
  if now < regen.anchor then regen.anchor = now end

  local w = tonumber(r.bg:GetWidth()) or 0
  if w < 4 then return end
  local span = w - tickWidth()
  if span < 1 then span = 1 end
  local elapsed = now - regen.anchor
  if elapsed < 0 then elapsed = 0 end
  if elapsed > regen.period then elapsed = regen.period end
  local x = span * (elapsed / regen.period)
  if x < 0 then x = 0 elseif x > span then x = span end
  pcall(r.tick.SetPoint, r.tick, "BOTTOMLEFT", r.bg, "BOTTOMLEFT", x, 0)
  regen.lastX = x
  pcall(r.tick.SetAlpha, r.tick, (now < regen.flashUntil) and 1 or 0.7)
end


local function Build()
  if bar then return bar end
  -- 用 Button 建：这个客户端只有 Button 能收到鼠标事件，Frame 拖不动
  bar = CreateFrame("Button", "UplusRes", UIParent)
  if bar.SetFrameStrata then bar:SetFrameStrata("MEDIUM") end
  bar:SetBackdrop({
    bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = true, tileSize = 16, edgeSize = 10,
    insets = { left = 3, right = 3, top = 3, bottom = 3 },
  })
  bar:SetBackdropColor(0.06, 0.06, 0.06, 0.85)
  bar:SetBackdropBorderColor(0.45, 0.42, 0.38, 1)
  if bar.EnableMouse then pcall(bar.EnableMouse, bar, true) end

  rows = {}
  local i
  for i = 1, #ORDER do
    local k = ORDER[i]
    local bg = bar:CreateTexture(nil, "BACKGROUND")
    bg:SetTexture(0.15, 0.15, 0.15, 0.8)
    local fill = bar:CreateTexture(nil, "ARTWORK")
    fill:SetTexture(0.35, 0.75, 0.45, 0.9)
    local txt = bar:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    -- 统一白字 + 黑描边（黑字在亮条上根本看不清）
    txt:SetTextColor(1, 1, 1)
    pcall(function()
      local f = txt:GetFont()
      if f then txt:SetFont(f, TextSize(), "OUTLINE") end
    end)
    txt:Hide()
    local tick = bar:CreateTexture(nil, "OVERLAY")
    tick:SetTexture(1, 0.95, 0.65, 0.9)
    tick:Hide()
    rows[k] = { key = k, bg = bg, fill = fill, txt = txt, tick = tick, visible = true }
  end

  local pips = {}
  for i = 1, 5 do
    local p = bar:CreateTexture(nil, "OVERLAY")
    p:SetTexture(COMBO_OFF[1], COMBO_OFF[2], COMBO_OFF[3], 0.9)
    pips[i] = p
  end
  rows.combo.pips = pips

  -- 拖动只在 /uup move 里生效（和其它 Uplus 元素一致）；位移超过阈值才算拖
  bar:SetScript("OnMouseDown", function()
    if not U.move then return end
    local gx, gy = CursorSave()
    local cx, cy = GetPos()
    pending = { sx = gx, sy = gy, cx = cx or 0, cy = cy or 0 }
  end)
  bar:SetScript("OnMouseUp", function()
    pending = nil
  end)
  return bar
end

-- 记录上一次的布局，用来判断「新增/删掉的是上边还是下边」
local lastH

function U.LayoutRes()
  if not bar then return end
  local pad, gap = Pad(), Gap()
  local w = Width() * Scale()
  bar:SetWidth(w)
  local order = CurrentOrder()
  local y = pad
  local lastGap = gap
  local i
  for i = #order, 1, -1 do
    local k = order[i]
    local r = rows[k]
    local h = RowH(k)
    local on = PartOn(k) and r.visible
    if on then
      r.bg:ClearAllPoints()
      r.bg:SetPoint("BOTTOMLEFT", bar, "BOTTOMLEFT", pad, y)
      r.bg:SetWidth(w - pad * 2)
      r.bg:SetHeight(h)
      r.fill:ClearAllPoints()
      r.fill:SetPoint("BOTTOMLEFT", r.bg, "BOTTOMLEFT", 0, 0)
      r.fill:SetHeight(h)
      r.txt:ClearAllPoints()
      r.txt:SetPoint("CENTER", r.bg, "CENTER", 0, 0)
      -- 字跟着行高变小，但最小 8 号：4 像素高的条也还能看清（字会略微冒出条外）
      local fsize = math.floor(h) + 1
      if fsize < 8 then fsize = 8 elseif fsize > 26 then fsize = 26 end
      if r.__fsize ~= fsize then
        r.__fsize = fsize
        pcall(function()
          local f = r.txt:GetFont()
          if f then r.txt:SetFont(f, fsize, "OUTLINE") end
        end)
      end
      r.bg:Show()
      if r.tick then
        -- 重排时不要把竖线拉回起点：布局会被打出招/换行频繁触发，
        -- 拉回起点再被节拍逻辑拉回当前位置，看起来就是“起点和当前位置来回闪”。
        local tx = regen.lastX
        if type(tx) ~= "number" then tx = 0 end
        r.tick:ClearAllPoints()
        r.tick:SetPoint("BOTTOMLEFT", r.bg, "BOTTOMLEFT", tx, 0)
        r.tick:SetHeight(h)
        r.tick:SetWidth(tickWidth())
        if k == "power" then r.tick:Show() else r.tick:Hide() end
      end
      if k == "combo" then
        r.fill:Hide()
        local pw = (w - pad * 2 - 4 * 4) / 5
        local j
        for j = 1, 5 do
          local p = r.pips[j]
          p:ClearAllPoints()
          p:SetPoint("LEFT", r.bg, "LEFT", (j - 1) * (pw + 4), 0)
          p:SetWidth(pw)
          p:SetHeight(math.max(4, h - 2))
          p:Show()
        end
      else
        r.fill:Show()
        if r.pips then
          local j
          for j = 1, 5 do pcall(r.pips[j].Hide, r.pips[j]) end
        end
      end
      if U.ResCanText(k) and TxtOn(k) then r.txt:Show() else r.txt:Hide() end
      lastGap = GapFor(k)
      y = y + h + lastGap
    else
      r.bg:Hide()
      r.fill:Hide()
      r.txt:Hide()
      if r.tick then r.tick:Hide() end
      if r.pips then
        local j
        for j = 1, 5 do pcall(r.pips[j].Hide, r.pips[j]) end
      end
    end
  end
  local newH = y - lastGap + pad
  bar:SetHeight(newH)

  -- 高度变了：**底边钉住不动，只往上长**。
  -- 行都是从 bar 的 BOTTOMLEFT 往上排的，所以只要底边不动，已有行就一动不动；
  -- 平砍条进战斗时出现、战斗结束消失，都只是往上方多出来/收回去，不会把整框往下挤。
  if lastH then
    local d = (newH - lastH) / 2
    if math.abs(d) > 0.01 then
      local cx, cy = GetPos()
      cx, cy = cx or 0, cy or 0
      cy = cy + d            -- 底边不动
      U.DB.resPos = { cx = cx, cy = cy }
      if bar and U.ScreenReady() then
        bar:ClearAllPoints()
        bar:SetPoint("CENTER", UIParent, "CENTER", cx, cy)
      end
    end
  end
  lastH = newH
  if U.DB.resBg ~= false then
    bar:SetBackdropColor(0.06, 0.06, 0.06, 0.85)
    bar:SetBackdropBorderColor(0.45, 0.42, 0.38, 1)
  else
    bar:SetBackdropColor(0, 0, 0, 0)
    bar:SetBackdropBorderColor(0, 0, 0, 0)
  end
end

local function SetPct(r, pct, color)
  local w = tonumber(r.bg:GetWidth()) or 0
  if pct < 0 then pct = 0 elseif pct > 1 then pct = 1 end
  local nw = math.max(2, math.floor(w * pct + 0.5))
  if r.__w ~= nw then
    r.__w = nw
    r.fill:SetWidth(nw)
  end
  if color and r.__c ~= color then
    r.__c = color
    r.fill:SetTexture(color[1], color[2], color[3], 0.9)
  end
end


-- ===== 平砍计时（移植 UnrealUI modules/swingbar.lua）=====
-- 主手 / 副手两条（副手要有副手武器），只在攻击中且有目标时出现。
-- 每看到一次白字命中/暴击/未命中就把条锚到那一刻；周期取最近几次间隔的中位数，
-- 不低于武器速度，也不超过它的 1.2 倍（一次被延迟的挥砍不会把条拉长）。
-- 没有下一次挥砍就停在就绪，不自己转圈——客户端没挥就是没挥。
local SWING_PERIOD_MAX = 1.2
local SWING_ACCEPT_LOW, SWING_ACCEPT_HIGH = 0.9, 1.35
local SWING_SAMPLES = 5
local SWING_SPECIAL_GRACE = 0.2
local SWING_MAIN_COL = { 1.00, 1.00, 1.00 }
local SWING_OFF_COL  = { 1.00, 1.00, 1.00 }
local SWING_RANGED_COL = { 1.00, 0.95, 0.62 }

local sw = { attacking = false, lanes = {} }

local function NewLane(hand)
  return { hand = hand, speed = nil, startedAt = nil, period = nil,
           samples = {}, active = false }
end
sw.lanes.main = NewLane("main")
sw.lanes.off = NewLane("off")
sw.lanes.ranged = NewLane("ranged")
sw.lanes.ranged.eventClock = true

local function GetNum(f, ...)
  if type(f) ~= "function" then return nil end
  local ok, v = pcall(f, ...)
  v = ok and tonumber(v) or nil
  if v and v <= 0 then v = nil end
  return v
end

-- 副手装备检查：只有「副手能挥的武器」才算。
-- 盾牌、副手物品（书/宝珠这类 holdable）、认不出来的装备一律不开副手道——
-- 客户端在 17 号槽放个盾也会给个速度，单看槽位有没有东西会被骗。
-- 这个客户端的 GetItemInfo 返回元组和标准 1.12 不完全一样（equipLoc 不一定在第 9 位），
-- 所以不按固定位置取，而是把所有字符串返回值扫一遍：找 INVTYPE_* 和大类名。
local OH_EQUIP = { INVTYPE_WEAPON = true, INVTYPE_WEAPONOFFHAND = true }
local WEAPON_CLASS = { [U.L("武器")] = true, Weapon = true }
local ARMOR_CLASS = { [U.L("护甲")] = true, Armor = true }

local function ItemStrings(link)
  if type(GetItemInfo) ~= "function" then return nil end
  if type(link) ~= "string" or link == "" then return nil end
  local res = { pcall(GetItemInfo, link) }
  if not res[1] then return nil end
  local vals = {}
  local i
  for i = 2, #res do
    if type(res[i]) == "string" and res[i] ~= "" then
      vals[#vals + 1] = res[i]
    end
  end
  if #vals == 0 then return nil end
  local equipLoc
  for i = 1, #vals do
    if string.find(vals[i], "^INVTYPE_") then equipLoc = vals[i] end
  end
  return vals, equipLoc
end

local function HasOffhand()
  local link
  if type(GetInventoryItemLink) == "function" then
    local ok, v = pcall(GetInventoryItemLink, "player", 17)
    if ok then link = v end
  end
  if not link and type(GetInventoryItemID) == "function" then
    local ok, id = pcall(GetInventoryItemID, "player", 17)
    if ok and tonumber(id) and tonumber(id) > 0 then return false end  -- 只有 ID：认不出类型，不开
  end
  if not link then return false end
  local vals, equipLoc = ItemStrings(link)
  if not vals then return false end
  if equipLoc then return OH_EQUIP[equipLoc] == true end
  local i
  for i = 1, #vals do
    local v = vals[i]
    if WEAPON_CLASS[v] then return true end
    if ARMOR_CLASS[v] then return false end
  end
  return false
end

-- 远程槽 18 有武器才有远程这条
local function HasRangedWeapon()
  if type(GetInventoryItemLink) == "function" then
    local ok, v = pcall(GetInventoryItemLink, "player", 18)
    if ok and v then return true end
  end
  if type(GetInventoryItemID) == "function" then
    local ok, id = pcall(GetInventoryItemID, "player", 18)
    if ok and tonumber(id) and tonumber(id) > 0 then return true end
  end
  return false
end

-- 远程武器种类：弓/枪是事件时钟（跟自动射击的冷却节拍），魔杖没有可用的节拍事件，
-- 按 UUI 的结论走「按速度自己转」的老回退。认不出类型时按事件时钟（默认行为）。
local function RangedIsEventClock()
  if type(GetInventoryItemLink) ~= "function" then return true end
  local ok, link = pcall(GetInventoryItemLink, "player", 18)
  if not ok or not link then return true end
  local vals, equipLoc = ItemStrings(link)
  if not vals then return true end
  if equipLoc ~= "INVTYPE_RANGED" and equipLoc ~= "INVTYPE_RANGEDRIGHT" then
    return true
  end
  local i
  for i = 1, #vals do
    local v = vals[i]
    if string.find(string.lower(v), "wand", 1, true) then return false end
    if string.find(v, U.L("魔杖"), 1, true) then return false end
  end
  return true
end

-- 这个客户端的 UnitRangedDamage 第一个返回值就是武器速度（和 UUI 读法一致）；
-- 保险起见第三个返回值也认，取第一个落在合理速度区间的
local function RangedSpeed()
  if not HasRangedWeapon() then return nil end
  local f = UnitRangedDamage
  if type(f) ~= "function" then return nil end
  local ok, a, _, c = pcall(f, "player")
  if not ok then return nil end
  local cand = { a, c }
  local i
  for i = 1, #cand do
    local v = tonumber(cand[i])
    if v and v >= 0.3 and v <= 20 then return v end
  end
  return nil
end

local function LanePeriod(lane)
  local sp = lane.speed or 2
  local p = lane.period
  if not p then return sp end
  if p < sp then p = sp end
  if p > sp * SWING_PERIOD_MAX then p = sp * SWING_PERIOD_MAX end
  return p
end

local function Median(list)
  local n = #list
  if n == 0 then return nil end
  local t = {}
  local i
  for i = 1, n do t[i] = list[i] end
  for i = 2, n do                 -- 最多 5 个样本，插入排序够了
    local v, j = t[i], i - 1
    while j >= 1 and t[j] > v do t[j + 1] = t[j]; j = j - 1 end
    t[j + 1] = v
  end
  if n % 2 == 1 then return t[(n + 1) / 2] end
  return (t[n / 2] + t[n / 2 + 1]) / 2
end

local function AnchorLane(lane, now)
  local sp = lane.speed
  local old = lane.startedAt
  if old then
    local iv = now - old
    local per = LanePeriod(lane)
    if sp and iv >= per * SWING_ACCEPT_LOW and iv <= per * SWING_ACCEPT_HIGH then
      local s = lane.samples
      s[#s + 1] = iv
      if #s > SWING_SAMPLES then table.remove(s, 1) end
      lane.period = Median(s)
    end
  end
  lane.startedAt = now
end

-- 两条近战道共用一个事件时钟：谁离「该挥了」最远就归谁
local function ClaimMelee(now)
  local best, bestScore
  local i
  for i = 1, 2 do
    local lane = (i == 1) and sw.lanes.main or sw.lanes.off
    if lane.active and lane.speed then
      if not lane.startedAt then return lane end
      local score = now - (lane.startedAt + LanePeriod(lane))
      if not best or score > bestScore then best, bestScore = lane, score end
    end
  end
  return best
end

local function OnMeleeSwing()
  if not sw.attacking then return end
  local now = U.Now()
  AnchorLane(ClaimMelee(now), now)
end

-- 下一次挥砍类技能（邪恶攻击/英勇打击）吃掉了主手这一下，走技能伤害事件进来。
-- 只在主手已经到点（前后 0.2 秒）时才算，免得随便一个法伤都去重锚。
local function OnSpecialSwing()
  local lane = sw.lanes.main
  if not lane.active or not lane.speed or not lane.startedAt then return end
  local now = U.Now()
  if now - lane.startedAt < LanePeriod(lane) - SWING_SPECIAL_GRACE then return end
  AnchorLane(lane, now)
end

-- 换武器 / 加速变化会让学到的周期作废（和 UUI 一样）
local function SetLaneSpeed(lane, sp)
  if lane.speed == sp then return end
  lane.speed = sp
  lane.period = nil
  lane.samples = {}
  lane.startedAt = nil
end

local function RefreshSwingSpeed()
  local sp = GetNum(UnitAttackSpeed, "player")
  SetLaneSpeed(sw.lanes.main, sp)
  SetLaneSpeed(sw.lanes.off, (sp and HasOffhand()) and sp or nil)
  SetLaneSpeed(sw.lanes.ranged, RangedSpeed())
  local wasClock = sw.lanes.ranged.eventClock
  sw.lanes.ranged.eventClock = RangedIsEventClock()
  if wasClock ~= sw.lanes.ranged.eventClock then
    sw.lanes.ranged.startedAt = nil   -- 换武器后时钟类型变了，重新开始
  end
end

-- ===== 距离 / 目标有效性（照 UnrealUI：MeleeInteractRange + IsActionInRange）=====
-- 近战：这个客户端没有真正的近战距离 API（IsActionInRange 对近战攻击永远 1），
-- 只能用 CheckInteractDistance 近似，范围比真实够武器稍宽。
-- 远程：读自动射击槽位的 IsActionInRange，返回 0 就是不在射程。
local INTERACT_INDEX = 1
local inMelee, inRanged = true, true

local function AttackTargetValid()
  if type(UnitExists) ~= "function" then return false end
  local ok, v = pcall(UnitExists, "target")
  if not (ok and v) then return false end
  if type(UnitIsDead) == "function" then
    local ok2, dead = pcall(UnitIsDead, "target")
    if ok2 and dead then return false end
  end
  return true
end

local function MeleeRangeOK()
  local f = CheckInteractDistance
  if type(f) ~= "function" then return nil end
  local ok, r = pcall(f, "target", INTERACT_INDEX)
  if not ok then return nil end
  if r == nil or r == false or r == 0 or r == "" then return false end
  return true
end

-- 找自动射击占用的是哪个动作条槽（0.5 秒缓存；找不到返回 nil）
local rangedSlotNext, rangedSlotVal = 0, nil
local function FindAutoRepeatSlot()
  local now = U.Now()
  if now < rangedSlotNext then return rangedSlotVal end
  rangedSlotNext = now + 0.5
  rangedSlotVal = nil
  if type(IsAutoRepeatAction) ~= "function" then return nil end
  local i
  for i = 1, 120 do
    local ok, v = pcall(IsAutoRepeatAction, i)
    if ok and v then rangedSlotVal = i; return i end
  end
  return nil
end

local function RangedRangeOK(slot)
  if not slot or type(IsActionInRange) ~= "function" then return nil end
  local ok, r = pcall(IsActionInRange, slot)
  if not ok or r == nil then return nil end
  if r == 0 or r == false or r == "" then return false end
  return true
end

-- 和 UUI 一样只显示一种武器模式：自动射击开着且在射程内时，近战两条让位。
-- API 完全不存在（返回 nil）时按「判断不了」处理，不去猜 false，免得整条不显示。
local function RefreshSwingRange()
  local valid = AttackTargetValid()
  if not valid then
    inMelee, inRanged = false, false
    return
  end
  local slot = FindAutoRepeatSlot()
  local rActive = slot ~= nil
  if not rActive and type(IsAutoRepeatAction) ~= "function" and sw.autoRepeat then
    rActive = true          -- 扫不到槽位，但事件说自动射击开着
  end
  local rr = slot and RangedRangeOK(slot)
  if rr == nil then
    inRanged = rActive      -- 读不出来：在射就显示，不去猜 false
  else
    inRanged = (rr == true)
  end
  local mr = MeleeRangeOK()
  local melee = (mr == nil) and true or mr
  if rActive and inRanged then melee = false end
  inMelee = melee
end

U.RefreshSwingRange = RefreshSwingRange
U.SwingRange = function() return inMelee, inRanged end

local function UpdateSwingActive()
  RefreshSwingSpeed()
  local hasT = false
  if type(UnitExists) == "function" then
    local ok, v = pcall(UnitExists, "target")
    hasT = ok and v and true or false
  end
  local function set(lane, on)
    if lane.active == on then return end
    lane.active = on
    if not on then lane.startedAt = nil end
  end
  set(sw.lanes.main, (sw.attacking and hasT and sw.lanes.main.speed) and true or false)
  set(sw.lanes.off, (sw.attacking and hasT and sw.lanes.off.speed) and true or false)
  -- 远程：只在自动射击开着时算（客户端自己会停，停了就是没在射）
  set(sw.lanes.ranged,
      (sw.autoRepeat and hasT and sw.lanes.ranged.speed) and true or false)
end

-- 主手 / 副手共用一行：显示「下一次会挥的那只手」。
-- 双持时两只手错开半个周期，条就跟着下一次挥砍走；双手武器只有主手这一条。
local function LaneLeft(lane, now)
  if not lane.startedAt then return LanePeriod(lane) end
  local left = LanePeriod(lane) - (now - lane.startedAt)
  if left < 0 then left = 0 end
  return left
end

local function NextMeleeLane(now)
  local main, off = sw.lanes.main, sw.lanes.off
  local mOn = main.active and main.speed
  local oOn = off.active and off.speed
  if not mOn then
    if oOn then return off, SWING_OFF_COL end
    return nil
  end
  if not oOn then return main, SWING_MAIN_COL end
  if LaneLeft(off, now) < LaneLeft(main, now) then return off, SWING_OFF_COL end
  return main, SWING_MAIN_COL
end

-- 面板里选中「平砍」/「远程」时临时把这一条（组）显示出来，方便看效果；
-- 挪到别的按钮或关掉面板就恢复原来的显隐规则。
local previewKey = nil
function U.ResPreview(k)
  if k == "swing" or k == "swingoff" or k == "swingranged" then
    previewKey = (k == "swingoff") and "swing" or k
  else
    previewKey = nil
  end
end

local function PreviewOn(k)
  if not previewKey then return false end
  return (GroupKeyFwd and GroupKeyFwd(k) or k) == previewKey
end

local function SwingPaintRow(k, lane, col)
  local r = rows and rows[k]
  if not r then return end
  -- 显隐保持原来的规则：在面板里开着 + 这条道活着（在打 / 自动射击开着）+ 已经锚到过挥砍。
  -- 没在打就整条不显示，和原来的表现一致。
  local on = PartOn(k) and (PreviewOn(k) or (lane and lane.active and lane.startedAt ~= nil))
  if r.visible ~= (on and true or false) then
    r.visible = (on and true or false)
    sw.relayout = true
  end
  if not on then return end
  local now = U.Now()
  local pct = 0
  local txt = U.L("就绪")
  if lane.startedAt then
    local per = LanePeriod(lane)
    if lane.eventClock == false then
      -- 魔杖回退：没有事件可等，按速度循环（和 UUI 的老回退一致）
      local elapsed = now - lane.startedAt
      if elapsed < 0 then elapsed = 0 end
      if elapsed >= per then
        elapsed = math.fmod(elapsed, per)
        lane.startedAt = now - elapsed
      end
      pct = elapsed / per
      local left = per - elapsed
      txt = string.format("%.1f", left)
      SetPct(r, pct, col)
      if r.__swtxt ~= txt then
        r.__swtxt = txt
        r.txt:SetText(txt)
      end
      return
    end
    pct = (now - lane.startedAt) / per
    if pct < 0 then pct = 0 elseif pct > 1 then pct = 1 end
    local left = per - (now - lane.startedAt)
    if left > 0 then txt = string.format("%.1f", left) end
  end
  SetPct(r, pct, col)
  if r.__swtxt ~= txt then
    r.__swtxt = txt
    r.txt:SetText(txt)
  end
end

local function SwingPaint()
  SwingPaintRow("swing", sw.lanes.main, SWING_MAIN_COL)
  SwingPaintRow("swingoff", sw.lanes.off, SWING_OFF_COL)
  SwingPaintRow("swingranged", sw.lanes.ranged, SWING_RANGED_COL)
  if sw.relayout then
    sw.relayout = nil
    if U.LayoutRes then pcall(U.LayoutRes) end
  end
end

-- 远程道：自动射击开着的时候，客户端的 ACTIONBAR_UPDATE_COOLDOWN 节拍就是射击周期。
-- 同一轮可能来两次事件，所以设一个最小间隔，只认一轮里的第一次。
local RANGED_MIN_GAP = 0.6
local function OnRangedCooldown()
  local lane = sw.lanes.ranged
  if not lane.eventClock then return end
  if not lane.active or not lane.speed or sw.rangedCasting then return end
  local now = U.Now()
  if lane.startedAt and now - lane.startedAt < LanePeriod(lane) * RANGED_MIN_GAP then return end
  AnchorLane(lane, now)
end

local function RangedCast()
  sw.rangedCasting = true
end

U.On("START_AUTOREPEAT_SPELL", function()
  sw.autoRepeat = true
  UpdateSwingActive()
  local lane = sw.lanes.ranged
  if lane.active and not lane.startedAt then AnchorLane(lane, U.Now()) end
  if lane.active and not lane.eventClock then lane.startedAt = U.Now() end
end)
U.On("STOP_AUTOREPEAT_SPELL", function()
  sw.autoRepeat = false
  sw.rangedCasting = false
  UpdateSwingActive()
end)
U.On("ACTIONBAR_UPDATE_COOLDOWN", OnRangedCooldown)
U.On("SPELLCAST_START", RangedCast)
U.On("SPELLCAST_CHANNEL_START", RangedCast)
U.On("SPELLCAST_STOP", function() sw.rangedCasting = false end)
U.On("SPELLCAST_FAILED", function() sw.rangedCasting = false end)
U.On("SPELLCAST_INTERRUPTED", function() sw.rangedCasting = false end)
U.On("SPELLCAST_CHANNEL_STOP", function() sw.rangedCasting = false end)
U.On("PLAYER_ENTER_COMBAT", function()
  sw.attacking = true
  UpdateSwingActive()
  local lane = sw.lanes.main
  if lane.active and lane.speed and not lane.startedAt then
    AnchorLane(lane, U.Now())
  end
end)
U.On("PLAYER_LEAVE_COMBAT", function() sw.attacking = false; UpdateSwingActive() end)
U.On("PLAYER_TARGET_CHANGED", function() UpdateSwingActive() end)
U.On("UNIT_INVENTORY_CHANGED", function() UpdateSwingActive() end)
U.On("PLAYER_ENTERING_WORLD", function()
  sw.attacking = false
  sw.autoRepeat = false
  sw.rangedCasting = false
  UpdateSwingActive()
end)
U.On("CHAT_MSG_COMBAT_SELF_HITS", OnMeleeSwing)
U.On("CHAT_MSG_COMBAT_SELF_CRITS", OnMeleeSwing)
U.On("CHAT_MSG_COMBAT_SELF_MISSES", OnMeleeSwing)
U.On("CHAT_MSG_SPELL_SELF_DAMAGE", OnSpecialSwing)

-- 回能条 + 平砍条共用一个 0.05 秒定时器（20fps），条要跟手
U.TickEvery("resbars_fast", 0.05, function()
  if not bar or not bar:IsShown() then return end
  pcall(RegenTick)
  if rows then SwingPaint() end
end)

U.SwingLane = sw.lanes
function U.SwingPaint() SwingPaint() end

function U.UpdateRes()
  if not bar or not bar:IsShown() then return end
  local i
  for i = 1, #ORDER do rows[ORDER[i]].visible = true end

  -- 能量 / 法力
  if type(UnitMana) == "function" then
    local ok1, cur = pcall(UnitMana, "player")
    local ok2, mx = false, 0
    if type(UnitManaMax) == "function" then ok2, mx = pcall(UnitManaMax, "player") end
    cur, mx = tonumber(cur) or 0, tonumber(mx) or 0
    if mx < 1 then mx = 1 end
    SetPct(rows.power, cur / mx, POWER_COLOR[PowerToken()] or POWER_COLOR.MANA)
    rows.power.txt:SetText(cur .. "/" .. mx)
  else
    rows.power.visible = false
  end

  -- 连击点：只有盗贼/德鲁伊
  local cls = ClassToken()
  if cls == "rogue" or cls == "druid" then
    local cp = 0
    if type(GetComboPoints) == "function" then
      local ok, v = pcall(GetComboPoints)
      cp = (ok and tonumber(v)) or 0
    end
    local j
    for j = 1, 5 do
      local on = (j <= cp)
      local p = rows.combo.pips[j]
      local c = on and COMBO_ON or COMBO_OFF
      if p.__on ~= on then
        p.__on = on
        p:SetTexture(c[1], c[2], c[3], 0.95)
      end
    end
    rows.combo.txt:SetText(tostring(cp))
  else
    rows.combo.visible = false
  end

  -- 自己：按百分比变色
  if type(UnitHealth) == "function" then
    local ok1, hp = pcall(UnitHealth, "player")
    local ok2, mx = false, 0
    if type(UnitHealthMax) == "function" then ok2, mx = pcall(UnitHealthMax, "player") end
    hp, mx = tonumber(hp) or 0, tonumber(mx) or 0
    if mx < 1 then mx = 1 end
    local pct = hp / mx
    local col = (pct >= 0.6 and SELF_G) or (pct >= 0.3 and SELF_Y) or SELF_R
    SetPct(rows.self, pct, col)
    rows.self.txt:SetText(hp .. "/" .. mx)
  else
    rows.self.visible = false
  end

  -- 目标：没有目标 / 最大值是 0 时整条不显示
  local hasT, tmax = false, 0
  if type(UnitExists) == "function" then
    local ok, v = pcall(UnitExists, "target")
    hasT = ok and v and true or false
  end
  if hasT and type(UnitHealthMax) == "function" then
    local ok, v = pcall(UnitHealthMax, "target")
    tmax = (ok and tonumber(v)) or 0
  end
  if hasT and tmax > 0 then
    local ok, hp = false, 0
    if type(UnitHealth) == "function" then ok, hp = pcall(UnitHealth, "target") end
    hp = (ok and tonumber(hp)) or 0
    SetPct(rows.target, hp / tmax, TARGET_COL)
    local pct
    if tmax <= 100 then
      pct = math.floor(hp + 0.5)
    else
      pct = math.floor(hp / tmax * 100 + 0.5)
    end
    -- 格式：剩余 / 百分比。客户端对怪物只给百分比时，用 UUI 的精确生命
    -- （UnrealUI.UnitVitalsHealth，和 UUI 目标框/姓名板同一个来源）补剩余值。
    local remaining = nil
    if tmax <= 100 then
      local ui = U.G and U.G("UnrealUI")
      local vitals = type(ui) == "table" and ui.UnitVitalsHealth
      if type(vitals) == "function" then
        local name, level
        local nameFn, levelFn = U.G("UnitName"), U.G("UnitLevel")
        if type(nameFn) == "function" then
          local okN, v = pcall(nameFn, "target")
          if okN then name = v end
        end
        if type(levelFn) == "function" then
          local okL, v = pcall(levelFn, "target")
          if okL then level = tonumber(v) end
        end
        local okV, cur = pcall(vitals, "target", name, level, hp, tmax)
        cur = okV and tonumber(cur) or nil
        if cur then remaining = cur end
      end
    else
      remaining = hp
    end
    if remaining then
      rows.target.txt:SetText(remaining .. "/" .. pct .. "%")
    else
      rows.target.txt:SetText(pct .. "%")
    end
  else
    rows.target.visible = false
  end

  -- 宠物
  local hasP, pmax = false, 0
  if type(UnitExists) == "function" then
    local ok, v = pcall(UnitExists, "pet")
    hasP = ok and v and true or false
  end
  if hasP and type(UnitHealthMax) == "function" then
    local ok, v = pcall(UnitHealthMax, "pet")
    pmax = (ok and tonumber(v)) or 0
  end
  if hasP and pmax > 0 then
    local ok, hp = pcall(UnitHealth, "pet")
    hp = (ok and tonumber(hp)) or 0
    SetPct(rows.pet, hp / pmax, PET_COL)
    rows.pet.txt:SetText(hp .. "/" .. pmax)
  else
    rows.pet.visible = false
  end

  -- 碎片：术士才有，1 秒扫一次背包
  if cls == "warlock" then
    local now = U.Now()
    if now >= shardNext then
      shardNext = now + 1
      shardCount = CountShards()
    end
    if shardCount > 0 then
      SetPct(rows.shard, math.min(1, shardCount / 20), SHARD_COL)
      rows.shard.txt:SetText(shardCount .. "/20")
    else
      rows.shard.visible = false
    end
  else
    rows.shard.visible = false
  end

  UpdateSwingActive()
  SwingPaint()

  U.LayoutRes()
end

function U.ApplyRes()
  if U.DB.resOn == false then
    if bar then bar:Hide() end
    return
  end
  Build()
  -- 仅战斗显示（移动模式里仍然显示，否则没法摆位置）
  if U.DB.resCombatOnly and not U.move then
    local inC = false
    if type(UnitAffectingCombat) == "function" then
      local ok, v = pcall(UnitAffectingCombat, "player")
      inC = ok and v and true or false
    end
    if not inC then
      bar:Hide()
      return
    end
  end
  bar:Show()
  U.UpdateRes()
  ApplyPos()
  if bar.SetAlpha then
    local a = Alpha()
    if a < 0.2 then a = 0.2 elseif a > 1 then a = 1 end
    pcall(bar.SetAlpha, bar, a)
  end
  -- 只有移动模式才吃鼠标，平时不挡住背后的点击
  if bar.EnableMouse then pcall(bar.EnableMouse, bar, U.move and true or false) end
end

function U.ResToggle()
  U.DB.resOn = (U.DB.resOn == false) and true or false
  if U.Save then U.Save() end
  U.ApplyRes()
  if U.Say then U.Say(U.DB.resOn and U.L("资源条：开") or U.L("资源条：关")) end
end

function U.ResMoveChanged()
  pcall(U.ApplyRes)
end

-- 拖动跟手（整框按住拖，松手存档）
U.Tick(function()
  if not pending then return end
  local down = true
  if type(IsMouseButtonDown) == "function" then
    local ok, v = pcall(IsMouseButtonDown, "LeftButton")
    if ok then down = v end
  end
  if not down then
    pending = nil
    local cx, cy = GetPos()
    SetPos(cx or 0, cy or 0, true)
    return
  end
  local gx, gy = CursorSave()
  local nx = pending.cx + (gx - pending.sx)
  local ny = pending.cy + (gy - pending.sy)
  if math.abs(nx - pending.cx) + math.abs(ny - pending.cy) >= DRAG_START then
    -- 顶到屏幕边就停
    if U.ClampCenterOf and bar then nx, ny = U.ClampCenterOf(bar, nx, ny) end
    SetPos(nx, ny, false, false)
  end
end)

U.On("PLAYER_ENTERING_WORLD", function()
  U.Defer("resbars", function() pcall(U.ApplyRes) end)
end)
U.On("PLAYER_REGEN_DISABLED", function() if U.DB.resCombatOnly then pcall(U.ApplyRes) end end)
U.On("PLAYER_REGEN_ENABLED", function() if U.DB.resCombatOnly then pcall(U.ApplyRes) end end)
U.On("BAG_UPDATE", function() shardNext = 0 end)

-- 0.2 秒刷新
U.TickEvery("resbars", 0.2, function()
  if U.DB.resOn == false then return end
  if U.DB.resCombatOnly and not U.move then
    local inC = false
    if type(UnitAffectingCombat) == "function" then
      local ok, v = pcall(UnitAffectingCombat, "player")
      inC = ok and v and true or false
    end
    if not inC then
      if bar and bar:IsShown() then bar:Hide() end
      return
    elseif bar and not bar:IsShown() then
      U.ApplyRes()
    end
  end
  if not bar or not bar:IsShown() then return end
  U.UpdateRes()
end)

local placed = false
U.TickEvery("resbars_place", 0.2, function()
  if placed or not U.ScreenReady() then return end
  placed = true
  if U.TickStop then U.TickStop("resbars_place") end
  if U.DB.resOn ~= false then pcall(U.ApplyRes) end
end)

function U.ResResetPos()
  U.DB.resPos = nil
  ApplyPos()
  if U.Save then U.Save() end
  if U.Say then U.Say(U.L("资源条位置已复位")) end
end

-- 资源条组件开关统一入口。
function U.SetResPart(k, on)
  on = on and true or false
  local function apply(v)
    U.DB.resParts = U.DB.resParts or {}
    U.DB.resParts[k] = v and true or false
    if U.UpdateRes then pcall(U.UpdateRes) end
    if U.Save then pcall(U.Save) end
  end
  apply(on)
  return on
end

-- 面板/诊断用的只读查询：这一行当前用的字号
function U.ResTextSize(k)
  local r = rows and rows[k]
  return r and r.__fsize
end
