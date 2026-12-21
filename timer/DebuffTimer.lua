-- 方法读取缓存：Uplus 已加载就用它的缓存，否则退回直接读（这两个文件可能被单独加载）
local function MTH(o, n)
  local A = Uplus
  if A and A.Method then return A.Method(o, n) end
  return o and o[n]
end

-- Uplus 自己的计时器配置根（不碰 EvalHelp 的 EVAL_HELP_CONFIG）
local UPT = Uplus
if type(UPT) ~= "table" then UPT = {} end
if type(UPT.TimerCfg) ~= "table" then UPT.TimerCfg = {} end
local function cfgRootTable() return UPT.TimerCfg end

local TICK = 0.2
local SLOW_TICK = 0.5
local CAST_WIN = 2.0
local LEARN_MIN, LEARN_MAX = 3, 120
local MAX_SHOW = 20
local PEND_MAX = 8

local subs, pending, entries = {}, {}, {}

local entriesT, entriesF = {}, {}
local pendingT, pendingF = {}, {}
local lastTargetT, lastTargetF = nil, nil

local DT_CUR = "target"
local DT_TIPDEBUG, DT_OVDEBUG, DT_OVMAP
local lastTarget, stat = nil, { scans = 0, added = 0, learned = 0, paints = 0, maps = 0, ovPruned = 0, ovCreated = 0 }
local legs, built = nil, false
local overlays, overlayTxt = {}, {}
local anchored, anchorOK, fallbackSaid = nil, true, nil
local lastWhy, paintNoticed = 0, false
local sim = { stopAt = 0, n = 3 }
local mapAt = -1     -- 贴图映射的节流时间戳（声明必须在使用它的函数之前）
local lastTick, nextScan = 0, 0   -- 扫描节流；dtTick 用它，必须文件级声明
local tickOn = false              -- 状态查询会读它，同样要文件级
local dtC, dtBuild, dtHideBoth, dtSimList, dtOverlay, dtRebuild, texKey, dtRun, dtPurge

local function now() return (type(GetTime) == "function") and GetTime() or 0 end
-- 和增益监控窗一样的倒计时格式：<60 秒整数、>=60 秒 1m 这种缩写
local function fmtLeft(sec)
sec = tonumber(sec) or 0
if sec <= 0 then return "" end
if sec < 1 then return "1" end
sec = math.floor(sec + 0.5)
if sec >= 3600 then
local m = math.floor((sec % 3600) / 60)
if m == 0 then return string.format("%dh", math.floor(sec / 3600)) end
return string.format("%dh%02dm", math.floor(sec / 3600), m)
end
if sec >= 60 then return string.format("%dm", math.floor(sec / 60)) end
return tostring(sec)
end
local function cfgWar() local c = cfgRootTable() return type(c) == "table" and c.war or nil end
local function px(n)
if type(UP_UI_PX) == "function" then
local ok, v = pcall(UP_UI_PX, n)
if ok and type(v) == "number" and v > 0 then return v end
end
return n
end

local function L(k, d)
local v = (type(UP_L) == "function") and UP_L(k) or nil
return (type(v) == "string" and v ~= "" and v) or d or k
end
local function say(s) if type(UP_SAY) == "function" then pcall(UP_SAY, s) end end
local function fontPath()
if GameFontNormal and GameFontNormal.GetFont then
local ok, f = pcall(MTH(GameFontNormal, "GetFont"), GameFontNormal)
if ok and type(f) == "string" and f ~= "" then return f end
end
return "Fonts\\FRIZQT__.TTF"
end

local DEF_C = { n = 20, icon = 32, font = 11, cd = 1, anchor = 3, tf = 0, ox = 2, oy = 12, sp = 3, perRow = 5, dir = 1, noIcon = 0, onlyMine = 0 }
local function cfgRoot()
local c = cfgRootTable()
if type(c) ~= "table" then return nil end
if type(c.debuffCfg) ~= "table" then c.debuffCfg = {} end
return c.debuffCfg
end
dtC = function()
local c = cfgRoot()
if type(c) ~= "table" then return { n = DEF_C.n, icon = DEF_C.icon, font = DEF_C.font, cd = DEF_C.cd } end
if type(c.n) ~= "number" then c.n = DEF_C.n end
if type(c.icon) ~= "number" then c.icon = DEF_C.icon end
if type(c.font) ~= "number" then c.font = DEF_C.font end
if type(c.cd) ~= "number" then c.cd = DEF_C.cd end
if type(c.anchor) ~= "number" then c.anchor = DEF_C.anchor end
if type(c.noIcon) ~= "number" then c.noIcon = DEF_C.noIcon end
if type(c.onlyMine) ~= "number" then c.onlyMine = DEF_C.onlyMine end
if type(c.tf) ~= "number" then c.tf = DEF_C.tf end
if type(c.ox) ~= "number" then c.ox = DEF_C.ox end
if type(c.oy) ~= "number" then c.oy = DEF_C.oy end
if type(c.sp) ~= "number" then c.sp = DEF_C.sp end
if type(c.perRow) ~= "number" then c.perRow = DEF_C.perRow end
if type(c.dir) ~= "number" then c.dir = DEF_C.dir end
-- 锚点 4 选 1：1=目标姓名版下方 2=目标框体下方 3=屏幕中央 4=不显示
-- 默认改成「屏幕中央」，老存档一次性迁过来（之后用户在面板里改仍会保存）
if c.anchorRev ~= 4 then
c.anchor = 3
c.anchorRev = 4
end
if c.anchor < 1 or c.anchor > 4 then c.anchor = 3 end
-- 头像上数字默认关（老存档一次性关掉，之后用户在面板里改仍会保存）
if c.tfRev ~= 1 then c.tf = 0 c.tfRev = 1 end
return c
end
local function clampC(c)
c.n = math.max(1, math.min(MAX_SHOW, math.floor(c.n + 0.5)))
c.perRow = math.max(1, math.min(8, math.floor(c.perRow + 0.5)))
c.dir = (c.dir == 2) and 2 or 1
c.icon = math.max(32, math.min(64, math.floor(c.icon + 0.5)))
c.font = math.max(7, math.min(32, math.floor(c.font + 0.5)))
c.cd = (c.cd ~= 0) and 1 or 0
c.anchor = math.max(1, math.min(4, math.floor(c.anchor + 0.5)))
c.noIcon = math.max(0, math.min(1, math.floor(c.noIcon + 0.5)))
c.onlyMine = math.max(0, math.min(1, math.floor((tonumber(c.onlyMine) or 0) + 0.5)))
c.tf = (c.tf ~= 0) and 1 or 0
c.ox = math.max(-4000, math.min(4000, math.floor(c.ox + 0.5)))
c.oy = math.max(-4000, math.min(4000, math.floor(c.oy + 0.5)))
c.sp = math.max(0, math.min(16, math.floor(c.sp + 0.5)))
return c
end

local function dtTb()
if type(UP_TB_CFG) == "function" then
local ok, t = pcall(UP_TB_CFG)
if ok and type(t) == "table" then return t end
end
local c = cfgRootTable()
if type(c) ~= "table" then return nil end
if type(c.tb) ~= "table" then c.tb = {} end
return c.tb
end

function UP_DT_SRC()
local root = cfgRootTable()
if type(root) ~= "table" then return "\230\151\160\233\133\141\231\189\174\230\160\185" end
if type(root.dtOn) == "boolean" then return "dtOn=" .. tostring(root.dtOn) end
if type(root.tb) == "table" and root.tb.debuffTimer ~= nil then return "\232\180\166\229\143\183tb=" .. tostring(root.tb.debuffTimer) end
local okT, rt = pcall(function()
if type(UP_TB_CFG) == "function" then return UP_TB_CFG() end
end)
if okT and type(rt) == "table" and rt.debuffTimer ~= nil then return "\232\183\175\231\148\177\232\161\168=" .. tostring(rt.debuffTimer) end
return "\230\151\160\233\148\174\239\188\136\233\187\152\232\174\164\229\133\179\239\188\137"
end

function UP_DT_ENABLED()

local root = cfgRootTable()
if type(root) == "table" and type(root.dtOn) == "boolean" then return root.dtOn end
if type(root) == "table" and type(root.tb) == "table" and root.tb.debuffTimer ~= nil then
return (root.tb.debuffTimer == true)
end
local tb = dtTb()
if type(tb) ~= "table" then return false end
return (tb.debuffTimer == true)
end

function UP_DT_UNIT()

local o = rawget(_G, "UP_DT_UNIT_OVERRIDE")
if o == "target" or o == "focus" then return o end
local tb = (type(UP_TB_CFG) == "function") and UP_TB_CFG() or nil
local u = (type(tb) == "table") and tb.debuffUnit or nil
if u == "focus" then return "focus" end
return "target"
end
function UP_DT_UNIT_SET(u)
local tb = (type(UP_TB_CFG) == "function") and UP_TB_CFG() or nil
if type(tb) ~= "table" then return false end
tb.debuffUnit = (u == "focus") and "focus" or "target"

rawset(_G, "UP_DT_UNIT_DIRTY", true)
return tb.debuffUnit
end

function UP_DEBUFF_DUR_OF(name)

if type(name) ~= "string" or name == "" then return nil end
local db = rawget(_G, "UP_SPELL_DUR")
if type(db) ~= "table" then return nil end
local v = tonumber(db[name])
if v and v > 0 then return v, "\229\186\147" end
return nil
end
texKey = function(s)
if type(s) ~= "string" then return nil end
local k = string.match(s, "([^/\\]+)$") or s
k = string.gsub(k, "_TEX$", "")
k = string.gsub(k, "%.blp$", "")
return string.lower(k)
end

local function nameOfTex(tex)
local w = cfgWar()
local store = (type(w) == "table" and type(w.debuffTex) == "table") and w.debuffTex or nil
if type(store) ~= "table" then return nil end
for n, tv in pairs(store) do
if tv == tex and type(n) == "string" then return n end
end
return nil
end
local function learnTex(name, tex)
if type(name) ~= "string" or name == "" or type(tex) ~= "string" then return end
local w = cfgWar()
if type(w) ~= "table" then return end
if type(w.debuffTex) ~= "table" then w.debuffTex = {} end

if w.debuffTex[name] == nil then
local cnt = 0
for _ in pairs(w.debuffTex) do cnt = cnt + 1 end
if cnt >= 500 then return end
end
w.debuffTex[name] = tex
end

local function countOf(t)
local n = 0
for _ in pairs(t) do n = n + 1 end
return n
end

local function notify()
for i = 1, table.getn(subs) do
local s = subs[i]
if s and type(s.fn) == "function" then pcall(s.fn) end
end
end

local tipFrame = nil
local function tipGet()
if tipFrame == nil then
local ok, f = pcall(CreateFrame, "GameTooltip", "UplusDTTip", UIParent, "GameTooltipTemplate")
if not (ok and f) then
local ok2, f2 = pcall(CreateFrame, "GameTooltip", "UplusDTTip", UIParent)
f = ok2 and f2 or nil
end
tipFrame = f or false
end
return tipFrame or nil
end
function UP_DT_TIP_DUR(slot)
if type(slot) ~= "number" or slot <= 0 then return nil end
local tip = tipGet()
if not tip then DT_TIPDEBUG = "\230\143\144\231\164\186\229\184\167\229\187\186\228\184\141\229\135\186\230\157\165" return nil end
pcall(function() tip:SetOwner(UIParent, "ANCHOR_NONE") end)
pcall(function() tip:ClearLines() end)
local okSet = pcall(tip.SetAction, tip, slot)
if not okSet then DT_TIPDEBUG = "SetAction \228\184\141\229\143\175\231\148\168 slot=" .. tostring(slot) pcall(tip.Hide, tip) return nil end
local best, first, lineN = nil, nil, 0
for i = 1, 16 do
local fs = getglobal("UplusDTTipTextLeft" .. i)
local txt = (fs and fs.GetText and fs:GetText()) or nil
if type(txt) == "string" and txt ~= "" then
lineN = lineN + 1
if not first then first = txt end
local v = string.match(txt, "(%d+%.?%d*)%s*\231\167\146\229\134\133")
if not v then v = string.match(txt, "\230\140\129\231\187\173%s*(%d+%.?%d*)%s*\231\167\146") end

if not v then
local mv = string.match(txt, "\230\140\129\231\187\173%s*(%d+%.?%d*)%s*\229\136\134\233\146\159")
if not mv then mv = string.match(txt, "(%d+%.?%d*)%s*\229\136\134\233\146\159\229\134\133") end
local mn = tonumber(mv)
if mn and mn > 0 then v = tostring(mn * 60) end
end
v = tonumber(v)
if v and v > 0 and v <= 3600 and not best then best = v end
end
end
pcall(tip.Hide, tip)
DT_TIPDEBUG = string.format("slot=%s \232\175\187\229\136\176=%s \232\161\140\230\149\176=%s \233\166\150\232\161\140=%s", tostring(slot),
best and tostring(best) or "\230\151\160", tostring(lineN), tostring(first or "\230\151\160"))
return best
end

function UP_DEBUFF_NOTE_CAST(name, slot)
if type(name) ~= "string" or name == "" then return end

if type(UP_DT_ENABLED) == "function" then
local okE, onE = pcall(UP_DT_ENABLED)
if okE and not onE then return end
end
if type(slot) == "number" then
local okd, dsec = pcall(UP_DT_TIP_DUR, slot)

for _, e2 in pairs(entries) do
if e2 and e2.name == name and not e2.dur then e2.dur, e2.src, e2.blind = dsec, "\230\143\144\231\164\186(\230\156\172\230\157\161)", nil end
end
end
local tex = (type(auraTexOf) == "function") and auraTexOf(name) or nil
local n = table.getn(pending)
if n >= PEND_MAX then table.remove(pending, 1) n = n - 1 end
pending[n + 1] = { name = name, tex = tex or false, at = now(), durTip = (type(slot) == "number") and (function() local ok, v = pcall(UP_DT_TIP_DUR, slot) return ok and v or nil end)() or nil }
end

local function dropPending(t)
local out = {}
for i = 1, table.getn(pending) do
local p = pending[i]
if p and (t - p.at) <= CAST_WIN then out[table.getn(out) + 1] = p end
end
pending = out
end

local function claimPending(tex, t)

local want = texKey(tex)
for i = 1, table.getn(pending) do
local p = pending[i]
if p and not p.used then
local pt = p.tex
if pt == false then
pt = (type(auraTexOf) == "function") and auraTexOf(p.name) or nil
p.tex = pt or false
end
if pt and (pt == tex or (want and texKey(pt) == want)) and (t - p.at) <= CAST_WIN then
p.used = true
if type(pt) == "string" then learnTex(p.name, tex) end
return p
end
end
end

local nm = nameOfTex(tex)
if nm then
for i = 1, table.getn(pending) do
local p = pending[i]
if p and not p.used and p.name == nm and (t - p.at) <= CAST_WIN then
p.used = true
p.tex = tex
return p
end
end
end

return nil
end

local function scan()
stat.scans = stat.scans + 1
local t = now()
local dtu = (type(UP_DT_UNIT) == "function") and UP_DT_UNIT() or "target"

if rawget(_G, "UP_DT_UNIT_DIRTY") then
rawset(_G, "UP_DT_UNIT_DIRTY", nil)
if countOf(entries) > 0 then entries = {} notify() end
lastTarget, pending = nil, {}
end
local tname = (type(UnitName) == "function") and UnitName(dtu) or nil
if not UnitExists(dtu) then
if countOf(entries) > 0 then entries = {} notify() end
lastTarget, pending = nil, {}
return
end
if tname ~= lastTarget then
entries = {}
lastTarget = tname
notify()
mapAt = -1
end
dropPending(t)

-- 只显示自己上的 debuff：本客户端有 UnitAura(3.3.5a)，第 8 个返回值是 unitCaster
local mineSet = nil
if (tonumber(dtC().onlyMine) or 0) ~= 0 and type(UnitAura) == "function" then
mineSet = {}
for i = 1, 16 do
local okA, _an, _ar, aicon, _ac, _at, _ad, _ae, caster = pcall(UnitAura, dtu, i, "HARMFUL")
if not okA or not aicon then break end
if caster == "player" then mineSet[aicon] = true end
end
stat.mineN = 0
for _k in pairs(mineSet) do stat.mineN = stat.mineN + 1 end
end

local seen = {}
for i = 1, 16 do
local ok, tex, apps = pcall(UnitDebuff, dtu, i)
if not ok or not tex then break end

local aExp, aCount = nil, nil
if type(UnitAura) == "function" then
-- UnitAura 的第 4 个返回值才是层数；UnitDebuff 的第 2 个返回值在本客户端不可靠
-- （它给的是 2/3 这种数字，被当成层数画成了图标间的小字）
local ok2, _n2, _r2, _i2, c2, _ty2, _d2, e2 = pcall(UnitAura, dtu, i, "HARMFUL")
if ok2 then
if type(e2) == "number" and e2 > t then aExp = e2 end
if type(c2) == "number" and c2 >= 1 and c2 <= 99 then aCount = c2 end
end
end
local cnt = aCount or 1   -- UnitDebuff 的第 2 个返回值不可信，只认 UnitAura
seen[tex] = true
if mineSet and not mineSet[tex] then entries[tex] = nil seen[tex] = nil end
local e = entries[tex]
if e then e.exp = aExp end

if e and e.name then
for pi2 = 1, table.getn(pending) do
local pp2 = pending[pi2]
if pp2 and not pp2.used and pp2.name == e.name and (t - pp2.at) <= CAST_WIN then
pp2.used = true
e.start, e.slot = pp2.at, i
if not e.dur then
local dR, sR = nil, nil
if type(pp2.durTip) == "number" and pp2.durTip > 0 then dR, sR = pp2.durTip, "\230\143\144\231\164\186(\229\174\162\230\136\183\231\171\175)"
else dR, sR = UP_DEBUFF_DUR_OF(e.name) end
if dR then e.dur, e.src, e.blind = dR, (sR or "\230\156\170\231\159\165"), nil end
end
break
end
end
end
if not e then
local p = claimPending(tex, t)
e = { count = cnt, slot = i, exp = aExp }
if p then

local dur, src = nil, nil
if type(p.durTip) == "number" and p.durTip > 0 then dur, src = p.durTip, "\230\143\144\231\164\186(\229\174\162\230\136\183\231\171\175)"
else dur, src = UP_DEBUFF_DUR_OF(p.name) end

e.name, e.mine, e.start = p.name, true, p.at
e.dur, e.src, e.blind = dur, (src or "\230\156\170\231\159\165"), (dur == nil)
stat.added = stat.added + 1
else
e.name = nameOfTex(tex)
e.mine = false

local realName = nameOfTex(tex)
if not realName and type(EVAL_DT_AURA_NAME) == "function" then realName = EVAL_DT_AURA_NAME(i) end
local claimed2 = nil
if realName then
for pi = 1, table.getn(pending) do
local pp = pending[pi]
if pp and not pp.used and pp.name == realName and (t - pp.at) <= CAST_WIN then
pp.used = true claimed2 = pp break
end
end
end
if claimed2 then
e.name, e.mine, e.start = realName, true, claimed2.at
local d2, s2 = nil, nil
if type(claimed2.durTip) == "number" and claimed2.durTip > 0 then d2, s2 = claimed2.durTip, "\230\143\144\231\164\186(\229\174\162\230\136\183\231\171\175)"
else d2, s2 = UP_DEBUFF_DUR_OF(realName) end
e.dur, e.src, e.blind = d2, (s2 or "\230\156\170\231\159\165"), (d2 == nil)
if d2 then stat.added = stat.added + 1 end
else
e.name = realName
e.blind = true
end
end
entries[tex] = e
elseif cnt > (e.count or 1) then
e.count, e.start, e.slot = cnt, t, i
if e.blind and e.name then
local dur, src = UP_DEBUFF_DUR_OF(e.name)
if dur then e.dur, e.src, e.blind = dur, src, nil end
end
else
e.count, e.slot = cnt, i
if e.dur and e.start and (e.start + e.dur) <= t and not e.blind then e.start = t end
end
end

for tex, e in pairs(entries) do
if not seen[tex] then

entries[tex] = nil
notify()
end
end
end

local function dtScanBoth()
local savedE, savedP, savedL = entries, pending, lastTarget
local okAll, errAll = pcall(function()
for _, u in ipairs({ "target", "focus" }) do
rawset(_G, "UP_DT_UNIT_OVERRIDE", u)
if u == "target" then
entries, pending, lastTarget = entriesT, pendingT, lastTargetT
else
entries, pending, lastTarget = entriesF, pendingF, lastTargetF
end
scan()
if u == "target" then lastTargetT = lastTarget else lastTargetF = lastTarget end
end
end)
rawset(_G, "UP_DT_UNIT_OVERRIDE", nil)
entries, pending, lastTarget = savedE, savedP, savedL
if not okAll and type(UP_LOGLINE) == "function" then
pcall(UP_LOGLINE, "[debuff] \229\143\140\230\137\171\229\135\186\233\148\153: " .. tostring(errAll))
end
end

function UP_DEBUFF_LIST(unit)

local u = unit
if u ~= "target" and u ~= "focus" then
u = (type(UP_DT_UNIT) == "function") and UP_DT_UNIT() or "target"
end
local src = (u == "focus") and entriesF or entriesT
local out, t = {}, now()
for tex, e in pairs(src) do
local left
if e.exp then
left = math.max(0, e.exp - t)
elseif e.dur and e.start and not e.blind then
left = math.max(0, e.dur - (t - e.start))
end
out[table.getn(out) + 1] = {
name = e.name, tex = tex, count = e.count or 1, dur = e.dur, start = e.start,
left = left, src = e.src, slot = e.slot, mine = e.mine and true or false, blind = e.blind and true or false,
}
end
table.sort(out, function(a, b)
local al, bl = a.left or 1e9, b.left or 1e9
if (al < 1e9) ~= (bl < 1e9) then return al < 1e9 end
return al < bl
end)
return out
end
function UP_DEBUFF_LEFT(unit, key)
if type(key) ~= "string" or key == "" then return nil end
local t = now()
for _, e in pairs(entries) do
if e.name == key or e.tex == key then
if e.exp then return math.max(0, e.exp - t) end
if e.dur and e.start and not e.blind then return math.max(0, e.dur - (t - e.start)) end
end
end
return nil
end
function UP_DEBUFF_ACTIVE() return countOf(entries) > 0 end
function UP_DEBUFF_SUB(fn)
if type(fn) ~= "function" then return nil end
local s = { fn = fn }
subs[table.getn(subs) + 1] = s
return function()
for i = 1, table.getn(subs) do if subs[i] == s then table.remove(subs, i) break end end
end
end
-- 诊断：把 debuff HUD 上所有有字的 FontString 打出来（名字/内容/字号/位置）
function UP_DT_DUMP_REGIONS()
local out = {}
local function dump(tag, fr)
if not fr then return end
local ok, regs = pcall(function() return { fr:GetRegions() } end)
if not ok or type(regs) ~= "table" then return end
local i
for i = 1, #regs do
local r = regs[i]
if r and type(r.GetText) == "function" then
local okT, txt = pcall(MTH(r, "GetText"), r)
if okT and type(txt) == "string" and txt ~= "" then
local sz = "?"
if type(r.GetFont) == "function" then
local okF, path, size = pcall(MTH(r, "GetFont"), r)
if okF and type(size) == "number" then sz = size end
end
local px, py = "?", "?"
if type(r.GetPoint) == "function" then
local okP, pt, rel, rp, x, y = pcall(MTH(r, "GetPoint"), r)
if okP then px, py = tostring(x), tostring(y) end
end
local vis = ""
if type(r.IsShown) == "function" then
local okS, sh = pcall(MTH(r, "IsShown"), r)
vis = (okS and sh) and "显示" or "隐藏"
end
out[#out + 1] = string.format("%s %s 文字=%s 字号=%s 位置=%s,%s", tag, vis, txt, tostring(sz), tostring(px), tostring(py))
end
end
end
end
if legs then dump("HUD", legs.hud) dump("焦点", legs.focus) dump("TF", legs.tf) end
local n = 0
local k, v
for k, v in pairs(overlays) do
if v and type(v.GetText) == "function" then
local okT, txt = pcall(MTH(v, "GetText"), v)
if okT and type(txt) == "string" and txt ~= "" then n = n + 1 end
end
end
out[#out + 1] = "悬浮层有字对象=" .. tostring(n)
if type(L) == "function" then end
for k = 1, #out do
if UP_TB_SAY then pcall(UP_TB_SAY, out[k]) else print(out[k]) end
end
return out
end

function UP_DEBUFF_STATE()
local c = dtC()
return {
target = lastTarget, scans = stat.scans, added = stat.added, learned = stat.learned,
subs = table.getn(subs), pending = table.getn(pending), entries = countOf(entries), mineN = stat.mineN,
saveSrc = (type(UUDebuffSaveInfo) == "table") and UUDebuffSaveInfo.used or "?",
saveTop = (type(UUDebuffSaveInfo) == "table") and UUDebuffSaveInfo.top or -1,
hasTable = (type(rawget(_G, "UP_SPELL_DUR")) == "table"),
built = built, running = (legs ~= nil), tickOn = tickOn, tipDbg = DT_TIPDEBUG, ovDbg = DT_OVDEBUG,
cfg = { n = c.n, icon = c.icon, font = c.font, cd = c.cd, anchor = c.anchor, tf = c.tf,
ox = c.ox, oy = c.oy, sp = c.sp, perRow = c.perRow },
list = UP_DEBUFF_LIST("target"),
}
end

local function SetDebuffRaw(on)
on = on and true or false
local tb = dtTb()
if type(tb) == "table" then tb.debuffTimer = on end
local rootS = cfgRootTable()
if type(rootS) == "table" then rootS.dtOn = on end
if on then
if dtRun then dtRun(true) end
dtBuild()
else

sim.stopAt = 0
if dtPurge then dtPurge() end
if dtRun then dtRun(false) end
end
if type(UP_DT_SAVE_CFG) == "function" then pcall(UP_DT_SAVE_CFG) end   -- 设置完再落盘
say(on and L("DT_ON_MSG") or L("DT_OFF_MSG"))
return on
end

function UP_DT_SET(on)
on = on and true or false
if on and type(UPT.EHConflictGuard) == "function" then
return UPT.EHConflictGuard("debuff", true, SetDebuffRaw)
end
return SetDebuffRaw(on)
end
local worldIn = false
function UP_DT_INSTALL()

if dtRun then dtRun(true) end
return true
end

local function dtNewLeg(nameSuffix)
local c = dtC()

local fname = "UplusDTBar" .. tostring(nameSuffix or "")
-- 已经有同名帧（重建时）就复用，别再 CreateFrame 撞名
local f = rawget(_G, fname)
if not f then
f = CreateFrame("Frame", fname, UIParent)
else
-- 复用：清掉上一轮的子控件，避免叠加
if f.icons then for i = 1, #f.icons do pcall(f.icons[i].Hide, f.icons[i]) end end
if f.texts then for i = 1, #f.texts do pcall(f.texts[i].Hide, f.texts[i]) end end
if f.borders then for i = 1, #f.borders do pcall(f.borders[i].Hide, f.borders[i]) end end
-- 层数文字也必须清掉：上一版漏了这行，旧层数（旧字号）会一直挂在屏幕上
if f.stacks then for i = 1, #f.stacks do pcall(f.stacks[i].Hide, f.stacks[i]) end end
f.icons, f.texts, f.stacks, f.borders = nil, nil, nil, nil
end
f.icons, f.texts, f.borders = {}, {}, {}
for i = 1, MAX_SHOW do
local tex = f:CreateTexture(nil, "ARTWORK")
tex:SetWidth(math.max(1, px(c.icon) - 6)) tex:SetHeight(math.max(1, px(c.icon) - 6))
pcall(tex.SetTexCoord, tex, 0.08, 0.92, 0.08, 0.92)
tex:Hide()
f.icons[i] = tex
local border = f:CreateTexture(nil, "BACKGROUND")
border:SetTexture("Interface\\Buttons\\UI-Quickslot2")
border:SetWidth(px(c.icon)) border:SetHeight(px(c.icon))
border:Hide()
f.borders[i] = border
local fs = f:CreateFontString(nil, "OVERLAY")

pcall(fs.SetFont, fs, fontPath(), px(c.font) + px(1), "OUTLINE")
pcall(fs.SetPoint, fs, "CENTER", tex, "CENTER", 0, 0)
pcall(fs.SetTextColor, fs, 1, 1, 1)
fs:Hide()
f.texts[i] = fs

local st = f:CreateFontString(nil, "OVERLAY")

pcall(st.SetFont, st, fontPath(), px(c.font) + px(2), "OUTLINE")
pcall(st.SetPoint, st, "BOTTOMRIGHT", tex, "BOTTOMRIGHT", px(1), -px(0))
pcall(st.SetJustifyH, st, "RIGHT")
pcall(st.SetTextColor, st, 1, 1, 1)
st:Hide()
f.stacks = f.stacks or {}
f.stacks[i] = st
end
f:SetHeight(px(c.icon) + px(6))
pcall(f.SetFrameStrata, f, "LOW")
pcall(f.SetFrameLevel, f, 61)
f:Hide()
return f
end

local function anchorTo(frame, obj, gap, up)
if not (frame and obj) then return false end
pcall(frame.ClearAllPoints, frame)
if up then
-- 向上延伸：下边贴住目标的下边，行往上叠
local okU = pcall(frame.SetPoint, frame, "BOTTOMLEFT", obj, "BOTTOMLEFT", 0, gap)
if not okU then
pcall(frame.ClearAllPoints, frame)
okU = pcall(frame.SetPoint, frame, "BOTTOM", obj, "BOTTOM", 0, gap)
end
return okU
end
local ok = pcall(frame.SetPoint, frame, "TOPLEFT", obj, "BOTTOMLEFT", 0, -gap)
if not ok then
pcall(frame.ClearAllPoints, frame)
ok = pcall(frame.SetPoint, frame, "TOP", obj, "BOTTOM", 0, -gap)
end
return ok
end

-- ===== debuff 窗口拖动（只在「模拟」状态生效，改的是面板里的 X/Y 偏移）=====
local dtAnchor
local hudDrag, hudDragOn = nil, false
local function cursorXY()
local cx, cy = GetCursorPosition()
local sc = 1
if UIParent and UIParent.GetEffectiveScale then
local ok, v = pcall(MTH(UIParent, "GetEffectiveScale"), UIParent)
if ok and tonumber(v) and tonumber(v) > 0 then sc = tonumber(v) end
end
return cx / sc, cy / sc
end
local function hudDragSetup(h)
if not h or h.__uupDragSetup then return end
h.__uupDragSetup = true
h:SetScript("OnMouseDown", function()
if not (sim.stopAt > 0 and now() < sim.stopAt) then return end
if dtC().anchor ~= 3 then return end   -- 只有「屏幕中央」这一档能拖
local cx, cy = cursorXY()
local c = dtC()
hudDrag = { sx = cx, sy = cy, ox = c.ox, oy = c.oy }
end)
h:SetScript("OnUpdate", function()
local d = hudDrag
if not d then return end
if not (sim.stopAt > 0 and now() < sim.stopAt) then hudDrag = nil return end
local cx, cy = cursorXY()
local c = dtC()
local nx = d.ox + (cx - d.sx)
local ny = d.oy + (cy - d.sy)
if Uplus and Uplus.ClampCenterOf then nx, ny = Uplus.ClampCenterOf(h, nx, ny) end
c.ox = math.floor(nx + 0.5)
c.oy = math.floor(ny + 0.5)
clampC(c)
anchored = nil
dtAnchor()
end)
h:SetScript("OnMouseUp", function()
if not hudDrag then return end
hudDrag = nil
if type(UP_DT_SAVE_CFG) == "function" then pcall(UP_DT_SAVE_CFG) end
end)
end
local function setHudDrag(on)
local h = legs and legs.hud
if not h then return end
hudDragSetup(h)
if on then
if not hudDragOn then pcall(h.EnableMouse, h, true) hudDragOn = true end
elseif hudDragOn then
hudDrag = nil
pcall(h.EnableMouse, h, false)
hudDragOn = false
end
end
function UP_DT_DRAGGING() return (hudDrag ~= nil) and true or false end
function UP_DT_SIM(sec)
sec = tonumber(sec) or 10
sim.stopAt = now() + sec
sim.n = math.max(1, math.min(MAX_SHOW, dtC().n))
anchored = nil
return sim.stopAt
end
dtAnchor = function()
if not (legs and legs.hud) then return end
local c = dtC()
local simOn = sim.stopAt > 0 and now() < sim.stopAt
if simOn then setHudDrag(c.anchor == 3) else setHudDrag(false) end
if c.anchor == 4 then
if anchored ~= "OFF" then pcall(legs.hud.Hide, legs.hud) anchored = "OFF" end
anchorOK = false
return
end
if c.anchor == 3 then
local centerKey = (c.dir == 2) and "CENTER-UP" or "CENTER"
if anchored ~= centerKey then
pcall(legs.hud.ClearAllPoints, legs.hud)
if c.dir == 2 then
pcall(legs.hud.SetPoint, legs.hud, "BOTTOM", UIParent, "CENTER", c.ox, c.oy)
else
pcall(legs.hud.SetPoint, legs.hud, "CENTER", UIParent, "CENTER", c.ox, c.oy)
end
anchored = centerKey
end
anchorOK = true
return
end
if c.anchor == 2 then
local tb2 = _G["TargetFrame"] or _G["TargetFrameHealthBar"]
if not tb2 then anchorOK = false legs.hud:Hide() return end
if anchored ~= tb2 then
pcall(legs.hud.SetFrameStrata, legs.hud, "MEDIUM")
pcall(legs.hud.SetFrameLevel, legs.hud, 60)
anchorTo(legs.hud, tb2, px(3) - c.oy, c.dir == 2)
anchored = tb2
end
anchorOK = true
return
end

if type(UP_NP_ANCHOR_TO_PLATE) == "function" then
local oka, res, kd = pcall(UP_NP_ANCHOR_TO_PLATE, legs.hud, px(3), c.ox, c.oy)
if oka and res == true then
anchored, anchorOK = "PLATE", true
return
end
end

if type(UP_NPBAR_FRAME) == "function" then
local okc, cf = pcall(UP_NPBAR_FRAME)
if okc and cf then
local okv, vis = pcall(MTH(cf, "IsVisible"), cf)
if okv and vis then
if anchored ~= cf then anchorTo(legs.hud, cf, px(3) - c.oy, c.dir == 2) anchored = cf end
anchorOK = true
return
end
end
end

anchorOK = false
legs.hud:Hide()

fallbackSaid = true
end

local function dtPaintLeg(f, list)
if not f then lastWhy = 3 return end
if not anchorOK then lastWhy = 2 f:Hide() return end
if type(list) ~= "table" or table.getn(list) == 0 then lastWhy = 1 f:Hide() return end
local c = dtC()
local step = px(c.icon) + px(c.sp)
local want = math.max(1, math.min(MAX_SHOW, c.n))
local per = math.max(1, math.min(8, c.perRow))
local showCd = (c.cd ~= 0)
local shown = 0
local up = (c.dir == 2)
-- 固定按配置容量（n 个 / 每行 per 个）的网格从左上开始排，
-- 实际数量少了也保持左对齐，不再整块居中移动（和模拟一致）。
local capCols = math.min(want, per)
local capRows = math.ceil(want / per)
local blockW = (capCols - 1) * step + px(c.icon)
local blockH = (capRows - 1) * step + px(c.icon)
pcall(f.SetWidth, f, blockW)
pcall(f.SetHeight, f, blockH)
for i = 1, MAX_SHOW do
local ic, tx = f.icons[i], f.texts[i]
local border = f.borders and f.borders[i]
local e = (i <= want) and list[i] or nil
-- 时间已经归零的旧条目直接不画（避免没有 debuff 时还残留一个 0 图标）
if e and e.left and e.left <= 0 then e = nil end
if e then
local row = math.floor(shown / per)
local col = shown - row * per
local rowUp = capRows - 1 - row
if dtC().noIcon == 0 then
pcall(ic.SetTexture, ic, e.tex)
pcall(ic.SetTexCoord, ic, 0.08, 0.92, 0.08, 0.92)
pcall(ic.SetAlpha, ic, 1)
else
-- 不要图标时把贴图清掉、透明，但贴图本身保持显示：
-- 计时文字是挂在贴图中心上的，贴图一隐藏在某些客户端上文字也跟着不显示。
pcall(ic.SetTexture, ic, nil)
pcall(ic.SetAlpha, ic, 0)
end
pcall(ic.ClearAllPoints, ic)
-- 以 hud 中心为原点排布：整块居中，和 buff 窗口的算法一致
-- （之前用 TOPLEFT 排版 + 改帧宽高，某些情况下宽度没生效，导致第一格落在锚点上，
--   看起来就像 debuff 从第 3 格开始）
local xc = -(capCols - 1) * step / 2 + col * step
local yc
if up then
yc = (rowUp - (capRows - 1) / 2) * step
else
yc = -(row - (capRows - 1) / 2) * step
end
pcall(ic.SetPoint, ic, "CENTER", f, "CENTER", xc, yc)
if border then
pcall(border.ClearAllPoints, border)
pcall(border.SetPoint, border, "CENTER", f, "CENTER", xc, yc)
pcall(border.SetWidth, border, px(c.icon))
pcall(border.SetHeight, border, px(c.icon))
pcall(border.Show, border)
end
pcall(ic.Show, ic)
local s, stx = "", ""
local hasCd = (e.left and e.left > 0 and showCd)
if hasCd then
s = fmtLeft(e.left)
if e.count and e.count > 1 then stx = tostring(e.count) end
elseif e.count and e.count > 1 then
s = tostring(e.count)
end
if s ~= "" then pcall(tx.SetText, tx, s) pcall(tx.SetAlpha, tx, 1) pcall(tx.Show, tx) else pcall(tx.Hide, tx) end
local sf = f.stacks and f.stacks[i]
if sf then
-- 一律先清文字再决定显不显示：残留的旧数字（老字号）就是之前那个 bug 的来源
if stx ~= "" then
pcall(sf.SetText, sf, stx) pcall(sf.Show, sf)
else
pcall(sf.SetText, sf, "") pcall(sf.Hide, sf)
end
end
shown = shown + 1
else
pcall(ic.Hide, ic) pcall(tx.Hide, tx)
if border then pcall(border.Hide, border) end
local sf = f.stacks and f.stacks[i]
if sf then pcall(sf.SetText, sf, "") pcall(sf.Hide, sf) end
end
end
if shown == 0 then lastWhy = 1 f:Hide() return end
pcall(f.Show, f)
lastWhy = 0

end

dtBuild = function()

if UP_DT_ENABLED() and dtRun then dtRun(true) end

if built and legs and legs.hud then dtAnchor() return true end
legs = legs or {}
if not legs.hud then legs.hud = dtNewLeg() end

if not legs.focus then legs.focus = dtNewLeg("_F") end
lastTick, nextScan = 0, 0
dtAnchor()
built = true
return true
end
dtHideBoth = function()
if legs and legs.hud then pcall(legs.hud.Hide, legs.hud) end
if legs and legs.focus then pcall(legs.focus.Hide, legs.focus) end
if legs and legs.tf then pcall(legs.tf.Hide, legs.tf) end
for _, fs in pairs(overlays) do if fs then pcall(fs.Hide, fs) end end
end

dtRebuild = function()
if legs and legs.hud then pcall(legs.hud.Hide, legs.hud) end
legs, built, anchored = { hud = nil, tf = nil }, false, nil
dtBuild()
end

local texFrames, mapTarget, mapN = {}, nil, -1
local function dtMapClientFrames(force)
local t = now()

local n = 0
for _ in pairs(entries) do n = n + 1 end
local stable = (lastTarget == mapTarget) and (n == mapN)
local gap = stable and 3.0 or 1.0
if (not force) and (t - mapAt) < gap then return end
mapAt, mapTarget, mapN = t, lastTarget, n
stat.maps = stat.maps + 1
for k in pairs(texFrames) do texFrames[k] = nil end
local cand, seen = {}, {}
local function add(fr) if fr and not seen[fr] then seen[fr] = true cand[table.getn(cand) + 1] = fr end end
for i = 1, 16 do add(_G["TargetFrameDebuff" .. i]) add(_G["TargetFrameBuff" .. i]) end
for i = 0, 31 do add(_G["BuffButton" .. i]) end
local walk
walk = function(fr, depth)
if not fr or depth > 3 then return end
add(fr)
local ok, kids = pcall(MTH(fr, "GetChildren"), fr)
if not ok or type(kids) ~= "table" then return end
for i = 1, table.getn(kids) do walk(kids[i], depth + 1) end
end
local tf = _G["TargetFrame"]
if tf then walk(tf, 0) end

local hit = 0
for i = 1, table.getn(cand) do
local fr = cand[i]
local function grab(el)
if not el then return end
local okt, tx = pcall(MTH(el, "GetTexture"), el)
if not okt or type(tx) ~= "string" or tx == "" then return end
local k = texKey(tx)
if k and not texFrames[k] then texFrames[k] = fr hit = hit + 1 end
end
grab(fr)
local okn, nt = pcall(MTH(fr, "GetNormalTexture"), fr)
if okn then grab(nt) end
local okc, kids2 = pcall(MTH(fr, "GetChildren"), fr)
if okc and type(kids2) == "table" then for j = 1, table.getn(kids2) do grab(kids2[j]) end end
local okr, regs = pcall(MTH(fr, "GetRegions"), fr)
if okr and type(regs) == "table" then for j = 1, table.getn(regs) do grab(regs[j]) end end
end
DT_OVMAP = string.format("%d/%d", hit, table.getn(cand))
end

dtOverlay = function(list)
if type(list) ~= "table" then return end

local deadN = 0
for host, fs in pairs(overlays) do
local okv, vis = false, false
if host and type(host.IsVisible) == "function" then okv, vis = pcall(MTH(host, "IsVisible"), host) end
if (not host) or (okv and not vis) then overlays[host] = nil overlayTxt[host] = nil deadN = deadN + 1 end
end
if deadN > 0 then stat.ovPruned = (stat.ovPruned or 0) + deadN end
dtMapClientFrames(false)
for _, fs in pairs(overlays) do if fs then pcall(fs.Hide, fs) end end
local ovHit = 0
local usedHost = {}
for i = 1, table.getn(list) do
local e = list[i]
if e and e.tex then

local host = nil
if type(e.slot) == "number" and e.slot > 0 then
host = _G["TargetFrameDebuff" .. e.slot] or _G["TargetFrameBuff" .. e.slot]
or _G["BuffButton" .. (e.slot - 1)]
end
if not host then host = texFrames[texKey(e.tex) or ""] end

if host and usedHost[host] then host = nil end
if host then usedHost[host] = true end
ovHit = ovHit + 1
if host then
local fs = overlays[host]
if not fs then
local okc, nfs = pcall(host.CreateFontString, host, nil, "OVERLAY")
if okc and nfs then
pcall(nfs.SetFont, nfs, fontPath(), px(dtC().font), "OUTLINE")
pcall(nfs.SetPoint, nfs, "CENTER", host, "CENTER", 0, 0)
overlays[host] = nfs
stat.ovCreated = (stat.ovCreated or 0) + 1
fs = nfs
end
end
if fs then
local s = ""
if e.left and e.left <= 0 then
s = ""
elseif e.left then
s = fmtLeft(e.left)
elseif e.count and e.count > 1 then
s = tostring(e.count)
end
if s ~= "" then
if overlayTxt[host] ~= s then
overlayTxt[host] = s
pcall(fs.SetText, fs, s)
end
pcall(fs.Show, fs)
else
overlayTxt[host] = nil
pcall(fs.Hide, fs)
end
end
end
end
end
if table.getn(list) == 0 then
DT_OVDEBUG = string.format("\230\156\172\230\139\141\230\151\160 debuff\239\188\136\231\155\174\230\160\135\232\186\171\228\184\138\230\178\161\230\156\137 \226\135\146 \230\178\161\230\149\176\229\173\151\229\143\175\231\155\150\239\188\137\239\189\156 \229\128\153\233\128\137\229\184\167=%s", tostring(DT_OVMAP or "?"))
else
DT_OVDEBUG = string.format("\229\128\153\233\128\137\229\184\167=%s \230\156\172\230\139\141\229\145\189\228\184\173=%d/%d", tostring(DT_OVMAP or "?"), ovHit, table.getn(list))
end
end

local function dtPaint()
if not UP_DT_ENABLED() then return end
stat.paints = stat.paints + 1
if not built then dtBuild() end
dtAnchor()
local list
if sim.stopAt > 0 and now() < sim.stopAt then list = dtSimList() else list = UP_DEBUFF_LIST("target") end
local cNow = dtC()
-- 第 4 档「不显示」：头像/目标框上的数字也一起关掉
if cNow.anchor ~= 4 and cNow.tf ~= 0 and not (sim.stopAt > 0 and now() < sim.stopAt) then dtOverlay(list) else dtOverlay({}) end
dtPaintLeg(legs and legs.hud, list)

local legF = legs and legs.focus
if legF then
local fList = {}
if type(UP_DEBUFF_LIST_FOCUS) == "function" then
local okF, rF = pcall(UP_DEBUFF_LIST_FOCUS)
if okF and type(rF) == "table" then fList = rF end
end
local hasF = (type(UnitExists) == "function") and UnitExists("focus") and true or false
if (not hasF) or type(fList) ~= "table" or table.getn(fList) == 0 then
pcall(legF.Hide, legF)
else
local ff = rawget(_G, "FocusFrame")
if type(ff) == "table" or type(ff) == "userdata" then
pcall(legF.ClearAllPoints, legF)
pcall(legF.SetPoint, legF, "TOPLEFT", ff, "BOTTOMLEFT", 0, px(-4))
pcall(legF.SetFrameStrata, legF, "MEDIUM")
pcall(legF.SetFrameLevel, legF, 62)
pcall(legF.Show, legF)
local savedOK = anchorOK
anchorOK = true
pcall(dtPaintLeg, legF, fList)
anchorOK = savedOK
else
pcall(legF.Hide, legF)
end
end
end
end

function UP_DEBUFF_LIST_FOCUS() return UP_DEBUFF_LIST("focus") end
function UP_DEBUFF_LIST_TARGET() return UP_DEBUFF_LIST("target") end

local SIM_ICONS = {
"/Game/Interface/Icons/Ability_Gouge_TEX",
"/Game/Interface/Icons/Spell_Shadow_ShadowWordPain_TEX",
"/Game/Interface/Icons/Spell_Fire_Immolation_TEX",
"/Game/Interface/Icons/Spell_Nature_Regeneration_TEX",
}
dtSimList = function()
local t = now()
local left = (sim.stopAt > t) and (sim.stopAt - t) or 0
local out = {}
for i = 1, sim.n do
out[i] = { name = "\230\168\161\230\139\159" .. i, tex = SIM_ICONS[((i - 1) % 4) + 1], count = 1,
dur = 10, left = left, src = "\230\168\161\230\139\159", mine = true, blind = false }
end
return out
end

function UP_DT_UNIT_CMD(sub)
local say = (type(UP_TB_SAY) == "function") and UP_TB_SAY or nil
local function out(t) if say then pcall(say, t) end end
local a = string.lower(tostring(sub or ""))
a = string.gsub(a, "^%s+", "") a = string.gsub(a, "%s+$", "")
if a == "" or a == "\231\138\182\230\128\129" or a == "status" then
local cur = UP_DT_UNIT()
local hasF = (type(UnitExists) == "function") and UnitExists("focus") and true or false
out(string.format("Debuff \232\174\161\230\151\182\231\155\145\232\167\134\229\141\149\228\189\141 = **%s**\239\188\136\231\132\166\231\130\185\231\155\174\230\160\135\229\189\147\229\137\141%s\239\188\137\194\183 \229\136\135\230\141\162\239\188\154/eh debuff \229\141\149\228\189\141 \231\132\166\231\130\185 | \231\155\174\230\160\135",
(cur == "focus") and "\231\132\166\231\130\185 focus" or "\231\155\174\230\160\135 target", hasF and "\229\173\152\229\156\168" or "\228\184\141\229\173\152\229\156\168"))
return cur
end
if a == "\231\132\166\231\130\185" or a == "focus" then
if type(FocusUnit) ~= "function" then out("\230\156\172\229\174\162\230\136\183\231\171\175\230\178\161\230\156\137 FocusUnit() \226\135\146 \231\132\166\231\130\185\231\155\145\232\167\134\228\184\141\229\143\175\231\148\168") return false end
if not (type(UnitExists) == "function" and UnitExists("focus")) then
out("\231\132\166\231\130\185\228\184\186\231\169\186 \226\135\146 \229\183\178\229\136\135\229\136\176\227\128\140\231\132\166\231\130\185\227\128\141\230\168\161\229\188\143\239\188\140\228\189\134**\231\142\176\229\156\168\230\178\161\230\156\137\231\132\166\231\130\185\231\155\174\230\160\135**\239\188\136\229\133\136 /eh \231\132\166\231\130\185 \232\174\190 \230\136\150\229\143\179\233\148\174\229\141\149\228\189\141\232\174\190\231\132\166\231\130\185\239\188\137")
end
UP_DT_UNIT_SET("focus")
out("Debuff \232\174\161\230\151\182\230\148\185\228\184\186\231\155\145\232\167\134 **\231\132\166\231\130\185**\239\188\136\231\132\166\231\130\185\228\184\141\229\173\152\229\156\168\230\151\182\232\135\170\229\138\168\230\184\133\229\177\143\239\188\140\228\184\141\228\188\154\230\152\190\231\164\186\231\155\174\230\160\135\231\154\132\230\174\139\231\149\153\239\188\137")
return "focus"
end
if a == "\231\155\174\230\160\135" or a == "target" then
UP_DT_UNIT_SET("target")
out("Debuff \232\174\161\230\151\182\230\148\185\229\155\158\231\155\145\232\167\134 **\231\155\174\230\160\135**")
return "target"
end
out("\231\148\168\230\179\149\239\188\154/eh debuff \229\141\149\228\189\141 [\231\138\182\230\128\129|\231\132\166\231\130\185|\231\155\174\230\160\135]")
return nil
end

function UP_DT_CMD(msg)

do
local m = string.lower(tostring(msg or ""))
local rest = string.match(m, "^debuff%s+\229\141\149\228\189\141%s*(.*)$")
if rest then return UP_DT_UNIT_CMD(rest) end
end
local s0 = string.gsub(tostring(msg or ""), "^%s*go%s+", "")
local sub = string.match(s0, "^debuff%s*(%S*)$") or ""
local simSec = tonumber(string.match(s0, "^debuff%s*\230\168\161\230\139\159%s*(%d+)"))
if sub == "\230\168\161\230\139\159" or simSec then
if not UP_DT_ENABLED() then UP_DT_SET(true) end
sim.stopAt = now() + (simSec or 6)
sim.n = math.max(1, math.min(MAX_SHOW, dtC().n))
say(string.format("\231\155\174\230\160\135 debuff \229\134\183\229\141\180\230\151\182\233\151\180\239\188\154\230\168\161\230\139\159 %.0f \231\167\146\239\188\136%d \230\160\188\229\129\135\230\149\176\230\141\174\239\188\155\228\188\154\232\175\157\230\128\129\239\188\140\228\184\141\230\148\185\231\156\159\229\128\188\239\188\137", (simSec or 6), sim.n))
return true
end
if sub == "\230\128\167\232\131\189" or sub == "perf" then

local function kb()
if type(collectgarbage) ~= "function" then return nil end
local ok, v = pcall(collectgarbage, "count")
return (ok and tonumber(v)) or nil
end
local n = 0
for _ in pairs(entries) do n = n + 1 end
local ov, tf, sb, pd = 0, 0, 0, 0
for _ in pairs(overlays) do ov = ov + 1 end
for _ in pairs(texFrames) do tf = tf + 1 end
for _ in pairs(subs) do sb = sb + 1 end
for _ in pairs(pending) do pd = pd + 1 end
say(string.format("\231\155\174\230\160\135debuff \230\128\167\232\131\189\239\188\154\230\137\171\230\143\143 %d \230\172\161 \239\189\156 \231\187\152\229\136\182 %d \230\172\161 \239\189\156 \232\174\164\230\157\191 %d \230\172\161 \239\189\156 \229\155\158\230\148\182\229\155\190\230\160\135\229\177\130 %d \228\184\170",
stat.scans, stat.paints, stat.maps, stat.ovPruned or 0))
say(string.format("\227\128\128\232\161\168\232\167\132\230\168\161\239\188\154\230\157\161\231\155\174 %d\239\188\136\228\184\138\233\153\144 16\239\188\137\239\189\156 \229\190\133\232\174\164\233\162\134 %d\239\188\136\228\184\138\233\153\144 8\239\188\137\239\189\156 \229\155\190\230\160\135\229\177\130 %d \239\189\156 \231\186\185\231\144\134\230\152\160\229\176\132 %d \239\189\156 \232\174\162\233\152\133 %d \239\189\156 \231\180\175\232\174\161\230\150\176\229\187\186 %d",
n, pd, ov, tf, sb, stat.ovCreated or 0))
local m = kb()
say(string.format("\227\128\128Lua \229\134\133\229\173\152\239\188\154%s KB%s", m and string.format("%.0f", m) or "\239\188\136\230\156\172\229\174\162\230\136\183\231\171\175\230\151\160 collectgarbage\239\188\137",
(type(UP_UI_PX) == "function") and "" or ""))
say("\227\128\128\229\184\184\233\169\187\230\136\144\230\156\172\239\188\154OnUpdate \230\175\143\229\184\167 1 \230\172\161 GetTime \230\175\148\232\190\131\239\188\136\229\133\179\231\157\128\231\155\180\230\142\165 return\239\188\137\194\183 \230\175\143 0.2s \228\184\128\230\172\161 16 \230\167\189 UnitDebuff \230\137\171\230\143\143 \194\183 \230\175\143 1s \233\135\141\230\137\171\228\184\128\230\172\161\229\174\162\230\136\183\231\171\175\229\155\190\230\160\135\239\188\136\229\142\159\229\156\176\229\164\141\231\148\168\232\161\168\239\188\137")
return true
end
if sub == "\233\133\141\231\189\174" or sub == "cfg" then return UP_DT_CFG_OPEN() end
if sub == "\229\188\128" or sub == "on" then return UP_DT_SET(true) end
if sub == "\229\133\179" or sub == "off" then return UP_DT_SET(false) end
local s = UP_DEBUFF_STATE()
local c = s.cfg
say(string.format("\227\128\128\229\188\128\229\133\179\230\157\165\230\186\144=%s \239\189\156 \232\138\130\230\139\141=%s \239\189\156 \229\184\167\229\183\178\229\187\186=%s", tostring(UP_DT_SRC and UP_DT_SRC() or "?"), tostring(tickOn and "on" or "off"), tostring(built)))
say(string.format("\231\155\174\230\160\135debuff\229\128\146\232\174\161\230\151\182\239\188\154%s \239\189\156 \232\161\168=%s \239\189\156 \231\155\174\230\160\135=%s \239\189\156 \230\157\161\230\149\176=%d \239\189\156 \229\183\178\229\133\165\232\180\166 %d \239\189\156 \229\173\166\228\185\160 %d",
UP_DT_ENABLED() and "\229\188\128" or "\229\133\179", s.hasTable and "\229\156\168" or "\231\188\186", tostring(s.target or "\230\151\160"),
s.entries, s.added, s.learned))
say(string.format("\227\128\128\229\143\130\230\149\176\239\188\154\228\184\170\230\149\176=%d \230\175\143\232\161\140=%d \229\155\190\230\160\135=%d \229\173\151\229\143\183=%d \233\151\180\232\183\157=%d \229\128\146\232\174\161\230\151\182=%s \233\148\154\231\130\185=%d \229\164\180\229\131\143\230\149\176\229\173\151=%s X=%d Y=%d \239\189\156 px(22)=%s",
c.n, c.perRow, c.icon, c.font, c.sp, (c.cd ~= 0) and "\229\188\128" or "\229\133\179", c.anchor, (c.tf ~= 0) and "\229\188\128" or "\229\133\179",
c.ox, c.oy, tostring(px(22))))
if DT_TIPDEBUG then say("\227\128\128\229\183\165\229\133\183\230\143\144\231\164\186\232\175\187\229\143\150\239\188\154" .. tostring(DT_TIPDEBUG)) end
say("\227\128\128\229\164\180\229\131\143\229\155\190\230\160\135\232\174\164\233\162\134\239\188\154" .. tostring(DT_OVDEBUG or "\232\191\152\230\178\161\232\183\145\229\136\176\239\188\136\229\188\128\229\133\179\229\133\179\231\157\128 / \232\191\152\230\178\161\231\148\187\232\191\135\228\184\128\230\139\141\239\188\137"))
local list = s.list or {}
if table.getn(list) == 0 then say("\227\128\128\239\188\136\231\155\174\230\160\135\232\186\171\228\184\138\230\178\161\230\156\137 debuff\239\188\137") return true end
for i = 1, table.getn(list) do
local e = list[i]
local left = e.left and string.format("%.1fs", e.left) or (e.blind and "\230\156\170\231\159\165" or "\226\128\148")
say(string.format("\227\128\128%d. %s%s \239\189\156 %s \239\189\156 \230\151\182\233\149\191 %s\239\188\136%s\239\188\137%s", i, tostring(e.name or "(\230\156\170\232\174\164\229\135\186)"),
(e.count and e.count > 1) and (" x" .. e.count) or "", left,
e.dur and string.format("%.1fs", e.dur) or "\226\128\148", tostring(e.src or "\230\156\170\231\159\165"),
e.mine and "" or " \239\189\156 \233\157\158\230\156\172\230\143\146\228\187\182\230\150\189\229\138\160"))
end
return true
end

local CFG = { f = nil, rows = {} }

-- 按钮统一：深底 + 金边 + 白字（这个客户端默认按钮底图不可见）
local function cfgSkin(btn, size)
  local bg = btn:CreateTexture(nil, "BACKGROUND")
  pcall(bg.SetPoint, bg, "TOPLEFT", btn, "TOPLEFT", 0, 0)
  pcall(bg.SetPoint, bg, "BOTTOMRIGHT", btn, "BOTTOMRIGHT", 0, 0)
  bg:SetTexture(0.20, 0.17, 0.12, 0.95)
  local edge = btn:CreateTexture(nil, "BORDER")
  pcall(edge.SetPoint, edge, "TOPLEFT", btn, "TOPLEFT", 0, 0)
  pcall(edge.SetPoint, edge, "BOTTOMRIGHT", btn, "BOTTOMRIGHT", 0, 0)
  edge:SetTexture(0.85, 0.70, 0.35, 0.55)
  local tf = btn:CreateFontString(nil, "OVERLAY")
  pcall(tf.SetFont, tf, fontPath(), size or 18, "")
  pcall(tf.SetPoint, tf, "CENTER", btn, "CENTER", 0, 0)
  pcall(btn.SetFontString, btn, tf)
  return tf
end

local ROW_H = 34
local function cfgRow(parent, y, label, getter, stepper, fmt)
  if parent then parent.__rows = (parent.__rows or 0) + 1 end
  local cy = -(y + ROW_H / 2)   -- 整行垂直中心
  local fs = parent:CreateFontString(nil, "OVERLAY")
  pcall(fs.SetFont, fs, fontPath(), 15, "")
  pcall(fs.SetPoint, fs, "LEFT", parent, "TOPLEFT", 18, cy)
  pcall(fs.SetText, fs, label)

  local val = parent:CreateFontString(nil, "OVERLAY")
  pcall(val.SetFont, val, fontPath(), 15, "")
  pcall(val.SetWidth, val, 92)
  if val.SetJustifyH then pcall(val.SetJustifyH, val, "CENTER") end
  pcall(val.SetPoint, val, "CENTER", parent, "TOPLEFT", 268, cy)

  local minus = CreateFrame("Button", nil, parent)
  minus:SetWidth(34) minus:SetHeight(28)
  pcall(minus.SetPoint, minus, "CENTER", parent, "TOPLEFT", 336, cy)
  cfgSkin(minus, 18) pcall(minus.SetText, minus, "-")

  local plus = CreateFrame("Button", nil, parent)
  plus:SetWidth(34) plus:SetHeight(28)
  pcall(plus.SetPoint, plus, "CENTER", parent, "TOPLEFT", 380, cy)
  cfgSkin(plus, 18) pcall(plus.SetText, plus, "+")

  local function refresh() pcall(val.SetText, val, fmt(getter())) end
  minus:SetScript("OnClick", function() stepper(-1) refresh() end)
  plus:SetScript("OnClick", function() stepper(1) refresh() end)
  refresh()
  -- 记下这一行的控件，页面高度不够时按比例压缩行距
  if parent then
    parent.__rowObjs = parent.__rowObjs or {}
    parent.__rowObjs[table.getn(parent.__rowObjs) + 1] = { fs = fs, val = val, minus = minus, plus = plus }
  end
  return refresh
end

function UP_DT_CFG_SET(k, v)
local c = dtC()
if k == "reset" then
local root = cfgRootTable()
if type(root) == "table" then root.debuffCfg = nil end
dtC() dtRebuild()
if type(UP_DT_SAVE_CFG) == "function" then pcall(UP_DT_SAVE_CFG) end
say("\231\155\174\230\160\135 debuff \229\134\183\229\141\180\230\151\182\233\151\180\239\188\154\229\143\130\230\149\176\229\183\178\230\129\162\229\164\141\233\187\152\232\174\164")
return true
end
if type(c[k]) == "number" then c[k] = tonumber(v) or c[k] end
clampC(c)
if type(UP_DT_SAVE_CFG) == "function" then pcall(UP_DT_SAVE_CFG) end   -- 改一下就落盘
if k == "icon" or k == "font" or k == "sp" or k == "perRow" or k == "noIcon" or k == "dir" then dtRebuild()
if k == "font" or k == "sp" or k == "perRow" or k == "dir" then if UP_BUFF_REBUILD then pcall(UP_BUFF_REBUILD) end end elseif k == "onlyMine" then entries = {} notify() anchored = nil dtAnchor() else anchored = nil dtAnchor() end
mapAt = -1
local back = cfgRoot()
local okBack = (type(back) == "table" and tostring(back[k]) == tostring(c[k]))
if not okBack then
say(string.format("\231\155\174\230\160\135 debuff \229\134\183\229\141\180\230\151\182\233\151\180\239\188\154%s = %s  \226\154\160\229\173\152\230\161\163\232\175\187\229\155\158\228\184\141\228\184\128\232\135\180\239\188\136\232\175\187\229\155\158=%s\239\188\137",
tostring(k), tostring(c[k]), tostring(type(back) == "table" and back[k] or nil)))
end
return true
end

-- 选项卡控制（也给测试/命令行用）
-- 恢复本页默认：只重置当前选项卡那一个窗口的参数
function UP_DT_CFG_RESET_TAB(t)
local tab = tonumber(t) or CFG.tab or 1
local c = dtC()
if tab == 1 then
c.n, c.cd, c.anchor, c.tf, c.noIcon, c.onlyMine = DEF_C.n, DEF_C.cd, 3, DEF_C.tf, DEF_C.noIcon, DEF_C.onlyMine
c.anchorRev = 4
clampC(c)
dtRebuild()
elseif tab == 2 then
c.bOn, c.bN, c.bOnlyTimed = 0, 8, 1
c.bCombatOnly, c.bOnlyMine = 0, 1
if type(UP_BUFF_REBUILD) == "function" then pcall(UP_BUFF_REBUILD) end
elseif tab == 4 then
c.perRow, c.icon, c.font, c.sp, c.dir = DEF_C.perRow, DEF_C.icon, DEF_C.font, DEF_C.sp, DEF_C.dir
c.ox, c.oy = DEF_C.ox, DEF_C.oy
clampC(c)
dtRebuild()
elseif tab == 5 then
c.bPerRow, c.bFont, c.bSp, c.bDir = 4, 12, 4, 1
c.bIcon = 32
c.bPos = { x = 0, y = 0 }
if type(UP_BUFF_REBUILD) == "function" then pcall(UP_BUFF_REBUILD) end
elseif tab == 3 then
c.pOn, c.pIcon, c.pFont, c.pSp, c.pPerRow, c.pDir, c.pCombatOnly = 1, 32, 12, 4, 5, 1, 0
c.pPos = { x = 0, y = 90 }
if type(UP_BUFF_REBUILD) == "function" then pcall(UP_BUFF_REBUILD) end
end
if type(UP_DT_SAVE_CFG) == "function" then pcall(UP_DT_SAVE_CFG) end
return true
end
function UP_DT_CFG_TAB(t)
if t then CFG.tab = math.max(1, math.min(6, tonumber(t) or 1)) end
if CFG.applyTab then pcall(CFG.applyTab) end
return CFG.tab
end
-- 每页各有多少个控件（诊断/测试用）
-- 当前页的几何信息（诊断/测试用）
function UP_DT_CFG_SIMSHOWN()
local b = CFG.simBtn
if not b then return false end
local ok, v = pcall(MTH(b, "IsShown"), b)
return (ok and v) and true or false
end
function UP_DT_CFG_LISTINFO()
local out = { tab = (CFG.tab or 1) }
local L = (type(UP_BUFF_LISTS) == "function") and UP_BUFF_LISTS() or { wN = 0, bN = 0, pN = 0 }
out.wN, out.bN, out.pN = tonumber(L.wN) or 0, tonumber(L.bN) or 0, tonumber(L.pN) or 0
local c = CFG.cont and CFG.cont[6]
out.hasContainer = (c ~= nil)
return out
end
function UP_DT_CFG_GEOM()
local rows, pitch, h = CFG.tabGeom(CFG.tab)
return { tab = CFG.tab, rows = rows, pitch = pitch, height = h }
end
function UP_DT_CFG_ROWCOUNT()
local out = {}
local i
for i = 1, 6 do
local c = CFG.cont and CFG.cont[i]
out[i] = (c and tonumber(c.__rows)) or 0
end
return out
end
function UP_DT_CFG_TABS()
local out = { tab = CFG.tab or 1 }
local i
for i = 1, 6 do
local c = CFG.cont and CFG.cont[i]
out[i] = (c and c:IsShown()) and true or false
end
return out
end
function UP_DT_CFG_OPEN()
if not CFG.f then
local f = CreateFrame("Frame", "UplusDTCfg", UIParent)
f:SetWidth(430) f:SetHeight(100 + 5 * 34 + 64)   -- 高度按当前选项卡的行数算
local c0 = dtC()
if type(c0.x) == "number" and type(c0.y) == "number" then
pcall(f.SetPoint, f, "CENTER", UIParent, "CENTER", c0.x, c0.y)
else
pcall(f.SetPoint, f, "CENTER", UIParent, "CENTER", 0, 40)
end
pcall(f.SetFrameStrata, f, "DIALOG")
pcall(f.SetFrameLevel, f, 200)
pcall(f.EnableMouse, f, true)
-- 拖动：整个窗口都能拖（这台客户端 Frame 收不到鼠标事件、StartMoving 还会回弹）
-- 做法：铺一层和窗口等大的透明 Button 当拖动层，层级压在控件下面，
-- 点在选项卡/加减号上照旧是点控件，点在空白处就是拖窗口。
local U = Uplus
local handle = CreateFrame("Button", "UplusDTCfgHandle", f)
pcall(handle.SetAllPoints, handle, f)
pcall(handle.SetFrameLevel, handle, 201)
pcall(handle.EnableMouse, handle, true)
f.dragHandle = handle
if U and U.MakeCenterDrag then
U.MakeCenterDrag(f, handle, function()
local c = dtC()
return tonumber(c.x) or 0, tonumber(c.y) or 0
end, function(nx, ny)
local c = dtC()
if U.ClampCenterOf then nx, ny = U.ClampCenterOf(f, nx, ny) end
c.x, c.y = math.floor(nx + 0.5), math.floor(ny + 0.5)
if U.Save then pcall(U.Save) end
pcall(f.ClearAllPoints, f)
pcall(f.SetPoint, f, "CENTER", UIParent, "CENTER", c.x, c.y)
end)
end

-- 背景：跟 Uplus 主面板同一套（UI-Tooltip 暗底 + 2px 金线 + 细阴影）
if type(f.SetBackdrop) == "function" then
pcall(f.SetBackdrop, f, {
bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
tile = true, tileSize = 16, edgeSize = 12,
insets = { left = 4, right = 4, top = 4, bottom = 4 },
})
pcall(f.SetBackdropColor, f, 0.04, 0.04, 0.06, 0.82)
pcall(f.SetBackdropBorderColor, f, 0.28, 0.24, 0.16, 1)
end
local GOLD_EDGE = { 0.85, 0.70, 0.35, 0.95 }
local function goldLine(pt1, rt1, rx1, rx2, pt2, rt2, rx3, rx4, w, h)
local t = f:CreateTexture(nil, "OVERLAY")
t:SetTexture(GOLD_EDGE[1], GOLD_EDGE[2], GOLD_EDGE[3], GOLD_EDGE[4])
pcall(t.SetPoint, t, pt1, f, rt1, rx1, rx2)
pcall(t.SetPoint, t, pt2, f, rt2, rx3, rx4)
if w then pcall(t.SetWidth, t, w) end
if h then pcall(t.SetHeight, t, h) end
return t
end
f.goldEdges = {
goldLine("TOPLEFT", "TOPLEFT", 0, 0, "TOPRIGHT", "TOPRIGHT", 0, 0, nil, 2),
goldLine("BOTTOMLEFT", "BOTTOMLEFT", 0, 0, "BOTTOMRIGHT", "BOTTOMRIGHT", 0, 0, nil, 2),
goldLine("TOPLEFT", "TOPLEFT", 0, 0, "BOTTOMLEFT", "BOTTOMLEFT", 0, 0, 2, nil),
goldLine("TOPRIGHT", "TOPRIGHT", 0, 0, "BOTTOMRIGHT", "BOTTOMRIGHT", 0, 0, 2, nil),
}
local bg = f:CreateTexture(nil, "BACKGROUND")
pcall(bg.SetPoint, bg, "TOPLEFT", f, "TOPLEFT", 0, 0)
pcall(bg.SetPoint, bg, "BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
bg:SetTexture(0, 0, 0, 0.15)
f.bgTex = bg
local title = f:CreateFontString(nil, "OVERLAY")
pcall(title.SetFont, title, fontPath(), 18, "")
pcall(title.SetPoint, title, "TOP", f, "TOP", 0, -10)
pcall(title.SetText, title, "状态监控")
-- ===== 选项卡：减益 / 增益 / 重点 / 减益外观 / 增益外观 / 名单 =====
local TAB_ROWS = { 7, 5, 8, 7, 7, 13 }
CFG.tab = tonumber(CFG.tab) or 1
if CFG.tab < 1 or CFG.tab > 6 then CFG.tab = 1 end
CFG.cont = CFG.cont or {}
local tabButtons = {}
-- 底部按钮的引用（applyTab 里要按页改显示/文字，这里先声明）
local simBtnRef, resetBtnRef
local function cfgHeight(tab)
  return 100 + (TAB_ROWS[tab] or 5) * ROW_H + 64
end
local function layoutRows(c, pitch)
  local list = c and c.__rowObjs
  if not list then return end
  local i, n = 1, table.getn(list)
  for i = 1, n do
    local r = list[i]
    local cy = -((i - 1) * pitch + pitch / 2)
    if r.fs then pcall(r.fs.ClearAllPoints, r.fs) pcall(r.fs.SetPoint, r.fs, "LEFT", c, "TOPLEFT", 18, cy) end
    if r.val then pcall(r.val.ClearAllPoints, r.val) pcall(r.val.SetPoint, r.val, "CENTER", c, "TOPLEFT", 268, cy) end
    if r.minus then pcall(r.minus.ClearAllPoints, r.minus) pcall(r.minus.SetPoint, r.minus, "CENTER", c, "TOPLEFT", 336, cy) end
    if r.plus then pcall(r.plus.ClearAllPoints, r.plus) pcall(r.plus.SetPoint, r.plus, "CENTER", c, "TOPLEFT", 380, cy) end
  end
end
-- 页高弹性：先按标准 34px 行距算，放不下就压行距（最低 22px），窗口高度跟着变
local function tabGeom(tab)
  local c = CFG.cont and CFG.cont[tab]
  local rows = (c and tonumber(c.__rows)) or 0
  local uh = 768
  if UIParent and UIParent.GetHeight then
    local ok, v = pcall(MTH(UIParent, "GetHeight"), UIParent)
    if ok and tonumber(v) and tonumber(v) > 0 then uh = tonumber(v) end
  end
  -- 可用高度：留出标题/选项卡/底部按钮，再按行数决定行距（最低 16px）
  local limit = math.max(240, uh * 0.94)
  local pitch = ROW_H
  if rows > 0 then
    local maxPitch = math.floor((limit - 190) / rows)
    if maxPitch < pitch then pitch = math.max(16, maxPitch) end
  end
  local h = 126 + rows * pitch + 64
  if h > limit then h = math.floor(limit) end
  return rows, pitch, h
end
CFG.tabGeom = tabGeom
local function applyTab()
  local i
  for i = 1, 6 do
    if CFG.cont[i] then
      if i == CFG.tab then CFG.cont[i]:Show() else CFG.cont[i]:Hide() end
    end
    local b = tabButtons[i]
    if b and b.fs then
      if i == CFG.tab then
        pcall(b.fs.SetTextColor, b.fs, 1.00, 0.82, 0.00)
      else
        pcall(b.fs.SetTextColor, b.fs, 0.72, 0.72, 0.55)
      end
    end
  end
  if CFG.refreshLists then pcall(CFG.refreshLists) end
  if simBtnRef then
    if CFG.tab == 6 then
      pcall(simBtnRef.Hide, simBtnRef)
    else
      pcall(simBtnRef.Show, simBtnRef)
    end
  end
  if resetBtnRef and resetBtnRef.fs then
    pcall(resetBtnRef.fs.SetText, resetBtnRef.fs, (CFG.tab == 6) and "清空名单" or "恢复本页默认")
  end
  local rows, pitch, h = tabGeom(CFG.tab)
  if CFG.cont[CFG.tab] then layoutRows(CFG.cont[CFG.tab], pitch) end
  pcall(f.SetHeight, f, h)
end
CFG.applyTab = applyTab
local TAB_NAMES = { "减益", "增益", "重点", "减益外观", "增益外观", "名单" }
local i
for i = 1, 6 do
  local c = CreateFrame("Frame", nil, f)
  c:SetWidth(430) c:SetHeight(260)
  pcall(c.SetFrameLevel, c, 205)
  pcall(c.SetPoint, c, "TOPLEFT", f, "TOPLEFT", 0, -94)
  CFG.cont[i] = c
  c:Hide()
  local b = CreateFrame("Button", nil, f)
  b:SetWidth(126) b:SetHeight(26)
  pcall(b.SetFrameLevel, b, 210)
  pcall(b.SetPoint, b, "TOPLEFT", f, "TOPLEFT",
       18 + ((i - 1) % 3) * 135, -34 - math.floor((i - 1) / 3) * 30)
  local fs = cfgSkin(b, 15)
  pcall(b.SetText, b, TAB_NAMES[i])
  b.fs = fs
  b:SetScript("OnClick", function()
    CFG.tab = i
    applyTab()
  end)
  tabButtons[i] = b
end

local c1, c2 = CFG.cont[1], CFG.cont[2]
local c3 = CFG.cont[6]   -- 名单页显示在页签 6
local c4, c5 = CFG.cont[4], CFG.cont[5]
local c6 = CFG.cont[3]   -- 重点页显示在页签 3

-- ===== 名单页：上方输入框，下面黑/白/重点三列 =====
c3.__rows = 13
local listEdit, listWhite, listBlack
local function btn(parent, x, y, w, h, text, onClick)
  local b = CreateFrame("Button", nil, parent)
  b:SetWidth(w) b:SetHeight(h)
  pcall(b.SetPoint, b, "TOPLEFT", parent, "TOPLEFT", x, y)
  local fs = cfgSkin(b, 14)
  pcall(b.SetText, b, text)
  b:SetScript("OnClick", onClick)
  b.fs = fs
  return b
end
local function ensureInput()
  if listEdit then return end
  listEdit = CreateFrame("EditBox", "UplusBuffListInput", c3)
  listEdit:SetWidth(280) listEdit:SetHeight(26)
  pcall(listEdit.SetFrameLevel, listEdit, 215)
  pcall(listEdit.SetPoint, listEdit, "TOPLEFT", c3, "TOPLEFT", 18, -8)
  if listEdit.SetAutoFocus then pcall(listEdit.SetAutoFocus, listEdit, false) end
  if listEdit.SetFont then pcall(listEdit.SetFont, listEdit, fontPath(), 14, "") end
  if listEdit.SetTextInsets then pcall(listEdit.SetTextInsets, listEdit, 6, 6, 0, 0) end
  -- 客户端主题会把 EditBox 文字画成深色，不显式给亮色在深色底上看不见
  if listEdit.SetTextColor then pcall(listEdit.SetTextColor, listEdit, 1.00, 0.95, 0.78) end
  if listEdit.SetHighlightColor then pcall(listEdit.SetHighlightColor, listEdit, 1.00, 0.85, 0.40) end
  -- 不画整框：只在底部压一条金线标明输入位置
  local line = listEdit:CreateTexture(nil, "OVERLAY")
  pcall(line.SetPoint, line, "BOTTOMLEFT", listEdit, "BOTTOMLEFT", 0, 0)
  pcall(line.SetPoint, line, "BOTTOMRIGHT", listEdit, "BOTTOMRIGHT", 0, 0)
  pcall(line.SetHeight, line, 2)
  line:SetTexture(0.85, 0.70, 0.35, 0.95)
  listEdit.goldLine = line
  -- 客户端不画 EditBox 自己的文字，也不保证子文字在 EditBox 上层；
  -- 单独开一层压过输入框，再用 FontString 显示文字。
  local textLayer = CreateFrame("Frame", nil, c3)
  pcall(textLayer.SetPoint, textLayer, "TOPLEFT", listEdit, "TOPLEFT", 0, 0)
  pcall(textLayer.SetPoint, textLayer, "BOTTOMRIGHT", listEdit, "BOTTOMRIGHT", 0, 0)
  pcall(textLayer.SetFrameLevel, textLayer, 216)
  pcall(textLayer.EnableMouse, textLayer, false)
  listEdit.textLayer = textLayer
  local ph = textLayer:CreateFontString(nil, "OVERLAY")
  if ph.SetFont then pcall(ph.SetFont, ph, fontPath(), 13, "") end
  pcall(ph.SetPoint, ph, "LEFT", listEdit, "LEFT", 6, 0)
  pcall(ph.SetText, ph, "输入 Buff 名字")
  if ph.SetTextColor then pcall(ph.SetTextColor, ph, 0.55, 0.53, 0.48) end
  listEdit.placeholder = ph
  local shownText = textLayer:CreateFontString(nil, "OVERLAY")
  if shownText.SetFont then pcall(shownText.SetFont, shownText, fontPath(), 14, "") end
  pcall(shownText.SetPoint, shownText, "LEFT", listEdit, "LEFT", 6, 0)
  if shownText.SetJustifyH then pcall(shownText.SetJustifyH, shownText, "LEFT") end
  if shownText.SetTextColor then pcall(shownText.SetTextColor, shownText, 1.00, 0.95, 0.78) end
  listEdit.textOverlay = shownText
  local listFocused = false
  local lastListText
  local function syncListEditText()
    local t = ""
    if listEdit.GetText then
      local o, v = pcall(MTH(listEdit, "GetText"), listEdit)
      if o and type(v) == "string" then t = v end
    end
    if shownText.SetText and t ~= lastListText then
      lastListText = t
      pcall(shownText.SetText, shownText, t)
    end
    if ph.Show and ph.Hide then
      if (not listFocused) and t == "" then pcall(ph.Show, ph) else pcall(ph.Hide, ph) end
    end
  end
  if listEdit.SetScript then
    listEdit:SetScript("OnEditFocusGained", function()
      listFocused = true
      syncListEditText()
    end)
    listEdit:SetScript("OnEditFocusLost", function()
      listFocused = false
      syncListEditText()
    end)
    listEdit:SetScript("OnTextChanged", function() syncListEditText() end)
  end
  if textLayer.SetScript then
    local acc = 0
    textLayer:SetScript("OnUpdate", function(elapsed)
      acc = acc + (tonumber(elapsed) or 0)
      if acc < 0.05 then return end
      acc = 0
      if listEdit.IsShown then
        local ok, v = pcall(MTH(listEdit, "IsShown"), listEdit)
        if ok and not v then return end
      end
      syncListEditText()
    end)
  end
  syncListEditText()
end
local refreshLists
local function addTo(kind)
  ensureInput()
  local t
  if listEdit and listEdit.GetText then local o, v = pcall(MTH(listEdit, "GetText"), listEdit) if o then t = v end end
  if t and t ~= "" and type(UP_BUFF_ADD) == "function" then
    pcall(UP_BUFF_ADD, kind, t)
    if listEdit.SetText then pcall(listEdit.SetText, listEdit, "") end
  end
  if refreshLists then refreshLists() end
end
ensureInput()
btn(c3, 18, -40, 120, 26, "加入黑名单", function() addTo("black") end)
btn(c3, 146, -40, 120, 26, "加入白名单", function() addTo("white") end)
btn(c3, 274, -40, 120, 26, "加入重点", function() addTo("priority") end)

-- 增益时间过滤：剩余超过 N 秒的不显示，之后降到 N 以下也不再出现（0 = 关）
-- 位置：和「加入白/黑名单」同一行，靠右（x 274..440）
local timeLbl = c3:CreateFontString(nil, "OVERLAY")
if timeLbl.SetFont then pcall(timeLbl.SetFont, timeLbl, fontPath(), 13, "") end
pcall(timeLbl.SetPoint, timeLbl, "TOPLEFT", c3, "TOPLEFT", 18, -79)
pcall(timeLbl.SetText, timeLbl, "增益过滤(秒)")

local timeEdit = CreateFrame("EditBox", "UplusBuffTimeInput", c3)
pcall(timeEdit.SetWidth, timeEdit, 56)
pcall(timeEdit.SetHeight, timeEdit, 26)
if timeEdit.SetFrameLevel then pcall(timeEdit.SetFrameLevel, timeEdit, 215) end
pcall(timeEdit.SetPoint, timeEdit, "TOPLEFT", c3, "TOPLEFT", 116, -74)
if timeEdit.SetFont then pcall(timeEdit.SetFont, timeEdit, fontPath(), 14, "") end
if timeEdit.SetTextInsets then pcall(timeEdit.SetTextInsets, timeEdit, 6, 6, 0, 0) end
if timeEdit.SetMaxLetters then pcall(timeEdit.SetMaxLetters, timeEdit, 4) end
if timeEdit.SetAutoFocus then pcall(timeEdit.SetAutoFocus, timeEdit, false) end
-- 客户端主题会把 EditBox 文字按默认色画，深色底上等于看不见，这里显式给亮色
if timeEdit.SetTextColor then pcall(timeEdit.SetTextColor, timeEdit, 1.00, 0.95, 0.78) end
if timeEdit.SetHighlightColor then pcall(timeEdit.SetHighlightColor, timeEdit, 1.00, 0.85, 0.40) end
local tline = timeEdit:CreateTexture(nil, "OVERLAY")
pcall(tline.SetPoint, tline, "BOTTOMLEFT", timeEdit, "BOTTOMLEFT", 0, 0)
pcall(tline.SetPoint, tline, "BOTTOMRIGHT", timeEdit, "BOTTOMRIGHT", 0, 0)
pcall(tline.SetHeight, tline, 2)
tline:SetTexture(0.85, 0.70, 0.35, 0.95)
timeEdit.goldLine = tline
local timeLayer = CreateFrame("Frame", nil, c3)
pcall(timeLayer.SetPoint, timeLayer, "TOPLEFT", timeEdit, "TOPLEFT", 0, 0)
pcall(timeLayer.SetPoint, timeLayer, "BOTTOMRIGHT", timeEdit, "BOTTOMRIGHT", 0, 0)
pcall(timeLayer.SetFrameLevel, timeLayer, 216)
pcall(timeLayer.EnableMouse, timeLayer, false)
timeEdit.textLayer = timeLayer
local timeShownText = timeLayer:CreateFontString(nil, "OVERLAY")
if timeShownText.SetFont then pcall(timeShownText.SetFont, timeShownText, fontPath(), 14, "") end
pcall(timeShownText.SetPoint, timeShownText, "LEFT", timeEdit, "LEFT", 6, 0)
if timeShownText.SetJustifyH then pcall(timeShownText.SetJustifyH, timeShownText, "LEFT") end
if timeShownText.SetTextColor then pcall(timeShownText.SetTextColor, timeShownText, 1.00, 0.95, 0.78) end
timeEdit.textOverlay = timeShownText
local lastTimeText
local function syncTimeEditText()
  local t = ""
  if timeEdit.GetText then
    local o, v = pcall(MTH(timeEdit, "GetText"), timeEdit)
    if o and type(v) == "string" then t = v end
  end
  if timeShownText.SetText and t ~= lastTimeText then
    lastTimeText = t
    pcall(timeShownText.SetText, timeShownText, t)
  end
end
if timeEdit.SetScript then
  timeEdit:SetScript("OnTextChanged", function() syncTimeEditText() end)
end
if timeLayer.SetScript then
  local acc = 0
  timeLayer:SetScript("OnUpdate", function(elapsed)
    acc = acc + (tonumber(elapsed) or 0)
    if acc < 0.05 then return end
    acc = 0
    if timeEdit.IsShown then
      local ok, v = pcall(MTH(timeEdit, "IsShown"), timeEdit)
      if ok and not v then return end
    end
    syncTimeEditText()
  end)
end
syncTimeEditText()

local showTimeVal      -- 前向声明：applyTime 里要用（定义在下面）

local function timeSay(t)
  if Uplus and Uplus.Say then pcall(Uplus.Say, t) end
end

local function applyTime()
  if type(UP_BUFF_TIME_SET) ~= "function" then
    timeSay("增益过滤：buff 监控未加载")
    return
  end
  local t = ""
  if timeEdit.GetText then
    local o, v = pcall(timeEdit.GetText, timeEdit)
    if o and type(v) == "string" then t = v end
  end
  local n = tonumber(t) or 0
  if n < 0 then n = 0 end
  pcall(UP_BUFF_TIME_SET, n)
  if timeEdit.SetText then pcall(timeEdit.SetText, timeEdit, tostring(n)) end
  syncTimeEditText()
  if refreshLists then refreshLists() end
  if showTimeVal then showTimeVal() end
  if n > 0 then
    timeSay("增益过滤：剩余超过 " .. n .. " 秒的不显示，之后也不再出现")
  else
    timeSay("增益过滤：已关闭")
  end
end
if timeEdit.SetScript then
  timeEdit:SetScript("OnEnterPressed", function() applyTime() end)
  timeEdit:SetScript("OnEditFocusLost", function() applyTime() end)
end
local timeApply = btn(c3, 178, -74, 48, 26, "应用", applyTime)
local timeOff = btn(c3, 230, -74, 34, 26, "关", function()
  if type(UP_BUFF_TIME_SET) == "function" then pcall(UP_BUFF_TIME_SET, 0) end
  if timeEdit.SetText then pcall(timeEdit.SetText, timeEdit, "0") end
  syncTimeEditText()
  if refreshLists then refreshLists() end
  if showTimeVal then showTimeVal() end
  timeSay("增益过滤：已关闭")
end)

-- 当前值另画一份（客户端主题可能让 EditBox 里的字看不见）
local timeVal = c3:CreateFontString(nil, "OVERLAY")
if timeVal.SetFont then pcall(timeVal.SetFont, timeVal, fontPath(), 13, "") end
pcall(timeVal.SetPoint, timeVal, "TOPLEFT", c3, "TOPLEFT", 282, -79)
if timeVal.SetTextColor then pcall(timeVal.SetTextColor, timeVal, 1.00, 0.82, 0.00) end

showTimeVal = function()
  if not timeVal or not timeVal.SetText then return end
  local cur = (type(UP_BUFF_TIME_GET) == "function") and (UP_BUFF_TIME_GET() or 0) or 0
  if cur < 0 then cur = 0 end
  pcall(timeVal.SetText, timeVal, (cur > 0) and ("当前 " .. cur .. " 秒") or "不过滤")
end

-- 供测试/诊断取用
local PTIME_UI = { edit = timeEdit, apply = timeApply, off = timeOff, value = timeVal,
  sync = showTimeVal }
function UP_DT_BUFFTIME_UI() return PTIME_UI end

-- 两列标题
local colH1 = c3:CreateFontString(nil, "OVERLAY")
if colH1.SetFont then pcall(colH1.SetFont, colH1, fontPath(), 13, "") end
pcall(colH1.SetPoint, colH1, "TOPLEFT", c3, "TOPLEFT", 18, -106)
pcall(colH1.SetText, colH1, "增益黑名单")
local colH2 = c3:CreateFontString(nil, "OVERLAY")
if colH2.SetFont then pcall(colH2.SetFont, colH2, fontPath(), 13, "") end
pcall(colH2.SetPoint, colH2, "TOPLEFT", c3, "TOPLEFT", 153, -106)
pcall(colH2.SetText, colH2, "增益白名单")
local colH3 = c3:CreateFontString(nil, "OVERLAY")
if colH3.SetFont then pcall(colH3.SetFont, colH3, fontPath(), 13, "") end
pcall(colH3.SetPoint, colH3, "TOPLEFT", c3, "TOPLEFT", 288, -106)
pcall(colH3.SetText, colH3, "重点监控")

-- 三列条目（点一下就删掉）
local function makeCol(x, w)
  local rows = {}
  local k
  for k = 1, 10 do
    local b = CreateFrame("Button", nil, c3)
    b:SetWidth(w or 126) b:SetHeight(22)
    pcall(b.SetPoint, b, "TOPLEFT", c3, "TOPLEFT", x, -132 - (k - 1) * 24)
    local fs = b:CreateFontString(nil, "OVERLAY")
    if fs.SetFont then pcall(fs.SetFont, fs, fontPath(), 13, "") end
    pcall(fs.SetPoint, fs, "LEFT", b, "LEFT", 0, 0)
    b.fs = fs
    b:Hide()
    rows[k] = b
  end
  return rows
end
local rowsBlack = makeCol(18, 126)
local rowsWhite = makeCol(153, 126)
local rowsPriority = makeCol(288, 126)

refreshLists = function()
  local L = (type(UP_BUFF_LISTS) == "function") and UP_BUFF_LISTS() or { white = {}, black = {}, priority = {}, wN = 0, bN = 0, pN = 0 }
  pcall(colH1.SetText, colH1, "增益黑名单（" .. tostring(L.bN or 0) .. "）")
  pcall(colH2.SetText, colH2, "增益白名单（" .. tostring(L.wN or 0) .. "）")
  pcall(colH3.SetText, colH3, "重点监控（" .. tostring(L.pN or 0) .. "）")
  local function fill(rows, list, kind)
    local k
    for k = 1, table.getn(rows) do
      local b = rows[k]
      local name = list[k]
      if name then
        pcall(b.fs.SetText, b.fs, name .. "  |cff7a7a7a×|r")
        b:SetScript("OnClick", function()
          if type(UP_BUFF_REMOVE) == "function" then pcall(UP_BUFF_REMOVE, kind, name) end
          refreshLists()
        end)
        b:Show()
      else
        b:Hide()
      end
    end
  end
  fill(rowsBlack, L.black or {}, "black")
  fill(rowsWhite, L.white or {}, "white")
  fill(rowsPriority, L.priority or {}, "priority")
  -- 阈值输入框同步当前值；正在输入就别覆盖
  if type(UP_BUFF_TIME_GET) == "function" and timeEdit and timeEdit.SetText then
    local focused = false
    if type(timeEdit.HasFocus) == "function" then
      local ok, v = pcall(timeEdit.HasFocus, timeEdit)
      focused = (ok and v) or false
    end
    if not focused then
      local cur = UP_BUFF_TIME_GET() or 0
      if cur < 0 then cur = 0 end
      pcall(timeEdit.SetText, timeEdit, tostring(cur))
      syncTimeEditText()
    end
  end
  if showTimeVal then showTimeVal() end
end
CFG.refreshLists = refreshLists
refreshLists()

-- BuffTimer.lua 没加载时也不能报错
local function bOn() return (type(UP_BUFF_ENABLED) == "function") and UP_BUFF_ENABLED() end
local function bSet(v) if type(UP_BUFF_SET) == "function" then pcall(UP_BUFF_SET, v) end end
local function bCfg(k, v) if type(UP_BUFF_CFG_SET) == "function" then pcall(UP_BUFF_CFG_SET, k, v) end end

-- ---- 减益（目标 debuff 窗口）----
CFG.rows.on = cfgRow(c1, 0, "启用", function() return UP_DT_ENABLED() and 1 or 0 end,
function() UP_DT_SET(not UP_DT_ENABLED()) end,
function(v) return (v ~= 0) and "开" or "关" end)
CFG.rows.n = cfgRow(c1, 34, "个数（1~20）", function() return dtC().n end,
function(d) UP_DT_CFG_SET("n", dtC().n + d) end, function(v) return tostring(v) end)
CFG.rows.cd = cfgRow(c1, 68, "倒计时", function() return dtC().cd end,
function() UP_DT_CFG_SET("cd", (dtC().cd ~= 0) and 0 or 1) end,
function(v) return (v ~= 0) and "开" or "关" end)
CFG.rows.anchor = cfgRow(c1, 102, "位置锚点", function() return dtC().anchor end,
function(d)
local a = dtC().anchor + d
if a > 4 then a = 1 elseif a < 1 then a = 4 end
UP_DT_CFG_SET("anchor", a)
end,
function(v) return ({ "目标姓名版下方", "目标框体下方", "屏幕中央", "不显示" })[math.max(1, math.min(4, v))] or "?" end)
CFG.rows.tf = cfgRow(c1, 136, "头像上数字", function() return dtC().tf end,
function() UP_DT_CFG_SET("tf", (dtC().tf ~= 0) and 0 or 1) end,
function(v) return (v ~= 0) and "开" or "关" end)
CFG.rows.noIcon = cfgRow(c1, 170, "显示图标", function() return dtC().noIcon end,
function() UP_DT_CFG_SET("noIcon", (dtC().noIcon == 0) and 1 or 0) end,
function(v) return (v == 0) and "开" or "关" end)
CFG.rows.onlyMine = cfgRow(c1, 204, "只显示自己的", function() return dtC().onlyMine end,
function() UP_DT_CFG_SET("onlyMine", (dtC().onlyMine == 0) and 1 or 0) end,
function(v) return (v ~= 0) and "开" or "关" end)
CFG.rows.perRow = cfgRow(c4, 0, "每行最多（1~8）", function() return dtC().perRow end,
function(d) UP_DT_CFG_SET("perRow", dtC().perRow + d) end, function(v) return tostring(v) end)
CFG.rows.font = cfgRow(c4, 34, "字号（7~32）", function() return dtC().font end,
function(d) UP_DT_CFG_SET("font", dtC().font + d) end, function(v) return tostring(v) end)
CFG.rows.sp = cfgRow(c4, 68, "图标间距（0~16）", function() return dtC().sp end,
function(d) UP_DT_CFG_SET("sp", dtC().sp + d) end, function(v) return tostring(v) end)
CFG.rows.dir = cfgRow(c4, 102, "排列方向", function() return dtC().dir end,
function() UP_DT_CFG_SET("dir", (dtC().dir == 2) and 1 or 2) end,
function(v) return (v == 2) and "向上" or "向下" end)
CFG.rows.icon = cfgRow(c4, 136, "debuff 图标大小（32~64）", function() return dtC().icon end,
function(d) UP_DT_CFG_SET("icon", dtC().icon + d) end, function(v) return tostring(v) end)
CFG.rows.ox = cfgRow(c4, 170, "debuff X 偏移", function() return dtC().ox end,
function(d) UP_DT_CFG_SET("ox", dtC().ox + d * 5) end, function(v) return tostring(v) end)
CFG.rows.oy = cfgRow(c4, 204, "debuff Y 偏移", function() return dtC().oy end,
function(d) UP_DT_CFG_SET("oy", dtC().oy + d * 2) end, function(v) return tostring(v) end)

-- ---- 增益（玩家 Buff 监控窗口）----
CFG.rows.bOn = cfgRow(c2, 0, "启用窗口", function() return bOn() and 1 or 0 end,
function() bSet(not bOn()) end,
function(v) return (v ~= 0) and "开" or "关" end)
CFG.rows.bN = cfgRow(c2, 34, "最多显示（1~16）", function() return dtC().bN or 8 end,
function(d) bCfg("bN", (tonumber(dtC().bN) or 8) + d) end,
function(v) return tostring(v) end)
CFG.rows.bTimed = cfgRow(c2, 68, "只显示有计时的", function() return dtC().bOnlyTimed or 1 end,
function() bCfg("bOnlyTimed", ((tonumber(dtC().bOnlyTimed) or 1) == 1) and 0 or 1) end,
function(v) return (tonumber(v) ~= 0) and "开" or "关" end)
CFG.rows.bCombat = cfgRow(c2, 374, "只在战斗中显示", function() return dtC().bCombatOnly or 0 end,
function() bCfg("bCombatOnly", ((tonumber(dtC().bCombatOnly) or 0) == 1) and 0 or 1) end,
function(v) return (tonumber(v) ~= 0) and "开" or "关" end)
CFG.rows.bPerRow = cfgRow(c5, 0, "每行最多（1~8）", function() return dtC().bPerRow or 8 end,
function(d) bCfg("bPerRow", (tonumber(dtC().bPerRow) or 8) + d) end,
function(v) return tostring(v) end)
CFG.rows.bFont = cfgRow(c5, 34, "字号（7~32）", function() return dtC().bFont or 12 end,
function(d) bCfg("bFont", (tonumber(dtC().bFont) or 12) + d) end,
function(v) return tostring(v) end)
CFG.rows.bSp = cfgRow(c5, 68, "图标间距（0~16）", function() return dtC().bSp or 4 end,
function(d) bCfg("bSp", (tonumber(dtC().bSp) or 4) + d) end,
function(v) return tostring(v) end)
CFG.rows.bDir = cfgRow(c5, 102, "排列方向", function() return dtC().bDir or 1 end,
function() bCfg("bDir", ((tonumber(dtC().bDir) or 1) == 2) and 1 or 2) end,
function(v) return (tonumber(v) == 2) and "向上" or "向下" end)
CFG.rows.bIcon = cfgRow(c5, 136, "buff 图标大小（32~64）", function() return dtC().bIcon or 32 end,
function(d) bCfg("bIcon", (tonumber(dtC().bIcon) or 32) + d) end,
function(v) return tostring(v) end)
local function bPos() if type(UP_BUFF_POS) == "function" then return UP_BUFF_POS() end return 0, 0 end
CFG.rows.bx = cfgRow(c5, 170, "buff X 偏移", function() return (bPos()) end,
function(d) if type(UP_BUFF_MOVE) == "function" then UP_BUFF_MOVE(d * 5, 0) end end,
function(v) return tostring(v) end)
CFG.rows.by = cfgRow(c5, 204, "buff Y 偏移", function() local _, y = bPos() return y end,
function(d) if type(UP_BUFF_MOVE) == "function" then UP_BUFF_MOVE(0, d * 2) end end,
function(v) return tostring(v) end)
CFG.rows.bOnlyMine = cfgRow(c2, 408, "只显示自己的", function() return (tonumber(dtC().bOnlyMine) ~= 0) and 1 or 0 end,
function() bCfg("bOnlyMine", ((tonumber(dtC().bOnlyMine) or 1) == 1) and 0 or 1) end,
function(v) return (tonumber(v) ~= 0) and "开" or "关" end)
local function pPos()
  if type(UP_BUFF_PRIORITY_POS) == "function" then return UP_BUFF_PRIORITY_POS() end
  return 0, 90
end
CFG.rows.pOn = cfgRow(c6, 0, "启用重点", function() return (tonumber(dtC().pOn) ~= 0) and 1 or 0 end,
function() bCfg("pOn", ((tonumber(dtC().pOn) or 1) == 1) and 0 or 1) end,
function(v) return (tonumber(v) ~= 0) and "开" or "关" end)
CFG.rows.pIcon = cfgRow(c6, 34, "重点图标大小（32~64）", function() return dtC().pIcon or 32 end,
function(d) bCfg("pIcon", (tonumber(dtC().pIcon) or 32) + d) end,
function(v) return tostring(v) end)
CFG.rows.pCombat = cfgRow(c6, 68, "只在战斗中显示", function() return dtC().pCombatOnly or 0 end,
function() bCfg("pCombatOnly", ((tonumber(dtC().pCombatOnly) or 0) == 1) and 0 or 1) end,
function(v) return (tonumber(v) ~= 0) and "开" or "关" end)
CFG.rows.pFont = cfgRow(c6, 102, "重点字号（7~32）", function() return dtC().pFont or 12 end,
function(d) bCfg("pFont", (tonumber(dtC().pFont) or 12) + d) end,
function(v) return tostring(v) end)
CFG.rows.pSp = cfgRow(c6, 136, "重点图标间距（0~16）", function() return dtC().pSp or 4 end,
function(d) bCfg("pSp", (tonumber(dtC().pSp) or 4) + d) end,
function(v) return tostring(v) end)
CFG.rows.pPerRow = cfgRow(c6, 170, "显示图标（1~5）", function() return math.min(5, tonumber(dtC().pPerRow) or 5) end,
function(d) bCfg("pPerRow", math.min(5, (tonumber(dtC().pPerRow) or 5)) + d) end,
function(v) return tostring(v) end)
CFG.rows.px = cfgRow(c6, 204, "重点监控 X 偏移", function() return (pPos()) end,
function(d) if type(UP_BUFF_PRIORITY_MOVE) == "function" then UP_BUFF_PRIORITY_MOVE(d * 5, 0) end end,
function(v) return tostring(v) end)
CFG.rows.py = cfgRow(c6, 238, "重点监控 Y 偏移", function() local _, y = pPos() return y end,
function(d) if type(UP_BUFF_PRIORITY_MOVE) == "function" then UP_BUFF_PRIORITY_MOVE(0, d * 2) end end,
function(v) return tostring(v) end)
-- 名单行：一行标签 + 一个按钮
local function cfgBtnRow(parent, y, label, btnText, onClick)
  if parent then parent.__rows = (parent.__rows or 0) + 1 end
  local cy = -(y + ROW_H / 2)
  local fs = parent:CreateFontString(nil, "OVERLAY")
  pcall(fs.SetFont, fs, fontPath(), 15, "")
  pcall(fs.SetPoint, fs, "LEFT", parent, "TOPLEFT", 18, cy)
  pcall(fs.SetText, fs, label)
  local b = CreateFrame("Button", nil, parent)
  b:SetWidth(96) b:SetHeight(26)
  pcall(b.SetPoint, b, "CENTER", parent, "TOPLEFT", 336, cy)
  local bfs = cfgSkin(b, 15)
  pcall(b.SetText, b, btnText)
  b:SetScript("OnClick", onClick)
  if parent then
    parent.__rowObjs = parent.__rowObjs or {}
    parent.__rowObjs[table.getn(parent.__rowObjs) + 1] = { fs = fs, val = bfs, minus = b }
  end
  return function()
    local L = (type(UP_BUFF_LISTS) == "function") and UP_BUFF_LISTS() or { wN = 0, bN = 0 }
    local ok, v = pcall(fs.SetText, fs, string.format("%s（白 %d / 黑 %d）", label, tonumber(L.wN) or 0, tonumber(L.bN) or 0))
  end
end
local function bPos() if type(UP_BUFF_POS) == "function" then return UP_BUFF_POS() end return 0, 0 end

applyTab()

-- 清空名单前的二次确认
local function ConfirmFrame()
  local c = CFG.confirm
  if c then return c end
  c = CreateFrame("Frame", "UplusListConfirm", UIParent)
  c:SetWidth(300) c:SetHeight(120)
  pcall(c.SetFrameStrata, c, "FULLSCREEN_DIALOG")
  pcall(c.SetFrameLevel, c, 230)
  pcall(c.EnableMouse, c, true)
  pcall(c.SetPoint, c, "CENTER", UIParent, "CENTER", 0, 40)
  if type(c.SetBackdrop) == "function" then
    pcall(c.SetBackdrop, c, {
      bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
      edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
      tile = true, tileSize = 16, edgeSize = 12,
      insets = { left = 4, right = 4, top = 4, bottom = 4 },
    })
    pcall(c.SetBackdropColor, c, 0.04, 0.04, 0.06, 0.96)
    pcall(c.SetBackdropBorderColor, c, 0.28, 0.24, 0.16, 1)
  end
  local fs = c:CreateFontString(nil, "OVERLAY")
  if fs.SetFont then pcall(fs.SetFont, fs, fontPath(), 15, "") end
  pcall(fs.SetPoint, fs, "TOP", c, "TOP", 0, -20)
  pcall(fs.SetText, fs, "确定清空黑/白/重点名单？")
  local ok = CreateFrame("Button", nil, c)
  ok:SetWidth(100) ok:SetHeight(28)
  pcall(ok.SetPoint, ok, "BOTTOMLEFT", c, "BOTTOMLEFT", 24, 16)
  local okfs = cfgSkin(ok, 14)
  pcall(ok.SetText, ok, "清空")
  local cancel = CreateFrame("Button", nil, c)
  cancel:SetWidth(100) cancel:SetHeight(28)
  pcall(cancel.SetPoint, cancel, "BOTTOMRIGHT", c, "BOTTOMRIGHT", -24, 16)
  local cfs = cfgSkin(cancel, 14)
  pcall(cancel.SetText, cancel, "取消")
  ok:SetScript("OnClick", function()
    if c.onOK then pcall(c.onOK) end
    pcall(c.Hide, c)
  end)
  cancel:SetScript("OnClick", function() pcall(c.Hide, c) end)
  c:Hide()
  CFG.confirm = c
  return c
end
local function ClearListsNow()
  if type(UP_BUFF_CLEAR) == "function" then
    pcall(UP_BUFF_CLEAR, "white")
    pcall(UP_BUFF_CLEAR, "black")
    pcall(UP_BUFF_CLEAR, "priority")
  end
  if CFG.refreshLists then pcall(CFG.refreshLists) end
end
function UP_DT_CFG_CONFIRM_OK()
  local c = CFG.confirm
  if not c or not c.onOK then return false end
  pcall(c.onOK)
  if c.Hide then pcall(c.Hide, c) end
  return true
end
local reset = CreateFrame("Button", nil, f)
pcall(reset.SetFrameLevel, reset, 210) reset:SetWidth(110) reset:SetHeight(32)
pcall(reset.SetPoint, reset, "BOTTOMLEFT", f, "BOTTOMLEFT", 18, 14)
reset.fs = cfgSkin(reset, 15)
resetBtnRef = reset pcall(reset.SetText, reset, "\230\129\162\229\164\141\230\156\172\233\161\181")
reset:SetScript("OnClick", function()
if CFG.tab == 6 then
-- 清空名单要二次确认
local c = ConfirmFrame()
c.onOK = ClearListsNow
pcall(c.Show, c)
return
end
if type(UP_DT_CFG_RESET_TAB) == "function" then
UP_DT_CFG_RESET_TAB(CFG.tab)
else
UP_DT_CFG_SET("reset")
end
for _, rf in pairs(CFG.rows) do if rf then rf() end end
end)
local simBtn = CreateFrame("Button", nil, f) simBtn:SetWidth(110) simBtn:SetHeight(32)
pcall(simBtn.SetFrameLevel, simBtn, 210)
pcall(simBtn.SetPoint, simBtn, "BOTTOM", f, "BOTTOM", 0, 14)
cfgSkin(simBtn, 15) pcall(simBtn.SetText, simBtn, "\230\168\161\230\139\159")
simBtn:SetScript("OnClick", function()
if CFG.tab == 2 or CFG.tab == 5 then
if type(UP_BUFF_SIM_ACTIVE) == "function" and UP_BUFF_SIM_ACTIVE() then
pcall(UP_BUFF_SIM, 0)
say("增益监控窗：模拟已停")
elseif not (type(UP_BUFF_ENABLED) == "function" and UP_BUFF_ENABLED()) then
say("增益监控窗：功能当前关闭 → 先在状态监控里打开「启用窗口」")
else
pcall(UP_BUFF_SIM, 10)
say("增益监控窗：模拟 10 秒（假图标占位，不含真实值）")
end
return
end
if CFG.tab == 3 then
if type(UP_BUFF_PRIORITY_SIM_ACTIVE) == "function" and UP_BUFF_PRIORITY_SIM_ACTIVE() then
pcall(UP_BUFF_PRIORITY_SIM, 0)
say("重点监控窗：模拟已停")
elseif not (type(UP_BUFF_PRIORITY_ENABLED) == "function" and UP_BUFF_PRIORITY_ENABLED()) then
say("重点监控窗：功能当前关闭 → 先在状态监控里打开「启用重点」")
else
pcall(UP_BUFF_PRIORITY_SIM, 10)
say("重点监控窗：模拟 10 秒（假图标占位，不含真实值）")
end
return
end
if sim.stopAt > now() then
sim.stopAt = 0 say("\231\155\174\230\160\135 debuff \229\134\183\229\141\180\230\151\182\233\151\180\239\188\154\230\168\161\230\139\159\229\183\178\229\129\156")
elseif not UP_DT_ENABLED() then

say("\231\155\174\230\160\135 debuff \229\134\183\229\141\180\230\151\182\233\151\180\239\188\154\229\138\159\232\131\189\229\189\147\229\137\141\229\133\179\233\151\173 \226\135\146 \229\133\136\229\156\168\229\183\165\229\133\183\231\174\177\229\139\190\228\184\138\227\128\140\231\155\174\230\160\135 debuff \229\134\183\229\141\180\230\151\182\233\151\180\227\128\141\239\188\140\230\168\161\230\139\159\230\137\141\228\188\154\231\148\168\229\135\186\230\157\165")
else
sim.stopAt = now() + 10
sim.n = math.max(1, math.min(MAX_SHOW, dtC().n))
say("\231\155\174\230\160\135 debuff \229\134\183\229\141\180\230\151\182\233\151\180\239\188\154\230\168\161\230\139\159 10 \231\167\146\239\188\136\229\129\135\230\149\176\230\141\174\239\188\155\228\188\154\232\175\157\230\128\129\239\188\140\228\184\141\230\148\185\231\156\159\229\128\188\239\188\137")
end
end)
simBtnRef = simBtn
CFG.simBtn = simBtn
applyTab()
local close2 = CreateFrame("Button", nil, f) close2:SetWidth(110) close2:SetHeight(32)
pcall(close2.SetFrameLevel, close2, 210)
pcall(close2.SetPoint, close2, "BOTTOMRIGHT", f, "BOTTOMRIGHT", -18, 14)
cfgSkin(close2, 15) pcall(close2.SetText, close2, "\229\133\179\233\151\173")
close2:SetScript("OnClick", function() pcall(f.Hide, f) sim.stopAt = 0 end)
if CFG.applyTab then pcall(CFG.applyTab) end
CFG.f = f
end
sim.stopAt = 0
for _, rf in pairs(CFG.rows) do if rf then pcall(rf) end end
if CFG.applyTab then pcall(CFG.applyTab) end
pcall(CFG.f.Show, CFG.f)
return true
end

local dtRow = function(r, it)
if type(r) ~= "table" then return false end
r.get = function() return UP_DT_ENABLED() end
r.set = function(v) UP_DT_SET(v and true or false) end
if type(r.extra) == "table" and type(r.extra.Hide) == "function" then r.extra:Hide() end
if type(r.add) == "table" and type(r.add.text) == "table" and type(r.add.btn) == "table" then
r.add.text:SetText(L("DT_BTN_CFG", "\233\133\141\231\189\174"))
r.add.btn:Show()
r.add.btn:SetScript("OnClick", function() UP_DT_CFG_OPEN() end)
end
if type(r.clr) == "table" and type(r.clr.text) == "table" and type(r.clr.btn) == "table" then
r.clr.text:SetText(L("DT_BTN_STATE", "\231\138\182\230\128\129"))
r.clr.btn:Show()
r.clr.btn:SetScript("OnEnter", function()
local tip = _G["GameTooltip"]
if not tip or type(tip.SetOwner) ~= "function" or type(tip.AddLine) ~= "function" then return end
pcall(tip.SetMinimumWidth, tip, 320)
pcall(tip.SetOwner, tip, r.clr.btn, "ANCHOR_RIGHT")
if type(tip.ClearLines) == "function" then pcall(tip.ClearLines, tip) end
local s = UP_DEBUFF_STATE()
local c = s.cfg
pcall(tip.AddLine, tip, L("DT_BTN_STATE", "\231\138\182\230\128\129"), 1, 0.85, 0.30)
pcall(tip.AddLine, tip, string.format("\231\155\174\230\160\135\239\188\154%s \239\189\156 \230\157\161\230\149\176\239\188\154%d \239\189\156 \230\151\182\233\149\191\232\161\168\239\188\154%s",
tostring(s.target or "\230\151\160"), s.entries, s.hasTable and "\229\156\168" or "\231\188\186"), 0.80, 0.90, 1.00)
pcall(tip.AddLine, tip, string.format("\229\143\130\230\149\176\239\188\154\228\184\170\230\149\176=%d \230\175\143\232\161\140=%d \229\155\190\230\160\135=%d \229\173\151\229\143\183=%d \233\151\180\232\183\157=%d",
c.n, c.perRow, c.icon, c.font, c.sp), 0.80, 0.90, 1.00)
pcall(tip.Show, tip)
end)
r.clr.btn:SetScript("OnLeave", function()
local tip = _G["GameTooltip"]
if tip and type(tip.Hide) == "function" then pcall(tip.Hide, tip) end
end)
r.clr.btn:SetScript("OnClick", function() UP_DT_CMD("debuff") end)
end
return true
end

local DT_ROWS = rawget(_G, "UP_TB_MOD_ROWS")
if type(DT_ROWS) ~= "table" then DT_ROWS = {} rawset(_G, "UP_TB_MOD_ROWS", DT_ROWS) end
DT_ROWS["debuffTimer"] = dtRow

local pxAt, lastPx = 0, nil
local f = CreateFrame("Frame")
local function dtTick()
local t = now()
if (t - lastTick) < TICK then return end
lastTick = t
if not UP_DT_ENABLED() then
if built then dtHideBoth() end
return
end

if not built then dtBuild() end

if t >= nextScan then
local busy = false
for _ in pairs(entries) do busy = true break end
nextScan = t + (busy and TICK or SLOW_TICK)

if not pcall(dtScanBoth) then nextScan = 0 return end
end
pcall(dtPaint)

pxAt = (pxAt or 0) + 1
if pxAt >= 10 then
pxAt = 0
local v = px(22)
if lastPx and math.abs(v - lastPx) > 0.4 then
lastPx = v
dtRebuild()
elseif not lastPx then
lastPx = v
end
end
end

dtRun = function(on)
if type(f.SetScript) ~= "function" then tickOn = false return end
if on then
pcall(f.SetScript, f, "OnUpdate", dtTick)
else
pcall(f.SetScript, f, "OnUpdate", nil)
end
tickOn = on and true or false
end
dtPurge = function()

for k in pairs(entries) do entries[k] = nil end
for i = 1, table.getn(pending) do pending[i] = nil end
pending = {}
for k in pairs(overlayTxt) do overlayTxt[k] = nil end

for _, fs0 in pairs(overlays) do if fs0 then pcall(fs0.Hide, fs0) end end
for k in pairs(texFrames) do texFrames[k] = nil end
lastTarget, mapAt, mapTarget, mapN = nil, -1, nil, -1
DT_OVMAP, DT_OVDEBUG = nil, nil
dtHideBoth()
built = false
anchored = nil
stat.ovPruned = stat.ovPruned or 0
end

local ev = CreateFrame("Frame")
local evAt = 0
ev:RegisterEvent("PLAYER_ENTERING_WORLD")
ev:RegisterEvent("DISPLAY_SIZE_CHANGED")
ev:SetScript("OnEvent", function()
local t = now()
if (t - evAt) < 0.5 then return end
evAt = t
worldIn = true
if UP_DT_ENABLED() then
dtRebuild()

end
end)

UP_DT_INSTALL()

function UP_DIAG_AURA()
local say = function(m) if type(UP_SAY_FORCE) == "function" then pcall(UP_SAY_FORCE, m) else print(m) end end
if type(UnitDebuff) ~= "function" then say("AURA \232\175\138\230\150\173\239\188\154UnitDebuff \228\184\141\229\156\168") return end
local nowT = (type(GetTime) == "function") and GetTime() or 0
local n = 0
say(string.format("AURA \232\175\138\230\150\173\239\188\154UnitDebuff=%s \194\183 UnitAura=%s \194\183 \229\188\128\229\133\179=%s",
tostring(type(UnitDebuff)), tostring(type(UnitAura)), tostring(type(UP_DT_ENABLED) == "function" and UP_DT_ENABLED() or "?")))
for i = 1, 16 do
local ok, tex, apps = pcall(UnitDebuff, "target", i)
if not ok or not tex then break end
n = n + 1
local line = string.format("#%d tex=%s apps=%s", i, tostring(tex and "\230\156\137" or "\230\151\160"), tostring(apps))
if type(UnitAura) == "function" then

local ok2, nm2, rk2, ic2, cnt2, dtype, dur, exp = pcall(UnitAura, "target", i, "HARMFUL")
if ok2 then
local left = "?"
if type(dur) == "number" and type(exp) == "number" and dur > 0 and exp > nowT then
left = string.format("%.1f", exp - nowT)
elseif type(dur) == "number" and dur == 0 then left = "0(\230\151\160\232\174\161\230\151\182)"
end
line = line .. string.format(" \239\189\156type=%s dur=%s exp=%s \229\137\169\228\189\153=%s", tostring(dtype), tostring(dur), tostring(exp), left)
else
line = line .. " \239\189\156UnitAura \232\176\131\231\148\168\229\164\177\232\180\165"
end
end
say(line)
if n >= 10 then break end
end
if n == 0 then say("AURA \232\175\138\230\150\173\239\188\154\231\155\174\230\160\135\232\186\171\228\184\138\230\178\161\230\156\137 debuff\239\188\136\229\133\136\231\187\153\231\155\174\230\160\135\230\140\130\228\184\128\228\184\170\229\134\141\231\156\139\239\188\137") end
return n
end

-- 冲突弹窗异步选择后，重刷配置窗口里的“启用”等行和底部按钮
function UPT.RefreshDTCfg()
if not CFG.f then return end
if CFG.f.IsShown and not CFG.f:IsShown() then return end
for _, rf in pairs(CFG.rows) do if rf then pcall(rf) end end
if CFG.applyTab then pcall(CFG.applyTab) end
end
