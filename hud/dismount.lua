-- Uplus · 下马助手
-- 口径对齐 EvalHelp 1.87.52 的 tools/DismountHelper.lua，去掉图标菜单/探针面板，接到 Uplus 自己的面板和拖动体系上。
-- 这台客户端没有下马 API：把坐骑当成「可取消的增益」——扫可取消 buff，认出坐骑后 CancelPlayerBuff。
-- 认法：先读增益的提示文字（坐骑/骑马/mount/riding），读不出来退回图标名（Ability_Mount_*），再不行用「速度提高」兜底。
-- 自动触发：客户端以「你正在骑乘 / 无法在…」拒绝动作时，替玩家把坐骑取消掉。
Uplus = Uplus or {}
local U = Uplus

-- 下面四张词表逐字节照搬 EvalHelp 1.87.52（DH_PATTERNS / DH_SPEED_WORDS / DH_SPEED_EXCLUDE / DH_BLOCK_WORDS）
local MOUNT_TEXT = {
  "\229\157\144\233\170\145", "\233\170\145\228\185\152",
  "mount", "riding",
}

local SPEED_WORDS = {
  "\233\128\159\229\186\166\230\143\144\233\171\152", "\233\128\159\229\186\166\229\162\158\229\138\160", "\231\167\187\229\138\168\233\128\159\229\186\166\230\143\144\233\171\152", "\229\165\148\232\183\145\233\128\159\229\186\166\230\143\144\233\171\152",
  "increases speed", "increase speed", "speed by", "speed increased", "mounted speed",
}
local SPEED_EXCLUDE = {
  "\231\150\190\232\183\145", "\231\140\142\232\177\185\229\174\136\230\138\164", "\230\184\140\233\154\144\230\156\175", "\232\181\155\230\137\142\228\185\139\233\128\159", "\232\181\155\232\190\190\230\139\137\228\185\139\233\173\130", "\229\134\178\229\136\186", "\231\150\190\233\169\176", "\232\191\133\230\141\183", "\231\150\190\233\163\142", "\231\150\190\232\181\176", "\231\150\190\232\161\140", "\229\138\160\233\128\159",
  "sprint", "aspect of the cheetah", "fade", "zanza", "dash", "quick", "haste",
}

local BLOCK_WORDS = {
  "\228\189\160\230\173\163\229\156\168", "\230\151\160\230\179\149\229\156\168", "\233\170\145\228\185\152", "\233\170\145\229\156\168", "\228\184\139\233\169\172",
  "\228\184\138\228\186\134\229\157\144\233\170\145", "\232\175\183\229\133\136\228\184\139\230\157\165", "\229\133\136\228\184\139\230\157\165", "\233\170\145\228\184\138", "\229\157\144\233\170\145",
}

-- EH 没有这条：提示读不出来时，退回用图标名认坐骑
local TEX_WORDS = { "mount", "riding" }

local AUTO_GAP = 2      -- 自动下马最短间隔（秒）
local DIM = 1.0         -- 没骑时也不再调暗：默认图标（金色马）要和跳跃/目标同亮度

local btn, handle, label, tex = nil, nil, nil, nil
local handleShown = false
local lastAuto = -999
local auraDirty = false
local tipFrame = nil

local RING_TEX = "Interface\\AddOns\\Uplus\\tex\\btn_round"
local ACTIONBAR_TEX = "Interface\\AddOns\\unrealUI\\media\\Textures\\modern-wow\\actionbar\\button-border"

-- 聊天框只报错：日常成功不刷屏；要看过程用 /up dmtalk 打开
local function Say(msg)
  U.Say(tostring(msg))
end

local function Info(msg)
  if U.DB and U.DB.dmChat then U.Say(tostring(msg)) end
end

local function now()
  if U.Now then return U.Now() end
  if type(GetTime) == "function" then return GetTime() end
  return 0
end

local function IsSwimmingNow()
  if type(IsSwimming) ~= "function" then return false end
  local ok, v = pcall(IsSwimming)
  return ok and v and true or false
end

local function DiveToggle()
  local descending = rawget(_G, "IsSwimDescending")
  if type(descending) == "function" then
    local ok, down = pcall(descending)
    if ok and down then
      local stop = rawget(_G, "DescendStop")
      if type(stop) == "function" then pcall(stop) end
      return
    end
  end
  local sit = rawget(_G, "SitOrStand")
  if type(sit) == "function" then pcall(sit) end
end

local function Has(text, words)
  if type(text) ~= "string" or text == "" then return nil end
  local low = string.lower(text)
  local i
  for i = 1, #words do
    if string.find(low, string.lower(words[i]), 1, true) then return words[i] end
  end
  return nil
end

-- ===== 读增益的提示文字 =====
local function TipGet()
  if tipFrame == nil then
    local ok, f = pcall(CreateFrame, "GameTooltip", "UPLUS_DM_TIP", UIParent, "GameTooltipTemplate")
    if not (ok and f) then
      local ok2, f2 = pcall(CreateFrame, "GameTooltip", "UPLUS_DM_TIP", UIParent)
      f = ok2 and f2 or nil
    end
    tipFrame = f or false
  end
  return tipFrame or nil
end

local TIP_LINES = { "TextLeft1", "TextLeft2", "TextLeft3", "TextLeft4", "TextRight1" }

local function BuffText(bi)
  local t = TipGet()
  if not t then return nil, false end
  pcall(t.SetOwner, t, UIParent, "ANCHOR_NONE")
  pcall(t.ClearLines, t)
  local ok = pcall(t.SetPlayerBuff, t, bi)
  if not ok then
    pcall(t.Hide, t)
    return nil, false
  end
  local got = {}
  local i
  for i = 1, #TIP_LINES do
    local fs = getglobal("UPLUS_DM_TIP" .. TIP_LINES[i])
    if fs and type(fs.GetText) == "function" then
      local okT, s = pcall(U.Method(fs, "GetText"), fs)
      if okT and type(s) == "string" and s ~= "" then got[#got + 1] = s end
    end
  end
  pcall(t.Hide, t)
  if #got == 0 then return nil, false end
  return table.concat(got, " "), true
end

-- ===== 认出坐骑 =====
local function IsMountTex(t)
  return Has(t, TEX_WORDS) ~= nil
end

-- GetPlayerBuff 的槽位 → buff 索引；空槽返回 nil（扫到空就停）
local function BuffIndex(i)
  local g = GetPlayerBuff
  if type(g) ~= "function" then return nil end
  local ok, bi = pcall(g, i, "HELPFUL|CANCELABLE")
  if ok and type(bi) == "number" and bi >= 0 then return bi end
  local ok2, bi2 = pcall(g, i, "HELPFUL")
  if ok2 and type(bi2) == "number" and bi2 >= 0 then return bi2 end
  return nil
end

local function BuffTex(bi)
  if type(GetPlayerBuffTexture) ~= "function" then return nil end
  local ok, t = pcall(GetPlayerBuffTexture, bi)
  if ok and type(t) == "string" and t ~= "" then return t end
  return nil
end

local function BuffLeft(bi)
  if type(GetPlayerBuffTimeLeft) ~= "function" then return nil end
  local ok, v = pcall(GetPlayerBuffTimeLeft, bi)
  if ok and tonumber(v) then return tonumber(v) end
  return nil
end

-- 「速度提高」兜底：只认永久增益（有时长的多半是疾跑/药水），并排掉加速类
local function IsSpeedMount(text, left)
  if type(left) ~= "number" or left > 0 then return false end
  if Has(text, SPEED_EXCLUDE) then return false end
  return Has(text, SPEED_WORDS) ~= nil
end

local SpellbookMounts

local function IsMountSpellName(text)
  if type(text) ~= "string" or text == "" then return false end
  local list = SpellbookMounts and SpellbookMounts() or {}
  local i
  for i = 1, #list do
    local nm = list[i].name
    if type(nm) == "string" and nm ~= "" and string.find(text, nm, 1, true) then return true end
  end
  local nm = U.DB and U.DB.dmMount
  if type(nm) == "string" and nm ~= "" and string.find(text, nm, 1, true) then return true end
  return false
end

local function IsMountSpellTex(t)
  if type(t) ~= "string" then return false end
  local low = string.lower(t)
  local list = SpellbookMounts and SpellbookMounts() or {}
  local i
  for i = 1, #list do
    local ic = list[i].icon
    if type(ic) == "string" and string.lower(ic) == low then return true end
  end
  return false
end

local cachedBi, cachedTex

local function BuffAlive(bi)
  if type(GetPlayerBuff) ~= "function" then return false end
  local i
  for i = 0, 31 do
    local cur = BuffIndex(i)
    if cur == nil then break end
    if cur == bi then return true end
  end
  return false
end

local function CachedMount()
  if cachedBi and BuffAlive(cachedBi) then return cachedBi, cachedTex end
  return nil
end

-- 轻量扫：只按图标名认，**不读 tooltip**。
-- 图标每秒都要刷新，读 tooltip 会不停开关提示框，容易打断触摸（点了没反应），所以这条路只用图标名。
function U.DismountFindFast()
  if type(GetPlayerBuff) ~= "function" then return nil end
  local i
  for i = 0, 31 do
    local bi = BuffIndex(i)
    if bi == nil then break end
    local bt = BuffTex(bi)
    if IsMountTex(bt) or IsMountSpellTex(bt) then return bi end
  end
  return nil
end

-- 返回 buff 索引、原因（TEXT / NAME / SPEED / TEX / NO_API / UNREADABLE / NONE）
function U.DismountFind()
  if type(GetPlayerBuff) ~= "function" then return nil, "NO_API" end
  local seen, unread = 0, 0
  local i
  for i = 0, 31 do
    local bi = BuffIndex(i)
    if bi == nil then break end
    seen = seen + 1
    local txt, trusted = BuffText(bi)
    if not trusted then unread = unread + 1 end
    local why = nil
    if Has(txt, MOUNT_TEXT) then why = "TEXT"
    elseif trusted and IsMountSpellName(txt) then why = "NAME"
    elseif IsMountSpellTex(BuffTex(bi)) then why = "TEX"
    elseif trusted and IsSpeedMount(txt, BuffLeft(bi)) then why = "SPEED"
    elseif not trusted and IsMountTex(BuffTex(bi)) then why = "TEX" end
    if why then
      cachedBi, cachedTex = bi, BuffTex(bi)
      return bi, why
    end
  end
  if cachedBi and not BuffAlive(cachedBi) then cachedBi, cachedTex = nil, nil end
  if seen > 0 and unread >= seen then return nil, "UNREADABLE" end
  return nil, "NONE"
end

-- ===== 下马 =====
function U.DismountDo(quiet)
  local bi, why = U.DismountFind()
  if not bi then
    if not quiet then
      if why == "NO_API" then Say("下马：这台客户端没有 GetPlayerBuff，认不出坐骑")
      elseif why == "UNREADABLE" then Say("下马：增益提示读不出来，认不出坐骑（/up dmdiag 看详情）")
      else Info("下马：现在没在坐骑上") end
    end
    return false
  end
  local cancel = CancelPlayerBuff
  if type(cancel) ~= "function" then
    if not quiet then Say("下马：没有 CancelPlayerBuff 接口") end
    return false
  end
  local ok = pcall(cancel, bi)
  if ok then
    if not quiet then Info("下马：已取消坐骑") end
    if U.DismountApply then pcall(U.DismountApply) end
  elseif not quiet then
    Say("下马：取消坐骑失败")
  end
  return ok
end

-- ===== 上马（EH 的 EVAL_DH_SMART：骑着就下马，没骑就用背包里的坐骑物品）=====
local function ItemName(link)
  if type(link) ~= "string" then return nil end
  local n = string.match(link, "%[(.-)%]")
  if type(n) == "string" and n ~= "" then return n end
  return nil
end

-- 扫 0–4 号背包，返回 { {name=, link=, bag=, slot=}, ... }
local function BagItems()
  local out = {}
  local gcl = rawget(_G, "GetContainerItemLink")
  local gns = rawget(_G, "GetContainerNumSlots")
  if type(gcl) ~= "function" or type(gns) ~= "function" then return out end
  local bag
  for bag = 0, 4 do
    local okN, n = pcall(gns, bag)
    if okN and tonumber(n) then
      local i
      for i = 1, tonumber(n) do
        local okL, link = pcall(gcl, bag, i)
        if okL and type(link) == "string" and link ~= "" then
          local nm = ItemName(link)
          if nm then out[#out + 1] = { name = nm, link = link, bag = bag, slot = i } end
        end
      end
    end
  end
  return out
end

local function InBags(name)
  if type(name) ~= "string" or name == "" then return false end
  local list = BagItems()
  local i
  for i = 1, #list do
    if list[i].name == name then return true end
  end
  return false
end

-- 物品的图标路径：这个客户端的 GetItemInfo 元组位置不对，扫所有字符串找 Interface\Icons\
local function ItemIcon(link)
  local gii = rawget(_G, "GetItemInfo")
  if type(gii) ~= "function" or type(link) ~= "string" then return nil end
  local res = { pcall(gii, link) }
  if not res[1] then return nil end
  local i
  for i = 2, #res do
    local v = res[i]
    if type(v) == "string" then
      local low = string.lower(v)
      if string.find(low, "interface\\icons\\", 1, true) then return v end
    end
  end
  return nil
end

-- 背包里像坐骑的东西：先看 GetItemInfo 里有没有 Mount/坐骑，再退回名字关键词
local MOUNT_NAME_WORDS = { "缰绳", "坐骑", "号角", "马", "战狼", "恐狼", "夜刃豹", "科多兽", "迅猛龙", "陆行鸟", "机械鸟", "骸骨马", "驯鹿", "鹿" }

local function LooksLikeMount(item)
  local gii = rawget(_G, "GetItemInfo")
  if type(gii) == "function" and type(item.link) == "string" then
    local res = { pcall(gii, item.link) }
    if res[1] then
      local i
      for i = 2, #res do
        local v = res[i]
        if type(v) == "string" then
          local low = string.lower(v)
          if string.find(low, "mount", 1, true) or string.find(v, "\229\157\144\233\170\145", 1, true) then
            return true
          end
        end
      end
    end
  end
  return Has(item.name, MOUNT_NAME_WORDS) ~= nil
end

-- 技能书里的坐骑法术：先认名字关键词；名字认不出的再读法术提示里的「坐骑/骑乘」。
-- 这样冬幕节的「驯鹿」和以后名字完全不沾边的新坐骑都能自动认出来。
local SPELL_MOUNT_WORDS = { "坐骑", "骑乘", "mount", "riding" }
local BOOK_CACHE_TTL = 20
local bookCache, bookCacheAt

local function IsPassiveSpell(slot, book)
  local names = { "IsPassiveSpell", "IsSpellPassive" }
  local i
  for i = 1, #names do
    local fn = rawget(_G, names[i])
    if type(fn) == "function" then
      local ok, v = pcall(fn, slot, book)
      if ok then return v and true or false end
    end
  end
  return false
end

local function SpellText(slot, book)
  local t = TipGet()
  if not t then return nil end
  pcall(t.SetOwner, t, UIParent, "ANCHOR_NONE")
  pcall(t.ClearLines, t)
  local ok = pcall(t.SetSpell, t, slot, book)
  if not ok then pcall(t.Hide, t) return nil end
  local got = {}
  local i
  for i = 1, #TIP_LINES do
    local fs = getglobal("UPLUS_DM_TIP" .. TIP_LINES[i])
    if fs and type(fs.GetText) == "function" then
      local okT, s = pcall(U.Method(fs, "GetText"), fs)
      if okT and type(s) == "string" and s ~= "" then got[#got + 1] = s end
    end
  end
  pcall(t.Hide, t)
  if #got == 0 then return nil end
  return table.concat(got, " ")
end

SpellbookMounts = function()
  local get = rawget(_G, "GetSpellName")
  if type(get) ~= "function" then return {} end
  local t = now()
  if bookCache and (t - bookCacheAt) < BOOK_CACHE_TTL then return bookCache end
  local book = rawget(_G, "BOOKTYPE_SPELL") or "spell"
  local getTex = rawget(_G, "GetSpellTexture")
  local passiveRank = rawget(_G, "PASSIVE") or "Passive"
  local out, seen = {}, {}
  local slot
  for slot = 1, 400 do
    local ok, name, rank = pcall(get, slot, book)
    if not ok or type(name) ~= "string" or name == "" then break end
    if not seen[name] then
      local passive = IsPassiveSpell(slot, book)
        or rank == passiveRank or rank == "被动" or rank == "Passive"
      local looks = Has(name, MOUNT_NAME_WORDS) ~= nil
      if not passive and not looks then
        local text = SpellText(slot, book)
        looks = text ~= nil and Has(text, SPELL_MOUNT_WORDS) ~= nil
      end
      if not passive and looks then
        local icon = nil
        if type(getTex) == "function" then
          local okT, tex = pcall(getTex, slot, book)
          if okT and type(tex) == "string" then icon = tex end
        end
        seen[name] = true
        out[#out + 1] = { name = name, slot = slot, book = book, icon = icon, spell = true }
      end
    end
  end
  bookCache = out
  bookCacheAt = t
  return out
end

U.On("SPELLS_CHANGED", function() bookCache = nil end)
U.On("LEARNED_SPELL_IN_TAB", function() bookCache = nil end)

local function FindSpellMount(name)
  if type(name) ~= "string" or name == "" then return nil end
  local list = SpellbookMounts()
  local i
  for i = 1, #list do
    if list[i].name == name then return list[i] end
  end
  return nil
end

-- 背包物品 + 技能书法术，面板「选坐骑」和 /up dmlist 共用
function U.DismountCandidates()
  local src = BagItems()
  local out, seen = {}, {}
  local i
  for i = 1, #src do
    if LooksLikeMount(src[i]) then
      out[#out + 1] = src[i]
      seen[src[i].name] = true
    end
  end
  local spells = SpellbookMounts()
  for i = 1, #spells do
    if not seen[spells[i].name] then
      out[#out + 1] = spells[i]
      seen[spells[i].name] = true
    end
  end
  return out
end

function U.DismountSet(name)
  U.DB.dmMount = name
  U.DB.dmMountTex = nil
  local list = U.DismountCandidates()
  local i
  for i = 1, #list do
    if list[i].name == name then
      if list[i].link then U.DB.dmMountTex = ItemIcon(list[i].link)
      else U.DB.dmMountTex = list[i].icon end
      break
    end
  end
  if U.Save then pcall(U.Save) end
  Info("下马助手：坐骑设为「" .. tostring(name) .. "」")
  if U.DismountApply then pcall(U.DismountApply) end
  if U.RebuildBarPage then pcall(U.RebuildBarPage) end
end

-- 依次切换候选坐骑（面板按钮用）
function U.DismountCycleMount()
  local list = U.DismountCandidates()
  if #list == 0 then
    Say("背包和技能书里没找到像坐骑的物品；/up dmset 名字 可以直接指定")
    return nil
  end
  local cur = U.DB.dmMount
  local idx = 0
  local i
  for i = 1, #list do
    if list[i].name == cur then idx = i break end
  end
  idx = idx % #list + 1
  U.DismountSet(list[idx].name)
  return list[idx].name
end

function U.DismountList()
  local list = U.DismountCandidates()
  if #list == 0 then
    U.Say("背包里没找到像坐骑的物品；/up dmset 名字 可以直接指定")
    return
  end
  U.Say("背包和技能书里的坐骑（当前：" .. tostring(U.DB.dmMount or "未设置") .. "）")
  local i
  for i = 1, #list do
    if i > 12 then U.Say("……还有 " .. (#list - 12) .. " 个") break end
    U.Say(i .. ". " .. list[i].name)
  end
end

-- 智能切换：骑着下马，没骑上马
function U.DismountSmart(quiet)
  if U.DismountFind() then return U.DismountDo(quiet) end
  local nm = U.DB.dmMount
  if type(nm) ~= "string" or nm == "" then
    if not quiet then Say("下马助手：还没选坐骑（面板「选坐骑」或 /up dmset 名字）") end
    return false
  end
  if InBags(nm) then
    if type(UseItemByName) ~= "function" then
      if not quiet then Say("上马：这台客户端没有 UseItemByName") end
      return false
    end
    local ok = pcall(UseItemByName, nm)
    if ok then
      if not quiet then Info("上马：" .. nm) end
    elseif not quiet then
      Say("上马：使用「" .. nm .. "」失败")
    end
    return ok
  end
  local spell = FindSpellMount(nm)
  if spell then
    local castByName = rawget(_G, "CastSpellByName")
    local cast = rawget(_G, "CastSpell")
    local ok = false
    if type(castByName) == "function" then
      local okC = pcall(castByName, nm)
      ok = okC and true or false
    end
    if not ok and type(cast) == "function" then
      local okC = pcall(cast, spell.slot, spell.book)
      ok = okC and true or false
    end
    if ok then
      if not quiet then Info("上马：" .. nm) end
    elseif not quiet then
      Say("上马：施放「" .. nm .. "」失败")
    end
    return ok
  end
  if not quiet then Say("上马：背包和技能书里找不到「" .. nm .. "」") end
  return false
end

-- ===== 自动触发 =====
local function OnText(msg)
  if U.DB.dmAuto == false then return end
  if type(msg) ~= "string" or msg == "" then return end
  if not Has(msg, BLOCK_WORDS) then return end
  local t = now()
  if t - lastAuto < AUTO_GAP then return end
  lastAuto = t
  U.DismountDo(true)
end

do
  local ev = CreateFrame("Frame")
  pcall(ev.RegisterEvent, ev, "UI_ERROR_MESSAGE")
  pcall(ev.RegisterEvent, ev, "CHAT_MSG_SYSTEM")
  -- 换装/上下线后重画一次图标状态
  pcall(ev.RegisterEvent, ev, "PLAYER_AURAS_CHANGED")
  pcall(ev.RegisterEvent, ev, "UNIT_AURA")
  -- 进出战斗立刻刷新「战」字
  pcall(ev.RegisterEvent, ev, "PLAYER_REGEN_DISABLED")
  pcall(ev.RegisterEvent, ev, "PLAYER_REGEN_ENABLED")
  ev:SetScript("OnEvent", function()
    -- 这个客户端的 OnEvent 不一定传参：按 EH 的写法从全局取
    local en = rawget(_G, "event")
    if type(en) ~= "string" then
      en = (type(arg1) == "string" and arg1) or arg2
    end
    if en == "UNIT_AURA" then
      auraDirty = true
      return
    end
    if en == "PLAYER_AURAS_CHANGED"
      or en == "PLAYER_REGEN_DISABLED" or en == "PLAYER_REGEN_ENABLED" then
      if U.DismountApply then pcall(U.DismountApply) end
      return
    end
    local msg = rawget(_G, "arg1")
    if msg == en or type(msg) ~= "string" then msg = rawget(_G, "arg2") end
    if type(msg) == "string" then OnText(msg) end
  end)
  U.DismountEvents = ev
end

-- ===== 位置 =====
-- 统一「屏幕中心偏移」，和动作条/跳跃目标同一套
local function Pos()
  local p = U.DB.dmPos
  if type(p) == "table" and tonumber(p.cx) and tonumber(p.cy) then
    return tonumber(p.cx), tonumber(p.cy)
  end
  -- 默认：屏幕右上角附近（小地图左侧那片），第一次拖到哪就存哪
  local uw, uh = 1024, 768
  if U.ScreenSize then
    local w, h = U.ScreenSize()
    if tonumber(w) and w > 0 then uw = w end
    if tonumber(h) and h > 0 then uh = h end
  end
  return uw / 2 - 120, uh / 2 - 110
end

local function ClampPos(cx, cy, s)
  local uw, uh = 1024, 768
  if U.ScreenSize then
    local w, h = U.ScreenSize()
    if tonumber(w) and w > 0 then uw = w end
    if tonumber(h) and h > 0 then uh = h end
  end
  local mx = math.max(0, uw / 2 - s / 2)
  local my = math.max(0, uh / 2 - s / 2)
  if cx > mx then cx = mx elseif cx < -mx then cx = -mx end
  if cy > my then cy = my elseif cy < -my then cy = -my end
  return cx, cy
end

-- ===== 图标 =====
local function SetLabelSize(s)
  if not label then return end
  local fs = math.max(8, math.floor(s * 0.62 + 0.5))
  pcall(label.SetFont, label, "Fonts\\FZLBJW.TTF", fs, "")
  pcall(label.SetFont, label, "Fonts\\FRIZQT__.TTF", fs, "")
  if btn and btn.war then
    pcall(btn.war.SetFont, btn.war, "Fonts\\FZLBJW.TTF", fs, "")
    pcall(btn.war.SetFont, btn.war, "Fonts\\FRIZQT__.TTF", fs, "")
  end
end

local ICON_TEX = "Interface\\AddOns\\Uplus\\tex\\mount"
local DIVE_TEX = "Interface\\AddOns\\Uplus\\tex\\dive"

local function ApplyButtonSkin()
  if not btn then return end
  local action = U.ExtraSkinMode and U.ExtraSkinMode() == "actionbar"
  if btn.bg then
    if action then btn.bg:Hide() else btn.bg:Show() end
  end
  if btn.ring then
    if action then btn.ring:Hide() else btn.ring:Show() end
  end
  if btn.actionbar then
    if action then btn.actionbar:Show() else btn.actionbar:Hide() end
  end
end

local function Build()
  if btn then return btn end
  btn = CreateFrame("Button", "UplusDismountBtn", UIParent)
  btn:SetFrameStrata("MEDIUM")
  -- 和动作条槽位完全同一套画法：暗底 + tex/btn_round 金环 + 图标按环厚内缩
  -- 底色必须用整张圆角底图：纯色方底的四角会从金环（四角透明）外侧露出来
  -- 变成四个黑角。btn_round_fill 本身就是圆角，染深色后观感不变。
  local bg = btn:CreateTexture(nil, "BACKGROUND")
  pcall(bg.SetTexture, bg, RING_TEX .. "_fill")
  bg:SetAllPoints(btn)
  pcall(bg.SetVertexColor, bg, 0.06, 0.06, 0.07)
  pcall(bg.SetAlpha, bg, 0.55)
  btn.bg = bg
  tex = btn:CreateTexture(nil, "ARTWORK")
  tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  tex:Hide()
  local ring = btn:CreateTexture(nil, "OVERLAY")
  ring:SetTexture(RING_TEX)
  ring:SetAllPoints(btn)
  btn.ring = ring
  local barRing = btn:CreateTexture(nil, "OVERLAY")
  barRing:SetTexture(ACTIONBAR_TEX)
  barRing:SetAllPoints(btn)
  barRing:Hide()
  btn.actionbar = barRing
  label = btn:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  label:SetPoint("CENTER", btn, "CENTER", 0, 0)
  label:SetText("\233\170\145")
  pcall(label.SetTextColor, label, 0.87, 0.73, 0.42)
  -- 战斗中的红色「战」：盖在图标/文字上面
  local war = btn:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  war:SetPoint("CENTER", btn, "CENTER", 0, 0)
  war:SetText("\230\136\152")
  pcall(war.SetTextColor, war, 0.95, 0.18, 0.15)
  war:Hide()
  btn.tex, btn.label, btn.war = tex, label, war
  btn:SetScript("OnClick", function()
    if U.move then return end
    if U.DismountAnimPress then U.DismountAnimPress() end
    if IsSwimmingNow() then
      DiveToggle()
      return
    end
    if U.DismountSmart then U.DismountSmart(false) else U.DismountDo(false) end
  end)
  btn:SetScript("OnEnter", function()
    if btn.ring then pcall(btn.ring.SetVertexColor, btn.ring, 1, 1, 1) end
    if btn.actionbar then pcall(btn.actionbar.SetVertexColor, btn.actionbar, 1, 1, 1) end
  end)

  -- 移动模式用的拖动覆盖层：只有 Button 收触摸，所以盖一个和它等大的透明按钮
  handle = CreateFrame("Button", nil, btn)
  handle:SetAllPoints(btn)
  if handle.SetFrameStrata then pcall(handle.SetFrameStrata, handle, "HIGH") end
  handle:Hide()
  handleShown = false
  U.MakeCenterDrag(btn, handle, Pos, function(cx, cy)
    local s = tonumber(U.DB.dmSize) or 40
    cx, cy = ClampPos(cx, cy, s)
    -- 和跳跃/目标同一套间距吸附
    if U.SnapExtras then cx, cy = U.SnapExtras("mount", cx, cy, s, s) end
    cx, cy = ClampPos(cx, cy, s)
    U.DB.dmPos = { cx = cx, cy = cy }
    if U.Save then pcall(U.Save) end
    U.DismountApply()
  end)
  return btn
end

-- 点击缩放动画：只让中间图案（tex）缩放，金环/暗底/按钮尺寸一律不动
-- 也不碰 SetScale（这台客户端 SetScale 会把 SetPoint 偏移再乘一次，位置会跳）
local animK, animT0, animS
local ANIM_ID = "uplus_dm_anim"
local ANIM_DUR, ANIM_MIN = 0.16, 0.80

-- 把中间图案按 k 缩放（k=1 为正常），靠改四周内缩实现，图案始终居中
local function PlaceTex(k)
  if not btn or not tex then return end
  local s = animS or (tonumber(U.DB.dmSize) or 40)
  local extra = (s - s * (k or 1)) / 2
  local e = U.ExtraInset(s) + extra
  tex:ClearAllPoints()
  tex:SetPoint("TOPLEFT", btn, "TOPLEFT", e, -e)
  tex:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -e, e)
end

-- s = 按钮边长（固定值，只剩配置和拖动会改它）
local function Place(s)
  if not btn then return end
  pcall(btn.SetWidth, btn, s)
  pcall(btn.SetHeight, btn, s)
  PlaceTex(animK or 1)
  SetLabelSize(s)
  local cx, cy = Pos()
  cx, cy = ClampPos(cx, cy, s)
  btn:ClearAllPoints()
  btn:SetPoint("CENTER", UIParent, "CENTER", cx, cy)
end

local function AnimStep()
  if not btn or not animS or not animT0 then
    if U.TickStop then U.TickStop(ANIM_ID) end
    return
  end
  local t = (type(GetTime) == "function" and GetTime() or 0) - animT0
  if t >= ANIM_DUR or t < 0 then
    animK, animT0 = nil, nil
    if U.TickStop then U.TickStop(ANIM_ID) end
    PlaceTex(1)
    return
  end
  -- 按下瞬间缩到最小，再平滑弹回原尺寸
  local u = t / ANIM_DUR
  animK = ANIM_MIN + (1 - ANIM_MIN) * u * u
  PlaceTex(animK)
end

function U.DismountAnimPress()
  if not btn or U.move or not animS then return end
  if type(GetTime) ~= "function" or not U.TickEvery then return end
  animT0 = GetTime()
  animK = ANIM_MIN              -- 立刻缩一下，别等下一帧，点下去才有反应
  PlaceTex(animK)
  U.TickEvery(ANIM_ID, 0.02, AnimStep)
end

function U.DismountApply()
  if U.DB.dmShow == false then
    if btn then
      if btn.EnableMouse then pcall(btn.EnableMouse, btn, false) end
      btn:Hide()
    end
    if handle then handle:Hide() end
    handleShown = false
    return
  end
  Build()
  ApplyButtonSkin()
  local s = tonumber(U.DB.dmSize) or 40
  local minSize = U.EXTRA_SIZE_MIN or 58
  local maxSize = U.EXTRA_SIZE_MAX or 154
  if s < minSize then s = minSize elseif s > maxSize then s = maxSize end
  U.DB.dmSize = s          -- 把实际像素尺寸写回，面板按 90 为 0 显示偏移
  animK, animT0 = nil, nil  -- 重置动画，避免面板调尺寸后被旧动画盖住
  animS = s
  Place(s)
  local swimming = IsSwimmingNow()
  local bi, t, mounted
  if swimming then
    bi, t, mounted = nil, DIVE_TEX, false
  else
    bi = U.DismountFindFast()
    t = nil
    if bi then t = BuffTex(bi)
    else
      bi, t = CachedMount()
      if bi and not t then t = BuffTex(bi) end
    end
    mounted = bi ~= nil
  end
  if t then
    pcall(tex.SetTexture, tex, t)
    -- 客户端 SetTexture 会把 SetTexCoord 重置掉，坐标必须每次补回来
    if swimming then
      pcall(tex.SetTexCoord, tex, 0, 1, 0, 1)
    else
      pcall(tex.SetTexCoord, tex, 0.08, 0.92, 0.08, 0.92)
    end
    pcall(tex.Show, tex)
    pcall(label.Hide, label)
  else
    -- 没坐骑时显示自己的线条马图标（和跳跃/目标图标同一套风格）
    pcall(tex.SetTexture, tex, ICON_TEX)
    pcall(tex.SetTexCoord, tex, 0, 1, 0, 1)
    pcall(tex.Show, tex)
    pcall(label.Hide, label)
  end
  local ua = tonumber(U.DB.dmAlpha) or 1
  if ua < 0.2 then ua = 0.2 elseif ua > 1 then ua = 1 end
  pcall(btn.SetAlpha, btn, ua * DIM)
  -- 战斗中不用红色「战」字了：直接把马的线条染红（有坐骑时保持坐骑原色）
  local inCombat = (type(UnitAffectingCombat) == "function") and UnitAffectingCombat("player") or false
  if btn.war then pcall(btn.war.Hide, btn.war) end
  if tex and tex.SetVertexColor then
    if inCombat and not mounted and not swimming then
      pcall(tex.SetVertexColor, tex, 1.00, 0.30, 0.24)
    else
      pcall(tex.SetVertexColor, tex, 1, 1, 1)
    end
  end
  if btn.EnableMouse then pcall(btn.EnableMouse, btn, true) end
  pcall(btn.Show, btn)
end

-- 拖动层跟着移动模式开关
U.Tick(function()
  if not btn or not handle then return end
  local want = U.move and true or false
  if handleShown == want then return end
  handleShown = want
  if want then
    pcall(handle.Show, handle)
  else
    pcall(handle.Hide, handle)
  end
end)

-- 低频核对：上下坐骑、换 buff 时把图标状态刷新过来（不在 OnUpdate 里扫）
do
  U.TickEvery("dismount", 1, function()
    if U.DB.dmShow == false then return end
    if auraDirty then
      auraDirty = false
      if U.DismountFind then pcall(U.DismountFind) end
    end
    if U.DismountApply then pcall(U.DismountApply) end
  end)
end

-- ===== 诊断 =====
function U.DismountDiag()
  U.Say(string.format("下马诊断：GetPlayerBuff=%s CancelPlayerBuff=%s GetPlayerBuffTexture=%s SetPlayerBuff提示=%s",
    tostring(type(GetPlayerBuff)), tostring(type(CancelPlayerBuff)),
    tostring(type(GetPlayerBuffTexture)), tostring(TipGet() ~= nil)))
  local n = 0
  local i
  for i = 0, 31 do
    local bi = BuffIndex(i)
    if bi == nil then break end
    n = n + 1
    local txt, trusted = BuffText(bi)
    if n <= 10 then
      U.Say(string.format("槽%d idx=%s 提示=%s｜%s", i, tostring(bi),
        trusted and (txt or "?") or "读不出", Has(txt, MOUNT_TEXT) and "←坐骑" or ""))
    end
  end
  local bi, why = U.DismountFind()
  if n == 0 then
    U.Say("扫到 0 个可取消增益：骑上坐骑再打一次这条命令")
  else
    U.Say(string.format("共 %d 个；判定=%s%s", n, tostring(why),
      bi and (" idx=" .. tostring(bi)) or ""))
  end
  U.Say(string.format("自动下马=%s 显示图标=%s 大小=%s",
    tostring(U.DB.dmAuto ~= false), tostring(U.DB.dmShow ~= false), tostring(U.DB.dmSize or 40)))
end

-- ===== 开关 =====
function U.DismountAuto(on)
  on = on and true or false
  local function apply(v)
    U.DB.dmAuto = v and true or false
    if U.Save then pcall(U.Save) end
    Info("自动下马：" .. (U.DB.dmAuto and "开" or "关"))
  end
  if type(U.EHConflictGuard) == "function" then
    return U.EHConflictGuard("dismount", on, apply)
  end
  apply(on)
  return on
end

function U.DismountSetShow(on)
  on = on and true or false
  local function apply(v)
    U.DB.dmShow = v and true or false
    if U.Save then pcall(U.Save) end
    if U.DismountApply then pcall(U.DismountApply) end
  end
  if type(U.EHConflictGuard) == "function" then
    return U.EHConflictGuard("dismount", on, apply)
  end
  apply(on)
  return on
end
