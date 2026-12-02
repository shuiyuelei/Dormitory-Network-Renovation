# ============================================================================
#  让以太网只走内网，上网流量交给 WiFi
#
#  场景：电脑同时连着
#    - 以太网 → 小米路由器 (192.168.31.0/24)，无外网
#    - WiFi   → 手机热点 (10.20.49.0/24)，有外网
#
#  问题：Windows 默认让以太网优先，导致所有流量走路由器后卡死。
#  本脚本把以太网的接口跃点调高，降低其优先级。
#
#  效果：上网走 WiFi，访问 192.168.31.1 仍走有线（直连路由不依赖跃点）
#
#  回滚：把 InterfaceMetric 改回原值（脚本会显示原值）
# ============================================================================

$out = "$env:TEMP\fix_metric.txt"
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
W "=== 修改前 ==="
W (Get-NetIPInterface -AddressFamily IPv4 |
    Where-Object { $_.InterfaceAlias -in @('以太网','WLAN') } |
    Select-Object InterfaceAlias, InterfaceMetric, Dhcp |
    Format-Table -AutoSize | Out-String)

$eth = Get-NetIPInterface -InterfaceAlias "以太网" -AddressFamily IPv4 -ErrorAction SilentlyContinue
if ($eth) {
    $orig = $eth.InterfaceMetric
    W "[原值] 以太网 InterfaceMetric = $orig"
    try {
        Set-NetIPInterface -InterfaceAlias "以太网" -InterfaceMetric 5000 -ErrorAction Stop
        W "[改] 以太网 InterfaceMetric -> 5000"
    } catch {
        W "[失败] $($_.Exception.Message)"
    }
} else {
    W "[跳过] 找不到以太网接口"
}

W ""
W "=== 修改后 ==="
W (Get-NetIPInterface -AddressFamily IPv4 |
    Where-Object { $_.InterfaceAlias -in @('以太网','WLAN') } |
    Select-Object InterfaceAlias, InterfaceMetric, Dhcp |
    Format-Table -AutoSize | Out-String)

W "=== 默认路由（看谁排第一）==="
W (Get-NetRoute -DestinationPrefix "0.0.0.0/0" -ErrorAction SilentlyContinue |
    Sort-Object InterfaceMetric |
    Select-Object ifIndex, NextHop, RouteMetric, InterfaceMetric |
    Format-Table -AutoSize | Out-String)

W "=== 路由器直连路由（访问 192.168.31.1 靠这条）==="
W (Get-NetRoute -InterfaceAlias "以太网" -AddressFamily IPv4 -ErrorAction SilentlyContinue |
    Where-Object { $_.DestinationPrefix -like '192.168.31*' } |
    Format-Table -AutoSize DestinationPrefix, NextHop | Out-String)

W ""
W "验证："
W "  1) 浏览器开 192.168.31.1 → 应该能进路由器后台"
W "  2) 浏览器开 baidu.com → 应该走 WiFi 正常打开"
W ""

if ($eth) {
    W "回滚命令："
    W "  Set-NetIPInterface -InterfaceAlias '以太网' -InterfaceMetric $orig"
}

Read-Host "按回车退出"
