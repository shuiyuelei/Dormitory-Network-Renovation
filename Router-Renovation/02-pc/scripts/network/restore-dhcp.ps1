# ============================================================================
#  把以太网改回 DHCP 自动获取（刷完固件后用）
# ============================================================================

$out = "$env:TEMP\restore_dhcp.txt"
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
W "=== 清理静态地址 ==="
Remove-NetIPAddress -InterfaceAlias "以太网" -AddressFamily IPv4 -Confirm:$false -ErrorAction SilentlyContinue
Remove-NetRoute -InterfaceAlias "以太网" -AddressFamily IPv4 -Confirm:$false -ErrorAction SilentlyContinue

W "=== 启用 DHCP ==="
netsh interface ip set address name="以太网" dhcp | Out-Null
netsh interface ip set dns name="以太网" dhcp | Out-Null
Set-NetIPInterface -InterfaceAlias "以太网" -Dhcp Enabled -ErrorAction SilentlyContinue

W "[等待] 10 秒获取租约 ..."
Start-Sleep -Seconds 10

W "=== 结果 ==="
W (Get-NetIPAddress -InterfaceAlias "以太网" -AddressFamily IPv4 -ErrorAction SilentlyContinue |
    Format-Table -AutoSize IPAddress,PrefixLength,PrefixOrigin,AddressState | Out-String)
W (Get-NetIPConfiguration -InterfaceAlias "以太网" -ErrorAction SilentlyContinue |
    Format-List InterfaceAlias,IPv4Address,IPv4DefaultGateway | Out-String)

Read-Host "按回车退出"
