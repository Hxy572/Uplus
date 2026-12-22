-- Uplus / EvalHelp 重复功能检测与“选一个开启”弹窗
--
-- 只读 EH 的配置判断它有没有开同名功能；玩家在弹窗里选了“开启 Uplus 的”之后，
-- 才会调用 EH 自己的关闭接口把 EH 那一侧关掉。平时 Uplus 不写 EH 配置。
Uplus = Uplus or {}
local U = Uplus

local SPECS = {
  debuff = {
    uplus = U.L("目标 debuff 计时"),
    eh = U.L("目标 debuff 计时"),
    why = U.L("两边会各显示一份目标 debuff 计时。"),
  },
  autoStand = {
    uplus = U.L("自动站立"),
    eh = U.L("自动站立"),
    why = U.L("两边都会响应“必须站立”错误，可能连续起身/坐下。"),
  },
  dismount = {
    uplus = U.L("上马/下马助手"),
    eh = U.L("上马/下马助手"),
    why = U.L("两边会各显示一个上马按钮，并可能重复触发自动下马。"),
  },
}

local function G(name)
  local v = rawget(_G, name)
  if type(v) ~= "function" and type(U.GetGlobal) == "function" then
    local ok, w = pcall(U.GetGlobal, name)
    if ok then v = w end
  end
  return v
end

function U.EHConfig()
  local c = G("EVAL_HELP_CONFIG")
  if type(c) ~= "table" and type(U.GetGlobal) == "function" then
    local ok, v = pcall(U.GetGlobal, "EVAL_HELP_CONFIG")
    if ok then c = v end
  end
  return (type(c) == "table") and c or nil
end

-- EH 是否已加载。装了 EH 时 Uplus 不再显示自己的聊天职业色/等级前缀。
function U.EHInstalled()
  local f = rawget(_G, "IsAddOnLoaded")
  if type(f) ~= "function" and type(U.GetGlobal) == "function" then
    local ok, v = pcall(U.GetGlobal, "IsAddOnLoaded")
    if ok then f = v end
  end
  if type(f) == "function" then
    local ok, on = pcall(f, "EvalHelp")
    if ok and on then return true end
  end
  local markers = { "EVAL_HELP_CONFIG", "EVAL_TB_CFG", "EVAL_WAR_ENSURE_PROFILES", "EVAL_TB_CHATCOLOR_ON" }
  local i
  for i = 1, #markers do
    if rawget(_G, markers[i]) ~= nil then return true end
  end
  return false
end

local function EHTb(eh)
  if type(eh) ~= "table" then return nil end
  if type(eh.tb) ~= "table" then eh.tb = {} end
  return eh.tb
end

function U.EHFeatureOn(id)
  local eh = U.EHConfig()
  if not eh then return false end
  local tb = EHTb(eh)
  if id == "debuff" then
    if type(eh.dtOn) == "boolean" then return eh.dtOn end
    if tb.debuffTimer ~= nil then return tb.debuffTimer == true end
    return false
  elseif id == "autoStand" then
    return tb.autoStand == true
  elseif id == "dismount" then
    return tb.dismount == true
  end
  return false
end

function U.EHDisableFeature(id)
  local eh = U.EHConfig()
  if not eh then return false end
  local tb = EHTb(eh)
  if id == "debuff" then
    eh.dtOn = false
    tb.debuffTimer = false
    local f = G("EVAL_DT_SET")
    if type(f) == "function" then pcall(f, false) end
  elseif id == "autoStand" then
    tb.autoStand = false
    local f = G("EVAL_STAND_SET")
    if type(f) == "function" then pcall(f, false) end
  elseif id == "dismount" then
    tb.dismount = false
    local f = G("EVAL_DH_RESTORE")
    if type(f) == "function" then pcall(f) end
  else
    return false
  end
  if U.Save then pcall(U.Save) end
  return true
end

local function FontPath()
  local f = GameFontNormal
  if f and type(f.GetFont) == "function" then
    local ok, path = pcall(f.GetFont, f)
    if ok and type(path) == "string" and path ~= "" then return path end
  end
  return "Fonts\\FZLBJW.TTF"
end

local dlg
local function SkinButton(btn, text)
  local bg = btn:CreateTexture(nil, "BACKGROUND")
  pcall(bg.SetAllPoints, bg, btn)
  pcall(bg.SetTexture, bg, 0.20, 0.17, 0.12, 0.95)
  local edge = btn:CreateTexture(nil, "BORDER")
  pcall(edge.SetAllPoints, edge, btn)
  pcall(edge.SetTexture, edge, 0.85, 0.70, 0.35, 0.55)
  local fs = btn:CreateFontString(nil, "OVERLAY")
  pcall(fs.SetFont, fs, FontPath(), 14, "")
  pcall(fs.SetPoint, fs, "CENTER", btn, "CENTER", 0, 0)
  pcall(fs.SetText, fs, text or "")
  pcall(btn.SetFontString, btn, fs)
  return fs
end

local function MakeDialog()
  if dlg then return dlg end
  local c = CreateFrame("Frame", "UplusEHConflict", UIParent)
  c:SetWidth(380)
  c:SetHeight(176)
  pcall(c.SetFrameStrata, c, "FULLSCREEN_DIALOG")
  pcall(c.SetFrameLevel, c, 300)
  pcall(c.EnableMouse, c, true)
  pcall(c.SetPoint, c, "CENTER", UIParent, "CENTER", 0, 30)
  if type(c.SetBackdrop) == "function" then
    pcall(c.SetBackdrop, c, {
      bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
      edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
      tile = true, tileSize = 16, edgeSize = 12,
      insets = { left = 4, right = 4, top = 4, bottom = 4 },
    })
    pcall(c.SetBackdropColor, c, 0.04, 0.04, 0.06, 0.97)
    pcall(c.SetBackdropBorderColor, c, 0.28, 0.24, 0.16, 1)
  else
    local bg = c:CreateTexture(nil, "BACKGROUND")
    pcall(bg.SetAllPoints, bg, c)
    pcall(bg.SetTexture, bg, 0.04, 0.04, 0.06, 0.97)
  end

  local title = c:CreateFontString(nil, "OVERLAY")
  pcall(title.SetFont, title, FontPath(), 16, "")
  pcall(title.SetPoint, title, "TOP", c, "TOP", 0, -16)
  pcall(title.SetTextColor, title, 0.85, 0.70, 0.35)
  c.title = title

  local body = c:CreateFontString(nil, "OVERLAY")
  pcall(body.SetFont, body, FontPath(), 13, "")
  pcall(body.SetPoint, body, "TOPLEFT", c, "TOPLEFT", 20, -48)
  pcall(body.SetWidth, body, 340)
  pcall(body.SetJustifyH, body, "LEFT")
  pcall(body.SetTextColor, body, 0.95, 0.95, 0.95)
  c.body = body

  local useU = CreateFrame("Button", nil, c)
  useU:SetWidth(166) useU:SetHeight(30)
  pcall(useU.SetPoint, useU, "BOTTOMLEFT", c, "BOTTOMLEFT", 18, 16)
  useU.__fs = SkinButton(useU, "")
  local useE = CreateFrame("Button", nil, c)
  useE:SetWidth(166) useE:SetHeight(30)
  pcall(useE.SetPoint, useE, "BOTTOMRIGHT", c, "BOTTOMRIGHT", -18, 16)
  useE.__fs = SkinButton(useE, "")
  c.useU, c.useE = useU, useE

  local function Finish(fn)
    local call = c.onPick
    c.onPick = nil
    pcall(c.Hide, c)
    if call then pcall(call, fn) end
  end
  useU:SetScript("OnClick", function() Finish("uplus") end)
  useE:SetScript("OnClick", function() Finish("eh") end)

  c:Hide()
  dlg = c
  return c
end

function U.EHConflictPrompt(id, onUseUplus, onUseEvalHelp)
  local spec = SPECS[id]
  if not spec then return false end
  local c = MakeDialog()
  c.title:SetText(U.L("检测到 EvalHelp 已开启「") .. spec.eh .. "」")
  c.body:SetText(spec.why .. U.L("\n请选择要开启哪一个："))
  if c.useU.__fs then c.useU.__fs:SetText(U.L("开启 Uplus 的")) end
  if c.useE.__fs then c.useE.__fs:SetText(U.L("保留 EvalHelp 的")) end
  c.onPick = function(who)
    if who == "uplus" then
      U.EHDisableFeature(id)
      if U.Say then U.Say(U.L("已关闭 EvalHelp 的「") .. spec.eh .. U.L("」，开启 Uplus 的「") .. spec.uplus .. "」。") end
      if type(onUseUplus) == "function" then pcall(onUseUplus) end
    else
      if U.Say then U.Say(U.L("保留 EvalHelp 的「") .. spec.eh .. U.L("」，Uplus 的「") .. spec.uplus .. U.L("」保持关闭。")) end
      if type(onUseEvalHelp) == "function" then pcall(onUseEvalHelp) end
    end
  end
  pcall(c.Show, c)
  return true
end

-- 打开某个 Uplus 功能时走这里：EH 的同类功能开着就弹窗让玩家选一个。
function U.EHConflictGuard(id, on, apply)
  on = on and true or false
  if not on then
    if apply then pcall(apply, false) end
    return false
  end
  if U.EHFeatureOn(id) then
    local function refresh()
      if type(U.RefreshPanel) == "function" then pcall(U.RefreshPanel) end
      if type(U.RefreshDTCfg) == "function" then pcall(U.RefreshDTCfg) end
    end
    U.EHConflictPrompt(id,
      function()
        if apply then pcall(apply, true) end
        refresh()
      end,
      function()
        if apply then pcall(apply, false) end
        refresh()
      end)
    return false
  end
  if apply then pcall(apply, true) end
  return true
end
