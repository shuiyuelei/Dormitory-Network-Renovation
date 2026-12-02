# ============================================================================
#  临时让以太网优先，测试经路由器出口的真实连通性，测完自动恢复
#
#  原理：Windows 只认 metric 最低的那条默认路由。
#  把以太网 metric 从 5000 改到 25，流量就会经路由器出去。
#  测完立刻恢复 5000，WiFi 重新接管，不影响对话。
#
#  用法：右键 -> 使用 PowerShell 运行
# ============================================================================

$out = "$env:TEMP\test_eth_uplink.txt"
function W($m) { $m | Out-File $out -Append -Encoding utf8; Write-Host $m }

$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
           ).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    Write-Host "需要管理员权限，正在请求提权（会弹 UAC）..." -ForegroundColor Yellow
    Start-Process powershell.exe -Verb RunAs -ArgumentList @(
        "-NoProfile", "-ExecutionPolicy", "Bypass", "-NoExit", "-File", "`"$PSCommandPath`""
    )
    exit
}

"" | Out-File $out -Encoding utf8
W "=== 开始 $(Get-Date -Format 'HH:mm:ss') ==="

# ---------- 备份原 metric ----------
$eth = Get-NetIPInterface -InterfaceAlias "以太网" -AddressFamily IPv4 -ErrorAction SilentlyContinue
$wlan = Get-NetIPInterface -InterfaceAlias "WLAN" -AddressFamily IPv4 -ErrorAction SilentlyContinue
$ethOrig = $eth.InterfaceMetric
W "[原值] 以太网 metric = $ethOrig ；WLAN metric = $($wlan.InterfaceMetric)"

# ---------- 前置检查 ----------
$ad = Get-NetAdapter -Name "以太网" -ErrorAction SilentlyContinue
if (-not $ad -or $ad.Status -ne 'Up') {
    W "[中止] 以太网未连接"
    Read-Host "按回车退出"; exit 1
}
$t = Test-NetConnection -ComputerName 192.168.1.1 -Port 80 -WarningAction SilentlyContinue
if (-not $t.TcpTestSucceeded) {
    W "[中止] 以太网到 192.168.1.1:80 不通，先修内网链路"
    Read-Host "按回车退出"; exit 1
}
W "[检查] 以太网 -> 路由器 80 端口 可达"

# ---------- 切换到以太网优先 ----------
W "[动作] 以太网 metric -> 25"
Set-NetIPInterface -InterfaceAlias "以太网" -InterfaceMetric 25 -ErrorAction SilentlyContinue
Start-Sleep -Seconds 4

W "[当前默认路由]"
W (Get-NetRoute -DestinationPrefix "0.0.0.0/0" -ErrorAction SilentlyContinue |
    Sort-Object InterfaceMetric |
    Format-Table -AutoSize ifIndex, NextHop, InterfaceMetric | Out-String)

# ---------- 测试 ----------
W "[测试 1] HTTPS 百度（经路由器出口）"
$r1 = & curl.exe -s -o NUL -w "HTTP=%{http_code} bytes=%{size_download} time=%{time_total}s" --max-time 15 https://www.baidu.com 2>&1
W "  $r1"

W "[测试 2] HTTPS 腾讯"
$r2 = & curl.exe -s -o NUL -w "HTTP=%{http_code} bytes=%{size_download} time=%{time_total}s" --max-time 15 https://www.qq.com 2>&1
W "  $r2"

W "[测试 3] 出口 IP（走路由器时应该还是校园网 IP）"
$r3 = & curl.exe -s --max-time 15 http://ip.3322.net 2>&1
W "  $r3"

W "[测试 4] DNS"
try {
    $d = Resolve-DnsName www.taobao.com -Type A -ErrorAction Stop | Select-Object -First 2
    W "  $($d | Out-String)"
} catch { W "  解析失败" }

# ---------- 恢复 ----------
W "[恢复] 以太网 metric -> $ethOrig"
Set-NetIPInterface -InterfaceAlias "以太网" -InterfaceMetric $ethOrig -ErrorAction SilentlyContinue
Start-Sleep -Seconds 2

W "[恢复后默认路由]"
W (Get-NetRoute -DestinationPrefix "0.0.0.0/0" -ErrorAction SilentlyContinue |
    Sort-Object InterfaceMetric |
    Format-Table -AutoSize ifIndex, NextHop, InterfaceMetric | Out-String)

W ""
W "=== 判定 ==="
if ($r1 -match 'HTTP=200' -and $r2 -match 'HTTP=200') {
    W ">>> 路由器出口完全正常，两个站点都返回 200。"
    W ">>> 想让电脑走有线，永久把 metric 改成 25 即可。"
} elseif ($r1 -match 'HTTP=200' -or $r2 -match 'HTTP=200') {
    W ">>> 部分站点可通，可能是个别域名被校园网策略拦。"
} else {
    W ">>> 经路由器出口全部失败。"
    W ">>> 但路由器内部 uclient-fetch 测过 HTTPS 是通的，"
    W ">>> 说明问题在路由器 NAT/防火墙到内网的转发，不在 WAN 侧。"
}

W ""
W "日志: $out"
Read-Host "按回车退出"
