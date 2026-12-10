#!/bin/bash
# DIY 第一步：在 feeds 更新之前执行（工作目录 = openwrt 源码根）
# 目标：给 Rockchip RK3399（NanoPi R4S）打开内核多媒体子系统，
#       把 rkvdec（H.264/H.265 硬解，V4L2 stateless）和 hantro（编码）编进内核。
#       刷机后 /dev/video* 才会出现，Docker 里的 Jellyfin 才有可能走硬解。

set -e

# 内核硬解开关：1=写入 rkvdec/hantro 符号（A+B 方案时打开）；0=保持官方内核（基线方案）
ENABLE_HW_DECODE="${ENABLE_HW_DECODE:-0}"

VPU_SYMBOLS="
CONFIG_STAGING=y
CONFIG_STAGING_MEDIA=y
CONFIG_MEDIA_SUPPORT=y
CONFIG_MEDIA_CONTROLLER=y
CONFIG_MEDIA_CONTROLLER_REQUEST_API=y
CONFIG_VIDEO_DEV=y
CONFIG_VIDEO_V4L2_SUBDEV_API=y
CONFIG_V4L_MEM2MEM_DRIVERS=y
CONFIG_V4L2_MEM2MEM_DEV=y
CONFIG_VIDEOBUF2_CORE=y
CONFIG_VIDEOBUF2_V4L2=y
CONFIG_VIDEOBUF2_MEMOPS=y
CONFIG_VIDEOBUF2_DMA_CONTIG=y
CONFIG_VIDEOBUF2_VMALLOC=y
CONFIG_VIDEO_ROCKCHIP_VDEC=y
CONFIG_VIDEO_HANTRO=y
CONFIG_VIDEO_HANTRO_ROCKCHIP=y
CONFIG_IOMMU_SUPPORT=y
CONFIG_IOMMU_IO_PGTABLE_LPAE=y
CONFIG_ROCKCHIP_IOMMU=y
"

if [ "$ENABLE_HW_DECODE" = "1" ]; then
echo "== 目标配置 =="
ls target/linux/rockchip/armv8/config-6.* 2>/dev/null || true

for kcfg in target/linux/rockchip/armv8/config-6.*; do
    [ -f "$kcfg" ] || continue
    if grep -q "^CONFIG_VIDEO_ROCKCHIP_VDEC=" "$kcfg"; then
        echo ">> $kcfg 已含 rkvdec 配置，跳过"
        continue
    fi

    echo "" >> "$kcfg"
    echo "# ---- RK3399 VPU (rkvdec/rkvenc) for NanoPi R4S ----" >> "$kcfg"

    for kv in $VPU_SYMBOLS; do
        sym="${kv%%=*}"
        if grep -qE "^${sym}=" "$kcfg" || grep -q "^# ${sym} is not set" "$kcfg"; then
            sed -i "s|^${sym}=.*|${kv}|" "$kcfg"
            sed -i "s|^# ${sym} is not set|${kv}|" "$kcfg"
            echo "   更新 $sym"
        else
            echo "$kv" >> "$kcfg"
            echo "   追加 $sym"
        fi
    done
    echo ">> 已写入 $kcfg"
done

echo "== 校验 =="
grep -H "CONFIG_VIDEO_ROCKCHIP_VDEC\|CONFIG_STAGING_MEDIA\|CONFIG_MEDIA_SUPPORT=\|CONFIG_VIDEO_V4L2_SUBDEV_API=" target/linux/rockchip/armv8/config-6.* || true

# ---------------------------------------------------------------------------
# 关键补丁 2：给 6.6 的 rkvdec 补上 HEVC(H.265) 解码后端。
# 主线直到 2026 年才把 HEVC 合进 rkvdec（6.18+），6.6/6.12 只有 H.264 + VP9。
# 移植内容 = 2023 年那两套同批次补丁的合集：
#   a) H.264 High10/4:2:2 + image format concept（HEVC 后端的前置依赖）
#   b) HEVC 后端本体 + variants + capability filtering + RK3288/RK3328 适配
#   c) uapi 补 NV15/NV20 两个 10bit fourcc（6.6 只有 NV15_4L4 tiled 版本）
# 已对 v6.6.144 原始驱动逐补丁验证可无冲突应用。
# ---------------------------------------------------------------------------
echo "== 给 rkvdec 补 HEVC(H.265) 后端 =="
KVER=$(ls target/linux/rockchip/patches-6.* -d 2>/dev/null | head -1 | sed 's|.*patches-||')
PDIR="target/linux/rockchip/patches-${KVER:-6.6}"
mkdir -p "$PDIR"
CFG_DIR=$(dirname "${CONFIG_FILE:-rk33xx-24.10/.config}")
PATCH_SRC="$GITHUB_WORKSPACE/$CFG_DIR/kernel-patches/rkvdec-hevc.patch"
[ -f "$PATCH_SRC" ] || PATCH_SRC="$GITHUB_WORKSPACE/$CFG_DIR/kernel-patches/rkvdec-hevc-6.6.patch"
cp "$PATCH_SRC" "$PDIR/950-rkvdec-add-hevc-backend.patch"
echo "  -> $PDIR/950-rkvdec-add-hevc-backend.patch ($(wc -l < "$PDIR/950-rkvdec-add-hevc-backend.patch") 行)"

# 落盘前先原地验证一次：能干净打到官方 6.6 驱动上再继续
if command -v patch >/dev/null 2>&1; then
    TMPV=$(mktemp -d)
    mkdir -p "$TMPV/drivers/staging/media/rkvdec"
    cp drivers/staging/media/rkvdec/Makefile drivers/staging/media/rkvdec/TODO \
       drivers/staging/media/rkvdec/rkvdec*.c drivers/staging/media/rkvdec/rkvdec*.h \
       drivers/staging/media/rkvdec/Kconfig "$TMPV/drivers/staging/media/rkvdec/" 2>/dev/null || true
    if [ -f drivers/staging/media/rkvdec/rkvdec.c ]; then
        if (cd "$TMPV" && patch -p1 --dry-run -s < "$GITHUB_WORKSPACE/$PDIR/950-rkvdec-add-hevc-backend.patch" >/dev/null 2>&1); then
            echo "  预检通过：补丁可无冲突应用"
        else
            echo "  !! 预检失败：补丁与当前内核驱动不匹配，终止构建"
            exit 1
        fi
    else
        echo "  (内核源码尚未解包，跳过预检，交给构建阶段)"
    fi
    rm -rf "$TMPV"
fi

# ---------------------------------------------------------------------------
# 关键补丁：让内核配置在合并后立刻跑一次 olddefconfig（非交互，取默认值）。
# 否则手写的媒体符号会在 CI（无 tty）里让 syncconfig 卡在交互式 NEW 符号上直接失败。
# ---------------------------------------------------------------------------
echo "== 给 kernel-defaults.mk 打 olddefconfig 补丁 =="
python3 - <<'PY'
p = "include/kernel-defaults.mk"
s = open(p).read()
if "olddefconfig" in s:
    print("   已打过补丁，跳过")
else:
    anchor = "\t$(_SINGLE) [ -d $(LINUX_DIR)/user_headers ]"
    if anchor not in s:
        raise SystemExit("找不到插入锚点，补丁失败")
    add = "\t$(KERNEL_MAKE) olddefconfig\n"
    s = s.replace(anchor, add + anchor, 1)
    open(p, "w").write(s)
    print("   补丁已写入")
PY
grep -n -B2 -A2 "olddefconfig" include/kernel-defaults.mk || true
else
    echo ">> 硬解已关闭（基线构建），内核保持官方配置"
fi

echo "== 拷入本地软件包（package/* 全部）=="
for d in "$GITHUB_WORKSPACE"/package/*/; do
    [ -f "$d/Makefile" ] || continue
    name=$(basename "$d")
    rm -rf "package/$name"
    mkdir -p "package/$name"
    cp -rf "$d." "package/$name/"
    echo "  -> package/$name"
done

# ---------------------------------------------------------------------------
# 只构建 NanoPi R4S 一个型号。
# iStoreOS 的 rockchip/armv8 把设备分散在 image/*.mk 里：armv8.mk 有一批，
# 末尾还 include 了 legacy.mk（easepi / cyber / radxa / lyt 等十几个），
# 所以只改 armv8.mk 仍会产出一堆别的型号镜像。这里把所有 *.mk 的
# TARGET_DEVICES 全部注掉，再统一只加回 R4S。
# ---------------------------------------------------------------------------
IMG_MK_DIR="target/linux/rockchip/image"
if [ -d "$IMG_MK_DIR" ]; then
    echo "== 限定只出 NanoPi R4S 镜像 =="
    for mk in "$IMG_MK_DIR"/*.mk; do
        [ -f "$mk" ] || continue
        sed -i -E 's/^TARGET_DEVICES \+= /#TARGET_DEVICES += /' "$mk"
        echo "   $(basename "$mk"): 已注掉 $(grep -c '^#TARGET_DEVICES' "$mk") 条"
    done
    printf '\n# 仅构建 NanoPi R4S\nTARGET_DEVICES += friendlyarm_nanopi-r4s\n' >> "$IMG_MK_DIR/armv8.mk"
    echo "   最终 TARGET_DEVICES: $(grep -h '^TARGET_DEVICES' "$IMG_MK_DIR"/armv8.mk)"
fi
