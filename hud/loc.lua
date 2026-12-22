-- 失控警报：玩家被昏迷、恐惧、魅惑、变形、睡眠等控制技能命中时，
-- 屏幕中部显示对应技能图标；控制结束自动消失。
Uplus = Uplus or {}
local U = Uplus

local ALERT_SIZE = 92
local ALERT_MIN = 48
local ALERT_MAX = 160
local ALERT_ALPHA_MIN = 0.2
local ALERT_X = 0
local ALERT_Y = 130
local BORDER_TEX = "Interface\\AddOns\\unrealUI\\media\\Textures\\modern-wow\\actionbar\\button-border"
local PREVIEW_ICON = "Interface\\AddOns\\Uplus\\media\\uup_icon"

-- WotLK 3.3.5 中属于“无法控制角色”的控制技能 ID（来自 WotLK 失控追踪名单）。
-- 客户端没有失控类型 API，能用 ID 时优先用 ID，名字只作兜底。
local CC_IDS = {
  [47481] = true, [51209] = true,                         -- 天灾/死亡骑士
  [5211] = true, [33786] = true, [2637] = true, [22570] = true, [9005] = true, -- 德鲁伊
  [60210] = true, [3355] = true, [24394] = true, [1513] = true, [19503] = true, [19386] = true, -- 猎人
  [50519] = true, [50518] = true,                         -- 猎人宠物
  [44572] = true, [31661] = true, [12355] = true, [118] = true, -- 法师
  [853] = true, [2812] = true, [20066] = true, [20170] = true, [10326] = true, -- 圣骑士
  [605] = true, [64044] = true, [8122] = true, [9484] = true, -- 牧师
  [2094] = true, [1833] = true, [1776] = true, [408] = true, [6770] = true, -- 盗贼
  [39796] = true, [51514] = true,                         -- 萨满
  [710] = true, [6789] = true, [5782] = true, [5484] = true, [6358] = true, [30283] = true, [32752] = true, -- 术士
  [7922] = true, [12809] = true, [20253] = true, [5246] = true, [12798] = true, [46968] = true, -- 战士
  [30217] = true, [67769] = true, [30216] = true, [20549] = true, -- 工程/种族
}

-- 英文/中文名称兜底。只列“无法控制角色”的效果，不包含定身、沉默、缴械、减速。
local EN_WORDS = {
  "stun", "fear", "charm", "sleep", "polymorph", "incapacitat", "disorient",
  "sap", "gouge", "blind", "cyclone", "banish", "hibernate", "repentance",
  "wyvern sting", "freezing", "scare beast", "shackle", "turn evil", "seduction",
  "mind control", "dominate mind", "intimidat", "psychic scream", "howl of terror",
  "death coil", "hammer of justice", "cheap shot", "kidney shot", "concussion blow",
  "intercept", "shockwave", "shadowfury", "war stomp", "dragon's breath", "deep freeze",
  "scatter shot", "hex", "psychic horror", "stoneclaw", "sonic blast", "ravage",
  "bash", "pounce", "maim", "gnaw", "holy wrath", "impact",
}
local CN_WORDS = {
  U.L("昏迷"), U.L("击晕"), U.L("恐惧"), U.L("魅惑"), U.L("诱惑"), U.L("催眠"), U.L("睡眠"), U.L("沉睡"), U.L("休眠"),
  U.L("变形"), U.L("放逐"), U.L("闷棍"), U.L("凿击"), U.L("致盲"), U.L("旋风"), U.L("忏悔"), U.L("束缚亡灵"), U.L("超度邪恶"),
  U.L("恐吓野兽"), U.L("精神控制"), U.L("支配心智"), U.L("冰冻陷阱"), U.L("冰冻箭"), U.L("翼龙钉刺"), U.L("制裁之锤"),
  U.L("偷袭"), U.L("肾击"), U.L("震荡猛击"), U.L("震荡波"), U.L("拦截"), U.L("战争践踏"), U.L("暗影之怒"), U.L("死亡缠绕"),
  U.L("妖术"), U.L("音爆"), U.L("猛扑"), U.L("心灵尖啸"), U.L("破胆怒吼"), U.L("恐怖嚎叫"), U.L("心灵惊骇"),
  U.L("神圣愤怒"), U.L("瘫痪"), U.L("迷惑"), U.L("深度冻结"), U.L("龙息"), U.L("驱散射击"), U.L("胁迫"),
}

local alert
local shownIcon
local dirty = true

local function CurrentAlertSize()
  local s = tonumber(U.DB and U.DB.locSize) or ALERT_SIZE
  if s < ALERT_MIN then s = ALERT_MIN elseif s > ALERT_MAX then s = ALERT_MAX end
  return math.floor(s + 0.5)
end

local function CurrentPos()
  local x = tonumber(U.DB and U.DB.locX) or ALERT_X
  local y = tonumber(U.DB and U.DB.locY) or ALERT_Y
  return x, y
end

local function CurrentAlpha()
  local a = tonumber(U.DB and U.DB.locAlpha) or 1
  if a < ALERT_ALPHA_MIN then a = ALERT_ALPHA_MIN elseif a > 1 then a = 1 end
  return a
end

local function ApplyAlertPos()
  if not alert then return end
  local x, y = CurrentPos()
  alert:ClearAllPoints()
  alert:SetPoint("CENTER", UIParent, "CENTER", x, y)
end

local function NameIsCC(name)
  if type(name) ~= "string" or name == "" then return false end
  local low = string.lower(name)
  local i
  for i = 1, #EN_WORDS do
    if string.find(low, EN_WORDS[i], 1, true) then return true end
  end
  for i = 1, #CN_WORDS do
    if string.find(name, CN_WORDS[i], 1, true) then return true end
  end
  return false
end

-- 这个客户端 UnitAura 只返回 8 个值；较新的 UnitDebuff 有时会把法术 ID
-- 放在第 11 个返回值。能拿到就按 ID 再判一次。
local function DebuffSpellId(i, name)
  local fn = rawget(_G, "UnitDebuff")
  if type(fn) ~= "function" then return nil end
  local ok, n, rank, tex, cnt, dtype, dur, exp, caster, v9, v10, sid =
    pcall(fn, "player", i)
  if not ok or type(sid) ~= "number" then return nil end
  local getInfo = rawget(_G, "GetSpellInfo")
  if type(getInfo) == "function" then
    local ok2, sn = pcall(getInfo, sid)
    if not ok2 or type(sn) ~= "string" or sn == ""
      or string.lower(sn) ~= string.lower(name or "") then
      return nil
    end
  end
  return sid
end

local function FindCC()
  if not U.DB or U.DB.locAlert == false then return nil end
  local deadFn = rawget(_G, "UnitIsDeadOrGhost") or rawget(_G, "UnitIsDead")
  if type(deadFn) == "function" then
    local ok, dead = pcall(deadFn, "player")
    if ok and dead then return nil end
  end

  local now = (type(GetTime) == "function" and GetTime()) or 0
  local bestIcon, bestLeft
  local useAura = type(rawget(_G, "UnitAura")) == "function"
  local i
  for i = 1, 40 do
    local name, icon, duration, expires
    if useAura then
      local ok, n, rank, ic, cnt, dtype, dur, exp = pcall(
        rawget(_G, "UnitAura"), "player", i, "HARMFUL")
      if not ok or type(n) ~= "string" or n == "" then break end
      name, icon, duration, expires = n, ic, tonumber(dur), tonumber(exp)
    else
      local fn = rawget(_G, "UnitDebuff")
      if type(fn) ~= "function" then break end
      local ok, n, rank, ic, cnt, dtype, dur, exp = pcall(fn, "player", i)
      if not ok or type(n) ~= "string" or n == "" then break end
      name, icon, duration, expires = n, ic, tonumber(dur), tonumber(exp)
    end

    local cc = NameIsCC(name)
    if not cc then
      local sid = DebuffSpellId(i, name)
      cc = sid and CC_IDS[sid] == true
    end
    if cc and type(icon) == "string" and icon ~= "" then
      local left = 0
      if duration and duration > 0 and expires and expires > 0 then
        left = expires - now
        if left < 0 then left = 0 end
      end
      if not bestIcon or left > bestLeft then
        bestIcon, bestLeft = icon, left
      end
    end
  end
  return bestIcon
end

local function BuildAlert()
  if alert then return alert end
  local sz = CurrentAlertSize()
  alert = CreateFrame("Frame", "UplusLocAlert", UIParent)
  alert:SetWidth(sz)
  alert:SetHeight(sz)
  alert:SetAlpha(CurrentAlpha())
  alert:SetFrameStrata("HIGH")
  alert:EnableMouse(false)

  local ic = alert:CreateTexture(nil, "ARTWORK")
  local e = (U.ActionBarIconInset and U.ActionBarIconInset(sz)) or 7
  ic:SetPoint("TOPLEFT", alert, "TOPLEFT", e, -e)
  ic:SetPoint("BOTTOMRIGHT", alert, "BOTTOMRIGHT", -e, e)
  ic:SetTexCoord(0, 1, 0, 1)
  alert.icon = ic
  alert.__size = sz

  local br = alert:CreateTexture(nil, "OVERLAY")
  br:SetAllPoints(alert)
  br:SetTexture(BORDER_TEX)
  br:SetVertexColor(1, 0.25, 0.2, 1)
  alert.border = br

  local hs = CreateFrame("Button", nil, alert)
  hs:SetAllPoints(alert)
  hs:EnableMouse(false)
  hs:Hide()
  alert.handle = hs
  if U.MakeCenterDrag then
    U.MakeCenterDrag(alert, hs, function()
      return CurrentPos()
    end, function(cx, cy, save)
      U.DB.locX, U.DB.locY = cx, cy
      ApplyAlertPos()
      if save and U.Save then pcall(U.Save) end
    end)
  end

  ApplyAlertPos()
  alert:Hide()
  return alert
end

local function ApplyAlertAlpha()
  if alert then alert:SetAlpha(CurrentAlpha()) end
end

local function ApplyAlertSize()
  if not alert then return end
  local sz = CurrentAlertSize()
  if alert.__size == sz then return end
  alert.__size = sz
  alert:SetWidth(sz)
  alert:SetHeight(sz)
  local e = (U.ActionBarIconInset and U.ActionBarIconInset(sz)) or 7
  alert.icon:ClearAllPoints()
  alert.icon:SetPoint("TOPLEFT", alert, "TOPLEFT", e, -e)
  alert.icon:SetPoint("BOTTOMRIGHT", alert, "BOTTOMRIGHT", -e, e)
end

local function HideAlert()
  if alert and alert.handle then
    if alert.handle.EnableMouse then pcall(alert.handle.EnableMouse, alert.handle, false) end
    alert.handle:Hide()
  end
  if alert and alert:IsShown() then alert:Hide() end
end

local function SetHandle(on)
  if not alert or not alert.handle then return end
  if on then
    if alert.handle.EnableMouse then pcall(alert.handle.EnableMouse, alert.handle, true) end
    alert.handle:Show()
  else
    if alert.handle.EnableMouse then pcall(alert.handle.EnableMouse, alert.handle, false) end
    alert.handle:Hide()
  end
end

function U.LocRefresh()
  if not U.DB or U.DB.locAlert == false then
    HideAlert()
    return
  end
  local icon = FindCC()
  -- 移动模式里没有控制效果时也显示预览图标，方便拖动定位。
  if not icon and U.move then icon = PREVIEW_ICON end
  if not icon then
    HideAlert()
    return
  end
  local a = BuildAlert()
  ApplyAlertSize()
  ApplyAlertAlpha()
  ApplyAlertPos()
  if shownIcon ~= icon then
    shownIcon = icon
    a.icon:SetTexture(icon)
  end
  a:Show()
  SetHandle(U.move and true or false)
end

function U.LocApply()
  ApplyAlertSize()
  ApplyAlertAlpha()
  if U.LocRefresh then pcall(U.LocRefresh) end
end

local function MarkDirty()
  dirty = true
end

U.On("UNIT_AURA", MarkDirty)
U.On("PLAYER_AURAS_CHANGED", MarkDirty)
U.On("PLAYER_ENTERING_WORLD", MarkDirty)
U.On("PLAYER_DEAD", MarkDirty)

U.TickEvery("loc_alert", 0.1, function()
  -- 显示中每 0.1 秒核对一次到期；没显示时只在光环事件后扫。
  local wantMove = U.move and U.DB and U.DB.locAlert ~= false
  if not dirty and not (alert and alert:IsShown()) and not wantMove then return end
  dirty = false
  if U.LocRefresh then pcall(U.LocRefresh) end
end)
