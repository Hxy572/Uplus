-- 方法读取缓存：Uplus 已加载就用它的缓存，否则退回直接读（这两个文件可能被单独加载）
local function L(s)
  if type(Uplus) == "table" and type(Uplus.L) == "function" then return Uplus.L(s) end
  return s
end

local function MTH(o, n)
  local A = Uplus
  if A and A.Method then return A.Method(o, n) end
  return o and o[n]
end

local function GetSaved(name)
  local A = Uplus
  if type(A) == "table" and type(A.GetGlobal) == "function" then
    local v = A.GetGlobal(name)
    if v ~= nil then return v end
  end
  return rawget(_G, name)
end

local function SetSaved(name, value)
  local A = Uplus
  if type(A) == "table" and type(A.SetGlobal) == "function" then return A.SetGlobal(name, value) end
  _G[name] = value
end

local function Store()
  local A = Uplus
  if type(A) == "table" and type(A.store) == "table" then return A.store end
  return GetSaved("UplusDB")
end

-- DebuffTimer.lua 是 EvalHelp 1.86.1 的原文件，一个字节都没改。
-- 这个文件只补它依赖的几个 EVAL_* 接口（照着 EH 的 compat 写法），外加存档与 /ud 命令。
UplusDebuffDB = UplusDebuffDB or {}
local DB = UplusDebuffDB

-- Uplus 的 debuff/buff 监控配置存在自己的 Uplus.TimerCfg 里；
-- 不读写 EvalHelp 的 EVAL_HELP_CONFIG，两个插件互不影响。
-- 注意：这个客户端的嵌套表落盘不可靠，所以另外压成一行字符串存在 cfgStr，
-- 读取时优先用字符串还原，再退回嵌套表。
local function putStr(prefix, v, out)
  local t = type(v)
  if t == "table" then
    local k, w
    for k, w in pairs(v) do
      if type(k) == "string" or type(k) == "number" then
        putStr(prefix .. "." .. tostring(k), w, out)
      end
    end
  elseif t == "number" then
    out[#out + 1] = prefix .. "=n:" .. tostring(v)
  elseif t == "boolean" then
    out[#out + 1] = prefix .. "=b:" .. (v and "1" or "0")
  elseif t == "string" then
    out[#out + 1] = prefix .. "=s:" .. tostring(v)
  end
end

local function setPath(root, path, v)
  local node = root
  local i
  for i = 1, #path - 1 do
    local k = path[i]
    local n = tonumber(k)
    if n then k = n end
    if type(node[k]) ~= "table" then node[k] = {} end
    node = node[k]
  end
  local last = path[#path]
  local n = tonumber(last)
  if n then last = n end
  node[last] = v
end

local function fromStr(root, txt)
  if type(txt) ~= "string" or txt == "" then return root end
  -- 客户端存档可能把换行写成字面 \n 两字符，先还原；分隔符也接受 |
  txt = string.gsub(txt, "\\n", "\n")
  txt = string.gsub(txt, "\\r", "")
  local line
  for line in string.gmatch(txt, "[^\n|]+") do
    local key, val = string.match(line, "^([^=]+)=(.*)$")
    if key and val then
      local kind, raw = string.sub(val, 1, 1), string.sub(val, 3)
      local v = nil
      if kind == "n" then v = tonumber(raw)
      elseif kind == "b" then v = (raw == "1")
      elseif kind == "s" then v = string.gsub(raw, "\\n", "\n") end
      if v ~= nil then
        local path = {}
        local seg
        for seg in string.gmatch(key, "[^%.]+") do path[#path + 1] = seg end
        if #path > 0 then setPath(root, path, v) end
      end
    end
  end
  return root
end

if type(DB.cfg) ~= "table" then DB.cfg = {} end
local C = DB.cfg
-- Uplus 现在按角色分档：当前角色自己的 debuffCfgStr 优先，
-- 其次才是顶层字符串 UplusDebuffCfg / UplusDebuffDB.cfgStr（旧版账号级存档）
local active = Uplus
local activeDB = (type(active) == "table") and active.DB or nil
local activeCfg = (type(activeDB) == "table") and activeDB.debuffCfgStr or nil
local hasActive = type(activeCfg) == "string" and activeCfg ~= ""
local rawCfg = GetSaved("UplusDebuffCfg")
if type(rawCfg) ~= "string" or rawCfg == "" then
  rawCfg = DB.cfgStr
end
if hasActive then
  pcall(fromStr, C, activeCfg)
  UUDebuffSaveInfo = { used = "char" }
elseif type(rawCfg) == "string" and rawCfg ~= "" then
  pcall(fromStr, C, rawCfg)
end
-- 备用通道：Uplus 自己的配置串（UplusCfg / UplusDB）——面板设置正是靠它存住的
local ub = Store()
if not hasActive
  and type(ub) == "table" and type(ub.debuffCfgStr) == "string" and ub.debuffCfgStr ~= "" then
  pcall(fromStr, C, ub.debuffCfgStr)
  -- 只要这一处能读到值，就以它为准（它在上一版可能更新）
  UUDebuffSaveInfo = UUDebuffSaveInfo or {}
  UUDebuffSaveInfo.used = "dbU"
end
local udb = GetSaved("UnrealUIDB")
if not hasActive
  and type(udb) == "table" and type(udb.uuplusDebuffCfg) == "string" and udb.uuplusDebuffCfg ~= "" then
  pcall(fromStr, C, udb.uuplusDebuffCfg)
  UUDebuffSaveInfo = UUDebuffSaveInfo or {}
  UUDebuffSaveInfo.used = (UUDebuffSaveInfo.used == "dbU") and "dbU+uu" or "uu"
end
-- 存档自查：/ud 状态 会显示各通道长度和最终用的哪个
local srcUsed = "none"
if hasActive then
  srcUsed = "char"
else
  if type(udb) == "table" and type(udb.uuplusDebuffCfg) == "string" and udb.uuplusDebuffCfg ~= "" then
    srcUsed = "uu"
  end
  if type(ub) == "table" and type(ub.debuffCfgStr) == "string" and ub.debuffCfgStr ~= "" then
    srcUsed = (srcUsed == "uu") and "dbU+uu" or "dbU"
  end
  if type(rawCfg) == "string" and rawCfg ~= "" and srcUsed == "none" then srcUsed = "top" end
end
UUDebuffSaveInfo = {
  top = type(rawCfg) == "string" and #tostring(rawCfg or "") or -1,
  db = type(ub) == "table" and type(ub.debuffCfgStr) == "string" and #tostring(ub.debuffCfgStr or "") or -1,
  uu = type(udb) == "table" and type(udb.uuplusDebuffCfg) == "string" and #tostring(udb.uuplusDebuffCfg or "") or -1,
  used = srcUsed,
}
local freshInstall = (type(Uplus) == "table" and Uplus.freshInstall) and true or false
if C.dtOn == nil then C.dtOn = not freshInstall end
if type(C.debuffCfg) ~= "table" then C.debuffCfg = {} end
if freshInstall then
  if C.debuffCfg.bOn == nil then C.debuffCfg.bOn = 0 end
  if C.debuffCfg.pOn == nil then C.debuffCfg.pOn = 0 end
end
if type(C.tb) ~= "table" then C.tb = {} end
if C.tb.debuffTimer == nil then C.tb.debuffTimer = not freshInstall end
if C.tb.dismount == nil then C.tb.dismount = not freshInstall end
if C.tb.dismountAuto == nil then C.tb.dismountAuto = not freshInstall end
if type(Uplus) ~= "table" then Uplus = {} end
Uplus.TimerCfg = C
DB.cfg = C

function UP_TB_CFG() return Uplus.TimerCfg.tb end

-- 中文提示（从 EH 的中文包里取的这几条）
local DT_TEXT = {
  DT_BTN_CFG = L("配置"),
  DT_BTN_STATE = L("状态"),
  DT_OFF_MSG = L("目标 debuff 冷却时间：关（不扫、不画，一个动作都不做）"),
  DT_ON_MSG = L("目标 debuff 冷却时间：开（两处都显示：目标头像下方 + 屏幕血条下方）"),
}

function UP_L(k, ...)
  local v = DT_TEXT[k]
  if type(v) ~= "string" then return k end
  if select("#", ...) > 0 then
    local ok, r = pcall(string.format, v, ...)
    if ok then return r end
  end
  return v
end

local function chat(msg)
  if type(DEFAULT_CHAT_FRAME) == "table" and DEFAULT_CHAT_FRAME.AddMessage then
    pcall(DEFAULT_CHAT_FRAME.AddMessage, DEFAULT_CHAT_FRAME, tostring(msg))
  end
end

function UP_SAY(msg) chat(msg) end
function UP_SAY_FORCE(msg) chat(msg) end
function UP_TB_SAY(msg) chat(msg) end
function UP_LOGLINE() end

-- EH 的 UI 像素换算
local function uiScale()
  local h = 0
  if UIParent and UIParent.GetHeight then
    local ok, v = pcall(MTH(UIParent, "GetHeight"), UIParent)
    if ok and type(v) == "number" then h = v end
  end
  if h < 200 then h = 768 end
  local s = h / 768
  if s < 0.8 then s = 0.8 end
  if s > 1.6 then s = 1.6 end
  return s
end
function UP_UI_PX(v) return (tonumber(v) or 0) * uiScale() end
function UP_UI_FS(v) return math.max(8, math.floor((tonumber(v) or 12) * uiScale() + 0.5)) end

-- 命令：/ud（等同 EH 里的 debuff 这条）；/ud 开、/ud 关 都走原逻辑
SlashCmdList["UUDEBUFF"] = function(msg)
  if type(UP_DT_CMD) ~= "function" then chat(L("debuff 计时还没载入")) return end
  -- EH 这条命令的原始格式是「debuff <子命令>」，这里把 /ud 的参数接上去
  local m = string.gsub(tostring(msg or ""), "^%s*(.-)%s*$", "%1")
  -- /ud np = 姓名版诊断（看图标到底挂在哪）
  if m == "np" then
    if type(UP_NP_DIAG) == "function" then return UP_NP_DIAG() end
    chat(L("姓名版诊断未就绪"))
    return
  end
  -- 直接 /ud = 打开配置面板；/ud 状态 才看状态
  if m == "" then m = L("debuff 配置") else m = "debuff " .. m end
  pcall(UP_DT_CMD, m)
end
SLASH_UUDEBUFF1 = "/ud"

-- 存档：配置表就是 Uplus.TimerCfg 本体。
-- 除了退出写回，每次改配置也立刻写进 SavedVariables，否则半路杀进程/重载就丢设置。
function UP_DT_SAVE_CFG()
  local out = {}
  local k, v
  local source = (type(Uplus) == "table" and type(Uplus.TimerCfg) == "table") and Uplus.TimerCfg or C
  for k, v in pairs(source) do
    putStr(tostring(k), v, out)
  end
  local s = table.concat(out, "|")
  SetSaved("UplusDebuffCfg", s)   -- 顶层字符串
  UplusDebuffDB.cfgStr = s       -- 旧落点
  UplusDebuffDB.cfg = source
  -- 关键：再写进 Uplus 自己的存档（它走的 UplusCfg 字符串通道是验证过能存住的）
  local ub = Store()
  if type(ub) == "table" then
    ub.debuffCfgStr = s
    if type(Uplus) == "table" and type(Uplus.DB) == "table" then
      Uplus.DB.debuffCfgStr = s
      if type(Uplus.Save) == "function" then pcall(Uplus.Save) end
    end
  end
  local udb2 = GetSaved("UnrealUIDB")
  if type(udb2) == "table" then udb2.uuplusDebuffCfg = s end
  UUDebuffSaveInfo = { top = #s, db = #s, used = "save" }
  return true
end
local ev = CreateFrame("Frame")
pcall(ev.RegisterEvent, ev, "PLAYER_LOGOUT")
ev:SetScript("OnEvent", function()
  pcall(UP_DT_SAVE_CFG)
end)

-- 这个客户端没有系统姓名板接口，但 UnrealUI 自己维护了姓名版：
-- UnrealUIMobile.nameplates().targetOverlay 就是「当前目标那块姓名版」，
-- .plate 是原生姓名版帧，.health 是血条。图标锚到它下面即可跟着目标走。
local function npModule()
  if Uplus and Uplus.DB and Uplus.DB.uuiOff then return nil end
  local m = rawget(_G, "UnrealUIMobile")
  if type(m) ~= "table" then return nil end
  local np = m.nameplates
  if type(np) == "table" then return np end
  if type(np) == "function" then
    local ok, v = pcall(np)
    if ok and type(v) == "table" then return v end
  end
  return nil
end

local function ovText(o)
  if type(o) ~= "table" then return nil end
  local n = o.name
  if type(n) == "string" then return n end
  if type(n) == "table" and type(n.GetText) == "function" then
    local ok, v = pcall(MTH(n, "GetText"), n)
    if ok and type(v) == "string" then return v end
  end
  local fs = o.text or o.label
  if type(fs) == "table" and type(fs.GetText) == "function" then
    local ok, v = pcall(MTH(fs, "GetText"), fs)
    if ok and type(v) == "string" then return v end
  end
  return nil
end

-- 名字比对：先用 overlay.name（原逻辑），再用 parts.name 完整名兜一次
local function nameHit(o, name)
  if type(name) ~= "string" or name == "" then return false end
  local function hit(v)
    return type(v) == "string" and v ~= "" and (v == name or string.find(v, name, 1, true) == 1)
  end
  if hit(ovText(o)) then return true end
  local p = o and o.parts
  if type(p) == "table" and type(p.name) == "table" and type(p.name.GetText) == "function" then
    local okp, vp = pcall(MTH(p.name, "GetText"), p.name)
    if okp and hit(vp) then return true end
  end
  return false
end

local function visible(o)
  if type(o) ~= "table" or not o.plate then return false end
  local ok, v = pcall(function() return o.plate:IsVisible() end)
  return ok and v and true or false
end

-- 目标板优先按名字认：多个板同时挂着 isTarget 标记的情况见过（选中目标旁边的怪
-- 也会被标），按名字对最稳。
local function findTargetPlate()
  local name = nil
  pcall(function() name = UnitName("target") end)
  local np = npModule()
  if not np then return nil end

  local function pickByName(list)
    if type(list) ~= "table" or type(name) ~= "string" or name == "" then return nil end
    local k, o
    for k, o in pairs(list) do
      if type(o) == "table" and visible(o) and nameHit(o, name) then return o end
    end
    return nil
  end

  local byName = pickByName(np.registry)
  if byName then return byName end

  local order = np.order
  if type(order) == "table" and type(name) == "string" then
    local i
    for i = 1, table.getn(order) do
      local o = order[i]
      if type(o) == "table" and visible(o) and nameHit(o, name) then return o end
    end
  end

  -- 名字认不出来才退回客户端的 isTarget 标记
  local ov = np.targetOverlay
  if ov and visible(ov) then return ov end
  local reg = np.registry
  if type(reg) == "table" then
    local k, o
    for k, o in pairs(reg) do
      if visible(o) and o.isTarget then return o end
    end
  end
  if type(order) == "table" then
    local i
    for i = 1, table.getn(order) do
      local o = order[i]
      if visible(o) and o.isTarget then return o end
    end
  end
  return nil
end

-- 兜底：直接扫 WorldFrame 子帧，找名字和张贴目标一致的那块（不依赖 np 内部状态）
local function scanByName()
  local world = rawget(_G, "WorldFrame")
  if not world then return nil end
  local name = nil
  pcall(function() name = UnitName("target") end)
  if type(name) ~= "string" or name == "" then return nil end
  local ok, kids = pcall(function() return { world:GetChildren() } end)
  if not ok or type(kids) ~= "table" then return nil end
  local i, j
  for i = 1, table.getn(kids) do
    local f = kids[i]
    local fn = nil
    pcall(function() fn = f:GetName() end)
    if not (type(fn) == "string" and string.find(fn, "^UnrealUIMobilePlate%d+$")) then
      -- 跳过客户端姓名版自己的帧，只扫别处（与注释一致）
      local rok, regs = pcall(function() return { f:GetRegions() } end)
      if rok and type(regs) == "table" then
        for j = 1, table.getn(regs) do
          local r = regs[j]
          local txt = nil
          pcall(function() if r.GetObjectType and r:GetObjectType() == "FontString" then txt = r:GetText() end end)
          if txt == name then return f end
        end
      end
    end
  end
  return nil
end

-- 锚点每帧都会被问一次，翻表加个短缓存，别把帧率吃了
local npCache, npCacheAt = nil, -999
local function targetPlate()
  local gt = rawget(_G, "GetTime")
  local t = 0
  if type(gt) == "function" then local ok, v = pcall(gt) if ok and tonumber(v) then t = tonumber(v) end end
  if t > 0 and npCacheAt > 0 and (t - npCacheAt) < 0.25 then return npCache end
  npCacheAt = t
  npCache = findTargetPlate()
  return npCache
end

-- /ud np ：姓名版诊断，直接把状态打到聊天
-- 简报：姓名版模块状态，一行塞进锚点诊断
function UP_NP_BRIEF()
  local np = npModule()
  if not np then return L("姓名版模块=无") end
  local regN, orderN = 0, 0
  if type(np.registry) == "table" then local k for k in pairs(np.registry) do regN = regN + 1 end end
  if type(np.order) == "table" then orderN = table.getn(np.order) end
  local ov = np.targetOverlay
  local nm = nil
  pcall(function() nm = UnitName("target") end)
  return string.format(L("模块=有 注册=%d 列表=%d 目标块=%s 目标名=%s"), regN, orderN, ov and L("有") or L("无"), tostring(nm))
end

function UP_NP_DIAG()
  local m = rawget(_G, "UnrealUIMobile")
  local np = npModule()
  local tname = nil
  pcall(function() tname = UnitName("target") end)
  local parts = { L("姓名版 模块=") .. (np and L("有") or L("无")) }
  if np then
    parts[#parts+1] = L("已接管=") .. tostring(np.diag and np.diag.plates)
    parts[#parts+1] = L("列表=") .. tostring(type(np.order) == "table" and table.getn(np.order) or "nil")
    local ov = np.targetOverlay
    parts[#parts+1] = L("目标块=") .. (ov and (ov.plate and L("有plate") or L("只有overlay")) or "nil")
    if ov then
      local nm = nil pcall(function() nm = ov.name end)
      parts[#parts+1] = L("块名=") .. tostring(nm)
      local vis = "?"
      if ov.plate then pcall(function() vis = tostring(ov.plate:IsVisible()) end) end
      parts[#parts+1] = L("可见=") .. vis
    end
    local f = findTargetPlate()
    parts[#parts+1] = L("选中块=") .. (f and L("有") or L("无"))
    if np.diag then
      parts[#parts+1] = L("拒绝=") .. tostring(np.diag.rejected) .. L(" 失败=") .. tostring(np.diag.failures)
    end
  end
  parts[#parts+1] = L("目标名=") .. tostring(tname)
  parts[#parts+1] = L("客户端表=") .. tostring(type(m))
  local msg = L("姓名版诊断 ") .. table.concat(parts, " ")
  if type(say) == "function" then say(msg) elseif type(DEFAULT_CHAT_FRAME) == "table" then DEFAULT_CHAT_FRAME:AddMessage(msg) end
  return msg
end

function UP_NPBAR_FRAME()
  local ov = targetPlate()
  if ov then
    if ov.health then
      local vis = true
      pcall(function() vis = ov.health:IsVisible() and true or false end)
      return vis and ov.health or nil
    end
    return ov.plate or ov
  end
  return rawget(_G, "TargetFrameHealthBar") or rawget(_G, "TargetFrame")
end

function UP_NP_ANCHOR_TO_PLATE(frame, gap, ox, oy)
  if not frame then return false end
  local ov = targetPlate()
  local host = ov and (ov.health or ov.plate) or nil
  local fromPlate = host ~= nil
  if not host then
    host = scanByName()
    -- 扫 WorldFrame 找到的也是目标姓名版，之前漏标成兜底，诊断才误报「没认出」
    if host then fromPlate = true end
  end
  if not host then
    -- 没姓名版（没目标/远目标）就退回原生目标框
    host = rawget(_G, "TargetFrameHealthBar") or rawget(_G, "TargetFrame")
    fromPlate = false
    if not host then return false, nil end
  end
  local vis = true
  pcall(function() vis = host:IsVisible() and true or false end)
  if not vis then
    -- 看得见才算：看不见时告诉调用方是兜底还是姓名版
    return false, fromPlate and "plate" or "frame"
  end
  pcall(frame.ClearAllPoints, frame)
  local y = -((tonumber(gap) or 3) - (tonumber(oy) or 0))
  local ok = pcall(frame.SetPoint, frame, "TOPLEFT", host, "BOTTOMLEFT", tonumber(ox) or 0, y)
  if ok then
    pcall(frame.SetFrameStrata, frame, "MEDIUM")
    pcall(frame.SetFrameLevel, frame, 90)
  end
  return ok, fromPlate and "plate" or "frame"
end

-- ===== EH DismountHelper 需要的几个接口（原样搬过来的模块要它们）=====
function UP_TRUTHY(v) return v and true or false end
function UP_WHEEL_DIR() return 1 end
function UP_MOB_WIRE() return nil end
function UP_ASSIST_REG() return nil end
function UP_DD_OPEN() return false end
function UP_IG_TOPLEFT() return nil end
function UP_IG_SCREEN() return nil end
function UP_UI_STRATA_SYNC() end
function UP_TB_REFRESH() end

-- 角色配置：直接用本插件的存档表
function UP_TB_CHAR_STORE()
  local c = (type(Uplus) == "table" and type(Uplus.TimerCfg) == "table") and Uplus.TimerCfg or nil
  if type(c) ~= "table" then
    c = {}
    if type(Uplus) == "table" then Uplus.TimerCfg = c end
  end
  if type(c.tb) ~= "table" then c.tb = {} end
  return c.tb
end

-- 坐骑识别靠读 buff 的工具提示文字，这里用游戏自带的 GameTooltip
function UP_WTT_MAY_READ() return true end

local function wttReady()
  local gt = rawget(_G, "GameTooltip")
  if type(gt) ~= "table" then return false end
  rawset(_G, "UP_HELP_WTT", gt)
  local map = {
    TextLeft1 = "GameTooltipTextLeft1",
    TextLeft2 = "GameTooltipTextLeft2",
    TextLeft3 = "GameTooltipTextLeft3",
    TextRight1 = "GameTooltipTextRight1",
  }
  local k, v
  for k, v in pairs(map) do
    local fs = rawget(_G, v)
    if fs then rawset(_G, "UP_HELP_WTT" .. k, fs) end
  end
  return true
end
pcall(wttReady)
