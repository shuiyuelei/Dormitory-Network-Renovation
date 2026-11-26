# Dormitory Network Renovation

宿舍校园网改造。按模块组织，一个模块一个顶层目录。

## 模块

| 模块 | 目录 | 内容 |
|---|---|---|
| **Router Renovation** | `Router-Renovation/` | 墙口 → 路由器 → 多设备共享：选型与刷机、MAC 克隆、IPv6 关闭、Portal/AAA 僵尸会话处理、统一调度脚本 |
| PC Adaptation | （计划中，暂在 `Router-Renovation/02-pc/`） | 为适配新拓扑对本机做的改动：网卡 tx hang 修复、路由 metric、DNS 策略、静态配置回退 DHCP |

## 怎么读

每个模块内部有独立 `README.md` 与完整提交历史，提交时间按事件真实发生时间构造：

```bash
git log --date=iso --pretty=format:'%h %ad %s'
```

`Router-Renovation/README.md` 里有「犯错 → 修复」的对照索引。

## 脱敏

本仓库为脱敏镜像。所有身份、设备标识、内网地址已替换为占位符，
对照表见 `Router-Renovation/SANITIZATION.md`。
