-- Uplus 动作条：使用 UUI 动作条素材，移植 AiBar 的交互
-- 第 1 条跟随客户端页码；2/3/4 条固定动作槽 13-24 / 25-36 / 37-48
Uplus = Uplus or {}
local U = Uplus

local BARS, SLOTS = 4, 12
local EDGE = 2
local CDART = "Interface\\AddOns\\Uplus\\tex\\sweep.tga"
local CDN, CDCOLS, CDROWS = 48, 8, 6

local bars, buttons = {}, {}
local dragging = {}
local Now = U.Now

-- ===== 武器附魔（毒药 / 油 / 磨刀石 / 护甲片）=====
-- 两段式上毒的逻辑整段照抄 EvalHelp 的消耗品助手（EVAL_CH_ENQ_*），
-- 只把它的依赖做成小桩：CH 表、chSay/chLog/chNow/chCdBeat、L()。里面的函数体一行没改。
local WB_BAGS = { 0, 1, 2, 3, 4 }
local WB_ARMOR_WORDS = { "护甲片", "护甲补强", "护甲补丁", "armor kit", "armor patch" }
local CH = { enq = nil, enqN = 0, enqOk = 0, enqMiss = 0, enqLast = nil }
-- EvalHelp 的中文提示（只取附魔用到的这几条）
local WB_TEXT = {
  CH_ENQ_PREP = "已使用 %s → 正在给%s附魔（要读完条才算成功，别移动）",
  CH_ENQ_OK = "附魔完成：%s 已经附到%s",
  CH_ENQ_MAYBE = "已对准%s，但没读到临时附魔（读条被移动打断或还没读完），去角色面板看一眼",
  CH_ENQ_FAIL = "附魔第二步失败：%s",
  CH_ENQ_RESTORE = "武器被拿到了光标上，已原路放回（没丢件）：请再点一次",
  CH_ENQ_NOTGT = "用下去之后没等到「瞄准物品」状态：这次没自动附魔",
  CH_ENQ_NOAPI = "这台客户端没有 SpellIsTargeting / PickupInventoryItem，只能手动附魔",
  CH_ENQ_NOWEAPON = "没有可自动附魔的武器：这次留给你手动瞄准",
  CH_ENQ_UNKNOWN = "读不出武器的永久附魔状态：这次留给你手动瞄准",
  CH_ENQ_ALREADY = "主手和副手都已经有附魔了：不覆盖，这次留给你手动替换",
}
local function L(k, ...)
  local t = WB_TEXT[k] or k
  if arg ~= nil and select("#", ...) > 0 then
    local ok, v = pcall(string.format, t, ...)
    if ok then return v end
  end
  return t
end
-- 附魔过程默认不往聊天框刷（EH 会刷，这里改成静默，只留最近一条供 /uup poison 查）
local wbChatLog
local function chSay(msg)
  wbChatLog = tostring(msg)
  if U.DB and U.DB.wbChat and U.Say then U.Say(msg) end
end
local function chLog(msg) end
local function chNow() return U.Now() end
local function chCdBeat() end

local CH_ENQ_WAIT = 2.0

local CH_ENQ_VERIFY = 4.5
local CH_ENQ_V = {
min = 4.5,
max = 8.0,
pad = 1.5,
def = 4.0,
}
local CH_ENQ_HAND = { [16] = "\228\184\187\230\137\139", [17] = "\229\137\175\230\137\139" }

local CH_ENQ_WORDS = {
"\231\163\168\229\136\128\231\159\179", "\229\185\179\232\161\161\231\159\179", "\229\183\171\229\184\136\228\185\139\230\178\185", "\230\179\149\229\138\155\228\185\139\230\178\185", "\230\154\151\229\189\177\228\185\139\230\178\185", "\231\165\158\229\156\163\228\185\139\230\178\185", "\229\141\147\232\182\138\228\185\139\230\178\185", "\229\134\176\233\156\156\228\185\139\230\178\185",
"Sharpening Stone", "Weightstone", "Wizard Oil", "Mana Oil", "Shadow Oil", "Holy Oil", "Frost Oil",
}

local function chIsPoisonName(low)
if string.find(low, "\230\175\146\232\141\175$") then return true end
if string.find(low, "\230\175\146\232\141\175%s+[ivx]+$") then return true end
if string.find(low, "poison$") then return true end
if string.find(low, "poison%s+[ivx]+$") then return true end
return false
end

local function chIsWeaponBuff(nm)
if type(nm) ~= "string" or nm == "" then return false end
local low = string.lower(nm)
for i = 1, table.getn(CH_ENQ_WORDS) do
if string.find(low, string.lower(CH_ENQ_WORDS[i]), 1, true) then return true end
end
return chIsPoisonName(low)
end

local function chEnqCastOf(nm)
local t = rawget(_G, "EVAL_SPELL_CAST")
if type(t) ~= "table" then return nil end
if type(nm) ~= "string" or nm == "" then return nil end
local v = t[nm]
if type(v) ~= "number" or v <= 0 then return nil end
return v
end

local function chEnqVerifySec(nm)
local sec = chEnqCastOf(nm) or CH_ENQ_V.def
local d = sec + CH_ENQ_V.pad
if d < CH_ENQ_V.min then d = CH_ENQ_V.min end
if d > CH_ENQ_V.max then d = CH_ENQ_V.max end
return d
end

local function chTargeting()
local f = rawget(_G, "SpellIsTargeting")
if type(f) ~= "function" then return nil, "SpellIsTargeting \231\188\186\229\184\173" end
local ok, v = pcall(f)
if not ok then return nil, "SpellIsTargeting \230\138\155\233\148\153" end
if v == nil then return nil, "nil" end
return v, "\229\128\188"
end

local function chTempEnch()
local f = rawget(_G, "GetWeaponEnchantInfo")
if type(f) ~= "function" then return nil, nil end
local ok, hm, _he, _hc, ho = pcall(f)
if not ok then return nil, nil end
return hm, ho
end

local function chLinkEnch(link)
if type(link) ~= "string" then return nil end
local idStr, rest = string.match(link, "|Hitem:(%d+):([^|]*)")
if not idStr then return nil end
if tonumber(idStr) == 0 then return nil end
local e = string.match(rest or "", "^(%d*)")
if e == nil or e == "" then return 0 end
return tonumber(e) or 0
end

local function chHandInfo(slot)
local f = rawget(_G, "GetInventoryItemLink")
if type(f) ~= "function" then return nil end
local ok, link = pcall(f, "player", slot)
if not ok or type(link) ~= "string" or link == "" then return nil end
return { slot = slot, link = link, ench = chLinkEnch(link),
name = string.match(link, "%[(.-)%]") }
end

function UP_CH_ENQ_PICK(name)

local isPoison = false
if type(name) == "string" and name ~= "" then
isPoison = chIsPoisonName(string.lower(name))
end
local hm, ho = chTempEnch()
local tmpOf = { [16] = hm, [17] = ho }
local anyWeapon, anyEnch, anyUnknown = false, false, false
-- 上一次贴的是哪只手就先跳过它（客户端偶尔不给 GetWeaponEnchantInfo 的临时附魔信息，
-- 那样会一直选中主手，副手要点两次）
local order
if isPoison and CH.lastHand == 16 then
order = { 17, 16 }
elseif isPoison and CH.lastHand == 17 then
order = { 16, 17 }
else
order = { 16, 17 }
end
for i = 1, 2 do
local slot = order[i]
local h = chHandInfo(slot)
if h then
anyWeapon = true

if tmpOf[slot] then
anyEnch = true
elseif isPoison then
return slot
elseif h.ench == 0 then
return slot
elseif h.ench == nil then
anyUnknown = true
else
anyEnch = true
end
end
end
if not anyWeapon then return nil, L("CH_ENQ_NOWEAPON") end
if anyUnknown then return nil, L("CH_ENQ_UNKNOWN") end
if anyEnch then return nil, L("CH_ENQ_ALREADY") end
return nil, L("CH_ENQ_NOWEAPON")
end

function UP_CH_ENQ_PRE(name)
if not chIsWeaponBuff(name) then return "use" end
local slot, why = UP_CH_ENQ_PICK(name)
if not slot then return "use", why end
return "enq", slot
end

function UP_CH_ENQ_ARM(name, slot)
if type(slot) ~= "number" then return false end
local now = chNow()
CH.lastHand = slot
CH.enq = { name = name, slot = slot, t0 = now, untilT = now + CH_ENQ_WAIT, fired = false }
CH.enqN = (CH.enqN or 0) + 1
chCdBeat(true)
local hand = CH_ENQ_HAND[slot] or tostring(slot)
chSay(string.format(L("CH_ENQ_PREP"), tostring(name), hand))
chLog(string.format("\228\184\164\230\173\165\230\179\149\232\181\183\239\188\154%s -> %s\239\188\136\230\167\189 %d\239\188\137\239\188\140\231\173\137\227\128\140\231\158\132\229\135\134\231\137\169\229\147\129\227\128\141\230\128\129", tostring(name), hand, slot))
return true
end

local function chEnqFire(e, now)
local slot = e.slot
local f = rawget(_G, "PickupInventoryItem")
if type(f) ~= "function" then
CH.enq, CH.enqLast = nil, "\230\151\160 PickupInventoryItem"
chSay(L("CH_ENQ_NOAPI"))
chLog("\228\184\164\230\173\165\230\179\149\229\164\177\232\180\165\239\188\154\230\151\160 PickupInventoryItem")
return
end
local ok, err = pcall(f, slot)
if not ok then
CH.enq, CH.enqLast = nil, "PickupInventoryItem \230\138\155\233\148\153\239\188\154" .. tostring(err)
chSay(string.format(L("CH_ENQ_FAIL"), tostring(err)))
chLog("\228\184\164\230\173\165\230\179\149\229\164\177\232\180\165 -> " .. tostring(CH.enqLast))
return
end

local after = chHandInfo(slot)
if not after then
pcall(f, slot)
CH.enq, CH.enqLast = nil, "\230\173\166\229\153\168\232\162\171\230\139\191\228\184\138\229\133\137\230\160\135 -> \229\183\178\229\142\159\232\183\175\230\148\190\229\155\158"
chSay(L("CH_ENQ_RESTORE"))
chLog("\228\184\164\230\173\165\230\179\149\229\164\177\232\180\165 -> \231\130\185\229\156\168\230\173\166\229\153\168\228\184\138\230\151\182\231\158\132\229\135\134\230\128\129\229\183\178\232\191\135\230\156\159\239\188\155\230\173\166\229\153\168\229\183\178\229\142\159\232\183\175\230\148\190\229\155\158\239\188\136\230\178\161\230\156\137\228\184\162\228\187\182\239\188\137")
return
end
e.fired = true
e.firedAt = now
local vsec = chEnqVerifySec(e.name)
e.verifyAt = now + vsec
CH.enqLast = string.format("\229\183\178\231\130\185 %s\239\188\136\230\167\189 %d\239\188\137\239\188\140\231\173\137 %.1f \231\167\146\233\170\140\230\148\182",
CH_ENQ_HAND[slot] or tostring(slot), slot, vsec)
chLog("\228\184\164\230\173\165\230\179\149\231\172\172\228\186\140\230\173\165\229\174\140\230\136\144\239\188\154" .. tostring(CH.enqLast))
end

local function chEnqVerify(e)
local hand = CH_ENQ_HAND[e.slot] or tostring(e.slot)
local hm, ho = chTempEnch()
local got = (e.slot == 16) and hm or ho
CH.enq = nil
if got then
CH.enqOk = (CH.enqOk or 0) + 1
CH.enqLast = string.format("%s \229\183\178\233\153\132\228\184\138\239\188\136%s\239\188\137", hand, tostring(e.name))
chSay(string.format(L("CH_ENQ_OK"), tostring(e.name), hand))
chLog("\228\184\164\230\173\165\230\179\149\233\170\140\230\148\182 -> " .. tostring(CH.enqLast))
else
CH.enqMiss = (CH.enqMiss or 0) + 1
CH.enqLast = string.format("%s \230\178\161\232\175\187\229\136\176\228\184\180\230\151\182\233\153\132\233\173\148\239\188\136\232\175\187\230\157\161\232\162\171\230\137\147\230\150\173 / \232\191\152\230\178\161\232\175\187\229\174\140 / \231\159\179\229\164\180\230\178\161\231\148\159\230\149\136\239\188\137", hand)
chSay(string.format(L("CH_ENQ_MAYBE"), hand))
chLog("\228\184\164\230\173\165\230\179\149\233\170\140\230\148\182 -> " .. tostring(CH.enqLast))
end

if type(EVAL_CH_REFRESH_TICK_ENSURE) == "function" then pcall(EVAL_CH_REFRESH_TICK_ENSURE) end
if type(EVAL_CH_STRIP_REFRESH) == "function" then pcall(EVAL_CH_STRIP_REFRESH) end
end

function UP_CH_ENQ_TICK(now)
local e = CH.enq
if not e then return end
now = tonumber(now) or chNow()
if not e.fired then
local v, why = chTargeting()
if v == 1 then
chEnqFire(e, now)
return
end

if why and string.find(tostring(why), "\231\188\186\229\184\173", 1, true) then
CH.enq, CH.enqLast = nil, "SpellIsTargeting \231\188\186\229\184\173"
chSay(L("CH_ENQ_NOAPI"))
return
end
if now > (e.untilT or 0) then
CH.enq, CH.enqLast = nil, "\231\173\137\228\184\141\229\136\176\227\128\140\231\158\132\229\135\134\231\137\169\229\147\129\227\128\141\230\128\129\239\188\136\230\156\170\229\129\154\228\187\187\228\189\149\229\133\137\230\160\135\230\147\141\228\189\156\239\188\137"
chSay(L("CH_ENQ_NOTGT"))
chLog("\228\184\164\230\173\165\230\179\149\230\156\170\230\136\144 -> " .. tostring(CH.enqLast))
end
return
end
if now >= (e.verifyAt or 0) then chEnqVerify(e) end
end
-- 摘除状态：不建条、不刷新，位置存档（anchors/barConf）原样留着
local function BarsOff()
  return U.DB.barsOff == true
end

-- ===== 下面是 Uplus 的接线：扫背包、认格子、调用 EvalHelp 的那套 =====
local wbTex, wbScanAt = {}, -999
local wbLast

local function WbArmorWord(name)
  if type(name) ~= "string" or name == "" then return false end
  local low = string.lower(name)
  local i
  for i = 1, table.getn(WB_ARMOR_WORDS) do
    if string.find(low, string.lower(WB_ARMOR_WORDS[i]), 1, true) then return true end
  end
  return false
end

local function WbItemTexture(bag, pos)
  local ok, a = pcall(function() return GetContainerItemInfo(bag, pos) end)
  if not ok then return nil end
  if type(a) == "table" then return a.texture or a.icon or a[1] end
  if type(a) == "string" and a ~= "" then return a end
  return nil
end

local function WbScanBags()
  local now = U.Now()
  if now - wbScanAt < 1 then return end
  wbScanAt = now
  local out = {}
  local b, i
  for b = 1, table.getn(WB_BAGS) do
    local bag = WB_BAGS[b]
    local okn, n = pcall(function() return GetContainerNumSlots and GetContainerNumSlots(bag) end)
    if okn and tonumber(n) then
      for i = 1, tonumber(n) do
        local okl, link = pcall(function() return GetContainerItemLink(bag, i) end)
        if okl and type(link) == "string" then
          local name = string.match(link, "%[(.-)%]")
          if type(name) == "string" then
            local armor = WbArmorWord(name)
            if armor or chIsWeaponBuff(name) then
              local tex = WbItemTexture(bag, i)
              if type(tex) == "string" and tex ~= "" then
                out[tex] = { name = name, armor = armor }
              end
            end
          end
        end
      end
    end
  end
  wbTex = out
end
function U.WBRefreshBags() wbScanAt = -999 WbScanBags() end

local function WbFindBuff(want)
  local b, i
  for b = 1, table.getn(WB_BAGS) do
    local bag = WB_BAGS[b]
    local okn, n = pcall(function() return GetContainerNumSlots and GetContainerNumSlots(bag) end)
    if okn and tonumber(n) then
      for i = 1, tonumber(n) do
        local okl, link = pcall(function() return GetContainerItemLink(bag, i) end)
        if okl and type(link) == "string" then
          local name = string.match(link, "%[(.-)%]")
          if type(name) == "string" and (WbArmorWord(name) or chIsWeaponBuff(name)) then
            if not want or name == want then return bag, i, name end
          end
        end
      end
    end
  end
end

local function WbUseAction(slot)
  -- 记一笔：被「必须站立」拒掉时，自动站立知道该重放哪一格
  if U.AutoStandNote then pcall(U.AutoStandNote, slot) end
  if type(UseAction) == "function" then pcall(UseAction, slot) end
end
local function WbUseBag(bag, pos)
  if type(UseContainerItem) ~= "function" then return false end
  return pcall(UseContainerItem, bag, pos)
end

-- 光标上有东西（正拿着要贴的装备/物品）时不能再用附魔物品。
-- 注意：只有确认这一格真的是毒药/油/磨刀石/护甲片才拦，普通技能格不能因此点不动。
local function WbCursorBusy()
  if type(GetCursorInfo) ~= "function" then return false end
  local okc, kind = pcall(GetCursorInfo)
  return (okc and kind ~= nil) and true or false
end
local function WbCursorRefuse()
  if not WbCursorBusy() then return false end
  chSay("光标上还有东西，先放下来再附魔")
  return true
end

function U.WBFromSlot(slot, name)
  if type(slot) ~= "number" then return false end
  if not name then
    WbScanBags()
    local tex = (type(GetActionTexture) == "function") and GetActionTexture(slot) or nil
    local rec = type(tex) == "string" and wbTex[tex] or nil
    if not rec then return false end
    name = rec.name
    if rec.armor then
      if WbCursorRefuse() then return true end
      WbUseAction(slot)
      wbLast = "已使用 " .. name .. "，点要贴的装备"
      chSay(wbLast)
      return true
    end
  elseif WbArmorWord(name) then
    if WbCursorRefuse() then return true end
    WbUseAction(slot)
    wbLast = "已使用 " .. name .. "，点要贴的装备"
    chSay(wbLast)
    return true
  end
  if not chIsWeaponBuff(name) then return false end
  if WbCursorRefuse() then return true end
  if CH.enq then
    if CH.enq.fired then
      -- 上一件已经贴上去、只是在等校验结果，别把这次点击吞掉
      pcall(chEnqVerify, CH.enq)
      CH.enq = nil
    else
      chSay("上一件还在读条，等一下")
      return true
    end
  end
  local act, arg = UP_CH_ENQ_PRE(name)
  -- 两只手都上过（或判不出）时也让物品进「瞄准」状态：点了可以自己选一件替换，
  -- 不再只是弹一句提示什么都不发生
  WbUseAction(slot)
  if act == "enq" and UP_CH_ENQ_ARM then
    UP_CH_ENQ_ARM(name, arg)
    wbLast = "正在附魔：" .. tostring(name)
  else
    wbLast = "已进入手动瞄准：" .. tostring(name)
  end
  return true
end

function U.WBApply(hand)
  local bag, pos, name = WbFindBuff()
  if not bag then chSay("背包里没有毒药 / 油 / 磨刀石 / 护甲片") return false end
  if WbArmorWord(name) then
    if WbUseBag(bag, pos) then chSay("已使用 " .. name .. "，点要贴的装备") return true end
    return false
  end
  local act, arg = UP_CH_ENQ_PRE(name)
  local slot = hand or (act == "enq" and arg or nil)
  if not WbUseBag(bag, pos) then return false end
  if slot and UP_CH_ENQ_ARM then
    UP_CH_ENQ_ARM(name, slot)
  else
    wbLast = "已进入手动瞄准：" .. tostring(name)
  end
  return true
end

local wbHeld = 0
U.TickEvery("bar_wb", 0.1, function()
  if UP_CH_ENQ_TICK then pcall(UP_CH_ENQ_TICK, chNow()) end
  if CH.enq and CH.enq.fired and type(GetCursorInfo) == "function" then
    local ok, kind = pcall(GetCursorInfo)
    if ok and kind == "item" then
      wbHeld = wbHeld + 1
      if wbHeld >= 3 then
        wbHeld = 0
        if type(ClearCursor) == "function" then pcall(ClearCursor) end
        chSay("武器没附上，已放回")
      end
    else
      wbHeld = 0
    end
  end
end)


-- 位置存「相对 UIParent 左下角的绝对坐标」{x, y}（和 AiBar 的 U.BakeAnchor 一个思路）：
-- 存的锚点是什么，摆出来就是什么，重载照原样 SetPoint，不做任何换算 —— 所以不会位移。
-- 不读 GetCenter/GetLeft/GetBottom（这个客户端不可靠）。
local function ClampXY(x, y, w, h)
  local uw, uh = U.ScreenSize()
  if uw <= 0 or uh <= 0 then return x, y end
  w, h = w or 0, h or 0
  if x > uw - w then x = uw - w end
  if x < 0 then x = 0 end
  if y > uh - h then y = uh - h end
  if y < 0 then y = 0 end
  return x, y
end

local BarSize

-- 吸附：动作条和动作条之间（中线/左右边/上下边对齐 + 左右上下贴边留 GAP），
-- 和跳跃/目标那套同一个开关（DB.extra.snap）
local SNAP, GAP_DEFAULT = 24, 8   -- 判定范围固定 24；贴边间距可在面板调

local function Gap()
  local v = tonumber(U.DB and U.DB.extra and U.DB.extra.snapGap) or GAP_DEFAULT
  if v < 0 then v = 0 elseif v > 40 then v = 40 end
  return v
end

local function nearest(v, targets)
  local snap = SNAP
  local best, bd
  local i
  for i = 1, #targets do
    local t = targets[i]
    local d = math.abs(v - t)
    if d <= snap and (not bd or d < bd) then best, bd = t, d end
  end
  if best then return best end
  return v
end

local function SnapBarPos(n, nx, ny)
  if U.DB.extra.snap == false then return nx, ny end
  local bar = bars[n]
  if not bar then return nx, ny end
  local w, h = BarSize(bar)
  local gap = (U.IndependentVisualGap and U.IndependentVisualGap()) or Gap()
  local cD = U.BarConf and U.BarConf(n) or {}
  local szD = (tonumber(cD.size) or 58) * (tonumber(cD.scale) or 1)
  local pD = bar.pad or 0
  local iD = bar.__inset or ((U.ExtraBorderInset and U.ExtraBorderInset(szD)) or 0)
  local xs, ys = {}, {}
  local i
  for i = 1, BARS do
    local other = bars[i]
    if i ~= n and other and U.DB.bars[i] ~= false and U.DB.modBar ~= false then
      local a = U.DB.anchors[i]
      if type(a) == "table" and tonumber(a.x) and tonumber(a.y) then
        local ow, oh = BarSize(other)
        local cO = U.BarConf and U.BarConf(i) or {}
        local szO = (tonumber(cO.size) or 58) * (tonumber(cO.scale) or 1)
        local pO = other.pad or 0
        local iO = other.__inset or ((U.ExtraBorderInset and U.ExtraBorderInset(szO)) or 0)
        -- 用真实可见边框对齐/贴边：框体 pad 和 UUI 边框的透明留白都扣掉。
        xs[#xs + 1] = a.x + pO + iO - pD - iD                -- 可见左边对齐
        xs[#xs + 1] = a.x + ow - pO - iO - w + pD + iD       -- 可见右边对齐
        xs[#xs + 1] = a.x + (ow - w) / 2     -- 中线对齐
        xs[#xs + 1] = a.x + ow - pO - iO + gap - pD - iD      -- 在它右边贴边
        xs[#xs + 1] = a.x + pO + iO - gap - w + pD + iD       -- 在它左边贴边
        ys[#ys + 1] = a.y + pO + iO - pD - iD                -- 可见下边对齐
        ys[#ys + 1] = a.y + oh - pO - iO - h + pD + iD       -- 可见上边对齐
        ys[#ys + 1] = a.y + (oh - h) / 2     -- 中线对齐
        ys[#ys + 1] = a.y + oh - pO - iO + gap - pD - iD      -- 在它上面贴边
        ys[#ys + 1] = a.y + pO + iO - gap - h + pD + iD       -- 在它下面贴边
      end
    end
  end
  if #xs == 0 then return nx, ny end
  return nearest(nx, xs), nearest(ny, ys)
end

local function DragFinish(n, d)
  local bar = bars[n]
  if not bar or not d then return end
  local gx, gy = GetCursorPosition()
  local sc = (UIParent:GetEffectiveScale()) or 1
  if sc <= 0 then sc = 1 end
  local nx = (d.x or 0) + (gx / sc - (d.sx or 0))
  local ny = (d.y or 0) + (gy / sc - (d.sy or 0))
  nx, ny = SnapBarPos(n, nx, ny)
  local bw, bh = BarSize(bar)
  nx, ny = ClampXY(nx, ny, bw, bh)
  U.DB.anchors[n] = { x = nx, y = ny, w = bw, h = bh, ev = 3 }
  U.Save()
  bar:ClearAllPoints()
  bar:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", nx, ny)
end

function BarSize(bar)
  local s = tonumber(bar:GetScale()) or 1
  return (tonumber(bar:GetWidth()) or 0) * s,
         (tonumber(bar:GetHeight()) or 0) * s
end

local function setCdFrame(b, frac)
  if not b.cd then return end
  local idx = math.floor((1 - frac) * (CDN - 1) + 0.5)
  if idx < 0 then idx = 0 elseif idx > CDN - 1 then idx = CDN - 1 end
  if b.__cdFrame == idx then return end
  b.__cdFrame = idx
  local col = idx % CDCOLS
  local row = math.floor(idx / CDCOLS)
  pcall(b.cd.SetTexCoord, b.cd, col / CDCOLS, (col + 1) / CDCOLS,
    row / CDROWS, (row + 1) / CDROWS)
end

-- 按下反馈：图标往内缩 6px 并变暗，松手回弹（不碰按钮尺寸，布局不会被带动）
local function PressOn(b)
  if not b or b.__pressed then return end
  b.__pressed = true
  local e = (b.__edge or EDGE) + 6   -- 按下内缩 6px，和跳跃/目标按钮保持一致
  if b.icon then
    b.icon:ClearAllPoints()
    b.icon:SetPoint("TOPLEFT", b, "TOPLEFT", e, -e)
    b.icon:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -e, e)
    pcall(b.icon.SetAlpha, b.icon, 0.72)
  end
  if b.cd then pcall(b.cd.SetAlpha, b.cd, 0.72) end
end

local function PressOff(b)
  if not b or not b.__pressed then return end
  b.__pressed = nil
  local e = b.__edge or EDGE
  if b.icon then
    b.icon:ClearAllPoints()
    b.icon:SetPoint("TOPLEFT", b, "TOPLEFT", e, -e)
    b.icon:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -e, e)
    pcall(b.icon.SetAlpha, b.icon, 1)
  end
  if b.cd then pcall(b.cd.SetAlpha, b.cd, 1) end
end

-- 冷却转好：一下轻微的呼吸光（sin 峰，约 0.7 秒）
local flashes = {}
local function FlashReady(b)
  if not b or not b.glow then return end
  local i
  for i = 1, #flashes do
    if flashes[i].tex == b.glow then return end
  end
  b.glow:SetAlpha(0)
  flashes[#flashes + 1] = { tex = b.glow, t = 0 }
end

U.Tick(function(dt)
  if #flashes == 0 then return end
  local dt2 = dt or 0
  local i = 1
  while i <= #flashes do
    local f = flashes[i]
    f.t = f.t + dt2
    local k = f.t / 0.7
    if k >= 1 then
      pcall(f.tex.SetAlpha, f.tex, 0)
      table.remove(flashes, i)
    else
      local a = 0.32 * math.sin(k * math.pi)
      pcall(f.tex.SetAlpha, f.tex, a)
      i = i + 1
    end
  end
end)

-- 客户端原生动作按钮虽然被藏了，触摸时仍可能弹它自己的技能说明
-- （一点就弹、还能弹出别的技能）。这里把“不是我弹的、owner 是动作按钮”的说明直接压掉。
local function HookNativeTips()
  if type(GameTooltip) ~= "table" or GameTooltip.__uupTipHooked then return end
  if type(GameTooltip.Show) ~= "function" then return end
  GameTooltip.__uupTipHooked = true
  local orig = GameTooltip.Show
  GameTooltip.Show = function(self, ...)
    local r = orig(self, ...)
    if U.__tipOurs then return r end
    if not U.DB or U.DB.modBar == false then return r end
    if BarsOff and BarsOff() then return r end   -- 原生动作条在用，别吞它的技能说明
    local owner = nil
    if type(self.GetOwner) == "function" then
      local ok, v = pcall(U.Method(self, "GetOwner"), self)
      if ok then owner = v end
    end
    local nm = nil
    if owner and type(owner.GetName) == "function" then
      local ok2, v2 = pcall(U.Method(owner, "GetName"), owner)
      if ok2 then nm = v2 end
    end
    -- 只压动作按钮的说明；UUI 其它窗口（背包/角色/技能书…）的说明要留着
    if type(nm) == "string"
      and (string.find(nm, "ActionButton", 1, true)
        or string.find(nm, "UnrealUIMobileActionButton", 1, true)) then
      pcall(self.Hide, self)
    end
    return r
  end
end
HookNativeTips()

-- 长按说明的槽位：按按钮当前的图标在整页 12 格里对一遍，
-- 避免切页/潜行页时 btn.slot 还是旧页的号，弹出来是别的技能（比如点偷窃弹潜行）
local function ResolveSlot(b, fallback)
  local want = b and b.__tex
  if type(want) ~= "string" or want == "" or type(GetActionTexture) ~= "function" then
    return fallback
  end
  if fallback and GetActionTexture(fallback) == want then return fallback end
  local base = math.floor(((fallback or 1) - 1) / 12) * 12
  local i
  for i = base + 1, base + 12 do
    local ok, t = pcall(GetActionTexture, i)
    if ok and t == want then return i end
  end
  return fallback
end

-- 说明（tooltip）：只用长按触发，点击/划过不弹
local function ShowTip(b, slot)
  if type(GameTooltip) ~= "table" or type(GameTooltip.SetAction) ~= "function" then return end
  local tex = (type(GetActionTexture) == "function") and GetActionTexture(slot) or nil
  if type(tex) ~= "string" or tex == "" then return end
  pcall(GameTooltip.SetOwner, GameTooltip, b, "ANCHOR_RIGHT")
  pcall(GameTooltip.SetAction, GameTooltip, slot)
  U.__tipOurs = true
  pcall(GameTooltip.Show, GameTooltip)
  U.__tipOurs = nil
end

local function HideTip()
  if type(GameTooltip) == "table" and type(GameTooltip.Hide) == "function" then
    pcall(GameTooltip.Hide, GameTooltip)
  end
end

-- 本客户端（unrealUI）的算法，和 modules/actionbar.lua 的 ActivePage 一致：
--   页码取全局 CURRENT_ACTIONBAR_PAGE，奖励条偏移不叠加在页码上，
--   而是「页码==1 且偏移不为 0」时算成 NUM_ACTIONBAR_PAGES + 偏移。
--   盗贼潜行的偏移是 1 → 6+1 = 第 7 页（73-84 号）。
-- 切页沿用 AIbar 在这台客户端的实测做法：
--   1) 潜行不看客户端页码（它对潜行不变），自己扫玩家 buff 里的潜行图标，命中就强制第 7 页；
--   2) 姿态/形态按客户端 CURRENT_ACTIONBAR_PAGE 取页；
--   3) 目标页没技能就退回第 1 页，避免整条空着。
-- Page() 每次刷新会被调很多次，加 0.2 秒缓存。


local pageNow, pageT = 1, -100
local stealthNow, stealthT = false, -100

local function RefreshStealth()
  local now = Now()
  if now - stealthT < 0.2 then return stealthNow end
  stealthT = now
  local st = false
  if type(UnitBuff) == "function" then
    local i = 1
    while i < 32 do
      local ok, icon = pcall(UnitBuff, "player", i)
      if not ok or not icon then break end
      if type(icon) == "string" then
        local l = string.lower(icon)
        if string.find(l, "ability_stealth", 1, true) or string.find(l, "\\stealth", 1, true) then
          st = true
          break
        end
      end
      i = i + 1
    end
  end
  stealthNow = st
  return st
end

local function clientPage()
  local v = tonumber(U.G("CURRENT_ACTIONBAR_PAGE"))
  if v then return v end
  if type(GetActionBarPage) == "function" then
    local ok, r = pcall(GetActionBarPage)
    if ok then return tonumber(r) end
  end
  return 1
end

local function pageHasActions(p)
  if type(GetActionTexture) ~= "function" then return true end
  local base = (p - 1) * SLOTS
  local i
  for i = 1, SLOTS do
    local ok, t = pcall(GetActionTexture, base + i)
    if ok and type(t) == "string" and t ~= "" then return true end
  end
  return false
end

local function Page()
  local now = Now()
  if now - pageT < 0.2 then return pageNow end
  pageT = now
  local p
  if RefreshStealth() then
    p = 7
  else
    p = clientPage()
    if type(p) ~= "number" or p < 1 or p > 7 then p = 1 end
    if p ~= 1 and not pageHasActions(p) then p = 1 end
  end
  pageNow = p
  return p
end

local function SlotOf(barIndex, i)
  -- 第 1 条跟着客户端当前页（含潜行/姿态），其余条固定页码
  if barIndex == 1 then return i + (Page() - 1) * SLOTS end
  return (barIndex - 1) * SLOTS + i
end

local function Kill(f)
  if not f then return end
  if f.SetAlpha then pcall(f.SetAlpha, f, 0) end
  if f.EnableMouse then pcall(f.EnableMouse, f, false) end
  if f.Hide then pcall(f.Hide, f) end
  if not f.__uupHooked and f.HookScript then
    f.__uupHooked = true
    pcall(f.HookScript, f, "OnShow", function(self)
      if U.DB.modBar == false then return end
      if BarsOff and BarsOff() then return end   -- 用原生动作条时不能把它藏掉
      if self and self.Hide then pcall(self.Hide, self) end
    end)
  end
end

-- UUI 动作条素材：边框 + 可选底板
local ACTIONBAR_BORDER = "Interface\\AddOns\\unrealUI\\media\\Textures\\modern-wow\\actionbar\\button-border"
local ACTIONBAR_FACE = "Interface\\AddOns\\unrealUI\\media\\Textures\\modern-wow\\actionbar\\button"
local ACTIONBAR_HIGHLIGHT = "Interface\\AddOns\\unrealUI\\media\\Textures\\modern-wow\\actionbar\\button-highlight"
local function UUIBorder(parent)
  local t = parent:CreateTexture(nil, "OVERLAY")
  t:SetTexture(ACTIONBAR_BORDER)
  t:SetAllPoints(parent)
  t:SetTexCoord(0, 1, 0, 1)
  parent.border = t
  return t
end
-- 加载时就已经决定用 Uplus 动作条的话，从这一刻起每帧压原生/UUI 按钮，
-- 不等 PLAYER_ENTERING_WORLD/屏幕就绪后再 ApplyBar（那会晚 0.5 秒）。
local nativeSuppressUntil = 0
if U.DB and U.DB.barsOff ~= true and U.DB.modBar ~= false then
  nativeSuppressUntil = Now() + 5
end
local function HideNative(force)
  if not force and U.__hideAt and (Now() - U.__hideAt) < 1 then return end
  U.__hideAt = Now()
  local n
  for n = 1, 12 do
    Kill(U.G("ActionButton" .. n))
    Kill(U.G("BonusActionButton" .. n))
    Kill(U.G("UnrealUIMobileActionButton" .. n))
    Kill(U.G("UnrealUIMobileExtraButton" .. n))
  end
  -- UUI 手机端额外动作条（SpellBar 3~5）只关按钮，不关锚点/根帧：
  -- 锚点由 UUI 自己维护，重新 Show 会让隐藏按钮/拖拽层继续拦截右侧触摸。
  for n = 1, 5 do
    local i
    for i = 1, 12 do
      Kill(U.G("UnrealUIMobileBar" .. n .. "Button" .. i))
    end
  end
  -- UUI 桌面端动作条（如果存在也一并关掉）
  for n = 1, 10 do
    local i
    for i = 1, 12 do
      Kill(U.G("UnrealUIActionBar" .. n .. "Button" .. i))
    end
  end
end
local function ArmNativeSuppress(sec)
  if not (U.DB and U.DB.barsOff ~= true and U.DB.modBar ~= false) then return end
  nativeSuppressUntil = Now() + (tonumber(sec) or 8)
  pcall(HideNative, true)
end

-- 关掉动作条模块时，把客户端原生的还原出来（尽量）
local function RestoreNative()
  local n, i
  -- 原生按钮必须 Show；UUI 的按钮只还原透明度和鼠标，是否显示交给 UUI 自己，
  -- 否则会把 UUI 已经隐藏的按钮/条重新 Show 出来挡住右侧滑动。
  local names = { "ActionButton", "BonusActionButton", "UnrealUIMobileActionButton", "UnrealUIMobileExtraButton" }
  for n = 1, 12 do
    for i = 1, 4 do
      local f = U.G(names[i] .. n)
      if f then
        if f.SetAlpha then pcall(f.SetAlpha, f, 1) end
        if f.EnableMouse then pcall(f.EnableMouse, f, true) end
        if i <= 2 and f.Show then pcall(f.Show, f) end
      end
    end
  end
  local function restore(f)
    if not f then return end
    if f.SetAlpha then pcall(f.SetAlpha, f, 1) end
    if f.EnableMouse then pcall(f.EnableMouse, f, true) end
  end
  for n = 1, 5 do
    for i = 1, 12 do restore(U.G("UnrealUIMobileBar" .. n .. "Button" .. i)) end
  end
  for n = 1, 10 do
    for i = 1, 12 do restore(U.G("UnrealUIActionBar" .. n .. "Button" .. i)) end
  end
end

local function BuildBar(n)
  if bars[n] then return bars[n] end
  local bar = CreateFrame("Frame", "UplusBar" .. n, UIParent)
  bar.index = n
  -- 对话/飞行点等客户端窗口要盖在动作条上面，所以动作条压到 LOW
  bar:SetFrameStrata("LOW")
  if bar.SetFrameLevel then pcall(bar.SetFrameLevel, bar, 3) end

  -- 不做穿透拦截：条框本身不收鼠标，点击照常传到后面（拦了会挡住把手拖动）

  -- 不再有金色把手：整条盖一层透明拖动层
  local handle = CreateFrame("Button", nil, bar)
  pcall(handle.SetAllPoints, handle, bar)
  if handle.SetFrameStrata then pcall(handle.SetFrameStrata, handle, "HIGH") end
  if handle.SetFrameLevel then
    pcall(handle.SetFrameLevel, handle, (tonumber(bar:GetFrameLevel()) or 1) + 40)
  end
  handle:Hide()
  bar.handle = handle

  handle:SetScript("OnMouseDown", function()
    -- 锁定只挡换技能，不挡移动模式里拖动
    if not U.move then return end
    local cx, cy = GetCursorPosition()
    local sc = (UIParent:GetEffectiveScale()) or 1
    if sc <= 0 then sc = 1 end
    local a = U.DB.anchors[n]
    local ax = (type(a) == "table" and tonumber(a.x)) or 0
    local ay = (type(a) == "table" and tonumber(a.y)) or 0
    dragging[n] = { sx = cx / sc, sy = cy / sc, x = ax, y = ay }
  end)
  handle:SetScript("OnMouseUp", function()
    local d = dragging[n]
    dragging[n] = nil
    if d then DragFinish(n, d) end
  end)


  buttons[n] = buttons[n] or {}
  local i
  for i = 1, SLOTS do
    local b = CreateFrame("Button", "UplusBar" .. n .. "Btn" .. i, bar)
    b.barIndex, b.index = n, i
    b:SetWidth(46)
    b:SetHeight(46)

    local bg = b:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(b)
    bg:SetTexture(ACTIONBAR_FACE)
    bg:Hide()
    b.bg = bg

    local e0 = U.ActionBarIconInset(b:GetWidth())
    local ic = b:CreateTexture(nil, "ARTWORK")
    ic:SetPoint("TOPLEFT", b, "TOPLEFT", e0, -e0)
    ic:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -e0, e0)
    -- 裁掉技能图标自带的方框边，避免和外层 UUI 边框叠成双重边框。
    ic:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    b.icon = ic

    b.border = UUIBorder(b)

    local glow = b:CreateTexture(nil, "OVERLAY")
    glow:SetAllPoints(b)
    glow:SetTexture(ACTIONBAR_HIGHLIGHT)
    if glow.SetBlendMode then pcall(glow.SetBlendMode, glow, "ADD") end
    glow:SetAlpha(0)
    b.glow = glow

    local cd = b:CreateTexture(nil, "ARTWORK")
    cd:SetTexture(CDART)
    cd:SetPoint("TOPLEFT", b, "TOPLEFT", e0, -e0)
    cd:Hide()
    b.cd = cd

    local cnt = b:CreateFontString(nil, "OVERLAY", "NumberFontNormalLarge")
    cnt:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -2, 2)
    -- 右下角数量：比模板默认小一点
    pcall(function()
      local fn, sz = cnt:GetFont()
      if fn then cnt:SetFont(fn, math.max(9, (tonumber(sz) or 14) - 3), "OUTLINE") end
    end)
    cnt:SetText("")
    b.count = cnt

    -- 宏名称（非简洁模式显示，白色，字号大一点）
    local nm = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    nm:SetPoint("BOTTOM", b, "BOTTOM", 0, 2)
    nm:SetWidth(56)
    if nm.SetJustifyH then nm:SetJustifyH("CENTER") end
    if nm.SetTextColor then nm:SetTextColor(1, 1, 1) end
    if nm.SetFont then
      local okf, fn, fs = pcall(U.Method(nm, "GetFont"), nm)
      if okf and fn then pcall(nm.SetFont, nm, fn, 13, "OUTLINE") end
    end
    nm:SetText("")
    b.name = nm

    local cdt = b:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    cdt:SetPoint("CENTER", b, "CENTER", 0, 0)
    cdt:SetText("")
    cdt:Hide()
    pcall(function()
      local fn, sz = cdt:GetFont()
      if fn then cdt:SetFont(fn, (sz or 14) + 2, "OUTLINE") end
    end)
    b.cdTxt = cdt

    local sn = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    sn:SetPoint("TOPLEFT", b, "TOPLEFT", 3, -2)
    -- 角标：白色、比主题默认大一号（不加描边，描边会把颜色刷淡）
    if sn.SetTextColor then pcall(sn.SetTextColor, sn, 1, 1, 1) end
    pcall(function()
      local fn, sz = sn:GetFont()
      if fn then sn:SetFont(fn, (tonumber(sz) or 10) + 2, "") end
    end)
    sn:SetText(tostring(i))
    b.slotNum = sn

    -- 必须注册右键，否则触屏长按换算出来的 RightButton 收不到
    if b.RegisterForClicks then
      pcall(b.RegisterForClicks, b, "LeftButtonUp", "RightButtonUp")
    end
    b:SetScript("OnMouseDown", function()
      b.__pressAt = Now()
      b.__fired = nil
      b.__suppressClick = nil
      b.__tipShown = nil
      PressOn(b)
    end)
    b:SetScript("OnClick", function(a, b2)
      if U.move then return end
      local self = (type(a) == "table") and a or b
      local btn = (type(b2) == "string") and b2 or arg1
      if type(EVAL_RMB_BTN) == "function" then
        local okb, vb = pcall(EVAL_RMB_BTN, btn)
        if okb and type(vb) == "string" and vb ~= "" then btn = vb end
      end
      local slot = self.slot or SlotOf(self.barIndex, self.index)
      if self.__suppressClick then
        self.__suppressClick = nil
        return
      end
      if btn == "RightButton" then
        if U.DB.lock then
          local texR = (type(GetActionTexture) == "function") and GetActionTexture(slot) or nil
          if (type(texR) ~= "string" or texR == "") and U.Say then
            U.Say("动作条已锁定，请解锁替换技能")
          end
          return
        end
        if U.OpenPicker then U.OpenPicker(slot) end
        return
      end
      local tex = (type(GetActionTexture) == "function") and GetActionTexture(slot) or nil
      if type(tex) ~= "string" or tex == "" then
        -- 空格子：锁定时不弹选择器，只提示一下
        if U.DB.lock then
          if U.Say then U.Say("动作条已锁定，请解锁替换技能") end
          return
        end
        if U.OpenPicker then U.OpenPicker(slot) end
        return
      end
      -- 这一格如果是毒药 / 油 / 磨刀石 / 护甲片，直接点就按附魔逻辑走
      if U.WBFromSlot and U.WBFromSlot(slot) then return end
      if U.AutoStandNote then pcall(U.AutoStandNote, slot) end
      if type(UseAction) == "function" then pcall(UseAction, slot) end
    end)
    b:SetScript("OnMouseUp", function()
      b.__pressAt = nil
      b.__tipShown = nil
      PressOff(b)
      HideTip()
    end)
    b:SetScript("OnHide", function()
      b.__pressAt = nil
      b.__suppressClick = nil
      b.__fired = nil
      b.__tipShown = nil
      PressOff(b)
      HideTip()
    end)
    -- 悬停/点击都不弹说明，只在长按（0.6 秒）后弹，见下面的 tick

    buttons[n][i] = b
  end

  bars[n] = bar
  return bar
end

-- 旧格式换算成左下角绝对坐标（只做一次）
local function NormAnchor(n, w, h)
  local a = U.DB.anchors[n]
  if type(a) ~= "table" then return nil end
  if tonumber(a.x) and tonumber(a.y) then
    a.w, a.h = a.w or w, a.h or h
    return a
  end
  local uw, uh = U.ScreenSize()
  local na
  if tonumber(a.cx) and tonumber(a.cy) and uw > 0 and uh > 0 then
    -- 旧的中心偏移
    na = { x = uw / 2 + a.cx - w / 2, y = uh / 2 + a.cy - h / 2, w = w, h = h, ev = 3 }
  elseif tonumber(a.bx) and tonumber(a.by) then
    -- 更旧的左下角
    na = { x = a.bx, y = a.by, w = w, h = h, ev = 3 }
  end
  if not na then return nil end
  U.DB.anchors[n] = na
  U.Save()
  return na
end

local function ApplyAnchor(n, defX, defY)
  if not U.ScreenReady() then return end
  local bar = bars[n]
  if not bar then return end
  local w, h = BarSize(bar)

  local a = NormAnchor(n, w, h)
  if not a then
    -- 默认：右下角贴边，底部 84 起依次往上排（绝对坐标）
    a = { x = defX or 0, y = defY or 0, w = w, h = h, ev = 3 }
    U.DB.anchors[n] = a
    U.Save()
  end
  a.w, a.h = w, h

  -- 不在这里夹边：聊天框/键盘打开时客户端会临时改可见尺寸，
  -- 一夹就把条拉到中间。夹边只在拖动松手时做（DragFinish）
  bar:ClearAllPoints()
  bar:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", a.x, a.y)
end

-- 按配置算动作条显示宽高
local function BarDims(c)
  local cols = tonumber(c.cols) or 6
  local size = tonumber(c.size) or 58
  local gap = tonumber(c.gap) or 6
  local slots = tonumber(c.slots) or 12
  local sc = tonumber(c.scale) or 1
  if cols < 1 then cols = 1 end
  local rows = math.ceil(slots / cols)
  local sz, pad = size * sc, 5 * sc
  local gp = (U.ActionBarGap and U.ActionBarGap(sz, gap * sc)) or (gap * sc)
  return cols * sz + (cols - 1) * gp + pad * 2,
         rows * sz + (rows - 1) * gp + pad * 2
end

-- 改尺寸前先记下当前尺寸（只记，不动位置）
function U.SyncBarSize(n)
  local c = U.BarConf(n)
  local a = U.DB.anchors[n]
  if type(a) == "table" then
    local w, h = BarDims(c)
    a.w, a.h = w, h
  end
end

-- 改完尺寸后调：按差值补偿锚点，右下角不动（只在面板里改尺寸时调用，
-- 布局/重载一律不补偿，避免重载自己把条挪歪）
function U.KeepBarCorner(n)
  local c = U.BarConf(n)
  local w, h = BarDims(c)
  local a = U.DB.anchors[n]
  if type(a) == "table" and tonumber(a.x) and tonumber(a.y) then
    if tonumber(a.w) and tonumber(a.h) then
      a.x = a.x - (w - a.w)   -- 右边钉住（x + 宽 = 常数）
      -- 下边就是 y，高度变化不用动
    end
    a.w, a.h = w, h
  end
end

-- 独立按钮之间实际可见的竖向间距（按当前摆出来的位置算，不去读“间距”设置）。
-- 三个按钮按上下排序后，取水平重叠的相邻按钮的可见边框距离平均。
function U.IndependentVisualGap()
  if not U.DB or U.DB.extraOff == true then return nil end
  local list = {}
  local function add(frameName, pos)
    local f = U.G and U.G(frameName) or rawget(_G, frameName)
    if not f or (f.IsShown and not f:IsShown()) then return end
    if type(pos) ~= "table" or not tonumber(pos.cx) or not tonumber(pos.cy) then return end
    local w, h = tonumber(f:GetWidth()), tonumber(f:GetHeight())
    if not w or not h or w <= 0 or h <= 0 then return end
    list[#list + 1] = { x = tonumber(pos.cx), y = tonumber(pos.cy), w = w, h = h }
  end
  local e = U.DB.extra
  add("UplusExtrajump", e and e.jumpPos)
  add("UplusExtratarget", e and e.targetPos)
  add("UplusDismountBtn", U.DB.dmPos)
  if #list < 2 then return nil end
  table.sort(list, function(a, b) return a.y > b.y end)
  local sum, count = 0, 0
  local i
  for i = 1, #list - 1 do
    local a, b = list[i], list[i + 1]
    local overlap = math.min(a.x + a.w / 2, b.x + b.w / 2)
      - math.max(a.x - a.w / 2, b.x - b.w / 2)
    if overlap > 0 then
      local gap = (a.y - b.y) - (a.h + b.h) / 2
      if U.ExtraBorderInset then
        gap = gap + U.ExtraBorderInset(a.h) + U.ExtraBorderInset(b.h)
      end
      if gap >= 0 then sum, count = sum + gap, count + 1 end
    end
  end
  if count == 0 then return nil end
  return sum / count
end

-- 一键贴合：以第 1 条当前的右下角为基准，把显示着的条从下往上依次叠紧，
-- 条与条之间的间距跟独立按钮（跳跃/目标/上马）当前实际可见间距一致、右边对齐
function U.StackBars()
  local base = U.DB.anchors[1]
  local bar1 = bars[1]
  if type(base) ~= "table" or not bar1 then return end
  local stackGap = (U.IndependentVisualGap and U.IndependentVisualGap()) or Gap()
  local w1, h1 = BarSize(bar1)
  local right = (tonumber(base.x) or 0) + w1
  local y = tonumber(base.y) or 0
  local prevPad = bar1.pad or 0
  local c1 = U.BarConf and U.BarConf(1) or {}
  local sc1 = tonumber(c1.scale) or 1
  local prevInset = bar1.__inset
    or ((U.ExtraBorderInset and U.ExtraBorderInset((tonumber(c1.size) or 58) * sc1)) or 0)
  local n
  for n = 1, BARS do
    local bar = bars[n]
    if bar and U.DB.bars[n] ~= false and U.DB.modBar ~= false then
      local w, h = BarSize(bar)
      local x = right - w
      U.DB.anchors[n] = { x = x, y = y, w = w, h = h, ev = 3 }
      bar:ClearAllPoints()
      bar:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", x, y)
      -- 下一条的 y：扣掉两条各自的内边距和可见边框内缩，
      -- 动作条之间才是独立按钮的吸附间距。
      local padNext = bar.pad or 0
      local c = U.BarConf and U.BarConf(n) or {}
      local sc = tonumber(c.scale) or 1
      local insetNext = bar.__inset
        or ((U.ExtraBorderInset and U.ExtraBorderInset((tonumber(c.size) or 58) * sc)) or 0)
      y = y + h + stackGap - (prevPad + padNext) - (prevInset + insetNext)
      prevPad = padNext
      prevInset = insetNext
    end
  end
  U.Save()
end

function U.LayoutBar()
  if BarsOff() then return end
  local n
  local stackGap = (U.IndependentVisualGap and U.IndependentVisualGap()) or Gap()
  local stackY = 84   -- 底部起点（原来 110，用户嫌离屏幕边太远）
  local stackPad      -- 上一条的框内边距（第一条为空），算默认堆叠时扣掉
  local stackInset    -- 上一条的可见边框内缩，条与条之间也按可见边框算
  local ux1, ux2, uy1, uy2
  for n = 1, BARS do
    local c = U.BarConf(n)
    local size, gap, cols = c.size, c.gap, c.cols
    if not size then size = 46 end
    if not gap then gap = 6 end
    if not cols then cols = 6 end
    -- 每条显示的格子数（1-12），槽位映射不变，只是后面几格不显示
    local slots = tonumber(c.slots) or SLOTS
    if slots < 1 then slots = 1 elseif slots > SLOTS then slots = SLOTS end
    slots = math.floor(slots + 0.5)
    c.size, c.gap, c.cols, c.slots = size, gap, cols, slots
    local rows = math.ceil(slots / cols)
    local bar = BuildBar(n)
    -- 缩放不用 SetScale：这个客户端会给缩放框的 SetPoint 偏移再乘一次缩放，
    -- 位置全歪（之前「重载位移/条与条重叠」都是它）。改成把格子、间距、边距直接乘进去。
    local sc = tonumber(c.scale) or 1
    if sc < 0.3 then sc = 0.3 end
    local sz, gp, pad = size * sc, gap * sc, 5 * sc
    gp = (U.ActionBarGap and U.ActionBarGap(sz, gp)) or gp
    local bInset = (U.ExtraBorderInset and U.ExtraBorderInset(sz)) or 0
    bar:SetWidth(cols * sz + (cols - 1) * gp + pad * 2)
    bar:SetHeight(rows * sz + (rows - 1) * gp + pad * 2)
    bar:SetScale(1)
    local ba = tonumber(c.alpha) or 1
    if ba < 0.1 then ba = 0.1 elseif ba > 1 then ba = 1 end
    c.alpha = ba
    if bar.SetAlpha then pcall(bar.SetAlpha, bar, ba) end
    bar.pad = pad   -- 框内边距：贴边时要扣掉它，视觉缝才和跳目一致
    bar.__inset = bInset
    bar.slots = slots
    local i
    for i = 1, SLOTS do
      local btn = buttons[n][i]
      if i <= slots then
        btn:SetAlpha(1)
        if btn.EnableMouse then pcall(btn.EnableMouse, btn, true) end
        btn:SetWidth(sz)
        btn:SetHeight(sz)
        local col = (i - 1) % cols
        -- 和原生一样从上往下数：1 在左上角，向右排满一行再排下一行
        local row = math.floor((i - 1) / cols)
        btn:ClearAllPoints()
        btn:SetPoint("TOPLEFT", bar, "TOPLEFT", pad + col * (sz + gp), -pad - row * (sz + gp))
        -- 图标只缩到 UUI 边框四角实线下面，避免方角露到边框外；贴图本身不裁切。
        btn.__edge = U.ActionBarIconInset(sz)
        if btn.icon then
          btn.icon:ClearAllPoints()
          btn.icon:SetPoint("TOPLEFT", btn, "TOPLEFT", btn.__edge, -btn.__edge)
          btn.icon:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -btn.__edge, btn.__edge)
        end
        if btn.cd then
          btn.cd:ClearAllPoints()
          btn.cd:SetPoint("TOPLEFT", btn, "TOPLEFT", btn.__edge, -btn.__edge)
        end
        btn.cd:SetWidth(math.max(6, sz - 2 * btn.__edge))
        btn.cd:SetHeight(math.max(6, sz - 2 * btn.__edge))
      else
        -- 超出总数：透明、不受鼠标，叠在条中间（父框显示/隐藏不会再把它带出来）
        btn:SetAlpha(0)
        if btn.EnableMouse then pcall(btn.EnableMouse, btn, false) end
        btn:ClearAllPoints()
        btn:SetPoint("CENTER", bar, "CENTER", 0, 0)
      end
    end
    local hDisp = rows * sz + (rows - 1) * gp + pad * 2
    local wDisp = cols * sz + (cols - 1) * gp + pad * 2
    local uw, uh = U.ScreenSize()
    -- 默认：右下角贴边（x = 屏宽 - 条宽），底部 84 起依次往上排（绝对坐标）
    local defX = uw - wDisp
    local defY = stackY
    -- 默认位置也夹在屏幕里：格子调大 / 每行数量变少时，上面几条不至于顶出屏幕
    defX, defY = ClampXY(defX, defY, wDisp, hDisp)
    -- 默认堆叠也按「格子到格子」的间距算：扣掉两条各自的内边距
    local prevPad = stackPad or pad       -- 第一条没有上一条，按自身内边距算
    local prevInset = stackInset or bInset
    -- 动作条之间的间距跟独立按钮的吸附间距一致。
    stackY = stackY + hDisp + stackGap - prevPad - pad - prevInset - bInset
    stackPad = pad
    stackInset = bInset
    ApplyAnchor(n, defX, defY)
    local aNow = U.DB.anchors[n]
    if type(aNow) == "table" then
      local dw, dh = BarDims(c)
      aNow.w, aNow.h = dw, dh
    end
    -- LayoutBar 也可能被单独调用（比如重置位置）：隐藏条不要留到下一帧。
    if U.DB.modBar == false or U.DB.bars[n] == false then
      bar:Hide()
      if bar.handle then pcall(bar.handle.Hide, bar.handle) end
    end
  end

  if U.DB.simple then pcall(U.RefreshBar) end
end

-- 冷却绘制单独抽出来：快速轮询只跑这一段，扫光才跟得上
local function UpdateCd(btn)
  local slot = btn.slot
  if not slot then return end
  local rem, dur = U.CdInfo(slot)
  -- 真冷却（非 GCD）结束的那一下给个提示光
  if dur > 1.6 and rem > 0 then
    btn.__wasCd = true
  elseif btn.__wasCd then
    btn.__wasCd = nil
    FlashReady(btn)
  end
  if rem > 0 and dur > 0 then
    local frac = rem / dur
    if frac > 1 then frac = 1 elseif frac < 0 then frac = 0 end
    setCdFrame(btn, frac)
    btn.cd:Show()
    -- GCD 级（<=1.6 秒）不显示数字；60 秒以上显示分钟；
    -- 最后 3 秒才显示一位小数，之前都是整秒（向上取整，读起来跟原生一致）
    if dur <= 1.6 then
      btn.cdTxt:SetText("")
    elseif rem >= 60 then
      btn.cdTxt:SetText(string.format("%dm", math.floor(rem / 60)))
    elseif rem > 3 then
      btn.cdTxt:SetText(tostring(math.ceil(rem)))
    elseif rem >= 0.1 then
      btn.cdTxt:SetText(string.format("%.1f", rem))
    else
      btn.cdTxt:SetText("")
    end
    if btn.cdTxt:GetText() ~= "" then btn.cdTxt:Show() else btn.cdTxt:Hide() end
  else
    btn.cd:Hide()
    btn.cdTxt:Hide()
  end
end

local function UpdateButton(btn)
  local slot = SlotOf(btn.barIndex, btn.index)
  btn.slot = slot
  local tex
  if type(GetActionTexture) == "function" then
    local ok, t = pcall(GetActionTexture, slot)
    if ok then tex = t end
  end
  local empty = not (type(tex) == "string" and tex ~= "")
  if empty then
    btn.icon:Hide()
  else
    -- SetTexture 会重置 SetTexCoord，只有换了图才设
    if btn.__tex ~= tex then
      btn.__tex = tex
      btn.icon:SetTexture(tex)
      btn.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    end
    btn.icon:Show()
  end
  if btn.bg then
    if U.DB.bg and not (U.DB.simple and empty) then btn.bg:Show() else btn.bg:Hide() end
  end
  if btn.name then
    local an = (type(GetActionText) == "function") and GetActionText(slot) or nil
    if not U.DB.simple and type(an) == "string" and an ~= "" then
      btn.name:SetText(an)
      btn.name:SetWidth(math.max(24, (btn:GetWidth() or 44) - 4))
      btn.name:Show()
    else
      btn.name:SetText("")
      btn.name:Hide()
    end
  end
  if btn.slotNum then
    -- 简洁模式也把左上角的槽位角标藏掉（物品数量照常显示）
    if U.DB.slotNums and not U.DB.simple then btn.slotNum:Show() else btn.slotNum:Hide() end
  end
  if U.DB.simple and empty then
    btn:SetAlpha(0)
  else
    btn:SetAlpha(1)
  end
  if empty then
    U.Tint(btn, "ok")
  else
    local hasTarget = true
    if type(UnitExists) == "function" then hasTarget = UnitExists("target") and true or false end
    U.Tint(btn, U.ActionState(slot, tex, not hasTarget))
  end
  local cnt = U.Count(slot, tex)
  if cnt > 1 then
    btn.count:SetText(tostring(cnt))
    btn.count:Show()
  else
    btn.count:SetText("")
    btn.count:Hide()
  end

  UpdateCd(btn)
end

function U.RefreshBar()
  if BarsOff() then return end
  local n, i
  for n = 1, BARS do
    local bar = bars[n]
    if bar and bar:IsShown() then
      local slots = bar.slots or SLOTS
      for i = 1, slots do UpdateButton(buttons[n][i]) end
    end
  end
end

function U.ApplyBar()
  if BarsOff() then
    local n
    for n = 1, BARS do
      local bar = bars[n]
      if bar then
        bar:Hide()
        if bar.handle then bar.handle:Hide() end
      end
    end
    if HideTip then pcall(HideTip) end
    RestoreNative()
    return
  end
  U.LayoutBar()
  local n
  for n = 1, BARS do
    local bar = bars[n]
    local on = U.DB.bars[n] ~= false and U.DB.modBar ~= false
    if on then bar:Show() else bar:Hide() end
    if bar.handle then
      if U.move then
        if bar.handle.EnableMouse then pcall(bar.handle.EnableMouse, bar.handle, true) end
        pcall(bar.handle.Show, bar.handle)
      else
        if bar.handle.EnableMouse then pcall(bar.handle.EnableMouse, bar.handle, false) end
        pcall(bar.handle.Hide, bar.handle)
      end
    end
  end
  -- 简洁模式会在 LayoutBar 里先被统一设成不透明；这里在同一帧立刻
  -- 重新按空格/空条的规则隐藏，避免调大小时空格和隐藏条闪一下。
  if U.DB.simple then pcall(U.RefreshBar) end
  if U.DB.modBar == false then
    RestoreNative()
  else
    HideNative(true)
    -- 重载后客户端原生动作按钮可能晚一点才建出来；接下来几秒每帧补压一次，
    -- 别等 0.25 秒轮询才隐藏（用户会看到原生条闪一下再消失）
    nativeSuppressUntil = Now() + 8
  end
end

function U.OnBarMoveChanged()
  local n
  for n = 1, BARS do
    if bars[n] and bars[n].handle then
      local hd = bars[n].handle
      if U.move then
        if hd.EnableMouse then pcall(hd.EnableMouse, hd, true) end
        pcall(hd.Show, hd)
      else
        if hd.EnableMouse then pcall(hd.EnableMouse, hd, false) end
        pcall(hd.Hide, hd)
      end
    end
  end
end



-- 建条/扫描放到进图后的第一帧，别卡在进图那一帧（登录和进图只做一次）
-- ===== 让 UnrealUI 的“添加到动作条”认得我们的格子 =====
-- UUI 角色/背包面板的「添加到动作条」会进入 barPicker：它按 HUD 上的按钮
-- 位置铺一层可点的 catcher，点哪格就 PlaceAction 到那个槽。
-- 原生按钮被我们藏了（IsShown=false），barPicker 量不到位置 → 没有任何可点
-- 目标 → 按钮看起来“没反应”。这里把我们的动作条格子喂给它。
local function InstallPickerHook()
  -- 动作条隐藏是 Uplus 动作条能用的前提（uuioff 也保留）；选择器必须跟着一起工作
  local m = rawget(_G, "UnrealUIMobile")
  local bp = type(m) == "table" and m.barPicker or nil
  if type(bp) ~= "table" or type(bp.Targets) ~= "function" then return false end
  if bp.__uupTargets then return true end
  bp.__uupTargets = true
  local orig = bp.Targets
  bp.Targets = function(...)
    local list = orig(...)
    if type(list) ~= "table" then list = {} end
    local seen = {}
    local i
    for i = 1, table.getn(list) do
      local a = list[i] and list[i].action
      if a then seen[a] = true end
    end
    local bn, bi
    for bn = 1, BARS do
      local b2 = bars and bars[bn]
      if b2 and b2:IsShown() and buttons and buttons[bn] then
        for bi = 1, SLOTS do
          local btn = buttons[bn][bi]
          if btn and btn:IsShown() then
            local action = btn.slot or SlotOf(bn, bi)
            if action and not seen[action] then
              local x, y, size = nil, nil, nil
              if type(bp.Measure) == "function" then
                local okm, mx, my, ms = pcall(bp.Measure, btn)
                if okm then x, y, size = mx, my, ms end
              end
              if x then
                seen[action] = true
                list[table.getn(list) + 1] = { x = x, y = y, size = size, action = action }
              end
            end
          end
        end
      end
    end
    return list
  end
  return true
end

U.On("PLAYER_LOGIN", function() ArmNativeSuppress(8) end)
U.On("PLAYER_ENTERING_WORLD", function()
  -- 进图当下先压一次，别等下一帧的 ApplyBar。
  ArmNativeSuppress(8)
  U.Defer("bars", function()
    pcall(U.ReloadItems)
    pcall(U.ApplyBar)
  end)
  pcall(InstallPickerHook)
end)

U.TickEvery("bar_pickerhook", 2, function()
  pcall(InstallPickerHook)
end)
U.On("ACTIONBAR_PAGE_CHANGED", function() pcall(U.ApplyBar) pcall(U.RefreshBar) end)
-- 进出潜行 / 变形切换奖励条
U.On("UPDATE_BONUS_ACTIONBAR", function() pcall(U.RefreshBar) end)
-- 战士换姿态（战斗/防御/狂暴）切页码
U.On("UPDATE_SHAPESHIFT_FORM", function() pcall(U.RefreshBar) end)
U.On("PLAYER_ENTER_COMBAT", function() pcall(U.RefreshBar) end)
U.On("ACTIONBAR_SLOT_CHANGED", function() pcall(U.RefreshBar) end)
U.On("BAG_UPDATE", function()
  pcall(U.WBRefreshBags)
  pcall(U.OnBagChanged)
end)

-- 冷却快刷：0.1 秒一次，只画扫光和秒数（不动图标/数量/着色）
U.TickEvery("bar_cd", 0.1, function()
  if U.DB.modBar == false then return end
  local bn, bi
  for bn = 1, BARS do
    local bar = bars[bn]
    if bar and bar:IsShown() then
      for bi = 1, (bar.slots or SLOTS) do
        local btn = buttons[bn][bi]
        if btn and btn:IsShown() then UpdateCd(btn) end
      end
    end
  end
end)

U.TickEvery("bar_longpress", 0.25, function()
  -- 关掉动作条时不要碰客户端原生的按钮（这里以前无条件 HideNative，会把原生藏掉）
  if BarsOff() or U.DB.modBar == false then return end
  -- 长按 3 秒换技能：全局轮询，不依赖按钮自己的 OnUpdate
  local bn, bi
  for bn = 1, BARS do
    local bar = bars[bn]
    if bar and bar:IsShown() then
      for bi = 1, (bar.slots or SLOTS) do
        local btn = buttons[bn][bi]
        local t = btn and btn.__pressAt
        if t and not btn.__fired and not btn.__tipShown and (Now() - t) >= 0.55 then
          btn.__tipShown = true
          if not U.move then
            local sl = btn.slot or SlotOf(bn, bi)
            ShowTip(btn, ResolveSlot(btn, sl))
          end
        end
        if t and not btn.__fired and (Now() - t) >= 3 then
          btn.__fired = true
          btn.__suppressClick = true
          HideTip()
          -- 锁定后长按不再弹选择器（免得误触改格子）
          if not U.move and not U.DB.lock and U.OpenPicker then
            pcall(U.OpenPicker, btn.slot or SlotOf(bn, bi))
          end
        end
      end
    end
  end
  HideNative()
  pcall(U.RefreshBar)


end)

-- 重载/登录后每帧压一次原生及 UUI 动作条按钮。登录时存档可能比插件晚加载，
-- 所以进入 Uplus 动作条模式时重新给一段压制窗口，避免 UUI 条先露出来。
local suppressModeOn = false
U.Tick(function()
  if BarsOff() or U.DB.modBar == false then
    suppressModeOn = false
    return
  end
  if not suppressModeOn then
    suppressModeOn = true
    nativeSuppressUntil = Now() + 8
  end
  if Now() > nativeSuppressUntil then return end
  pcall(HideNative, true)
end)

-- UUI 第 1 页 9/10 格（mobile/hudextra.lua）是延迟创建的：等 HUD 可见且第 1 页
-- 才 CreateFrame，加载时帧还不存在，HideNative 里的 OnShow 钩子挂不上。这里每帧
-- 只查这两个名字，帧一出现就立刻 Kill（透明/禁鼠标/隐藏并挂 OnShow），之后 UUI
-- 再 Show 也会马上被藏。
local uuiLateNames = { "UnrealUIMobileActionButton9", "UnrealUIMobileActionButton10" }
U.Tick(function()
  if BarsOff() or U.DB.modBar == false then return end
  local i
  for i = 1, 2 do
    local f = U.G(uuiLateNames[i])
    if f then
      if not f.__uupHooked then
        Kill(f)
      elseif f.IsShown then
        local ok, shown = pcall(f.IsShown, f)
        if ok and shown then Kill(f) end
      end
    end
  end
end)

-- 拖动动作条：全局轮询、中心点跟手，不依赖条自己的 OnUpdate
U.Tick(function()
  local n
  for n = 1, BARS do
    local d = dragging[n]
    if d then
      local bar = bars[n]
      if not bar then
        dragging[n] = nil
      else
        local down = true
        if type(IsMouseButtonDown) == "function" then
          local ok, v = pcall(IsMouseButtonDown, "LeftButton")
          if ok then down = v end
        end
        if not down then
          dragging[n] = nil
          DragFinish(n, d)
        else
          local gx, gy = GetCursorPosition()
          local sc = (UIParent:GetEffectiveScale()) or 1
          if sc <= 0 then sc = 1 end
          gx, gy = gx / sc, gy / sc
          local nx = (d.x or 0) + (gx - (d.sx or 0))
          local ny = (d.y or 0) + (gy - (d.sy or 0))
          nx, ny = SnapBarPos(n, nx, ny)
          -- 顶到屏幕边就停
          local bw0, bh0 = BarSize(bar)
          nx, ny = ClampXY(nx, ny, bw0, bh0)
          d.lx, d.ly = nx, ny
          bar:ClearAllPoints()
          bar:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", nx, ny)
        end
      end
    end
  end
end)

-- 屏幕尺寸就绪后补一次摆放（登录早期 UIParent 可能还没有尺寸）
local placedOnce = false
U.Tick(function()
  if placedOnce or not U.ScreenReady() then return end
  placedOnce = true
  pcall(U.ApplyBar)
  if U.ApplyExtra then pcall(U.ApplyExtra) end
end)
