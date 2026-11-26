# ============================================================================
#  以太网 tx hang 第四阶段：网卡 PHY 硬复位
#
#  诊断结论（2026-11-26 23:21 确认）：
#    网线拔走后，网卡仍报告 Status=Up / LinkSpeed=1Gbps / Connected，
#    且 tx hang 在无对端状态下继续每 18 秒复发。
#    → 网卡 PHY 卡死在虚假链路状态，属于本机硬件/驱动层故障。
#
#  本脚本依次执行两级复位：
#    步骤 1：PnP 层禁用/启用网卡（重新加载驱动，比重启网卡更底层）
#    步骤 2：卸载设备并重新扫描（清理驱动运行时状态）
#
#  每一步后观察 30 秒，tx hang 停止就提前结束。
#
#  用法：右键 -> 使用 PowerShell 运行（会弹 UAC）
# ============================================================================

$NIC   = "以太网"
$stamp = Get-Date -Format "yyyyMMdd_HHmmss"
$dir   = Split-Path -Parent $MyInvocation.MyCommand.Path
if (-not $dir) { $dir = (Get-Location).Path }
$log   = Join-Path $dir "stage4-$stamp.log"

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

W "=== 第四阶段：网卡 PHY 硬复位 ==="

# ---------- 前置检查 ----------
$link = Get-NetAdapter -Name $NIC -ErrorAction SilentlyContinue
if (-not $link) {
    W "[致命] 找不到网卡 $NIC"
    Read-Host "按回车退出"
    exit 1
}
W "[现状] Status=$($link.Status)  LinkSpeed=$($link.LinkSpeed)  Media=$($link.MediaConnectionState)"

if ($link.MediaConnectionState -eq 'Connected') {
    W "[警告] 网卡当前报告已连接。如果网线确实没插，这本身就是异常状态。"
    W "[警告] 如果网线还插着，请先拔掉，否则本脚本的判定无效。"
    $ans = Read-Host "确认网口是空的？输入 y 继续"
    if ($ans -ne 'y') {
        W "已取消"
        Read-Host "按回车退出"
        exit 0
    }
}

$dev = Get-PnpDevice -Class Net -ErrorAction SilentlyContinue |
       Where-Object { $_.FriendlyName -like '*Realtek PCIe GbE*' } |
       Select-Object -First 1
if (-not $dev) {
    W "[致命] 找不到 PnP 设备"
    Read-Host "按回车退出"
    exit 1
}
W "[设备] $($dev.InstanceId)"
W "[设备] 当前状态: $($dev.Status)"

function Count-Hang {
    return @(Get-WinEvent -FilterHashtable @{LogName='System'; ProviderName='rt68cx21'; Id=9} -ErrorAction SilentlyContinue).Count
}

function Measure([int]$sec, [string]$tag) {
    $b = Count-Hang
    Start-Sleep -Seconds $sec
    $a = Count-Hang
    $d = $a - $b
    $ad = Get-NetAdapter -Name $NIC -ErrorAction SilentlyContinue
    W "  [$tag] tx hang 新增: $d    Status=$($ad.Status)  Link=$($ad.LinkSpeed)  Media=$($ad.MediaConnectionState)"
    return [pscustomobject]@{ Delta=$d; Status=$ad.Status; Speed=$ad.LinkSpeed; Media=$ad.MediaConnectionState }
}

# =========================================================
# 步骤 1：PnP 层禁用/启用
# =========================================================
W ""
W "=== 步骤 1：PnP 层禁用 -> 启用 ==="
try {
    Disable-PnpDevice -InstanceId $dev.InstanceId -Confirm:$false -ErrorAction Stop
    W "  [动作] 设备已禁用，等待 8 秒"
    Start-Sleep -Seconds 8
    Enable-PnpDevice -InstanceId $dev.InstanceId -Confirm:$false -ErrorAction Stop
    W "  [动作] 设备已启用，等待驱动加载"
    Start-Sleep -Seconds 6
} catch {
    W "  [失败] $($_.Exception.Message)"
}

W "  [观察] 30 秒 ..."
$r1 = Measure 30 "步骤1"

if ($r1.Delta -eq 0) {
    W ""
    W ">>> 步骤 1 成功：tx hang 已停止。"
    W ">>> 现在把网线插回你的网口，等 30 秒，看能否拿到 IP。"
    W ">>> 若拿到 IP 并能上网，问题解决（PHY 状态卡死，软复位即可恢复）。"
    W ">>> 若再次复发，说明是硬件级退化，建议直接走保修，不要再反复折腾。"
    W ""
    W "日志: $log"
    Read-Host "按回车退出"
    exit 0
}

# =========================================================
# 步骤 2：卸载设备 + 重新扫描
# =========================================================
W ""
W "=== 步骤 2：卸载设备 -> 重新扫描硬件 ==="

$drv = Get-CimInstance Win32_PnPSignedDriver -Filter "DeviceName LIKE '%Realtek PCIe GbE%'" -ErrorAction SilentlyContinue
W "[驱动] $($drv.DriverVersion) / $($drv.InfName)"
W "[提示] 驱动包仍保留在 DriverStore，扫描硬件会自动装回，不会丢失"

try {
    Disable-PnpDevice -InstanceId $dev.InstanceId -Confirm:$false -ErrorAction SilentlyContinue
    Start-Sleep -Seconds 2
    # 用 pnputil 移除设备节点（保留驱动包）
    $res = (pnputil /remove-device "$($dev.InstanceId)" 2>&1 | Out-String)
    W "  [pnputil] $($res.Trim())"
    Start-Sleep -Seconds 5
    $res2 = (pnputil /scan-devices 2>&1 | Out-String)
    W "  [扫描] $($res2.Trim())"
    Start-Sleep -Seconds 10
} catch {
    W "  [失败] $($_.Exception.Message)"
}

$adAfter = Get-NetAdapter -Name $NIC -ErrorAction SilentlyContinue
if ($adAfter) {
    W "  [恢复] 网卡已重新识别: Status=$($adAfter.Status)"
} else {
    W "  [警告] 网卡未自动恢复，请到设备管理器 -> 扫描检测硬件改动"
}

W "  [观察] 30 秒 ..."
$r2 = Measure 30 "步骤2"

W ""
W "================= 判定 ================="
if ($r2.Delta -eq 0) {
    W ">>> 步骤 2 成功：卸载重装驱动后 tx hang 停止。"
    W ">>> 插回网线测试。若正常，说明是驱动运行时状态损坏。"
} else {
    W ">>> 两级软复位后 tx hang 仍在复发（+$($r2.Delta)）。"
    W ">>>"
    W ">>> 结论：驱动层已排除，剩下网卡 PHY 硬件故障。"
    W ">>>"
    W ">>> 下一步（按顺序）："
    W ">>>   1) 断电放电：关机 -> 拔电源适配器 -> 长按电源键 30 秒 -> 开机"
    W ">>>      （笔记本内置电池无法拔，长按电源键可强制放电）"
    W ">>>   2) 放电后仍复发 -> 网卡硬件损坏，走保修"
    W ">>>   3) 临时方案：买一个 USB 3.0 千兆网卡（约 30-50 元），比修主板便宜太多"
    W ">>>   4) 保修期内不要自己拆机，报 ASUS 售后时直接说"
    W ">>>      「有线网卡拔掉网线仍报链路已连接，驱动日志持续 tx hang」"
}

W ""
W "日志: $log"
Write-Host ""
Read-Host "按回车退出"
