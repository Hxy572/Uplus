-- Uplus 事件总线 + 统一 tick（每个模块不再自己挂 OnUpdate）
--
-- 照 unrealUI 0.16 的共享驱动裁剪：
--   * 一个驱动器分两张表：每帧(interval=0) 和 定时(interval>0)；
--     定时表只在最早到期那一帧才遍历，不会每帧扫一遍所有定时器。
--   * 帧时长不信 arg1：这个客户端的 OnUpdate 不传参，arg1 是上一个事件的
--     参数（可能是字符串，会让累加器直接报错），改用 GetTime 相邻差值。
--   * 定时器错开首次触发相位（黄金比例），同频率的刷新不会永远挤在同一帧。
--   * 到期按绝对时间推进、落后不补跑，避免卡一下之后补偿爆发。
Uplus = Uplus or {}
local U = Uplus

local handlers, ticks = {}, {}
local ev = CreateFrame("Frame")

function U.On(event, fn)
  if type(event) ~= "string" or type(fn) ~= "function" then return end
  local h = handlers[event]
  if not h then
    h = {}
    handlers[event] = h
    pcall(ev.RegisterEvent, ev, event)
  end
  h[#h + 1] = fn
end

local function fire(event)
  local h = handlers[event]
  if not h then return end
  local i
  for i = 1, #h do pcall(h[i]) end
end

U.Emit = fire

ev:SetScript("OnEvent", function()
  fire(event)
end)

-- 登录后延迟到下一帧再干重活（建窗、扫描），别挤在进图那一帧
local deferred = {}
function U.Defer(key, fn)
  if type(fn) == "function" then deferred[key] = fn end
end

local function runDeferred()
  if not next(deferred) then return end
  local list = deferred
  deferred = {}
  local k
  for k, fn in pairs(list) do pcall(fn) end
end

-- 每帧都跑（真的需要逐帧的东西才放这里，比如长按计时）
function U.Tick(fn)
  if type(fn) == "function" then ticks[#ticks + 1] = fn end
end

-- ===== 定时器 =====
-- interval 秒；同一个 id 再注册一次等于替换。id 传 nil 就是匿名、不能停。
local timed, timedById = {}, {}
local schedClock = 0
local nextDue = nil
local regCount = 0

function U.TickStop(id)
  if id == nil then return end
  local e = timedById[id]
  if not e then return end
  timedById[id] = nil
  local i
  for i = #timed, 1, -1 do
    if timed[i] == e then
      table.remove(timed, i)
      break
    end
  end
end

function U.TickEvery(id, interval, fn)
  if type(fn) ~= "function" then return end
  interval = tonumber(interval) or 0
  if interval <= 0 then return U.Tick(fn) end
  if id ~= nil then U.TickStop(id) end
  regCount = regCount + 1
  -- 黄金比例错开相位：同频率的几个刷新不会每帧挤在一起
  local phase = interval * ((regCount * 0.6180339887) % 1)
  local e = {
    id = id,
    fn = fn,
    interval = interval,
    due = schedClock + (interval - phase),
  }
  if id ~= nil then timedById[id] = e end
  timed[#timed + 1] = e
  if nextDue == nil or e.due < nextDue then nextDue = e.due end
  return e
end

-- ===== 帧时长 =====
local _GetTime = GetTime
local getTimeOK = type(_GetTime) == "function"
local lastAt = nil
if getTimeOK then
  local ok, v = pcall(_GetTime)
  if ok and type(v) == "number" then lastAt = v end
end

local function Elapsed()
  if getTimeOK then
    local ok, now = pcall(_GetTime)
    if ok and type(now) == "number" then
      local dt = 0
      if lastAt then dt = now - lastAt end
      lastAt = now
      if dt < 0 then dt = 0 end
      if dt > 1 then dt = 1 end  -- 卡顿/重载后不要一次灌进所有累加器
      return dt
    end
  end
  return 0
end

local tick = CreateFrame("Frame")
local deadList = {}      -- 只在有 tick 报错时用，不每帧新建表（少制造垃圾）
tick:SetScript("OnUpdate", function()
  local dt = Elapsed()
  schedClock = schedClock + dt

  -- 每帧列表
  local n = #ticks
  local i
  local bad = false
  for i = 1, n do
    -- 单个 tick 出错不能把后面所有 tick（拾取/资源条/聊天栏）一起带停；
    -- 出错的 tick 直接剔除，免得每帧重复抛错
    if not pcall(ticks[i], dt) then
      deadList[i] = true
      bad = true
    end
  end
  if bad then
    local keep = {}
    for i = 1, n do
      if not deadList[i] then keep[#keep + 1] = ticks[i] end
      deadList[i] = nil
    end
    ticks = keep
  end

  -- 定时列表：只有最早的那一个到期了才遍历
  if nextDue ~= nil and schedClock >= nextDue then
    local list = timed
    local k = 1
    local e = list[1]
    while e do
      if not e.dead and schedClock >= e.due then
        if not pcall(e.fn) then e.dead = true end
        -- 按绝对时间推进，落后太多就丢积压（这些刷新都是重算状态，不需要补跑）
        local due = e.due + e.interval
        if due <= schedClock then due = schedClock + e.interval end
        e.due = due
      end
      -- 回调里可能把自己或别人注销掉，槽位会左移，按身份核对再前进
      if list[k] == e then k = k + 1 end
      e = list[k]
    end
    -- 清掉出错的，顺便重算下一个到期时间
    local nd, keep = nil, {}
    for i = 1, #list do
      local x = list[i]
      if x.dead then
        if x.id ~= nil and timedById[x.id] == x then timedById[x.id] = nil end
      else
        keep[#keep + 1] = x
        if nd == nil or x.due < nd then nd = x.due end
      end
    end
    timed = keep
    nextDue = nd
  end

  if next(deferred) then runDeferred() end
end)
