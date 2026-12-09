#!/usr/bin/env bash
# 校验 R4S 固件：sha256、分区表、DTB 里的 vdec 节点、rkvdec 是否内建。
# 用法: verify_firmware.sh <istoreos-...-sysupgrade.img.gz> [sha256sums]
set -euo pipefail

IMG=${1:?用法: verify_firmware.sh <img.gz> [sha256sums]}
SUMS=${2:-}
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

echo "== 1. 大小与 sha256 =="
ls -l "$IMG"
ACTUAL=$(sha256sum "$IMG" | cut -d' ' -f1)
echo "sha256: $ACTUAL"
if [[ -n "$SUMS" && -r "$SUMS" ]]; then
  if grep -q "$(basename "$IMG")" "$SUMS"; then
    grep "$(basename "$IMG")" "$SUMS" | sed "s#\*\{0,2\}$(basename "$IMG")#$(realpath "$IMG")#" > "$WORK/s"
    ( cd "$WORK" && sha256sum -c s ) && echo "sha256 匹配 release" || { echo "sha256 不匹配！"; exit 1; }
  fi
fi

echo "== 2. 解包与分区 =="
# OpenWrt 镜像尾部常有多余填充，gunzip 会以非 0 退出但数据完整
gunzip -c "$IMG" > "$WORK/fw.img" 2>/dev/null || true
[[ -s "$WORK/fw.img" ]] || { echo "解压失败"; exit 1; }
file "$WORK/fw.img" | tr ',' '\n' | grep -E 'sector|startsector' || true

echo "== 3. 取内核分区并找 vdec 节点 =="
# 内核分区：p1 起始扇区 32768，131072 扇区（64MB）
KERN_START=${KERN_START:-16}     # MB
KERN_SIZE=${KERN_SIZE:-64}       # MB
dd if="$WORK/fw.img" of="$WORK/kern.img" bs=1M skip="$KERN_START" count="$KERN_SIZE" status=none
if grep -aq "rockchip,rk3399-vdec" "$WORK/kern.img"; then
  echo "OK  DTB 中存在 rockchip,rk3399-vdec 节点"
  grep -aob "video-codec@ff660000" "$WORK/kern.img" | head -1 || true
else
  echo "FAIL kernel 分区里没有 rockchip,rk3399-vdec 节点"; exit 1
fi

echo "== 4. 驱动形态（内建应为无 .ko）=="
if grep -aq "rkvdec\.ko" "$WORK/fw.img"; then
  echo "WARN rootfs 里找到 rkvdec.ko —— 说明编成模块（=m），需 modprobe"
else
  echo "OK  无 rkvdec.ko，符合 CONFIG_VIDEO_ROCKCHIP_VDEC=y 内建"
fi

echo "== 5. 提示 =="
cat <<'EOF'
内核压缩在 FIT 内，镜像上 grep platform:rkvdec / NV15 一定 0 命中，不能据此判定驱动缺失。
最终判据需实机：dmesg | grep -iE "rkvdec|vdec" ; v4l2-ctl -d /dev/video0 --list-formats-out
EOF