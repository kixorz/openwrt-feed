#
# Hostrecord: keeps an AWS Route 53 record in sync with an interface address.
# Built from the tagged source tarball of https://github.com/kixorz/hostrecord.
# Run ./bump.sh hostrecord <version> from the feed root after tagging a release.
#

include $(TOPDIR)/rules.mk

PKG_NAME:=hostrecord
PKG_VERSION:=1.0.1
PKG_RELEASE:=1

PKG_SOURCE:=$(PKG_NAME)-v$(PKG_VERSION).tar.gz
PKG_SOURCE_URL:=https://codeload.github.com/kixorz/hostrecord/tar.gz/v$(PKG_VERSION)?
PKG_HASH:=5db86237438160369765bc18fdf86c2af204c93a9fb64213aad38bb7edfbfb5b

PKG_MAINTAINER:=Adam Konrad <git@adamkonrad.com>
PKG_LICENSE:=MIT
PKG_LICENSE_FILES:=LICENSE.md

PKG_BUILD_DEPENDS:=golang/host
PKG_BUILD_PARALLEL:=1
PKG_BUILD_FLAGS:=no-mips16

# The module is named "hostrecord" (go.mod), so that is also the Go package
# path. main.version is what `hostrecord -version` prints.
GO_PKG:=hostrecord
GO_PKG_LDFLAGS_X:=main.version=v$(PKG_VERSION)

include $(INCLUDE_DIR)/package.mk
# Works in any feed, unlike ../../lang/golang/golang-package.mk, which only
# resolves inside the official packages feed.
include $(TOPDIR)/feeds/packages/lang/golang/golang-package.mk

define Package/hostrecord
  SECTION:=net
  CATEGORY:=Network
  TITLE:=Keep an AWS Route 53 record in sync with an interface address
  URL:=https://github.com/kixorz/hostrecord
  # ca-bundle: the daemon talks HTTPS to AWS and needs the system root
  # certificates. The binary is otherwise self-contained.
  DEPENDS:=$(GO_ARCH_DEPENDS) +ca-bundle
endef

define Package/hostrecord/description
  Hostrecord watches the IP addresses of one network interface through the
  kernel (rtnetlink) and keeps the A and AAAA records of a name in an AWS
  Route 53 hosted zone in sync with them.
endef

# User settings (and the AWS secret) survive upgrades.
define Package/hostrecord/conffiles
/etc/config/hostrecord
endef

# INSTALL_CONF installs the UCI file with mode 0600: it holds the AWS secret.
define Package/hostrecord/install
	$(call GoPackage/Package/Install/Bin,$(1))

	$(INSTALL_DIR) $(1)/etc/config
	$(INSTALL_CONF) ./files/hostrecord.config $(1)/etc/config/hostrecord

	$(INSTALL_DIR) $(1)/etc/init.d
	$(INSTALL_BIN) ./files/hostrecord.init $(1)/etc/init.d/hostrecord
endef

$(eval $(call GoBinPackage,hostrecord))
$(eval $(call BuildPackage,hostrecord))
