# ============================================================================
#  把以太网配成 192.168.1.2/24，用于访问 U-Boot 网页界面
#
#  U-Boot (bl-mt798x) 默认地址 192.168.1.1，不提供 DHCP，必须手动配静态 IP。
#  本脚本只设地址和掩码，不设网关，避免抢走 WiFi 的默认路由。
#
#  刷完固件后请运行 restore-dhcp.ps1 改回自动获取。
# ============================================================================

$out = "$env:TEMP\set_uboot_ip.txt"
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
W (Get-NetIPAddress -InterfaceAlias "以太网" -AddressFamily IPv4 -ErrorAction SilentlyContinue |
    Format-Table -AutoSize IPAddress,PrefixLength,AddressState,PrefixOrigin | Out-String)
W (Get-NetAdapter -Name "以太网" -ErrorAction SilentlyContinue |
    Format-Table -AutoSize Status,LinkSpeed,MediaConnectionState | Out-String)

W "=== 清理旧地址 ==="
Remove-NetIPAddress -InterfaceAlias "以太网" -AddressFamily IPv4 -Confirm:$false -ErrorAction SilentlyContinue
Remove-NetRoute -InterfaceAlias "以太网" -AddressFamily IPv4 -Confirm:$false -ErrorAction SilentlyContinue
Start-Sleep -Seconds 1

W "=== 设置 192.168.1.2/24 ==="
try {
    New-NetIPAddress -InterfaceAlias "以太网" -IPAddress 192.168.1.2 -PrefixLength 24 -ErrorAction Stop | Out-Null
    W "[成功] 已设置 192.168.1.2/24（无网关）"
} catch {
    W "[失败] $($_.Exception.Message)"
    W "[回退] 用 netsh 重试"
    netsh interface ip set address name="以太网" static 192.168.1.2 255.255.255.0 | Out-Null
}

Start-Sleep -Seconds 2
W ""
W "=== 修改后 ==="
W (Get-NetIPAddress -InterfaceAlias "以太网" -AddressFamily IPv4 -ErrorAction SilentlyContinue |
    Format-Table -AutoSize IPAddress,PrefixLength,AddressState | Out-String)

W "=== 测试 U-Boot 是否在线 ==="
$p = Test-Connection -ComputerName 192.168.1.1 -Count 2 -Quiet -ErrorAction SilentlyContinue
if ($p) { W "[在线] 192.168.1.1 有响应，浏览器打开 http://192.168.1.1" }
else    { W "[无响应] 192.168.1.1 ping 不通。确认已按住 reset 再上电进入 U-Boot。U-Boot 可能不响应 ICMP，仍可直接用浏览器试。" }

W ""
W "刷完固件后运行 restore-dhcp.ps1 恢复自动获取。"
Read-Host "按回车退出"
