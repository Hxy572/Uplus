-- 聊天职业色 / 等级前缀 / 区域：按 EvalHelp 的 ChatFilter + Toolbox 实现移植
--
-- 全部用 Uplus 自己的局部函数和 U.* 接口，不定义任何 EVAL_* 全局。
-- 检测到 EvalHelp 已加载时整个模块让位，聊天显示交给 EH。
Uplus = Uplus or {}
local U = Uplus

local function EhInstalled()
  if type(U.EHInstalled) == "function" then return U.EHInstalled() end
  return rawget(_G, "EVAL_HELP_CONFIG") ~= nil
end

local function Now()
  local f = rawget(_G, "GetTime")
  if type(f) == "function" then
    local ok, v = pcall(f)
    if ok and tonumber(v) then return tonumber(v) end
  end
  return 0
end

local function CharLen(s)
  local n = 0
  local len = (type(s) == "string") and string.len(s) or 0
  local i
  for i = 1, len do
    local b = string.byte(s, i)
    if b and (b < 128 or b >= 192) then n = n + 1 end
  end
  return n
end

-- EH 的 TB_PAINT_CLASS_COLOR
local CLASS_COLOR = {
  WARRIOR = "ffc79c6e", PALADIN = "fff58cba", HUNTER = "ffabd473",
  ROGUE = "fffff569", PRIEST = "ffffffff", SHAMAN = "ff0070de",
  MAGE = "ff69ccf0", WARLOCK = "ff9482c9", DRUID = "ffff7d0a",
}

-- EH 的 EVAL_CLASS_LIST：本地化职业名 -> token
local LOCALIZED = {
  [U.L("战士")] = "WARRIOR", ["Warrior"] = "WARRIOR",
  [U.L("圣骑士")] = "PALADIN", ["Paladin"] = "PALADIN",
  [U.L("猎人")] = "HUNTER", ["Hunter"] = "HUNTER",
  [U.L("潜行者")] = "ROGUE", [U.L("盗贼")] = "ROGUE", ["Rogue"] = "ROGUE",
  [U.L("牧师")] = "PRIEST", ["Priest"] = "PRIEST",
  [U.L("萨满祭司")] = "SHAMAN", [U.L("萨满")] = "SHAMAN", ["Shaman"] = "SHAMAN",
  [U.L("法师")] = "MAGE", ["Mage"] = "MAGE",
  [U.L("术士")] = "WARLOCK", ["Warlock"] = "WARLOCK",
  [U.L("德鲁伊")] = "DRUID", ["Druid"] = "DRUID",
}

local function ClassToken(s)
  if type(s) ~= "string" or s == "" then return nil end
  local up = string.upper(s)
  if CLASS_COLOR[up] then return up end
  return LOCALIZED[s] or LOCALIZED[up]
end

-- ===== EH 的 tbNameClass / tbNameLevel / tbNameZone 缓存 =====
local classOf, levelOf, zoneOf, stamp = {}, {}, {}, {}
local TTL = 600
local WhoEnqueue
local staleAt = {}

local function NameKey(name)
  if type(name) ~= "string" then return nil end
  local s = string.gsub(name, "^%s*(.-)%s*$", "%1")
  if s == "" then return nil end
  s = string.lower(s)
  local dash = string.find(s, "-", 1, true)
  if dash and dash > 1 then s = string.sub(s, 1, dash - 1) end
  if CharLen(s) < 2 then return nil end
  return s
end

local function PutName(name, klass, level, zone)
  local k = NameKey(name)
  if not k then return false end
  local lv = tonumber(level)
  if lv and lv > 0 then levelOf[k] = lv end
  if type(zone) == "string" and zone ~= "" then zoneOf[k] = zone end
  stamp[k] = Now()
  local tok = ClassToken(klass)
  if not tok then return false end
  classOf[k] = tok
  return true
end

local function MaybeStale(k, name)
  if not k then return end
  local t = stamp[k]
  if type(t) == "number" and Now() - t > TTL then
    if Now() - (staleAt[k] or -999) > 60 then
      staleAt[k] = Now()
      if WhoEnqueue then WhoEnqueue(name) end
    end
  end
end

local function NameToken(name)
  local k = NameKey(name)
  MaybeStale(k, name)
  return k and classOf[k] or nil
end

local function NameLevel(name)
  local k = NameKey(name)
  MaybeStale(k, name)
  return k and levelOf[k] or nil
end

local function NameZone(name)
  local k = NameKey(name)
  MaybeStale(k, name)
  return k and zoneOf[k] or nil
end

local function NameCount()
  local n = 0
  for _ in pairs(classOf) do n = n + 1 end
  return n
end

local function ScanUnit(unit)
  local un, uc = rawget(_G, "UnitName"), rawget(_G, "UnitClass")
  if type(un) ~= "function" or type(uc) ~= "function" then return false end
  local okn, name = pcall(un, unit)
  if not (okn and type(name) == "string" and name ~= "") then return false end

  local lv = nil
  local ul = rawget(_G, "UnitLevel")
  if type(ul) == "function" then
    local okl, v = pcall(ul, unit)
    if okl and type(v) == "number" and v > 0 then lv = v end
  end

  local zn = nil
  local zf = rawget(_G, "GetRealZoneText")
  if unit == "player" and type(zf) == "function" then
    local okz, vz = pcall(zf)
    if okz and type(vz) == "string" and vz ~= "" then zn = vz end
  end

  local okc, a, b = pcall(uc, unit)
  if not okc then return false end
  if PutName(name, a, lv, zn) then return true end
  return PutName(name, b, lv, zn)
end

local function Harvest(kind)
  local all = (kind == nil)
  local before = NameCount()
  if all or kind == "unit" then
    ScanUnit("player")
    local i
    for i = 1, 4 do ScanUnit("party" .. i) end
    local rn = 0
    local gn = rawget(_G, "GetNumRaidMembers")
    if type(gn) == "function" then
      local okr, n = pcall(gn)
      if okr and type(n) == "number" and n > 0 then rn = n end
    end
    for i = 1, rn do ScanUnit("raid" .. i) end
    ScanUnit("target")
  end
  if (all or kind == "guild") then
    local gn, gi = rawget(_G, "GetNumGuildMembers"), rawget(_G, "GetGuildRosterInfo")
    if type(gn) == "function" and type(gi) == "function" then
      local okg, n = pcall(gn)
      if okg and type(n) == "number" and n > 0 then
        local i
        for i = 1, n do
          local okp, nm, _rank, _ri, _lv, klass, _zone = pcall(gi, i)
          if okp and type(nm) == "string" then PutName(nm, klass, _lv, _zone) end
        end
      end
    end
  end
  if (all or kind == "friends") then
    local fn, fi = rawget(_G, "GetNumFriends"), rawget(_G, "GetFriendInfo")
    if type(fn) == "function" and type(fi) == "function" then
      local okf, n = pcall(fn)
      if okf and type(n) == "number" then
        local i
        for i = 1, n do
          local okp, nm, _lv, klass, _zone = pcall(fi, i)
          if okp and type(nm) == "string" then PutName(nm, klass, _lv, _zone) end
        end
      end
    end
  end
  if (all or kind == "who") then
    local wn, wi = rawget(_G, "GetNumWhoResults"), rawget(_G, "GetWhoInfo")
    if type(wn) == "function" and type(wi) == "function" then
      local okw, n = pcall(wn)
      if okw and type(n) == "number" then
        local i
        for i = 1, n do
          local okp, nm, _g, _lv, _race, klass, _zone = pcall(wi, i)
          if okp and type(nm) == "string" then PutName(nm, klass, _lv, _zone) end
        end
      end
    end
  end
  return NameCount() - before
end

local THROTTLE = { unit = 5, guild = 30, friends = 10, who = 10 }
local lastHarvest, guildAsked = {}, -999
local function HarvestThrottled(kind)
  local now = Now()
  local total = 0
  local function one(k)
    if now - (lastHarvest[k] or -999) < (THROTTLE[k] or 10) then return 0 end
    lastHarvest[k] = now
    if k == "guild" then
      local gn = rawget(_G, "GetNumGuildMembers")
      local n = 0
      if type(gn) == "function" then
        local okn, v = pcall(gn)
        if okn and type(v) == "number" then n = v end
      end
      if n == 0 and type(rawget(_G, "GuildRoster")) == "function" then
        if type(rawget(_G, "IsInGuild")) == "function" then
          local okg, ing = pcall(rawget(_G, "IsInGuild"))
          if okg and not ing then return 0 end
        end
        if now - guildAsked > 60 then
          guildAsked = now
          pcall(rawget(_G, "GuildRoster"))
        end
      end
    end
    return Harvest(k)
  end
  if kind then
    return one(kind)
  end
  total = total + one("unit") + one("guild") + one("friends") + one("who")
  return total
end

-- ===== EH 自动 /who 队列（Toolbox 移植）=====
local function WhoQueryOn()
  return U.DB == nil or U.DB.chatWhoQuery ~= false
end

local function WhoHideOn()
  return U.DB == nil or U.DB.chatWhoHide ~= false
end

local WHO_GAP, WHO_PEND, WHO_MISS_TTL, WHO_QMAX = 5, 8, 1800, 20
local whoQ, whoPending, whoLast, whoMiss = {}, nil, nil, {}
local whoNoApi, whoBackoffUntil, whoEmpty = false, nil, 0
local whoSent, whoHit, whoMissN, whoTimeout, whoQueued, whoDropped = 0, 0, 0, 0, 0, 0
local whoPoll

local function WhoMissPut(key)
  whoMiss[key] = Now()
  local n = 0
  local k
  for k in pairs(whoMiss) do
    n = n + 1
    if n > 200 then break end
  end
  if n > 200 then
    local now = Now()
    for k in pairs(whoMiss) do
      if now - whoMiss[k] > WHO_MISS_TTL then whoMiss[k] = nil end
    end
  end
end

local function WhoIsMiss(key)
  local t = whoMiss[key]
  if not t then return false end
  if Now() - t > WHO_MISS_TTL then whoMiss[key] = nil return false end
  return true
end

local function WhoQueued(key)
  local i
  for i = 1, table.getn(whoQ) do
    if whoQ[i] == key then return true end
  end
  return false
end

WhoEnqueue = function(name)
  if EhInstalled() or not WhoQueryOn() then return false end
  if whoNoApi then return false end
  local k = NameKey(name)
  if not k then return false end
  local t = stamp[k]
  if classOf[k] and not (type(t) == "number" and Now() - t > TTL) then return false end
  if WhoIsMiss(k) then return false end
  if WhoQueued(k) or (whoPending and whoPending.key == k) then return false end
  if table.getn(whoQ) >= WHO_QMAX then
    whoDropped = whoDropped + 1
    return false
  end
  whoQ[#whoQ + 1] = k
  whoQueued = whoQueued + 1
  return true
end

local function IsFrameShown(f)
  if type(f) ~= "table" and type(f) ~= "userdata" then return false end
  if type(f.IsShown) ~= "function" then return false end
  local ok, v = pcall(f.IsShown, f)
  return ok and v and true or false
end

local function WhoWindowOpen()
  return IsFrameShown(rawget(_G, "FriendsFrame")) or IsFrameShown(rawget(_G, "WhoFrame"))
end

local function HideFriendsFrame()
  local ff = rawget(_G, "FriendsFrame")
  if not ff then return end
  local hp = rawget(_G, "HideUIPanel")
  if type(hp) == "function" then pcall(hp, ff)
  elseif type(ff.Hide) == "function" then pcall(ff.Hide, ff) end
end

local function StartWhoPoll()
  local ff0 = rawget(_G, "FriendsFrame")
  local wasShown = IsFrameShown(ff0)
  if whoPoll then pcall(whoPoll.Hide, whoPoll) whoPoll = nil end
  local up = rawget(_G, "UIParent") or ff0
  local ok, pf = pcall(CreateFrame, "Frame", nil, up)
  if not ok or not pf then return end
  whoPoll = pf
  pcall(pf.SetAllPoints, pf, up)
  local start = Now()
  pf:SetScript("OnUpdate", function(self)
    if not wasShown then
      local ff2 = rawget(_G, "FriendsFrame")
      if ff2 and IsFrameShown(ff2) then HideFriendsFrame() end
    end
    if Now() - start > 1 then
      pcall(self.SetScript, self, "OnUpdate", nil)
      pcall(self.Hide, self)
      if whoPoll == pf then whoPoll = nil end
    end
  end)
  pcall(pf.Show, pf)
end

-- UUI's mobile social window opens its "查询" tab whenever FriendsFrame is
-- shown. Background /who lookups (Uplus or another addon) must not trigger
-- that window. While UUI's social window is closed, suppress its watcher for
-- a short time after SetWhoToUI(1) and keep FriendsFrame hidden ourselves.
-- Searches made inside the open UUI window are left untouched.
local uuiWhoGuardUntil, uuiWhoGuardStarted, uuiWhoGuardPoll

local function UUISocial()
  local M = rawget(_G, "UnrealUIMobile")
  return M and M.social or nil
end

local function StopUUIWhoGuard()
  uuiWhoGuardUntil = nil
  if uuiWhoGuardPoll then
    local pf = uuiWhoGuardPoll
    uuiWhoGuardPoll = nil
    pcall(pf.SetScript, pf, "OnUpdate", nil)
    pcall(pf.Hide, pf)
  end
end

local function UUIGuardUpdate()
  local so = UUISocial()
  if so and so.shown then
    so.nativeAllowed = false
    StopUUIWhoGuard()
    return
  end
  if so then so.nativeAllowed = true end
  local ff = rawget(_G, "FriendsFrame")
  if ff and IsFrameShown(ff) then HideFriendsFrame() end
  if not uuiWhoGuardUntil then StopUUIWhoGuard(); return end
  if Now() >= uuiWhoGuardUntil then
    local hidden = not (ff and IsFrameShown(ff))
    local expired = Now() >= (uuiWhoGuardStarted or 0) + 10
    if hidden or expired then
      if so then so.nativeAllowed = false end
      StopUUIWhoGuard()
    end
  end
end

local function StartUUIWhoGuard()
  local now = Now()
  uuiWhoGuardUntil = now + 2
  uuiWhoGuardStarted = now
  if uuiWhoGuardPoll then return end
  local up = rawget(_G, "UIParent") or rawget(_G, "FriendsFrame")
  local ok, pf = pcall(CreateFrame, "Frame", nil, up)
  if not ok or not pf then return end
  uuiWhoGuardPoll = pf
  pcall(pf.SetAllPoints, pf, up)
  pcall(pf.SetScript, pf, "OnUpdate", UUIGuardUpdate)
  pcall(pf.Show, pf)
end

local uuiWhoGuardInstalled
local function InstallUUIWhoGuard()
  if uuiWhoGuardInstalled then return end
  local sw = rawget(_G, "SetWhoToUI")
  if type(sw) ~= "function" then return end
  uuiWhoGuardInstalled = true
  rawset(_G, "SetWhoToUI", function(on, ...)
    if on and on ~= 0 then
      local so = UUISocial()
      if type(so) == "table" and not so.shown then
        so.nativeAllowed = true
        StartUUIWhoGuard()
      end
    end
    return sw(on, ...)
  end)
end

if U.TickEvery then U.TickEvery("uui_who_guard", 1, InstallUUIWhoGuard) end
InstallUUIWhoGuard()

local function WhoTick()
  if EhInstalled() or not WhoQueryOn() then return end
  local now = Now()
  if whoBackoffUntil then
    if now < whoBackoffUntil then return end
    whoBackoffUntil = nil
  end
  local p = whoPending
  if p then
    if now - p.at < WHO_PEND then return end
    WhoMissPut(p.key)
    whoPending = nil
    whoTimeout = whoTimeout + 1
    return
  end
  if table.getn(whoQ) < 1 then return end
  if WhoWindowOpen() then return end
  if now - (whoLast or -999) < WHO_GAP then return end

  local key = table.remove(whoQ, 1)
  local kt = stamp[key]
  if classOf[key] and not (type(kt) == "number" and Now() - kt > TTL) then return end
  whoLast = now
  whoPending = { key = key, name = key, at = now }
  whoSent = whoSent + 1

  local sw = rawget(_G, "SendWho")
  if type(sw) ~= "function" then
    whoPending = nil
    whoNoApi = true
    return
  end

  local setWhoToUI = rawget(_G, "SetWhoToUI")
  if type(setWhoToUI) == "function" then pcall(setWhoToUI, 1) end
  StartWhoPoll()

  local ok = pcall(sw, key)
  if not ok then whoPending = nil end
end

local function WhoOnResults()
  local p = whoPending
  if not p then return false end
  local setWhoToUI = rawget(_G, "SetWhoToUI")
  if type(setWhoToUI) == "function" then pcall(setWhoToUI, 0) end
  HideFriendsFrame()
  local n = 0
  local gn = rawget(_G, "GetNumWhoResults")
  if type(gn) == "function" then
    local ok, v = pcall(gn)
    if ok and type(v) == "number" then n = v end
  end
  local found = false
  local gw = rawget(_G, "GetWhoInfo")
  if type(gw) == "function" then
    local i
    for i = 1, n do
      local okp, nm, _g, _lv, _race, klass, _zone = pcall(gw, i)
      if okp and type(nm) == "string" and NameKey(nm) == p.key then
        found = true
        PutName(nm, klass, _lv, _zone)
      end
    end
  end
  whoPending = nil
  whoLast = Now()
  if found then
    whoHit = whoHit + 1
    whoEmpty = 0
  else
    WhoMissPut(p.key)
    whoMissN = whoMissN + 1
    whoEmpty = whoEmpty + 1
    if whoEmpty >= 3 then
      whoBackoffUntil = Now() + 600
      whoEmpty = 0
    end
  end
  return found, p.key
end

local function WhoSystemLine(msg)
  if type(msg) ~= "string" then return false end
  if string.find(msg, U.L("个玩家"), 1, true) then return true end
  if string.find(msg, U.L("名玩家"), 1, true) then return true end
  if string.find(msg, U.L("位玩家"), 1, true) then return true end
  if string.find(msg, "players found", 1, true) then return true end
  if string.find(msg, U.L("个结果"), 1, true) then return true end
  return false
end

local function WhoCandidate(msg)
  if type(msg) ~= "string" or msg == "" then return nil end
  local first = true
  local from = 1
  local _i
  for _i = 1, 4 do
    local s, e = string.find(msg, "%[[^%[%]]*%]", from)
    if not s then return nil end
    local inner = string.sub(msg, s + 1, e - 1)
    local rest = string.sub(msg, e + 1)
    local len = CharLen(inner)
    local okShape = string.find(inner, "[%s%.%:|%[%]]") == nil and len >= 2 and len <= 16 and
      string.find(inner, "^%d+$") == nil
    if okShape then
      local c1 = string.find(rest, ":", 1, true)
      local c2 = string.find(rest, "\239\188\154", 1, true)
      local colon = c1
      if c2 and (colon == nil or c2 < colon) then colon = c2 end
      local nxt = string.find(rest, "%[")
      if (colon and colon == 1) or (first and colon and (nxt == nil or colon < nxt)) then return inner end
    end
    first = false
    from = e + 1
  end
  return nil
end

local function WhoCancel()
  whoQ = {}
  whoPending = nil
end

function U.ChatWhoState()
  local miss = 0
  local _k
  for _k in pairs(whoMiss) do miss = miss + 1 end
  return {
    on = WhoQueryOn(), hide = WhoHideOn(),
    queued = table.getn(whoQ), pending = whoPending and whoPending.name or nil,
    sent = whoSent, hit = whoHit, missN = whoMissN, timeout = whoTimeout,
    dropped = whoDropped, enq = whoQueued, missed = miss, noApi = whoNoApi and true or false,
    gap = WHO_GAP, pend = WHO_PEND, ttl = WHO_MISS_TTL, qmax = WHO_QMAX,
  }
end
function U.ChatWhoEnqueue(name) return WhoEnqueue(name) end
function U.ChatWhoTick() return WhoTick() end
function U.ChatWhoOnResults() return WhoOnResults() end
function U.ChatWhoCancel() WhoCancel() end
function U.ChatWhoReset()
  whoQ = {}
  whoPending, whoLast, whoNoApi, whoBackoffUntil, whoEmpty = nil, nil, false, nil, 0
  whoMiss = {}
  whoSent, whoHit, whoMissN, whoTimeout, whoQueued, whoDropped = 0, 0, 0, 0, 0, 0
end

-- ===== EH 的等级色 / 区域色 / 聊天类型色 =====
local function LevelHex(lv)
  local n = tonumber(lv)
  if not n or n <= 0 then return nil end
  local f = rawget(_G, "GetDifficultyColor")
  if type(f) ~= "function" then return nil end
  local ok, c = pcall(f, n)
  if not ok or type(c) ~= "table" then return nil end
  local function h(x)
    local v = math.floor((tonumber(x) or 1) * 255 + 0.5)
    if v < 0 then v = 0 elseif v > 255 then v = 255 end
    return string.format("%02x", v)
  end
  return "|cff" .. h(c.r) .. h(c.g) .. h(c.b)
end

local function ZoneHex(z)
  if type(z) == "string" and z ~= "" then
    local f = rawget(_G, "GetRealZoneText")
    if type(f) == "function" then
      local ok, mz = pcall(f)
      if ok and type(mz) == "string" and mz ~= "" and mz == z then return "|cff40ff40" end
    end
  end
  return "|cffb0b0b0"
end

local CE_FMT = {
  CHAT_MSG_SAY = "CHAT_SAY_GET", CHAT_MSG_YELL = "CHAT_YELL_GET",
  CHAT_MSG_GUILD = "CHAT_GUILD_GET", CHAT_MSG_OFFICER = "CHAT_OFFICER_GET",
  CHAT_MSG_PARTY = "CHAT_PARTY_GET", CHAT_MSG_RAID = "CHAT_RAID_GET",
}
local CE_TYPE = {
  CHAT_MSG_SAY = "SAY", CHAT_MSG_YELL = "YELL", CHAT_MSG_GUILD = "GUILD",
  CHAT_MSG_OFFICER = "OFFICER", CHAT_MSG_PARTY = "PARTY", CHAT_MSG_RAID = "RAID",
}
local CE_COLOR_FALLBACK = { GUILD = "ff40ff40" }

local function ChatTypeColor(ev)
  local ty = CE_TYPE[ev]
  if not ty then return nil end
  local cti = rawget(_G, "ChatTypeInfo")
  if type(cti) == "table" then
    local e = cti[ty]
    if type(e) == "table" then
      local s = e.colorStr
      if type(s) == "string" and string.len(s) >= 10 then return s end
      local r, g, b = tonumber(e.r), tonumber(e.g), tonumber(e.b)
      if r and g and b then
        local function h(x)
          local v = math.floor(x * 255 + 0.5)
          if v < 0 then v = 0 elseif v > 255 then v = 255 end
          return string.format("%02x", v)
        end
        return "|cff" .. h(r) .. h(g) .. h(b)
      end
    end
  end
  local fb = CE_COLOR_FALLBACK[ty]
  if fb then return "|c" .. fb end
  return nil
end

local function ChatCompose(ev, body, sender, hex)
  if type(ev) ~= "string" or type(sender) ~= "string" or sender == "" then return nil end
  local key = CE_FMT[ev]
  if not key then return nil end
  local tpl = rawget(_G, key)
  if type(tpl) ~= "string" then return nil end
  local pre, post = string.match(tpl, "^(.-)%%s(.*)$")
  if pre == nil then return nil end
  if string.find(post, "%s", 1, true) then return nil end

  local name = "[" .. sender .. "]"
  if type(hex) == "string" and string.len(hex) == 8 then
    local pfx = ""
    if U.DB and U.DB.chatZones == true then
      local z = NameZone(sender)
      if type(z) == "string" and z ~= "" then pfx = pfx .. ZoneHex(z) .. "[" .. z .. "]|r" end
    end
    if U.DB == nil or U.DB.chatLevels ~= false then
      local lv = NameLevel(sender)
      if type(lv) == "number" and lv > 0 then
        local lhex = LevelHex(lv)
        if type(lhex) ~= "string" then lhex = "|c" .. hex end
        pfx = pfx .. lhex .. "[" .. tostring(lv) .. "]|r"
      end
    end
    name = pfx .. "|c" .. hex .. "|Hplayer:" .. sender .. "|h[" .. sender .. "]|h|r"
  end
  local tc = ChatTypeColor(ev)
  if tc then
    return tc .. pre .. "|r" .. name .. tc .. post .. tostring(body or "") .. "|r"
  end
  return pre .. name .. post .. tostring(body or "")
end

-- ===== EH 的 EVAL_TB_CHAT_COLOR_LINE 移植 =====
local function ChatColorLine(msg)
  if type(msg) ~= "string" or msg == "" then return msg, nil end

  local function lastIndex(s, pat)
    local last, from = nil, 1
    while true do
      local i = string.find(s, pat, from, true)
      if not i then break end
      last, from = i, i + 1
    end
    return last
  end
  local function alreadyColored(pos)
    if pos <= 1 then return false end
    local pre = string.sub(msg, 1, pos - 1)
    local lc, lr = lastIndex(pre, "|c"), lastIndex(pre, "|r")
    if lc and (lr == nil or lc > lr) then return true end
    local lH, lh = lastIndex(pre, "|H"), lastIndex(pre, "|h")
    if lH and (lh == nil or lH > lh) then return true end
    return false
  end

  local cands, candSeen = {}, {}
  local function noteCandidate(name)
    if string.find(name, "[%[%]]") then return end
    local plain = string.gsub(name, "^%s*(.-)%s*$", "%1")
    if plain == "" or candSeen[plain] then return end
    candSeen[plain] = true
    table.insert(cands, plain)
  end
  local function paint(name, s, e)
    local tok = NameToken(name)
    if not tok then return nil end
    local hex = CLASS_COLOR[tok]
    if type(hex) ~= "string" or string.len(hex) ~= 8 then return nil end
    return string.sub(msg, 1, s - 1) .. "|c" .. hex .. string.sub(msg, s, e) .. "|r" ..
      string.sub(msg, e + 1)
  end

  local function paintLink(s, e, colS, colE)
    local cap = string.sub(msg, s, e)
    local nm = string.match(cap, "^|Hplayer:([^|]-)|h")
    local disp = string.match(cap, "%[([^%]]*)%]")
    local tok = nm and NameToken(nm) or nil
    if not tok and disp then tok = NameToken(disp) end
    if not tok then return nil end
    local hex = CLASS_COLOR[tok]
    if type(hex) ~= "string" or string.len(hex) ~= 8 then return nil end
    noteCandidate(nm or disp)
    local col = "|c" .. hex
    if colS then
      return string.sub(msg, 1, colS - 1) .. col .. string.sub(msg, colE + 1, e) ..
        string.sub(msg, e + 1), (nm or disp)
    end
    return string.sub(msg, 1, s - 1) .. col .. cap .. "|r" .. string.sub(msg, e + 1), (nm or disp)
  end

  local cs, ce, colcap = string.find(msg, "(|c%x+)(|Hplayer:[^|]-|h.-|h)", 1)
  if cs then
    local out, who = paintLink(cs + string.len(colcap), ce, cs, cs + string.len(colcap) - 1)
    if out then return out, who, cands end
  end

  local ls, le = string.find(msg, "(|Hplayer:[^|]-|h.-|h)", 1)
  if ls then
    local out, who = paintLink(ls, le, nil)
    if out then return out, who, cands end
  end

  local starts = { 1 }
  local from = 1
  while true do
    local s, e = string.find(msg, "[%]r]%s", from)
    if not s then break end
    table.insert(starts, e + 1)
    from = e + 1
  end
  local i
  for i = 1, table.getn(starts) do
    local sp = starts[i]
    local nm = string.match(string.sub(msg, sp), "^([^%s:\239\188\154|]+)")
    if nm and CharLen(nm) >= 2 then
      noteCandidate(nm)
      if not alreadyColored(sp) then
        local out = paint(nm, sp, sp + string.len(nm) - 1)
        if out then return out, nm, cands end
      end
    end
  end

  local from2 = 1
  local _i
  for _i = 1, 4 do
    local s, e = string.find(msg, "%[[^%[%]]*%]", from2)
    if not s then break end
    local inner = string.sub(msg, s + 1, e - 1)
    if string.find(inner, "|", 1, true) == nil then
      noteCandidate(inner)
      if not alreadyColored(s) then
        local out = paint(inner, s, e)
        if out then return out, inner, cands end
      end
    end
    from2 = e + 1
  end
  return msg, nil, cands
end

-- ===== AddMessage 钩子（职业色） =====
local FRAMES = { "DEFAULT_CHAT_FRAME", "ChatFrame1", "ChatFrame2", "ChatFrame3", "ChatFrame4",
  "ChatFrame5", "ChatFrame6", "ChatFrame7", "ChatFrame8", "ChatFrame9", "ChatFrame10" }
local wrappers = {}

local function HookFrame(f)
  if type(f) ~= "table" then return false end
  if wrappers[f] == f.AddMessage then return true end
  local orig = f.AddMessage
  if type(orig) ~= "function" then return false end
  local wrapper = function(self, text, ...)
    local out = text
    if not EhInstalled() and type(text) == "string" then
      if WhoHideOn() and WhoSystemLine(text) and (whoPending or (whoLast and Now() - whoLast < 3)) then
        return
      end
      local cand = WhoCandidate(text)
      if cand then WhoEnqueue(cand) end
      local ok, painted = pcall(ChatColorLine, text)
      if ok and type(painted) == "string" then out = painted end
    end
    return orig(self, out, ...)
  end
  wrappers[f] = wrapper
  f.AddMessage = wrapper
  return true
end

function U.InstallChatColor()
  if EhInstalled() then return 0 end
  local n = 0
  local i
  for i = 1, #FRAMES do
    local f = rawget(_G, FRAMES[i])
    if f and HookFrame(f) then n = n + 1 end
  end
  return n
end

-- ===== ChatFrame_OnEvent 钩子（等级 / 区域 / 名字格式）=====
local evOrig, evWrapper

local function IsEvStr(v)
  return type(v) == "string" and v ~= "" and string.find(v, "^CHAT_MSG") ~= nil
end

local function EvArgs(a1, ...)
  local cand = { a1 }
  local n = select("#", ...)
  local i
  for i = 1, n do cand[i + 1] = select(i, ...) end
  return cand
end

local function EventOf(e, a1, ...)
  local cand = EvArgs(a1, ...)
  if IsEvStr(e) then return e end
  local i
  for i = 1, #cand do
    if IsEvStr(cand[i]) then return cand[i] end
  end
  if type(e) == "string" and e ~= "" then return e end
  local ge = rawget(_G, "event")
  if type(ge) == "string" and ge ~= "" then return ge end
  return ""
end

local function MsgOf(a1, ...)
  local cand = EvArgs(a1, ...)
  local i
  for i = 1, #cand do
    local v = cand[i]
    if type(v) == "string" and v ~= "" and not IsEvStr(v) then return v end
    if type(v) == "number" then return tostring(v) end
  end
  local ga = rawget(_G, "arg1")
  if type(ga) == "string" and ga ~= "" and not IsEvStr(ga) then return ga end
  return nil
end

local function SenderOf(msg, a1, ...)
  local cand = EvArgs(a1, ...)
  local i
  for i = 1, #cand do
    local v = cand[i]
    if type(v) == "string" and v ~= "" and v ~= msg and not IsEvStr(v) then
      local len = CharLen(v)
      local bad = string.find(v, "[%s:|%[%]]") ~= nil
      if not bad and string.find(v, "\239\188\154", 1, true) ~= nil then bad = true end
      if not bad and len >= 2 and len <= 16 then return v end
    end
  end
  local ga = rawget(_G, "arg2")
  if type(ga) == "string" and ga ~= "" and ga ~= msg then return ga end
  return nil
end

local function InstallChatEvent()
  if EhInstalled() then return false end
  local cur = rawget(_G, "ChatFrame_OnEvent")
  if type(cur) ~= "function" then return false end
  if cur == evWrapper then return true end
  evOrig = cur
  evWrapper = function(e, a1, ...)
    if EhInstalled() then return evOrig(e, a1, ...) end
    local ev = EventOf(e, a1, ...)
    local msg = MsgOf(a1, ...)
    if type(ev) == "string" and string.find(ev, "CHAT_MSG") and type(msg) == "string" and msg ~= "" then
      local sender = nil
      local ga = rawget(_G, "arg2")
      if type(ga) == "string" and ga ~= "" then sender = ga end
      if sender == nil then sender = SenderOf(msg, a1, ...) end
      local plain = sender
      if type(plain) == "string" then
        plain = string.gsub(plain, "|c%x+", "")
        plain = string.gsub(plain, "|r", "")
      end
      if type(plain) == "string" then WhoEnqueue(plain) end
      local cand = WhoCandidate(msg)
      if cand then WhoEnqueue(cand) end
      if plain and type(plain) == "string" then
        local tok = NameToken(plain)
        local hex = tok and CLASS_COLOR[tok] or nil
        if hex then
          local tip = ChatCompose(string.upper(ev), msg, plain, hex)
          local fr = rawget(_G, "DEFAULT_CHAT_FRAME")
          if tip and fr and type(fr.AddMessage) == "function" then
            pcall(fr.AddMessage, fr, tip)
            return
          end
        end
      end
      local out = ChatColorLine(msg)
      if out ~= msg then return evOrig(e, out, ...) end
    end
    return evOrig(e, a1, ...)
  end
  rawset(_G, "ChatFrame_OnEvent", evWrapper)
  return rawget(_G, "ChatFrame_OnEvent") == evWrapper
end

-- ===== 数据刷新 =====
local function RefreshAll()
  if EhInstalled() then return end
  HarvestThrottled(nil)
end

U.On("PLAYER_LOGIN", function() RefreshAll(); U.InstallChatColor(); InstallChatEvent() end)
U.On("PLAYER_ENTERING_WORLD", function() RefreshAll(); U.InstallChatColor(); InstallChatEvent() end)
U.On("GUILD_ROSTER_UPDATE", RefreshAll)
U.On("FRIENDLIST_UPDATE", RefreshAll)
U.On("WHO_LIST_UPDATE", function() WhoOnResults(); RefreshAll() end)
U.On("RAID_ROSTER_UPDATE", RefreshAll)
U.On("PARTY_MEMBERS_CHANGED", RefreshAll)
U.On("UNIT_NAME_UPDATE", RefreshAll)

local CacheEv = CreateFrame("Frame")
if CacheEv and CacheEv.RegisterEvent then
  local evs = { "GUILD_ROSTER_UPDATE", "FRIENDLIST_UPDATE", "WHO_LIST_UPDATE",
    "RAID_ROSTER_UPDATE", "PARTY_MEMBERS_CHANGED", "PLAYER_ENTERING_WORLD", "UNIT_NAME_UPDATE" }
  local i
  for i = 1, #evs do pcall(CacheEv.RegisterEvent, CacheEv, evs[i]) end
  CacheEv:SetScript("OnEvent", function()
    local e = rawget(_G, "event")
    if type(e) ~= "string" then e = rawget(_G, "arg1") end
    if e == "WHO_LIST_UPDATE" then WhoOnResults() end
    RefreshAll()
  end)
end

-- ChatFrame 可能晚建/被别的插件重包，定时补钩（EH 已安装时直接跳过）。
U.TickEvery("chatcolor_hooks", 1, function()
  if EhInstalled() then return end
  U.InstallChatColor()
  InstallChatEvent()
end)
U.TickEvery("chatcolor_who", 1, function()
  if EhInstalled() then return end
  WhoTick()
end)

function U.ChatDiag()
  local total = 0
  local i
  for i = 1, 10 do
    if rawget(_G, "ChatFrame" .. i) then total = total + 1 end
  end
  local hooked = 0
  for i = 1, 10 do
    local f = rawget(_G, "ChatFrame" .. i)
    if f and wrappers[f] == f.AddMessage then hooked = hooked + 1 end
  end
  U.Say(string.format(U.L("聊天框 有=%d 已挂钩=%d  EH=%s"), total, hooked, tostring(EhInstalled())))
  U.Say(string.format(U.L("职业色=%s 等级=%s 区域=%s 已缓存=%d"),
    EhInstalled() and U.L("让位") or U.L("开"),
    (U.DB and U.DB.chatLevels ~= false) and U.L("开") or U.L("关"),
    (U.DB and U.DB.chatZones == true) and U.L("开") or U.L("关"),
    NameCount()))
  local ws = U.ChatWhoState()
  U.Say(string.format(U.L("自动/who=%s 隐藏结果行=%s 队列=%d 等待=%s 发送=%d 命中=%d 超时=%d 未命中=%d"),
    ws.on and U.L("开") or U.L("关"), ws.hide and U.L("开") or U.L("关"), ws.queued, tostring(ws.pending or U.L("无")),
    ws.sent, ws.hit, ws.timeout, ws.missN))
end

-- 首次加载就补一次
pcall(RefreshAll)
pcall(U.InstallChatColor)
pcall(InstallChatEvent)
