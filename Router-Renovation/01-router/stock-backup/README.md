# 原厂全量备份

刷机前用 xmir-patcher 导出的 13 个分区，246MB。**这是刷回小米官方系统的唯一退路。**

| 分区 | 内容 |
|---|---|
| `mtd0_FULL_DUMP.bin` | 整片 SPI |
| `mtd1_BL2.bin` | 引导 |
| `mtd2_Nvram.bin` / `mtd3_Bdata.bin` | 出厂参数与开关位 |
| `mtd4_Factory.bin` | 出厂校准数据 |
| `mtd5_FIP.bin` | U-Boot |
| `mtd8/9_ubi*.bin` | 系统分区 |
| `mtd10_overlay.bin` / `mtd11_data.bin` | 用户数据 |
| `mtd12_KF.bin` | 工厂分区 |

## 校验值

```
mtd5_FIP.bin       c2d61e91673c35dd16641d6316c211f7...
mtd4_Factory.bin   caca41a0104cb17c1fcb0907d7588309...
mtd0_FULL_DUMP.bin d2b6862c673901e1c79e45c142dfe2b8...
```

## 注意

`mtd4_Factory.bin` 里的射频校准数据是全机唯一，丢了这台机器的无线性能和出厂状态就回不去了。
