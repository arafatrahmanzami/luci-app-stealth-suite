include $(TOPDIR)/rules.mk

PKG_NAME:=stealth-suite-core
PKG_VERSION:=0.3.0
PKG_RELEASE:=128
PKG_LICENSE:=MIT
PKG_MAINTAINER:=Stealth Suite contributors
include $(INCLUDE_DIR)/package.mk

# The core package ships scripts/configuration only; no upstream source build is needed.
define Build/Compile
endef

define Package/stealth-suite-core
  SECTION:=net
  CATEGORY:=Network
  TITLE:=Stealth Suite capability and network control core
  PKGARCH:=all
  URL:=https://github.com/arafatrahmanzami/luci-app-stealth-suite
  DEPENDS:=+uci +ip-bridge
endef

define Package/stealth-suite-core/description
 Shared low-resource capability inventory, typed nftables firewall and bridge-family policy engines;
 guarded fw4 flow-offload defaults management with snapshots, timed confirmation and rollback;
 optional DSCP-class aggregate token-bucket policing, independent ownership,
 timed rollback and scoped captive-portal service exceptions,
 network/routing diagnostics, administrator-declared
 external resource ownership inventory, validated tunables and isolated core
 configuration backup/restore for Stealth Suite.
endef

define Package/stealth-suite-core/conffiles
/etc/config/stealth-suite
endef

define Package/stealth-suite-core/postinst
#!/bin/sh
[ -n "$${IPKG_INSTROOT}" ] && exit 0
[ -x /etc/init.d/stealth-suite ] && /etc/init.d/stealth-suite enable >/dev/null 2>&1 || :
[ -x /etc/init.d/stealth-suite-pcc-health ] && /etc/init.d/stealth-suite-pcc-health enable >/dev/null 2>&1 || :
[ -x /etc/init.d/stealth-suite-pcc-health ] && /etc/init.d/stealth-suite-pcc-health start >/dev/null 2>&1 || :
exit 0
endef

define Package/stealth-suite-core/install
	$(INSTALL_DIR) $(1)/etc/config
	$(INSTALL_CONF) ./files/etc/config/stealth-suite $(1)/etc/config/stealth-suite
	$(INSTALL_DIR) $(1)/etc/init.d
	$(INSTALL_BIN) ./files/etc/init.d/stealth-suite $(1)/etc/init.d/stealth-suite
	$(INSTALL_BIN) ./files/etc/init.d/stealth-suite-pcc-health $(1)/etc/init.d/stealth-suite-pcc-health
	$(INSTALL_DIR) $(1)/usr/sbin
	$(INSTALL_BIN) ./files/usr/sbin/stealth-suite $(1)/usr/sbin/stealth-suite
	$(INSTALL_DIR) $(1)/etc/hotplug.d/iface
	$(INSTALL_BIN) ./files/etc/hotplug.d/iface/95-stealth-suite-firewall $(1)/etc/hotplug.d/iface/95-stealth-suite-firewall
	$(INSTALL_BIN) ./files/etc/hotplug.d/iface/96-stealth-suite-tunables $(1)/etc/hotplug.d/iface/96-stealth-suite-tunables
	$(INSTALL_BIN) ./files/etc/hotplug.d/iface/97-stealth-suite-pcc $(1)/etc/hotplug.d/iface/97-stealth-suite-pcc
	$(INSTALL_DIR) $(1)/usr/lib/stealth-suite
	$(INSTALL_DATA) ./files/usr/lib/stealth-suite/lib.sh $(1)/usr/lib/stealth-suite/lib.sh
	$(INSTALL_DATA) ./files/usr/lib/stealth-suite/capabilities.sh $(1)/usr/lib/stealth-suite/capabilities.sh
	$(INSTALL_DATA) ./files/usr/lib/stealth-suite/inventory.sh $(1)/usr/lib/stealth-suite/inventory.sh
	$(INSTALL_DATA) ./files/usr/lib/stealth-suite/discovery.sh $(1)/usr/lib/stealth-suite/discovery.sh
	$(INSTALL_DATA) ./files/usr/lib/stealth-suite/routing.sh $(1)/usr/lib/stealth-suite/routing.sh
	$(INSTALL_DATA) ./files/usr/lib/stealth-suite/sqm-runtime.sh $(1)/usr/lib/stealth-suite/sqm-runtime.sh
	$(INSTALL_DATA) ./files/usr/lib/stealth-suite/pcc-mark.sh $(1)/usr/lib/stealth-suite/pcc-mark.sh
	$(INSTALL_DATA) ./files/usr/lib/stealth-suite/pcc.sh $(1)/usr/lib/stealth-suite/pcc.sh
	$(INSTALL_BIN) ./files/usr/lib/stealth-suite/pcc-watchdog.sh $(1)/usr/lib/stealth-suite/pcc-watchdog.sh
	$(INSTALL_BIN) ./files/usr/lib/stealth-suite/pcc-healthd.sh $(1)/usr/lib/stealth-suite/pcc-healthd.sh
	$(INSTALL_DATA) ./files/usr/lib/stealth-suite/tunables.sh $(1)/usr/lib/stealth-suite/tunables.sh
	$(INSTALL_DATA) ./files/usr/lib/stealth-suite/conntrack.sh $(1)/usr/lib/stealth-suite/conntrack.sh
	$(INSTALL_DATA) ./files/usr/lib/stealth-suite/firewall.sh $(1)/usr/lib/stealth-suite/firewall.sh
	$(INSTALL_DATA) ./files/usr/lib/stealth-suite/bridge.sh $(1)/usr/lib/stealth-suite/bridge.sh
	$(INSTALL_DATA) ./files/usr/lib/stealth-suite/bridge-network.sh $(1)/usr/lib/stealth-suite/bridge-network.sh
	$(INSTALL_BIN) ./files/usr/lib/stealth-suite/bridge-network-watchdog.sh $(1)/usr/lib/stealth-suite/bridge-network-watchdog.sh
	$(INSTALL_BIN) ./files/usr/lib/stealth-suite/bridge-watchdog.sh $(1)/usr/lib/stealth-suite/bridge-watchdog.sh
	$(INSTALL_DATA) ./files/usr/lib/stealth-suite/wan-zone.sh $(1)/usr/lib/stealth-suite/wan-zone.sh
	$(INSTALL_DATA) ./files/usr/lib/stealth-suite/presence.sh $(1)/usr/lib/stealth-suite/presence.sh
	$(INSTALL_BIN) ./files/usr/lib/stealth-suite/wan-zone-watchdog.sh $(1)/usr/lib/stealth-suite/wan-zone-watchdog.sh
	$(INSTALL_DATA) ./files/usr/lib/stealth-suite/fw4-manager.sh $(1)/usr/lib/stealth-suite/fw4-manager.sh
	$(INSTALL_DATA) ./files/usr/lib/stealth-suite/fw4-manager-nat.sh $(1)/usr/lib/stealth-suite/fw4-manager-nat.sh
	$(INSTALL_DATA) ./files/usr/lib/stealth-suite/fw4-manager-rule.sh $(1)/usr/lib/stealth-suite/fw4-manager-rule.sh
	$(INSTALL_BIN) ./files/usr/lib/stealth-suite/fw4-manager-watchdog.sh $(1)/usr/lib/stealth-suite/fw4-manager-watchdog.sh
	$(INSTALL_DATA) ./files/usr/lib/stealth-suite/backup.sh $(1)/usr/lib/stealth-suite/backup.sh
	$(INSTALL_DATA) ./files/usr/lib/stealth-suite/recovery.sh $(1)/usr/lib/stealth-suite/recovery.sh
	$(INSTALL_BIN) ./files/usr/lib/stealth-suite/firewall-watchdog.sh $(1)/usr/lib/stealth-suite/firewall-watchdog.sh
endef

$(eval $(call BuildPackage,stealth-suite-core))
