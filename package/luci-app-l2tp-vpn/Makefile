#
# 本地包：L2TP/IPsec VPN 服务（原生 strongSwan IKEv1 + xl2tpd，不跑容器）
# 数据来自用户自建 IPK luci-app-l2tp-vpn_1.0.0_all.ipk，此处改为源码内置编译
#

include $(TOPDIR)/rules.mk

PKG_NAME:=luci-app-l2tp-vpn
PKG_VERSION:=1.0.0
PKG_RELEASE:=1
PKG_LICENSE:=GPL-2.0
PKG_MAINTAINER:=lynkliu

include $(INCLUDE_DIR)/package.mk

define Package/luci-app-l2tp-vpn
  SECTION:=luci
  CATEGORY:=LuCI
  SUBMENU:=3. Applications
  TITLE:=L2TP/IPsec VPN 服务（strongSwan IKEv1 + xl2tpd）
  PKGARCH:=all
  DEPENDS:=+luci-compat +strongswan +xl2tpd +ppp-mod-pppol2tp \
	+kmod-l2tp +kmod-l2tp-ip +kmod-l2tp-eth +kmod-pppol2tp +kmod-pppox \
	+strongswan-charon +strongswan-mod-stroke +strongswan-mod-kernel-netlink +strongswan-mod-socket-default \
	+strongswan-mod-aes +strongswan-mod-sha1 +strongswan-mod-sha2 +strongswan-mod-hmac +strongswan-mod-des \
	+strongswan-mod-gmpdh +strongswan-mod-random +strongswan-mod-xcbc +strongswan-mod-kdf +strongswan-mod-fips-prf \
	+strongswan-mod-ctr +strongswan-mod-md5 +strongswan-mod-cmac
endef

define Package/luci-app-l2tp-vpn/description
 原生 L2TP/IPsec（IKEv1，PSK）VPN 服务端：管理账号、密码、PSK、DNS、
 虚拟地址池与可访问内网；Windows / iPhone 内置客户端可直接拨入。
endef

define Build/Prepare
	mkdir -p $(PKG_BUILD_DIR)
endef

define Build/Compile
endef

define Package/luci-app-l2tp-vpn/install
	$(INSTALL_DIR) $(1)/etc/config $(1)/etc/init.d
	$(INSTALL_DIR) $(1)/usr/sbin
	$(INSTALL_DIR) $(1)/usr/share/luci/menu.d $(1)/usr/share/rpcd/acl.d
	$(INSTALL_DIR) $(1)/usr/share/rpcd/ucode $(1)/usr/share/ucitrack
	$(INSTALL_DIR) $(1)/www/luci-static/resources/view/l2tp-vpn
	$(CP) ./files/. $(1)/
	chmod 0755 $(1)/etc/init.d/l2tpvpn
	chmod 0755 $(1)/usr/sbin/l2tpvpn-deploy.sh
	chmod 0755 $(1)/usr/sbin/l2tpvpn-firewall.sh
	chmod 0644 $(1)/usr/share/rpcd/ucode/luci.l2tpvpn
	chmod 0644 $(1)/www/luci-static/resources/view/l2tp-vpn/settings.js
endef

$(eval $(call BuildPackage,luci-app-l2tp-vpn))
