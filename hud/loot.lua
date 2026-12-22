-- 拾取窗口拖动
--
-- 客户端自己画的那个拾取窗（UnrealUIMobileLoot）位置由它每次刷新时 SetPoint 决定，
-- 所以这里拦下它的 SetPoint：把客户端给的基准锚点记下来，再叠加用户拖出来的偏移。
-- 只存相对基准的 dx/dy，不吸附、不锚到任何 Uplus 元素，也不读 GetCenter/GetLeft。
-- /uup uuioff：不碰 UUI 拾取窗，拖动交给 UUI 自己
if Uplus and Uplus.DB and Uplus.DB.uuiOff then return end
local U = Uplus

U.lootDrag = nil
local pending       -- 窗口本体按下、还没确定是点还是拖

local DRAG_START = 14
local base          -- 客户端最近一次给的基准锚点
local origSetPoint  -- 原始 SetPoint
local origClear     -- 原始 ClearAllPoints
local applying = false
local Push          -- 前向声明：诊断记录，实现在文件后面

local function nowTime()
if type(GetTime) ~= "function" then return 0 end
local ok, v = pcall(GetTime)
return ok and tonumber(v) or 0
end

local function Frame()
  -- 客户端自己记着这个窗口：UnrealUIMobile.lootWindow.frame 是它的真身。
  -- 名字兜底，免得客户端版本改了创建的名字就找不到。
  local m = U.G("UnrealUIMobile")
  if type(m) == "table" then
    local lw = m.lootWindow
    if type(lw) == "table" and lw.frame then return lw.frame end
  end
  return U.G("UnrealUIMobileLoot")
end

local function Save()
  if U.Save then pcall(U.Save) end
end

local function OffDX() return tonumber(U.DB.lootDX) or 0 end
local function OffDY() return tonumber(U.DB.lootDY) or 0 end

local function Scale()
  local sc = 1
  if UIParent and UIParent.GetEffectiveScale then
    sc = UIParent:GetEffectiveScale() or 1
  end
  if sc <= 0 then sc = 1 end
  return sc
end

local function Cursor()
  local gx, gy = 0, 0
  if type(GetCursorPosition) == "function" then
    gx, gy = GetCursorPosition()
  end
  local sc = Scale()
  return gx / sc, gy / sc
end

local function Apply()
  local f = Frame()
  if not f or not base or not origSetPoint then return end
  applying = true
  if origClear then pcall(origClear, f) end
  pcall(origSetPoint, f, base.pt, base.rel, base.relPt,
    (base.x or 0) + OffDX(), (base.y or 0) + OffDY())
  applying = false
end


-- 兜底：偏移改过（面板/复位/拖动后没走事件）也要对齐，慢了就慢了，不会一直抖
U.TickEvery("loot_poll", 0.3, function()
  if U.lootDrag or applying or not base then return end
  local f = Frame()
  if not f then return end
  if f.IsShown and not f:IsShown() then return end
  local ok, pt, rel, rp, x, y = pcall(U.Method(f, "GetPoint"), f, 1)
  if not ok or pt ~= base.pt or rp ~= base.relPt then return end
  x, y = tonumber(x) or 0, tonumber(y) or 0
  local wantX, wantY = (base.x or 0) + OffDX(), (base.y or 0) + OffDY()
  if math.abs(x - wantX) > 0.5 or math.abs(y - wantY) > 0.5 then
    Apply()
  end
end)

-- 客户端只在建窗口时摆一次位置，之后很少再 SetPoint。
-- 所以装上的时候要主动读一次它当前的锚点当基准。
local function ReadBase(f)
  if not f or type(f.GetPoint) ~= "function" then return nil end
  local ok, pt, rel, rp, x, y = pcall(U.Method(f, "GetPoint"), f, 1)
  if not ok or type(pt) ~= "string" then return nil end
  return { pt = pt, rel = rel or UIParent, relPt = rp or pt,
           x = tonumber(x) or 0, y = tonumber(y) or 0 }
end


-- 拾取物品后客户端会重摆窗口。抢帧（OnUpdate 每帧纠正）会和客户端打架、看起来在抖，
-- 所以改成：客户端自己摆完之后（它的事件比我们注册得早，先执行），我们再摆回来。
-- 这样同一次事件里就摆好了，渲染时已经是拖动后的位置。
local ResetWatch, WatchFrame, PatchGhost   -- 前向声明：事件帧要用（实现在文件后面）
local defFrame
local pendingCheck
local lastApply = 0

local function Nudge()
  local gt = rawget(_G, "GetTime")
  local t = 0
  if type(gt) == "function" then local ok, v = pcall(gt) if ok and tonumber(v) then t = tonumber(v) end end
  if t > 0 and lastApply > 0 and (t - lastApply) < 0.05 then return end
  lastApply = t
  if base then pcall(Apply) end
end

local function EventFrame()
  if defFrame then return defFrame end
  defFrame = CreateFrame("Frame", "UplusLootPin", UIParent)
  local ev = defFrame
  local list = { "LOOT_OPENED", "LOOT_SLOT_CHANGED", "LOOT_CLOSED",
                 "BAG_UPDATE", "UNIT_INVENTORY_CHANGED", "ITEM_PUSH" }
  local i
  for i = 1, #list do
    if ev.RegisterEvent then pcall(ev.RegisterEvent, ev, list[i]) end
  end
  ev:SetScript("OnEvent", function(self, evt, a1)
    if Push then Push(U.L("事件")) end
    if PatchGhost then pcall(PatchGhost) end
    Nudge()
    pendingCheck = true   -- 万一客户端在我们之后才摆，下一帧再核一次
  end)
  -- 只在“刚刚发生过一次事件”后核一帧，不常驻每帧抢位置
  ev:SetScript("OnUpdate", function()
    if not pendingCheck then return end
    pendingCheck = nil
    if U.lootDrag or applying or not base then return end
    local f2 = Frame()
    if not f2 then return end
    if f2.IsShown and not f2:IsShown() then return end
    local ok, pt, rel, rp, x, y = pcall(U.Method(f2, "GetPoint"), f2, 1)
    if not ok or pt ~= base.pt or rp ~= base.relPt then return end
    x, y = tonumber(x) or 0, tonumber(y) or 0
    local wx, wy = (base.x or 0) + OffDX(), (base.y or 0) + OffDY()
    if math.abs(x - wx) > 0.5 or math.abs(y - wy) > 0.5 then pcall(Apply) end
  end)
  return defFrame
end

local function Install()
  local f = Frame()
  if not f or f.__uupLoot then return false end
  origSetPoint = f.SetPoint
  origClear = f.ClearAllPoints

  -- 客户端摆放：只截“TOP + UIParent + CENTER”这种基准位，其它（比如藏到屏幕外）
  -- 直接放行，免得拖出屏幕后收不回来
  f.SetPoint = function(self, pt, rel, relPt, x, y)
    if applying then
      return origSetPoint(self, pt, rel, relPt, x, y)
    end
    if pt == "TOP" and (rel == nil or rel == UIParent) and relPt == "CENTER" then
      base = { pt = pt, rel = rel or UIParent, relPt = relPt,
               x = tonumber(x) or 0, y = tonumber(y) or 0 }
      if Push then Push(U.L("SetPoint基准 ") .. tostring(x) .. "," .. tostring(y)) end
      return Apply()
    end
    return origSetPoint(self, pt, rel, relPt, x, y)
  end

  -- 客户端在它自己的 OnUpdate 里既会摆回默认位置，也会收拾窗口里的东西。
  -- 直接把 OnUpdate 顶掉会让它收拾不了（拾取完会剩几个图标飘在屏幕上），
  -- 所以串着跑：先让客户端自己那段执行完，再在同一帧把位置摆回来。
  -- 这样既不闪，也不影响它收尾。
  if not f.__uupLootUpd then
    f.__uupLootUpd = true
    local prevUpd = nil
    if f.GetScript then
      local ok, v = pcall(U.Method(f, "GetScript"), f, "OnUpdate")
      if ok and type(v) == "function" then prevUpd = v end
    end
    local function fixPos()
      if U.lootDrag or applying or not base then return end
      if f.IsShown and not f:IsShown() then return end
      local ok, pt, rel, rp, x, y = pcall(U.Method(f, "GetPoint"), f, 1)
      if not ok or pt ~= base.pt or rp ~= base.relPt then return end
      x, y = tonumber(x) or 0, tonumber(y) or 0
      local wx, wy = (base.x or 0) + OffDX(), (base.y or 0) + OffDY()
      if math.abs(x - wx) > 0.5 or math.abs(y - wy) > 0.5 then pcall(Apply) end
    end
    if f.SetScript then
      pcall(f.SetScript, f, "OnUpdate", function(self, dt)
        if prevUpd then pcall(prevUpd, self, dt) end
        fixPos()
      end)
    end
  end

  -- 这个客户端上 OnDragStart 不响应触摸，照动作条把手的做法：
  -- 标题条上盖一个隐形把手，按下记光标，每帧跟手，松手存档
  local h = U.G("UplusLootHandle")
  if not h then
    h = CreateFrame("Button", "UplusLootHandle", f)
  end
  if h then
    pcall(h.ClearAllPoints, h)
    pcall(h.SetPoint, h, "TOPLEFT", f, "TOPLEFT", 16, -6)
    local w = 0
    if f.GetWidth then
      local ok, v = pcall(U.Method(f, "GetWidth"), f)
      if ok then w = tonumber(v) or 0 end
    end
    if w <= 0 then w = 360 end
    if h.SetWidth then pcall(h.SetWidth, h, w * 0.62) end
    if h.SetHeight then pcall(h.SetHeight, h, 86) end
    if h.SetFrameStrata then pcall(h.SetFrameStrata, h, "HIGH") end
    if h.SetFrameLevel and f.GetFrameLevel then
      local ok, lv = pcall(U.Method(f, "GetFrameLevel"), f)
      if ok and tonumber(lv) then pcall(h.SetFrameLevel, h, tonumber(lv) + 30) end
    end
    if h.EnableMouse then pcall(h.EnableMouse, h, true) end
    if h.RegisterForClicks then
      pcall(h.RegisterForClicks, h, "LeftButtonUp", "LeftButtonDown")
    end
    h:SetScript("OnMouseDown", function()
      local gx, gy = Cursor()
      pending = nil
      U.lootDrag = { sx = gx, sy = gy, dx = OffDX(), dy = OffDY() }
    end)
    h:SetScript("OnMouseUp", function()
      if U.lootDrag then
        U.lootDrag = nil
        Apply()
        Save()
      end
    end)
    U.lootHandle = h
  end

  -- 全拾：贴在拾取窗右侧、和第一格（LootButton1）齐平；uu 风格 = 深棕底 + 金色描边
  local la = U.G("UplusLootAll")
  if not la then
    la = CreateFrame("Button", "UplusLootAll", f)
    if la and la.CreateFontString then
      local t = la:CreateFontString(nil, "OVERLAY")
      if t then
        if GameFontNormal and GameFontNormal.GetFont then
          local okf, fp = pcall(U.Method(GameFontNormal, "GetFont"), GameFontNormal)
          if okf and type(fp) == "string" and fp ~= "" then pcall(t.SetFont, t, fp, 16, "OUTLINE") end
        end
        pcall(t.SetPoint, t, "CENTER", la, "CENTER", 0, 0)
        pcall(t.SetText, t, U.L("|cffd9a441全拾|r"))
        la.txt = t
      end
    end
    la:SetScript("OnClick", function()
      -- 文档：槽位 1-based；GetNumLootItems 到窗口关闭前不减。
      -- 所以 1..n 每个下标只调一次 LootTakeSlot，靠它自己跳过已拿的格子。
      local gn = rawget(_G, "GetNumLootItems")
      local take = rawget(_G, "LootTakeSlot")
      if type(gn) ~= "function" or type(take) ~= "function" then return end
      local okn, n = pcall(gn)
      n = okn and tonumber(n) or 0
      if n < 1 then return end
      local i
      for i = 1, n do pcall(take, i) end
    end)
  end
  if la then
    pcall(la.ClearAllPoints, la)
    local b1 = rawget(_G, "LootButton1")
    -- 尺寸跟着「拾取」按钮走：uu 的行高 96、拾取按钮 108x56（mobile/loot.lua），
    -- 用行高换算成同一个比例，这样两边一样大
    local rowH = nil
    if b1 then
      local okh, h = pcall(U.Method(b1, "GetHeight"), b1)
      rowH = okh and tonumber(h) or nil
    end
    local W, H = 96, 50
    if rowH and rowH > 10 then
      W = rowH * 108 / 96
      H = rowH * 56 / 96
    end
    if b1 then
      pcall(la.SetPoint, la, "LEFT", b1, "RIGHT", 10, 0)
    else
      pcall(la.SetPoint, la, "TOPRIGHT", f, "TOPRIGHT", 8, -96)
    end
    if la.SetWidth then pcall(la.SetWidth, la, W) end
    if la.SetHeight then pcall(la.SetHeight, la, H) end
    if la.SetFrameStrata then pcall(la.SetFrameStrata, la, "HIGH") end
    if la.SetFrameLevel and f.GetFrameLevel then
      local okl, lv = pcall(U.Method(f, "GetFrameLevel"), f)
      if okl and tonumber(lv) then pcall(la.SetFrameLevel, la, tonumber(lv) + 30) end
    end
    -- uu 风格：直接用客户端自己的 128RedButton 三切片（圆角、金属边都自带）
    if la.CreateTexture and not la.__uupSkin then
      la.__uupSkin = true
      local PATH = "Interface\\AddOns\\unrealUI\\media\\Textures\\modern-wow\\buttons\\" .. "128RedButton"
      -- core/media.lua: M.modernWow.button128Red 的实测切片
      local AW, AH, CH = 512, 2048, 125
      local BARW, BARLEFT, LEFTWS, CAP = 291, 1, 113, 40
      local CELL = { barTop = 523, capLeft = 392, capTop = 913 }
      local function piece(layer)
        local ok, tx = pcall(la.CreateTexture, la, nil, layer or "ARTWORK")
        if ok and tx then
          pcall(tx.SetTexture, tx, PATH)
          return tx
        end
        return nil
      end
      local left, middle, right = piece(), piece(), piece()
      if left and middle and right then
        la.__slices = { left = left, right = right }
        la.__sliceGeo = { leftW = LEFTWS, cap = CAP, ch = CH }
        pcall(left.SetTexCoord, left, CELL.capLeft / AW, (CELL.capLeft + LEFTWS) / AW,
              CELL.capTop / AH, (CELL.capTop + CH) / AH)
        pcall(middle.SetTexCoord, middle, BARLEFT / AW, (BARW - CAP) / AW,
              CELL.barTop / AH, (CELL.barTop + CH) / AH)
        pcall(right.SetTexCoord, right, (BARW - CAP) / AW, BARW / AW,
              CELL.barTop / AH, (CELL.barTop + CH) / AH)
        local lw = H * LEFTWS / CH
        local rw = H * CAP / CH
        pcall(left.SetPoint, left, "TOPLEFT", la, "TOPLEFT", 0, 0)
        pcall(left.SetPoint, left, "BOTTOMLEFT", la, "BOTTOMLEFT", 0, 0)
        if left.SetWidth then pcall(left.SetWidth, left, lw) end
        pcall(right.SetPoint, right, "TOPRIGHT", la, "TOPRIGHT", 0, 0)
        pcall(right.SetPoint, right, "BOTTOMRIGHT", la, "BOTTOMRIGHT", 0, 0)
        if right.SetWidth then pcall(right.SetWidth, right, rw) end
        pcall(middle.SetPoint, middle, "TOPLEFT", left, "TOPRIGHT", 0, 0)
        pcall(middle.SetPoint, middle, "BOTTOMRIGHT", right, "BOTTOMLEFT", 0, 0)
      else
        -- 取不到客户端贴图就退回深棕底 + 金边
        local bg = piece("BACKGROUND")
        if bg then
          pcall(bg.SetTexture, bg, 0.13, 0.11, 0.08, 0.94)
          pcall(bg.SetPoint, bg, "TOPLEFT", la, "TOPLEFT", 0, 0)
          pcall(bg.SetPoint, bg, "BOTTOMRIGHT", la, "BOTTOMRIGHT", 0, 0)
        end
        local e = piece()
        if e then
          pcall(e.SetTexture, e, 0.72, 0.58, 0.30, 0.80)
          pcall(e.SetPoint, e, "TOPLEFT", la, "TOPLEFT", 0, 0)
          pcall(e.SetPoint, e, "BOTTOMRIGHT", la, "BOTTOMRIGHT", 0, 0)
        end
      end
    end
    -- 按下效果：叠一层暖色高亮，文字下沉 1 像素，松手/移出复原
    -- （这台客户端只把触摸发给 Button，OnMouseDown/Up 能用）
    if la.CreateTexture and not la.__uupPress then
      la.__uupPress = true
      local hl = nil
      local okh, t = pcall(la.CreateTexture, la, nil, "HIGHLIGHT")
      if okh and t then
        pcall(t.SetTexture, t, "Interface\\Buttons\\WHITE8X8")
        pcall(t.SetVertexColor, t, 1, 0.92, 0.62)
        pcall(t.SetAlpha, t, 0)
        pcall(t.SetPoint, t, "TOPLEFT", la, "TOPLEFT", 0, 0)
        pcall(t.SetPoint, t, "BOTTOMRIGHT", la, "BOTTOMRIGHT", 0, 0)
        hl = t
      end
      local function press(down)
        if hl then pcall(hl.SetAlpha, hl, down and 0.22 or 0) end
        local lbl = la.txt
        if lbl then
          pcall(lbl.SetPoint, lbl, "CENTER", la, "CENTER", 0, down and -1 or 0)
        end
      end
      if la.SetScript then
        pcall(la.SetScript, la, "OnMouseDown", function() press(true) end)
        pcall(la.SetScript, la, "OnMouseUp", function() press(false) end)
        pcall(la.SetScript, la, "OnLeave", function() press(false) end)
        pcall(la.SetScript, la, "OnHide", function() press(false) end)
      end
      la.press = press
      la.hl = hl
    end

    if la.EnableMouse then pcall(la.EnableMouse, la, true) end
    if la.RegisterForClicks then pcall(la.RegisterForClicks, la, "LeftButtonUp", "LeftButtonDown") end
    pcall(la.Show, la)
    U.lootAll = la
  end

    if EventFrame then pcall(EventFrame) end
  if PatchGhost then pcall(PatchGhost) end

  -- 窗口藏起来时把手也藏（用 alpha，保持能立刻再点）
  if f.HookScript and not f.__uupLootShow then
    f.__uupLootShow = true
    pcall(f.HookScript, f, "OnShow", function()
      if EventFrame then pcall(EventFrame) end
      if U.lootHandle and U.lootHandle.SetAlpha then
        pcall(U.lootHandle.SetAlpha, U.lootHandle, 1)
      end
      if base then Apply() end
    end)
    pcall(f.HookScript, f, "OnHide", function()
      U.lootDrag = nil
      if U.lootHandle and U.lootHandle.SetAlpha then
        pcall(U.lootHandle.SetAlpha, U.lootHandle, 0)
      end
    end)
  end

  -- 兜底：窗口本体空白处也能拖（位移不到阈值就当成点击，不影响拾取）
  if not f.__uupLootMouse then
    f.__uupLootMouse = true
    local prevDown = f.GetScript and f:GetScript("OnMouseDown")
    local prevUp = f.GetScript and f:GetScript("OnMouseUp")
    f:SetScript("OnMouseDown", function(self, ...)
      if prevDown then pcall(prevDown, self or f, ...) end
      local gx, gy = Cursor()
      pending = { sx = gx, sy = gy, dx = OffDX(), dy = OffDY() }
    end)
    f:SetScript("OnMouseUp", function(self, ...)
      if prevUp then pcall(prevUp, self or f, ...) end
      pending = nil
      if U.lootDrag then
        U.lootDrag = nil
        Apply()
        Save()
      end
    end)
  end

  -- 基准还没抓到（客户端建窗口之后没再调 SetPoint）：直接读它现在的位置。
  -- 第一次抓到基准时把偏移清零——之前没基准时拖动留下的位移只是噪声。
  if not base then
    local b0 = ReadBase(f)
    if b0 and b0.pt == "TOP" and b0.relPt == "CENTER" then
      base = b0
      -- 别把存档里的偏移清掉：登录时窗口是新建的（默认位），
      -- 清掉就等于每次登录都回到原位。只有从来没存过才算 0。
      if type(U.DB.lootDX) ~= "number" then U.DB.lootDX = 0 end
      if type(U.DB.lootDY) ~= "number" then U.DB.lootDY = 0 end
    end
  end

  -- 装好之后先把已经存下的偏移摆一次
  if base then Apply() end
  f.__uupLoot = true          -- 全部装好才标记，中途抛错下次还能重试
  return true
end

-- 拖动跟手：每帧按光标位移更新偏移，松手才存档
U.Tick(function()
  -- 窗口本体按住：位移超过阈值才当成拖动，避免点物品时把窗口拖走
  if not U.lootDrag and pending then
    local gx, gy = Cursor()
    if math.abs(gx - pending.sx) + math.abs(gy - pending.sy) >= DRAG_START then
      U.lootDrag = pending
      pending = nil
    end
  end
  local d = U.lootDrag
  if not d then return end
  if type(IsMouseButtonDown) == "function" then
    local ok, down = pcall(IsMouseButtonDown, "LeftButton")
    if ok and not down then
      U.lootDrag = nil
      Apply()
      Save()
      return
    end
  end
  local gx, gy = Cursor()
  U.DB.lootDX = (d.dx or 0) + (gx - (d.sx or 0))
  U.DB.lootDY = (d.dy or 0) + (gy - (d.sy or 0))
  Apply()
end)

-- 全拾按钮按「拾取」按钮的比例定尺寸（uu 行高 96、拾取按钮 108x56）。
-- 客户端是拾取时才把 LootButton1 建出来的，所以每次拾取事件后再校一次。
function U.SizeLootAll()
  local la = U.lootAll
  if not la then return end
  local b1 = rawget(_G, "LootButton1")
  if not b1 then return end
  local okh, h = pcall(U.Method(b1, "GetHeight"), b1)
  h = okh and tonumber(h) or nil
  if not h or h <= 10 then return end
  local W, H = h * 108 / 96, h * 56 / 96
  pcall(la.SetWidth, la, W)
  pcall(la.SetHeight, la, H)
  local sl, geo = la.__slices, la.__sliceGeo
  if sl and geo and geo.ch and geo.ch > 0 then
    if sl.left and sl.left.SetWidth then
      pcall(sl.left.SetWidth, sl.left, H * geo.leftW / geo.ch)
    end
    if sl.right and sl.right.SetWidth then
      pcall(sl.right.SetWidth, sl.right, H * geo.cap / geo.ch)
    end
  end
end

-- ===== 拾取期间藏起挡视线的几样：聊天栏 / 小地图时间 / 收纳图标 =====
-- 这些框由各自的模块管显隐（时钟会自己刷、收纳图标会自己 Show），
-- 所以除了 Hide，还要把 Show 挡回去，关窗时再按原来的状态恢复。
local CHROME = { "UplusChatBar", "UplusClockBtn", "UplusBagBtn" }
local chromeGuarded, chromePrev = {}, {}

local function GuardChrome(f)
  if not f or chromeGuarded[f] then return end
  chromeGuarded[f] = true
  local realShow = f.Show
  if type(realShow) == "function" then
    f.Show = function(self, ...)
      if U.lootChromeOff then return end
      return realShow(self, ...)
    end
  end
end

function U.SetLootChrome(off)
  U.lootChromeOff = off and true or false
  local i
  for i = 1, table.getn(CHROME) do
    local name = CHROME[i]
    local f = rawget(_G, name)
    if f then
      GuardChrome(f)
      if off then
        local ok, shown = pcall(U.Method(f, "IsShown"), f)
        chromePrev[name] = ok and shown and true or false
        if chromePrev[name] then pcall(f.Hide, f) end
      elseif chromePrev[name] then
        pcall(f.Show, f)
      end
    end
  end
  if not off then chromePrev = {} end
end

-- 窗口是懒创建的：打开拾取后再装一次
U.On("LOOT_OPENED", function()
  pcall(Install)
  pcall(U.SizeLootAll)
  pcall(U.SetLootChrome, true)
end)
U.On("LOOT_SLOT_CHANGED", function() pcall(U.SizeLootAll) end)
U.On("LOOT_CLOSED", function()
  U.lootDrag = nil
  pcall(U.SetLootChrome, false)
end)
U.On("PLAYER_ENTERING_WORLD", function()
  U.Defer("loot", function() pcall(Install) end)
end)

-- ===== 拾取确认：拾取后绑定装备（BoP）自动确认 =====
-- 客户端发 LOOT_BIND_CONFIRM(slot) 等确认，LootSlot(slot) 就是确认。
-- 这个事件要 slot 参数，U.On 不传参数，所以单独挂一个事件帧。
-- 防重入 + 同槽短冷却：LootSlot 自己会再发 LOOT_BIND_CONFIRM，
-- 以前一次事件里连调多个确认函数就递归到卡死闪退，这里只调一次。
local bindBusy = false
local bindLastSlot, bindLastAt = nil, -999
local function ConfirmBind(slot, evt)
  if (evt or event) ~= "LOOT_BIND_CONFIRM" then return end
  if U.DB.lootConfirm == false then return end
  slot = tonumber(slot) or tonumber(rawget(_G, "arg1"))
  if not slot or bindBusy then return end
  local t = nowTime()
  if bindLastSlot == slot and (t - bindLastAt) < 0.3 then return end
  bindBusy = true
  bindLastSlot, bindLastAt = slot, t
  local ls = rawget(_G, "LootSlot")
  if type(ls) == "function" then pcall(ls, slot) end
  bindBusy = false
end
do
  local ev = CreateFrame("Frame")
  if ev then
    if ev.RegisterEvent then pcall(ev.RegisterEvent, ev, "LOOT_BIND_CONFIRM") end
    if ev.SetScript then
      ev:SetScript("OnEvent", function(self, evt, a1)
        ConfirmBind(a1, evt)
      end)
    end
  end
end

-- 客户端可能在第一次拾取时才建窗口，装不上就每秒重试
U.TickEvery("loot_retry", 1, function()
  if Frame() and Frame().__uupLoot then return end
  pcall(Install)
end)

-- /uup diag 里加一行，判断到底装没装上
function U.LootInfo()
  local f = Frame()
  return f ~= nil and f.__uupLoot == true, base ~= nil, OffDX(), OffDY(),
    (U.G("UplusLootHandle") ~= nil)
end

-- /uup loot：位置回到客户端默认
function U.LootReset()
  U.DB.lootDX = nil
  U.DB.lootDY = nil
  U.lootDrag = nil
  Apply()
  Save()
  U.Say(U.L("拾取窗口位置已复位"))
end

-- 诊断：/uup lootdiag
local trace = {}
Push = function(s2)
  local gt = rawget(_G, "GetTime")
  local t = 0
  if type(gt) == "function" then local ok, v = pcall(gt) if ok and tonumber(v) then t = tonumber(v) end end
  trace[#trace + 1] = string.format("%.2f %s", t, tostring(s2))
  while #trace > 8 do table.remove(trace, 1) end
end

function U.LootDiag()
  local f = Frame()
  local parts = {}
  parts[#parts + 1] = U.L("拾取窗 窗口=") .. (f and U.L("有") or U.L("无"))
  if base then
    parts[#parts + 1] = string.format(U.L("基准=%s/%s/%s,%s"), base.pt, tostring(base.relPt),
      tostring(base.x), tostring(base.y))
  else
    parts[#parts + 1] = U.L("基准=未读到")
  end
  parts[#parts + 1] = string.format(U.L("偏移=%d,%d"), OffDX(), OffDY())
  if f then
    local ok, pt, rel, rp, x, y = pcall(U.Method(f, "GetPoint"), f, 1)
    if ok then
      parts[#parts + 1] = string.format(U.L("当前=%s/%s,%s/%s"), tostring(pt), tostring(rp),
        tostring(x), tostring(y))
    end
    if f.IsShown then local o2, v2 = pcall(U.Method(f, "IsShown"), f) parts[#parts + 1] = U.L("显示=") .. tostring(o2 and v2) end
  end
  U.Say(table.concat(parts, "  "))
  if #trace > 0 then
    U.Say(U.L("客户端摆放记录：") .. table.concat(trace, " | "))
  else
    U.Say(U.L("客户端摆放记录：空（说明它没走 Lua 的 SetPoint）"))
  end
end

-- ===== 拾取后“闪一下”到底怎么发生的：实测数据 =====
-- 不做判断，只如实记录：拾取窗显示期间，每帧它自己的锚点 vs 我们应该在的位置。
-- 每次 LOOT_OPENED 开一段会话，6 秒后（或关窗时）自动把摘要打到聊天里。
local watch = { on = false, t0 = 0, frames = 0, bad = 0, first = {}, last = {} }

local function Wanted()
  if not base then return nil end
  return (base.x or 0) + OffDX(), (base.y or 0) + OffDY()
end

local function NoteFrame()
  local f = Frame()
  if not f or not base then return end
  if f.IsShown and not f:IsShown() then return end
  local ok, pt, rel, rp, x, y = pcall(U.Method(f, "GetPoint"), f, 1)
  if not ok then return end
  x, y = tonumber(x) or 0, tonumber(y) or 0
  local wx, wy = Wanted()
  if not wx then return end
  watch.frames = watch.frames + 1
  if math.abs(x - wx) > 0.5 or math.abs(y - wy) > 0.5 then
    watch.bad = watch.bad + 1
    local rec = string.format("%s=%d,%d", tostring(pt), x, y)
    if table.getn(watch.first) < 3 then table.insert(watch.first, rec) end
    watch.last[1] = rec
  end
end

local function PrintWatch(tag)
  if watch.frames == 0 then
    U.Say(tag .. U.L("：这一段没采到帧（窗口没显示或没锚点）"))
    return
  end
  local msg = string.format(U.L("%s：采到 %d 帧，位置不对 %d 帧，基准=%s,%s 偏移=%d,%d"),
    tag, watch.frames, watch.bad,
    tostring(base and base.x), tostring(base and base.y), OffDX(), OffDY())
  U.Say(msg)
  if watch.bad > 0 then
    U.Say(U.L("  不对的帧：") .. table.concat(watch.first, " | ") ..
      (watch.last[1] and (U.L(" … 最后一帧 ") .. watch.last[1]) or ""))
  end
end

ResetWatch = function(tag)
  if watch.frames > 0 and watch.on then PrintWatch(tag or U.L("上次拾取")) end
  watch.frames, watch.bad, watch.first, watch.last = 0, 0, {}, {}
  watch.on = true
  watch.t0 = 0
  local gt = rawget(_G, "GetTime")
  if type(gt) == "function" then local ok, v = pcall(gt) if ok and tonumber(v) then watch.t0 = tonumber(v) end end
end

-- 观察帧：只读，不改位置
local watchFrame
WatchFrame = function()
  if watchFrame then return watchFrame end
  watchFrame = CreateFrame("Frame", "UplusLootWatch", UIParent)
  watchFrame:SetScript("OnUpdate", function()
    if not watch.on then return end
    NoteFrame()
    local gt = rawget(_G, "GetTime")
    local t = 0
    if type(gt) == "function" then local ok, v = pcall(gt) if ok and tonumber(v) then t = tonumber(v) end end
    if watch.t0 > 0 and (t - watch.t0) > 6 then
      watch.on = false
      PrintWatch(U.L("拾取后 6 秒"))
    end
  end)
  return watchFrame
end

U.LootWatchStart = function()
  ResetWatch()
  if WatchFrame then pcall(WatchFrame) end
  U.Say(U.L("拾取位置记录中：拾取一件东西，6 秒后这里会自动出结果"))
end

-- 真正的“闪回原位”来源：客户端拾取时会把该行复制成一个 ghost 做滑出动画，
-- 而 ghost 是按客户端自己的默认位置摆的（lt.x / lt.top），不是按我们拖过的窗口。
-- 于是每拾取一件，就在原位置闪一下（还会留下飘着的图标）。
-- 客户端有这个函数我们就跟着挪，ghost 就只会出现在窗口当前位置。
PatchGhost = function()
  local m = U.G("UnrealUIMobile")
  local lt = type(m) == "table" and m.lootWindow or nil
  if type(lt) ~= "table" then return false end
  if type(lt.PlaceGhost) ~= "function" or lt.__uupGhost then return true end
  lt.__uupGhost = true
  local orig = lt.PlaceGhost
  lt.PlaceGhost = function(ghost, index, dx)
    local r1, r2, r3 = orig(ghost, index, dx)
    if not ghost or not base then return r1, r2, r3 end
    if ghost.GetPoint then
      local ok, pt, rel, rp, x, y = pcall(U.Method(ghost, "GetPoint"), ghost, 1)
      if ok and type(pt) == "string" then
        pcall(ghost.ClearAllPoints, ghost)
        pcall(ghost.SetPoint, ghost, pt, rel or UIParent, rp or pt,
          (tonumber(x) or 0) + OffDX(), (tonumber(y) or 0) + OffDY())
      end
    end
    return r1, r2, r3
  end
  return true
end
