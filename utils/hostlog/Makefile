#
# Hostlog: syslog server with visibility scoring, web UI and MCP.
# Built from the tagged source tarball of https://github.com/kixorz/hostlog.
# Run ./bump.sh hostlog <version> from the feed root after tagging a release.
#

include $(TOPDIR)/rules.mk

PKG_NAME:=hostlog
PKG_VERSION:=1.0.4
PKG_RELEASE:=1

PKG_SOURCE:=$(PKG_NAME)-v$(PKG_VERSION).tar.gz
PKG_SOURCE_URL:=https://codeload.github.com/kixorz/hostlog/tar.gz/v$(PKG_VERSION)?
PKG_HASH:=b8685bc1d8b9ae6d0d6b6faf0c89e85b0df13e838fc860c6fb288515c0d02fe3

PKG_MAINTAINER:=Adam Konrad <git@adamkonrad.com>
PKG_LICENSE:=MIT
PKG_LICENSE_FILES:=LICENSE.md

PKG_BUILD_DEPENDS:=golang/host
PKG_BUILD_PARALLEL:=1
PKG_BUILD_FLAGS:=no-mips16

GO_PKG:=hostlog

include $(INCLUDE_DIR)/package.mk
# Works in any feed, unlike ../../lang/golang/golang-package.mk, which only
# resolves inside the official packages feed.
include $(TOPDIR)/feeds/packages/lang/golang/golang-package.mk

define Package/hostlog
  SECTION:=utils
  CATEGORY:=Utilities
  TITLE:=Hostlog syslog server
  URL:=https://github.com/kixorz/hostlog
  DEPENDS:=$(GO_ARCH_DEPENDS)
endef

define Package/hostlog/description
  A syslog server with visibility scoring and MCP support.
endef

define Package/hostlog/conffiles
/etc/config/hostlog
endef

define Package/hostlog/install
	$(call GoPackage/Package/Install/Bin,$(1))
	$(INSTALL_DIR) $(1)/etc/init.d
	$(INSTALL_BIN) ./files/hostlog.init $(1)/etc/init.d/hostlog
	$(INSTALL_DIR) $(1)/etc/config
	$(INSTALL_CONF) ./files/hostlog.config $(1)/etc/config/hostlog
endef

$(eval $(call GoBinPackage,hostlog))
$(eval $(call BuildPackage,hostlog))
