-- Uplus 曜金暗面样式：圆角边框、面板底材、按钮质感材质。
Uplus = Uplus or {}
local U = Uplus

U.UIAssets = U.UIAssets or {
  fill = "Interface\\AddOns\\Uplus\\tex\\ui_fill",
  edge = "Interface\\AddOns\\Uplus\\tex\\ui_edge",
  button = "Interface\\AddOns\\Uplus\\tex\\ui_button",
  barEdge = "Interface\\AddOns\\Uplus\\tex\\ui_bar_edge",
}

local function SetPiece(piece, frame, col, row, cut)
  if row == 1 then
    if col == 1 then
      piece:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
      piece:SetWidth(cut)
      piece:SetHeight(cut)
    elseif col == 2 then
      piece:SetPoint("TOPLEFT", frame, "TOPLEFT", cut, 0)
      piece:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -cut, 0)
      piece:SetHeight(cut)
    else
      piece:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, 0)
      piece:SetWidth(cut)
      piece:SetHeight(cut)
    end
  elseif row == 2 then
    if col == 1 then
      piece:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -cut)
      piece:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, cut)
      piece:SetWidth(cut)
    elseif col == 2 then
      piece:SetPoint("TOPLEFT", frame, "TOPLEFT", cut, -cut)
      piece:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -cut, cut)
    else
      piece:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, -cut)
      piece:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, cut)
      piece:SetWidth(cut)
    end
  else
    if col == 1 then
      piece:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, 0)
      piece:SetWidth(cut)
      piece:SetHeight(cut)
    elseif col == 2 then
      piece:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", cut, 0)
      piece:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -cut, 0)
      piece:SetHeight(cut)
    else
      piece:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
      piece:SetWidth(cut)
      piece:SetHeight(cut)
    end
  end
end

local function NewGroup(frame, pieces)
  local g = { pieces = pieces, shown = true }
  function g:SetColor(r, gr, b, a)
    local i
    for i = 1, #self.pieces do
      pcall(self.pieces[i].SetVertexColor, self.pieces[i], r, gr, b, a or 1)
    end
  end
  function g:Show()
    self.shown = true
    local i
    for i = 1, #self.pieces do pcall(self.pieces[i].Show, self.pieces[i]) end
  end
  function g:Hide()
    self.shown = false
    local i
    for i = 1, #self.pieces do pcall(self.pieces[i].Hide, self.pieces[i]) end
  end
  return g
end

local function NineSlice(frame, asset, cut, size, layer)
  if not frame then return nil end
  local xs = { 0, cut / size, (size - cut) / size, 1 }
  local ys = { 0, cut / size, (size - cut) / size, 1 }
  local pieces = {}
  local row, col
  for row = 1, 3 do
    for col = 1, 3 do
      local piece = frame:CreateTexture(nil, layer or "BACKGROUND")
      piece:SetTexture(asset)
      piece:SetTexCoord(xs[col], xs[col + 1], ys[row], ys[row + 1])
      SetPiece(piece, frame, col, row, cut)
      pieces[#pieces + 1] = piece
    end
  end
  return NewGroup(frame, pieces)
end

local function ThreeSlice(frame, asset, cap, size, layer)
  if not frame then return nil end
  local left = frame:CreateTexture(nil, layer or "BACKGROUND")
  left:SetTexture(asset)
  left:SetTexCoord(0, cap / size, 0, 1)
  left:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
  left:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, 0)
  left:SetWidth(cap)

  local mid = frame:CreateTexture(nil, layer or "BACKGROUND")
  mid:SetTexture(asset)
  mid:SetTexCoord(cap / size, 1 - cap / size, 0, 1)
  mid:SetPoint("TOPLEFT", frame, "TOPLEFT", cap, 0)
  mid:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -cap, 0)

  local right = frame:CreateTexture(nil, layer or "BACKGROUND")
  right:SetTexture(asset)
  right:SetTexCoord(1 - cap / size, 1, 0, 1)
  right:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, 0)
  right:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
  right:SetWidth(cap)
  return NewGroup(frame, { left, mid, right })
end

function U.RoundEdge(frame, edgeSize)
  if not frame then return nil end
  if frame.SetBackdrop then pcall(frame.SetBackdrop, frame, nil) end
  local edge = NineSlice(frame, U.UIAssets.edge, 20, 80, "BORDER")
  frame.__uupEdge = edge
  local old = frame.SetBackdropBorderColor
  frame.SetBackdropBorderColor = function(self, r, g, b, a)
    if type(r) == "number" then edge:SetColor(r, g, b, a or 1) end
    if old then pcall(old, self, r, g, b, a) end
  end
  return edge
end

-- 9 宫格面板底材，白色贴图由顶点色染成暗色。
function U.RoundFill(frame, layer)
  return NineSlice(frame, U.UIAssets.fill, 20, 80, layer or "BACKGROUND")
end

-- 三段式按钮材质，左右圆角固定，中间拉伸。
function U.ButtonMaterial(frame, layer)
  return ThreeSlice(frame, U.UIAssets.button, 12, 64, layer or "BACKGROUND")
end

-- 给按钮套圆角边框和材质底，同时接管原有 SetBackdropColor 状态调用。
-- 聊天栏/标记栏统一按钮样式：圆角底 + 缩进一圈的圆角边框。
function U.RoundButtonChrome(button, inset)
  if not button then return nil end
  inset = tonumber(inset) or 2
  local fill = button:CreateTexture(nil, "BACKGROUND")
  fill:SetTexture("Interface\\AddOns\\Uplus\\tex\\btn_round_fill")
  fill:SetAllPoints(button)
  local border = button:CreateTexture(nil, "OVERLAY")
  border:SetTexture("Interface\\AddOns\\Uplus\\tex\\btn_round")
  border:SetPoint("TOPLEFT", button, "TOPLEFT", inset, -inset)
  border:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", -inset, inset)
  button.__roundFill = fill
  button.__roundBorder = border
  return fill, border
end

function U.StyleButton(button, edgeSize)
  if not button then return nil end
  if button.__uupFill then return button.__uupFill end
  if button.SetBackdrop then pcall(button.SetBackdrop, button, nil) end
  local fill = U.ButtonMaterial(button)
  local edge = ThreeSlice(button, U.UIAssets.barEdge, 12, 64, "BORDER")
  fill:SetColor(0.11, 0.11, 0.13, 0.96)
  button.__uupFill = fill
  button.__uupEdge = edge
  local oldFill, oldBorder = button.SetBackdropColor, button.SetBackdropBorderColor
  button.SetBackdropColor = function(self, r, g, b, a)
    if type(r) == "number" then
      fill:SetColor(r, g, b, a or 1)
    end
    if oldFill then pcall(oldFill, self, r, g, b, a) end
  end
  button.SetBackdropBorderColor = function(self, r, g, b, a)
    if type(r) == "number" then edge:SetColor(r, g, b, a or 1) end
    if oldBorder then pcall(oldBorder, self, r, g, b, a) end
  end
  return fill
end
