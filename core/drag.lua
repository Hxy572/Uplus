-- 通用的「中心偏移」拖动：把手 / 整框覆盖层共用
-- 按下记光标、每帧跟手（不依赖坏掉的 StartMoving），松手夹进屏幕并存档
-- 需要 U.Tick（core/bus.lua），所以这个文件排在 bus 之后
local U = Uplus

local state

function U.MakeCenterDrag(f, handle, getPos, setPos)
  if not f or not handle or handle.__uupDrag then return end
  handle.__uupDrag = true
  if handle.EnableMouse then pcall(handle.EnableMouse, handle, true) end
  handle:SetScript("OnMouseDown", function()
    local gx, gy = GetCursorPosition()
    local sc = UIParent:GetEffectiveScale() or 1
    if sc <= 0 then sc = 1 end
    local px, py = getPos()
    state = { f = f, sx = gx / sc, sy = gy / sc, cx = px or 0, cy = py or 0, set = setPos }
  end)
  handle:SetScript("OnMouseUp", function()
    if not (state and state.f == f) then return end
    local d = state
    state = nil
    local gx, gy = GetCursorPosition()
    local sc = UIParent:GetEffectiveScale() or 1
    if sc <= 0 then sc = 1 end
    local fx, fy = d.cx + (gx / sc - d.sx), d.cy + (gy / sc - d.sy)
    if U.ClampCenterOf then fx, fy = U.ClampCenterOf(d.f, fx, fy) end
    d.set(fx, fy, true)
  end)
end

U.Tick(function()
  local d = state
  if not d then return end
  local down = true
  if type(IsMouseButtonDown) == "function" then
    local ok, v = pcall(IsMouseButtonDown, "LeftButton")
    if ok then down = v end
  end
  if not down then
    state = nil
    -- 用最近一次算出来的位置，别用按下时的旧值（否则会把刚拖的框弹回起点）
    d.set(d.lx or d.cx, d.ly or d.cy, true)
    return
  end
  local gx, gy = GetCursorPosition()
  local sc = UIParent:GetEffectiveScale() or 1
  if sc <= 0 then sc = 1 end
  d.lx, d.ly = d.cx + (gx / sc - d.sx), d.cy + (gy / sc - d.sy)
  -- 顶到屏幕边就停（拖动中也夹，松手再夹一次）
  if U.ClampCenterOf then d.lx, d.ly = U.ClampCenterOf(d.f, d.lx, d.ly) end
  d.set(d.lx, d.ly, false)
end)
