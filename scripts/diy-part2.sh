#!/bin/bash
# DIY 第二步：在 .config 载入之后、make defconfig 之前执行（工作目录 = openwrt 源码根）
set -e

echo "== 防御性关闭：ddnsto / linkease / oled / bootstrap 主题 / 全部无线网卡驱动 =="
for p in ddnsto luci-app-ddnsto luci-i18n-ddnsto-zh-cn \
         linkease luci-app-linkease luci-i18n-linkease-zh-cn \
         luci-app-oled luci-i18n-oled-zh-cn \
         luci-theme-bootstrap \
         kmod-iwlwifi \
         kmod-mt76-core kmod-mt76-connac kmod-mt76-usb kmod-mt76x0-common kmod-mt76x0u \
         kmod-mt76x02-common kmod-mt76x02-usb kmod-mt76x2-common kmod-mt76x2u \
         kmod-mt7615-common kmod-mt7615-firmware kmod-mt7615e kmod-mt7622-firmware \
         kmod-mt7663-firmware-ap kmod-mt7663u kmod-mt7663-usb-sdio \
         kmod-mt7915-firmware kmod-mt7915e kmod-mt7916-firmware \
         kmod-mt7921-common kmod-mt7921-firmware kmod-mt7921e kmod-mt7921u \
         kmod-mt7922-firmware kmod-mt7925-common kmod-mt7925-firmware kmod-mt7925e kmod-mt7925u \
         kmod-mt792x-common kmod-mt792x-usb \
         kmod-mt7992-firmware kmod-mt7992-23-firmware \
         kmod-mt7996-firmware kmod-mt7996-firmware-common kmod-mt7996-233-firmware kmod-mt7996e \
         kmod-rtlwifi kmod-rtlwifi-usb kmod-rtlwifi-pci kmod-rtlwifi-btcoexist \
         kmod-rtl8192c-common kmod-rtl8192cu kmod-rtl8192d-common kmod-rtl8192de kmod-rtl8192se \
         kmod-rtl8821ae kmod-rtl8xxxu \
         kmod-rtw88-8723x kmod-rtw88-8723d kmod-rtw88-8723de kmod-rtw88-8723du kmod-rtw88-8723ds \
         kmod-rtw88-8812a kmod-rtw88-8812au kmod-rtw88-8821a kmod-rtw88-8821au kmod-rtw88-8821c \
         kmod-rtw88-8821ce kmod-rtw88-8821cu kmod-rtw88-8822b kmod-rtw88-8822be kmod-rtw88-8822bu \
         kmod-rtw88-8822cu kmod-rtw88-88xxa kmod-rtw88-usb kmod-rtw88-sdio \
         kmod-rtw89 kmod-rtw89-pci kmod-rtw89-8851be kmod-rtw89-8852ae kmod-rtw89-8852b-common \
         kmod-rtw89-8852be kmod-rtw89-8852ce kmod-rtw89-8922ae; do
    sed -i "s|^CONFIG_PACKAGE_${p}=y|# CONFIG_PACKAGE_${p} is not set|" .config
    sed -i "s|^CONFIG_PACKAGE_${p}=m|# CONFIG_PACKAGE_${p} is not set|" .config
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
