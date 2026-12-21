-- 饰品节流：/use 13 / /use 14 在设定秒数内重复按不再生效
--
-- 两种用法：
--   1) 直接打 /use 13 —— 包一层 SlashCmdList["USE"]，命中节流就整个不执行
--   2) 宏里写 /uup use 13 —— 走 Uplus 自己的命令，行为一样
-- 秒数用 /uup usethrottle <秒> 调（0 = 关掉节流），存 DB.useThrottle，默认 2 秒。
-- 只对 13 / 14 两个饰品槽生效，别的 /use 一律放行。

Uplus = Uplus or {}
local U = Uplus

local SLOTS = { [13] = true, [14] = true }

local function Sec()
  local v = tonumber(U.DB and U.DB.useThrottle)
  if v == nil then v = 2 end
  if v < 0 then v = 0 end
  return v
end

local last = {}

local function Now()
  local f = rawget(_G, "GetTime")
  if type(f) == "function" then
    local ok, v = pcall(f)
    if ok and tonumber(v) then return tonumber(v) end
  end
  return 0
end

-- 还剩多少秒不能按（0 / nil = 可以按）
function U.UseWait(slot)
  slot = tonumber(slot)
  if not slot or not SLOTS[slot] then return 0 end
  local sec = Sec()
  if sec <= 0 then return 0 end
  local t = last[slot]
  if not t then return 0 end
  local left = sec - (Now() - t)
  if left < 0 then return 0 end
  return left
end

-- 真正去用；被节流返回 false
function U.TryUse(slot)
  slot = tonumber(slot)
  if not slot then return false end
  if U.UseWait(slot) > 0 then return false end
  local f = rawget(_G, "UseInventoryItem")
  if type(f) ~= "function" then return false end
  local ok = pcall(f, slot)
  if ok then last[slot] = Now() end
  return ok
end

function U.SetUseThrottle(sec)
  sec = tonumber(sec)
  if not sec or sec < 0 then return false end
  U.DB.useThrottle = sec
  if U.Save then pcall(U.Save) end
  return true
end

-- 包客户端的 /use：只有 13/14 且还在节流里才拦
local function Install()
  local list = rawget(_G, "SlashCmdList")
  local orig = list and list["USE"]
  if type(orig) ~= "function" then return false end
  if rawget(_G, "UplusUseOrig") then return true end
  rawset(_G, "UplusUseOrig", orig)
  local wrapper = function(msg)
    local slot = tonumber(string.match(tostring(msg or ""), "^(%d+)"))
    if slot and SLOTS[slot] and U.UseWait(slot) > 0 then
      return
    end
    local r = orig(msg)
    if slot and SLOTS[slot] then last[slot] = Now() end
    return r
  end
  rawset(list, "USE", wrapper)
  return true
end

function U.InstallUseThrottle() return Install() end

U.On("PLAYER_LOGIN", function() pcall(U.InstallUseThrottle) end)
pcall(U.InstallUseThrottle)
