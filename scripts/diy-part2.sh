#!/bin/bash
# DIY 第二步：在 .config 载入之后、make defconfig 之前执行（工作目录 = openwrt 源码根）
set -e

echo "== 防御性关闭：ddnsto / linkease / oled / bootstrap 主题 =="
for p in ddnsto luci-app-ddnsto luci-i18n-ddnsto-zh-cn \
         linkease luci-app-linkease luci-i18n-linkease-zh-cn \
         luci-app-oled luci-i18n-oled-zh-cn \
         luci-theme-bootstrap; do
    sed -i "s|^CONFIG_PACKAGE_${p}=y|# CONFIG_PACKAGE_${p} is not set|" .config
done

echo "== 拷入 files 覆盖层（rc.local / Open-Box 自动安装与配置包）=="
if [ -d "$GITHUB_WORKSPACE/files" ]; then
    mkdir -p files
    cp -rf "$GITHUB_WORKSPACE/files/." files/
    chmod 0755 files/etc/rc.local files/root/openbox-autoinstall.sh 2>/dev/null || true
    echo "files/ 内容:"
    find files -maxdepth 3 -type f | sed 's|^|  |' | head -20
fi

echo "== 关键软件包确认 =="
grep -E "CONFIG_PACKAGE_luci-app-(store|fileassistant|l2tp-vpn|eqos|poweroff|socat|dockerman|samba4|diskman|nfs|mergerfs|cifs-mount|unishare|upnp|wol|ddns|fan|cpufreq|quickstart|ota|package-manager|firewall|ttyd|filetransfer|argon-config|oaf)=" .config || true
