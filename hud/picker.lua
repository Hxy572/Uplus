-- Uplus 技能/宏/物品选择器（点击动作条空格或右键打开）
Uplus = Uplus or {}
local U = Uplus

-- 整体放大系数：只改这一个数，窗口、格子、按钮、字号一起缩放
local K = 1.3
local WIDTH, HEIGHT = math.floor(344 * K), math.floor(430 * K)
local COLS, ROWS = 7, 6
local PER = COLS * ROWS
local CELL, GAP = math.floor(38 * K), math.floor(6 * K + 0.5)

-- 模板字号是固定的，按 K 再放大一遍，否则框变大字还是那么小
local function BigFont(fs)
  if not fs then return end
  local ok, p, s, fl = pcall(U.Method(fs, "GetFont"), fs)
  if not ok or not p or not s then return end
  local n = tonumber(s) or 12
  pcall(fs.SetFont, fs, p, math.max(8, math.floor(n * K + 0.5)), fl or "")
end

local frame, tabs, grid, pageTxt, PaintTabs
local state = { mode = "spell", page = 1, slot = 1, list = {}, showAll = false }

-- 不能放进动作条的东西（拖上去也没用）
local NOT_ON_BAR = {
  U.L("材料"), U.L("施法材料"), U.L("商品"), "Trade Goods", "Reagent",
  U.L("配方"), U.L("食谱"), U.L("图纸"), "Recipe",
  U.L("容器"), U.L("背包"), "Container", "Bag",
  U.L("箭袋"), "Quiver", U.L("弹药"), "Projectile",
  U.L("任务物品"), U.L("任务"), "Quest",
  U.L("货币"), "Money",
}

local function ClearCursorSafe()
  if type(ClearCursor) == "function" then pcall(ClearCursor) end
end

local function classIsBad(cls)
  if type(cls) ~= "string" or cls == "" then return false end
  local i
  for i = 1, #NOT_ON_BAR do
    if string.find(cls, NOT_ON_BAR[i], 1, true) then return true end
  end
  return false
end

local function itemClassOf(link)
  if type(link) ~= "string" or type(GetItemInfo) ~= "function" then return nil end
  local iid = tonumber(string.match(link, "item:(%d+)"))
  if not iid then return nil end
  local ok, _, _, _, _, _, cls = pcall(GetItemInfo, iid)
  if ok and type(cls) == "string" then return cls end
  return nil
end

-- 提示框里有没有「使用」：已穿戴的物品（饰品等）也用同一套判断
local function tooltipHasUse(setupFn)
  if type(GameTooltip) ~= "table" then return true end
  pcall(GameTooltip.SetOwner, GameTooltip, UIParent, "ANCHOR_NONE")
  local ok = pcall(setupFn)
  if not ok then return true end
  local txt = ""
  local i
  for i = 1, 16 do
    local fs = U.G("GameTooltipTextLeft" .. i)
    local t = fs and fs.GetText and fs:GetText()
    if type(t) == "string" and t ~= "" then txt = txt .. "\n" .. t end
  end
  pcall(GameTooltip.Hide, GameTooltip)
  if txt == "" then return true end
  if string.find(txt, U.L("使用"), 1, true) then return true end
  if string.find(txt, "Use:", 1, true) then return true end
  return false
end

-- 已穿戴物品（饰品等）是不是「可使用」的
local function itemUsableFromInventory(inv)
  if type(GameTooltip) ~= "table" or type(GameTooltip.SetInventoryItem) ~= "function" then
    return false
  end
  return tooltipHasUse(function() GameTooltip:SetInventoryItem("player", inv) end)
end

-- 看提示框里有没有「使用」：这个客户端很多物品 GetItemInfo 还没缓存
local function itemUsableFromBag(bag, slot)
  if type(GameTooltip) ~= "table" or type(GameTooltip.SetBagItem) ~= "function" then return true end
  pcall(GameTooltip.SetOwner, GameTooltip, UIParent, "ANCHOR_NONE")
  local ok = pcall(GameTooltip.SetBagItem, GameTooltip, bag, slot)
  if not ok then return true end
  local txt = ""
  local i
  for i = 1, 16 do
    local fs = U.G("GameTooltipTextLeft" .. i)
    local t = fs and fs.GetText and fs:GetText()
    if type(t) == "string" and t ~= "" then txt = txt .. "\n" .. t end
  end
  pcall(GameTooltip.Hide, GameTooltip)
  if txt == "" then return true end
  if string.find(txt, U.L("施法材料"), 1, true) then return false end
  if string.find(txt, U.L("材料"), 1, true) then return false end
  if string.find(txt, U.L("任务物品"), 1, true) then return false end
  if string.find(txt, U.L("教你"), 1, true) then return false end
  if string.find(txt, U.L("使用"), 1, true) then return true end
  if string.find(txt, "Use:", 1, true) then return true end
  return false
end

-- 读客户端 tooltip 的文本行（技能说明 / 物品说明）
local function ReadTooltip(kind, a, b)
  local out = {}
  if type(GameTooltip) ~= "table" then return out end
  pcall(function()
    GameTooltip:SetOwner(UIParent, "ANCHOR_NONE")
    if kind == "spell" and type(GameTooltip.SetSpell) == "function" then
      GameTooltip:SetSpell(a, "spell")
    elseif kind == "item" and type(GameTooltip.SetBagItem) == "function" then
      GameTooltip:SetBagItem(a, b)
    end
    local n = 0
    if type(GameTooltip.NumLines) == "function" then n = GameTooltip.NumLines() or 0 end
    local i
    for i = 1, n do
      local fs = U.G("GameTooltipTextLeft" .. i)
      local t = fs and fs.GetText and fs:GetText()
      if type(t) == "string" and t ~= "" then out[#out + 1] = t end
    end
  end)
  if type(GameTooltip) == "table" and GameTooltip.Hide then pcall(GameTooltip.Hide, GameTooltip) end
  return out
end

local function SpellList()
  local out = {}
  local id
  for id = 1, 400 do
    local sid = id   -- Lua 5.0：for 变量全局共用一个，闭包必须捕获副本
    local n, rank = GetSpellName(sid, "spell")
    if type(n) == "string" and n ~= "" then
      local passive = false
      if not state.showAll then
        if type(IsPassiveSpell) == "function" then
          local okp, v = pcall(IsPassiveSpell, sid, "spell")
          if okp and v then passive = true end
        end
        if not passive and type(IsSpellPassive) == "function" then
          local okp, v = pcall(IsSpellPassive, sid, "spell")
          if okp and v then passive = true end
        end
      end
      if not passive then
        local tex
        if type(GetSpellTexture) == "function" then tex = GetSpellTexture(sid, "spell") end
        out[#out + 1] = {
          label = n .. (type(rank) == "string" and rank ~= "" and (" " .. rank) or ""),
          icon = tex,
          detail = function() return ReadTooltip("spell", sid) end,
          assign = function()
            if type(PickupSpell) == "function" then pcall(PickupSpell, sid, "spell") end
            if type(PlaceAction) == "function" then pcall(PlaceAction, state.slot) end
            ClearCursorSafe()
          end,
        }
      end
    end
  end
  return out
end

local function MacroList()
  local out = {}
  if type(GetMacroInfo) ~= "function" then return out end
  local i
  for i = 1, 36 do
    local mi = i   -- 同上，闭包捕获副本
    local name, tex, body = GetMacroInfo(mi)
    if type(name) == "string" and name ~= "" then
      out[#out + 1] = {
        label = name,
        icon = tex,
        detail = function()
          local t = { name }
          if type(body) == "string" and body ~= "" then
            if type(string.gmatch) == "function" then
              local line
              for line in string.gmatch(body, "[^\r\n]+") do t[#t + 1] = line end
            else
              t[#t + 1] = body
            end
          end
          return t
        end,
        assign = function()
          if type(PickupMacro) == "function" then pcall(PickupMacro, mi) end
          if type(PlaceAction) == "function" then pcall(PlaceAction, state.slot) end
          ClearCursorSafe()
        end,
      }
    end
  end
  return out
end

local function ItemList()
  local out, seen = {}, {}
  -- 已穿戴的可使用物品（饰品之类）：不在背包里，但玩家想放动作条上按使用
  local inv
  for inv = 1, 19 do
    local link = nil
    if type(GetInventoryItemLink) == "function" then
      local okl, v = pcall(GetInventoryItemLink, "player", inv)
      if okl then link = v end
    end
    local tex = nil
    if type(GetInventoryItemTexture) == "function" then
      local okt, v = pcall(GetInventoryItemTexture, "player", inv)
      if okt then tex = v end
    end
    if type(link) == "string" and type(tex) == "string" and tex ~= ""
       and not seen[link] and itemUsableFromInventory(inv) then
      local name = U.L("装备")
      local n2 = string.match(link, "%[(.-)%]")
      if n2 and n2 ~= "" then name = n2 end
      seen[link] = { name = name, count = 1 }
      local invCopy = inv
      out[#out + 1] = {
        name = name,
        count = 1,
        icon = tex,
        label = name,
        detail = function() return {} end,
        assign = function()
          if type(PickupInventoryItem) == "function" then pcall(PickupInventoryItem, invCopy) end
          if type(PlaceAction) == "function" then pcall(PlaceAction, state.slot) end
          ClearCursorSafe()
        end,
      }
    end
  end
  if type(GetContainerNumSlots) ~= "function" then return out end
  local bag
  for bag = 0, 4 do
    local slots = tonumber(GetContainerNumSlots(bag)) or 0
    local s
    for s = 1, slots do
      local tex, count = GetContainerItemInfo(bag, s)
      if tex then
        local link = (type(GetContainerItemLink) == "function") and GetContainerItemLink(bag, s)
        local bad = false
        if not state.showAll then
          bad = classIsBad(itemClassOf(link)) or (not itemUsableFromBag(bag, s))
        end
        if not bad then
          local name = U.L("物品")
          if type(link) == "string" then
            local n2 = string.match(link, "%[(.-)%]")
            if n2 and n2 ~= "" then name = n2 end
          end
          local cnt = tonumber(count) or 1
          -- 同名物品只留一个格子，数量累加
          local e = seen[name]
          if e then
            e.count = e.count + cnt
          else
            local b2, s2 = bag, s
            e = {
              name = name,
              count = cnt,
              icon = tex,
              label = name,
              detail = function() return ReadTooltip("item", b2, s2) end,
              assign = function()
                if type(PickupContainerItem) == "function" then pcall(PickupContainerItem, b2, s2) end
                if type(PlaceAction) == "function" then pcall(PlaceAction, state.slot) end
                ClearCursorSafe()
                local iid = type(link) == "string" and tonumber(string.match(link, "item:(%d+)"))
                if iid and tex and U.DB.slotItem then
                  U.DB.slotItem[state.slot .. "|" .. tex] = iid
                  U.DB.slotName = U.DB.slotName or {}
                  U.DB.slotName[state.slot .. "|" .. tex] = name
                end
              end,
            }
            seen[name] = e
            out[#out + 1] = e
          end
        end
      end
    end
  end
  local i
  for i = 1, #out do
    local e = out[i]
    e.label = e.name .. (e.count > 1 and (" x" .. e.count) or "")
  end
  return out
end

local function BuildList()
  if state.mode == "spell" then state.list = SpellList()
  elseif state.mode == "macro" then state.list = MacroList()
  else state.list = ItemList() end
  state.page = 1
end

local function Refresh()
  if not frame then return end
  local total = #state.list
  local pages = math.max(1, math.ceil(total / PER))
  if state.page > pages then state.page = pages end
  if state.page < 1 then state.page = 1 end
  local start = (state.page - 1) * PER
  local i
  for i = 1, PER do
    local b = grid[i]
    local e = state.list[start + i]
    if e then
      b.entry = e
      b:Show()
      if e.icon then
        b.icon:SetTexture(e.icon)
        b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        b.icon:Show()
      else
        b.icon:Hide()
      end
      b.lbl:SetText(e.icon and "" or string.sub(e.label or "?", 1, 1))
      if e.count and e.count > 1 then
        b.cnt:SetText(tostring(e.count))
        b.cnt:Show()
      else
        b.cnt:SetText("")
        b.cnt:Hide()
      end
    else
      b.entry = nil
      b.cnt:SetText("")
      b:Hide()
    end
  end
  if pageTxt then pageTxt:SetText(state.page .. "/" .. pages) end
end

local function SetMode(mode)
  state.mode = mode
  BuildList()
  Refresh()
end

local function ShowTip(cell, entry)
  if not entry then return end
  local lines = {}
  if entry.detail then lines = entry.detail() end
  if #lines == 0 then lines = { entry.label or "" } end
  if #lines == 0 then return end
  if not frame.tip then
    local t = CreateFrame("Frame", nil, frame)
    t:SetWidth(math.floor(260 * K))
    t:SetHeight(math.floor(26 * K))
    t:SetBackdrop({
      bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
      edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
      tile = true, tileSize = 16, edgeSize = 8,
      insets = { left = 2, right = 2, top = 2, bottom = 2 },
    })
    t:SetBackdropColor(0.02, 0.02, 0.03, 0.95)
    t:SetBackdropBorderColor(0.55, 0.46, 0.3, 1)
    t.txt = t:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    t.txt:SetPoint("TOPLEFT", t, "TOPLEFT", 8 * K, -6 * K)
    t.txt:SetWidth(math.floor(244 * K))
    BigFont(t.txt)
    if t.txt.SetJustifyH then t.txt:SetJustifyH("LEFT") end
    frame.tip = t
  end
  local tip = frame.tip
  tip.txt:SetText(table.concat(lines, "\n"))
  tip:SetHeight(math.floor((16 + #lines * 14) * K))
  tip:ClearAllPoints()
  -- 上面放不下就放格子下面
  local top = cell:GetTop()
  local pTop = frame:GetTop()
  if top and pTop and (pTop - top) < 90 then
    tip:SetPoint("TOP", cell, "BOTTOM", 0, -4)
  else
    tip:SetPoint("BOTTOM", cell, "TOP", 0, 4)
  end
  tip:Show()
end

local function HideTip()
  if frame and frame.tip then frame.tip:Hide() end
end

local function MakeCell(parent, i)
  local b = CreateFrame("Button", nil, parent)
  b:SetWidth(CELL)
  b:SetHeight(CELL)
  b:SetPoint("TOPLEFT", parent, "TOPLEFT",
    16 * K + ((i - 1) % COLS) * (CELL + GAP),
    -76 * K - math.floor((i - 1) / COLS) * (CELL + GAP))
  local ic = b:CreateTexture(nil, "ARTWORK")
  ic:SetAllPoints(b)
  ic:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  b.icon = ic
  local lbl = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  lbl:SetPoint("CENTER", b, "CENTER", 0, 0)
  BigFont(lbl)
  b.lbl = lbl
  local cnt = b:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
  cnt:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -2, 2)
  BigFont(cnt)
  b.cnt = cnt
  b:SetScript("OnMouseDown", function()
    b.__pressAt = GetTime()
    b.__suppress = nil
  end)
  b:SetScript("OnMouseUp", function()
    b.__pressAt = nil
    HideTip()
  end)
  b:SetScript("OnClick", function(a, btn)
    if btn == "RightButton" then return end   -- 长按会变成右键，不能顺手放进去
    if b.__suppress then b.__suppress = nil return end
    local e = (type(a) == "table" and a.entry) or b.entry
    if not e then return end
    pcall(e.assign)
    frame:Hide()
  end)
  return b
end

local function mkBtn(text, x, y, w, h, fn)
  local b = CreateFrame("Button", nil, frame)
  b:SetWidth(w)
  b:SetHeight(h)
  if x then b:SetPoint("TOPLEFT", frame, "TOPLEFT", x, y) end
  b:SetBackdrop({
    bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = true, tileSize = 16, edgeSize = 8,
    insets = { left = 2, right = 2, top = 2, bottom = 2 },
  })
  b:SetBackdropColor(0.16, 0.15, 0.14, 0.95)
  b:SetBackdropBorderColor(0.45, 0.42, 0.38, 0.95)
  local l = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  l:SetPoint("CENTER", b, "CENTER", 0, 0)
  l:SetText(text)
  BigFont(l)
  b.lbl = l
  b:SetScript("OnClick", function() if fn then pcall(fn) end end)
  return b
end

-- 弹窗位置：存档里存相对屏幕中心的 {cx, cy}，拖动时按光标位移加，松手夹回屏幕
local function PickerPos()
  local p = U.DB.pickerPos
  if type(p) == "table" then
    return tonumber(p.cx) or 0, tonumber(p.cy) or 0
  end
  return 0, 0
end

local drag   -- 拖动状态（Build 和全局轮询共用）

local function PlacePicker()
  if not frame then return end
  local cx, cy = PickerPos()
  local uw, uh = U.ScreenSize()
  local w = (tonumber(WIDTH) or 0) / 2
  local h = (tonumber(HEIGHT) or 0) / 2
  local mx = math.max(0, uw / 2 - w)
  local my = math.max(0, uh / 2 - h)
  if cx > mx then cx = mx elseif cx < -mx then cx = -mx end
  if cy > my then cy = my elseif cy < -my then cy = -my end
  frame:ClearAllPoints()
  frame:SetPoint("CENTER", UIParent, "CENTER", cx, cy)
end

local function Build()
  if frame then return frame end
  frame = CreateFrame("Frame", "UplusPicker", UIParent)
  frame:SetWidth(WIDTH)
  frame:SetHeight(HEIGHT)
  frame:SetFrameStrata("DIALOG")
  frame:EnableMouse(true)
  frame:SetBackdrop({
    bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = true, tileSize = 16, edgeSize = 10,
    insets = { left = 3, right = 3, top = 3, bottom = 3 },
  })
  frame:SetBackdropColor(0.10, 0.10, 0.11, 0.86)
  frame:SetBackdropBorderColor(0.55, 0.46, 0.3, 1)
  -- 底色改成半透明灰：原来铺的是纯黑不透明，后面什么都看不见
  local bgtex = frame:CreateTexture(nil, "BACKGROUND")
  bgtex:SetAllPoints(frame)
  bgtex:SetTexture(0.12, 0.12, 0.13, 0.66)

  local title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  title:SetPoint("TOPLEFT", frame, "TOPLEFT", 14, -10)
  title:SetText(U.L("选择技能 / 宏 / 物品"))
  BigFont(title)

  PlacePicker()

  -- 标题条当拖动把手：这个客户端只有 Button 收得到触摸
  local dragHandle = CreateFrame("Button", nil, frame)
  dragHandle:SetWidth(WIDTH - math.floor(90 * K))
  dragHandle:SetHeight(math.floor(30 * K))
  dragHandle:SetPoint("TOPLEFT", frame, "TOPLEFT", 10 * K, -4 * K)
  if dragHandle.SetFrameStrata then pcall(dragHandle.SetFrameStrata, dragHandle, "DIALOG") end
  if dragHandle.SetFrameLevel then
    local lv = tonumber(frame:GetFrameLevel()) or 1
    pcall(dragHandle.SetFrameLevel, dragHandle, lv + 20)
  end
  if dragHandle.EnableMouse then pcall(dragHandle.EnableMouse, dragHandle, true) end
  dragHandle:SetScript("OnMouseDown", function()
    local gx, gy = GetCursorPosition()
    local sc = (UIParent:GetEffectiveScale()) or 1
    if sc <= 0 then sc = 1 end
    local cx, cy = PickerPos()
    drag = { sx = gx / sc, sy = gy / sc, cx = cx, cy = cy }
  end)
  dragHandle:SetScript("OnMouseUp", function()
    if not drag then return end
    drag = nil
    PlacePicker()
    if U.Save then U.Save() end
  end)

  -- 底部两行：
  --   上一页  全部
  --   下一页  清除  关闭
  local close = mkBtn(U.L("关闭"), nil, nil, math.floor(70 * K), math.floor(24 * K), function() frame:Hide() end)
  close:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -12 * K, 10 * K)

  tabs = {}
  local function tab(text, mode, x)
    local b = mkBtn(text, x * K, -36 * K, math.floor(90 * K), math.floor(24 * K), function()
      SetMode(mode)
      if PaintTabs then PaintTabs() end
    end)
    b.mode = mode
    tabs[#tabs + 1] = b
  end
  tab(U.L("技能"), "spell", 14)
  tab(U.L("宏"), "macro", 110)
  tab(U.L("物品"), "item", 206)

  grid = {}
  local i
  for i = 1, PER do grid[i] = MakeCell(frame, i) end

  -- 页码和提示文字放同一行：页码在左，提示在右
  pageTxt = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  pageTxt:SetPoint("BOTTOM", frame, "BOTTOM", -110 * K, 70 * K)
  BigFont(pageTxt)

  -- 分页：上一页 / 全部 / 下一页
  local prev = mkBtn(U.L("上一页"), nil, nil, math.floor(76 * K), math.floor(24 * K), function()
    state.page = state.page - 1
    Refresh()
  end)
  -- 上一页在上、下一页在下（左侧一列）
  prev:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 12 * K, 38 * K)

  local nextB = mkBtn(U.L("下一页"), nil, nil, math.floor(76 * K), math.floor(24 * K), function()
    state.page = state.page + 1
    Refresh()
  end)
  nextB:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 12 * K, 10 * K)

  -- 清除：底部正中
  local clearB = mkBtn(U.L("清除"), nil, nil, math.floor(76 * K), math.floor(24 * K), function()
    local slot = state.slot or 1
    if type(PickupAction) == "function" then pcall(PickupAction, slot) end
    ClearCursorSafe()
    HideTip()
    -- 不关窗，方便接着放别的
  end)
  clearB:SetPoint("BOTTOM", frame, "BOTTOM", 0, 10 * K)

  -- 全部：在「清除」正上方
  local allB = mkBtn(U.L("全部"), nil, nil, math.floor(76 * K), math.floor(24 * K), function()
    state.showAll = not state.showAll
    SetMode(state.mode)
    if PaintTabs then PaintTabs() end
  end)
  allB:SetPoint("BOTTOM", clearB, "TOP", 0, 4 * K)

  -- 提示文字跟页码同一行（页码左、提示右）
  frame.hint = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  frame.hint:SetPoint("BOTTOM", frame, "BOTTOM", 60 * K, 70 * K)
  BigFont(frame.hint)
  frame.hint:SetText("")

  PaintTabs = function()
    local k
    for k = 1, #tabs do
      local b = tabs[k]
      if b.mode == state.mode then
        b:SetBackdropColor(0.55, 0.44, 0.18, 0.95)
        b:SetBackdropBorderColor(1, 0.86, 0.35, 1)
      else
        b:SetBackdropColor(0.16, 0.15, 0.14, 0.95)
        b:SetBackdropBorderColor(0.45, 0.42, 0.38, 0.95)
      end
    end
    allB:SetBackdropColor(state.showAll and 0.55 or 0.16, state.showAll and 0.44 or 0.15,
      state.showAll and 0.18 or 0.14, 0.95)
    allB:SetBackdropBorderColor(state.showAll and 1 or 0.45, state.showAll and 0.86 or 0.42,
      state.showAll and 0.35 or 0.38, 1)
    frame.hint:SetText(state.showAll and U.L("当前：全部（含装备/被动）") or U.L("当前：只显示能放的"))
  end

  frame:Hide()
  return frame
end

-- 拖动中：跟手（全局轮询，不依赖按钮自己的 OnUpdate）
U.Tick(function()
  if not drag or not frame then return end
  local down = true
  if type(IsMouseButtonDown) == "function" then
    local ok, v = pcall(IsMouseButtonDown, "LeftButton")
    if ok then down = v end
  end
  if not down then
    drag = nil
    PlacePicker()
    if U.Save then U.Save() end
    return
  end
  local gx, gy = GetCursorPosition()
  local sc = (UIParent:GetEffectiveScale()) or 1
  if sc <= 0 then sc = 1 end
  local cx = (drag.cx or 0) + (gx / sc - (drag.sx or 0))
  local cy = (drag.cy or 0) + (gy / sc - (drag.sy or 0))
  U.DB.pickerPos = { cx = cx, cy = cy }
  frame:ClearAllPoints()
  frame:SetPoint("CENTER", UIParent, "CENTER", cx, cy)
end)

function U.OpenPicker(slot)
  local ok, err = pcall(function()
    Build()
    state.slot = slot or 1
    SetMode(state.mode or "spell")
    PaintTabs()
    PlacePicker()
    frame:Show()
  end)
  if not ok then
    U.Say(U.L("选择器打开失败：") .. tostring(err))
  end
end

U.TickEvery("picker_tip", 0.1, function()
  if not frame or not frame:IsShown() or not grid then return end
  local now = GetTime()
  local i
  for i = 1, #grid do
    local b = grid[i]
    local t = b and b.__pressAt
    if t and b.entry and (now - t) >= 0.6 then
      b.__pressAt = nil
      b.__suppress = true
      ShowTip(b, b.entry)
    end
  end
end)
