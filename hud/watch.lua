-- /uup uuioff 总开关：开了就完全不碰 UnrealUI
if Uplus and Uplus.DB and Uplus.DB.uuiOff then return end
-- 查「登录后客户端自己弹出查询(社交)窗」到底是谁开的
-- 不抢功能，只给 UnrealUIMobile.social.Open 套一层，记录调用栈，/uup who 看
Uplus = Uplus or {}
local U = Uplus

local rec      -- 最近一次打开记录
local reported -- 本次登录是否已经播报过

local function Trace()
  if type(debug) ~= "table" or type(debug.traceback) ~= "function" then return U.L("(无 traceback)") end
  local ok, tb = pcall(debug.traceback, "", 2)
  if not ok or type(tb) ~= "string" then return U.L("(traceback 失败)") end
  tb = string.gsub(tb, "\n", " | ")
  if string.len(tb) > 600 then tb = string.sub(tb, 1, 600) .. "…" end
  return tb
end

local function Hook()
  local m = U.G("UnrealUIMobile")
  local so = type(m) == "table" and m.social
  if type(so) ~= "table" or type(so.Open) ~= "function" or so.__uupWatch then
    return so and so.__uupWatch
  end
  so.__uupWatch = true
  local orig = so.Open
  so.Open = function(self, tab)
    local t = type(GetTime) == "function" and (tonumber(GetTime()) or 0) or 0
    rec = { t = t, tab = tostring(tab), stack = Trace() }
    if not reported and t > 0 and t < 30 then
      reported = true
      U.Say(U.L("查询窗被自动打开：来源=") .. rec.stack)
    end
    return orig(self, tab)
  end
  return true
end

function U.WhoDiag()
  Hook()
  if not rec then
    U.Say(U.L("查询窗：本次登录还没被打开过"))
    return
  end
  U.Say(string.format(U.L("查询窗 上次打开 t=%.1f 页签=%s"), rec.t, rec.tab))
  U.Say(U.L("来源：") .. rec.stack)
end

-- uu 的模块是建窗时懒创建的，装钩子要反复试几次
-- 按时间重试（不是按帧）：uu 模块可能登录后很久才建窗
local tries, waited = 0, 0
U.Tick(function(dt)
  if rec then return end
  waited = waited + (dt or 0)
  if waited < 1 then return end          -- 每秒试一次
  waited = 0
  if tries >= 120 then return end        -- 最多两分钟
  tries = tries + 1
  Hook()
end)
