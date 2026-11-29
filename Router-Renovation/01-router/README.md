# 路由器侧

小米 AX3000T RD03（V2 / AN8855 / MT7981B），OpenWrt 24.10.8。

## 目录

| 路径 | 内容 |
|---|---|
| `firmware/openwrt-24.10.8/` | 官方固件、ubootmod 套件、initramfs、sha256sums |
| `firmware/uboot/` | bl-mt798x 的 AX3000T U-Boot，V1/V2 各一份 |
| `stock-backup/` | 原厂全量备份，13 个分区 246MB |
| `scripts/` | 跑在路由器上的运维脚本 |
| `config/` | 手工下发的 uci / 系统配置记录 |

## 校验值

| 文件 | MD5 |
|---|---|
| `mt7981_ax3000t_an8855-fip-fixed-parts-multi-layout.bin`（**V2 用这个**） | `c23298717684dfdba4e93c44094a20a8` |
| `mt7981_ax3000t-fip-fixed-parts-multi-layout.bin`（V1，V2 刷了会砖） | `d394bdd5887facb693188bb13ca62514` |
| `openwrt-24.10.8-...-ax3000t-squashfs-sysupgrade.bin` | `137db09b68160c6f85f8d789cddd6bea` |

原厂备份关键分区：

```
mtd5_FIP.bin      c2d61e91673c35dd16641d6316c211f7...
mtd4_Factory.bin  caca41a0104cb17c1fcb0907d7588309...
```

## 刷机路径

原厂 → xmir-patcher 开 SSH + 固化 → 全量备份 → 写 FIP（V2 专用 U-Boot）
→ 断电按住 reset 上电进 U-Boot 网页 → 上传 sysupgrade → OpenWrt 启动。
