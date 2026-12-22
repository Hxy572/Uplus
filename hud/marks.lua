-- 快速标记栏（照 AIbar 的标记条搬过来的）
-- 8 个目标标记 + 清除 + 就位确认 + 开怪倒计时。
-- 点同一个图标 = 取消标记；只有队长/助理能改标记，普通队员点了客户端会静默忽略。
-- 位置存屏幕中心偏移 DB.markPos = {cx, cy}；/uup move 里拖金色把手，不吸附不锚点。
local U = Uplus

local N = 8
local BASE_STEP, BASE_BW, BASE_BH = 58, 44, 44   -- STEP 比 BW 大 14：图标之间留缝
local STEP, BW, BH = BASE_STEP, BASE_BW, BASE_BH
local GOLD = { 0.85, 0.70, 0.35, 0.95 }

-- 缩放：尺寸按比例算（不用 SetScale，这台客户端 SetScale 会让 SetPoint 偏移翻倍）
local function MarkScale()
  local v = tonumber(U.DB and U.DB.marksScale) or 1
  if v < 0.6 then v = 0.6 elseif v > 1.6 then v = 1.6 end
  return v
end

local function MarkDims()
  local sc = MarkScale()
  local bw = math.floor(BASE_BW * sc + 0.5)
  local bh = math.floor(BASE_BH * sc + 0.5)
  local st = math.floor(BASE_STEP * sc + 0.5)
  if st < bw + 2 then st = bw + 2 end
  return st, bw, bh
end

STEP, BW, BH = MarkDims()
local TEX = "Interface\\AddOns\\Uplus\\tex\\"
local HL = "Interface\\Buttons\\ButtonHilight-Square"

local bar, handle
local markBtns = {}
local moveHandle

local function Say(t)
  if U.Say then U.Say(t) end
end

function U.GroupRole()
  local raid = type(GetNumRaidMembers) == "function" and (tonumber(GetNumRaidMembers()) or 0) > 0
  local party = type(GetNumPartyMembers) == "function" and (tonumber(GetNumPartyMembers()) or 0) > 0
  local leader, officer = false, false
  if raid then
    leader = type(IsRaidLeader) == "function" and IsRaidLeader() and true or false
    officer = type(IsRaidOfficer) == "function" and IsRaidOfficer() and true or false
  elseif party then
    leader = type(IsPartyLeader) == "function" and IsPartyLeader() and true or false
  end
  return raid, party, leader, officer
end

local function CanMark()
  local raid, party, leader, officer = U.GroupRole()
  if not raid and not party then return true end
  if raid then return leader or officer end
  return leader
end

local function MarkDenied()
  if U.markWarned then return end
  U.markWarned = true
  Say(U.L("标记：组队/团队里只有队长、团长和助理能打标记"))
end

local function TargetIndex()
  if type(UnitExists) == "function" then
    local ok, has = pcall(UnitExists, "target")
    if not ok or not has then return 0, false end
  end
  if type(GetRaidTargetIndex) ~= "function" then return 0, true end
  local ok, v = pcall(GetRaidTargetIndex, "target")
  return (ok and tonumber(v)) or 0, true
end

-- 按下反馈：叠一层高光，随后淡出（淡出走 0.1 秒轮询，不用 OnUpdate）
local picks = {}

local function Feedback(b)
  if not b then return end
  if not b.__pick then
    local t = b:CreateTexture(nil, "OVERLAY")
    t:SetAllPoints(b)
    t:SetTexture(HL)
    if t.SetBlendMode then pcall(t.SetBlendMode, t, "ADD") end
    t:SetAlpha(0)
    b.__pick = t
    picks[#picks + 1] = b
  end
  b.__pick:SetAlpha(0.85)
  b.__fading = true
end

local function FadeStep()
  local i
  for i = 1, #picks do
    local b = picks[i]
    if b.__fading and b.__pick then
      local a = (b.__pick:GetAlpha() or 0) - 0.12
      if a <= 0 then
        b.__pick:SetAlpha(0)
        b.__fading = false
      else
        b.__pick:SetAlpha(a)
      end
    end
  end
end

local function Paint()
  if not bar then return end
  local cur = TargetIndex()
  if not CanMark() then
    if bar.SetAlpha then bar:SetAlpha(0.45) end
  else
    if bar.SetAlpha then bar:SetAlpha(1) end
  end
  if cur == (U.markLast or -1) then return end
  U.markLast = cur
  local k
  for k = 1, N do
    local b = markBtns[k]
    if b and b.hl then
      if k == cur then b.hl:Show() else b.hl:Hide() end
    end
  end
end

-- 位置
local function Width()
  if bar and bar.GetWidth then return tonumber(bar:GetWidth()) or 0 end
  return 2 + N * STEP + 200
end

local function ClampPos(cx, cy)
  local uw, uh = U.ScreenSize()
  if uw <= 0 or uh <= 0 then return cx, cy end
  local mx = math.max(0, (uw - Width()) / 2)
  local my = math.max(0, (uh - BH) / 2)
  if cx > mx then cx = mx elseif cx < -mx then cx = -mx end
  if cy > my then cy = my elseif cy < -my then cy = -my end
  return cx, cy
end

local function GetPos()
  local p = U.DB.markPos
  if type(p) == "table" and tonumber(p.cx) and tonumber(p.cy) then
    return tonumber(p.cx), tonumber(p.cy)
  end
  return nil
end

local function SetPos(cx, cy, save)
  cx, cy = ClampPos(cx or 0, cy or 0)
  U.DB.markPos = { cx = cx, cy = cy }
  if bar then
    bar:ClearAllPoints()
    bar:SetPoint("CENTER", UIParent, "CENTER", cx, cy)
  end
  if save and U.Save then U.Save() end
end

local function ApplyPos()
  if not bar or not U.ScreenReady() then return end
  local cx, cy = GetPos()
  if not cx then
    -- 默认：屏幕顶部居中
    local uw, uh = U.ScreenSize()
    cx = 0
    cy = uh / 2 - BH / 2 - 60
  end
  SetPos(cx, cy, false)
end

-- 全清：客户端没有「一键清空所有标记」的接口（1.12 的标记挂在“单位”上，
-- 只能 SetRaidTarget(unit, 0) 逐个清），这里把所有能引用到的单位过一遍，
-- 只对真带标记的单位发清除。
local CLEAR_UNITS = { "target", "focus", "mouseover", "pet", "pettarget", "targettarget" }

local function ClearUnitList()
  local out = {}
  local i
  for i = 1, #CLEAR_UNITS do out[i] = CLEAR_UNITS[i] end
  for i = 1, 4 do
    out[#out + 1] = "party" .. i
    out[#out + 1] = "partypet" .. i
  end
  for i = 1, 40 do
    out[#out + 1] = "raid" .. i
    out[#out + 1] = "raidpet" .. i
  end
  return out
end

function U.MarkClearAll()
  if type(SetRaidTarget) ~= "function" then return end
  if not CanMark() then MarkDenied() return end
  local units = ClearUnitList()
  local seen, cleared, failed = {}, 0, 0
  local i
  for i = 1, #units do
    local u = units[i]
    local oke, ex = pcall(UnitExists, u)
    if oke and ex then
      local key = u
      if type(UnitName) == "function" then
        local okn, nm = pcall(UnitName, u)
        if okn and type(nm) == "string" and nm ~= "" then key = nm end
      end
      if not seen[key] then
        seen[key] = true
        local oki, idx = pcall(GetRaidTargetIndex, u)
        if oki and (tonumber(idx) or 0) > 0 then
          local okc = pcall(SetRaidTarget, u, 0)
          if okc then cleared = cleared + 1 else failed = failed + 1 end
        end
      end
    end
  end
  U.markLast = -1
  pcall(Paint)
  if cleared == 0 and failed == 0 then
    Say(U.L("没有找到带标记的单位（标记可能挂在不在队伍里的怪身上，点它一下再按清）"))
  else
    Say(U.L("已清除 ") .. tostring(cleared) .. U.L(" 处标记") ..
      (failed > 0 and ("，" .. tostring(failed) .. U.L(" 处清不掉")) or ""))
  end
end

-- 建条
local function TextBtn(parent, name, text, x, w, fn)
  local b = CreateFrame("Button", name, parent)
  b:SetWidth(w)
  b:SetHeight(BH)
  b:SetPoint("LEFT", parent, "LEFT", x, 0)
  -- 不加方框底：条本身是圆角，方框角会戳到圆角外面
  local t = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  t:SetPoint("CENTER", b, "CENTER", 0, 0)
  t:SetText(text)
  b.lbl = t
  b:SetScript("OnClick", function()
    if U.move then return end
    Feedback(b)
    fn()
  end)
  return b
end

-- 圆角背景：tex/roundbar.tga 是一张 128x128 的圆角矩形（圆角 22，2px 边），
-- 用 9 宫格切片铺开，四角不拉伸，中间随意缩放。
local ROUND_TEX = TEX .. "roundbar"
local ROUND_SZ, ROUND_CAP = 64, 14

local function RoundBg(f, cap)
  local sz = ROUND_SZ
  local pieces = {}
  local function piece(l, r, t, b)
    local x = f:CreateTexture(nil, "BACKGROUND")
    x:SetTexture(ROUND_TEX)
    -- SetTexture 会重置 SetTexCoord，所以顺序不能反
    if x.SetTexCoord then pcall(x.SetTexCoord, x, l / sz, r / sz, t / sz, b / sz) end
    pieces[#pieces + 1] = x
    return x
  end
  local tl = piece(0, cap, 0, cap)
  local tr = piece(sz - cap, sz, 0, cap)
  local bl = piece(0, cap, sz - cap, sz)
  local br = piece(sz - cap, sz, sz - cap, sz)
  local top = piece(cap, sz - cap, 0, cap)
  local bot = piece(cap, sz - cap, sz - cap, sz)
  local left = piece(0, cap, cap, sz - cap)
  local right = piece(sz - cap, sz, cap, sz - cap)
  local mid = piece(cap, sz - cap, cap, sz - cap)

  local function layout(c)
    c = c or cap
    if c < 6 then c = 6 end
    local function setc(x, l, r, t, b)
      if x.SetTexCoord then pcall(x.SetTexCoord, x, l / sz, r / sz, t / sz, b / sz) end
    end
    setc(tl, 0, c, 0, c);                 setc(tr, sz - c, sz, 0, c)
    setc(bl, 0, c, sz - c, sz);           setc(br, sz - c, sz, sz - c, sz)
    setc(top, c, sz - c, 0, c);           setc(bot, c, sz - c, sz - c, sz)
    setc(left, 0, c, c, sz - c);          setc(right, sz - c, sz, c, sz - c)
    setc(mid, c, sz - c, c, sz - c)

    if tl.SetPoint then tl:ClearAllPoints(); tl:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0) end
    tl:SetWidth(c); tl:SetHeight(c)
    tr:ClearAllPoints(); tr:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, 0); tr:SetWidth(c); tr:SetHeight(c)
    bl:ClearAllPoints(); bl:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 0, 0); bl:SetWidth(c); bl:SetHeight(c)
    br:ClearAllPoints(); br:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0); br:SetWidth(c); br:SetHeight(c)

    top:ClearAllPoints()
    top:SetPoint("TOPLEFT", f, "TOPLEFT", c, 0)
    top:SetPoint("TOPRIGHT", f, "TOPRIGHT", -c, 0)
    top:SetHeight(c)
    bot:ClearAllPoints()
    bot:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", c, 0)
    bot:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -c, 0)
    bot:SetHeight(c)

    left:ClearAllPoints()
    left:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -c)
    left:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 0, c)
    left:SetWidth(c)
    right:ClearAllPoints()
    right:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, -c)
    right:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, c)
    right:SetWidth(c)

    mid:ClearAllPoints()
    mid:SetPoint("TOPLEFT", f, "TOPLEFT", c, -c)
    mid:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -c, c)
  end
  layout(cap)
  f.roundBg = { tl = tl, tr = tr, bl = bl, br = br, top = top, bot = bot,
                left = left, right = right, mid = mid, layout = layout, pieces = pieces }
  return f.roundBg
end
U.RoundBarBg = RoundBg

-- 文字跟着缩放
local function ScaleFont(fs, sc)
  if not fs or not fs.GetFont then return end
  local base = fs.__uupFontBase
  if not base then
    local ok, path, size, flags = pcall(fs.GetFont, fs)
    if not ok or not path then return end
    base = { path = path, size = tonumber(size) or 12, flags = flags }
    fs.__uupFontBase = base
  end
  local szs = math.floor(base.size * sc + 0.5)
  if szs < 6 then szs = 6 end
  pcall(fs.SetFont, fs, base.path, szs, base.flags or "")
end

local function Build()
  if bar then return bar end
  STEP, BW, BH = MarkDims()
  bar = CreateFrame("Frame", "UplusMarks", UIParent)
  bar:SetHeight(BH + 10)
  if bar.SetFrameStrata then bar:SetFrameStrata("MEDIUM") end
  -- 方角 backdrop 换成贴图圆角（客户端没有圆角边框接口）
  local sc0 = MarkScale()
  RoundBg(bar, math.min(20, math.floor((BH + 10) / 3)))

  local i
  for i = 1, N do
    local b = CreateFrame("Button", "UplusMarkBtn" .. i, bar)
    b:SetWidth(BW)
    b:SetHeight(BH)
    b:SetPoint("LEFT", bar, "LEFT", 2 + (i - 1) * STEP, 0)
    if U.RoundButtonChrome then U.RoundButtonChrome(b, 2) end
    local t = b:CreateTexture(nil, "ARTWORK")
    local iconInset = 2 + math.max(2, (U.RoundInset and U.RoundInset(BW)) or 2)
    t:SetPoint("TOPLEFT", b, "TOPLEFT", iconInset, -iconInset)
    t:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -iconInset, iconInset)
    t:SetTexture(TEX .. "mark" .. i)
    -- SetTexture 会重置 SetTexCoord，这里补回来（贴图本身是整张）
    if t.SetTexCoord then pcall(t.SetTexCoord, t, 0, 1, 0, 1) end
    local hl = b:CreateTexture(nil, "OVERLAY")
    hl:SetAllPoints(b)
    hl:SetTexture(HL)
    if hl.SetBlendMode then pcall(hl.SetBlendMode, hl, "ADD") end
    hl:Hide()
    b.hl = hl
    local mi = i
    b:SetScript("OnClick", function()
      if U.move then return end
      Feedback(b)
      local cur, has = TargetIndex()
      if not has then return end
      if not CanMark() then MarkDenied() return end
      if cur == mi then
        if type(SetRaidTarget) == "function" then pcall(SetRaidTarget, "target", 0) end
      else
        if type(SetRaidTarget) == "function" then pcall(SetRaidTarget, "target", mi) end
      end
      U.markLast = -1
      Paint()
    end)
    markBtns[i] = b
  end

  -- 「清」和「全清」成对：同宽同配色（红字=清除类动作）
  local clrW = math.floor(52 * MarkScale() + 0.5)
  local clr = TextBtn(bar, "UplusMarkClear", U.L("|cffff5555清|r"), 2 + N * STEP, clrW, function()
    local _, has = TargetIndex()
    if not has then return end
    if not CanMark() then MarkDenied() return end
    if type(SetRaidTarget) == "function" then pcall(SetRaidTarget, "target", 0) end
    U.markLast = -1
    Paint()
  end)

  if U.RoundButtonChrome then U.RoundButtonChrome(clr, 2) end
  ScaleFont(clr.lbl, MarkScale())
  -- 「全清」按钮已按用户要求去掉（U.MarkClearAll 留着，可用 /uup mclear 触发）
  bar:SetWidth(2 + N * STEP + clrW + 6)

  -- 不再有把手：整条盖一层透明拖动层
  handle = CreateFrame("Button", "UplusMarkHandle", bar)
  pcall(handle.SetAllPoints, handle, bar)
  if handle.SetFrameStrata then pcall(handle.SetFrameStrata, handle, "HIGH") end
  if handle.SetFrameLevel then
    local lv = tonumber(bar:GetFrameLevel()) or 1
    pcall(handle.SetFrameLevel, handle, lv + 40)
  end
  U.MakeCenterDrag(bar, handle, GetPos, SetPos)
  handle:Hide()
  moveHandle = handle
  return bar
end

-- 改缩放后重排：图标尺寸/步距、条宽高、圆角、字号一起变
function U.MarksRescale()
  if not bar then return end
  STEP, BW, BH = MarkDims()
  local sc = MarkScale()
  local clrW = math.floor(52 * sc + 0.5)
  bar:SetHeight(BH + 10)
  bar:SetWidth(2 + N * STEP + clrW + 6)
  if bar.roundBg and bar.roundBg.layout then
    bar.roundBg.layout(math.min(20, math.floor((BH + 10) / 3)))
  end
  local i
  for i = 1, N do
    local b = markBtns[i]
    if b then
      b:SetWidth(BW)
      b:SetHeight(BH)
      b:ClearAllPoints()
      b:SetPoint("LEFT", bar, "LEFT", 2 + (i - 1) * STEP, 0)
    end
  end
  local clr = U.G("UplusMarkClear")
  if clr then
    clr:SetWidth(clrW)
    clr:ClearAllPoints()
    clr:SetPoint("LEFT", bar, "LEFT", 2 + N * STEP, 0)
    clr:SetHeight(BH)
    ScaleFont(clr.lbl, sc)
  end
  if ApplyPos then pcall(ApplyPos) end
  pcall(Paint)
end

function U.ApplyMarks()
  if U.DB.marks == false then
    if bar then bar:Hide() end
    return
  end
  Build()
  bar:Show()
  ApplyPos()
  Paint()
  if handle then
    if U.move then handle:Show() else handle:Hide() end
  end
end

function U.MarksToggle()
  U.DB.marks = (U.DB.marks == false) and true or false
  if U.Save then U.Save() end
  ApplyPos()
  U.ApplyMarks()
  Say(U.DB.marks and U.L("标记栏：开") or U.L("标记栏：关"))
end

function U.MarksMoveChanged()
  if handle then
    if U.move and U.DB.marks ~= false then handle:Show() else handle:Hide() end
  end
end

U.On("PLAYER_ENTERING_WORLD", function()
  U.Defer("marks", function() pcall(U.ApplyMarks) end)
end)
U.On("GROUP_ROSTER_UPDATE", function() pcall(Paint) end)

-- 轮询：标记高亮、淡出
U.TickEvery("marks", 0.1, function()
  if not bar or not bar:IsShown() then return end
  FadeStep()
  Paint()
end)
