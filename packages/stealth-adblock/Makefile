include $(TOPDIR)/rules.mk

PKG_NAME:=stealth-adblock
PKG_VERSION:=0.1.0
PKG_RELEASE:=11
PKG_LICENSE:=MIT
PKG_MAINTAINER:=Stealth Suite contributors

include $(INCLUDE_DIR)/package.mk

define Package/stealth-adblock
  SECTION:=net
  CATEGORY:=Network
  TITLE:=Stealth Suite lightweight DNS ad and phishing blocker
  PKGARCH:=all
  URL:=https://github.com/arafatrahmanzami/luci-app-stealth-suite
  DEPENDS:=+uci
endef

define Package/stealth-adblock/description
 Independent, lightweight DNS domain filtering with multiple feeds,
 local exceptions, safe dnsmasq integration and rollback.
endef

define Package/stealth-adblock/postinst
#!/bin/sh
[ -n "$${IPKG_INSTROOT}" ] && exit 0
# Enable the boot hook only; global DNS protection remains disabled by default.
[ -x /etc/init.d/stealth-adblock ] && /etc/init.d/stealth-adblock enable >/dev/null 2>&1 || :
exit 0
endef

define Package/stealth-adblock/prerm
#!/bin/sh
[ -n "$${IPKG_INSTROOT}" ] && exit 0
# Preserve the live DNS policy during an in-place package upgrade.
[ "$${1:-remove}" = "upgrade" ] && exit 0
if [ "$$(uci -q get stealth-adblock.main.enabled 2>/dev/null)" = "1" ]; then
        /usr/sbin/stealth-adblock disable >/dev/null 2>&1 || exit 1
fi
[ -x /etc/init.d/stealth-adblock ] && /etc/init.d/stealth-adblock disable >/dev/null 2>&1 || :
exit 0
endef

define Build/Compile
endef

define Package/stealth-adblock/install
	$(INSTALL_DIR) $(1)/etc/config
	$(INSTALL_CONF) ./files/etc/config/stealth-adblock $(1)/etc/config/stealth-adblock
	$(INSTALL_DIR) $(1)/etc/init.d
	$(INSTALL_BIN) ./files/etc/init.d/stealth-adblock $(1)/etc/init.d/stealth-adblock
	$(INSTALL_DIR) $(1)/usr/sbin
	$(INSTALL_BIN) ./files/usr/sbin/stealth-adblock $(1)/usr/sbin/stealth-adblock
	$(INSTALL_DIR) $(1)/usr/lib/stealth-adblock
	$(INSTALL_DATA) ./files/usr/lib/stealth-adblock/lib.sh $(1)/usr/lib/stealth-adblock/lib.sh
	$(INSTALL_DATA) ./files/usr/lib/stealth-adblock/backup.sh $(1)/usr/lib/stealth-adblock/backup.sh
	$(INSTALL_DATA) ./files/usr/lib/stealth-adblock/network-policy.sh $(1)/usr/lib/stealth-adblock/network-policy.sh
	$(INSTALL_DATA) ./files/usr/lib/stealth-adblock/cli-core.sh $(1)/usr/lib/stealth-adblock/cli-core.sh
	$(INSTALL_DATA) ./files/usr/lib/stealth-adblock/cli-unbound.sh $(1)/usr/lib/stealth-adblock/cli-unbound.sh
	$(INSTALL_DATA) ./files/usr/lib/stealth-adblock/cli-feed-build.sh $(1)/usr/lib/stealth-adblock/cli-feed-build.sh
	$(INSTALL_DATA) ./files/usr/lib/stealth-adblock/cli-dnsmasq.sh $(1)/usr/lib/stealth-adblock/cli-dnsmasq.sh
	$(INSTALL_DATA) ./files/usr/lib/stealth-adblock/cli-smartdns.sh $(1)/usr/lib/stealth-adblock/cli-smartdns.sh
	$(INSTALL_DATA) ./files/usr/lib/stealth-adblock/cli-refresh.sh $(1)/usr/lib/stealth-adblock/cli-refresh.sh
	$(INSTALL_DATA) ./files/usr/lib/stealth-adblock/cli-explain.sh $(1)/usr/lib/stealth-adblock/cli-explain.sh
	$(INSTALL_DATA) ./files/usr/lib/stealth-adblock/cli-stats.sh $(1)/usr/lib/stealth-adblock/cli-stats.sh
	$(INSTALL_DATA) ./files/usr/lib/stealth-adblock/cli-rules.sh $(1)/usr/lib/stealth-adblock/cli-rules.sh
	$(INSTALL_DATA) ./files/usr/lib/stealth-adblock/cli-state.sh $(1)/usr/lib/stealth-adblock/cli-state.sh
	$(INSTALL_DATA) ./files/usr/lib/stealth-adblock/cli-main.sh $(1)/usr/lib/stealth-adblock/cli-main.sh
	$(INSTALL_DATA) ./files/usr/lib/stealth-adblock/normalize.awk $(1)/usr/lib/stealth-adblock/normalize.awk
	$(INSTALL_DATA) ./files/usr/lib/stealth-adblock/compile.awk $(1)/usr/lib/stealth-adblock/compile.awk
endef

$(eval $(call BuildPackage,stealth-adblock))
