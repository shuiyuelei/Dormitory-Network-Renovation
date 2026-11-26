# 电脑侧适配

本机（ASUS Win11 / Realtek PCIe GbE）为配合网络改造做的所有变更。

## 文件

| 文件 | 用途 |
|---|---|
| `scripts/fix-ethernet-txhang.ps1` | 第一版：关 EEE / GreenEthernet / GigaLite / ASPM。**无效** |
| `scripts/fix-ethernet-stage2.ps1` | 强制 100M，区分线缆问题与网卡问题 |
| `scripts/fix-ethernet-stage3.ps1` | 强制 1G / 100M 速率阶梯 |
| `scripts/fix-ethernet-stage4.ps1` | PnP 复位 + 卸载重装驱动。**真正修复 tx hang 的一步** |
| `scripts/fix-ethernet-stage5.ps1` | 静态 IP 直连测试二层单播是否可用 |
| `scripts/network/*.ps1` | 路由 metric / 静态 IP / 恢复 DHCP / 出口验证 |
| `logs/` | 各阶段实测日志 |
| `backup/` | 网卡高级属性原始值备份 |

## 关键结论

`rt68cx21` 驱动每 18 秒报一次 `reset by tx hang`，收发字节恒为 0。
根因是 TX 侧 DMA 描述符环状态损坏，**只有卸载设备节点并重新扫描硬件才清得掉**（stage4）。
关省电特性、改速率、单纯 PnP 禁启用都无效。
