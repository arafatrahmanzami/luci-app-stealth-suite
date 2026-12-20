include $(TOPDIR)/rules.mk

PKG_NAME:=stealth-suite
PKG_VERSION:=0.3.0
PKG_RELEASE:=7
PKG_LICENSE:=MIT
PKG_MAINTAINER:=Stealth Suite contributors
PKGARCH:=all

include $(INCLUDE_DIR)/package.mk

define Package/stealth-suite
  SECTION:=net
  CATEGORY:=Network
  TITLE:=Stealth Suite Network Protection and Control Suite
  URL:=https://github.com/arafatrahmanzami/luci-app-stealth-suite
  DEPENDS:=+stealth-suite-core +stealth-adblock +luci-app-stealth-suite
endef

define Package/stealth-suite/description
 Installs the modular Stealth Suite core, router-wide DNS protection engine
 and unified LuCI application. Optional integrations remain capability-driven.
endef

define Build/Compile
endef

define Package/stealth-suite/install
endef

$(eval $(call BuildPackage,stealth-suite))
