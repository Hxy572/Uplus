-- Uplus 入口：命令、帮助
Uplus = Uplus or {}
local U = Uplus

function U.PrintHelp()
  U.Say(U.L("/up 打开设置｜/up move 移动模式｜/up chatbar 聊天栏｜/up marks 标记栏｜/up res 资源条｜/up resdiag 回蓝节拍诊断｜/up mclear 清除全部标记｜/up debuff debuff 参数｜/up char 角色诊断｜/up levels 等级前缀开关｜/up chatzone 区域前缀开关｜/up whoquery 自动who查询开关｜/up whohide 隐藏who结果行｜/up chatdiag 聊天诊断｜/up uuicast 施法条文字位置｜/up castdiag 施法条闪烁诊断｜/up errhide 隐藏屏幕错误提示｜/up errchat 错误提示转到聊天框｜/up err 错误提示状态｜/up dm 上/下马切换｜/up dmoff 只下马｜/up dmlist 背包坐骑｜/up dmset 名字 指定坐骑｜/up dmdiag 下马诊断｜/up dmtalk 过程提示开关｜/up dmauto 自动下马开关｜/up help 帮助"))
end

SLASH_UPLUS1 = "/up"
SLASH_UPLUS2 = "/uup"
SlashCmdList["UPLUS"] = function(msg)
  -- 参数要保留原大小写；只把“命令词”转小写比较
  local raw = string.gsub(msg or "", "^%s*(.-)%s*$", "%1")
  local msg = string.lower(raw)
  if msg == "move" then
    U.SetMove(not U.move)
  elseif msg == "help" then
    U.PrintHelp()
  elseif msg == "char" then
    if U.CharDiag then pcall(U.CharDiag) end
  elseif string.sub(msg, 1, 7) == "errhide" then
    if not U.ErrorModeSet then U.Say(U.L("错误提示模块未加载")) return end
    local tail = string.lower(string.sub(raw, 8))
    tail = string.gsub(tail, "^%s+", "")
    tail = string.gsub(tail, "%s+$", "")
    if tail == "on" or tail == U.L("开") then U.ErrorModeSet("hide")
    elseif tail == "off" or tail == U.L("关") then
      if U.ErrorMode() == "hide" then U.ErrorModeSet("show") end
    else
      U.ErrorModeSet((U.ErrorMode() == "hide") and "show" or "hide")
    end
    U.ErrorModeStatus()
  elseif string.sub(msg, 1, 7) == "errchat" then
    if not U.ErrorModeSet then U.Say(U.L("错误提示模块未加载")) return end
    local tail = string.lower(string.sub(raw, 8))
    tail = string.gsub(tail, "^%s+", "")
    tail = string.gsub(tail, "%s+$", "")
    if tail == "on" or tail == U.L("开") then U.ErrorModeSet("chat")
    elseif tail == "off" or tail == U.L("关") then
      if U.ErrorMode() == "chat" then U.ErrorModeSet("show") end
    else
      U.ErrorModeSet((U.ErrorMode() == "chat") and "show" or "chat")
    end
    U.ErrorModeStatus()
  elseif msg == "err" then
    if U.ErrorModeStatus then U.ErrorModeStatus() end
  elseif string.sub(msg, 1, 4) == "use " then
    local slot = tonumber((string.gsub(string.sub(raw, 5), "^%s*(.-)%s*$", "%1")))
    if not slot then
      U.Say(U.L("用法：/up use 13  或  /up use 14"))
    elseif U.TryUse and U.TryUse(slot) then
      -- 用掉了
    elseif U.UseWait and U.UseWait(slot) > 0 then
      U.Say(string.format(U.L("饰品还要 %.1f 秒才能再按"), U.UseWait(slot)))
    else
      U.Say(U.L("没有可用的饰品槽：") .. tostring(slot))
    end
  elseif string.sub(msg, 1, 11) == "usethrottle" then
    -- 命令词 11 个字母：带参数时要跳过后面的空格，不带参数时 string.sub 自动截断
    local sec = tonumber((string.gsub(string.sub(raw, 12), "^%s*(.-)%s*$", "%1")))
    if not sec then
      U.Say(string.format(U.L("饰品节流：%s 秒（/up usethrottle 3 修改，0 关闭）"),
        tostring(U.DB and U.DB.useThrottle or 2)))
    elseif U.SetUseThrottle and U.SetUseThrottle(sec) then
      U.Say(U.L("饰品节流已设为 ") .. tostring(sec) .. U.L(" 秒"))
    else
      U.Say(U.L("秒数要填 0 或正数"))
    end
  elseif string.sub(msg, 1, 6) == "natlat" then
    if U.NativeLatencyDiag then pcall(U.NativeLatencyDiag)
    else U.Say(U.L("延迟诊断未加载")) end
  elseif msg == "cfg" then
    if U.CfgDiag then U.CfgDiag() end
  elseif msg == "chatbar" then
    if U.ChatBarToggle then U.ChatBarToggle() else U.Say(U.L("聊天栏未加载")) end
  elseif string.sub(msg, 1, 8) == "castdiag" then
    if not U.CastDiag then U.Say(U.L("施法条诊断未加载")) return end
    local arg = tonumber((string.gsub(string.sub(raw, 9), "^%s*(.-)%s*$", "%1")))
    pcall(U.CastDiag, arg)
  elseif msg == "resdiag" then
    if U.ResRegenDiag then pcall(U.ResRegenDiag) else U.Say(U.L("资源条未加载")) end
  elseif msg == "res" then
    if U.ResToggle then U.ResToggle() else U.Say(U.L("资源条未加载")) end
  elseif msg == "marks" then
    if U.MarksToggle then U.MarksToggle() else U.Say(U.L("标记栏未加载")) end
  elseif msg == "mclear" then
    -- 全清按钮已从标记栏移除，逻辑还在：/up mclear
    if U.MarkClearAll then pcall(U.MarkClearAll) else U.Say(U.L("标记模块未加载")) end
  elseif msg == "lootwatch" then
    if U.LootWatchStart then pcall(U.LootWatchStart) else U.Say(U.L("拾取记录未加载")) end
  elseif msg == "lootdiag" then
    if U.LootDiag then pcall(U.LootDiag) else U.Say(U.L("拾取诊断未加载")) end
  elseif msg == "loot" then
    if U.LootReset then U.LootReset() else U.Say(U.L("拾取模块未加载")) end
  elseif msg == "snap" then
    if U.SnapDiag then U.SnapDiag() else U.Say(U.L("吸附未加载")) end
  elseif msg == "poison" then
    if U.WBApply then pcall(U.WBApply) else U.Say(U.L("附魔未加载")) end
  elseif msg == "wblog" then
    -- 打开/关闭附魔过程的聊天输出（默认关，不刷屏）
    U.DB.wbChat = not U.DB.wbChat
    if U.Save then pcall(U.Save) end
    U.Say(U.L("附魔提示：") .. (U.DB.wbChat and U.L("开") or U.L("关")))
  elseif msg == "who" then
    if U.WhoDiag then pcall(U.WhoDiag) else U.Say(U.L("查询窗诊断未加载")) end
  elseif msg == "levels" then
    U.DB.chatLevels = not (U.DB.chatLevels ~= false)
    if U.Save then pcall(U.Save) end
    U.Say(U.L("聊天等级前缀：") .. (U.DB.chatLevels and U.L("开") or U.L("关")) .. (Uplus.EHInstalled and Uplus.EHInstalled() and U.L("（EH 已安装，Uplus 不显示）") or ""))
  elseif msg == "chatzone" then
    U.DB.chatZones = not (U.DB.chatZones == true)
    if U.Save then pcall(U.Save) end
    U.Say(U.L("聊天区域前缀：") .. (U.DB.chatZones and U.L("开") or U.L("关")) .. (Uplus.EHInstalled and Uplus.EHInstalled() and U.L("（EH 已安装，Uplus 不显示）") or ""))
  elseif string.sub(msg, 1, 8) == "whoquery" then
    local tail = string.lower(string.sub(raw, 9))
    tail = string.gsub(tail, "^%s+", "")
    tail = string.gsub(tail, "%s+$", "")
    local on
    if tail == "on" or tail == U.L("开") then on = true
    elseif tail == "off" or tail == U.L("关") then on = false
    else on = not (U.DB.chatWhoQuery ~= false) end
    U.DB.chatWhoQuery = on
    if not on and U.ChatWhoCancel then pcall(U.ChatWhoCancel) end
    if U.Save then pcall(U.Save) end
    U.Say(U.L("自动 /who 查询：") .. (on and U.L("开") or U.L("关")) .. (Uplus.EHInstalled and Uplus.EHInstalled() and U.L("（EH 已加载，Uplus 不查询）") or ""))
  elseif string.sub(msg, 1, 7) == "whohide" then
    local tail = string.lower(string.sub(raw, 8))
    tail = string.gsub(tail, "^%s+", "")
    tail = string.gsub(tail, "%s+$", "")
    local on
    if tail == "on" or tail == U.L("开") then on = true
    elseif tail == "off" or tail == U.L("关") then on = false
    else on = not (U.DB.chatWhoHide ~= false) end
    U.DB.chatWhoHide = on
    if U.Save then pcall(U.Save) end
    U.Say(U.L("隐藏 /who 结果行：") .. (on and U.L("开") or U.L("关")) .. (Uplus.EHInstalled and Uplus.EHInstalled() and U.L("（EH 已加载，Uplus 不隐藏）") or ""))
  elseif msg == "dm" then
    if not U.DismountSmart then U.Say(U.L("下马助手未加载")) return end
    pcall(U.DismountSmart, false)
  elseif msg == "dmtalk" then
    U.DB.dmChat = not U.DB.dmChat
    if U.Save then pcall(U.Save) end
    U.Say(U.L("下马助手过程提示：") .. (U.DB.dmChat and U.L("开") or U.L("关")))
  elseif msg == "dmoff" then
    if not U.DismountDo then U.Say(U.L("下马助手未加载")) return end
    pcall(U.DismountDo, false)
  elseif msg == "dmlist" then
    if not U.DismountList then U.Say(U.L("下马助手未加载")) return end
    pcall(U.DismountList)
  elseif string.sub(msg, 1, 6) == "dmset " then
    if not U.DismountSet then U.Say(U.L("下马助手未加载")) return end
    local nm = string.gsub(string.sub(raw, 7), "^%s*(.-)%s*$", "%1")
    if nm == "" then U.Say(U.L("用法：/up dmset 迅捷棕马")) else U.DismountSet(nm) end
  elseif msg == "dmdiag" then
    if not U.DismountDiag then U.Say(U.L("下马助手未加载")) return end
    pcall(U.DismountDiag)
  elseif string.sub(msg, 1, 6) == "dmauto" then
    if not U.DismountAuto then U.Say(U.L("下马助手未加载")) return end
    local sub = string.gsub(string.sub(msg, 8), "^%s*(.-)%s*$", "%1")
    if sub == "on" then U.DismountAuto(true)
    elseif sub == "off" then U.DismountAuto(false)
    else U.DismountAuto(U.DB.dmAuto == false) end
  elseif msg == "chatdiag" then
    if U.ChatDiag then pcall(U.ChatDiag) else U.Say(U.L("聊天诊断未加载")) end
  elseif string.sub(msg, 1, 7) == "uuicast" then
    if not U.UUICastTextSet then U.Say(U.L("施法条文字模块未加载")) return end
    local tail = string.lower(string.sub(raw, 8))
    tail = string.gsub(tail, "^%s+", "")
    tail = string.gsub(tail, "%s+$", "")
    if tail == "on" or tail == U.L("开") then U.UUICastTextSet(true)
    elseif tail == "off" or tail == U.L("关") then U.UUICastTextSet(false)
    elseif tail == "" then U.UUICastTextSet(not U.UUICastTextOn())
    end
    U.UUICastTextStatus()
  elseif string.sub(msg, 1, 8) == "autobind" then
    -- 拾取绑定时自动点确定
    if U.BindConfirmSet then pcall(U.BindConfirmSet) else U.Say(U.L("绑定确认模块未加载")) end
  elseif string.sub(msg, 1, 5) == "stand" then
    -- 自动站立：/up stand / on / off / 状态（不做面板按钮）
    local tail = string.lower(string.sub(raw, 6))
    tail = string.gsub(tail, "^%s+", "")
    tail = string.gsub(tail, "%s+$", "")
    if tail == "on" or tail == U.L("开") then U.AutoStandSet(true)
    elseif tail == "off" or tail == U.L("关") then U.AutoStandSet(false)
    elseif tail == "" then U.AutoStandSet(not U.AutoStandEnabled())
    end
    if U.AutoStandStatus then U.AutoStandStatus() end
  elseif string.sub(msg, 1, 6) == "uuioff" then
    -- 诊断开关：停用可选的 UUI 适配（施法条文字、时钟接管、超距修正、拾取窗/轮盘/个人标记）；
    -- 动作条隐藏、选择器和 HUD 可见性信号仍保留，否则 Uplus 动作条会和 UUI 重叠或失效
    local tail = string.lower(string.sub(raw, 8))
    tail = string.gsub(tail, "^%s+", "")
    tail = string.gsub(tail, "%s+$", "")
    if tail == "on" then U.DB.uuiOff = true
    elseif tail == "off" then U.DB.uuiOff = false
    else U.DB.uuiOff = not U.DB.uuiOff end
    if U.Save then pcall(U.Save) end
    U.Say(U.L("UUI 可选适配：") .. (U.DB.uuiOff and U.L("关（/reload 生效）") or U.L("开（/reload 生效）")))
  elseif string.sub(msg, 1, 7) == "hideall" then
    -- 诊断用：把整个界面（UIParent 下所有东西）透明度切 0/1，看画面里的东西
    -- 到底是“界面”还是“世界场景”。再输一次恢复。
    if not U.__hideAllOn then
      U.__hideAllOn = true
      U.__hideAllAlpha = (UIParent and UIParent.GetAlpha and (select(1, pcall(U.Method(UIParent, "GetAlpha"), UIParent))) ) or 1
      if type(U.__hideAllAlpha) ~= "number" then U.__hideAllAlpha = 1 end
      pcall(UIParent.SetAlpha, UIParent, 0)
      U.Say(U.L("界面已全部隐藏（世界还在）。再输 /up hideall 恢复"))
    else
      U.__hideAllOn = nil
      pcall(UIParent.SetAlpha, UIParent, U.__hideAllAlpha or 1)
      U.Say(U.L("界面已恢复"))
    end
  elseif msg == "uplusoff" then
    -- 诊断用：把我们自己所有框体隐藏掉，看某些画面问题（如巨大阴影）是不是我们画的
    local list = {}
    local ok, f = pcall(EnumerateFrames)
    local guard = 0
    while ok and f and guard < 9000 do
      local okn, nm = pcall(U.Method(f, "GetName"), f)
      if okn and type(nm) == "string" and (string.sub(nm, 1, 5) == "Uplus" or string.sub(nm, 1, 6) == "UUPlus") then
        table.insert(list, nm)
        pcall(f.Hide, f)
      end
      local ok2, nf = pcall(EnumerateFrames, f)
      if not ok2 then break end
      f = nf
      guard = guard + 1
    end
    U.Say(U.L("已隐藏 ") .. tostring(table.getn(list)) .. U.L(" 个 Uplus 框体（/reload 恢复）：") .. table.concat(list, ", "))
  elseif msg == "textdiag" then
    if type(UP_DT_DUMP_REGIONS) == "function" then pcall(UP_DT_DUMP_REGIONS)
    else U.Say(U.L("debuff 计时未加载")) end
  elseif msg == "anchor" then
    local c = U.TimerCfg
    local v = type(c) == "table" and type(c.debuffCfg) == "table" and c.debuffCfg.anchor or "?"
    U.Say(U.L("锚点 当前值=") .. tostring(v))
    U.Say(U.L("可选 1 姓名版下方 / 2 姓名版上方 / 3 目标框下方 / 4 屏幕中央"))
  elseif string.find(msg, "^buffadd ") then
    if type(UP_BUFF_ADD) == "function" then pcall(UP_BUFF_ADD, "white", string.sub(raw, 9))
    else U.Say(U.L("buff 监控未加载")) end
  elseif string.find(msg, "^buffblack ") then
    if type(UP_BUFF_ADD) == "function" then pcall(UP_BUFF_ADD, "black", string.sub(raw, 11))
    else U.Say(U.L("buff 监控未加载")) end
  elseif msg == "bufflist" then
    if type(UP_BUFF_LISTS) == "function" then
      local L = UP_BUFF_LISTS()
      U.Say(U.L("白名单(") .. tostring(L.wN) .. ")：" .. ((L.wN > 0) and table.concat(L.white, " / ") or U.L("空（= 显示全部）")))
      U.Say(U.L("黑名单(") .. tostring(L.bN) .. ")：" .. ((L.bN > 0) and table.concat(L.black, " / ") or U.L("空")))
    else U.Say(U.L("buff 监控未加载")) end
  elseif msg == "buffadd" or msg == "buffadd " then
    if type(UP_BUFF_INPUT) == "function" then pcall(UP_BUFF_INPUT, "white") end
  elseif string.find(msg, "^bufftime") then
    -- 增益时间过滤：剩余超过 N 秒的不显示，之后降到 N 以下也不再显示
    if type(UP_BUFF_TIME_SET) ~= "function" or type(UP_BUFF_TIME_GET) ~= "function" then
      U.Say(U.L("buff 监控未加载"))
    else
      local arg = string.gsub(raw, "^bufftime%s*", "")
      if arg == "" then
        local v = UP_BUFF_TIME_GET()
        U.Say(U.L("增益时间过滤：") .. ((v and v > 0) and (v .. U.L(" 秒（更长的过滤掉，之后不再显示）")) or U.L("关（不过滤）")))
        U.Say(U.L("用法 /up bufftime 60；/up bufftime 0 关闭"))
      else
        local v = UP_BUFF_TIME_SET(arg)
        U.Say(U.L("增益时间过滤已设为 ") .. tostring(v) .. U.L(" 秒") .. ((v == 0) and U.L("（关闭）") or U.L("（超过的不显示，且之后不再显示）")))
      end
    end
  elseif msg == "buffdiag" then
    if type(UP_BUFF_DIAG) == "function" then pcall(UP_BUFF_DIAG)
    else U.Say(U.L("buff 监控未加载")) end
  elseif msg == "debuff" then
    if type(UP_DT_CFG_OPEN) == "function" then pcall(UP_DT_CFG_OPEN)
    else U.Say(U.L("debuff 计时未加载")) end
  elseif msg == "np" then
    if type(UP_NP_DIAG) == "function" then pcall(UP_NP_DIAG) else U.Say(U.L("姓名版诊断未加载")) end
  elseif msg == "diag" then
    if U.Diag then U.Diag() else U.Say(U.L("诊断未加载")) end
  else
    if U.OpenPanel then U.OpenPanel() else U.Say(U.L("面板未加载")) end
  end
end
