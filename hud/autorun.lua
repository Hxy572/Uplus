-- 自动奔跑时，客户端会把左摇杆（LeftThumbstick）放大成盖住右半屏的透明
-- 拖拽层来做转向（UnrealUI 的 cam.Grow）。这一层比我们的动作条/按钮层级高，
-- 结果自动奔跑期间我们的按钮全点不动。
-- 这里在自动奔跑期间把我们自己的顶层帧抬到它上面，结束后原样还原。
Uplus = Uplus or {}
local U = Uplus

local NAMES = {
  "UplusBar1", "UplusBar2", "UplusBar3", "UplusBar4",
  "UplusExtrajump", "UplusExtratarget",
  "UplusDismountBtn", "UplusBagBtn", "UplusRes", "UplusClockBtn",
}

local RANK = {
  BACKGROUND = 1, LOW = 2, MEDIUM = 3, HIGH = 4,
  DIALOG = 5, FULLSCREEN = 6, FULLSCREEN_DIALOG = 7, TOOLTIP = 8,
}

local saved, active = {}, false

local function AutoRunning()
  if type(IsAutoRunning) ~= "function" then return false end
  local ok, on = pcall(IsAutoRunning)
  return ok and on ~= nil and on ~= false and on ~= 0
end

local function Stick()
  return rawget(_G, "LeftThumbstick")
end

-- 只抬到“刚好比摇杆高一点”：不越过 UUI 自己的窗口层。
-- 三层：客户端原生（摇杆/原生HUD） < UUI 插件框 < 我们抬过的按钮（仅自动奔跑期间）
local function StickInfo()
  local st = Stick()
  local strata, level = "MEDIUM", 1
  if st then
    local ok1, s = pcall(U.Method(st, "GetFrameStrata"), st)
    local ok2, l = pcall(U.Method(st, "GetFrameLevel"), st)
    if ok1 and type(s) == "string" then strata = s end
    if ok2 and tonumber(l) then level = tonumber(l) end
  end
  return strata, level
end

local function RaiseOne(f, stStrata, stLevel)
  if not f then return end
  if not saved[f] then
    local ok1, s = pcall(U.Method(f, "GetFrameStrata"), f)
    local ok2, l = pcall(U.Method(f, "GetFrameLevel"), f)
    saved[f] = { strata = ok1 and s or nil, level = ok2 and l or nil }
  end
  local okS, myStrata = pcall(U.Method(f, "GetFrameStrata"), f)
  local okL, myLevel = pcall(U.Method(f, "GetFrameLevel"), f)
  local rMine = (okS and RANK[myStrata]) or 2
  local rStick = RANK[stStrata] or 3
  local strata = myStrata
  if rStick > rMine then strata = stStrata end
  local level = (okL and tonumber(myLevel)) or 1
  if RANK[strata] == rStick then
    local want = (tonumber(stLevel) or 1) + 20
    if level < want then level = want end
  end
  -- 只在真的需要时才写：UUI 会把层级改回去时这里自然会重写一次，
  -- 没变就跳过，省掉每 0.3 秒一轮无意义的 SetFrameStrata/SetFrameLevel
  if strata and f.SetFrameStrata and strata ~= myStrata then
    pcall(f.SetFrameStrata, f, strata)
  end
  if f.SetFrameLevel and (not okL or tonumber(myLevel) ~= level) then
    pcall(f.SetFrameLevel, f, level)
  end
end

local function Restore()
  local f, v
  for f, v in pairs(saved) do
    if v.strata and f.SetFrameStrata then pcall(f.SetFrameStrata, f, v.strata) end
    if v.level and f.SetFrameLevel then pcall(f.SetFrameLevel, f, v.level) end
  end
  saved = {}
end

function U.AutoRunRaise(on)
  if on == active then return end
  active = on
  if not on then
    Restore()
    return
  end
  local strata, level = StickInfo()
  local i
  for i = 1, #NAMES do
    local f = rawget(_G, NAMES[i])
    if f then RaiseOne(f, strata, level + i) end
  end
end

U.TickEvery("autorun_raise", 0.3, function()
  local on = AutoRunning()
  if on and not active then
    U.AutoRunRaise(true)
  elseif on and active then
    -- 帧可能被重建，自动奔跑期间保持抬着
    local strata, level = StickInfo()
    local i
    for i = 1, #NAMES do
      local f = rawget(_G, NAMES[i])
      if f then RaiseOne(f, strata, level + i) end
    end
  elseif (not on) and active then
    U.AutoRunRaise(false)
  end
end)

-- UUI 有个“这一趟自动奔跑里转向失败过就整趟关掉转向”的锁存
-- （cam.StickMissed → cam.steerFailed）。我们的按钮抬上去以后，偶尔一次拖拽
-- 会被按钮吃掉，它就把整趟转向关了，表现就是“某个时段只能转视野”。
-- 这里把那个失败判定关掉：被按钮吃掉就只是按钮，不影响后面的转向。
local function PatchSteerLatch()
  if U.DB and U.DB.uuiOff then return end   -- /uup uuioff：完全不碰 UUI
  local m = rawget(_G, "UnrealUIMobile")
  local cam = m and m.cameraTouch
  if not cam or type(cam.StickMissed) ~= "function" then return end
  if cam.__uupNoMiss then return end
  cam.__uupNoMiss = true
  cam.StickMissed = function() return false end
end

U.TickEvery("autorun_steerpatch", 0.5, PatchSteerLatch)

