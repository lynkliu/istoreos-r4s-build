include $(TOPDIR)/rules.mk

PKG_NAME:=obv6-ipv6-dns-fix
PKG_VERSION:=1.0.0
PKG_RELEASE:=1
PKG_LICENSE:=MIT
PKG_MAINTAINER:=lynkliu

include $(INCLUDE_DIR)/package.mk

define Package/obv6-ipv6-dns-fix
  SECTION:=net
  CATEGORY:=Network
  TITLE:=IPv6 直连放行 + Open-Box DNS 策略修复（prefer_ipv4）
  DEPENDS:=+procd +busybox
  PKGARCH:=all
endef

define Package/obv6-ipv6-dns-fix/description
  清除 Open-Box 在 fw4 / sing-box 链里注入的 IPv6 封锁规则，让 LAN 终端可以直连 IPv6；
  同时把 DNS 策略恢复为 prefer_ipv4（保留 AAAA 记录）。
  两个 procd 服务：obv6-fix（常驻守护，定时补回放行规则）、obv6-dns（开机一次性修复）。
  幂等实现，重复执行不会产生重复规则。
endef

# 纯脚本包，无源码可编；不覆盖的话默认会在 PKG_BUILD_DIR 里跑 make 并报
# "No targets specified and no makefile found"
define Build/Compile
	true
endef

define Package/obv6-ipv6-dns-fix/install
	$(INSTALL_DIR) $(1)/etc/init.d
	$(INSTALL_BIN) ./files/etc/init.d/obv6-fix $(1)/etc/init.d/obv6-fix
	$(INSTALL_BIN) ./files/etc/init.d/obv6-dns $(1)/etc/init.d/obv6-dns
	$(INSTALL_DIR) $(1)/usr/sbin
	$(INSTALL_BIN) ./files/usr/sbin/obv6-fix.sh $(1)/usr/sbin/obv6-fix.sh
	$(INSTALL_BIN) ./files/usr/sbin/obv6-dns-fix.sh $(1)/usr/sbin/obv6-dns-fix.sh
	$(INSTALL_BIN) ./files/usr/sbin/obv6-dns-once.sh $(1)/usr/sbin/obv6-dns-once.sh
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