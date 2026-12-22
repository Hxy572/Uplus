-- 玩家 Buff 监控（独立窗口）
-- 与 debuff 窗共用「通用」参数（图标大小 / 字号 / 间距 / 每行 / 方向），
-- 自己的参数：开关 bOn、个数 bN、只显示有计时的 bOnlyTimed、位置 bPos。
-- 重点监控窗 UplusPriorityMon 有独立的 pIcon / pFont / pSp / pPerRow / pDir / pPos。
local U = Uplus
if not U then return end
if type(U.TimerCfg) ~= "table" then U.TimerCfg = {} end
local function cfgRootTable() return U.TimerCfg end

local CFG_NAME = "UplusBuffMon"
local MAX_SHOW = 16

local function now()
  return (type(GetTime) == "function") and GetTime() or 0
end

local function cfg()
  local root = cfgRootTable()
  if type(root) ~= "table" then
    root = {}
    U.TimerCfg = root
  end
  if type(root.debuffCfg) ~= "table" then root.debuffCfg = {} end
  return root.debuffCfg
end

local function num(v, d, lo, hi)
  v = tonumber(v) or d
  if v < lo then v = lo elseif v > hi then v = hi end
  return math.floor(v + 0.5)
end

local function opt(k, d, lo, hi)
  local c = cfg()
  if type(c[k]) ~= "number" then c[k] = d end
  c[k] = num(c[k], d, lo, hi)
  return c[k]
end

local function fontPath()
  if type(EVAL_FONT_PATH) == "string" and EVAL_FONT_PATH ~= "" then return EVAL_FONT_PATH end
  return "Fonts\\FRIZQT__.TTF"
end

function UP_BUFF_ENABLED()
  return opt("bOn", 0, 0, 1) == 1
end

function UP_BUFF_CFG_SET(k, v)
  local c = cfg()
  c[k] = num(v, tonumber(c[k]) or 0, -9999, 9999)
  if type(UP_DT_SAVE_CFG) == "function" then pcall(UP_DT_SAVE_CFG) end
  if UP_BUFF_REBUILD then pcall(UP_BUFF_REBUILD) end
  return true
end

local W = { slots = {}, pos = nil, mouseOn = false }
local priorityRebuild
-- 时间过滤后「一次性抑制」：剩余时间超过阈值的 buff 不显示，
-- 之后就算降到阈值以下也不再重新出现，直到这个 buff 消失（再上才重新算）。
W.suppressed = {}

-- 时间过滤阈值（秒），0 = 不过滤；设置会存进 debuffCfg.bTime
function UP_BUFF_TIME_SET(v)
  local n = num(v, 0, 0, 3600)
  local c = cfg()
  c.bTime = n
  W.suppressed = {}
  if type(UP_DT_SAVE_CFG) == "function" then pcall(UP_DT_SAVE_CFG) end
  if UP_BUFF_REBUILD then pcall(UP_BUFF_REBUILD) end
  return n
end

function UP_BUFF_TIME_GET()
  return opt("bTime", 0, 0, 3600)
end

local PERF = { paint = 0, text = 0, tex = 0, scan = 0 }

local function fmtLeft(sec)
  sec = tonumber(sec) or 0
  if sec <= 0 then return "" end
  -- 不到 1 秒时不要四舍五入成 0，等它真正消失再看
  if sec < 1 then return "1" end
  sec = math.floor(sec + 0.5)
  if sec >= 3600 then
    local m = math.floor((sec % 3600) / 60)
    if m == 0 then return string.format("%dh", math.floor(sec / 3600)) end
    return string.format("%dh%02dm", math.floor(sec / 3600), m)
  end
  -- 一分钟以上只显示「1m / 5m / 29m」这种缩写，不倒数秒
  if sec >= 60 then return string.format("%dm", math.floor(sec / 60)) end
  return tostring(sec)
end

local SIM = { expire = 0, list = nil }
local PSIM = { expire = 0, list = nil }

local function simList()
  if not SIM.list then return nil end
  local left = SIM.expire - now()
  if left <= 0 then SIM.list = nil return nil end
  local out = {}
  local i
  for i = 1, table.getn(SIM.list) do
    local it = SIM.list[i]
    out[i] = { tex = it.tex, cnt = 1, left = left }
  end
  return out
end

function UP_BUFF_SIM(sec)
  sec = tonumber(sec) or 10
  if sec <= 0 then SIM.list = nil SIM.expire = 0 return true end
  local src = {
    "Interface\\Icons\\Spell_Holy_PowerWordShield",
    "Interface\\Icons\\Spell_Holy_SealOfWisdom",
    "Interface\\Icons\\Spell_Nature_LightningShield",
    "Interface\\Icons\\Spell_Holy_Renew",
    "Interface\\Icons\\Spell_Shadow_ShadowWard",
  }
  local n = math.max(1, math.min(MAX_SHOW, opt("bN", 8, 1, MAX_SHOW)))
  local list = {}
  local i
  for i = 1, n do
    list[i] = { tex = src[((i - 1) % table.getn(src)) + 1] }
  end
  SIM.list = list
  SIM.expire = now() + sec
  -- 下一次 tick 就会画出来（0.2 秒内），这里不直接调 paint，避免前向引用
  return true
end

function UP_BUFF_SIM_ACTIVE()
  return SIM.list ~= nil and now() < SIM.expire
end

local function prioritySimList()
  if not PSIM.list then return nil end
  local left = PSIM.expire - now()
  if left <= 0 then PSIM.list = nil return nil end
  local out = {}
  local i
  for i = 1, table.getn(PSIM.list) do
    local it = PSIM.list[i]
    out[i] = { tex = it.tex, cnt = 1, left = left }
  end
  return out
end

function UP_BUFF_PRIORITY_SIM(sec)
  sec = tonumber(sec) or 10
  if sec <= 0 then
    PSIM.list = nil
    PSIM.expire = 0
    return true
  end
  local src = {
    "Interface\\Icons\\Spell_Holy_PowerWordShield",
    "Interface\\Icons\\Spell_Holy_SealOfWisdom",
    "Interface\\Icons\\Spell_Nature_LightningShield",
    "Interface\\Icons\\Spell_Holy_Renew",
  }
  local n = math.max(1, math.min(5, opt("pPerRow", 5, 1, 5)))
  local list = {}
  local i
  for i = 1, n do
    list[i] = { tex = src[((i - 1) % table.getn(src)) + 1] }
  end
  PSIM.list = list
  PSIM.expire = now() + sec
  return true
end

function UP_BUFF_PRIORITY_SIM_ACTIVE()
  return PSIM.list ~= nil and now() < PSIM.expire
end

-- ===== 黑白名单 =====
local NAME_CACHE = {}

local function tipName(i)
  local tip = W.tip
  if not tip then
    tip = CreateFrame("GameTooltip", "UplusBuffMonTip", UIParent, "GameTooltipTemplate")
    if tip.SetOwner then pcall(tip.SetOwner, tip, UIParent, "ANCHOR_NONE") end
    if tip.SetAlpha then pcall(tip.SetAlpha, tip, 0) end
    W.tip = tip
  end
  local name
  if tip.SetUnitBuff then
    pcall(tip.ClearLines, tip)
    pcall(tip.SetUnitBuff, tip, "player", i)
    local fs = _G["UplusBuffMonTipTextLeft1"]
    if fs and fs.GetText then
      local ok, v = pcall(U.Method(fs, "GetText"), fs)
      if ok and type(v) == "string" and v ~= "" then name = v end
    end
    if tip.Hide then pcall(tip.Hide, tip) end
  end
  return name
end

local NAME_MISS = {}

function UP_BUFF_NAME(tex, i)
  if type(tex) ~= "string" then return nil end
  if NAME_CACHE[tex] then return NAME_CACHE[tex] end
  if NAME_MISS[tex] then return nil end
  -- tooltip 在这台客户端很贵（还会被画出来），只对没见过的新图标查一次
  local n = tipName(tonumber(i) or 0)
  if n then NAME_CACHE[tex] = n else NAME_MISS[tex] = true end
  return n
end

local function listOf(c, key)
  local t = c[key]
  if type(t) ~= "table" then t = {} c[key] = t end
  return t
end

local function inList(t, name)
  if type(name) ~= "string" then return false end
  local i
  for i = 1, table.getn(t) do
    if t[i] == name then return true end
  end
  return false
end

function UP_BUFF_ADD(kind, name)
  name = tostring(name or "")
  name = string.gsub(name, "^%s+", "")
  name = string.gsub(name, "%s+$", "")
  if name == "" then return false end
  local c = cfg()
  local key = (kind == "black") and "buffBlack" or ((kind == "priority") and "buffPriority" or "buffWhite")
  local t = listOf(c, key)
  if not inList(t, name) then t[table.getn(t) + 1] = name end
  if type(UP_DT_SAVE_CFG) == "function" then pcall(UP_DT_SAVE_CFG) end
  UP_BUFF_REBUILD()
  local label = (kind == "black") and U.L("黑名单") or ((kind == "priority") and U.L("重点名单") or U.L("白名单"))
  if U and U.Say then U.Say(U.L("已加入") .. label .. "：" .. name) end
  return true
end

function UP_BUFF_CLEAR(kind)
  local c = cfg()
  local key = (kind == "black") and "buffBlack" or ((kind == "priority") and "buffPriority" or "buffWhite")
  c[key] = {}
  if type(UP_DT_SAVE_CFG) == "function" then pcall(UP_DT_SAVE_CFG) end
  UP_BUFF_REBUILD()
  return true
end

function UP_BUFF_REMOVE(kind, name)
  local c = cfg()
  local key = (kind == "black") and "buffBlack" or ((kind == "priority") and "buffPriority" or "buffWhite")
  local t = listOf(c, key)
  local out = {}
  local i
  for i = 1, table.getn(t) do
    if t[i] ~= name then out[table.getn(out) + 1] = t[i] end
  end
  c[key] = out
  if type(UP_DT_SAVE_CFG) == "function" then pcall(UP_DT_SAVE_CFG) end
  UP_BUFF_REBUILD()
  return true
end
function UP_BUFF_LISTS()
  local c = cfg()
  local w = listOf(c, "buffWhite")
  local b = listOf(c, "buffBlack")
  local p = listOf(c, "buffPriority")
  return { white = w, black = b, priority = p,
           wN = table.getn(w), bN = table.getn(b), pN = table.getn(p) }
end

-- 手动输入名字的弹窗（手机上直接弹 EditBox）
function UP_BUFF_INPUT(kind)
  local f = W.input
  if not f then
    f = CreateFrame("Frame", "UplusBuffInput", UIParent)
    f:SetWidth(300) f:SetHeight(120)
    pcall(f.SetFrameStrata, f, "DIALOG")
    pcall(f.EnableMouse, f, true)
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 60)
    if f.SetBackdrop then
      pcall(f.SetBackdrop, f, {
        bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = true, tileSize = 16, edgeSize = 12,
        insets = { left = 4, right = 4, top = 4, bottom = 4 },
      })
      pcall(f.SetBackdropColor, f, 0.04, 0.04, 0.06, 0.94)
      pcall(f.SetBackdropBorderColor, f, 0.28, 0.24, 0.16, 1)
    end
    local fs = f:CreateFontString(nil, "OVERLAY")
    if fs.SetFont then pcall(fs.SetFont, fs, fontPath(), 14, "") end
    fs:SetPoint("TOP", f, "TOP", 0, -10)
    fs:SetText(U.L("输入 Buff 名字"))
    f.title = fs
    local eb = CreateFrame("EditBox", "UplusBuffInputBox", f)
    eb:SetWidth(260) eb:SetHeight(26)
    eb:SetPoint("TOP", f, "TOP", 0, -34)
    eb:SetAutoFocus(false)
    if eb.SetFont then pcall(eb.SetFont, eb, fontPath(), 14, "") end
    if eb.SetTextColor then pcall(eb.SetTextColor, eb, 1.00, 0.95, 0.78) end
    if eb.SetHighlightColor then pcall(eb.SetHighlightColor, eb, 1.00, 0.85, 0.40) end
    f.box = eb
    -- 客户端不画 EditBox 自己的文字，单独开一层压过输入框显示
    local ebLayer = CreateFrame("Frame", nil, f)
    pcall(ebLayer.SetPoint, ebLayer, "TOPLEFT", eb, "TOPLEFT", 0, 0)
    pcall(ebLayer.SetPoint, ebLayer, "BOTTOMRIGHT", eb, "BOTTOMRIGHT", 0, 0)
    local lvl = 0
    if f.GetFrameLevel then
      local ok, v = pcall(U.Method(f, "GetFrameLevel"), f)
      if ok and tonumber(v) then lvl = tonumber(v) end
    end
    pcall(ebLayer.SetFrameLevel, ebLayer, lvl + 20)
    pcall(ebLayer.EnableMouse, ebLayer, false)
    eb.textLayer = ebLayer
    local ebText = ebLayer:CreateFontString(nil, "OVERLAY")
    if ebText.SetFont then pcall(ebText.SetFont, ebText, fontPath(), 14, "") end
    pcall(ebText.SetPoint, ebText, "LEFT", eb, "LEFT", 6, 0)
    if ebText.SetJustifyH then pcall(ebText.SetJustifyH, ebText, "LEFT") end
    if ebText.SetTextColor then pcall(ebText.SetTextColor, ebText, 1.00, 0.95, 0.78) end
    eb.textOverlay = ebText
    local lastEbText
    local function syncEbText()
      local t = ""
      if eb.GetText then
        local o, v = pcall(U.Method(eb, "GetText"), eb)
        if o and type(v) == "string" then t = v end
      end
      if ebText.SetText and t ~= lastEbText then
        lastEbText = t
        pcall(ebText.SetText, ebText, t)
      end
    end
    if eb.SetScript then
      eb:SetScript("OnTextChanged", function() syncEbText() end)
    end
    if ebLayer.SetScript then
      local acc = 0
      ebLayer:SetScript("OnUpdate", function(elapsed)
        acc = acc + (tonumber(elapsed) or 0)
        if acc < 0.05 then return end
        acc = 0
        if eb.IsShown then
          local ok, v = pcall(U.Method(eb, "IsShown"), eb)
          if ok and not v then return end
        end
        syncEbText()
      end)
    end
    syncEbText()
    local ok = CreateFrame("Button", nil, f)
    ok:SetWidth(90) ok:SetHeight(26)
    ok:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 20, 12)
    local okfs = ok:CreateFontString(nil, "OVERLAY")
    if okfs.SetFont then pcall(okfs.SetFont, okfs, fontPath(), 14, "") end
    okfs:SetPoint("CENTER", ok, "CENTER", 0, 0)
    okfs:SetText(U.L("添加"))
    local cancel = CreateFrame("Button", nil, f)
    cancel:SetWidth(90) cancel:SetHeight(26)
    cancel:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -20, 12)
    local cfs = cancel:CreateFontString(nil, "OVERLAY")
    if cfs.SetFont then pcall(cfs.SetFont, cfs, fontPath(), 14, "") end
    cfs:SetPoint("CENTER", cancel, "CENTER", 0, 0)
    cfs:SetText(U.L("取消"))
    ok:SetScript("OnClick", function()
      local v
      if f.box and f.box.GetText then local o, t = pcall(U.Method(f.box, "GetText"), f.box) if o then v = t end end
      UP_BUFF_ADD(f.kind, v)
      if f.box and f.box.SetText then pcall(f.box.SetText, f.box, "") end
      f:Hide()
      if U.OpenConfig then end
    end)
    cancel:SetScript("OnClick", function() f:Hide() end)
    W.input = f
  end
  f.kind = (kind == "black") and "black" or ((kind == "priority") and "priority" or "white")
  f.title:SetText((f.kind == "black") and U.L("输入要排除的 Buff 名字") or
                  ((f.kind == "priority") and U.L("输入要重点监控的 Buff 名字") or U.L("输入要监视的 Buff 名字")))
  f:Show()
  if f.box and f.box.SetFocus then pcall(f.box.SetFocus, f.box) end
  return f
end

-- 从 buff tooltip 里读剩余时间（客户端自己的显示，跟右上角一致）
local TIME_CACHE = {}

local function parseDur(text)
  if type(text) ~= "string" or text == "" then return nil end
  local total = 0
  local h = string.match(text, U.L("(%d+)%s*小时"))
  local m = string.match(text, U.L("(%d+)%s*分"))
  local s2 = string.match(text, U.L("(%d+)%s*秒"))
  if h then total = total + tonumber(h) * 3600 end
  if m then total = total + tonumber(m) * 60 end
  if s2 then total = total + tonumber(s2) end
  if total > 0 then return total end
  return nil
end

local function tooltipLeft(i, tex)
  if type(tex) ~= "string" then return nil end
  local t = now()
  local cached = TIME_CACHE[tex]
  if cached and (t - cached.at) < 1 then return cached.left end
  local tip = W.tip
  if not tip then
    tip = CreateFrame("GameTooltip", "UplusBuffMonTip", UIParent, "GameTooltipTemplate")
    if tip.SetOwner then pcall(tip.SetOwner, tip, UIParent, "ANCHOR_NONE") end
    if tip.SetAlpha then pcall(tip.SetAlpha, tip, 0) end
    W.tip = tip
  end
  local left
  if tip.SetUnitBuff then
    pcall(tip.ClearLines, tip)
    local okS = pcall(tip.SetUnitBuff, tip, "player", i)
    if okS then
      local n = 0
      local okN, v = pcall(tip.NumLines, tip)
      if okN and tonumber(v) then n = tonumber(v) end
      local k
      for k = 1, math.min(n, 12) do
        local fs = _G["UplusBuffMonTipTextLeft" .. k]
        if fs and fs.GetText then
          local okT, txt = pcall(U.Method(fs, "GetText"), fs)
          if okT then
            local d = parseDur(txt)
            if d then left = d break end
          end
        end
      end
    end
    if tip.Hide then pcall(tip.Hide, tip) end
  end
  TIME_CACHE[tex] = { left = left, at = t }
  return left
end

-- 客户端不给剩余时间时，用「buff 名字 + 标准时长」自己算：
-- 第一次看到这个图标时记时间，之后 left = 时长 - 经过秒数；到 0 还挂着就当作重新上过。
local SEEN = {}

local function tableDur(name)
  if type(name) ~= "string" or name == "" then return nil end
  if type(UP_DEBUFF_DUR_OF) == "function" then
    local ok, d = pcall(UP_DEBUFF_DUR_OF, name)
    if ok and tonumber(d) and tonumber(d) > 0 then return tonumber(d) end
  end
  local db = rawget(_G, "UP_SPELL_DUR")
  if type(db) == "table" then
    local v = tonumber(db[name])
    if v and v > 0 then return v end
  end
  return nil
end

local function trackedLeft(tex, name)
  local dur = tableDur(name)
  if not dur then return nil end
  local t = now()
  local rec = SEEN[tex]
  if not rec or (t - rec.at) > dur + 2 then
    SEEN[tex] = { at = t }
    return dur
  end
  local passed = t - rec.at
  if passed >= dur then
    -- 时间到了还挂着：当作刚重新上过
    rec.at = t
    return dur
  end
  return dur - passed
end

-- 剩余秒归一：<=0 当没有倒计时；特别大的按毫秒算
local function normLeft(v)
  v = tonumber(v)
  if not v or v <= 0 then return nil end
  if v > 10000 then v = v / 1000 end
  if v <= 0 then return nil end
  return v
end

-- 吃饭喝水的 buff 不放进监控窗
local FOOD_DRINK_BUFF = {
  [U.L("进食")] = true, [U.L("饮水")] = true, [U.L("饱食")] = true, [U.L("充分进食")] = true,
  ["Food"] = true, ["Drink"] = true, ["Well Fed"] = true,
}
local function isFoodDrinkBuff(name)
  return type(name) == "string" and FOOD_DRINK_BUFF[name] == true
end

local function buffList(priorityOnly)
  if not priorityOnly then
    local sim = simList()
    if sim then return sim end
  end
  PERF.scan = PERF.scan + 1
  local out = {}
  local i, n = 1, 0
  local onlyTimed = opt("bOnlyTimed", 1, 0, 1) == 1
  local onlyMine = opt("bOnlyMine", 1, 0, 1) == 1
  local slotsWanted = opt("bN", 8, 1, MAX_SHOW)
  -- 时间过滤阈值（秒）：0 = 不过滤。剩余超过它的不显示，并且之后一直不显示
  local timeFilter = opt("bTime", 0, 0, 3600)
  local present = {}
  local suppressed = W.suppressed
  -- 名单只取一次；都为空时完全不查名字（不碰 tooltip，省帧）
  local L = UP_BUFF_LISTS()
  local P = L.priority or {}
  local pN = tonumber(L.pN) or 0
  if priorityOnly and pN == 0 then return out end
  local needName = ((tonumber(L.wN) or 0) > 0) or ((tonumber(L.bN) or 0) > 0) or
                   pN > 0 or priorityOnly
  local maxN = priorityOnly and MAX_SHOW or (slotsWanted * 4)
  while i and n < maxN do
    -- 优先用 UnitAura（UUI 就是这么取的）：直接给 名字/图标/层数/时长/到期时间
    local aName, aTex, aCnt, aDur, aExp, aCaster
    if type(UnitAura) == "function" then
      -- 第 8 个返回值是 unitCaster，用来筛「只显示自己施放的」
      local oka, name, _, texture2, count, _dt, duration, expires, acaster = pcall(UnitAura, "player", i, "HELPFUL")
      if oka and type(name) == "string" and name ~= "" and type(texture2) == "string" and texture2 ~= "" then
        aName, aTex = name, texture2
        aCnt = tonumber(count) or 0
        aDur = tonumber(duration) or 0
        aExp = tonumber(expires) or 0
        aCaster = acaster
      end
    end
    local ok, tex, cnt, bIdx, e1, e2
    if aTex then
      ok, tex, cnt, bIdx, e1, e2 = true, aTex, aCnt, nil, aExp, aDur
    else
      ok, tex, cnt, bIdx, e1, e2 = pcall(UnitBuff, "player", i)
    end
    if not ok or tex == nil then break end
    -- 这个客户端的 GetPlayerBuffTimeLeft 要的是「buff 序号」（UnitBuff 的第 3 个返回值），
    -- 直接塞枚举下标会拿到别的 buff 的时间（表现就是 4 秒一循环 / 有的 buff 永远没时间）。
    -- 取剩余秒，挨个试这台客户端可能的口径（实测每种都只在部分 buff 上有效）：
    --   a) 枚举下标
    --   b) UnitBuff 的序号（有的话）
    --   c) GetPlayerBuff(下标) 返回的真实 buff 序号
    --   d) buff tooltip 上客户端自己画的时长
    local left
    if aDur and aDur > 0 and aExp and aExp > 0 then
      local rem = aExp - now()
      if rem > 0 and rem <= aDur + 1 then left = rem end
    end
    -- UnitAura 明确说「没有时长」的（骑乘、潜行这类）就不要自己编一个：
    -- 否则会拿名字去时长表里凑一个，骑马也开始倒计时
    local noTimer = (aTex ~= nil) and ((not aDur) or aDur <= 0)
    if type(GetPlayerBuffTimeLeft) == "function" and not left and not noTimer then
      local ok1, v1 = pcall(GetPlayerBuffTimeLeft, i)
      if ok1 then left = normLeft(v1) end
      if not left and tonumber(bIdx) then
        local ok2, v2 = pcall(GetPlayerBuffTimeLeft, tonumber(bIdx))
        if ok2 then left = normLeft(v2) end
      end
      if not left and type(GetPlayerBuff) == "function" then
        local okb, realIdx = pcall(GetPlayerBuff, i)
        local ri = okb and tonumber(realIdx)
        if ri and ri >= 0 then
          local ok3, v3 = pcall(GetPlayerBuffTimeLeft, ri)
          if ok3 then left = normLeft(v3) end
        end
      end
    end
    if not left and not noTimer then left = tooltipLeft(i, tex) end
    if not left and not noTimer then
      -- 最后一道：名字 + 标准时长自己算
      local nm2 = UP_BUFF_NAME(tex, i)
      if nm2 then left = trackedLeft(tex, nm2) end
    end
    if not left then
      -- 退回到期时间戳（第 4/5 个返回值可能是 expirationTime）
      local cand = { e1, e2 }
      local j
      for j = 1, table.getn(cand) do
        local v = tonumber(cand[j])
        if v and v > 0 then
          local rem = (v > 1000000) and (v - now()) or v
          if rem > 0 then left = rem end
          break
        end
      end
    end
    local nm, blacked, whitelistOnly, isPriority
    if needName then
      nm = aName or UP_BUFF_NAME(tex, i)
      blacked = inList(L.black, nm)
      whitelistOnly = (L.wN > 0) and (not inList(L.white, nm))
      isPriority = (pN > 0) and inList(P, nm) or false
    end
    local foodDrink = isFoodDrinkBuff(aName) or isFoodDrinkBuff(nm)
    -- 潜行 / 隐身这类「开关型」buff 会让图标忽隐忽现，直接排除
    local isStealth = type(tex) == "string" and (string.find(tex, "[Ss]tealth") or string.find(tex, "[Ss]neak") or string.find(tex, "[Vv]anish"))
    -- 只显示自己施放的：UnitAura 的 unitCaster 不是 player 就跳过；拿不到施法者时不过滤（宁可多显示）
    local mine = (not onlyMine) or (aCaster == nil) or (aCaster == "player")
    -- 只有真的在走倒计时的才占位（永久 buff / 读不到时间的不显示）
    -- 时间过滤：先看这一刻是否超阈值，超了就拉进抑制表；被抑制过的当天不再显示
    local key = (type(aName) == "string" and aName ~= "") and aName or tex
    if priorityOnly then
      -- 重点监控：只认名单，不受黑白名单、只显示自己、时间过滤影响
      if isPriority and not foodDrink and tex and (not onlyTimed or (left and left > 0)) then
        n = n + 1
        out[n] = { tex = tex, left = left or 0, cnt = tonumber(cnt) or 0, idx = i, name = nm }
      end
    else
      if timeFilter > 0 and left and left > timeFilter then
        suppressed[key] = true
      end
      local blockedByTime = (timeFilter > 0) and (type(key) == "string") and suppressed[key] or false
      if type(key) == "string" then present[key] = true end
      if tex and mine and not isStealth and not foodDrink and not blacked and not whitelistOnly and not isPriority
          and not blockedByTime and (not onlyTimed or (left and left > 0)) then
        n = n + 1
        out[n] = { tex = tex, left = left or 0, cnt = tonumber(cnt) or 0, idx = i }
      end
    end
    i = i + 1
    if i > 40 then break end
  end
  -- buff 已经没了就丢掉抑制记录，下次重新上时不带旧账
  if not priorityOnly and timeFilter > 0 then
    local k
    for k in pairs(suppressed) do
      if not present[k] then suppressed[k] = nil end
    end
  end
  table.sort(out, function(a, b) return a.left < b.left end)
  return out
end

local function applyPos()
  local f = W.frame
  if not f then return end
  local c = cfg()
  local p = c.bPos
  if type(p) ~= "table" then
    p = { x = 0, y = 0 }
    c.bPos = p
  end
  W.pos = { x = math.floor((tonumber(p.x) or 0) + 0.5), y = math.floor((tonumber(p.y) or 0) + 0.5) }
  f:ClearAllPoints()
  f:SetPoint("CENTER", UIParent, "CENTER", W.pos.x, W.pos.y)
end

local function layout(visCount)
  local f = W.frame
  if not f then return end
  local size = opt("bIcon", 32, 32, 64)   -- 每格复用这几个值，别在循环里反复读配置
  local gap = opt("bSp", 4, 0, 16)
  local perRow = opt("bPerRow", 8, 1, 8)
  local dir = opt("bDir", 1, 1, 2)
  local fontPx = math.max(7, math.min(32, opt("bFont", math.max(7, math.floor(size * 0.42)), 7, 32)))
  -- 固定按配置的容量网格从左上开始排，数量少了也不整体居中
  local cap = math.max(1, math.min(opt("bN", 8, 1, MAX_SHOW), MAX_SHOW))
  local capCols = math.min(cap, perRow)
  local capRows = math.ceil(cap / perRow)
  local i
  for i = 1, MAX_SHOW do
    local s = W.slots[i]
    if s then
      local col = (i - 1) % perRow
      local row = math.floor((i - 1) / perRow)
      local step = size + gap
      local colsW = (capCols - 1) * step
      local rowsH = (capRows - 1) * step
      local x = col * step - colsW / 2
      local y = (dir == 2) and (row * step - rowsH / 2) or (-row * step + rowsH / 2)
      pcall(s.frame.ClearAllPoints, s.frame)
      pcall(s.frame.SetPoint, s.frame, "CENTER", f, "CENTER", x, y)
      pcall(s.frame.SetWidth, s.frame, size)
      pcall(s.frame.SetHeight, s.frame, size)
      pcall(s.tex.SetPoint, s.tex, "TOPLEFT", s.frame, "TOPLEFT", 3, -3)
      pcall(s.tex.SetPoint, s.tex, "BOTTOMRIGHT", s.frame, "BOTTOMRIGHT", -3, 3)
      local fs = fontPx
      if s.font and s.font.SetFont then pcall(s.font.SetFont, s.font, fontPath(), fs, "OUTLINE") end
      -- 格子本身不吃鼠标，事件交给整块框体
      if s.frame.EnableMouse then pcall(s.frame.EnableMouse, s.frame, false) end
    end
  end
  -- 框体跟容量网格一样大：点任何空白处都能拖
  local wd = capCols * (size + gap)
  local hd = capRows * (size + gap)
  pcall(f.SetWidth, f, math.max(16, wd))
  pcall(f.SetHeight, f, math.max(16, hd))
end

local function makeSlot(w, prefix, i)
  local f = w.frame
  local s = CreateFrame("Frame", prefix .. "Slot" .. i, f)
  s:SetWidth(26) s:SetHeight(26)
  local tex = s:CreateTexture(nil, "ARTWORK")
  tex:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark")
  pcall(tex.SetTexCoord, tex, 0.08, 0.92, 0.08, 0.92)
  tex:SetPoint("TOPLEFT", s, "TOPLEFT", 3, -3)
  tex:SetPoint("BOTTOMRIGHT", s, "BOTTOMRIGHT", -3, 3)
  local border = s:CreateTexture(nil, "BACKGROUND")
  border:SetTexture("Interface\\Buttons\\UI-Quickslot2")
  border:SetPoint("TOPLEFT", s, "TOPLEFT", 0, 0)
  border:SetPoint("BOTTOMRIGHT", s, "BOTTOMRIGHT", 0, 0)
  local fs = s:CreateFontString(nil, "OVERLAY")
  if fs.SetFont then pcall(fs.SetFont, fs, fontPath(), 10, "OUTLINE") end
  -- 计时文字压在图标正中央，白色（跟客户端自带的冷却数字一个位置）
  fs:SetPoint("CENTER", s, "CENTER", 0, 0)
  fs:SetJustifyH("CENTER")
  if fs.SetTextColor then pcall(fs.SetTextColor, fs, 1, 1, 1) end
  fs:SetText("")
  s:Hide()
  w.slots[i] = { frame = s, tex = tex, font = fs }
end

local function paint()
  local f = W.frame
  if not f then return end
  if not UP_BUFF_ENABLED() then
    if W.mouseOn then W.mouseOn = false pcall(f.EnableMouse, f, false) end
    f:Hide()
    return
  end
  if not W.ready then return end
  -- 「只在战斗中显示」：脱战时整窗隐藏（模拟预览不受影响）
  if (opt("bCombatOnly", 0, 0, 1) == 1) and (SIM.list == nil) then
    local inCombat = false
    if type(UnitAffectingCombat) == "function" then
      local okc, v = pcall(UnitAffectingCombat, "player")
      if okc then inCombat = v and true or false end
    end
    if not inCombat then
      if W.mouseOn then W.mouseOn = false pcall(f.EnableMouse, f, false) end
      if f:IsShown() then f:Hide() end
      return
    end
  end
  local list = buffList()
  local total = opt("bN", 8, 1, MAX_SHOW)
  local visCount = math.min(table.getn(list), total)
  if visCount < 1 then visCount = 1 end
  if W.lastVis ~= visCount then
    W.lastVis = visCount
    layout(visCount)
  end
  local i
  for i = 1, MAX_SHOW do
    local s = W.slots[i]
    if s then
      local it = list[i]
      if it and i <= total and (it.left or 0) > 0 then
        -- 图标没换就不要 SetTexture（这客户端 SetTexture 会重置 TexCoord，很贵）
        if s.lastTex ~= it.tex then
          s.tex:SetTexture(it.tex)
          pcall(s.tex.SetTexCoord, s.tex, 0.08, 0.92, 0.08, 0.92)
          s.lastTex = it.tex
          PERF.tex = PERF.tex + 1
        end
        -- 秒数文字每秒才变一次，变了才 SetText
        local t = fmtLeft(it.left or 0)
        if it.cnt and it.cnt > 1 then t = t .. "x" .. it.cnt end
        if s.lastText ~= t then
          s.font:SetText(t)
          s.lastText = t
          PERF.text = PERF.text + 1
        end
        if not s.frame:IsShown() then s.frame:Show() end
      else
        if s.frame:IsShown() then
          s.frame:Hide()
          s.lastTex = nil
          s.lastText = nil
        end
      end
    end
  end
  PERF.paint = PERF.paint + 1
  if not f:IsShown() then f:Show() end
  -- 只有模拟时接鼠标；平时完全不挡点击
  local wantMouse = (SIM.list ~= nil)
  if wantMouse ~= W.mouseOn then
    W.mouseOn = wantMouse
    pcall(f.EnableMouse, f, wantMouse)
  end
end

function UP_BUFF_REBUILD()
  if not W.frame then return end
  W.lastVis = nil
  layout()
  paint()
  if priorityRebuild then pcall(priorityRebuild) end
end

function UP_BUFF_SET(on)
  local c = cfg()
  c.bOn = on and 1 or 0
  if type(UP_DT_SAVE_CFG) == "function" then pcall(UP_DT_SAVE_CFG) end
  UP_BUFF_REBUILD()
  if not on and W.frame then W.frame:Hide() end
  return true
end

-- 位置微调（面板上的 X/Y 偏移），和拖动写同一份 bPos
function UP_BUFF_MOVE(dx, dy)
  local c = cfg()
  local p = c.bPos
  if type(p) ~= "table" then p = { x = 0, y = 0 } end
  p.x = math.floor(math.max(-2000, math.min(2000, (tonumber(p.x) or 0) + (tonumber(dx) or 0))) + 0.5)
  p.y = math.floor(math.max(-2000, math.min(2000, (tonumber(p.y) or 0) + (tonumber(dy) or 0))) + 0.5)
  c.bPos = p
  applyPos()
  UP_BUFF_POS_SAVE()
  return p.x, p.y
end
function UP_BUFF_POS() local c = cfg() local p = c.bPos or { x = 0, y = 0 } return math.floor((tonumber(p.x) or 0) + 0.5), math.floor((tonumber(p.y) or 0) + 0.5) end
function UP_BUFF_POS_SAVE()
  local c = cfg()
  if W.pos then c.bPos = { x = math.floor(W.pos.x + 0.5), y = math.floor(W.pos.y + 0.5) } end
  if type(UP_DT_SAVE_CFG) == "function" then pcall(UP_DT_SAVE_CFG) end
end

local function build()
  if W.frame then return end
  local f = CreateFrame("Frame", CFG_NAME, UIParent)
  f:SetWidth(120) f:SetHeight(40)
  pcall(f.SetFrameStrata, f, "MEDIUM")
  pcall(f.SetFrameLevel, f, 40)
  pcall(f.EnableMouse, f, false)   -- 平时不接鼠标，完全不挡点击
  f:SetScript("OnMouseDown", function()
    if not SIM.list then return end
    local cx, cy = GetCursorPosition()
    local sc = 1
    if UIParent and UIParent.GetEffectiveScale then
      local ok, v = pcall(U.Method(UIParent, "GetEffectiveScale"), UIParent)
      if ok and tonumber(v) and tonumber(v) > 0 then sc = tonumber(v) end
    end
    W.drag = { sx = cx / sc, sy = cy / sc, bx = W.pos.x, by = W.pos.y }
  end)
  f:SetScript("OnMouseUp", function()
    if W.drag then
      W.drag = nil
      UP_BUFF_POS_SAVE()
    end
  end)
  f:SetScript("OnUpdate", function()
    local d = W.drag
    if not d then return end
    local cx, cy = GetCursorPosition()
    local sc = 1
    if UIParent and UIParent.GetEffectiveScale then
      local ok, v = pcall(U.Method(UIParent, "GetEffectiveScale"), UIParent)
      if ok and tonumber(v) and tonumber(v) > 0 then sc = tonumber(v) end
    end
    W.pos.x = math.floor(d.bx + (cx / sc - d.sx) + 0.5)
    W.pos.y = math.floor(d.by + (cy / sc - d.sy) + 0.5)
    f:ClearAllPoints()
    f:SetPoint("CENTER", UIParent, "CENTER", W.pos.x, W.pos.y)
  end)
  W.frame = f
  local i
  for i = 1, MAX_SHOW do makeSlot(W, CFG_NAME, i) end
  W.ready = true
  applyPos()
  layout()
  if not UP_BUFF_ENABLED() then f:Hide() end
end

build()
applyPos()
if U.TickEvery then
  U.TickEvery("buffmon", 0.2, paint)
else
  U.Tick(paint)
end

-- ===== 重点监控窗：独立框体，只显示重点名单里的 buff =====
local PRIORITY_NAME = "UplusPriorityMon"
local PW = { slots = {}, pos = nil }

local function priorityApplyPos()
  local f = PW.frame
  if not f then return end
  local c = cfg()
  local p = c.pPos
  if type(p) ~= "table" then
    p = { x = 0, y = 90 }
    c.pPos = p
  end
  PW.pos = { x = math.floor((tonumber(p.x) or 0) + 0.5),
             y = math.floor((tonumber(p.y) or 0) + 0.5) }
  f:ClearAllPoints()
  f:SetPoint("CENTER", UIParent, "CENTER", PW.pos.x, PW.pos.y)
end

local function priorityLayout(visCount)
  local f = PW.frame
  if not f then return end
  local size = opt("pIcon", 32, 32, 64)
  local gap = opt("pSp", 4, 0, 16)
  local perRow = 5
  local dir = 1
  local fontPx = math.max(7, math.min(32, opt("pFont", 12, 7, 32)))
  -- pPerRow 现在表示「一共显示几个图标」（1~5），固定单行左对齐
  local cap = math.max(1, math.min(5, opt("pPerRow", 5, 1, 5)))
  local capCols = cap
  local capRows = 1
  local i
  for i = 1, MAX_SHOW do
    local s = PW.slots[i]
    if s then
      local col = (i - 1) % perRow
      local row = math.floor((i - 1) / perRow)
      local step = size + gap
      local colsW = (capCols - 1) * step
      local rowsH = (capRows - 1) * step
      local x = col * step - colsW / 2
      local y = (dir == 2) and (row * step - rowsH / 2) or (-row * step + rowsH / 2)
      pcall(s.frame.ClearAllPoints, s.frame)
      pcall(s.frame.SetPoint, s.frame, "CENTER", f, "CENTER", x, y)
      pcall(s.frame.SetWidth, s.frame, size)
      pcall(s.frame.SetHeight, s.frame, size)
      pcall(s.tex.SetPoint, s.tex, "TOPLEFT", s.frame, "TOPLEFT", 3, -3)
      pcall(s.tex.SetPoint, s.tex, "BOTTOMRIGHT", s.frame, "BOTTOMRIGHT", -3, 3)
      if s.font and s.font.SetFont then pcall(s.font.SetFont, s.font, fontPath(), fontPx, "OUTLINE") end
      if s.frame.EnableMouse then pcall(s.frame.EnableMouse, s.frame, false) end
    end
  end
  local wd = capCols * (size + gap)
  local hd = capRows * (size + gap)
  pcall(f.SetWidth, f, math.max(16, wd))
  pcall(f.SetHeight, f, math.max(16, hd))
end

local function priorityPaint()
  local f = PW.frame
  if not f then return end
  if not PW.ready then return end
  if opt("pOn", 1, 0, 1) == 0 then
    if f:IsShown() then f:Hide() end
    return
  end
  local list = prioritySimList()
  local simActive = (list ~= nil)
  -- 重点窗的「只在战斗中显示」：脱战隐藏（模拟预览不受影响）
  if (opt("pCombatOnly", 0, 0, 1) == 1) and not simActive then
    local inCombat = false
    if type(UnitAffectingCombat) == "function" then
      local okc, v = pcall(UnitAffectingCombat, "player")
      if okc then inCombat = v and true or false end
    end
    if not inCombat then
      if PW.mouseOn then PW.mouseOn = false pcall(f.EnableMouse, f, false) end
      if f:IsShown() then f:Hide() end
      return
    end
  end
  if not list then
    local L = UP_BUFF_LISTS()
    if (tonumber(L.pN) or 0) == 0 then
      if f:IsShown() then f:Hide() end
      return
    end
    list = buffList(true)
  end
  local showN = math.max(1, math.min(5, opt("pPerRow", 5, 1, 5)))
  local visCount = math.min(table.getn(list), showN, MAX_SHOW)
  if visCount < 1 then
    if f:IsShown() then f:Hide() end
    return
  end
  if PW.lastVis ~= visCount then
    PW.lastVis = visCount
    priorityLayout(visCount)
  end
  local onlyTimed = opt("bOnlyTimed", 1, 0, 1) == 1
  local i
  for i = 1, MAX_SHOW do
    local s = PW.slots[i]
    if s then
      local it = (i <= visCount) and list[i] or nil
      if it and (it.left or 0) > 0 then
        if s.lastTex ~= it.tex then
          s.tex:SetTexture(it.tex)
          pcall(s.tex.SetTexCoord, s.tex, 0.08, 0.92, 0.08, 0.92)
          s.lastTex = it.tex
          PERF.tex = PERF.tex + 1
        end
        local t = fmtLeft(it.left or 0)
        if it.cnt and it.cnt > 1 then t = t .. "x" .. it.cnt end
        if s.lastText ~= t then
          s.font:SetText(t)
          s.lastText = t
          PERF.text = PERF.text + 1
        end
        if not s.frame:IsShown() then s.frame:Show() end
      elseif s.frame:IsShown() then
        s.frame:Hide()
        s.lastTex = nil
        s.lastText = nil
      end
    end
  end
  PERF.paint = PERF.paint + 1
  if not f:IsShown() then f:Show() end
  local wantMouse = simActive
  if not wantMouse then PW.drag = nil end
  if PW.mouseOn ~= wantMouse then
    PW.mouseOn = wantMouse
    pcall(f.EnableMouse, f, wantMouse)
  end
end

local function priorityBuild()
  if PW.frame then return end
  local f = CreateFrame("Frame", PRIORITY_NAME, UIParent)
  f:SetWidth(120) f:SetHeight(40)
  pcall(f.SetFrameStrata, f, "MEDIUM")
  pcall(f.SetFrameLevel, f, 41)
  pcall(f.EnableMouse, f, false)
  f:SetScript("OnMouseDown", function()
    if not prioritySimList() then return end
    local cx, cy = GetCursorPosition()
    local sc = 1
    if UIParent and UIParent.GetEffectiveScale then
      local ok, v = pcall(U.Method(UIParent, "GetEffectiveScale"), UIParent)
      if ok and tonumber(v) and tonumber(v) > 0 then sc = tonumber(v) end
    end
    PW.drag = { sx = cx / sc, sy = cy / sc,
                bx = (PW.pos and PW.pos.x) or 0, by = (PW.pos and PW.pos.y) or 90 }
  end)
  f:SetScript("OnMouseUp", function()
    if PW.drag then
      PW.drag = nil
      UP_BUFF_PRIORITY_POS_SAVE()
    end
  end)
  f:SetScript("OnUpdate", function()
    local d = PW.drag
    if not d then return end
    if not prioritySimList() then PW.drag = nil return end
    local cx, cy = GetCursorPosition()
    local sc = 1
    if UIParent and UIParent.GetEffectiveScale then
      local ok, v = pcall(U.Method(UIParent, "GetEffectiveScale"), UIParent)
      if ok and tonumber(v) and tonumber(v) > 0 then sc = tonumber(v) end
    end
    PW.pos = PW.pos or { x = 0, y = 90 }
    PW.pos.x = math.floor(d.bx + (cx / sc - d.sx) + 0.5)
    PW.pos.y = math.floor(d.by + (cy / sc - d.sy) + 0.5)
    f:ClearAllPoints()
    f:SetPoint("CENTER", UIParent, "CENTER", PW.pos.x, PW.pos.y)
  end)
  PW.frame = f
  local i
  for i = 1, MAX_SHOW do makeSlot(PW, PRIORITY_NAME, i) end
  PW.ready = true
  priorityApplyPos()
  priorityLayout()
  f:Hide()
end

priorityBuild()
priorityRebuild = function()
  if not PW.frame then return end
  PW.lastVis = nil
  priorityLayout()
  priorityPaint()
end
if U.TickEvery then
  U.TickEvery("buffprio", 0.2, priorityPaint)
else
  U.Tick(priorityPaint)
end

function UP_BUFF_PRIORITY_STATE()
  local out = { on = (opt("pOn", 1, 0, 1) == 1) and 1 or 0, shown = {} }
  if not PW.frame then return out end
  out.visible = PW.frame:IsShown() and true or false
  local i
  for i = 1, MAX_SHOW do
    local s = PW.slots[i]
    if s and s.frame:IsShown() then
      local t = ""
      if s.font and s.font.GetText then
        local okv, v = pcall(U.Method(s.font, "GetText"), s.font)
        if okv and v then t = v end
      end
      table.insert(out.shown, t)
    end
  end
  return out
end

function UP_BUFF_PRIORITY_ENABLED()
  return opt("pOn", 1, 0, 1) == 1
end

function UP_BUFF_PRIORITY_COMBATONLY()
  return (opt("pCombatOnly", 0, 0, 1) == 1) and true or false
end

function UP_BUFF_PRIORITY_MOVE(dx, dy)
  local c = cfg()
  local p = c.pPos
  if type(p) ~= "table" then p = { x = 0, y = 90 } end
  p.x = math.floor(math.max(-2000, math.min(2000, (tonumber(p.x) or 0) + (tonumber(dx) or 0))) + 0.5)
  p.y = math.floor(math.max(-2000, math.min(2000, (tonumber(p.y) or 0) + (tonumber(dy) or 0))) + 0.5)
  c.pPos = p
  priorityApplyPos()
  UP_BUFF_PRIORITY_POS_SAVE()
  return p.x, p.y
end

function UP_BUFF_PRIORITY_POS()
  local c = cfg()
  local p = c.pPos or { x = 0, y = 90 }
  return math.floor((tonumber(p.x) or 0) + 0.5), math.floor((tonumber(p.y) or 0) + 0.5)
end

function UP_BUFF_PRIORITY_POS_SAVE()
  local c = cfg()
  if PW.pos then
    c.pPos = { x = math.floor(PW.pos.x + 0.5), y = math.floor(PW.pos.y + 0.5) }
  end
  if type(UP_DT_SAVE_CFG) == "function" then pcall(UP_DT_SAVE_CFG) end
end

function UP_BUFF_PRIORITY_GEOM()
  if not PW.frame then return {} end
  local okw, w = pcall(U.Method(PW.frame, "GetWidth"), PW.frame)
  local okh, h = pcall(U.Method(PW.frame, "GetHeight"), PW.frame)
  return { w = okw and w or 0, h = okh and h or 0 }
end

-- 状态查询（测试/诊断用）：当前显示哪几个 buff、剩余多少秒
function UP_BUFF_STATE()
local out = { on = UP_BUFF_ENABLED() and 1 or 0, shown = {} }
if not W.frame then return out end
out.visible = W.frame:IsShown() and true or false
local i
for i = 1, MAX_SHOW do
  local s = W.slots[i]
  if s and s.frame:IsShown() then
    local t = ""
    if s.font and s.font.GetText then
      local okv, v = pcall(U.Method(s.font, "GetText"), s.font)
      if okv and v then t = v end
    end
    table.insert(out.shown, t)
  end
end
return out
end
-- /up buffdiag：逐条打印当前扫到的 buff（潜行/非潜行各跑一次对比）
function UP_BUFF_DIAG()
  local say = function(m) if U and U.Say then U.Say(m) else DEFAULT_CHAT_FRAME:AddMessage(m) end end
  say(U.L("|cffd9a441Buff 诊断|r 启用=") .. tostring(UP_BUFF_ENABLED()) ..
      U.L("  显示中=") .. (W.frame and W.frame:IsShown() and U.L("是") or U.L("否")))
  local i
  for i = 1, 24 do
    local ok, tex, cnt, bIdx = pcall(UnitBuff, "player", i)
    if not ok or tex == nil then break end
    local raw = "nil"
    if type(GetPlayerBuffTimeLeft) == "function" then
      local okt, v = pcall(GetPlayerBuffTimeLeft, i)
      if okt then raw = tostring(v) end
    end
    local en = "?"
    if type(GetWeaponEnchantInfo) == "function" then en = "has" end
    local rawByIdx = "nil"
    if type(GetPlayerBuffTimeLeft) == "function" then
      local okc, c3 = pcall(UnitBuff, "player", i)
      local idx = okc and tonumber(c3)
      if idx then
        local okt, v = pcall(GetPlayerBuffTimeLeft, idx)
        if okt then rawByIdx = tostring(v) end
      end
    end
    -- UnitBuff 全部返回值 + 各种取时间的 API，一次看全
    local okA, a1, a2, a3, a4, a5, a6 = pcall(UnitBuff, "player", i)
    local vals = tostring(a1) .. " | " .. tostring(a2) .. " | " .. tostring(a3) .. " | " ..
                 tostring(a4) .. " | " .. tostring(a5) .. " | " .. tostring(a6)
    local gpb = "nil"
    if type(GetPlayerBuff) == "function" then
      local okg, g1, g2, g3, g4 = pcall(GetPlayerBuff, tonumber(bIdx) or i)
      if okg then gpb = tostring(g1) .. "/" .. tostring(g2) .. "/" .. tostring(g3) .. "/" .. tostring(g4) end
    end
    local dur = "nil"
    if type(GetPlayerBuffTimeLeft) == "function" and type(GetTime) == "function" then
      dur = "now=" .. string.format("%.1f", now())
    end
    say(string.format(U.L("#%d 图标=%s 层=%s 序号=%s 剩余(序号)=%s 剩余(下标)=%s %s"),
      i, tostring(tex), tostring(cnt), tostring(bIdx), rawByIdx, raw, dur))
    say(string.format(U.L("#%d 原始: %s"), i, vals))
    local realLeft = "nil"
    if type(GetPlayerBuff) == "function" and type(GetPlayerBuffTimeLeft) == "function" then
      local okb, ri = pcall(GetPlayerBuff, i)
      if okb and tonumber(ri) then
        local okt, v = pcall(GetPlayerBuffTimeLeft, tonumber(ri))
        if okt then realLeft = tostring(v) end
      end
    end
    say(string.format(U.L("#%d GetPlayerBuff=%s 剩余(真实序号)=%s"), i, gpb, realLeft))
  end
  say(U.L("提示：潜行时再敲一次 /up buffdiag，把两次结果对比发我"))
  return true
end
function UP_BUFF_COMBATONLY()
  return (opt("bCombatOnly", 0, 0, 1) == 1) and true or false
end
function UP_BUFF_MOUSE()
  if not W.frame then return false end
  local ok, v = pcall(U.Method(W.frame, "IsMouseEnabled"), W.frame)
  if ok and v ~= nil then return v and true or false end
  return W.mouseOn and true or false
end
-- 框体尺寸（测试/诊断用）
function UP_BUFF_GEOM()
  if not W.frame then return {} end
  local okw, w = pcall(U.Method(W.frame, "GetWidth"), W.frame)
  local okh, h = pcall(U.Method(W.frame, "GetHeight"), W.frame)
  return { w = okw and w or 0, h = okh and h or 0 }
end
-- 是否正在拖动（测试/诊断用）
function UP_BUFF_DRAGGING()
  return (W.drag ~= nil) and true or false
end
-- 性能自检：tooltip 有没有被创建、名字缓存/未命中各多少
function UP_BUFF_PERF()
  local nc, nm = 0, 0
  local k
  for k in pairs(NAME_CACHE) do nc = nc + 1 end
  for k in pairs(NAME_MISS) do nm = nm + 1 end
  return { tip = (W.tip ~= nil), named = nc, missed = nm,
           paint = PERF.paint, text = PERF.text, tex = PERF.tex, scan = PERF.scan }
end
-- 单个格子的显示细节（测试/诊断用）
function UP_BUFF_SLOTINFO(i)
  local s = W.slots[tonumber(i) or 0]
  if not s then return nil end
  local out = { shown = s.frame:IsShown() and true or false }
  if s.font then
    local okT, t = pcall(U.Method(s.font, "GetText"), s.font)
    out.text = okT and t or ""
    local okP, p1, rel, relPoint = pcall(U.Method(s.font, "GetPoint"), s.font, 1)
    out.point = okP and p1 or nil
    out.relPoint = okP and relPoint or nil
    local okC, r, g, b = pcall(U.Method(s.font, "GetTextColor"), s.font)
    if okC then out.r, out.g, out.b = r, g, b end
  end
  return out
end
U.EVAL_BUFF = {
  On = UP_BUFF_ENABLED, Set = UP_BUFF_SET, Rebuild = UP_BUFF_REBUILD,
  Slot = function() return W.frame end,
  PrioritySlot = function() return PW.frame end,
  PrioritySim = UP_BUFF_PRIORITY_SIM,
}
