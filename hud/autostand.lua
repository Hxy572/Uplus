-- 自动站立
--
-- 喝水/坐着时施法，客户端会以「必须站立」拒绝（SPELL_FAILED_NOT_STANDING）。
-- 这里听到这条错误就帮玩家起身；如果被拒的正是我们自己发出去的那一下，
-- 0.35 秒后自动重放一次。
--
-- 注意：SitOrStand 是个开关，人已经站着时再按会坐下，所以必须防重按：
--   * 同一次出手刚因它起身过（0.8 秒内），再来同一条错误绝不再按
--   * 1.2 秒内连续的同一条错误只按一次
Uplus = Uplus or {}
local U = Uplus

local FRESH, RETRY_GAP, QUIET = 0.8, 0.35, 1.2

local note            -- 我们自己的出手记录 { id, slot, name, at }
local noteId = 0
local stoodFor        -- 刚为哪一次出手起过身
local lastAt          -- 上次起身时间
local pend            -- 待重放 { slot }
local acc, lastT
local lastLine
local counts = { stands = 0, hits = 0, replays = 0, quiet = 0, bounces = 0 }

local function Now()
  return (type(GetTime) == "function") and (tonumber(GetTime()) or 0) or 0
end

local function Enabled()
  return U.DB and U.DB.autoStand ~= false
end

local function Want()
  local s = rawget(_G, "SPELL_FAILED_NOT_STANDING")
  if type(s) == "string" and s ~= "" then return s end
  return nil
end

local function StandUp()
  if type(SitOrStand) == "function" then
    local ok = pcall(SitOrStand)
    if ok then return true, U.L("直接") end
  end
  if type(RunScript) == "function" then
    local ok = pcall(RunScript, "SitOrStand()")
    if ok then return true, "RunScript" end
  end
  return false, U.L("没有 SitOrStand / RunScript")
end

-- 别的模块在出手前记一笔，被拒时才知道该不该重放
function U.AutoStandNote(slot, name)
  noteId = noteId + 1
  note = { id = noteId, slot = slot, name = name, at = Now() }
  return noteId
end

function U.AutoStandEnabled() return Enabled() end

function U.AutoStandSet(on)
  on = on and true or false
  local function apply(v)
    U.DB.autoStand = v and true or false
    if U.Save then pcall(U.Save) end
  end
  if type(U.EHConflictGuard) == "function" then
    return U.EHConflictGuard("autoStand", on, apply)
  end
  apply(on)
  return on
end

local function HandleErr(msg)
  if not Enabled() then return end
  if type(msg) ~= "string" or msg == "" then return end
  local want = Want()
  if not want then return end
  if not (msg == want or string.find(msg, want, 1, true)) then return end

  counts.hits = counts.hits + 1
  local now = Now()

  -- 这次错误就是我们刚为它起过身的那一下：不能再按，否则又坐回去
  if note and stoodFor ~= nil and note.id == stoodFor and (now - note.at) <= FRESH then
    counts.bounces = counts.bounces + 1
    lastLine = U.L("本次出手已起身过 => 不再动手")
    return
  end
  if lastAt and (now - lastAt) < QUIET then
    counts.quiet = counts.quiet + 1
    lastLine = U.L("静默窗口 => 不动手")
    return
  end

  local ok, how = StandUp()
  if not ok then
    lastLine = U.L("起身失败：") .. tostring(how)
    if U.Say then U.Say(U.L("自动站立失败：") .. tostring(how)) end
    return
  end
  counts.stands = counts.stands + 1
  lastAt = now
  if note and (now - note.at) <= FRESH then
    stoodFor = note.id
    if note.slot then
      pend = { slot = note.slot }
      acc, lastT = 0, now
    end
    lastLine = string.format(U.L("起身（%s）+ 排重放 %s 号出手"), tostring(how), tostring(note.slot))
  else
    lastLine = string.format(U.L("起身（%s）"), tostring(how))
  end
end

do
  local ev = CreateFrame("Frame")
  pcall(ev.RegisterEvent, ev, "UI_ERROR_MESSAGE")
  ev:SetScript("OnEvent", function()
    -- 这个客户端回调不传参：消息文本在全局 arg1（有时落 arg2）
    local msg = rawget(_G, "arg1")
    if type(msg) ~= "string" then msg = rawget(_G, "arg2") end
    HandleErr(msg)
  end)
  U.AutoStandFrame = ev
end

-- 重放：等 RETRY_GAP 秒再打一次
U.Tick(function()
  if not pend then return end
  local now = Now()
  local dt = lastT and (now - lastT) or 0.05
  lastT = now
  if not (dt > 0) then dt = 0.05 elseif dt > 1 then dt = 0.05 end
  acc = (acc or 0) + dt
  if acc < RETRY_GAP then return end
  local p = pend
  pend = nil
  acc = 0
  if p and p.slot and type(UseAction) == "function" then
    pcall(UseAction, p.slot)
    counts.replays = counts.replays + 1
    lastLine = string.format(U.L("重放 UseAction(%d)"), p.slot)
  end
end)

function U.AutoStandStatus()
  local want = Want()
  U.Say(string.format(U.L("自动站立=%s 起身=%d 命中=%d 重放=%d 静默=%d 弹回=%d"),
    Enabled() and U.L("开") or U.L("关"), counts.stands, counts.hits, counts.replays,
    counts.quiet, counts.bounces))
  U.Say(string.format(U.L("SitOrStand=%s RunScript=%s 必须站立文案=%s"),
    tostring(type(SitOrStand) == "function"), tostring(type(RunScript) == "function"),
    want and (U.L("有（") .. want .. "）") or U.L("读不到")))
  if lastLine then U.Say(U.L("最近：") .. lastLine) end
end
