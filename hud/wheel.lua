-- Uplus 移动轮盘：只调透明度
--
-- 位置和大小由 uu 客户端自己管，Uplus 不 SetPoint、不改宽高，只贴透明度。
-- /uup uuioff：不碰 UUI 轮盘
if Uplus and Uplus.DB and Uplus.DB.uuiOff then return end
Uplus = Uplus or {}
local U = Uplus

local function Stick()
  local m = U.G("UnrealUIMobile")
  local st = m and m.moveStick
  if st and st.native then return st end
end

-- 轮盘透明度：UU 自己画的底图/摇杆在 stick.art 这个框上
function U.WheelAlpha()
  local st = Stick()
  if not st then return end
  local a = tonumber(U.DB.wheel and U.DB.wheel.alpha) or 1
  if a < 0.2 then a = 0.2 elseif a > 1 then a = 1 end
  if st.art and st.art.SetAlpha then pcall(st.art.SetAlpha, st.art, a) end
  if st.native and st.native.SetAlpha then pcall(st.native.SetAlpha, st.native, a) end
end

U.TickEvery("wheel_alpha", 0.5, function()
  if U.DB.modWheel == false then return end
  pcall(U.WheelAlpha)
end)

U.On("PLAYER_ENTERING_WORLD", function() pcall(U.WheelAlpha) end)

-- 旧调用点（面板/诊断）还叫 WheelApply：现在就是应用一次透明度
function U.WheelApply()
  pcall(U.WheelAlpha)
end

-- ===== 拾取窗打开时不隐藏移动转盘 =====
-- 客户端在拾取窗弹出来的时候会把左摇杆（移动转盘）收起来。这里在拾取窗开着
-- 的这段时间里把 Hide 拦掉：窗口开着就继续显示，关窗后恢复原样。
local LOOT_FRAMES = { "LootFrame", "UnrealUIMobileLoot" }
local lootOpen = false

local function AnyLootShown()
  local i
  for i = 1, #LOOT_FRAMES do
    local f = U.G(LOOT_FRAMES[i])
    if f and type(f.IsShown) == "function" then
      local ok, v = pcall(U.Method(f, "IsShown"), f)
      if ok and v then return true end
    end
  end
  return false
end

local function EnsureStickShown()
  local st = Stick()
  if not st or not st.native then return end
  local n = st.native
  if lootOpen then
    if type(n.IsShown) == "function" then
      local ok, v = pcall(U.Method(n, "IsShown"), n)
      if ok and not v then pcall(n.Show, n) end
    end
    if st.art then pcall(U.WheelAlpha) end
  end
end

local function HookStick()
  local st = Stick()
  if not st or not st.native then return end
  local n = st.native
  if n.__uupLootGuard then return end
  n.__uupLootGuard = true
  local origHide = n.Hide
  if type(origHide) == "function" then
    n.Hide = function(self, ...)
      if lootOpen then return end
      return origHide(self, ...)
    end
  end
end

local function SetLootOpen(v)
  v = v and true or false
  if lootOpen == v then return end
  lootOpen = v
  pcall(HookStick)
  if v then pcall(EnsureStickShown) end
end

U.On("LOOT_OPENED", function() SetLootOpen(true) end)
U.On("LOOT_CLOSED", function() SetLootOpen(false) end)
U.On("PLAYER_ENTERING_WORLD", function() SetLootOpen(AnyLootShown()) end)

-- 拾取窗开着的时候低频补显：万一客户端换别的办法藏起来（改 alpha / 藏父框）
U.TickEvery("wheel_loot_idle", 0.5, function()
  if lootOpen then return end
  if AnyLootShown() then SetLootOpen(true) end
end)
U.TickEvery("wheel_loot_open", 0.1, function()
  if not lootOpen then return end
  if not AnyLootShown() then SetLootOpen(false); return end
  pcall(EnsureStickShown)
end)

function U.LootStickState() return lootOpen end
