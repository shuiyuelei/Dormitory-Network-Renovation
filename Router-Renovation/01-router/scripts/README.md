# 路由器运维脚本

| 脚本 | 部署位置 | 作用 |
|---|---|---|
| `portal-kick.sh` | `/etc/portal-kick.sh` | 踢掉僵尸会话并重拨 |
| `portal-keep.sh` | `/etc/portal-keep.sh` | 保活自助服务 session（被 netsched 调度） |
| `netsched.sh` | `/etc/netsched.sh` | 统一调度：保活 / 早间重建 / 健康检查 |
| `portal-cookie.example` | → `/etc/portal-cookie.txt` | Cookie 模板，真实值不入库 |

## 为什么需要踢线

校园网是 DHCP + Portal，不是 PPPoE。无线侧有 802.11 去关联帧，
AP 能实时上报 Accounting-Stop；**有线侧没有这个信号**，
加上宿舍端口不支持 802.1X，会话只能靠超时或显式下线结束。

于是断电、拔网线都不会让 AAA 释放会话，形成"AAA 显示在线、
转发已经没了"的僵尸状态。此时只能：自助服务点下线 → `ifup wan`。

`portal-kick.sh` 就是把这两步自动化。
