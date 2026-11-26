# ============================================================================
#  以太网 tx hang 第三阶段：速率协商阶梯测试
#
#  背景：
#    - 链路 1 Gbps 稳定，今天 0 次链路断开事件（施工未影响物理连接）
#    - 但 TX 队列每 18 秒卡死一次，RX 恒为 0
#    - 已排除：省电特性(EEE/Green/GigaLite)、流控、PCIe ASPM、驱动变更、系统更新
#
#  本脚本依次测试两种强制速率配置，找出能正常工作的协商模式：
#    阶段 A：强制 1.0 Gbps 全双工（排除自协商不匹配）
#    阶段 B：强制 100 Mbps 全双工（排除千兆线对故障）
#
#  用法：右键 -> 使用 PowerShell 运行（会弹 UAC）
#  耗时：约 2.5 分钟（含两次 40 秒观察）
# ============================================================================

$NIC   = "以太网"
$stamp = Get-Date -Format "yyyyMMdd_HHmmss"
$dir   = Split-Path -Parent $MyInvocation.MyCommand.Path
if (-not $dir) { $dir = (Get-Location).Path }
$log   = Join-Path $dir "stage3-$stamp.log"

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

W "=== 第三阶段：速率阶梯测试 ==="

$orig = Get-NetAdapterAdvancedProperty -Name $NIC -RegistryKeyword '*SpeedDuplex' -ErrorAction SilentlyContinue
W "[备份] 原始速率设置: $($orig.DisplayValue) (RV=$($orig.RegistryValue))"

$logPath = "$env:TEMP\eth_stage3_result.txt"
"" | Out-File $logPath -Encoding utf8

# ---------- 工具函数 ----------
function Set-Speed([array]$Candidates, [string]$Label) {
    foreach ($c in $Candidates) {
        try {
            if ($c.Mode -eq 'D') {
                Set-NetAdapterAdvancedProperty -Name $NIC -RegistryKeyword '*SpeedDuplex' -DisplayValue $c.V -NoRestart -ErrorAction Stop
            } else {
                Set-NetAdapterAdvancedProperty -Name $NIC -RegistryKeyword '*SpeedDuplex' -RegistryValue $c.V -NoRestart -ErrorAction Stop
            }
            W "  [改] -> $Label (via $($c.Mode)=$($c.V))"
            return $true
        } catch { }
    }
    W "  [失败] 无法设置为 $Label"
    return $false
}

function Measure-State([int]$Seconds) {
    $before = @(Get-WinEvent -FilterHashtable @{LogName='System'; ProviderName='rt68cx21'; Id=9} -ErrorAction SilentlyContinue)
    Start-Sleep -Seconds $Seconds
    $after  = @(Get-WinEvent -FilterHashtable @{LogName='System'; ProviderName='rt68cx21'; Id=9} -ErrorAction SilentlyContinue)
    $new    = $after.Count - $before.Count

    $a = Get-NetAdapter -Name $NIC -ErrorAction SilentlyContinue
    $s = Get-NetAdapterStatistics -Name $NIC -ErrorAction SilentlyContinue
    $c = Get-NetIPConfiguration -InterfaceAlias $NIC -ErrorAction SilentlyContinue
    return [pscustomobject]@{
        LinkSpeed  = $a.LinkSpeed
        HangDelta  = $new
        IPv4       = ($c.IPv4Address.IPAddress) -join ','
        Gateway    = ($c.IPv4DefaultGateway.NextHop) -join ','
        SentBytes  = $s.SentBytes
        RecvBytes  = $s.ReceivedBytes
    }
}

function Show-State($st, [string]$tag) {
    W "  链路速率 : $($st.LinkSpeed)"
    W "  tx hang  : +$($st.HangDelta)"
    W "  IPv4     : $(if($st.IPv4){$st.IPv4}else{'(空)'})"
    W "  网关     : $(if($st.Gateway){$st.Gateway}else{'(空)'})"
    W "  发送/接收: $($st.SentBytes) / $($st.RecvBytes) 字节"
    ("{0}|{1}|{2}|{3}|{4}|{5}" -f $tag,$st.LinkSpeed,$st.HangDelta,$st.IPv4,$st.SentBytes,$st.RecvBytes) |
        Out-File $logPath -Append -Encoding utf8
}

$resultA = $null
$resultB = $null

# =========================================================
# 阶段 A：强制 1.0 Gbps 全双工
# =========================================================
W ""
W "=== 阶段 A：强制 1.0 Gbps 全双工 ==="
$okA = Set-Speed @(
    @{Mode='D'; V='1.0 Gbps 全双工'},
    @{Mode='D'; V='1.0 Gbps Full Duplex'},
    @{Mode='D'; V='1 Gbps 全双工'},
    @{Mode='R'; V=6}
) "1.0 Gbps 全双工"

if ($okA) {
    Restart-NetAdapter -Name $NIC -ErrorAction SilentlyContinue
    Start-Sleep -Seconds 3
    ipconfig /renew $NIC 2>&1 | Out-Null
    W "  [等待] 观察 40 秒 ..."
    $resultA = Measure-State 40
    Show-State $resultA "A_1G_forced"

    if ($resultA.HangDelta -eq 0 -and $resultA.IPv4 -and $resultA.IPv4 -notmatch '^169\.254\.') {
        W ""
        W ">>> 阶段 A 成功：强制千兆后正常。"
        W ">>> 结论：宿舍交换机端口是强制速率/关闭自协商，与你的自协商模式不匹配。"
        W ">>> 处置：保持当前设置即可用。若日后换宿舍再改回自动侦测。"
        W ""
        W "回滚命令："
        W "  Set-NetAdapterAdvancedProperty -Name '$NIC' -RegistryKeyword '*SpeedDuplex' -RegistryValue $($orig.RegistryValue) -NoRestart"
        W "  Restart-NetAdapter -Name '$NIC'"
        Write-Host ""
        Write-Host "日志: $log" -ForegroundColor Cyan
        Read-Host "按回车退出"
        exit 0
    }
}

# =========================================================
# 阶段 B：强制 100 Mbps 全双工
# =========================================================
W ""
W "=== 阶段 B：强制 100 Mbps 全双工 ==="
$okB = Set-Speed @(
    @{Mode='D'; V='100 Mbps 全双工'},
    @{Mode='D'; V='100 Mbps Full Duplex'},
    @{Mode='R'; V=4}
) "100 Mbps 全双工"

if ($okB) {
    Restart-NetAdapter -Name $NIC -ErrorAction SilentlyContinue
    Start-Sleep -Seconds 3
    ipconfig /renew $NIC 2>&1 | Out-Null
    W "  [等待] 观察 40 秒 ..."
    $resultB = Measure-State 40
    Show-State $resultB "B_100M_forced"
}

# =========================================================
# 判定
# =========================================================
W ""
W "================= 判定 ================="

$fixed = ($resultB -and $resultB.HangDelta -eq 0 -and $resultB.IPv4 -and $resultB.IPv4 -notmatch '^169\.254\.')

if ($fixed) {
    W ">>> 100 Mbps 下恢复正常，千兆下不行。"
    W ">>> 结论：网线或墙上网口中 4/5、7/8 线对损坏（千兆需要 4 对，百兆只需 2 对）。"
    W ">>> 处置：换 Cat5e/Cat6 成品网线；仍不行则墙上网口报修。"
    W ">>> 当前已降速到 100M，可临时上网。"
} else {
    W ">>> 两种强制速率下都失败。"
    W ">>> 结论：不是协商模式问题。剩下三种可能，按可能性排序："
    W ""
    W "  1) 网线物理损伤（施工震动/压伤）—— 换一根成品网线，最快验证"
    W "  2) 墙上网口/RJ45 座针脚氧化或松动 —— 换墙口，或换个房间试"
    W "  3) 网卡 PHY 硬件故障 —— 断电放电（关机拔电源，长按电源键 30 秒）后再试"
    W ""
    W ">>> 已经可以做交叉验证：把笔记本拿到实验室/教室插网线。"
    W ">>>   那里能用 = 宿舍这段线或端口的问题"
    W ">>>   那里也不能用 = 网卡本身的问题"
}

W ""
W "================= 恢复原始设置 ================="
try {
    Set-NetAdapterAdvancedProperty -Name $NIC -RegistryKeyword '*SpeedDuplex' -RegistryValue $orig.RegistryValue -NoRestart -ErrorAction Stop
    Restart-NetAdapter -Name $NIC -ErrorAction SilentlyContinue
    W "[恢复] 速率已改回: $($orig.DisplayValue)"
} catch {
    W "[恢复失败] $($_.Exception.Message)"
    W "  手动恢复: Set-NetAdapterAdvancedProperty -Name '$NIC' -RegistryKeyword '*SpeedDuplex' -RegistryValue $($orig.RegistryValue)"
}

W ""
W "日志: $log"
W "结果摘要: $logPath"
Write-Host ""
Read-Host "按回车退出"
