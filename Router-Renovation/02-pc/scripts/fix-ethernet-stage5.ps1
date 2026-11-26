# ============================================================================
#  第五阶段：静态 IP 二层直连测试
#
#  背景：
#    以太网 APIPA 地址被反复撤销（tx hang 导致 DAD 无法完成），
#    目前以太网无 IPv4 地址，导致对端 ping 无法命中。
#    已有数据：广播/组播可收发（Sent 2874 / Recv 6042），单播包计数为 0。
#
#  本脚本：
#    1. 给以太网配静态 169.254.50.1/16（绕开 DHCP 与 DAD）
#    2. ping 室友电脑 169.254.150.50 十个包
#    3. 查看 ARP 邻居表
#    4. 自动恢复为 DHCP
#
#  前提：网线保持直连室友电脑，室友电脑以太网地址为 169.254.150.50
#  用法：右键 -> 使用 PowerShell 运行（会弹 UAC）
# ============================================================================

$NIC     = "以太网"
$PEER_IP = "169.254.150.50"
$MY_IP   = "169.254.50.1"
$stamp   = Get-Date -Format "yyyyMMdd_HHmmss"
$dir     = Split-Path -Parent $MyInvocation.MyCommand.Path
if (-not $dir) { $dir = (Get-Location).Path }
$log     = Join-Path $dir "stage5-$stamp.log"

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

W "=== 第五阶段：静态 IP 直连测试 ==="
W "[目标] 本机 $MY_IP/16  ->  室友 $PEER_IP"

$ad = Get-NetAdapter -Name $NIC -ErrorAction SilentlyContinue
if (-not $ad -or $ad.Status -ne 'Up') {
    W "[致命] 网卡未连接。请确认网线插好，对端是室友电脑。"
    Read-Host "按回车退出"
    exit 1
}
W "[链路] $($ad.LinkSpeed)  $($ad.MediaConnectionState)"

# ---------- 记录原始配置 ----------
W "[备份] 记录当前 IP 配置 ..."
Get-NetIPInterface -InterfaceAlias $NIC -AddressFamily IPv4 -ErrorAction SilentlyContinue |
    Format-List Dhcp,InterfaceMetric | Out-String | Add-Content $log -Encoding UTF8

# ---------- 清理现有 IPv4 地址 ----------
W "[动作] 清理现有 IPv4 地址 ..."
Remove-NetIPAddress -InterfaceAlias $NIC -AddressFamily IPv4 -Confirm:$false -ErrorAction SilentlyContinue
Remove-NetRoute -InterfaceAlias $NIC -AddressFamily IPv4 -Confirm:$false -ErrorAction SilentlyContinue
Start-Sleep -Seconds 2

# ---------- 配置静态 IP ----------
W "[动作] 设置静态地址 $MY_IP/16 ..."
try {
    New-NetIPAddress -InterfaceAlias $NIC -IPAddress $MY_IP -PrefixLength 16 -ErrorAction Stop | Out-Null
    W "  [成功] 静态地址已配置"
} catch {
    W "  [失败] $($_.Exception.Message)"
    W "  [回退] 尝试 netsh ..."
    netsh interface ip set address name="$NIC" static $MY_IP 255.255.0.0 | Out-Null
}
Start-Sleep -Seconds 3

# ---------- 确认地址 ----------
$cur = Get-NetIPAddress -InterfaceAlias $NIC -AddressFamily IPv4 -ErrorAction SilentlyContinue
W "[确认] 当前地址: $(($cur.IPAddress) -join ', ')  状态: $(($cur.AddressState) -join ', ')"

# ---------- ping ----------
W ""
W "=== ping 室友 $PEER_IP ==="
$pingOut = (ping -n 10 -w 1000 $PEER_IP 2>&1 | Out-String)
Add-Content -Path $log -Value $pingOut -Encoding UTF8
Write-Host $pingOut

# ---------- ARP 邻居 ----------
W "=== ping 后邻居表 ==="
$nb = Get-NetNeighbor -InterfaceAlias $NIC -AddressFamily IPv4 -ErrorAction SilentlyContinue |
      Where-Object { $_.IPAddress -like '169.254.*' }
if ($nb) {
    $nb | Format-Table -AutoSize State,IPAddress,LinkLayerAddress | Out-String | Write-Host
    $nb | Format-Table -AutoSize State,IPAddress,LinkLayerAddress | Out-String | Add-Content $log -Encoding UTF8
} else {
    W "  (无 169.254 邻居记录 —— 说明 ARP 从未成功)"
}

# ---------- 收发统计 ----------
$ni = [System.Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces() | Where-Object { $_.Name -eq $NIC }
if ($ni) {
    $st = $ni.GetIPv4Statistics()
    W "=== 统计 ==="
    W "  发送字节: $($st.BytesSent)   接收字节: $($st.BytesReceived)"
    W "  发送单播包: $($st.UnicastPacketsSent)   接收单播包: $($st.UnicastPacketsReceived)"
    W "  发送错误: $($st.OutgoingPacketsWithErrors)   发送丢弃: $($st.OutgoingPacketsDiscarded)"
}

# ---------- 判定 ----------
W ""
W "================= 判定 ================="
$ok = $pingOut -match 'TTL='
if ($ok) {
    W ">>> ping 通了。"
    W ">>> 结论：网卡二层收发正常，问题在 DHCP / APIPA 流程或上游网络。"
    W ">>> 但仍需注意 tx hang 日志，若持续出现说明驱动不稳定。"
} else {
    W ">>> ping 全部失败（静态 IP 下依然不通）。"
    W ">>> 结合此前数据（广播可通、单播为 0、tx hang 每 18 秒），"
    W ">>> 结论：网卡 MAC 层单播通路故障，属硬件问题。"
    W ">>> 下一步：断电放电，仍无效则保修或改用 USB 网卡。"
}

# ---------- 恢复 DHCP ----------
W ""
W "[恢复] 改回 DHCP ..."
Remove-NetIPAddress -InterfaceAlias $NIC -AddressFamily IPv4 -Confirm:$false -ErrorAction SilentlyContinue
netsh interface ip set address name="$NIC" dhcp | Out-Null
Start-Sleep -Seconds 2
$dhcpState = (Get-NetIPInterface -InterfaceAlias $NIC -AddressFamily IPv4 -ErrorAction SilentlyContinue).Dhcp
W "[恢复] Dhcp = $dhcpState"

W ""
W "日志: $log"
Write-Host ""
Read-Host "按回车退出"
