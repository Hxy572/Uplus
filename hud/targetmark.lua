-- 目标头像右键菜单里的「个人标记」：二级菜单选择 8 种图案或取消，可同时标记多个目标。
-- 每个被标记目标的头顶姓名板显示一颗只在本机可见的图案，不走 SetRaidTarget，队友看不到。
-- /uup uuioff：不往 UUI 姓名板上挂图，个人标记停用
if Uplus and Uplus.DB and Uplus.DB.uuiOff then return end
Uplus = Uplus or {}
local U = Uplus

local Mark = {}
U.TargetMark = Mark

local MENU_KEY = "UPLUS_TARGET_MARK_MENU"
local CANCEL_KEY = "UPLUS_TARGET_MARK_NONE"
local ICON_PATH = "Interface\\AddOns\\Uplus\\tex\\mark"
local marks = {}   -- { name=目标名, overlay=姓名板 overlay 对象, icon=图案编号 1..8 }
local decor = {}   -- overlay -> { tex=贴图, icon=当前图案 }

local function Global(name)
  if type(U.GetGlobal) == "function" then return U.GetGlobal(name) end
  if type(getglobal) == "function" then return getglobal(name) end
  if _G then return _G[name] end
  return nil
end

local function TargetName()
  local exists = Global("UnitExists")
  if type(exists) == "function" then
    local ok, has = pcall(exists, "target")
    if not ok or not has then return nil end
  end
  local getName = Global("UnitName")
  if type(getName) == "function" then
    local ok, name = pcall(getName, "target")
    if ok and type(name) == "string" and name ~= "" then return name end
  end
  return nil
end

local function CurrentTargetDead()
  local isDead = Global("UnitIsDead")
  if type(isDead) == "function" then
    local ok, v = pcall(isDead, "target")
    if ok and v then return true end
  end
  local health = Global("UnitHealth")
  if type(health) == "function" then
    local ok, v = pcall(health, "target")
    v = ok and tonumber(v) or nil
    if v and v <= 0 then return true end
  end
  return false
end

local function Nameplates()
  local m = Global("UnrealUIMobile")
  local np = type(m) == "table" and m.nameplates
  if type(np) == "function" then
    local ok, v = pcall(np)
    np = ok and v or nil
  end
  if type(np) ~= "table" then return nil end
  return np
end

local function OverlayName(ov)
  local cache = ov and ov.cache
  if type(cache) == "table" and type(cache.plateName) == "string" then return cache.plateName end
  local fs = ov and ov.name
  if fs then
    local fn = (type(U.Method) == "function" and U.Method(fs, "GetText")) or fs.GetText
    if type(fn) == "function" then
      local ok, v = pcall(fn, fs)
      if ok and type(v) == "string" then return v end
    end
  end
  return nil
end

local function FindCurrentEntry()
  local name = TargetName()
  if not name then return nil end
  local np = Nameplates()
  local ov = np and np.targetOverlay
  local i
  if ov then
    for i = 1, #marks do
      if marks[i].overlay == ov then return marks[i] end
    end
    for i = 1, #marks do
      local e = marks[i]
      if e.overlay == nil and e.name == name then
        e.overlay = ov
        return e
      end
    end
    return nil
  end
  for i = 1, #marks do
    if marks[i].name == name then return marks[i] end
  end
  return nil
end

local function HideOverlay(overlay)
  local d = decor[overlay]
  if d and d.tex and d.tex.Hide then pcall(d.tex.Hide, d.tex) end
end

local function RemoveMark(entry)
  local i
  for i = #marks, 1, -1 do
    if marks[i] == entry then
      table.remove(marks, i)
      break
    end
  end
  if entry and entry.overlay then HideOverlay(entry.overlay) end
end

local function EnsureMarker(overlay, icon)
  local d = decor[overlay]
  if d and d.icon == icon then return d.tex end
  local tex = d and d.tex
  if not tex then
    if not (overlay and overlay.CreateTexture) then return nil end
    local ok, t = pcall(overlay.CreateTexture, overlay, nil, "OVERLAY")
    if not ok or not t then return nil end
    tex = t
    pcall(tex.SetWidth, tex, 18)
    pcall(tex.SetHeight, tex, 18)
    local anchor = (overlay.health and overlay.health.SetPoint) and overlay.health or overlay
    pcall(tex.SetPoint, tex, "BOTTOM", anchor, "TOPRIGHT", 0, 2)
  end
  decor[overlay] = { tex = tex, icon = icon }
  pcall(tex.SetTexture, tex, ICON_PATH .. tostring(icon))
  pcall(tex.SetTexCoord, tex, 0, 1, 0, 1)
  return tex
end

local function HideAll()
  local ov, d
  for ov, d in pairs(decor) do
    if d.tex and d.tex.Hide then pcall(d.tex.Hide, d.tex) end
  end
end

local function ShowMarkers()
  local np = Nameplates()
  local curName = TargetName()
  local curOverlay = np and np.targetOverlay
  local shown = {}
  local i
  for i = 1, #marks do
    local e = marks[i]
    if e.overlay == nil and curName == e.name and curOverlay then
      e.overlay = curOverlay
    end
    if e.overlay then
      local nm = OverlayName(e.overlay)
      if nm and nm ~= "" and nm ~= e.name then
        -- 这块姓名板被客户端回收给别的怪：丢掉绑定，标记状态保留
        e.overlay = nil
      elseif not shown[e.overlay] then
        local tex = EnsureMarker(e.overlay, e.icon or 1)
        if tex and tex.Show then pcall(tex.Show, tex) end
        shown[e.overlay] = true
      end
    end
  end
  local other, d
  for other, d in pairs(decor) do
    if not shown[other] and d.tex and d.tex.Hide then pcall(d.tex.Hide, d.tex) end
  end
end

function Mark.Update()
  local e = FindCurrentEntry()
  if e and CurrentTargetDead() then RemoveMark(e) end
  ShowMarkers()
end

function Mark.IsMarked()
  return FindCurrentEntry() ~= nil
end

function Mark.SetIcon(icon)
  local name = TargetName()
  if not name then
    U.Say(U.L("个人目标标记：没有目标"))
    return false
  end
  icon = tonumber(icon) or 0
  if icon < 1 or icon > 8 then icon = 0 end
  local np = Nameplates()
  local ov = np and np.targetOverlay
  local entry = FindCurrentEntry()
  if icon == 0 then
    if entry then
      RemoveMark(entry)
      U.Say(U.L("个人目标标记：取消"))
    end
    ShowMarkers()
    return true
  end
  if not entry then
    entry = { name = name, overlay = ov, icon = icon }
    marks[#marks + 1] = entry
  else
    if entry.overlay == nil and ov then entry.overlay = ov end
    entry.name = name
    entry.icon = icon
  end
  ShowMarkers()
  U.Say(U.L("个人目标标记：图案 ") .. tostring(icon) .. U.L("（仅自己可见）"))
  return true
end

function Mark.ClearCurrent()
  return Mark.SetIcon(0)
end

-- 把「个人标记」做成和客户端团队标记一样的二级菜单：主菜单里一项带箭头，
-- 子菜单是 8 个图标 + 取消。按钮定义补进 UnitPopupButtons / UnitPopupMenus。
local function SetupPopupButtons()
  local buttons = Global("UnitPopupButtons")
  local menus = Global("UnitPopupMenus")
  if type(buttons) ~= "table" or type(menus) ~= "table" then return false end
  if buttons[MENU_KEY] and menus[MENU_KEY] then return true end
  buttons[MENU_KEY] = { text = U.L("个人标记"), dist = 0, nested = 1 }
  local list = {}
  local i
  for i = 1, 8 do
    local key = "UPLUS_TARGET_MARK_" .. i
    local native = buttons["RAID_TARGET_" .. i]
    buttons[key] = {
      text = (native and type(native.text) == "string" and native.text) or (U.L("图案 ") .. i),
      dist = 0,
      icon = ICON_PATH .. i,
    }
    list[#list + 1] = key
  end
  buttons[CANCEL_KEY] = { text = U.L("取消"), dist = 0 }
  list[#list + 1] = CANCEL_KEY
  menus[MENU_KEY] = list
  return true
end

-- 目标头像的右键菜单由原生 UnitPopup_ShowMenu 组装（TargetFrameDropDown）。
-- 只在顶层菜单末尾追加「个人标记」箭头项；二级菜单由原生框架读取我们的
-- UnitPopupMenus[MENU_KEY] 自动生成，不改 UUI 文件、不改其它菜单。
local menuHooked = false
local function HookMenu()
  if menuHooked then return true end
  if not SetupPopupButtons() then return false end
  local orig = Global("UnitPopup_ShowMenu")
  if type(orig) ~= "function" then return false end
  menuHooked = true
  local wrapper = function(dropdownMenu, which, unit, name, userData)
    local a, b, c, d = orig(dropdownMenu, which, unit, name, userData)
    local level = tonumber(Global("UIDROPDOWNMENU_MENU_LEVEL")) or 1
    if level == 1 and dropdownMenu and dropdownMenu == Global("TargetFrameDropDown") and TargetName() then
      local add = Global("UIDropDownMenu_AddButton")
      if type(add) == "function" then
        pcall(add, {
          text = U.L("个人标记"),
          value = MENU_KEY,
          hasArrow = 1,
          notCheckable = 1,
          func = Global("UnitPopup_OnClick"),
        })
      end
    end
    return a, b, c, d
  end
  if type(U.SetGlobal) == "function" then U.SetGlobal("UnitPopup_ShowMenu", wrapper)
  elseif _G then _G.UnitPopup_ShowMenu = wrapper end
  return true
end

local clickHooked = false
local function HookClicks()
  if clickHooked then return true end
  local orig = Global("UnitPopup_OnClick")
  if type(orig) ~= "function" then return false end
  if type(U.SetGlobal) ~= "function" and not _G then return false end
  clickHooked = true
  local wrapper = function(self, ...)
    local btn = self
    if type(btn) ~= "table" then btn = Global("this") end
    local value = type(btn) == "table" and btn.value or nil
    if type(value) == "string" then
      local idx = string.match(value, "^UPLUS_TARGET_MARK_(%d+)$")
      if idx then
        Mark.SetIcon(tonumber(idx))
        local close = Global("CloseDropDownMenus")
        if type(close) == "function" then pcall(close) end
        local sound = Global("PlaySound")
        if type(sound) == "function" then pcall(sound, "UChatScrollButton") end
        return
      elseif value == CANCEL_KEY then
        Mark.SetIcon(0)
        local close = Global("CloseDropDownMenus")
        if type(close) == "function" then pcall(close) end
        local sound = Global("PlaySound")
        if type(sound) == "function" then pcall(sound, "UChatScrollButton") end
        return
      end
    end
    return orig(self, ...)
  end
  if type(U.SetGlobal) == "function" then U.SetGlobal("UnitPopup_OnClick", wrapper)
  elseif _G then _G.UnitPopup_OnClick = wrapper end
  return true
end

local function EnsureHooks()
  local a = HookMenu()
  local b = HookClicks()
  return a and b
end

if type(U.TickEvery) == "function" then
  U.TickEvery("targetmark", 0.2, function() pcall(Mark.Update) end)
  U.TickEvery("targetmark_menu", 1, function()
    if EnsureHooks() and type(U.TickStop) == "function" then U.TickStop("targetmark_menu") end
  end)
end
pcall(EnsureHooks)
