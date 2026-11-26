# ============================================================================
#  Realtek PCIe GbE "tx hang" 修复脚本
#  目标网卡：以太网 (Realtek PCIe GbE Family Controller, 驱动 1168.21.903.2024)
#
#  问题：驱动每 18-22 秒报一次 Event ID 9 "reset by tx hang"，
#        收发字节恒为 0，DHCP Discover 发不出去，IP 落到 169.254.x.x。
#
#  本脚本做的事（全部可回滚）：
#    1. 备份当前网卡高级属性到 CSV
#    2. 关闭 节能以太网(EEE) / 环保节能(Green Ethernet) / Gigabit Lite
#    3. 关闭 流控制(Flow Control)
#    4. 关闭 PCIe 链接状态电源管理(ASPM)，交流+直流都关
#    5. 重启网卡，等 60 秒，对比 tx hang 新增数量与 IP 获取情况
#
#  用法：右键此文件 -> 使用 PowerShell 运行；或在管理员 PowerShell 里
#        & "本文件路径"
#  回滚：见脚本末尾
# ============================================================================

$NIC   = "以太网"
$stamp = Get-Date -Format "yyyyMMdd_HHmmss"
$dir   = Split-Path -Parent $MyInvocation.MyCommand.Path
if (-not $dir) { $dir = (Get-Location).Path }
$log   = Join-Path $dir "fix-eth-$stamp.log"

function W([string]$m) {
    $line = "[{0}] {1}" -f (Get-Date -Format "HH:mm:ss"), $m
    Write-Host $line
    Add-Content -Path $log -Value $line -Encoding UTF8
}

# ---------- 自我提权 ----------
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
           ).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    Write-Host "需要管理员权限，正在请求提权（会弹 UAC）..." -ForegroundColor Yellow
    Start-Process powershell.exe -Verb RunAs -ArgumentList @(
        "-NoProfile", "-ExecutionPolicy", "Bypass", "-NoExit", "-File", "`"$PSCommandPath`""
    )
    exit
}

W "=== 开始，日志: $log ==="

# ---------- 1. 备份 ----------
$backup = Join-Path $dir "eth-adv-backup-$stamp.csv"
try {
    Get-NetAdapterAdvancedProperty -Name $NIC | Export-Csv $backup -NoTypeInformation -Encoding UTF8
    W "[备份] 高级属性已导出: $backup"
} catch {
    W "[备份] 失败: $($_.Exception.Message)"
}

# ---------- 2. 基线 ----------
$evBefore = @(Get-WinEvent -FilterHashtable @{LogName='System'; ProviderName='rt68cx21'; Id=9} -ErrorAction SilentlyContinue)
W "[基线] 历史 tx hang 事件总数: $($evBefore.Count)"

# ---------- 3. 关闭省电/卸载特性 ----------
# RegistryKeyword -> (值, 说明)
$tweaks = @(
    @{ K='*EEE';                V='0'; N='节能以太网 EEE' },
    @{ K='EnableGreenEthernet'; V='0'; N='环保节能 Green Ethernet' },
    @{ K='GigaLite';            V='0'; N='Gigabit Lite' },
    @{ K='*FlowControl';        V='0'; N='流控制 Flow Control' },
    @{ K='AdvancedEEE';         V='0'; N='Advanced EEE' }
)

foreach ($t in $tweaks) {
    $cur = Get-NetAdapterAdvancedProperty -Name $NIC -RegistryKeyword $t.K -ErrorAction SilentlyContinue
    if (-not $cur) {
        W "[跳过] $($t.N)（此驱动无该关键字）"
        continue
    }
    try {
        Set-NetAdapterAdvancedProperty -Name $NIC -RegistryKeyword $t.K -RegistryValue $t.V -NoRestart -ErrorAction Stop
        W "[改] $($t.N): $($cur.RegistryValue) -> $($t.V)"
    } catch {
        W "[失败] $($t.N): $($_.Exception.Message)"
    }
}

# ---------- 4. 关闭 PCIe ASPM ----------
try {
    powercfg /setacvalueindex SCHEME_CURRENT SUB_PCIEXPRESS ASPM 0 | Out-Null
    powercfg /setdcvalueindex SCHEME_CURRENT SUB_PCIEXPRESS ASPM 0 | Out-Null
    powercfg /setactive SCHEME_CURRENT | Out-Null
    W "[改] PCIe ASPM: 交流/直流 均设为 关闭"
} catch {
    W "[失败] PCIe ASPM: $($_.Exception.Message)"
}

# ---------- 5. 重启网卡 ----------
W "[动作] 重启网卡 $NIC ..."
try {
    Restart-NetAdapter -Name $NIC -ErrorAction Stop
    W "[动作] 网卡已重启"
} catch {
    W "[失败] 重启网卡: $($_.Exception.Message)"
}

# ---------- 6. 观察 60 秒 ----------
W "[等待] 观察 60 秒，看 tx hang 是否复发 ..."
Start-Sleep -Seconds 60

$evAfter = @(Get-WinEvent -FilterHashtable @{LogName='System'; ProviderName='rt68cx21'; Id=9} -ErrorAction SilentlyContinue)
$newCnt  = $evAfter.Count - $evBefore.Count

$adapter = Get-NetAdapter -Name $NIC -ErrorAction SilentlyContinue
$ipcfg   = Get-NetIPConfiguration -InterfaceAlias $NIC -ErrorAction SilentlyContinue
$stats   = Get-NetAdapterStatistics -Name $NIC -ErrorAction SilentlyContinue
$ipv4    = ($ipcfg.IPv4Address.IPAddress) -join ', '
$gw      = ($ipcfg.IPv4DefaultGateway.NextHop) -join ', '

W "===== 结果 ====="
W "链路速率      : $($adapter.LinkSpeed)"
W "tx hang 新增  : $newCnt"
W "IPv4 地址     : $ipv4"
W "默认网关      : $gw"
W "发送字节      : $($stats.SentBytes)"
W "接收字节      : $($stats.ReceivedBytes)"

if ($newCnt -eq 0 -and $ipv4 -and $ipv4 -notmatch '^169\.254\.') {
    W ""
    W ">>> 修复成功：tx hang 停止，已拿到正常 IP。打开浏览器测试上网。"
} elseif ($newCnt -eq 0) {
    W ""
    W ">>> tx hang 已停止，但仍未拿到 IP（还是 169.254）。"
    W ">>> 说明本机驱动层已正常，问题在校园网侧：端口未开通 / 需要认证 / MAC 未登记。"
    W ">>> 下一步：把这条结果截图给网络中心，或找宿管确认端口状态。"
} else {
    W ""
    W ">>> tx hang 仍在复发（新增 $newCnt 次），说明不是省电特性导致。"
    W ">>> 下一步按顺序试："
    W ">>>   1) 把速率强制到 100 Mbps 全双工（见下方命令）"
    W ">>>   2) 换一根 Cat5e 以上的成品网线"
    W ">>>   3) 换墙上另一个网口 / 换宿舍端口"
    W ">>>   4) 更新 Realtek 8168 驱动"
}

# ---------- 7. 追加诊断信息 ----------
W ""
W "===== 现场快照 ====="
W "--- 网卡高级属性（当前）---"
Get-NetAdapterAdvancedProperty -Name $NIC |
    Select-Object DisplayName, DisplayValue |
    Format-Table -AutoSize | Out-String -Width 200 | Add-Content $log -Encoding UTF8
Get-NetAdapterAdvancedProperty -Name $NIC |
    Select-Object DisplayName, DisplayValue |
    Format-Table -AutoSize

W "--- 近期 tx hang 时间点（最近 5 条）---"
$evAfter | Select-Object -First 5 TimeCreated |
    Format-Table -AutoSize | Out-String | Add-Content $log -Encoding UTF8

Write-Host ""
Write-Host "完整日志已保存: $log" -ForegroundColor Cyan
Write-Host ""
Write-Host "===== 回滚方法（如需）=====" -ForegroundColor Yellow
Write-Host "  # 恢复网卡高级属性（按备份 CSV 手工改回）"
Write-Host "  Import-Csv '$backup' | ForEach-Object {"
Write-Host "      Set-NetAdapterAdvancedProperty -Name '$NIC' -RegistryKeyword `$_.RegistryKeyword -RegistryValue `$_.RegistryValue -NoRestart"
Write-Host "  }"
Write-Host "  Restart-NetAdapter -Name '$NIC'"
Write-Host ""
Write-Host "  # 恢复 PCIe ASPM 默认（交流关闭/直流最大省电）"
Write-Host "  powercfg /setacvalueindex SCHEME_CURRENT SUB_PCIEXPRESS ASPM 0"
Write-Host "  powercfg /setdcvalueindex SCHEME_CURRENT SUB_PCIEXPRESS ASPM 2"
Write-Host "  powercfg /setactive SCHEME_CURRENT"
Write-Host ""
Write-Host "===== 备选：强制速率 =====" -ForegroundColor Yellow
Write-Host "  # 强制 1.0 Gbps 全双工"
Write-Host "  Set-NetAdapterAdvancedProperty -Name '$NIC' -RegistryKeyword '*SpeedDuplex' -RegistryValue 6 -NoRestart"
Write-Host "  Restart-NetAdapter -Name '$NIC'"
Write-Host "  # 若仍 tx hang，降到 100 Mbps 全双工（值 4）"
Write-Host "  Set-NetAdapterAdvancedProperty -Name '$NIC' -RegistryKeyword '*SpeedDuplex' -RegistryValue 4 -NoRestart"
Write-Host "  Restart-NetAdapter -Name '$NIC'"
Write-Host ""
Read-Host "按回车退出"
