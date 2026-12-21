-- Uplus 存档：默认值 + 旧存档兼容（0.1.1 的字段原样可读）
Uplus = Uplus or {}
local U = Uplus

local D = {
  v = 2,
  cols = 6, size = 58, gap = 6, barScale = 1, editBar = 1,
  barConf = {},
  bg = false, simple = false, lock = false,
  bars = { true, false, false, false },
  anchors = {},
  barsOff = true,     -- 默认用客户端自带动作条；false 就恢复 Uplus 的四条
  slotNums = true,
  modMenu = true, modBar = true,
  dmAuto = true, dmShow = true, dmSize = 40, dmAlpha = 1,
  panelScale = 1,
  lootConfirm = true,   -- 拾取后绑定装备自动确认（控件页开关）
  locAlert = true,      -- 失控警报：被控制技能命中时显示图标
  locSize = 92,         -- 失控警报图标大小
  locAlpha = 1,         -- 失控警报图标透明度
  locX = 0,             -- 失控警报中心横向偏移
  locY = 130,           -- 失控警报中心纵向偏移
}

-- ===== 按角色分档 =====
-- 这个客户端的存档有时会被写成字符串（util.lua 里 UplusKeysDB 就按 string 兜）。
-- 现在 UplusDB 是容器：
--   { storeRev=3, profiles={ [角色-服务器]=配置表 }, current=..., seed=旧账号配置 }
-- U.DB 仍然指向当前角色的那张配置表，其它模块不用改。
-- seed 用来给以后新登录的角色当初始配置：老玩家每个角色先继承原来那套，
-- 之后各自修改互不影响。
local function DeepCopy(v)
  if type(v) ~= "table" then return v end
  local out = {}
  local k, w
  for k, w in pairs(v) do out[k] = DeepCopy(w) end
  return out
end

local function CharKey()
  local name, realm
  local fn = rawget(_G, "UnitName")
  if type(fn) == "function" then
    local ok, v = pcall(fn, "player")
    if ok and type(v) == "string" and v ~= "" then name = v end
  end
  if not name then
    fn = U.GetGlobal("GetUnitName")
    if type(fn) == "function" then
      local ok, v = pcall(fn, "player")
      if ok and type(v) == "string" and v ~= "" then name = v end
    end
  end
  local hasName = name ~= nil
  fn = U.GetGlobal("GetRealmName")
  if type(fn) == "function" then
    local ok, v = pcall(fn)
    if ok and type(v) == "string" then realm = v end
  end
  local fallbackKey = (realm and realm ~= "") and (realm .. "-player") or "player"
  fallbackKey = string.gsub(fallbackKey, "%.", "_")
  if not name then name = "player" end
  local key = (realm and realm ~= "") and (realm .. "-" .. name) or name
  -- 配置串用点分路径，键里不能出现点
  key = string.gsub(key, "%.", "_")
  return key, hasName, fallbackKey
end

local function IsStore(t)
  return type(t) == "table" and type(t.profiles) == "table"
end

-- 补默认值 + 清旧字段：初次载入和登录后补角色键都走这里
local function PrepProfile(p)
  local k, v
  for k, v in pairs(D) do
    if p[k] == nil then
      if type(v) == "table" then
        local t = {}
        local i
        for i = 1, #v do t[i] = v[i] end
        p[k] = t
      else
        p[k] = v
      end
    end
  end
  local stale = { "size62", "size58", "anchorV2", "posV4", "posV5", "chatFixLock", "chatFixHide",
    "chatHide", "chatHideRev", "chatPin", "uuichatHide",
    "bagBtn", "bagManual", "bagSig", "bagKeys", "bagKeysStr", "bagIgnore", "bagPos", "filterPos", "modBag",
    "strataOff" }
  local i
  for i = 1, #stale do p[stale[i]] = nil end
  -- 移动轮盘：位置/大小归客户端，存档里只留透明度
  local alpha = 1
  if type(p.wheel) == "table" then alpha = tonumber(p.wheel.alpha) or 1 end
  if alpha < 0.2 then alpha = 0.2 elseif alpha > 1 then alpha = 1 end
  p.wheel = { alpha = alpha }
  if type(p.bars) ~= "table" then p.bars = { true, false, false, false } end
  if type(p.anchors) ~= "table" then p.anchors = {} end
  if type(p.barConf) ~= "table" then p.barConf = {} end
  if p.barsOff == nil then p.barsOff = true end
  if p.extraOff == nil then p.extraOff = true end
  -- 原生动作条与原生跳跃/目标保持一致：旧存档第一次升级时，如果动作条
  -- 已经是客户端自带，就把 Uplus 自绘的跳/目切回原生按钮。之后仍允许
  -- 玩家在“跳跃/目标”页单独恢复 Uplus 按钮，不再强制覆盖。
  if p.nativeExtraLinked == nil then
    p.nativeExtraLinked = true
    if p.barsOff == true then p.extraOff = true end
  end
  if type(p.extra) ~= "table" then p.extra = { jump = true, target = true } end
  if p.extra.jump == nil then p.extra.jump = true end
  if p.extra.target == nil then p.extra.target = true end
  if p.extra.tlPlayers == nil then p.extra.tlPlayers = true end
  if p.extra.tlMobs == nil then p.extra.tlMobs = true end
  if p.extra.tlNeutral == nil then p.extra.tlNeutral = true end
  if p.extra.tlPets == nil then p.extra.tlPets = true end
  if p.extra.tlX == nil then p.extra.tlX = 0 end
  if p.extra.tlY == nil then p.extra.tlY = 20 end
  if p.extra.tlSort == nil then p.extra.tlSort = "default" end
  if p.extra.tlCols == nil then p.extra.tlCols = 2 end
  if p.extra.tlCollapsed == nil then p.extra.tlCollapsed = false end
  if p.extra.tlLocked == nil then p.extra.tlLocked = false end
  if p.extra.tlAlpha == nil then p.extra.tlAlpha = 40 end
  if p.editKind == nil then p.editKind = "bar" end
  if p.editExtra ~= "target" and p.editExtra ~= "mount" then p.editExtra = "jump" end
  return p
end

local key, hasName, fallbackKey = CharKey()
U.charKey = key
U.charKeyReal = hasName

local saved = U.GetGlobal("UplusDB")
if type(saved) ~= "table" then saved = nil end

-- 从顶层字符串还原配置（不走 loadstring，这个客户端可能禁用它）
local raw = U.GetGlobal("UplusCfg")
if type(raw) ~= "string" or raw == "" then
  local udb = U.GetGlobal("UnrealUIDB")
  if type(udb) == "table" and type(udb.uuplusCfg) == "string" then raw = udb.uuplusCfg end
end
local parsed
if type(raw) == "string" and raw ~= "" and U.DeserializeTable then
  local t = {}
  local ok = pcall(U.DeserializeTable, raw, t)
  if ok and next(t) ~= nil then parsed = t end
end
if parsed and IsStore(parsed) then parsed.cfgLines = nil end

local store, legacy
if parsed and IsStore(parsed) then
  store = parsed
elseif saved and IsStore(saved) then
  store = saved
else
  -- 旧版平铺配置（账号级）：先留作 seed，当前角色继承
  if parsed then legacy = parsed
  elseif saved then legacy = saved end
  store = { storeRev = 3, profiles = {} }
  if legacy then store.seed = DeepCopy(legacy) end
end
if type(store.profiles) ~= "table" then store.profiles = {} end
U.store = store
U.SetGlobal("UplusDB", store)
U.cfgLoadedStore = (parsed and IsStore(parsed)) and true or ((saved and type(saved.profiles) == "table") and true or false)

-- 旧版本在角色名取不到时可能把档存在 fallbackKey（player / 服务器-player）里；
-- 这次一上来就有角色名，也要把这份共用档转给当前角色并留作 seed。
if hasName and fallbackKey and fallbackKey ~= key and type(store.profiles[fallbackKey]) == "table" then
  local shared = store.profiles[fallbackKey]
  store.seed = DeepCopy(shared)
  if type(store.profiles[key]) ~= "table" then store.profiles[key] = DeepCopy(shared) end
  store.profiles[fallbackKey] = nil
end

local cur = store.profiles[key]
local hadProfile = type(cur) == "table"
-- 只在完全没有旧配置（UplusCfg / UplusDB 都没有）时算首次安装；
-- 老用户的新角色或带 seed 的迁移不套用新默认值。
local freshInstall = (parsed == nil) and (saved == nil)
if not hadProfile then
  if type(store.seed) == "table" then
    cur = DeepCopy(store.seed)
  else
    cur = {}
  end
  store.profiles[key] = cur
end
store.current = key
U.DB = cur
if type(U.DB.cfgLines) ~= "number" then
  if hadProfile or type(store.seed) == "table" then U.DB.cfgLines = 1 else U.DB.cfgLines = 0 end
end
-- 首次安装：所有组件默认关闭，只开资源条；自动下马/拾取确认/自动站立也关。
-- 已有存档/后续角色不套用这套默认值。
if freshInstall then
  U.DB.chatBar = false
  U.DB.marks = false
  U.DB.dmAuto = false
  U.DB.dmShow = false
  U.DB.lootConfirm = false
  U.DB.autoStand = false
  U.DB.resOn = true
  U.DB.barsOff = true
  U.DB.extraOff = true
end
U.freshInstall = freshInstall or nil

PrepProfile(U.DB)

-- 每条动作条自己的布局配置
function U.BarConf(n)
  local c = U.DB.barConf[n]
  if type(c) ~= "table" then
    c = {
      cols = U.DB.cols or 6,
      size = U.DB.size or 58,
      gap = U.DB.gap or 6,
      scale = U.DB.barScale or 1,
    }
    U.DB.barConf[n] = c
  end
  if not c.cols then c.cols = 6 end
  if not c.size then c.size = 58 end
  local minSize = U.EXTRA_SIZE_MIN or 58
  local maxSize = U.EXTRA_SIZE_MAX or 154
  if c.size < minSize then c.size = minSize elseif c.size > maxSize then c.size = maxSize end
  if not c.gap then c.gap = 6 end
  if not c.scale then c.scale = 1 end
  if not c.slots then c.slots = 12 end
  if not c.alpha then c.alpha = 1 end
  return c
end

-- 这个客户端加载插件时 UnitName 可能还取不到，两个角色会都回退成 "player" 共用一套档。
-- 登录后能拿到角色名时，把当前的共用档复制给这个角色（同时留作 seed），之后各走各的。
function U.RefreshCharKey()
  local newKey, realName = CharKey()
  if not realName or type(newKey) ~= "string" or newKey == "" then return false end
  if newKey == U.charKey then
    U.charKeyReal = true
    return true
  end
  local store = (type(U.store) == "table" and U.store) or U.GetGlobal("UplusDB")
  if type(store) ~= "table" or type(store.profiles) ~= "table" then return false end
  local oldKey, oldProfile = U.charKey, U.DB
  local fallback = U.charKeyReal == false
  local target = store.profiles[newKey]
  if type(target) ~= "table" then
    if fallback and type(oldProfile) == "table" then
      target = DeepCopy(oldProfile)
    elseif type(oldProfile) == "table" then
      target = oldProfile
      if oldKey and store.profiles[oldKey] == oldProfile then store.profiles[oldKey] = nil end
    else
      target = {}
    end
    store.profiles[newKey] = target
  end
  if fallback and type(oldProfile) == "table" then
    if oldKey and store.profiles[oldKey] == oldProfile then store.profiles[oldKey] = nil end
    store.seed = DeepCopy(oldProfile)
  end
  U.charKey = newKey
  U.charKeyReal = true
  U.DB = target
  store.current = newKey
  U.store = store
  U.SetGlobal("UplusDB", store)
  if type(U.DB.cfgLines) ~= "number" then U.DB.cfgLines = 1 end
  PrepProfile(U.DB)
  return true
end

do
  local ev = CreateFrame("Frame")
  pcall(ev.RegisterEvent, ev, "PLAYER_LOGIN")
  pcall(ev.RegisterEvent, ev, "PLAYER_ENTERING_WORLD")
  ev:SetScript("OnEvent", function()
    if U.RefreshCharKey then pcall(U.RefreshCharKey) end
  end)
end

-- 这个客户端 PLAYER_LOGIN / PLAYER_ENTERING_WORLD 不保证触发（UnrealUI 就因此用
-- OnUpdate 兜底）。自己挂一个轻量 OnUpdate：角色名晚到时每 0.5 秒补试，最多 60 次。
if not U.charKeyReal then
  do
    local nextCheck, tries = 0, 0
    local ev = CreateFrame("Frame")
    ev:SetScript("OnUpdate", function()
      local now = (type(GetTime) == "function" and GetTime()) or 0
      if now < nextCheck then return end
      nextCheck = now + 0.5
      tries = tries + 1
      local ok = false
      if U.RefreshCharKey then ok = (pcall(U.RefreshCharKey) and U.charKeyReal) or false end
      if ok or tries >= 60 then
        ev:SetScript("OnUpdate", nil)
        if ev.Hide then pcall(ev.Hide, ev) end
      end
    end)
  end
end

-- 如果事件那一刻还取不到角色名，第一次改设置保存时再补一次迁移
function U.CharDiag()
  local store = (type(U.store) == "table" and U.store) or U.GetGlobal("UplusDB")
  local keys = {}
  if type(store) == "table" and type(store.profiles) == "table" then
    local k
    for k in pairs(store.profiles) do keys[#keys + 1] = tostring(k) end
  end
  table.sort(keys)
  local envSame = tostring(U.globalEnv == _G)
  U.Say(string.format("角色键=%s 真实名=%s 当前=%s 档案=%s 环境同G=%s",
    tostring(U.charKey), tostring(U.charKeyReal),
    tostring(type(store) == "table" and store.current or "?"),
    table.concat(keys, ", "), envSame))
end

-- 退出/重载时再强制写一次存档，避免客户端没及时落盘
do
  local ev = CreateFrame("Frame")
  pcall(ev.RegisterEvent, ev, "PLAYER_LOGOUT")
  ev:SetScript("OnEvent", function()
    local store = (type(U.store) == "table" and U.store) or U.GetGlobal("UplusDB")
    if type(store) == "table" and type(store.profiles) == "table" and type(U.DB) == "table" then
      store.profiles[U.charKey] = U.DB
      store.current = U.charKey
      U.store = store
      U.SetGlobal("UplusDB", store)
    else
      store = nil
    end
    -- 只有本次确实读到过配置、本来就没有配置、或整份多角色存档读成功了，才回写，
    -- 避免把好存档覆盖成默认值
    local raw = U.GetGlobal("UplusCfg")
    local parsed = tonumber(U.DB.cfgLines) or 0
    if parsed > 0 or type(raw) ~= "string" or raw == "" or U.cfgLoadedStore then
      local s = (store and U.SerializeStore and U.SerializeStore())
        or (U.SerializeDB and U.SerializeDB())
      if type(s) == "string" and s ~= "" then
        U.SetGlobal("UplusCfg", s)
        local udb = U.GetGlobal("UnrealUIDB")
        if type(udb) == "table" then udb.uuplusCfg = s end
      end
    end
  end)
end

-- 会话计数：用来判断这个客户端到底有没有把存档写下来
do
  U.DB.sessions = (tonumber(U.DB.sessions) or 0) + 1
  -- 注意：这里绝对不要 Save。载入时如果还原没成功，Save 会把好的字符串覆盖成默认值
end
