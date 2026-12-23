include $(TOPDIR)/rules.mk

PKG_NAME:=luci-app-stealth-suite
PKG_VERSION:=0.1.0

LUCI_TITLE:=Stealth Suite Network Protection & Control
LUCI_DESCRIPTION:=Modular OpenWrt firewall, network, routing and DNS protection suite
LUCI_DEPENDS:=+luci-base +luci-compat +stealth-suite-core +stealth-adblock
LUCI_PKGARCH:=all
PKG_RELEASE:=33

include $(TOPDIR)/feeds/luci/luci.mk

# call BuildPackage - OpenWrt buildroot signature
