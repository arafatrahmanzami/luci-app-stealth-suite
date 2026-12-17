include $(TOPDIR)/rules.mk

PKG_NAME:=stealth-suite
PKG_VERSION:=0.1.0
PKG_RELEASE:=1
PKG_LICENSE:=MIT
PKG_MAINTAINER:=Stealth Suite contributors
PKGARCH:=all

include $(INCLUDE_DIR)/package.mk

define Package/stealth-suite
  SECTION:=net
  CATEGORY:=Network
  TITLE:=Stealth Suite network protection and AdBlock
  URL:=https://github.com/arafatrahmanzami/luci-app-stealth-suite
  DEPENDS:=+luci-app-stealth-suite
endef

define Package/stealth-suite/description
 Lightweight network-wide DNS ad and phishing protection with a LuCI web interface.
 This meta-package installs the Stealth Suite LuCI application and its AdBlock engine.
endef

define Build/Compile
endef

define Package/stealth-suite/install
endef

$(eval $(call BuildPackage,stealth-suite))
