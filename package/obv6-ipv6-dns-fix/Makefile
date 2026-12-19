include $(TOPDIR)/rules.mk

PKG_NAME:=obv6-ipv6-dns-fix
PKG_VERSION:=1.1.2
PKG_RELEASE:=1
PKG_LICENSE:=MIT
PKG_MAINTAINER:=lynkliu

include $(INCLUDE_DIR)/package.mk

define Package/obv6-ipv6-dns-fix
  SECTION:=net
  CATEGORY:=Network
  TITLE:=IPv6 直连放行 + Open-Box DNS 策略守护（prefer_ipv4）
  DEPENDS:=+procd +busybox +jq
  PKGARCH:=all
endef

define Package/obv6-ipv6-dns-fix/description
  清除 Open-Box 在 fw4 / sing-box 链里注入的 IPv6 封锁规则，让 LAN 终端可以直连 IPv6；
  同时守护 DNS 策略，防止 Open-Box 升级/内核重启把它改回 ipv4_only 导致 AAAA 全空。
  1.1.2 起 DNS 修复改为 cron 每分钟检查（procd 守护会被 open-box 重启挂起，已弃用），
  修复后冷却 10 分钟，避免反复重启内核。
  幂等实现，重复执行不会产生重复规则。
endef

# 纯脚本包，无源码可编
define Build/Compile
	true
endef

define Package/obv6-ipv6-dns-fix/install
	$(INSTALL_DIR) $(1)/etc/init.d $(1)/etc/rc.d
	$(INSTALL_BIN) ./files/etc/init.d/obv6-fix $(1)/etc/init.d/obv6-fix
	$(INSTALL_BIN) ./files/etc/init.d/obv6-dns $(1)/etc/init.d/obv6-dns
	# 开机自启（编进固件时不会执行 postinst，只能靠 rc.d 链接）
	ln -sf ../init.d/obv6-fix $(1)/etc/rc.d/S98obv6-fix
	ln -sf ../init.d/obv6-dns $(1)/etc/rc.d/S99obv6-dns
	$(INSTALL_DIR) $(1)/usr/sbin
	$(INSTALL_BIN) ./files/usr/sbin/obv6-fix.sh $(1)/usr/sbin/obv6-fix.sh
	$(INSTALL_BIN) ./files/usr/sbin/obv6-dns-fix.sh $(1)/usr/sbin/obv6-dns-fix.sh
	$(INSTALL_BIN) ./files/usr/sbin/obv6-dns-check.sh $(1)/usr/sbin/obv6-dns-check.sh
endef

# 装进系统后立刻启用并跑一遍；构建进镜像时不执行
define Package/obv6-ipv6-dns-fix/postinst
#!/bin/sh
[ -n "$${IPKG_INSTROOT}" ] && exit 0
/etc/init.d/obv6-fix enable
/etc/init.d/obv6-dns enable
/etc/init.d/obv6-fix start
/etc/init.d/obv6-dns start
exit 0
endef

define Package/obv6-ipv6-dns-fix/prerm
#!/bin/sh
[ -n "$${IPKG_INSTROOT}" ] && exit 0
/etc/init.d/obv6-fix stop 2>/dev/null
/etc/init.d/obv6-dns stop 2>/dev/null
/etc/init.d/obv6-fix disable 2>/dev/null
/etc/init.d/obv6-dns disable 2>/dev/null
exit 0
endef

$(eval $(call BuildPackage,obv6-ipv6-dns-fix))
