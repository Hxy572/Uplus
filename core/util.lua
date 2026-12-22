-- Uplus 核心工具：全局句柄、安全调用、存档落盘、打印
Uplus = Uplus or {}
local U = Uplus

-- 本地化默认回退：英文客户端由 core/locale.lua 覆盖。
if type(U.L) ~= "function" then
  function U.L(s) return s end
end

-- 这个客户端的线程全局表不一定是 _G（UnrealUI 用 getfenv(0) 读、写优先 setglobal）。
-- Uplus 的 SavedVariables 统一走这两个助手，避免写到 _G 却没落到真正的存档表。
local GLOBAL_ENV
do
  if type(getfenv) == "function" then
    local ok, env = pcall(getfenv, 0)
    if ok and type(env) == "table" then GLOBAL_ENV = env end
  end
  if not GLOBAL_ENV and type(_G) == "table" then GLOBAL_ENV = _G end
end

U.globalEnv = GLOBAL_ENV

function U.GetGlobal(name)
  if GLOBAL_ENV then return GLOBAL_ENV[name] end
  if type(getglobal) == "function" then return getglobal(name) end
  return nil
end

function U.SetGlobal(name, value)
  local setg = GLOBAL_ENV and rawget(GLOBAL_ENV, "setglobal") or setglobal
  if type(setg) == "function" then pcall(setg, name, value) end
  if GLOBAL_ENV then GLOBAL_ENV[name] = value return true end
  return false
end

-- 老名字存档迁移（UUPlus / UUDebuff → Uplus），只在第一次升级时搬一次
do
  local function pickStr(a, b) if type(a) == "string" and a ~= "" then return a end if type(b) == "string" and b ~= "" then return b end return nil end
  local function pickTbl(a, b) if type(a) == "table" then return a end if type(b) == "table" then return b end return nil end
  local v
  v = pickStr(U.GetGlobal("UplusCfg"), U.GetGlobal("UUPlusCfg")) if v then U.SetGlobal("UplusCfg", v) end
  v = pickTbl(U.GetGlobal("UplusDB"), U.GetGlobal("UUPlusDB")) if v then U.SetGlobal("UplusDB", v) end
  -- 关键字存档只在「新名字还没写过」时搬：用户把关键字删光后这里是空串 ""，
  -- 若照旧兜底去读 UUPlusKeysDB，删掉的关键字每次登录都会自己回来
  if U.GetGlobal("UplusKeysDB") == nil then
    v = pickStr(nil, U.GetGlobal("UUPlusKeysDB")) or pickTbl(nil, U.GetGlobal("UUPlusKeysDB"))
    if v then U.SetGlobal("UplusKeysDB", v) end
  end
  v = pickTbl(U.GetGlobal("UplusDebuffDB"), U.GetGlobal("UUDebuffDB")) if v then U.SetGlobal("UplusDebuffDB", v) end
  v = pickStr(U.GetGlobal("UplusDebuffCfg"), U.GetGlobal("UUDebuffCfg")) if v then U.SetGlobal("UplusDebuffCfg", v) end
end

-- 供 timer / bindconfirm 等用 _G.Uplus 取插件表的模块使用
U.SetGlobal("Uplus", U)

-- 兼容别名：老代码/旧测试里还叫 UUPlus，保持也能拿到同一个表（不影响玩家）
UUPlus = Uplus


U.move = false

-- ---------------------------------------------------------------------------
-- 方法读取缓存（照 UnrealUI mobile/widgetread.lua 的思路，同一个客户端特性）：
-- 这台客户端每次从控件上读方法（f.GetPoint）都会新建一个闭包，HUD 的定时器
-- 每秒要读几千次，垃圾回收压力直接落在帧上。已经拿在手里的方法再调用则不分配。
-- 所以把「Get* / Is* 这类只读方法」按控件缓存起来。
-- 写方法（Set*/Show/Hide/RegisterEvent…）永不缓存：UUI 和别的插件会热替换它们，
-- 必须每次现读。
-- 只给长期存活的控件用：GetRegions/GetChildren 可能每次返回新对象，缓存它们没有意义。
local METHOD_LIMIT = 2048
local methodHeld, methodCount = {}, 0
local methodIsReader = {}

function U.Method(object, name)
  local kind = type(object)
  -- 这个客户端的控件是 table；userdata 也放过（不同客户端实现不一样）
  if (kind ~= "table" and kind ~= "userdata") or type(name) ~= "string" then return nil end
  -- UIParent 的读方法会被客户端/测试热替换（屏幕尺寸那套），这类共享控件不缓存
  if object == rawget(_G, "UIParent") then return object[name] end
  local reader = methodIsReader[name]
  if reader == nil then
    reader = (string.find(name, "^Get") or string.find(name, "^Is")) and true or false
    methodIsReader[name] = reader
  end
  if not reader then return object[name] end
  local methods = methodHeld[object]
  if methods and methods[name] then return methods[name] end
  local fn = object[name]
  if type(fn) ~= "function" then return nil end
  -- 连续读两次拿到不同的函数 = 这个控件的读方法被换过（主题重挂/别的插件 hook），
  -- 这种不缓存，否则会一直拿到旧函数。
  if fn ~= object[name] then return fn end
  if not methods then
    if methodCount >= METHOD_LIMIT then
      methodHeld, methodCount = {}, 0
    end
    methods = {}
    methodHeld[object] = methods
    methodCount = methodCount + 1
  end
  methods[name] = fn
  return fn
end

-- 便捷别名：U.M(obj, "GetPoint")
U.M = U.Method

-- 缓存了多少个控件（诊断用）
function U.MethodCount()
  return methodCount
end

-- 清空缓存（测试里替换了控件方法后调用；游戏里不需要）
function U.MethodReset()
  methodHeld, methodCount = {}, 0
  return true
end

function U.G(name)
  if getglobal then return getglobal(name) end
  if _G then return _G[name] end
end

-- 这个客户端对 UplusDB 里嵌套表的落盘不太可靠，
-- 所以把配置压成「一行一个键值」存进顶层字符串 UplusCfg（不走 loadstring）

local function flatten(prefix, v, out)
  local t = type(v)
  if t == "table" then
    local k, w
    for k, w in pairs(v) do
      local key
      if prefix == "" then
        key = tostring(k)
      else
        key = prefix .. "." .. tostring(k)
      end
      flatten(key, w, out)
    end
  elseif t == "number" then
    out[#out + 1] = prefix .. "=n:" .. tostring(v)
  elseif t == "boolean" then
    out[#out + 1] = prefix .. "=b:" .. (v and "1" or "0")
  elseif t == "string" then
    out[#out + 1] = prefix .. "=s:" .. string.gsub(v, "\n", "\\n")
  end
end

function U.SerializeTable(tb)
  if type(tb) ~= "table" then return nil end
  local out = {}
  if not pcall(flatten, "", tb, out) then return nil end
  return table.concat(out, "\n")
end

-- 兼容旧接口：只序列化当前角色的配置表
function U.SerializeDB()
  return U.SerializeTable(U.DB)
end

-- 整份存档：包含所有角色的配置
function U.SerializeStore()
  local store = (type(U.store) == "table" and U.store) or U.GetGlobal("UplusDB")
  if type(store) == "table" and type(store.profiles) == "table" then
    return U.SerializeTable(store)
  end
  local wrap = { storeRev = 3, profiles = { [U.charKey or "player"] = U.DB } }
  return U.SerializeTable(wrap)
end

-- 解析：key.path=v 形式
local function parseTyped(s)
  if type(s) ~= "string" or #s < 3 then return nil end
  local kind, val = string.sub(s, 1, 1), string.sub(s, 3)
  if kind == "n" then return tonumber(val)
  elseif kind == "b" then return val == "1"
  elseif kind == "s" then return (string.gsub(val, "\\n", "\n")) end
  return nil
end

function U.DeserializeTable(raw, target)
  if type(raw) ~= "string" or raw == "" or type(target) ~= "table" then return false end
  -- 客户端把换行存成字面的 \n 两字符。这里必须先把分隔符还原再切行，
  -- 否则整个存档会被当成一行、一个键都读不出来；字符串值里的换行只可能出现在
  -- 尾部（前端已把它转义），代价是可以接受的。
  raw = string.gsub(raw, "\\n", "\n")
  local any = 0
  for line in string.gmatch(raw, "[^\n]+") do
    local key, val = string.match(line, "^([^=]+)=(.*)$")
    if key and val then
      local v = parseTyped(val)
      if v ~= nil then
        local parts = {}
        for p in string.gmatch(key, "[^%.]+") do parts[#parts + 1] = tonumber(p) or p end
        local node = target
        local i
        for i = 1, #parts - 1 do
          local pk = parts[i]
          if type(node[pk]) ~= "table" then node[pk] = {} end
          node = node[pk]
        end
        if #parts > 0 then node[parts[#parts]] = v end
        any = any + 1
      end
    end
  end
  target.cfgLines = any
  return any > 0
end

function U.DeserializeDB(raw)
  return U.DeserializeTable(raw, U.DB)
end

function U.Save()
  -- 登录事件如果没赶上（或当时角色名还没好），保存前先补做一次角色键迁移
  if type(U.RefreshCharKey) == "function" then pcall(U.RefreshCharKey) end
  local store = (type(U.store) == "table" and U.store) or U.GetGlobal("UplusDB")
  local s
  if type(store) == "table" and type(store.profiles) == "table" then
    -- 按角色存档：U.DB 是当前角色的配置，挂回 profiles 后整份写出
    if type(U.DB) == "table" and U.charKey then
      store.profiles[U.charKey] = U.DB
      store.current = U.charKey
    end
    U.store = store
    U.SetGlobal("UplusDB", store)
    s = U.SerializeStore()
  else
    U.store = nil
    s = U.SerializeDB()
  end
  if type(s) == "string" then
    U.SetGlobal("UplusCfg", s)
    -- 再往 UU 自己的存档里塞一份：UU 的设置一定能存住
    local udb = U.GetGlobal("UnrealUIDB")
    if type(udb) == "table" then udb.uuplusCfg = s end
  end
end

function U.Say(t)
  if DEFAULT_CHAT_FRAME and DEFAULT_CHAT_FRAME.AddMessage then
    if type(U.L) == "function" then t = U.L(t) end
    DEFAULT_CHAT_FRAME:AddMessage("|cff7CECFFUplus|r " .. tostring(t))
  end
end

-- 圆角边框贴图 tex/btn_round 的环厚 = 7/128。图标必须按同比例内缩，
-- 否则方图标的直角会从圆角外侧透出来（「角上的尖尖」）。传按钮边长即可。
U.ROUND_BAND = 9 / 128
function U.RoundInset(sz)
  sz = tonumber(sz) or 0
  if sz <= 0 then return 2 end
  local e = sz * 6.5 / 128   -- 环厚 7/128，取 6.5 留半像素重叠，保证不露缝
  if e < 1 then e = 1 end
  return e
end

-- 跳跃/目标/上马可选的皮肤：
--   round     = 现有暗底 + 金色圆角环
--   actionbar = UUI 动作条那种灰银斜边外框（内部透明）
function U.ExtraSkinMode()
  -- 跳跃/目标/上马统一使用 UUI 动作条素材，不再提供金色圆角皮肤。
  return "actionbar"
end

function U.ExtraInset(sz, mode)
  sz = tonumber(sz) or 0
  if sz <= 0 then return 2 end
  mode = mode or U.ExtraSkinMode()
  if mode == "actionbar" then
    -- 动作条边框的实线约 16/128，留 15/128 与图标轻微重叠，避免露缝
    local e = sz * 15 / 128
    if e < 1 then e = 1 end
    return e
  end
  return U.RoundInset(sz)
end

-- 动作条边框贴图的亮边从外圈约 4/128 处才开始（外面是透明/阴影）。
-- 间距 0 时按这段内缩做一点重叠，屏幕上的边框才真正贴住。
function U.ExtraBorderInset(sz)
  local v = tonumber(sz) or 0
  if v <= 0 then return 0 end
  -- UUI button-border 的可见灰边从贴图约 1/128 处开始（alpha 96/255），
  -- 之前的 4/128 把透明留白多扣了，导致吸附后的视觉间距偏大。
  if U.ExtraSkinMode() == "actionbar" then return v / 128 end
  return 0
end

-- 动作条格子间距：间距设为 0 时，用两侧边框的可见内缩做重叠补偿，
-- 让相邻格子真正边框挨着，而不是留一条由贴图透明边造成的缝。
function U.ActionBarGap(sz, gap)
  local s = tonumber(sz) or 0
  local g = tonumber(gap) or 0
  if s > 0 and U.ExtraBorderInset then
    g = g - 2 * U.ExtraBorderInset(s)
  end
  return g
end

-- 动作条图标内缩：UUI 边框四角的实线大约从 10/128 开始，
-- 图标缩到这条线下面，四角就不再露出边框外，同时贴图完整不裁切。
function U.ActionBarIconInset(sz)
  local s = tonumber(sz) or 0
  if s <= 0 then return 0 end
  return s * 10 / 128
end

-- 跳跃/目标/上马和动作条“大小”控件以实际 90 像素为 0 点：
-- 下限 -32、上限 +64（实际 58 ~ 154）。
U.EXTRA_SIZE_BASE = 90
U.EXTRA_SIZE_MIN_OFFSET = -32
U.EXTRA_SIZE_MAX_OFFSET = 64
U.EXTRA_SIZE_LIMIT = U.EXTRA_SIZE_MAX_OFFSET
U.EXTRA_SIZE_MIN = U.EXTRA_SIZE_BASE + U.EXTRA_SIZE_MIN_OFFSET
U.EXTRA_SIZE_MAX = U.EXTRA_SIZE_BASE + U.EXTRA_SIZE_MAX_OFFSET

function U.ExtraSizeToOffset(sz)
  return (tonumber(sz) or U.EXTRA_SIZE_BASE) - U.EXTRA_SIZE_BASE
end

function U.ExtraOffsetToSize(offset)
  return U.EXTRA_SIZE_BASE + (tonumber(offset) or 0)
end

-- 只画阴影：控件外面 1px 半透明黑边（不画任何金线）
U.EDGE_SHADOW = { 0, 0, 0, 0.8 }

function U.Shadow(parent, inset)
  if not parent then return nil end
  local sh = U.EDGE_SHADOW
  local o = tonumber(inset) or 1
  local out = {}
  local function line(pt1, pt2, w, h, x1, y1, x2, y2)
    local t = parent:CreateTexture(nil, "BACKGROUND")
    t:SetTexture(sh[1], sh[2], sh[3], sh[4])
    t:SetPoint(pt1, parent, pt1, x1, y1)
    if pt2 then
      t:SetPoint(pt2, parent, pt2, x2, y2)
      t:SetHeight(h)
    else
      t:SetWidth(w)
    end
    out[#out + 1] = t
  end
  line("TOPLEFT", "TOPRIGHT", nil, o, -o, o, o, 0)
  line("BOTTOMLEFT", "BOTTOMRIGHT", nil, o, -o, -o, o, 0)
  line("TOPLEFT", nil, o, nil, -o, o, 0, -o)
  line("TOPRIGHT", nil, o, nil, o, o, 0, -o)
  return out
end


function U.Now()
  return (GetTime and GetTime()) or 0
end

function U.SetMove(on)
  U.move = on and true or false
  -- 只切换拖动层（整框覆盖 Button）显隐，不重新排版，避免切换移动模式时位置被重算
  if U.OnBarMoveChanged then pcall(U.OnBarMoveChanged) end
  if U.ChatBarMoveChanged then pcall(U.ChatBarMoveChanged) end
  if U.MarksMoveChanged then pcall(U.MarksMoveChanged) end
  if U.ResMoveChanged then pcall(U.ResMoveChanged) end
  -- 移动模式开着会接管控件脚本，必须让人看得见状态，所以这条保留
  U.Say(U.move and U.L("移动模式：直接拖动组件本体（再点一次退出）") or U.L("已退出移动模式"))
end

-- /uup diag：一条命令输出关键状态，排查时用
function U.Diag()
  local n = 0
  local k
  for k in pairs(U.DB.finCache or {}) do n = n + 1 end
  local ni = 0
  for k in pairs(U.DB.itemNames or {}) do ni = ni + 1 end
  U.Say(string.format(U.L("缓存 终结技=%d 物品名=%d"), n, ni))
  if U.LootInfo then
    local installed, gotBase, dx, dy, hasHandle = U.LootInfo()
    U.Say(string.format(U.L("拾取窗 挂载=%s 基准=%s 偏移=%.0f,%.0f 把手=%s"),
      tostring(installed), tostring(gotBase), dx or 0, dy or 0, tostring(hasHandle)))
  end
  local names = { "Jump", "JumpOrAscendStart" }
  local have = {}
  local i
  for i = 1, #names do
    if type(U.G(names[i])) == "function" then have[#have + 1] = names[i] end
  end
  U.Say(U.L("跳跃接口：") .. (#have > 0 and table.concat(have, ",") or U.L("无（退回原生按钮）"))
    .. U.L(" 目标模式=循环"))
end

function U.CfgDiag()
  local raw = U.GetGlobal("UplusCfg")
  local db = (type(U.store) == "table" and U.store) or U.GetGlobal("UplusDB")
  U.Say(U.L("配置字符串：") .. ((type(raw) == "string" and (U.L("长度 ") .. #raw)) or U.L("无")))
  U.Say("UplusDB：" .. tostring(type(db)) .. "  panelScale=" .. tostring(U.DB.panelScale))
  U.Say(U.L("跳跃大小=") .. tostring(U.ExtraSize and U.ExtraSize("jump")) .. U.L(" 目标大小=") .. tostring(U.ExtraSize and U.ExtraSize("target")))
  U.Say(U.L("跳跃开关=") .. tostring(U.DB.extra and U.DB.extra.jump) .. U.L(" 目标开关=") .. tostring(U.DB.extra and U.DB.extra.target))
  U.Say(U.L("本次是第 ") .. tostring(U.DB.sessions or "?") .. U.L(" 次载入（重载两次看这个数有没有涨）"))
  U.Say(U.L("存档行数=") .. tostring(U.DB.cfgLines or 0) .. U.L("  面板缩放=") .. tostring(U.DB.panelScale))
end

-- ===== 统一的定位工具（跳跃 / 目标 / 聊天栏 / 标记栏 / 资源条共用）=====
-- 坐标系：屏幕左下角为原点
-- 这个客户端的 UIParent 比可见画面小（AiBar 里踩过），只看 UIParent:GetWidth()
-- 会把「贴边」摆成「离边还有一大截」。所以取两者并集：
-- GetScreenWidth()/GetEffectiveScale() 换算成 UIParent 单位后取大值。
-- 框体「顶到屏幕边就停」：cx/cy 是屏幕单位的中心偏移
function U.ClampCenterOf(f, cx, cy)
  if not f then return cx, cy end
  local uw, uh = U.ScreenSize()
  if uw <= 0 or uh <= 0 then return cx, cy end
  local s = tonumber(f.GetScale and select(2, pcall(U.Method(f, "GetScale"), f))) or 1
  if s <= 0 then s = 1 end
  local w = (tonumber(f.GetWidth and select(2, pcall(U.Method(f, "GetWidth"), f))) or 0) * s
  local h = (tonumber(f.GetHeight and select(2, pcall(U.Method(f, "GetHeight"), f))) or 0) * s
  local mx = math.max(0, (uw - w) / 2)
  local my = math.max(0, (uh - h) / 2)
  if cx > mx then cx = mx elseif cx < -mx then cx = -mx end
  if cy > my then cy = my elseif cy < -my then cy = -my end
  return cx, cy
end

function U.ScreenSize()
  local w = tonumber(UIParent:GetWidth()) or 0
  local h = tonumber(UIParent:GetHeight()) or 0
  if type(GetScreenWidth) == "function" and type(GetScreenHeight) == "function" then
    local sc = 1
    if UIParent.GetEffectiveScale then
      local ok0, v0 = pcall(U.Method(UIParent, "GetEffectiveScale"), UIParent)
      if ok0 and tonumber(v0) and tonumber(v0) > 0 then sc = tonumber(v0) end
    end
    local okW, sw = pcall(GetScreenWidth)
    local okH, sh = pcall(GetScreenHeight)
    if okW and tonumber(sw) then
      local v = tonumber(sw) / sc
      if v > w then w = v end
    end
    if okH and tonumber(sh) then
      local v = tonumber(sh) / sc
      if v > h then h = v end
    end
  end
  return w, h
end

-- 屏幕尺寸还没准备好（刚登录）时不要摆位置
function U.ScreenReady()
  local w, h = U.ScreenSize()
  return w > 200 and h > 200
end
