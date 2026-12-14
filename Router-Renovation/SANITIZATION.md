# 脱敏说明

本模块是私人仓库的脱敏镜像。凡涉及身份、设备标识、内网地址的字段，均已替换为占位符。

## 占位符对照表

使用前按下表在对应文件中替换成真实值，脚本才能跑。

| 占位符 | 含义 | 出现位置 |
|---|---|---|
| `<STUDENT_ID>` | 校园网账号（学号） | `01-router/scripts/portal-kick.sh`、`portal-cookie.example` |
| `<PORTAL_HOST>` | 自助服务 / Portal 主机地址 | `01-router/scripts/portal-kick.sh`、`portal-keep.sh`、`netsched.sh` |
| `<PC_MAC>` | 电脑有线网卡 MAC（也是路由器 WAN 克隆的值） | `01-router/README.md`、`02-pc/scripts/network/*`、`docs/` |
| `<ROUTER_STOCK_MAC>` | 路由器原厂 WAN MAC | `01-router/README.md`、`01-router/config/README.md` |
| `<PHONE_MAC>` | 手机 MAC | `docs/` |
| `<ROUTER_SN>` | 路由器 SN | `01-router/README.md` |
| `<CMIIT_ID>` | 无线电型号核准代码 | `01-router/README.md` |
| `<WAN_IP>` | 路由器 WAN 从校园网获得的地址 | `docs/`、诊断日志 |
| `<WAN_IP_OLD>` | 克隆 MAC 前获得的地址 | `01-router/config/README.md` |
| `<WAN_GW>` | 校园网网关 | `docs/` |
| `<CAMPUS_DNS>` / `<CAMPUS_DNS_2>` | 校内 DNS | `docs/`、`01-router/config/README.md` |
| `<JWGLXT_IP>` | 教务系统地址 | `docs/` |
| `<SCHOOL_DOMAIN>` | 学校域名 | `docs/`、`02-pc/scripts/network/*` |
| `<SCHOOL>` | 学校简称 | `docs/` |
| `<CAMPUS_SSID>` | 校园无线 SSID | `docs/` |

每个受影响的文件顶部都有一行 `[SANITIZED]` 注释块，列出该文件用到的占位符，改的时候不用来回翻这张表。

## 刻意未纳入的内容

| 内容 | 原因 |
|---|---|
| `01-router/stock-backup/*.bin`（246MB） | 原厂全量备份含射频校准、Bdata、Nvram 等**整机唯一**数据，且可还原出设备身份。不适合公开。仓库内只保留目录说明与校验值 |
| `01-router/firmware/openwrt-24.10.8/*.bin`、`*.itb`（28MB） | 官方发布物，可直接从 downloads.openwrt.org 下载。仓库内保留 `sha256sums` 与文件名，按校验值取用即可 |
| 真实 `portal-cookie.txt` | 含加密后的口令，等价于凭据。仓库内只有 `.example` 模板 |
| `router-fw/tools/`（283MB） | 第三方工具包 xmir-patcher（自带 Python 运行时），非本项目产物 |

## 仍保留的内容

- `01-router/firmware/uboot/*.bin`（两个 fip，约 1.5MB）：来自 bl-mt798x 的公开构建，是刷机必需件，体积小且不含个人信息。
- 诊断日志：已脱敏，保留时间戳、错误码、状态码，去掉了 IP 与 MAC。
- 提交作者统一为 `Router Renovation <router-renovation@example.com>`，不含真实身份。

## 使用前的检查

```bash
grep -rn "<STUDENT_ID>\|<PORTAL_HOST>\|<PC_MAC>" . | grep -v SANITIZATION.md
```

把所有占位符替换完再部署到设备上。**带占位符直接跑，脚本会静默失败**（比如 URL 里带尖括号，curl 直接报错）。
