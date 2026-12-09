# HEVC 硬解移植档案（rkvdec @ 6.6.144）

## 结论

主线 `drivers/staging/media/rkvdec` 在 6.6 / 6.12 / 6.15 / 6.16 / 6.17 **只有 H.264 + VP9**，HEVC 后端是 2026 年 4–7 月才在 master（6.18/6.19 周期）合入的。要 6.6 有 HEVC，只能把 HEVC 后端 + 它的前置依赖一起移植回来。

## 补丁来源（patchwork，2023-11-05，同一作者）

前置依赖 `[v4 00/11] media: rkvdec: H.264 High 10 and 4:2:2 profile support`（cover `13446029`）：
`01/11` v4l2 加 NV15/NV20 fourcc = `13446030`；`02/11` v4l2-common 字节计算 helper = `13446036`；`03/11`=`13446031`；`04/11`=`13446032`；`05/11`=`13446033`；`06/11`=`13446034`；`07/11`=`13446037`；`08/11`=`13446038`；`09/11` image format 概念 = `13446039`；`10/11` get_image_fmt ops = `13446035`；`11/11`=`13446040`。

HEVC 后端 `[PATCH 0/9] media: rkvdec: Add HEVC backend`（cover `13446155`）：`1/9`=`13446168`（209KB 主体）、`2/9` variants=`13446156`、`3/9` capability filtering=`13446171`、`4/9` RK3288 variant=`13446157`、`5/9` RK3328 关 QoS=`13446169`，`6–9` 是 dt-bindings/DTS，不需要。

**HEVC 后端不能单独打**：缺前置会报 `struct rkvdec_decoded_fmt_desc` incomplete、`RKVDEC_IMG_FMT_420_8BIT` / `V4L2_PIX_FMT_NV15` undeclared。11 个前置必须按依赖顺序全打（对 6.6.144 零冲突）。

## 基线必须用 v6.6.144，不是 v6.6

`rkvdec.c` 在 stable 里已被改动：`enum_framesizes` 改 CONTINUOUS（min 1）、新增 `vidioc_decoder_cmd` / `vidioc_try_decoder_cmd`。拿 v6.6.0 的驱动做补丁会 hunk FAILED。取原始驱动用 `gregkh/linux` tag `v6.6.144`（torvalds/linux 没有 stable tag，会 404）。

## 已知冲突点（两处）

1. `rkvdec_enum_framesizes`——capability filtering 补丁要改签名。手合版：

```c
struct rkvdec_ctx *ctx = fh_to_rkvdec_ctx(priv);
const struct rkvdec_coded_fmt_desc *desc;
...
desc = rkvdec_find_coded_fmt_desc(ctx, fsize->pixel_format);
```

保留 stable 的 CONTINUOUS 与 min=1 逻辑。

2. VP9 条目缺 `.capability = RKVDEC_CAPABILITY_VP9`——前置补丁全打入后可自动应用。

## 产物

`rk33xx-24.10/kernel-patches/rkvdec-hevc-6.6.patch`，10 个文件 / 3603 行：

```
drivers/staging/media/rkvdec/{Makefile,rkvdec.c,rkvdec.h,rkvdec-h264.c,
  rkvdec-hevc.c,rkvdec-hevc-data.c,rkvdec-regs.h,rkvdec-vp9.c,TODO}
include/uapi/linux/videodev2.h      # 补 NV15 / NV20 两个 fourcc
```

对 pristine v6.6.144 `patch -p1 --dry-run` 0 FAILED。能力：H.264 + High10/4:2:2、HEVC 8bit 与 10bit（`bit_depth_luma_minus8` 0 / 2）、VP9；rk3399 变体走 `rkvdec_coded_fmts`（78 个寄存器）。

## 为什么不用友善官方 MPP

- 友善"原生硬解"= Rockchip MPP，走 `/dev/mpp_service`。源码在 `friendlyarm/kernel-rockchip` 分支 `nanopi4-v4.19.y` 的 `drivers/video/rockchip/mpp/`（24 文件 / 477,290 字节，GPL）；用户态 `rockchip-linux/mpp`（Apache-2.0）。
- 搬不进 mainline：依赖 `linux/dma-buf-cache.h`、`soc/rockchip/rockchip_iommu.h`、`soc/rockchip/pm_domains.h`、`asm/dma-iommu.h`，mainline 6.12 请求全部 404。
- 反证：`friendlyarm/friendlywrt` master-v25.12（6.12）的 266 个 `patches-6.12` 里没有 MPP，`config-6.12` 也没开 MEDIA——友善的硬解只活在 Ubuntu/Debian 的 4.19 vendor 镜像里。
- 升 25.12（6.12）对 HEVC 没有任何收益；把 iStoreOS 换成 vendor 4.19/5.10 内核会废掉整个包体系。

## Jellyfin 调用口径

`LIBVA_DRIVER_NAME=v4l2_request`，镜像内需 `libva-v4l2-request`，映射 `/dev/video*`、`/dev/dri`，解码器选 VAAPI。AV1 不支持；`CONFIG_CMA_SIZE_MBYTES=16` 偏小，4K 缓冲区行为待实测。