-- 自动确认「拾取该物品将与你绑定」
--
-- 客户端拾取绑定了灵魂绑定的物品时会弹静态弹窗问一句，人不在看着就会卡住拾取。
-- 这里只干一件事：弹窗里出现「绑定」字样就替玩家点确定，别的一律不碰。
--
-- 实现方式：不钩 StaticPopup_Show（有些客户端/别的插件绕过它直接弹），
-- 改用 0.25 秒一次的轻量看门狗，只看 StaticPopup1..4 是否显示中，
-- 显示中才去读文字，绝大多数时间是空转。
--
-- /uup autobind      开/关（默认开）

local U = Uplus
if not U then return end

local on = true
local lastClick = 0      -- 防止同一个弹窗连点

local function nowTime()
  if type(GetTime) ~= "function" then return 0 end
  local ok, v = pcall(GetTime)
  return (ok and tonumber(v)) or 0
end

local function NameOf(f)
  local ok, n = pcall(U.Method(f, "GetName"), f)
  if ok and type(n) == "string" then return n end
  return nil
end

-- 弹窗正文：客户端把文字放在 <名字>Text / <名字>Text2，也有直接挂在 frame.text 上的
local function TextOf(frame)
  if type(frame) ~= "table" then return nil end
  local cands = {}
  local name = NameOf(frame)
  if name then
    cands[1] = _G[name .. "Text"]
    cands[2] = _G[name .. "Text2"]
  end
  if frame.text then cands[#cands + 1] = frame.text end
  local i
  for i = 1, #cands do
    local t = cands[i]
    if type(t) == "table" and type(t.GetText) == "function" then
      local ok, txt = pcall(t.GetText, t)
      if ok and type(txt) == "string" and txt ~= "" then return txt end
    end
  end
  return nil
end

local function Say(t)
  if U.Say then U.Say(t) end
end

-- 点「确定」：优先客户端的 StaticPopup_OnClick，退一步直接点按钮
local function Accept(frame)
  if type(frame) ~= "table" then return false end
  if type(StaticPopup_OnClick) == "function" then
    local ok = pcall(StaticPopup_OnClick, frame, 1)
    if ok then return true end
  end
  local name = NameOf(frame)
  local btn = name and _G[name .. "Button1"] or nil
  if type(btn) == "table" and type(btn.Click) == "function" then
    local ok = pcall(btn.Click, btn)
    if ok then return true end
  end
  if type(frame.OnAccept) == "function" then
    local ok = pcall(frame.OnAccept, frame)
    if ok then return true end
  end
  return false
end

local function IsBind(txt)
  if type(txt) ~= "string" then return false end
  return string.find(txt, U.L("绑定"), 1, true) ~= nil
end

-- 扫一遍可见的静态弹窗，碰到绑定提示就确认
function U.BindConfirmOnce()
  if not on then return 0 end
  local now = nowTime()
  if lastClick > 0 and now - lastClick < 0.5 then return 0 end
  local n = 0
  local i
  for i = 1, 4 do
    local f = _G["StaticPopup" .. i]
    if type(f) == "table" then
      local ok, shown = pcall(U.Method(f, "IsShown"), f)
      if ok and shown and IsBind(TextOf(f)) then
        if Accept(f) then
          n = n + 1
          lastClick = now
          Say(U.L("已自动确认绑定提示"))
          break
        end
      end
    end
  end
  return n
end

function U.BindConfirmSet(v)
  on = (v == nil) and (not on) or (v and true or false)
  if U.DB then
    U.DB.autoBind = on
    if U.Save then pcall(U.Save) end
  end
  Say(U.L("绑定确认自动点确定：") .. (on and U.L("开") or U.L("关")))
  return on
end

if U.DB and U.DB.autoBind == false then on = false end

U.TickEvery("bindconfirm", 0.25, function() pcall(U.BindConfirmOnce) end)
