#!/bin/sh
# TEST HELPER. Builds a tiny fake, signed ipk feed without the OpenWrt SDK
# build, to exercise scripts/verify-ipk-feed.sh.
#
# Usage: scripts/make-fake-ipk-feed.sh <site-dir> [arch] [release] [packages]
#   site-dir  directory to write; the feed goes to <site-dir>/<major.minor>/<arch>/omnia/
#             and the public key to <site-dir>/omnia-usign.pub
#   arch      default x86_64
#   release   default 24.10.8 (selects the SDK image ghcr.io/openwrt/sdk:x86_64-<release>
#             that provides usign, ipkg-build and ipkg-make-index.sh)
#   packages  default "hostlog hostrecord" (space separated)
#
# The throwaway key pair is written OUTSIDE the site, to <site-dir>.keys/:
#   usign.sec / usign.pub   signs the feed; usign.pub is also <site-dir>/omnia-usign.pub
#   other.pub               an unrelated public key (for the "wrong key" negative test)
# Never put a real signing key here.
#
# The packages contain shell scripts only: <pkg> and /usr/bin/<pkg> (prints
# "<pkg> v0.0.0-test"), /etc/config/<pkg> (0600), /etc/init.d/<pkg> (0755).
# Needs docker. The fake packages are Architecture-tagged with <arch>.
set -eu

[ $# -ge 1 ] || {
	sed -n '2,/^set -eu/p' "$0" | sed '$d; s/^# \{0,1\}//' >&2
	exit 2
}

site=$1
arch=${2:-x86_64}
release=${3:-24.10.8}
packages=${4:-hostlog hostrecord}
mm=${release%.*}
sdk=${SDK_IMAGE:-ghcr.io/openwrt/sdk:x86_64-$release}

mkdir -p "$site"
site=$(cd "$site" && pwd -P)
keys="$site.keys"
mkdir -p "$keys"
feed="$site/$mm/$arch/omnia"
rm -rf "${site:?}/$mm/$arch"
mkdir -p "$feed"

uid=$(id -u)
gid=$(id -g)

# Everything runs inside the SDK container (usign, GNU tar, ipkg-build).
# (as root, so the files in the ipks are owned by root like in a real build; the
# outputs are chowned back to the calling user at the end)
docker run --rm --user 0:0 \
	-v "$site:/site" -v "$keys:/keys" \
	-e HOST_UID="$uid" -e HOST_GID="$gid" -e ARCH="$arch" -e MM="$mm" -e PACKAGES="$packages" \
	--entrypoint sh "$sdk" -c '
set -eu
B=/builder/scripts
USIGN=/builder/staging_dir/host/bin/usign
export MKHASH=/builder/staging_dir/host/bin/mkhash
work=$(mktemp -d)

[ -f /keys/usign.sec ] || $USIGN -G -c "fake omnia feed (TEST ONLY)" -s /keys/usign.sec -p /keys/usign.pub
[ -f /keys/other.pub ] || {
	$USIGN -G -c "unrelated key (TEST ONLY)" -s "$work/other.sec" -p /keys/other.pub
}
cp /keys/usign.pub /site/omnia-usign.pub

feed=/site/$MM/$ARCH/omnia
for pkg in $PACKAGES; do
	root=$work/$pkg
	mkdir -p "$root/CONTROL" "$root/usr/bin" "$root/etc/config" "$root/etc/init.d"
	printf "#!/bin/sh\necho \"%s v0.0.0-test\"\n" "$pkg" >"$root/usr/bin/$pkg"
	chmod 0755 "$root/usr/bin/$pkg"
	printf "# fake config\n" >"$root/etc/config/$pkg"
	chmod 0600 "$root/etc/config/$pkg"
	printf "#!/bin/sh /etc/rc.common\nSTART=99\nUSE_PROCD=1\nstart_service() { :; }\n" >"$root/etc/init.d/$pkg"
	chmod 0755 "$root/etc/init.d/$pkg"
	echo "/etc/config/$pkg" >"$root/CONTROL/conffiles"
	cat >"$root/CONTROL/control" <<CTL
Package: $pkg
Version: 0.0.0-r1
Depends: libc
Section: utils
Architecture: $ARCH
Maintainer: test <test@example.invalid>
Description: fake $pkg for feed verification tests
CTL
	chmod 0755 "$root/CONTROL"
	sh $B/ipkg-build -m "" "$root" "$feed" >/dev/null
done

cd "$feed" || exit 1
bash $B/ipkg-make-index.sh . >Packages 2>/dev/null
gzip -9nc Packages >Packages.gz
$USIGN -S -m Packages -s /keys/usign.sec -x Packages.sig
rm -rf "$work"
chown -R "$HOST_UID:$HOST_GID" /site /keys
'

echo "fake feed:  $feed"
ls -l "$feed"
echo "public key: $site/omnia-usign.pub"
echo "other key:  $keys/other.pub (unrelated, for negative tests)"
