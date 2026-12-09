---
name: r4s-istoreos-build
description: 维护 NanoPi R4S（RK3399）的 iStoreOS 云编译项目 lynkliu/istoreos-r4s-build——改配置、触发 GitHub Actions 编译、给 6.6 内核的 rkvdec 打 HEVC/H.265 硬解补丁、排查编译失败、校验并发布固件。当用户提到 R4S 固件、iStoreOS 云编译、rkvdec、RK3399 硬解、Jellyfin/Emby 调用硬解、重新出固件或构建失败时使用。
---

# R4S iStoreOS 云编译

## 项目事实（先看这个，别重新调研）

- 仓库 `https://github.com/lynkliu/istoreos-r4s-build`（Public，main）。workflow：`.github/workflows/build-r4s.yml`，名字 `Build iStoreOS R4S`。
- 源码锁 `istoreos/istoreos` 分支 `istoreos-24.10`，commit `fb971407ffd9a094e6f16d9c029f1f580ed5c2ad`（= iStoreOS 24.10.8 / r29755 / 内核 6.6.144）。改这个 commit 会连带改 feeds 与补丁基线，非必要不动。
- 设备 `friendlyarm_nanopi-r4s`（配置会顺带编出 r4se）；LAN 默认 `192.168.2.1`。
- runner 只有 2 核，job 上限 360 分钟，全量编译约 85–105 分钟；staging_dir / host / dl / ccache 走 actions/cache，key `r4s-build-<run_id>`，restore `r4s-build-`。
- 产物 tag：基线 `r4s-24.10`；硬解 `r4s-24.10-hw`。**硬解产物不得覆盖基线 release**，这是用户明确要求。

## 两个开关

| 输入 | 效果 |
|---|---|
| `hw_decode=0`（默认） | 官方内核，出基线固件，tag `r4s-24.10` |
| `hw_decode=1` | 打 HEVC 补丁 + 开 VPU 相关 config，出 `r4s-24.10-hw` |

`hw_decode=1` 时 `scripts/diy-part1.sh` 会：写 20 个 `VPU_SYMBOLS` 到内核 config → 拷 `rk33xx-24.10/kernel-patches/rkvdec-hevc-6.6.patch` 成 `950-rkvdec-add-hevc-backend.patch` → 给 `kernel-defaults.mk` 打 olddefconfig 补丁 → 拷 `package/*`。

## 标准流程

1. 改本地工作副本里的 `.config` / `feeds.conf` / `scripts/*` / 补丁。
2. 提交前自检：所有 `run:` 块跑 `bash -n`；补丁先在 pristine 内核树上 `patch -p1 --dry-run`。
3. push 到 main 会**自动**触发一次构建（paths 覆盖 `rk33xx-24.10/**`、`scripts/**`、`files/**`、`package/**`、workflow）。不想为改文档白烧一次 85 分钟：改完直接 `workflow_dispatch`，或立即 cancel 掉 push 触发的那次。
4. 触发、轮询、下载、校验：用 `scripts/trigger_build.sh`（先 `--dry-run` 看命令）。
5. 编译成功后核验固件（见下），再交付。

## 固件核验（必做，不要只看 CI 绿）

`scripts/verify_firmware.sh <img.gz>` 做四件事：sha256 对 release 的 `sha256sums`、解包 MBR 分区、在 kernel 分区 DTB 里确认 `rockchip,rk3399-vdec` 节点、确认 rootfs 无 `rkvdec.ko`（=y 内建才对）。

注意：
- 内核被压缩塞在 FIT 里，直接在镜像上 grep `platform:rkvdec` / `NV15` **一定 0 命中，不能据此判定驱动缺失**。
- CI 里 `grep -c rk3399-vdec vmlinux` 返回 0 是假警报（取的 vmlinux 对象不对），别据此判定失败。
- 真正判据是：kernel `.config` 里 `CONFIG_VIDEO_ROCKCHIP_VDEC=y` + rkvdec 目录 `built-in.a` 存在 + DTB 节点在。

## 失败排查

先对号入座 `references/troubleshooting.md`（踩过的坑都在里面：stamp mtime、NEED_BPF_TOOLCHAIN、go mod cache 截断、run 块引号、6.6 vs 6.6.144 hunk 冲突、缓存 key），补丁结构与冲突点看 `references/hevc-port.md`。

日志要点：运行中 job 日志接口会返回 `BlobNotFound`，等结束再取；失败后 workflow 会二次 `-j1 V=s` 重跑并把详细报错并进同一份日志，直接搜 `Error 2` / `FAILED`。

## 硬解能力边界（别过度承诺）

移植的是 mainline `rkvdec`（V4L2 stateless），只有**解码**：H.264（含 High10 / 4:2:2）、HEVC 8/10bit、VP9。没有编码，AV1 不支持。Jellyfin 侧要 `libva-v4l2-request` + `LIBVA_DRIVER_NAME=v4l2_request`，映射 `/dev/video*` 与 `/dev/dri`，解码器选 VAAPI；官方镜像不带这条路，需自建或换带 v4l2-request 的镜像。

友善官方那套是 Rockchip MPP（`/dev/mpp_service`，vendor 4.19 内核私有 ABI），搬不进 6.6 主线，也换不来 iStoreOS 的包体系——结论与证据见 `references/hevc-port.md`。

## 实机验证口径

VM 里没有 Rockchip 硬件，QEMU 也模拟不了该 IP。只能让用户刷机后执行：

```
dmesg | grep -iE "rkvdec|vdec|hevc"
ls -l /dev/video*
v4l2-ctl -d /dev/video0 --list-formats-out   # 应含 H264 / HEVC / VP9
```

并用 4K HEVC 样本看 CPU 占用。补丁是 2023 年未合主线的版本，解码正确性（花屏、卡帧、10bit）只能实测；失败时的备选是刷友善 Ubuntu 用 MPP。