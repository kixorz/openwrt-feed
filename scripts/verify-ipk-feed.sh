#!/bin/sh
# Verifies an assembled GitHub Pages site the way a router uses the ipk feed.
#
# Usage: scripts/verify-ipk-feed.sh <site-dir> <arch> <release> [packages]
#   site-dir  directory laid out as <site-dir>/<major.minor>/<arch>/omnia/{Packages,
#             Packages.gz,Packages.sig,*.ipk} and <site-dir>/omnia-usign.pub
#   arch      package architecture, for example arm_cortex-a9_vfpv3-d16
#   release   full OpenWrt release, for example 24.10.8 (the site directory is 24.10)
#   packages  space separated packages that must be installable; default is the
#             environment variable EXPECTED_PACKAGES, else "hostlog hostrecord"
#
# What it does, inside a container of the official image openwrt/rootfs:<arch>-<release>:
#   1. serves <site-dir> over HTTP with the image's own uhttpd, on 127.0.0.1
#      (no host networking or port publishing, so it behaves the same under
#      OrbStack, Docker Desktop and GitHub's ubuntu runners)
#   2. installs the public key with opkg-key add, adds the feed to
#      /etc/opkg/customfeeds.conf, runs opkg update and opkg install
#   3. checks: signature reported as passed, binaries run, /etc/config/<pkg> is 0600,
#      /etc/init.d/<pkg> is executable
#   4. negative tests: without the key and with a tampered Packages file, opkg update
#      must report "Signature check failed" and opkg must drop the package list
#
# opkg 24.10 behavior (verified): when the signature check fails, `opkg update` still
# exits 0. It prints "Signature check failed." and drops the list, so the failure only
# shows in the message and in the missing list /var/opkg-lists/omnia. The checks assert on that.
#
# Requirements: docker, and network access from the container (the install pulls
# libc and other dependencies from downloads.openwrt.org). Images exist per
# architecture; there is no aarch64_cortex-a53 rootfs, so aarch64_generic is used
# with an added `arch aarch64_cortex-a53` line. Non-native
# architectures need qemu binfmt (on GitHub runners: docker/setup-qemu-action).
#
# Environment: ROOTFS_IMAGE overrides the image, ROOTFS_PLATFORM the docker platform.
set -eu

if [ $# -lt 3 ] || [ $# -gt 4 ]; then
	sed -n '2,/^set -eu/p' "$0" | sed '$d; s/^# \{0,1\}//' >&2
	exit 2
fi

site=$1
arch=$2
release=$3
packages=${4:-${EXPECTED_PACKAGES:-hostlog hostrecord}}

case "$release" in
[0-9]*.[0-9]*.[0-9]*) ;;
*)
	echo "error: release must be the full version, like 24.10.8, got '$release'" >&2
	exit 2
	;;
esac
mm=${release%.*}

[ -d "$site" ] || {
	echo "error: site directory not found: $site" >&2
	exit 2
}
site=$(cd "$site" && pwd -P)
feed_dir=$site/$mm/$arch/omnia
for f in Packages Packages.gz Packages.sig; do
	[ -s "$feed_dir/$f" ] || {
		echo "FAIL: missing or empty $feed_dir/$f" >&2
		exit 1
	}
done
[ -s "$site/omnia-usign.pub" ] || {
	echo "FAIL: missing or empty $site/omnia-usign.pub" >&2
	exit 1
}

# Image architecture. The only rootfs images for 24.10 use the architecture name in
# the tag. aarch64_cortex-a53 has none; its generic sibling does, and an extra
# `arch aarch64_cortex-a53` line makes opkg accept our packages.
image_arch=$arch
extra_arch=
case "$arch" in
aarch64_cortex-a53)
	image_arch=aarch64_generic
	# a configured arch list replaces opkg's default one, so list all of them
	extra_arch="arch all 1;arch noarch 1;arch aarch64_generic 10;arch aarch64_cortex-a53 15"
	;;
esac
image=${ROOTFS_IMAGE:-openwrt/rootfs:$image_arch-$release}
if [ -n "${ROOTFS_PLATFORM:-}" ]; then
	platform=$ROOTFS_PLATFORM
elif [ "$image_arch" = x86_64 ]; then
	platform=linux/amd64
else
	# the OpenWrt rootfs manifests use the package architecture as platform name
	platform=linux/$image_arch
fi

name=verify-ipk-feed-$$
cleanup() {
	docker rm -f "$name" >/dev/null 2>&1 || true
}
trap cleanup EXIT INT TERM

echo "verify-ipk-feed: $arch $release, image $image ($platform), packages: $packages"

if docker run --rm -i --name "$name" --platform "$platform" \
	-v "$site:/site:ro" \
	-e ARCH="$arch" -e MM="$mm" -e PACKAGES="$packages" -e EXTRA_ARCH="$extra_arch" \
	"$image" sh -s <<'INNER'
set -eu

fail() {
	echo "FAIL: $*" >&2
	exit 1
}
step() { echo "== $*"; }
show() { sed 's/^/    /' "$1" >&2; }
# Shows only the lines of the opkg update log that concern the given feed URL.
show_update() { grep -F -A1 "$1" "$UPDATE_LOG" | sed 's/^/    /' >&2 || true; }

mkdir -p /var/lock /var/opkg-lists /tmp/work
[ -x /usr/sbin/uhttpd ] || fail "uhttpd not found in the image"
if [ -n "$EXTRA_ARCH" ]; then
	echo "$EXTRA_ARCH" | tr ';' '\n' >>/etc/opkg.conf
fi

base=http://127.0.0.1:8080
feed=$base/$MM/$ARCH/omnia

uhttpd -f -p 127.0.0.1:8080 -h /site >/tmp/work/uhttpd1.log 2>&1 &
# tampered copy of the feed for the second negative test
mkdir -p /tmp/tampered
cp -R /site/. /tmp/tampered/
echo "# tampered" >>"/tmp/tampered/$MM/$ARCH/omnia/Packages"
gzip -9nc "/tmp/tampered/$MM/$ARCH/omnia/Packages" >"/tmp/tampered/$MM/$ARCH/omnia/Packages.gz"
uhttpd -f -p 127.0.0.1:8081 -h /tmp/tampered >/tmp/work/uhttpd2.log 2>&1 &

i=0
until wget -qO /dev/null "$feed/Packages.sig" 2>/dev/null; do
	i=$((i + 1))
	[ "$i" -lt 20 ] || fail "feed not reachable at $feed (uhttpd)"
	sleep 0.5
done
wget -qO /dev/null "http://127.0.0.1:8081/$MM/$ARCH/omnia/Packages.sig" || fail "tampered copy not served"

# Runs opkg update and sets UPDATE_LOG; $1 is the feed URL.
update_feed() {
	url=$1
	sed -i '/^src\/gz omnia /d' /etc/opkg/customfeeds.conf
	echo "src/gz omnia $url" >>/etc/opkg/customfeeds.conf
	rm -rf /var/opkg-lists/*
	UPDATE_LOG=/tmp/work/update.log
	opkg update >"$UPDATE_LOG" 2>&1 || true
}
# True if opkg reported the given result for the omnia Packages.sig.
sig_result() {
	url=$1
	want=$2
	awk -v u="$url/Packages.sig" -v w="$want" '
		index($0, "Downloading " u) { seen = 1; next }
		seen { if (index($0, w) == 1) found = 1; exit }
		END { exit found ? 0 : 1 }' "$UPDATE_LOG"
}

step "install public key"
wget -qO /tmp/work/omnia-usign.pub "$base/omnia-usign.pub" || fail "cannot fetch $base/omnia-usign.pub"
fp=$(usign -F -p /tmp/work/omnia-usign.pub) || fail "omnia-usign.pub is not a usign public key"
opkg-key add /tmp/work/omnia-usign.pub
[ -s "/etc/opkg/keys/$fp" ] || fail "key file /etc/opkg/keys/$fp was not created"
echo "   key fingerprint $fp"

step "opkg update"
update_feed "$feed"
if ! sig_result "$feed" "Signature check passed"; then
	show_update "$feed"
	fail "opkg update did not report 'Signature check passed' for $feed/Packages.sig"
fi
grep -q "Updated list of available packages in /var/opkg-lists/omnia" "$UPDATE_LOG" ||
	{ show_update "$feed"; fail "opkg update did not fetch the omnia list"; }
[ -s /var/opkg-lists/omnia ] || fail "/var/opkg-lists/omnia is missing"
echo "   signature check passed"

step "opkg install $PACKAGES"
# Post-install scripts print procd/ubus errors in a container; those are harmless,
# so success is judged by the package status, not by the exit code alone.
# shellcheck disable=SC2086
opkg install $PACKAGES >/tmp/work/install.log 2>&1 || echo "   (opkg install exit code non-zero, checking status)"
for p in $PACKAGES; do
	opkg status "$p" 2>/dev/null | grep -q "^Status: install .* installed" ||
		{ show /tmp/work/install.log; fail "package $p is not installed"; }
	echo "   installed: $(opkg list-installed "$p" | head -n 1)"
done

step "check installed files"
for p in $PACKAGES; do
	command -v "$p" >/dev/null || fail "/usr/bin/$p is not in PATH"
	[ -x "/usr/bin/$p" ] || fail "/usr/bin/$p is not executable"
	case "$p" in
	hostrecord)
		out=$("$p" -version 2>&1) || fail "'$p -version' failed: $out"
		case "$out" in
		*[0-9]*) echo "   $p -version: $out" ;;
		*) fail "'$p -version' printed no version: $out" ;;
		esac
		;;
	*)
		rc=0
		out=$("$p" -h 2>&1) || rc=$?
		# Go's flag package exits 0 (newer) or 2 (older) on -h
		case "$rc" in
		0 | 2) ;;
		*) fail "'$p -h' exit code $rc: $out" ;;
		esac
		[ -n "$out" ] || fail "'$p -h' printed nothing"
		echo "   $p -h: ok (exit $rc)"
		;;
	esac
	cfg=/etc/config/$p
	[ -f "$cfg" ] || fail "$cfg is missing"
	# busybox in the image has no stat
	# shellcheck disable=SC2012
	mode=$(ls -l "$cfg" | cut -c1-10)
	[ "$mode" = "-rw-------" ] || fail "$cfg has mode $mode, expected -rw------- (0600)"
	# shellcheck disable=SC2012
	owner=$(ls -l "$cfg" | awk '{print $3}')
	[ "$owner" = root ] || fail "$cfg is owned by $owner, expected root"
	init=/etc/init.d/$p
	[ -f "$init" ] || fail "$init is missing"
	[ -x "$init" ] || fail "$init is not executable"
	echo "   $p: $cfg 0600, $init executable"
done

step "negative test: public key removed"
opkg-key remove /tmp/work/omnia-usign.pub
[ ! -e "/etc/opkg/keys/$fp" ] || fail "could not remove the key"
update_feed "$feed"
sig_result "$feed" "Signature check failed" ||
	{ show_update "$feed"; fail "opkg update did not report 'Signature check failed' without the key"; }
[ ! -e /var/opkg-lists/omnia ] || fail "the omnia package list was kept after a failed signature check"
echo "   rejected: 'Signature check failed', package list dropped"

step "negative test: tampered Packages"
opkg-key add /tmp/work/omnia-usign.pub
update_feed "http://127.0.0.1:8081/$MM/$ARCH/omnia"
sig_result "http://127.0.0.1:8081/$MM/$ARCH/omnia" "Signature check failed" ||
	{ show_update "http://127.0.0.1:8081"; fail "opkg update did not report 'Signature check failed' for tampered Packages"; }
[ ! -e /var/opkg-lists/omnia ] || fail "the omnia package list was kept after a failed signature check"
echo "   rejected: 'Signature check failed', package list dropped"
INNER
then
	echo "PASS: $arch $release ($mm): signed feed installs on $image; bad signatures are rejected"
else
	echo "FAIL: $arch $release feed verification failed (see output above)" >&2
	exit 1
fi
