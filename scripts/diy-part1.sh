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
