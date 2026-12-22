-- Uplus 动作格状态：四态着色 / 射程 / 资源 / 物品数量 / 终结技 / 冷却
Uplus = Uplus or {}
local U = Uplus

local Now = U.Now

local TINT = {
  ok    = { 1.0, 1.0, 1.0 },
  mana  = { 0.5, 0.5, 1.0 },
  no    = { 0.4, 0.4, 0.4 },
  range = { 0.78, 0.30, 0.28 },   -- 超距：暗红（比 1.0/0.1/0.1 柔和，不压成偏黑）
}
U.TINT = TINT

-- ===== 可用性（0.1 秒缓存） =====
local function Usable(slot)
  if type(IsUsableAction) ~= "function" then return true, false end
  local now = Now()
  U._usC = U._usC or {}
  local c = U._usC[slot]
  if c and now - c[3] < 0.1 then return c[1], c[2] end
  local ok, u, nm = pcall(IsUsableAction, slot)
  if not ok then return true, false end
  local usable = true
  if u == 0 or u == false then usable = false end
  local noMana = (nm == 1 or nm == true) and true or false
  U._usC[slot] = { usable, noMana, now }
  return usable, noMana
end

local function Range(slot)
  if type(IsActionInRange) ~= "function" then return nil end
  local now = Now()
  U._rgC = U._rgC or {}
  local c = U._rgC[slot]
  if c and now - c[2] < 0.15 then return c[1] end
  local ok, v = pcall(IsActionInRange, slot)
  local rng = ok and v or nil
  U._rgC[slot] = { rng, now }
  return rng
end

-- 当前目标是敌对还是友方
local function TargetSide()
  local fn = (U.GetGlobal and U.GetGlobal("UnitCanAttack")) or UnitCanAttack
  if type(fn) == "function" then
    local ok, v = pcall(fn, "player", "target")
    if ok then return v and "attack" or "help" end
  end
  return "x"
end

-- ===== 终结技：0 连击点时压暗 =====
local FIN_ICONS = {
  ["Interface\\Icons\\Ability_Rogue_Eviscerate"] = true,
  ["Interface\\Icons\\Ability_Rogue_Rupture"] = true,
  ["Interface\\Icons\\Ability_Rogue_KidneyShot"] = true,
  ["Interface\\Icons\\Ability_Rogue_ExposeArmor"] = true,
  ["Interface\\Icons\\Ability_Rogue_SliceDice"] = true,
  ["Interface\\Icons\\Ability_Druid_FerociousBite"] = true,
  ["Interface\\Icons\\Ability_GhoulFrenzy"] = true,
}
local FIN_NAMES = {
  [U.L("剔骨")] = true, [U.L("割裂")] = true, [U.L("肾击")] = true, [U.L("破甲")] = true,
  [U.L("凶猛撕咬")] = true, [U.L("撕扯")] = true,
  ["Eviscerate"] = true, ["Rupture"] = true, ["Kidney Shot"] = true,
  ["Expose Armor"] = true, ["Ferocious Bite"] = true, ["Rip"] = true,
}
local finCache, finCls, finNext = {}, nil, 0

local function IsComboClass()
  local now = Now()
  if finCls == nil or now >= finNext then
    finNext = now + 5
    local c = ""
    if type(UnitClass) == "function" then
      local ok, _, v = pcall(UnitClass, "player")
      if ok and type(v) == "string" then c = string.lower(v) end
    end
    finCls = (c == "rogue" or c == "druid")
  end
  return finCls
end

local function TooltipLines(slot)
  local out = {}
  if type(GameTooltip) ~= "table" or type(GameTooltip.SetAction) ~= "function" then return out end
  -- 玩家正在悬停看东西时不要抢 GameTooltip
  if type(GameTooltip.IsShown) == "function" then
    local okS, shown = pcall(U.Method(GameTooltip, "IsShown"), GameTooltip)
    if okS and shown then return out end
  end
  pcall(function()
    GameTooltip:SetOwner(UIParent, "ANCHOR_NONE")
    GameTooltip:SetAction(slot)
    local n = 0
    if type(GameTooltip.NumLines) == "function" then n = GameTooltip:NumLines() or 0 end
    local i
    for i = 1, n do
      local fs = U.G("GameTooltipTextLeft" .. i)
      local t = fs and fs.GetText and fs:GetText()
      if type(t) == "string" and t ~= "" then out[#out + 1] = t end
    end
  end)
  if type(GameTooltip) == "table" and GameTooltip.Hide then pcall(GameTooltip.Hide, GameTooltip) end
  return out
end

local helpCache = {}
-- 增益技能（真言术：韧、恢复、盾…）的提示会写“提高/恢复/吸收”，攻击技能写
-- “造成/伤害”。这个客户端没有 IsHarmfulSpell/IsHelpfulSpell，只能从技能提示
-- 认；只对超距结果 0/false 的技能扫一次，并按技能贴图缓存。
local HARMFUL_WORDS = { U.L("造成"), "deals", "inflict", "causes" }
local HELPFUL_WORDS = { U.L("提高"), U.L("恢复"), U.L("增加"), U.L("吸收"), U.L("增益"), U.L("祝福"), U.L("庇护"), U.L("治疗"),
  U.L("耐力"), U.L("智力"), U.L("精神"), U.L("力量"), U.L("敏捷"), U.L("护甲"), U.L("抗性"), "heal", "restore",
  "increase", "absorb", "buff", "stamina", "intellect", "spirit", "armor", "resist" }
local function ActionHelpful(slot, tex)
  local key = tostring(tex or slot)
  local c = helpCache[key]
  if c == true or c == false then return c end
  if c == "?" then return nil end
  local lines = TooltipLines(slot)
  if #lines == 0 then return nil end
  local text = string.lower(table.concat(lines, "\n"))
  local i
  for i = 1, #HARMFUL_WORDS do
    if string.find(text, HARMFUL_WORDS[i], 1, true) then
      helpCache[key] = false
      return false
    end
  end
  for i = 1, #HELPFUL_WORDS do
    if string.find(text, HELPFUL_WORDS[i], 1, true) then
      helpCache[key] = true
      return true
    end
  end
  helpCache[key] = "?"
  return nil
end

local function IsFinisher(slot, tex)
  if not tex or not IsComboClass() then return false end
  local c = finCache[slot]
  if c and c.tex == tex then return c.fin end
  if type(U.DB.finCache) ~= "table" then U.DB.finCache = {} end
  local cached = U.DB.finCache[tex]
  if cached ~= nil then
    finCache[slot] = { tex = tex, fin = cached }
    return cached
  end
  local fin = FIN_ICONS[tex] and true or false
  local lines = TooltipLines(slot)
  local i
  for i = 1, #lines do
    local l = lines[i]
    if string.find(l, "Finishing move", 1, true)
       or string.find(l, U.L("终结技"), 1, true) then
      fin = true
    end
    local nm
    for nm in pairs(FIN_NAMES) do
      if string.find(l, nm, 1, true) then fin = true end
    end
    if fin then break end
  end
  if not fin then
    for i = 1, #lines do
      local low = string.lower(lines[i])
      if string.find(low, U.L("连击点"), 1, true) or string.find(low, "combo point", 1, true) then
        if string.find(low, U.L("每个"), 1, true) or string.find(low, U.L("每点"), 1, true)
           or string.find(low, U.L("终结"), 1, true) or string.find(low, U.L("消耗"), 1, true)
           or string.find(low, "finishing", 1, true) then
          fin = true
          break
        end
      end
    end
  end
  finCache[slot] = { tex = tex, fin = fin }
  U.DB.finCache[tex] = fin
  local n = 0
  local k
  for k in pairs(U.DB.finCache) do n = n + 1 end
  if n > 120 then U.DB.finCache = { [tex] = fin } end
  return fin
end

-- ===== 物品格：本客户端 GetActionCount 恒为 0，用背包反查 =====
U.itemByTex = U.itemByTex or {}
U.itemIdByName = U.itemIdByName or {}
if type(U.DB.slotItem) ~= "table" then U.DB.slotItem = {} end
if type(U.DB.slotName) ~= "table" then U.DB.slotName = {} end
if type(U.DB.itemNames) ~= "table" then U.DB.itemNames = {} end
local actNameCache, itemCntCache = {}, {}
local bagAt

function U.ScanBag()
  if type(GetContainerItemLink) ~= "function" or type(GetContainerItemInfo) ~= "function" then return end
  local now = Now()
  if bagAt and now - bagAt < 1 then return end
  bagAt = now
  -- 名字表别无限长
  local known = 0
  local kk
  for kk in pairs(U.DB.itemNames) do known = known + 1 end
  if known > 600 then U.DB.itemNames = {} end
  local byTex, byName, byId = {}, {}, {}
  local bag
  for bag = 0, 4 do
    local n = 0
    local ok, v = pcall(GetContainerNumSlots, bag)
    if ok then n = tonumber(v) or 0 end
    local s
    for s = 1, n do
      local link = GetContainerItemLink(bag, s)
      if link then
        local tex = GetContainerItemInfo(bag, s)
        local id = string.match(link, "item:(%d+)")
        if tex and id then
          id = tonumber(id)
          byTex[tex] = id
          byId[id] = { bag = bag, slot = s }
          local nm = string.match(link, "%[(.-)%]")
          if nm then
            byName[nm] = id
            U.DB.itemNames[nm] = id
          end
        end
      end
    end
  end
  U.itemByTex, U.itemIdByName, U.itemSlotOf = byTex, byName, byId
end

function U.ItemCount(id)
  if not id or type(GetItemCount) ~= "function" then return 0 end
  local now = Now()
  local e = itemCntCache[id]
  if e and now - e.t < 1 then return e.v end
  local v = tonumber(GetItemCount(id)) or 0
  itemCntCache[id] = { v = v, t = now }
  return v
end

function U.ActionName(slot, tex)
  local key = slot .. "|" .. tex
  local nm = actNameCache[key]
  if nm ~= nil then return nm or nil end
  -- 提示框正显示着（玩家悬停在别的东西上）就别抢它，下次刷新再取名字
  if type(GameTooltip) == "table" and type(GameTooltip.IsShown) == "function" then
    local okS, shown = pcall(U.Method(GameTooltip, "IsShown"), GameTooltip)
    if okS and shown then return nil end
  end
  nm = false
  if type(GameTooltip) == "table" and type(GameTooltip.SetAction) == "function" then
    pcall(function()
      GameTooltip:SetOwner(UIParent, "ANCHOR_NONE")
      GameTooltip:SetAction(slot)
      local fs = U.G("GameTooltipTextLeft1")
      local t = fs and fs.GetText and fs:GetText()
      if type(t) == "string" and t ~= "" then nm = t end
    end)
    pcall(GameTooltip.Hide, GameTooltip)
  end
  actNameCache[key] = nm
  return nm or nil
end

function U.ActionItemId(slot, tex)
  if not tex or not slot then return nil end
  local key = slot .. "|" .. tex
  local nm = U.ActionName(slot, tex)
  if nm then
    local id = (U.itemIdByName and U.itemIdByName[nm]) or U.DB.itemNames[nm]
    if id then
      U.DB.slotItem[key] = id
      U.DB.slotName[key] = nm
      return id
    end
    if U.DB.slotItem[key] and U.DB.slotName[key] == nm then return U.DB.slotItem[key] end
    return nil
  end
  local quick = U.itemByTex[tex]
  if quick then U.DB.slotItem[key] = quick return quick end
  return U.DB.slotItem[key]
end

function U.ReloadItems()
  actNameCache = {}
  itemCntCache = {}
  bagAt = nil
  pcall(U.ScanBag)
end

-- ===== 最终状态 =====
function U.ActionState(slot, tex, skipRange)
  local itemId = tex and U.ActionItemId(slot, tex) or nil
  if itemId and U.ItemCount(itemId) < 1 then return "no" end
  local usable, noMana = Usable(slot)
  local rng
  if not itemId and not skipRange then
    rng = Range(slot)
    if (rng == 0 or rng == false) and tex then
      local side = TargetSide()
      local helpful = ActionHelpful(slot, tex)
      if helpful ~= nil and ((side == "attack" and helpful) or (side == "help" and not helpful)) then
        rng = nil
      end
    end
  end
  if rng == 0 or rng == false then return "range" end
  if noMana then return "mana" end
  if not usable then return "no" end
  if tex and IsFinisher(slot, tex) then
    local cp = 0
    if type(GetComboPoints) == "function" then
      local ok, v = pcall(GetComboPoints)
      if ok then cp = tonumber(v) or 0 end
    end
    if cp < 1 then return "no" end
  end
  return "ok"
end

-- 冷却：返回剩余秒、总时长
-- 这个客户端即使没进冷却也会返回一对哨兵值，必须确认“真的在走”，
-- 否则每个格子都会画一帧扫光切片（表现为图标中间一条灰带）。
function U.CdInfo(slot)
  local start, dur = 0, 0
  if type(GetActionCooldown) == "function" then
    local ok, s, d = pcall(GetActionCooldown, slot)
    if ok then start, dur = tonumber(s) or 0, tonumber(d) or 0 end
  end
  -- 物品动作（装备 / 任务物品这类）在这台客户端上 GetActionCooldown 可能一直是 0，
  -- 改从物品本身取冷却；两个都取，哪个剩余时间长用哪个。
  local now = Now()
  local rem = (start and dur and dur > 0.05 and start > 0) and (start + dur - now) or 0
  if rem <= 0 then
    local tex = nil
    if type(GetActionTexture) == "function" then
      local okt, t = pcall(GetActionTexture, slot)
      if okt then tex = t end
    end
    if type(U.ScanBag) == "function" then pcall(U.ScanBag) end
    local id = (type(U.ActionItemId) == "function") and U.ActionItemId(slot, tex) or nil
    if id then
      -- 1) 按物品 ID 取冷却
      if type(GetItemCooldown) == "function" then
        local oki, s2, d2 = pcall(GetItemCooldown, id)
        if oki then
          s2, d2 = tonumber(s2) or 0, tonumber(d2) or 0
          if s2 > 0 and d2 > 0.05 then
            start, dur = s2, d2
            rem = s2 + d2 - now
          end
        end
      end
      -- 2) 还拿不到就按背包里的那个格子取（这台客户端对物品基本只认这个）
      if rem <= 0 and type(GetContainerItemCooldown) == "function"
         and type(U.itemSlotOf) == "table" then
        local at = U.itemSlotOf[id]
        if at then
          local okc, s3, d3 = pcall(GetContainerItemCooldown, at.bag, at.slot)
          if okc then
            s3, d3 = tonumber(s3) or 0, tonumber(d3) or 0
            if s3 > 0 and d3 > 0.05 then
              start, dur = s3, d3
              rem = s3 + d3 - now
            end
          end
        end
      end
    end
  end
  if not (rem and dur and dur > 0.05 and rem > 0) then return 0, 0 end
  local cooling = (start <= now - 0.1) or (rem < dur - 0.1)
  if not cooling then return 0, 0 end
  return rem, dur
end

function U.Count(slot, tex)
  local n = 0
  if type(GetActionCount) == "function" then
    local ok, c = pcall(GetActionCount, slot)
    if ok then n = tonumber(c) or 0 end
  end
  if n < 1 and tex then
    local id = U.ActionItemId(slot, tex)
    if id then n = U.ItemCount(id) end
  end
  return n
end

function U.Tint(btn, state)
  if btn.__tint == state then return end
  btn.__tint = state
  local c = TINT[state] or TINT.ok
  if btn.icon and btn.icon.SetVertexColor then
    pcall(btn.icon.SetVertexColor, btn.icon, c[1], c[2], c[3])
  end
end

-- 背包变动：清缓存后重扫（ScanBag 自身有 1 秒节流）
function U.OnBagChanged()
  itemCntCache = {}
  pcall(U.ScanBag)
end

-- UnrealUI 的动作条（modules/actionbar.lua）和手机圆形按钮（mobile/roundbuttons.lua）
-- 自己也按 IsActionInRange 判超距并染红；它们会缓存这个全局函数，所以在 Uplus
-- 加载时把原函数包一层：敌对目标下增益技能、友方目标下攻击技能返回 nil（不适用），
-- 其余原样返回。这样不用改 UUI 文件也能修正它的超距红。
do
  local orig = (U.GetGlobal and U.GetGlobal("IsActionInRange")) or IsActionInRange
  -- /uup uuioff：不包全局，把超距红交还 UUI（Uplus 自己格子仍用 ActionState 的修正）
  if not (U.DB and U.DB.uuiOff) and type(orig) == "function" and not U._actionRangeWrapped then
    local wrapper = function(slot)
      local ok, v = pcall(orig, slot)
      if not ok then return nil end
      if v == 0 or v == false then
        local existsFn = (U.GetGlobal and U.GetGlobal("UnitExists")) or UnitExists
        local hasTarget = false
        if type(existsFn) == "function" then
          local okE, e = pcall(existsFn, "target")
          hasTarget = okE and e and true or false
        end
        if hasTarget then
          local tex
          local getTex = (U.GetGlobal and U.GetGlobal("GetActionTexture")) or GetActionTexture
          if type(getTex) == "function" then
            local okT, t = pcall(getTex, slot)
            if okT then tex = t end
          end
          local helpful = ActionHelpful(slot, tex)
          if helpful ~= nil then
            local side = TargetSide()
            if (side == "attack" and helpful) or (side == "help" and not helpful) then
              return nil
            end
          end
        end
      end
      return v
    end
    if U.SetGlobal then U.SetGlobal("IsActionInRange", wrapper)
    elseif _G then _G.IsActionInRange = wrapper end
    U._actionRangeWrapped = true
  end
end
