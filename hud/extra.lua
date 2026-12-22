-- Uplus 跳跃 / 目标按钮：用 UU 自己的图标（hud-jump / hud-target）
Uplus = Uplus or {}
local U = Uplus

-- 用自己转好的图标：把原图里那圈深色圆盘抠成透明了，不然按钮里是个黑圆
local TEX = "Interface\\AddOns\\Uplus\\tex\\"
local ACTIONBAR_TEX = "Interface\\AddOns\\unrealUI\\media\\Textures\\modern-wow\\actionbar\\button-border"
local ICON = { jump = TEX .. "jump", target = TEX .. "target" }
local SIZE = 44
-- 跳跃/目标按钮实际像素大小 58~154（面板以 90 为 0、下限 -32、上限 +64）。老存档里只有 jumpScale/targetScale 缩放系数，
-- 读的时候按 44 的基准换算一次，之后统一存 *Size。
local MIN_SIZE = (U.EXTRA_SIZE_MIN or 58)
local MAX_SIZE = (U.EXTRA_SIZE_MAX or 154)
function U.ExtraSize(key)
  local conf = U.DB and U.DB.extra or {}
  local px = tonumber(conf[(key or "jump") .. "Size"])
  if px then
    if px < MIN_SIZE then px = MIN_SIZE elseif px > MAX_SIZE then px = MAX_SIZE end
    return px
  end
  local sc = tonumber(conf[(key or "jump") .. "Scale"])
  local v = SIZE * (sc or 1)
  if v < MIN_SIZE then v = MIN_SIZE elseif v > MAX_SIZE then v = MAX_SIZE end
  return v
end

local keys = { "jump", "target" }
local frames, dragging = {}, nil

-- UU 原生按钮：我们用的时候把它们藏掉，免得两个一样的图标
local NATIVE = { jump = "JumpButton", target = "NearestTargetButton" }

-- 原生按钮的「常显 / 常隐」钩子：客户端会自己 Show / SetAlpha，所以不能只藏一次，
-- 也不能靠每帧去抢（会闪）。这里把 Hide/Show/SetAlpha/EnableMouse 套一层，
-- 由 __uupMode 决定放行：hide = 永久藏（自绘模式），show = 永久显示（原生模式）。
local function NativeGuard(name)
  local b = U.G(name)
  if not b then return nil end
  if not b.__uupHide then
    b.__uupHide = b.Hide
    b.__uupShow = b.Show
    b.__uupAlpha = b.SetAlpha
    b.__uupMouse = b.EnableMouse
  end
  if not b.__uupGuarded then
    b.__uupGuarded = true
    b.Hide = function(self)
      -- hide / show 两种锁定模式下客户端都别想改变显隐
      if self.__uupMode == "hide" or self.__uupMode == "show" then return end
      if self.__uupHide then return self.__uupHide(self) end
    end
    b.Show = function(self)
      if self.__uupMode == "hide" then return end
      if self.__uupShow then return self.__uupShow(self) end
    end
    b.SetAlpha = function(self, a)
      if self.__uupMode == "hide" then a = 0
      elseif self.__uupMode == "show" then a = 1 end
      if self.__uupAlpha then return self.__uupAlpha(self, a) end
    end
    b.EnableMouse = function(self, on)
      if self.__uupMode == "hide" then on = false
      elseif self.__uupMode == "show" then on = true end
      if self.__uupMouse then return self.__uupMouse(self, on) end
    end
  end
  return b
end

-- 自绘模式：原生永久隐藏（客户端再 Show 也挡回去）
local function KillNative(name, on)
  local b = NativeGuard(name)
  if not b then return end
  if on then
    b.__uupMode = "hide"
    if b.__uupAlpha then pcall(b.__uupAlpha, b, 0) end
    if b.__uupMouse then pcall(b.__uupMouse, b, false) end
    if b.__uupHide then pcall(b.__uupHide, b) end
  else
    if b.__uupMode == "hide" then b.__uupMode = nil end
    if b.__uupAlpha then pcall(b.__uupAlpha, b, 1) end
    if b.__uupMouse then pcall(b.__uupMouse, b, true) end
    if b.__uupShow then pcall(b.__uupShow, b) end
  end
end

-- 原生模式：永久显示，把客户端对它的 Hide / SetAlpha 挡住
local function ForceNative(name, on)
  local b = NativeGuard(name)
  if not b then return end
  if on then
    b.__uupMode = "show"
    b.__uupAlways = true
    if b.__uupAlpha then pcall(b.__uupAlpha, b, 1) end
    if b.__uupMouse then pcall(b.__uupMouse, b, true) end
    if b.__uupShow then pcall(b.__uupShow, b) end
  else
    if b.__uupMode == "show" then b.__uupMode = nil end
    b.__uupAlways = false
  end
end

local function DoJump()
  local descending = rawget(_G, "IsSwimDescending")
  if type(descending) == "function" then
    local ok, down = pcall(descending)
    if ok and down then
      local stop = rawget(_G, "DescendStop")
      if type(stop) == "function" then pcall(stop) end
    end
  end
  if type(Jump) == "function" and pcall(Jump) then return end
  if type(JumpOrAscendStart) == "function" and pcall(JumpOrAscendStart) then return end
  local b = U.G("JumpButton")
  if b then
    -- 文档：Click() 就是跑它的 OnClick，二选一，别派发两次
    if type(b.Click) == "function" then
      pcall(b.Click, b)
    else
      local h = b.GetScript and b.GetScript("OnClick")
      if h then pcall(h, b) end
    end
  end
end

-- 目标：视野内能打的姓名板都参与循环；
-- 近战优先，正面选区放宽到接近整屏，再按屏幕中心距离排。
local TARGET_FRONT_X = 0.95
local function UnitTargetKind(u)
  if type(UnitIsPlayer) == "function" then
    local ok, isPlayer = pcall(UnitIsPlayer, u)
    if ok and isPlayer then return "player" end
  end
  if type(UnitIsPet) == "function" then
    local ok, isPet = pcall(UnitIsPet, u)
    if ok and isPet then return "pet" end
  end
  if type(UnitPlayerControlled) == "function" then
    local ok, controlled = pcall(UnitPlayerControlled, u)
    if ok and controlled then return "pet" end
  end
  if type(UnitCreatureType) == "function" then
    local ok, ct = pcall(UnitCreatureType, u)
    if ok and type(ct) == "string" then
      local low = string.lower(ct)
      if string.find(low, "totem", 1, true) or string.find(low, "pet", 1, true)
        or string.find(ct, U.L("图腾"), 1, true) or string.find(ct, U.L("宠物"), 1, true) then
        return "pet"
      end
    end
  end
  return "mob"
end

local function IsNeutralUnit(u)
  if type(UnitReaction) ~= "function" then return false end
  local ok, reaction = pcall(UnitReaction, u, "player")
  return ok and tonumber(reaction) == 4
end

local function UnitHealthPct(u)
  if type(UnitHealth) ~= "function" or type(UnitHealthMax) ~= "function" then return nil end
  local ok1, hp = pcall(UnitHealth, u)
  local ok2, max = pcall(UnitHealthMax, u)
  hp, max = ok1 and tonumber(hp), ok2 and tonumber(max)
  if not hp or not max or max <= 0 then return nil end
  return math.floor(hp / max * 100 + 0.5)
end

local function UnitRank(u)
  if type(UnitClassification) ~= "function" then return nil end
  local ok, cls = pcall(UnitClassification, u)
  if not ok then return nil end
  if cls == "worldboss" then return "boss" end
  if cls == "elite" or cls == "rareelite" then return "elite" end
  if cls == "rare" then return "rare" end
  return nil
end

-- 姓名板版 UUI 没有单位 token；Border/Elite 图标与 ?? 等级用于推断稀有度。
local function OverlayRank(o)
  local parts = o and o.parts
  local icon = parts and parts.levelicon
  if icon and icon.GetTexture then
    local ok, tex = pcall(icon.GetTexture, icon)
    if ok and type(tex) == "string" then
      local low = string.lower(tex)
      if string.find(low, "boss", 1, true) then return "boss" end
      if string.find(low, "rare", 1, true) and string.find(low, "elite", 1, true) then return "elite" end
      if string.find(low, "elite", 1, true) then return "elite" end
      if string.find(low, "rare", 1, true) then return "rare" end
    end
  end
  local lvl = o and o.cache and o.cache.level
  if type(lvl) == "string" then
    if string.sub(lvl, 1, 2) == "??" then return "boss" end
    if string.sub(lvl, -1) == "+" then return "elite" end
  end
  return nil
end

-- 这个客户端的姓名板由 UUI 接管，原生 NamePlateN 不保证存在/有 unit；
-- 同时 nameplateN 单位 token 也不一定可用，所以 UUI 姓名板优先，用名字兜底。
local function NameplateTokenMap()
  local map = {}
  if type(UnitName) ~= "function" then return map end
  local i
  for i = 1, 40 do
    local token = "nameplate" .. i
    local exists = true
    if type(UnitExists) == "function" then
      local ok, v = pcall(UnitExists, token)
      exists = ok and v and true or false
    end
    if exists then
      local ok, name = pcall(UnitName, token)
      if ok and type(name) == "string" and name ~= "" and not map[name] then
        map[name] = token
      end
    end
  end
  return map
end

local function UUIEnemyList()
  local uuim = rawget(_G, "UnrealUIMobile")
  local np = uuim and uuim.nameplates
  if not np or type(np.order) ~= "table" or #np.order == 0 then return nil end
  local uui = rawget(_G, "UnrealUI")
  local tokens = NameplateTokenMap()
  local pw, ph = UIParent:GetWidth(), UIParent:GetHeight()
  if not pw or not ph then return nil end
  local list = {}
  local i
  for i = 1, #np.order do
    local o = np.order[i]
    local c = o and o.cache
    if c and c.visible ~= false and not o.preview then
      local shown = true
      if o.IsShown then
        local ok, v = pcall(o.IsShown, o)
        if ok then shown = v and true or false end
      end
      local kind = c.kind
      if shown and (kind == "ENEMY" or kind == "NEUTRAL") then
        local name = c.plateName
        if (not name or name == "") and o.name and o.name.GetText then
          local ok, text = pcall(o.name.GetText, o.name)
          if ok then name = text end
        end
        if type(name) == "string" and name ~= "" then
          local unit = tokens[name]
          local can, dead = true, false
          if unit then
            if type(UnitCanAttack) == "function" then
              local ok, v = pcall(UnitCanAttack, "player", unit)
              can = ok and v and true or false
            end
            if type(UnitIsDead) == "function" then
              local ok, v = pcall(UnitIsDead, unit)
              dead = ok and v and true or false
            end
          end
          if can and not dead then
            local cat, class, hp, near, rank
            if unit then
              cat = UnitTargetKind(unit)
              if cat == "mob" and IsNeutralUnit(unit) then cat = "neutral" end
              rank = UnitRank(unit)
              if type(UnitClass) == "function" then
                local ok, _, tok = pcall(UnitClass, unit)
                if ok and type(tok) == "string" and tok ~= "" then class = tok end
              end
              hp = UnitHealthPct(unit)
              if type(CheckInteractDistance) == "function" then
                local ok, r = pcall(CheckInteractDistance, unit, 1)
                near = ok and r and true or false
              end
            else
              rank = OverlayRank(o)
              local icon
              if np.TotemIcon then
                local ok, v = pcall(np.TotemIcon, name)
                if ok then icon = v end
              end
              local cls
              if np.ClassOf then
                local ok, v = pcall(np.ClassOf, name)
                if ok then cls = v end
              end
              local isP = false
              if np.IsPlayer then
                local ok, v = pcall(np.IsPlayer, name)
                isP = ok and v and true or false
              end
              local known = false
              if uui and type(uui.PlayerKnown) == "function" then
                local ok, v = pcall(uui.PlayerKnown, name)
                known = ok and v and true or false
              end
              if icon then
                cat = "pet"
              elseif cls or known then
                cat, class = "player", cls
              elseif isP then
                cat = "pet"
              else
                cat = "mob"
              end
              if o.isTarget then
                if type(UnitIsPlayer) == "function" then
                  local ok, v = pcall(UnitIsPlayer, "target")
                  if ok and v then cat = "player" end
                end
                if cat ~= "player" and type(UnitPlayerControlled) == "function" then
                  local ok, v = pcall(UnitPlayerControlled, "target")
                  if ok and v then cat = "pet" end
                end
                if cat == "player" and type(UnitClass) == "function" then
                  local ok, _, tok = pcall(UnitClass, "target")
                  if ok and type(tok) == "string" and tok ~= "" then class = tok end
                end
                local tr = UnitRank("target")
                if tr then rank = tr end
              end
              local bar = o.parts and o.parts.healthbar
              if bar then
                local ok1, value = pcall(bar.GetValue, bar)
                local ok2, low, high = pcall(bar.GetMinMaxValues, bar)
                value, low, high = ok1 and tonumber(value), ok2 and tonumber(low), ok2 and tonumber(high)
                if value and low and high and high > low then
                  hp = math.floor((value - low) / (high - low) * 100 + 0.5)
                end
              end
              if cat == "mob" and kind == "NEUTRAL" then cat = "neutral" end
              if o.isTarget and type(CheckInteractDistance) == "function" then
                local ok, r = pcall(CheckInteractDistance, "target", 1)
                near = ok and r and true or false
              end
            end
            local cx, cy
            local plate = o.plate
            if plate and plate.GetCenter then
              local ok, x, y = pcall(plate.GetCenter, plate)
              if ok then cx, cy = x, y end
            end
            if (not cx or not cy) and o.GetCenter then
              local ok, x, y = pcall(o.GetCenter, o)
              if ok then cx, cy = x, y end
            end
            if cx and cy then
              local dx, dy = cx - pw / 2, cy - ph / 2
              list[#list + 1] = {
                unit = unit,
                name = name,
                kind = cat,
                class = class,
                rank = rank,
                hp = hp,
                d = dx * dx + dy * dy,
                near = near and true or false,
                front = math.abs(dx) <= (pw / 2) * TARGET_FRONT_X,
                isTarget = o.isTarget and true or false,
              }
            end
          end
        end
      end
    end
  end
  return list
end

local function TargetListUnits()
  local list = {}
  local i
  for i = 1, 40 do
    local p = U.G("NamePlate" .. i)
    if p and p.unit and p.IsShown and p:IsShown() then
      local u = p.unit
      local can = (type(UnitCanAttack) == "function") and UnitCanAttack("player", u)
      local dead = (type(UnitIsDead) == "function") and UnitIsDead(u)
      if can and not dead then
        -- CheckInteractDistance 在本客户端约等于近战距离；只用来优先，不再把别的目标挡掉。
        local near = false
        if type(CheckInteractDistance) == "function" then
          local okr, r = pcall(CheckInteractDistance, u, 1)
          if okr and r then near = true end
        end
        local kind = UnitTargetKind(u)
        if kind == "mob" and IsNeutralUnit(u) then kind = "neutral" end
        local cx, cy = p:GetCenter()
        local pw, ph = UIParent:GetWidth(), UIParent:GetHeight()
        if cx and cy and pw and ph then
          local dx, dy = cx - pw / 2, cy - ph / 2
          list[#list + 1] = {
            unit = u,
            d = dx * dx + dy * dy,
            near = near,
            front = math.abs(dx) <= (pw / 2) * TARGET_FRONT_X,
            kind = kind,
            rank = UnitRank(u),
            hp = UnitHealthPct(u),
          }
        end
      end
    end
  end
  table.sort(list, function(a, b)
    if a.near ~= b.near then return a.near end
    if a.front ~= b.front then return a.front end
    return a.d < b.d
  end)
  return list
end

local function TargetList()
  local list = UUIEnemyList()
  if not list then list = TargetListUnits() end
  table.sort(list, function(a, b)
    if a.near ~= b.near then return a.near end
    if a.front ~= b.front then return a.front end
    return a.d < b.d
  end)
  return list
end

function U.TargetList()
  return TargetList()
end

local function TargetEntryIsCurrent(e)
  if not e then return false end
  if e.isTarget == true then return true end
  if e.unit and type(UnitIsUnit) == "function" then
    local ok, same = pcall(UnitIsUnit, e.unit, "target")
    if ok then return same and true or false end
  end
  if e.name and type(UnitName) == "function" then
    local ok, name = pcall(UnitName, "target")
    if ok and name == e.name then return true end
  end
  return false
end

function U.TargetEntryIsCurrent(e)
  return TargetEntryIsCurrent(e)
end

function U.SelectTargetEntry(e)
  if not e then return false end
  if e.unit and type(TargetUnit) == "function" then
    pcall(TargetUnit, e.unit)
    return true
  end
  if e.name and type(TargetByName) == "function" then
    pcall(TargetByName, e.name, true)
    return true
  end
  return false
end

local function TargetKey()
  if type(UnitExists) == "function" then
    local ok, exists = pcall(UnitExists, "target")
    if not (ok and exists) then return nil end
  end
  if type(UnitGUID) == "function" then
    local ok, guid = pcall(UnitGUID, "target")
    if ok and type(guid) == "string" and guid ~= "" then return "g:" .. guid end
  end
  if type(UnitName) == "function" then
    local ok, name = pcall(UnitName, "target")
    if ok and type(name) == "string" and name ~= "" then return "n:" .. name end
  end
  return nil
end

local function DoTarget()
  -- 单人/怪物在玩家背后时，姓名板列表里可能只有它；客户端自己的
  -- TargetNearestEnemy 只在镜头前方选目标并循环，能选到远处、没有姓名板的敌人。
  -- 已有目标时优先用它切换正面目标；没有目标时仍按姓名板就近选第一个。
  local before = TargetKey()
  if before ~= nil and type(TargetNearestEnemy) == "function" then
    local i
    for i = 1, 6 do
      if not pcall(TargetNearestEnemy) then break end
      local after = TargetKey()
      if after and after ~= before then return end
      -- 循环回自己就保持不动，别掉回姓名板列表（那会选到身后的怪）
      return
    end
    return
  end
  local list = TargetList()
  if #list > 0 then
    local cur
    local i
    for i = 1, #list do
      if TargetEntryIsCurrent(list[i]) then cur = i end
    end
    local pick
    if cur then pick = list[cur % #list + 1] else pick = list[1] end
    if pick and U.SelectTargetEntry(pick) then return end
  end
  if type(TargetNearestEnemy) == "function" then pcall(TargetNearestEnemy) end
end

-- 位置一律存「屏幕中心偏移」{cx, cy}，拖动不读 GetCenter/GetLeft/GetBottom
-- （手机客户端上这几个接口不可靠，来回换算会让按钮每次重载都偏一点）
local function ClampC(cx, cy, w, h)
  local uw, uh = U.ScreenSize()
  if uw <= 0 or uh <= 0 then return cx, cy end
  local mx = math.max(0, (uw - (w or 0)) / 2)
  local my = math.max(0, (uh - (h or 0)) / 2)
  if cx > mx then cx = mx elseif cx < -mx then cx = -mx end
  if cy > my then cy = my elseif cy < -my then cy = -my end
  return cx, cy
end

-- 这个客户端的 GetWidth/GetHeight 有可能已经把缩放算进去了（不同版本行为不一样），
-- 用一个临时框探测一次：SetScale 之后 GetHeight 变大 = 已经缩放过了，就不要再乘 GetScale
local preScaled
local function PreScaled()
  if preScaled ~= nil then return preScaled end
  local ok, v = pcall(function()
    local f = CreateFrame("Frame", nil, UIParent)
    f:SetWidth(100)
    f:SetHeight(100)
    pcall(f.SetScale, f, 1)
    local h1 = tonumber(f:GetHeight()) or 0
    pcall(f.SetScale, f, 2)
    local h2 = tonumber(f:GetHeight()) or 0
    pcall(f.Hide, f)
    return (h1 > 0 and h2 > h1 * 1.5)
  end)
  preScaled = (ok and v) and true or false
  return preScaled
end

local function FSize(f)
  local s = 1
  if not PreScaled() then s = tonumber(f:GetScale()) or 1 end
  return (tonumber(f:GetWidth()) or SIZE) * s,
         (tonumber(f:GetHeight()) or SIZE) * s
end

local function DefPos(key, defY)
  return { cx = 0, cy = (key == "jump") and -30 or (defY or 30) }
end

local function SavePos(key, cx, cy)
  local f = frames[key]
  if not f then return end
  if not tonumber(cx) or not tonumber(cy) then
    local a = U.DB.extra[key .. "Pos"]
    if type(a) ~= "table" or not tonumber(a.cx) or not tonumber(a.cy) then return end
    cx, cy = a.cx, a.cy
  end
  cx, cy = ClampC(cx, cy, FSize(f))
  U.DB.extra[key .. "Pos"] = { cx = cx, cy = cy }
  U.Save()
end

local function Anchor(f, key, defY)
  if not U.ScreenReady() then return end
  local uw, uh = U.ScreenSize()
  local p = U.DB.extra[key .. "Pos"]

  -- 旧格式 {bx, by}（左下角绝对坐标）：只换算一次，之后都存中心偏移
  if type(p) == "table" and not tonumber(p.cx) and tonumber(p.bx) then
    local w, h = FSize(f)
    p = { cx = p.bx + w / 2 - uw / 2, cy = p.by + h / 2 - uh / 2 }
    U.DB.extra[key .. "Pos"] = p
    U.Save()
  end

  if type(p) ~= "table" or not tonumber(p.cx) or not tonumber(p.cy) then
    -- 默认：屏幕中心（跳跃在下、目标在上）
    p = DefPos(key, defY)
    U.DB.extra[key .. "Pos"] = p
    U.Save()
  end

  -- 这里也不夹：聊天框打开时可见尺寸会临时变化，夹了按钮就会跳到中间
  local cx, cy = p.cx, p.cy

  f:ClearAllPoints()
  f:SetPoint("CENTER", UIParent, "CENTER", p.cx, p.cy)
end

-- 吸附：贴屏幕四边 + 和另一个按钮互相吸附（左边/右边/中线、上边/下边/中线）
local SNAP = 32         -- 固定吸附判定范围（不再开放设置），手机拖动时更容易吸住
local GAP_DEFAULT = 8   -- 贴边后两者之间留多宽（面板可调）

-- 吸附后留的缝（面板可调）
local function Gap()
  local v = tonumber(U.DB and U.DB.extra and U.DB.extra.snapGap) or GAP_DEFAULT
  if v < 0 then v = 0 elseif v > 40 then v = 40 end
  return v
end

local function nearest(v, targets)
  local snap = SNAP
  local best, bd
  local i
  for i = 1, #targets do
    local t = targets[i]
    local d = math.abs(v - t)
    if d <= snap and (not bd or d < bd) then best, bd = t, d end
  end
  if best then return best end
  return v
end

-- 两个按钮显示用的位置（存档里没有就给默认值，别因为缺一条就不吸）
local function PosOf(key)
  local p = U.DB.extra[key .. "Pos"]
  if type(p) == "table" and tonumber(p.cx) and tonumber(p.cy) then
    return tonumber(p.cx), tonumber(p.cy)
  end
  return 0, (key == "jump") and -30 or 30
end

-- 三个按钮的当前位置/尺寸（上马在 hud/dismount.lua 里，用它的存档）
local EXTRA_ALL = { "jump", "target", "mount" }
local function ExtraPosOf(key)
  if key == "mount" then
    local p = U.DB and U.DB.dmPos
    if type(p) == "table" and tonumber(p.cx) and tonumber(p.cy) then
      return tonumber(p.cx), tonumber(p.cy)
    end
    return 0, 0
  end
  return PosOf(key)
end
local function ExtraSizeOf(key)
  if key == "mount" then
    local s = tonumber(U.DB and U.DB.dmSize) or 40
    return s, s
  end
  local f = frames[key]
  if f then return FSize(f) end
  return SIZE, SIZE
end

-- 统一间距：跳跃 / 目标 / 上马 三个之间互相吸附，四边都留 Gap()
-- 返回吸附后的中心偏移
function U.SnapExtras(key, nx, ny, w, h)
  if U.DB.extra.snap == false then return nx, ny end
  local gap = Gap()
  local xs, ys = {}, {}
  local i
  for i = 1, #EXTRA_ALL do
    local okey = EXTRA_ALL[i]
    if okey ~= key then
      local ox, oy = ExtraPosOf(okey)
      local ow, oh = ExtraSizeOf(okey)
      local ew = (U.ExtraBorderInset and U.ExtraBorderInset(w)) or 0
      local eow = (U.ExtraBorderInset and U.ExtraBorderInset(ow)) or 0
      local eh = (U.ExtraBorderInset and U.ExtraBorderInset(h)) or 0
      local eoh = (U.ExtraBorderInset and U.ExtraBorderInset(oh)) or 0
      local vgap = gap - ew - eow
      local side = (w + ow) / 2 + vgap
      local vs = (h + oh) / 2 + vgap
      xs[#xs + 1] = ox                            -- 中线对齐
      xs[#xs + 1] = ox - ow / 2 + w / 2 + (eow - ew)  -- 可见左边对齐
      xs[#xs + 1] = ox + ow / 2 - w / 2 + (ew - eow)  -- 可见右边对齐
      xs[#xs + 1] = ox - side                     -- 在它左边，留 GAP
      xs[#xs + 1] = ox + side                     -- 在它右边，留 GAP
      ys[#ys + 1] = oy                            -- 中线对齐
      ys[#ys + 1] = oy + oh / 2 - h / 2 + (eh - eoh)  -- 可见上边对齐
      ys[#ys + 1] = oy - oh / 2 + h / 2 + (eoh - eh)  -- 可见下边对齐
      ys[#ys + 1] = oy - vs                       -- 在它上面，留 GAP
      ys[#ys + 1] = oy + vs                       -- 在它下面，留 GAP
    end
  end
  -- 动作条也参与吸附：靠近任意一条动作条的边时，留同样的 Gap()
  local barT = {}
  do
    local uw0, uh0 = U.ScreenSize()
    local n
    for n = 1, 4 do
      local b = U.G and U.G("UplusBar" .. n) or rawget(_G, "UplusBar" .. n)
      local a = U.DB and U.DB.anchors and U.DB.anchors[n]
      if b and a and (not b.IsShown or b:IsShown()) then
        local bw = tonumber(a.w) or (b.GetWidth and tonumber(b:GetWidth()) or 0)
        local bh = tonumber(a.h) or (b.GetHeight and tonumber(b:GetHeight()) or 0)
        if bw and bh and bw > 0 and bh > 0 and uw0 > 0 and uh0 > 0 then
          local bx = (tonumber(a.x) or 0) + bw / 2 - uw0 / 2
          local by = (tonumber(a.y) or 0) + bh / 2 - uh0 / 2
          -- 吸附用“格子可视区域”，不要带上动作条两侧的透明内边距，
          -- 否则独立按钮会停在离边框还差 pad 的位置，看起来像没吸上。
          local c = U.BarConf and U.BarConf(n) or nil
          local visible = false
          if c then
            local sc = tonumber(c.scale) or 1
            local sz = (tonumber(c.size) or 46) * sc
            local gp = (tonumber(c.gap) or 6) * sc
            gp = (U.ActionBarGap and U.ActionBarGap(sz, gp)) or gp
            local cols = tonumber(c.cols) or 6
            local slots = tonumber(c.slots) or 12
            local rows = math.ceil(slots / cols)
            if sz > 0 then
              local rowW = cols * sz + (cols - 1) * gp
              local colH = rows * sz + (rows - 1) * gp
              local bInset = (U.ExtraBorderInset and U.ExtraBorderInset(sz)) or 0
              barT[#barT + 1] = { x = bx, y = by, w = rowW, h = colH, inset = bInset }
              visible = true
              -- 多行的条：每一行格子也单独算一个吸附矩形（可以贴到某一行上）
              local ri
              for ri = 1, rows do
                local cy = by + colH / 2 - sz / 2 - (ri - 1) * (sz + gp)
                barT[#barT + 1] = { x = bx, y = cy, w = rowW, h = sz,
                  row = true, inset = bInset }
              end
              -- 每一列也单独算一个吸附矩形（竖排的条可以按列贴）
              local ci
              for ci = 1, cols do
                local cx2 = bx - rowW / 2 + sz / 2 + (ci - 1) * (sz + gp)
                barT[#barT + 1] = { x = cx2, y = by, w = sz, h = colH,
                  col = true, inset = bInset }
              end
            end
          end
          if not visible then
            barT[#barT + 1] = { x = bx, y = by, w = bw, h = bh }
          end
        end
      end
    end
  end
  local bt
  for bt = 1, #barT do
    local t = barT[bt]
    local ew = (U.ExtraBorderInset and U.ExtraBorderInset(w)) or 0
    local eh = (U.ExtraBorderInset and U.ExtraBorderInset(h)) or 0
    local et = t.inset or 0
    local vgap = gap - ew - et
    local side = (w + t.w) / 2 + vgap
    local vs = (h + t.h) / 2 + vgap
    xs[#xs + 1] = t.x                            -- 中线对齐
    xs[#xs + 1] = t.x - t.w / 2 + w / 2 + (et - ew)  -- 可见左边对齐
    xs[#xs + 1] = t.x + t.w / 2 - w / 2 + (ew - et)  -- 可见右边对齐
    xs[#xs + 1] = t.x - side                     -- 在它左边，留 GAP
    xs[#xs + 1] = t.x + side                     -- 在它右边，留 GAP
    ys[#ys + 1] = t.y                            -- 中线对齐
    ys[#ys + 1] = t.y + t.h / 2 - h / 2 + (eh - et)  -- 可见上边对齐
    ys[#ys + 1] = t.y - t.h / 2 + h / 2 + (et - eh)  -- 可见下边对齐
    ys[#ys + 1] = t.y - vs                       -- 在它上面，留 GAP
    ys[#ys + 1] = t.y + vs                       -- 在它下面，留 GAP
  end

  -- 屏幕边框也参与吸附：以边框为基准，离边留 Gap()
  local uw, uh = U.ScreenSize()
  if uw and uh and uw > 0 and uh > 0 then
    local e = (U.ExtraBorderInset and U.ExtraBorderInset(w)) or 0
    xs[#xs + 1] = -uw / 2 + w / 2 + gap - e   -- 贴左边框（按可见边框算）
    xs[#xs + 1] = uw / 2 - w / 2 - gap + e    -- 贴右边框
    ys[#ys + 1] = uh / 2 - h / 2 - gap + e    -- 贴上边框
    ys[#ys + 1] = -uh / 2 + h / 2 + gap - e   -- 贴下边框
  end
  nx, ny = nearest(nx, xs), nearest(ny, ys)

  -- 不许重叠：和别的按钮 / 动作条靠太近就推到最近的合法边上，至少留 GAP
  local function PushOut(ox, oy, ow, oh, pairGap)
    pairGap = pairGap or gap
    local side = (w + ow) / 2 + pairGap
    local vs = (h + oh) / 2 + pairGap
    if math.abs(nx - ox) < side and math.abs(ny - oy) < vs then
      local dx = side - math.abs(nx - ox)
      local dy = vs - math.abs(ny - oy)
      if dy <= dx then
        ny = oy + ((ny >= oy) and 1 or -1) * vs
      else
        nx = ox + ((nx >= ox) and 1 or -1) * side
      end
    end
  end
  for i = 1, #EXTRA_ALL do
    local okey = EXTRA_ALL[i]
    if okey ~= key then
      local ox, oy = ExtraPosOf(okey)
      local ow, oh = ExtraSizeOf(okey)
      local vgap = gap
      if U.ExtraBorderInset then
        vgap = gap - U.ExtraBorderInset(w) - U.ExtraBorderInset(ow)
      end
      PushOut(ox, oy, ow, oh, vgap)
    end
  end
  for bt = 1, #barT do
    local t = barT[bt]
    -- 只按“行”推，整条外框不算（行比外框内缩了内边距，按外框推会把贴行变成贴整条）
    if t.row then
      local vgap = gap
      if U.ExtraBorderInset then
        vgap = gap - U.ExtraBorderInset(w) - (t.inset or 0)
      end
      PushOut(t.x, t.y, t.w, t.h, vgap)
    end
  end
  return nx, ny
end

-- 吸附：和所有其它按钮互相吸（左右贴边 / 上下贴边 / 边对齐 / 中线对齐）
local function SnapXY(key, nx, ny)
  if U.DB.extra.snap == false then return nx, ny end
  local f = frames[key]
  if not f then return nx, ny end
  local w, h = FSize(f)
  return U.SnapExtras(key, nx, ny, w, h)
end

-- 一键贴合：保持用户拖动后的上下顺序，只把三个按钮排成同一条竖列。
-- 跳跃的位置作为锚点不动，目标/上马按各自当前上下顺序排到它的上面或下面。
function U.TuckExtras()
  local jf, tf = frames.jump, frames.target
  if not jf or not tf then return end
  local order = { "jump", "target", "mount" }
  local rank = { jump = 1, target = 2, mount = 3 }
  local y = {}
  local i
  for i = 1, #order do
    local _, py = ExtraPosOf(order[i])
    y[order[i]] = py
  end
  table.sort(order, function(a, b)
    if y[a] ~= y[b] then return y[a] > y[b] end
    return rank[a] < rank[b]
  end)
  local jumpIdx
  for i = 1, #order do
    if order[i] == "jump" then jumpIdx = i break end
  end
  if not jumpIdx then return end
  local jx, jy = PosOf("jump")
  local cy = { jump = jy }
  local function visualGap(h1, h2)
    local v = Gap()
    if U.ExtraBorderInset then v = v - U.ExtraBorderInset(h1) - U.ExtraBorderInset(h2) end
    return v
  end
  for i = jumpIdx - 1, 1, -1 do
    local upper, lower = order[i], order[i + 1]
    local _, uh = ExtraSizeOf(upper)
    local _, lh = ExtraSizeOf(lower)
    cy[upper] = cy[lower] + (uh + lh) / 2 + visualGap(uh, lh)
  end
  for i = jumpIdx + 1, #order do
    local upper, lower = order[i - 1], order[i]
    local _, uh = ExtraSizeOf(upper)
    local _, lh = ExtraSizeOf(lower)
    cy[lower] = cy[upper] - (uh + lh) / 2 - visualGap(uh, lh)
  end
  U.DB.extra.jumpPos = { cx = jx, cy = jy }
  U.DB.extra.targetPos = { cx = jx, cy = cy.target }
  U.DB.dmPos = { cx = jx, cy = cy.mount }
  U.Save()
  U.ApplyExtra()
  if U.DismountApply then pcall(U.DismountApply) end
end

-- /uup snap：看吸附为什么没生效
function U.SnapDiag()
  local jx, jy = PosOf("jump")
  local tx, ty = PosOf("target")
  local jw, jh, tw, th = 0, 0, 0, 0
  if frames.jump then jw, jh = FSize(frames.jump) end
  if frames.target then tw, th = FSize(frames.target) end
  U.Say(string.format(U.L("吸附=%s 判定范围=%s 间距=%s"), tostring(U.DB.extra.snap ~= false),
    tostring(SNAP), tostring(Gap())))
  U.Say(string.format(U.L("跳跃=%.0f,%.0f (%.0fx%.0f) 目标=%.0f,%.0f (%.0fx%.0f)"),
    jx, jy, jw, jh, tx, ty, tw, th))
  U.Say(string.format(U.L("中心差 %.0f,%.0f"), math.abs(jx - tx), math.abs(jy - ty)))
  U.Say(string.format(U.L("边框间隙 横 %.1f 竖 %.1f（贴边吸附的目标是 %.0f）"),
    math.abs(jx - tx) - (jw + tw) / 2, math.abs(jy - ty) - (jh + th) / 2, Gap()))
end

-- 松手落位：按当前光标算最终位置（轮询和 OnMouseUp 两条路都走它）
local function DragEnd(d)
  if not d then return end
  if d.f then d.f.__suppress = true end
  local gx, gy = GetCursorPosition()
  local sc = (UIParent:GetEffectiveScale()) or 1
  if sc <= 0 then sc = 1 end
  local nx = (d.cx or 0) + (gx / sc - (d.sx or 0))
  local ny = (d.cy or 0) + (gy / sc - (d.sy or 0))
  nx, ny = SnapXY(d.key, nx, ny)
  SavePos(d.key, nx, ny)
end

-- 拖动：全局轮询，不依赖按钮自己的 OnUpdate
U.Tick(function()
  local d = dragging
  if not d then return end
  local f = d.f
  if not f then dragging = nil return end
  local down = true
  if type(IsMouseButtonDown) == "function" then
    local ok, v = pcall(IsMouseButtonDown, "LeftButton")
    if ok then down = v end
  end
  if not down then
    dragging = nil
    DragEnd(d)
    return
  end
  local gx, gy = GetCursorPosition()
  local sc = (UIParent:GetEffectiveScale()) or 1
  if sc <= 0 then sc = 1 end
  gx, gy = gx / sc, gy / sc
  local nx = (d.cx or 0) + (gx - (d.sx or 0))
  local ny = (d.cy or 0) + (gy - (d.sy or 0))
  nx, ny = SnapXY(d.key, nx, ny)
  -- 顶到屏幕边就停
  if U.ClampCenterOf then nx, ny = U.ClampCenterOf(f, nx, ny) end
  f:ClearAllPoints()
  f:SetPoint("CENTER", UIParent, "CENTER", nx, ny)
end)

-- 按下反馈：图标内缩 6px 并压暗，不碰按钮尺寸所以不带动位置
local function PressOn(f)
  if not f or f.__pressed then return end
  f.__pressed = true
  if f.tex then
    local e = U.ExtraInset(tonumber(f:GetWidth()) or SIZE) + 6
    f.tex:ClearAllPoints()
    f.tex:SetPoint("TOPLEFT", f, "TOPLEFT", e, -e)
    f.tex:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -e, e)
    pcall(f.tex.SetAlpha, f.tex, 0.72)
  end
end

local function PressOff(f)
  if not f or not f.__pressed then return end
  f.__pressed = nil
  if f.tex then
    local e = U.ExtraInset(tonumber(f:GetWidth()) or SIZE)
    f.tex:ClearAllPoints()
    f.tex:SetPoint("TOPLEFT", f, "TOPLEFT", e, -e)
    f.tex:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -e, e)
    pcall(f.tex.SetAlpha, f.tex, 1)
  end
end

local function ApplyButtonSkin(f)
  local action = U.ExtraSkinMode and U.ExtraSkinMode() == "actionbar"
  if f.bgFill then
    if action then f.bgFill:Hide() else f.bgFill:Show() end
  end
  if f.round then
    if action then f.round:Hide() else f.round:Show() end
  end
  if f.actionbar then
    if action then f.actionbar:Show() else f.actionbar:Hide() end
  end
end

local function Build(key)
  if frames[key] then return frames[key] end
  local f = CreateFrame("Button", "UplusExtra" .. key, UIParent)
  f:SetWidth(SIZE)
  f:SetHeight(SIZE)
  -- 和动作条同级（动作条是 LOW + level 3），这样对话/拾取等客户端窗口会盖在上面
  f:SetFrameStrata("LOW")
  if f.SetFrameLevel then pcall(f.SetFrameLevel, f, 3) end

  -- 方框内铺一层很淡的底，图案不再直接压在场景上；外圈不要
  -- 底色：整张圆角底图（纯色方底会在四角露出直角，金环盖不住）
  local bgIn2 = f:CreateTexture(nil, "BACKGROUND")
  bgIn2:SetTexture(TEX .. "btn_round_fill")
  bgIn2:SetAllPoints(f)
  f.bgFill = bgIn2

  local tex = f:CreateTexture(nil, "ARTWORK")
  -- 和圆角边框同比例内缩，否则方图标的直角会从圆角外侧露出来
  local e0 = U.ExtraInset(SIZE)
  tex:SetPoint("TOPLEFT", f, "TOPLEFT", e0, -e0)
  tex:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -e0, e0)
  tex:SetTexture(ICON[key])
  f.tex = tex

  -- 圆角边框：一整张带透明圆角的贴图，四角顺带盖住方形图标
  local border = f:CreateTexture(nil, "OVERLAY")
  border:SetTexture(TEX .. "btn_round")
  border:SetAllPoints(f)
  border:SetTexCoord(0, 1, 0, 1)
  f.round = border

  -- 可选动作条皮肤：复用 UUI 动作条同一张灰银斜边外框，内部透明
  local actionbar = f:CreateTexture(nil, "OVERLAY")
  actionbar:SetTexture(ACTIONBAR_TEX)
  actionbar:SetAllPoints(f)
  actionbar:SetTexCoord(0, 1, 0, 1)
  actionbar:Hide()
  f.actionbar = actionbar
  f.edges = { border, actionbar }
  ApplyButtonSkin(f)

  if key == "target" and f.RegisterForClicks then
    -- 手机长按会变成 RightButton；不注册的话右键根本进不了 OnClick。
    pcall(f.RegisterForClicks, f, "LeftButtonUp", "RightButtonUp")
  end

  f:SetScript("OnClick", function(_, button)
    if button == "RightButton" then
      -- 手机长按会被客户端转换成右键点击：直接用它打开列表。
      if key ~= "target" or U.move or not U.ToggleTargetList then return end
      if f.__longHandled then
        f.__longHandled = nil
        return
      end
      f.__longHandled = true
      f.__suppress = true
      pcall(U.ToggleTargetList)
      return
    end
    if f.__suppress then
      f.__suppress = nil
      f.__longHandled = nil
      return
    end
    if U.move then return end
    if key == "jump" then DoJump() else DoTarget() end
  end)
  f:SetScript("OnMouseDown", function()
    f.__pressAt = GetTime()
    f.__suppress = nil
    f.__longHandled = nil
    PressOn(f)
    if not U.move then return end
    local cx, cy = GetCursorPosition()
    local sc = (UIParent:GetEffectiveScale()) or 1
    if sc <= 0 then sc = 1 end
    -- 起点用存档里的中心偏移（跟 Anchor 同一坐标系），按下不会跳
    local p = U.DB.extra[key .. "Pos"]
    local px = (type(p) == "table" and tonumber(p.cx)) or 0
    local py = (type(p) == "table" and tonumber(p.cy)) or ((key == "jump") and -30 or 30)
    dragging = { f = f, key = key, sx = cx / sc, sy = cy / sc, cx = px, cy = py }
  end)
  f:SetScript("OnMouseUp", function()
    local pressAt = f.__pressAt
    f.__pressAt = nil
    PressOff(f)
    if dragging and dragging.f == f then
      local d = dragging
      dragging = nil
      DragEnd(d)
    end
    -- 松手后再判断长按，避免弹窗刚出现就吃到手机长按/右键事件。
    if key == "target" and pressAt and not U.move and U.ToggleTargetList then
      local gt = rawget(_G, "GetTime")
      local now = 0
      if type(gt) == "function" then
        local ok, v = pcall(gt)
        if ok and tonumber(v) then now = tonumber(v) end
      end
      if now - pressAt >= 0.5 and not f.__longHandled then
        f.__longHandled = true
        f.__suppress = true
        pcall(U.ToggleTargetList)
      end
    end
  end)


  f:SetScript("OnHide", function() PressOff(f) end)
  frames[key] = f
  return f
end

-- 摘除状态：原生 JumpButton / NearestTargetButton 放出来，我们自己的不建不显示
local function ExtraOff()
  return U.DB.extraOff == true
end

function U.ApplyExtra()
  if ExtraOff() then
    local i
    for i = 1, #keys do
      local key = keys[i]
      local f = frames[key]
      if f then f:Hide() end
      ForceNative(NATIVE[key], true)
    end
    return
  end
  local conf = U.DB.extra or {}
  local i
  for i = 1, #keys do
    local key = keys[i]
    local f = Build(key)
    local defY = (key == "jump") and -30 or 30
    local size = U.ExtraSize(key)
    conf[key .. "Size"] = size
    conf[key .. "Scale"] = nil
    -- 用宽高做大小，不用 SetScale：这个客户端会给缩放框的 SetPoint 偏移再乘一次缩放，
    -- 结果两边按 72 摆、实际拉成 108，缝就永远合不上
    f:SetWidth(size)
    f:SetHeight(size)
    f:SetScale(1)
    local a = tonumber(conf[key .. "Alpha"]) or 1
    if a < 0.1 then a = 0.1 elseif a > 1 then a = 1 end
    conf[key .. "Alpha"] = a
    if f.SetAlpha then pcall(f.SetAlpha, f, a) end
    -- 图标内缩跟着尺寸走，否则大按钮四角会露出来
    if f.tex then
      local e = U.ExtraInset(size)
      f.tex:ClearAllPoints()
      f.tex:SetPoint("TOPLEFT", f, "TOPLEFT", e, -e)
      f.tex:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -e, e)
    end
    Anchor(f, key, defY)
    if ApplyButtonSkin then ApplyButtonSkin(f) end
    f:Show()
    -- 原生的一律藏掉，只留我们这两个
    ForceNative(NATIVE[key], false)
    KillNative(NATIVE[key], true)
  end
end

-- 实际状态：true = 原生常显在用，false = 自绘的
function U.ExtraApplied()
  if ExtraOff() then
    local f = frames.jump
    if f and f:IsShown() then return false end
    local nj = U.G(NATIVE.jump)
    if nj and nj.__uupAlways ~= true then return false end
    return true
  end
  local f = frames.jump
  if not f or not f:IsShown() then return false end
  local nj = U.G(NATIVE.jump)
  if nj and nj.__uupAlways == true then return false end
  return true
end

U.On("PLAYER_ENTERING_WORLD", function()
  U.Defer("extra", function() pcall(U.ApplyExtra) end)
end)
-- 这两个按钮偶尔会被别的东西藏掉，定期确认一下还显示着
U.TickEvery("extra_keep", 1, function()
  -- 摘除状态：原生的完全交给客户端，绝不再去 Show/改透明度，
  -- 否则客户端每隐藏一次、我们每 1 秒拉一次，就会一闪一闪
  if ExtraOff() then return end
  local i
  for i = 1, #keys do
    local key = keys[i]
    local f = frames[key]
    if f then
      if not f:IsShown() then pcall(f.Show, f) end
      -- 透明度按存档还原，不能写死 1：面板的「透明度」存的就是 conf[key.."Alpha"]
      local conf = U.DB.extra or {}
      local a = tonumber(conf[key .. "Alpha"]) or 1
      if a < 0.1 then a = 0.1 elseif a > 1 then a = 1 end
      if f.GetAlpha and f.SetAlpha and math.abs((tonumber(f:GetAlpha()) or a) - a) > 0.01 then
        pcall(f.SetAlpha, f, a)
      end
    end
  end
end)
