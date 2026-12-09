# 踩过的坑与修法（按出现顺序）

每个坑都真实发生过，症状 → 根因 → 修法。

## 1. host 工具全量重编

**症状**：每次构建都从头编 host 工具链，时间翻倍。
**根因**：`actions/checkout` 后文件 mtime 全部刷新，OpenWrt 的 stamp 判定失效。
**修法**：checkout 之后校正 stamp mtime。

## 2. NEED_BPF_TOOLCHAIN 自检误杀

**症状**：没到编译就退出，报 bpf toolchain 缺失。
**根因**：被删掉的检查在 2 核 runner 上必然误判。
**修法**：删掉该自检。

## 3. 缓存即使在失败时也被保存

**症状**：一次失败构建污染了后续构建。
**修法**：缓存保存步骤加 `if: success()`。path 列表必须逐字一致：`staging_dir`、`build_dir/toolchain-aarch64_generic_gcc-13.3.0_musl`、`build_dir/host`、`dl`、`~/.ccache`。

## 4. 补丁基线与 stable 不匹配

**症状**：`Patch failed! 950-rkvdec-add-hevc-backend.patch`。
**根因**：补丁基于 v6.6.0 驱动，实际内核 6.6.144。
**修法**：以 `gregkh/linux` tag `v6.6.144` 重做补丁。细节见 `hevc-port.md`。

## 5. 缺 image format 前置依赖

**症状**：`struct rkvdec_decoded_fmt_desc` incomplete、`RKVDEC_IMG_FMT_420_8BIT` / `V4L2_PIX_FMT_NV15` undeclared。
**修法**：11 个前置补丁按序全打，并在 `videodev2.h` 补 NV15/NV20（6.6 只有 tiled 的 `NV15_4L4`）。`v4l2_fill_pixfmt*` helper 6.6.144 已有。

## 6. Go 模块缓存被截断（webdav2 报错）

**症状**：`undefined: base64Encode`、`golang.org/x/sys/internal/unsafeheader: no non-test Go files`。内核此时其实已编译通过。
**根因**：`dl/go-mod-cache` 经 actions/cache 反复存取后被截断。
**修法**：workflow 增加"清理被截断的 Go 模块缓存"步骤，清空 `dl/go-mod-cache` 与 `tmp/go-build`。

## 7. 清理步骤的引号写错

**症状**：第 10 步就挂，`unexpected EOF while looking for matching '"'`，连编译都没开始。
**修法**：修引号，并对 workflow 内所有 `run:` 块跑 `bash -n` 校验后才提交。**这条要养成习惯**。

## 8. 日志接口 BlobNotFound

**症状**：`/actions/jobs/<id>/logs` 对运行中的 job 返回 `BlobNotFound`。
**修法**：等 run 结束再取；失败后 workflow 会 `-j1 V=s` 重跑并合并详细日志，直接搜 `Error 2` / `FAILED`。

## 9. 误判驱动没编进去

**症状**：CI 里 `grep -c "rk3399-vdec" vmlinux` = 0；镜像里 grep `platform:rkvdec` = 0。
**根因**：vmlinux 取错对象；内核压缩在 FIT 内，未解压前 grep 不到驱动字符串。
**正确判据**：`.config` 有 `CONFIG_VIDEO_ROCKCHIP_VDEC=y`、rkvdec 目录 `built-in.a` 存在、kernel 分区 DTB 有 `video-codec@ff660000` 节点、rootfs 无 `rkvdec.ko`。

## 10. 下载截断

**症状**：`img.gz` 少了几百 KB，`sha256sum -c` FAILED。
**修法**：`curl -C -` 续传补齐后再校验，别直接当坏包重下。