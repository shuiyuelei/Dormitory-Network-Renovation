# ============================================================================
#  以太网 tx hang 第二阶段验证
#
#  背景：第一阶段（关 EEE / Green / GigaLite / 流控 / ASPM）无效。
#        实测 发送 342 字节 / 接收 0 字节，tx hang 仍每 18 秒复发。
#        这个组合指向物理层单向链路，不是驱动省电问题。
#
#  本脚本做一件事：把速率强制到 100 Mbps 全双工。
#  100BASE-TX 只用 2 对线（1/2 发送，3/6 接收），1000BASE-T 要 4 对全双工。
#  若 100M 下能拿到 IP → 千兆相关线对有问题（网线/水晶头/端口）
#  若 100M 下仍 tx hang → 网卡 PHY 或驱动问题
#
#  用法：右键 -> 使用 PowerShell 运行
# ============================================================================

$NIC   = "以太网"
$stamp = Get-Date -Format "yyyyMMdd_HHmmss"
$dir   = Split-Path -Parent $MyInvocation.MyCommand.Path
if (-not $dir) { $dir = (Get-Location).Path }
$log   = Join-Path $dir "stage2-$stamp.log"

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

W "=== 第二阶段验证开始 ==="

# ---------- 备份速率设置 ----------
$cur = Get-NetAdapterAdvancedProperty -Name $NIC -RegistryKeyword '*SpeedDuplex' -ErrorAction SilentlyContinue
W "[备份] 当前速率设置: $($cur.DisplayValue) (RegistryValue=$($cur.RegistryValue))"

$evBefore = @(Get-WinEvent -FilterHashtable @{LogName='System'; ProviderName='rt68cx21'; Id=9} -ErrorAction SilentlyContinue)
W "[基线] tx hang 累计: $($evBefore.Count)"

# ---------- 强制 100 Mbps 全双工 ----------
$ok = $false
foreach ($try in @(
    @{ Mode='DisplayValue';   V='100 Mbps 全双工' },
    @{ Mode='DisplayValue';   V='100 Mbps Full Duplex' },
    @{ Mode='RegistryValue';  V=4 }
)) {
    try {
        if ($try.Mode -eq 'DisplayValue') {
            Set-NetAdapterAdvancedProperty -Name $NIC -RegistryKeyword '*SpeedDuplex' -DisplayValue $try.V -NoRestart -ErrorAction Stop
        } else {
            Set-NetAdapterAdvancedProperty -Name $NIC -RegistryKeyword '*SpeedDuplex' -RegistryValue $try.V -NoRestart -ErrorAction Stop
        }
        W "[改] 速率 -> 100 Mbps 全双工 (通过 $($try.Mode)=$($try.V))"
        $ok = $true
        break
    } catch {
        W "[重试] $($try.Mode)=$($try.V) 失败: $($_.Exception.Message)"
    }
}
if (-not $ok) {
    W "[致命] 无法设置速率，脚本中止"
    Read-Host "按回车退出"
    exit 1
}

# ---------- 重启网卡 ----------
W "[动作] 重启网卡 ..."
Restart-NetAdapter -Name $NIC -ErrorAction Stop
Start-Sleep -Seconds 3

$link = (Get-NetAdapter -Name $NIC).LinkSpeed
W "[链路] 当前协商速率: $link"

# ---------- 主动触发 DHCP ----------
W "[动作] 触发 DHCP 续租 ..."
$renew = (ipconfig /renew $NIC 2>&1 | Out-String)
Add-Content -Path $log -Value $renew -Encoding UTF8
W "[DHCP] 返回: $($renew.Trim())"

# ---------- 观察 60 秒 ----------
W "[等待] 观察 60 秒 ..."
Start-Sleep -Seconds 60

$evAfter = @(Get-WinEvent -FilterHashtable @{LogName='System'; ProviderName='rt68cx21'; Id=9} -ErrorAction SilentlyContinue)
$newCnt  = $evAfter.Count - $evBefore.Count

$adapter = Get-NetAdapter -Name $NIC -ErrorAction SilentlyContinue
$ipcfg   = Get-NetIPConfiguration -InterfaceAlias $NIC -ErrorAction SilentlyContinue
$stats   = Get-NetAdapterStatistics -Name $NIC -ErrorAction SilentlyContinue
$ipv4    = ($ipcfg.IPv4Address.IPAddress) -join ', '
$gw      = ($ipcfg.IPv4DefaultGateway.NextHop) -join ', '

W "===== 结果 ====="
W "协商速率      : $($adapter.LinkSpeed)"
W "tx hang 新增  : $newCnt"
W "IPv4 地址     : $ipv4"
W "默认网关      : $gw"
W "发送字节      : $($stats.SentBytes)"
W "接收字节      : $($stats.ReceivedBytes)"

if ($ipv4 -and $ipv4 -notmatch '^169\.254\.') {
    W ""
    W ">>> 100M 下拿到正常 IP。"
    W ">>> 结论：网线或墙上网口存在千兆相关线对（4/5、7/8）故障。"
    W ">>> 动作：换一根 Cat5e/Cat6 成品网线；不行就报修墙上网口。"
    W ">>> 日常可用 100M 应急，但千兆跑不起来。"
} elseif ($newCnt -gt 0) {
    W ""
    W ">>> 100M 下仍然 tx hang（新增 $newCnt 次）。"
    W ">>> 结论：不是线缆速率协商问题，问题在网卡 PHY / 驱动 / 主板。"
    W ">>> 下一步：更新 Realtek 8168 驱动，或换 USB 网卡验证。"
} else {
    W ""
    W ">>> 100M 下 tx hang 停止，但仍未拿到 IP。"
    W ">>> 结论：本机网卡已正常，问题在校园网侧（端口未开通 / 需认证 / MAC 未登记）。"
    W ">>> 动作：联系网络中心确认端口状态。"
}

W ""
W "===== 回滚 ====="
W "  Set-NetAdapterAdvancedProperty -Name '$NIC' -RegistryKeyword '*SpeedDuplex' -RegistryValue $($cur.RegistryValue) -NoRestart"
W "  Restart-NetAdapter -Name '$NIC'"
W ""
Write-Host "日志: $log" -ForegroundColor Cyan
Read-Host "按回车退出"
