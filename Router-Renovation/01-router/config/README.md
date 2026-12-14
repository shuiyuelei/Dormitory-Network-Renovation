> **[SANITIZED]** 本文含占位符，使用前需替换：
>
> - `<PC_MAC>` — 电脑有线网卡 MAC
> - `<CAMPUS_DNS>` — 校内 DNS
> - `<SCHOOL_DOMAIN>` — 学校域名

# 配置记录

## 已下发的 uci / 系统设置

| 项目 | 值 | 时间 |
|---|---|---|
| WAN MAC（克隆电脑） | `<PC_MAC>` | 11-30 |
| WAN 协议 | DHCP client | 11-30 |
| LAN | `192.168.1.1/24` | 11-29 |
| IPv6 | 删除 wan6；lan 的 RA / DHCPv6 / NDP 全 disabled | 11-30 |
| **时区** | **`CST-8` / `Asia/Shanghai`** | **12-14** |
| dnsmasq 上游 | `114.114.114.114`（不可达）+ `<CAMPUS_DNS>`（唯一可用） | — |

## 已废弃

- **TTL 统一（10-ttl.nft）**：12-02 删除。它让 `fw4 reload` 报
  `Chain of type "filter" is not supported`，整套防火墙规则集加载中断，
  masquerade 一条都没生成，内网所有设备断网。
  教训：可选优化不该损害核心功能。

## 待办

- `rebind_domain='<SCHOOL_DOMAIN>'` 未下发，内网域名解析仍返回 NODATA（rebind 保护丢弃私有 IP 答案）
- WAN 断线或僵尸会话后，需要「自助服务下线 + ifup wan」两步才能恢复
