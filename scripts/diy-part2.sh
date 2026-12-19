#!/bin/bash
# DIY 第二步：在 .config 载入之后、make defconfig 之前执行（工作目录 = openwrt 源码根）
set -e

# ---------------------------------------------------------------------------
# 25.12 起自带 apk 打包，apk 的版本号语法比 opkg 严格，违规直接报
#   "info field 'version' has invalid value: package version is invalid"
# 已知的两种坑（第三方 feed 全是 opkg 时代写法）：
#   PKG_VERSION:=v0.2.13  + PKG_RELEASE:=beta   → "v0.2.13-rbeta"   非法（v 前缀 + 字母 release）
#   PKG_VERSION:=1.0-4    + PKG_RELEASE:=       → "1.0-4"           非法（-4 不是 -r4）
# 统一在 defconfig 前归一：去 v 前缀、"-数字" 补习成 "-r数字"、字母 release 归 1。
# ---------------------------------------------------------------------------
echo "== 归一化第三方包的版本号（apk 兼容）=="
fix_makefile() {
    mk="$1"; changed=0
    if grep -qE '^PKG_VERSION:=[vV][0-9]' "$mk"; then
        sed -i -E 's|^PKG_VERSION:=[vV]([0-9])|PKG_VERSION:=\1|' "$mk"; changed=1
    fi
    # 1.0-4 → 1.0-r4（只处理纯数字尾巴，git-24.xxx / 23.278.x 这类不动）
    if grep -qE '^PKG_VERSION:=[^ #]*[0-9]-[0-9]+[[:space:]]*$' "$mk"; then
        sed -i -E 's|^PKG_VERSION:=([^ #]*[0-9])-([0-9]+)[[:space:]]*$|PKG_VERSION:=\1-r\2|' "$mk"; changed=1
    fi
    # 1.0-beta → 1.0-r1（'-' 后跟字母的尾巴 apk 也不认；git-24.10.1 这类不动）
    if grep -qE '^PKG_VERSION:=[^ #]*-[A-Za-z]' "$mk" && ! grep -qE '^PKG_VERSION:=[^ #]*-r[0-9]+[[:space:]]*$' "$mk"; then
        sed -i -E 's|^PKG_VERSION:=([^ #]*[0-9])-[A-Za-z][A-Za-z0-9._]*[[:space:]]*$|PKG_VERSION:=\1-r1|' "$mk"; changed=1
    fi
    # 字母开头的 release（beta/alpha）→ 1；已经是 r1/r2 这种的不动
    if grep -qE '^PKG_RELEASE:=[A-Za-z]' "$mk" && ! grep -qE '^PKG_RELEASE:=r[0-9]+[[:space:]]*$' "$mk"; then
        sed -i -E 's|^PKG_RELEASE:=[A-Za-z][A-Za-z0-9._-]*[[:space:]]*$|PKG_RELEASE:=1|' "$mk"; changed=1
    fi
    [ "$changed" = 1 ] && echo "  修正 $mk"
}
if [ -d feeds ]; then
    for mk in $(find feeds package -maxdepth 7 -name Makefile -type f 2>/dev/null); do
        fix_makefile "$mk" || true
    done
fi

echo "== 归一化后仍可疑的版本号（apk 可能拒绝，供排查）=="
while IFS= read -r line; do
    v="${line#PKG_VERSION:=}"
    v="${v%\r}"
    case "$v" in *'$'*|'') continue ;; esac
    if [[ "$v" =~ ^[0-9][0-9A-Za-z._+~]*$ ]] || [[ "$v" =~ -r[0-9]+$ ]]; then
        continue
    fi
    echo "  可疑: $v"
done < <(grep -rhE '^PKG_VERSION:=' feeds package --include=Makefile 2>/dev/null | sort -u)
echo "== 报告结束 =="

# ---------------------------------------------------------------------------
# 内核 6.12 删掉了老的 ntfs 只读驱动（kmod-fs-ntfs），只剩 kmod-fs-ntfs3；
# diskman 等包仍写死 +kmod-fs-ntfs，导致镜像装配阶段 apk 报
#   "kmod-fs-ntfs (no such package) required by luci-app-diskman"
# 内核里没有旧 ntfs 定义时，把依赖统一改指向 ntfs3（6.6 的 24.10 线不受影响）。
# ---------------------------------------------------------------------------
if [ -f package/kernel/linux/modules/fs.mk ] && ! grep -qE '^define KernelPackage/fs-ntfs$' package/kernel/linux/modules/fs.mk; then
    echo "== 内核无旧 ntfs 驱动：把 kmod-fs-ntfs 依赖改到 kmod-fs-ntfs3 =="
    for mk in $(grep -rlE 'kmod-fs-ntfs([^-0-9A-Za-z]|$)' feeds package --include=Makefile 2>/dev/null); do
        sed -i -E 's/kmod-fs-ntfs([^-0-9A-Za-z]|$)/kmod-fs-ntfs3\1/g' "$mk"
        echo "  ntfs → ntfs3: $mk"
    done
fi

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

# 25.12 的 quickstart 已重构为 0.18.0（app.js + 卡片运行时，磁贴首页），
# 24.10 的单文件 bundle 覆盖上去必然白屏，必须剔除，用固件自带的版本
if echo "$REPO_BRANCH" | grep -q "25\.12"; then
    rm -rf files/www/luci-static/quickstart files/usr/lib/lua/luci/view/quickstart
    echo "== 25.12：已剔除 24.10 的 quickstart 覆盖层（保留固件自带 0.18.0）=="
fi

echo "== 固件版本号注入（OTA 判断新旧的唯一依据）=="
BUILD_TS="${BUILD_TS:-$(date -u +%Y%m%d%H%M)}"
REL_FILE=package/base-files/files/etc/openwrt_release
if [ -f "$REL_FILE" ]; then
    sed -i "s|^DISTRIB_REVISION=.*|DISTRIB_REVISION='b${BUILD_TS}'|" "$REL_FILE"
    sed -i "s|^DISTRIB_DESCRIPTION=.*|DISTRIB_DESCRIPTION='%D %V b${BUILD_TS}'|" "$REL_FILE"
    echo "  REVISION => b${BUILD_TS}"
    cat "$REL_FILE" | sed 's|^|    |'
else
    echo "  !! 未找到 $REL_FILE"
fi

echo "== OTA 源指向自建 Release =="
case "$REPO_BRANCH" in
    *25.12*) OTA_TAG=r4s-25.12 ;;
    *)       OTA_TAG=r4s-24.10 ;;
esac
[ "$ENABLE_HW_DECODE" = "1" ] && OTA_TAG="${OTA_TAG}-hw"
OTA_BASE="https://github.com/lynkliu/istoreos-r4s-build/releases/download/${OTA_TAG}"
if [ -f files/etc/config/ota ]; then
    sed -i "s|^\([[:space:]]*option url_base\).*|\1 '${OTA_BASE}'|" files/etc/config/ota
    echo "  ${OTA_TAG} => ${OTA_BASE}"
    sed 's|^|    |' files/etc/config/ota
fi

echo "== quickstart 覆盖层确认（去易有云）=="
QS_JS="files/www/luci-static/quickstart/index.js"
QS_HTM="files/usr/lib/lua/luci/view/quickstart/main.htm"
if echo "$REPO_BRANCH" | grep -q "25\.12"; then
    echo "  25.12 分支：跳过（固件自带 0.18.0 磁贴首页，不做覆盖）"
elif [ -f "$QS_JS" ]; then
    echo "  index.js: $(wc -c < "$QS_JS") 字节, linkease 残留引用 $(grep -o 'linkease' "$QS_JS" | wc -l) 处, md5 $(md5sum "$QS_JS" | cut -d' ' -f1)"
else
    echo "  !! 缺少 $QS_JS"
fi
if echo "$REPO_BRANCH" | grep -q "25\.12"; then
    :
elif [ -f "$QS_HTM" ]; then
    echo "  main.htm: $(wc -c < "$QS_HTM") 字节, $(grep -o 'quickstart/index.js?v=[^"]*' "$QS_HTM")"
else
    echo "  !! 缺少 $QS_HTM"
fi

echo "== 关键软件包确认 =="
grep -E "CONFIG_PACKAGE_luci-app-(store|fileassistant|l2tp-vpn|eqos|poweroff|socat|dockerman|samba4|diskman|nfs|mergerfs|cifs-mount|unishare|upnp|wol|ddns|fan|cpufreq|quickstart|ota|package-manager|firewall|ttyd|filetransfer|argon-config|oaf)=" .config || true
