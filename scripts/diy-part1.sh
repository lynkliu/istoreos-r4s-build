#!/bin/bash
# DIY 第一步：在 feeds 更新之前执行（工作目录 = openwrt 源码根）
# 目标：给 Rockchip RK3399（NanoPi R4S）打开内核多媒体子系统，
#       把 rkvdec（H.264/H.265 硬解，V4L2 stateless）和 hantro（编码）编进内核。
#       刷机后 /dev/video* 才会出现，Docker 里的 Jellyfin 才有可能走硬解。

set -e

VPU_SYMBOLS="
CONFIG_MEDIA_SUPPORT=y
CONFIG_MEDIA_CONTROLLER=y
CONFIG_VIDEO_DEV=y
CONFIG_VIDEO_V4L2=y
CONFIG_VIDEO_V4L2_SUBDEV_API=y
CONFIG_V4L2_MEM2MEM_DEV=y
CONFIG_VIDEOBUF2_CORE=y
CONFIG_VIDEOBUF2_V4L2=y
CONFIG_VIDEOBUF2_MEMOPS=y
CONFIG_VIDEOBUF2_DMA_CONTIG=y
CONFIG_VIDEOBUF2_VMALLOC=y
CONFIG_STAGING_MEDIA=y
CONFIG_VIDEO_ROCKCHIP_RKVDEC=y
CONFIG_VIDEO_HANTRO=y
CONFIG_VIDEO_HANTRO_ROCKCHIP=y
"

echo "== 目标配置 =="
ls target/linux/rockchip/armv8/config-6.* 2>/dev/null || true

for kcfg in target/linux/rockchip/armv8/config-6.*; do
    [ -f "$kcfg" ] || continue
    if grep -q "^CONFIG_VIDEO_ROCKCHIP_RKVDEC=" "$kcfg"; then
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
grep -H "CONFIG_VIDEO_ROCKCHIP_RKVDEC\|CONFIG_STAGING_MEDIA\|CONFIG_MEDIA_SUPPORT=\|CONFIG_VIDEO_V4L2=" target/linux/rockchip/armv8/config-6.* || true

echo "== 拷入本地软件包（L2TP/IPsec VPN）=="
if [ -d "$GITHUB_WORKSPACE/package/luci-app-l2tp-vpn" ]; then
    rm -rf package/luci-app-l2tp-vpn
    mkdir -p package/luci-app-l2tp-vpn
    cp -rf "$GITHUB_WORKSPACE/package/luci-app-l2tp-vpn/." package/luci-app-l2tp-vpn/
    echo "包内文件:"
    find package/luci-app-l2tp-vpn -type f | sed 's|package/luci-app-l2tp-vpn/||'
fi
