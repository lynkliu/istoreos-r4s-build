#
# 本地包：IPv6 防火墙放行 + DNS 策略修复（obv6-ipv6-dns-fix）
# 内容来自自建 IPK obv6-ipv6-dns-fix_1.0.0_all.ipk：
#   - obv6-fix：常驻 IPv6 防火墙守卫（清掉 open-box 注入的 v6 reject，补回 v6 放行）
#   - obv6-dns：开机一次性把 DNS 策略设为 prefer_ipv4（保留 AAAA 记录）
#

include $(TOPDIR)/rules.mk

PKG_NAME:=obv6-ipv6-dns-fix
PKG_VERSION:=1.0.0
PKG_RELEASE:=1
PKG_LICENSE:=GPL-2.0
PKG_MAINTAINER:=lynkliu

include $(INCLUDE_DIR)/package.mk

define Package/obv6-ipv6-dns-fix
  SECTION:=net
  CATEGORY:=Network
  TITLE:=IPv6 防火墙放行 + DNS 策略修复
  PKGARCH:=all
  DEPENDS:=+procd +busybox
endef

define Package/obv6-ipv6-dns-fix/description
 保持 IPv6 防火墙放行规则不被清除，并把 DNS 策略恢复为 prefer_ipv4（同时保留
 AAAA 记录）。含两个 procd 服务：常驻的 IPv6 守卫与开机一次性 DNS 修复。
endef

define Build/Prepare
	mkdir -p $(PKG_BUILD_DIR)
endef

define Build/Compile
endef

define Package/obv6-ipv6-dns-fix/install
	$(INSTALL_DIR) $(1)/etc/init.d $(1)/etc/rc.d $(1)/usr/sbin
	$(CP) ./files/. $(1)/
	chmod 0755 $(1)/etc/init.d/obv6-fix $(1)/etc/init.d/obv6-dns
	chmod 0755 $(1)/usr/sbin/obv6-fix.sh $(1)/usr/sbin/obv6-dns-fix.sh $(1)/usr/sbin/obv6-dns-once.sh
endef

$(eval $(call BuildPackage,obv6-ipv6-dns-fix))
