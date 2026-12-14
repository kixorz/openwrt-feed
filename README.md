# openwrt-feed

An OpenWrt package feed for [hostlog](https://github.com/kixorz/hostlog) and [hostrecord](https://github.com/kixorz/hostrecord). GitHub Actions builds the packages with the official OpenWrt SDK and publishes signed feeds on GitHub Pages, one per OpenWrt release line:

| Release line | Package format | Package manager | Typical systems |
|--------------|----------------|-----------------|-----------------|
| 25.12 | apk | `apk` | OpenWrt 25.12 or newer |
| 24.10 | ipk | `opkg` | OpenWrt 24.10, Turris OS 9.x |

| Package | Section | Description |
|---------|---------|-------------|
| `hostlog` | utils | Syslog server with a web UI, visibility scoring and MCP |
| `hostrecord` | net | Keeps an AWS Route 53 record in sync with an interface address |

This feed replaces the `hostlog-openwrt` fork of `openwrt/packages`, which is deprecated.

## Install on OpenWrt 25.12 or newer (apk)

Replace `<arch>` with your device's package architecture, shown by `apk --print-arch` (for example `aarch64_cortex-a53`, `arm_cortex-a9_vfpv3-d16` for a Turris Omnia, `mipsel_24kc`, `x86_64`).

```sh
wget -O /etc/apk/keys/omnia.pem https://kixorz.github.io/openwrt-feed/omnia.pem
echo "https://kixorz.github.io/openwrt-feed/25.12/<arch>/omnia/packages.adb" \
  >> /etc/apk/repositories.d/customfeeds.list
apk update
apk add hostrecord        # or hostlog
```

## Install on OpenWrt 24.10 and Turris OS 9 (opkg)

Needs OpenWrt 24.10 or Turris OS 9.x, which is based on it (opkg, ipk). Find the package architecture of the device:

```sh
opkg print-architecture      # the highest-priority entry that is not "all" or "noarch"
```

Replace `<arch>` with it (`arm_cortex-a9_vfpv3-d16`, `aarch64_cortex-a53` or `x86_64`, see the table below). The feed is signed with a usign key. `opkg-key add` stores a public key as `/etc/opkg/keys/<fingerprint>` (the fingerprint is printed by `usign -F -p <keyfile>`), and `opkg update` rejects a feed whose `Packages.sig` does not match a key in that directory.

```sh
wget -O /tmp/omnia-usign.pub https://kixorz.github.io/openwrt-feed/omnia-usign.pub
opkg-key add /tmp/omnia-usign.pub
echo "src/gz omnia https://kixorz.github.io/openwrt-feed/24.10/<arch>/omnia" \
  >> /etc/opkg/customfeeds.conf
opkg update && opkg install hostrecord hostlog
```

Install only the package you need if you do not want both. On 24.10, `hostrecord` is available from version 1.0.1 (see Notes). `opkg update` also exits with status 0 when the signature check fails, so read its output: a good feed prints `Signature check passed.`, a bad one prints `Signature check failed.` and its package list is dropped, so the install then reports `Unknown package`.

### Turris OS

- Turris Omnia (`arm_cortex-a9_vfpv3-d16`) and Turris MOX (`aarch64_cortex-a53`): use the commands above.
- Turris Omnia NG reports `aarch64_cortex-a73_neon-vfpv4`, which this feed does not build. The `aarch64_cortex-a53` packages are expected to run on its Cortex-A73 cores. This is a workaround, not a supported configuration: tell opkg to accept that architecture as well and use `aarch64_cortex-a53` in the feed URL. Any `arch` line in `/etc/opkg.conf` replaces opkg's built-in default list (verified on OpenWrt 24.10), so list the default ones too:
  ```
  arch all 1
  arch noarch 1
  arch aarch64_cortex-a73_neon-vfpv4 10
  arch aarch64_cortex-a53 5
  ```
  Run `opkg print-architecture` afterwards and compare. Not tested on a Turris Omnia NG.
- Turris 1.x (`turris1x`, `powerpc_8548`) is not supported.
- Not tested: packages installed with opkg are not managed by the Turris updater, which may remove them again during an update, and it is not known whether they survive a Turris OS upgrade. Making the installation persistent through the updater (a `Repository` and `Install` entry in `/etc/updater/conf.d/`) has not been tried on a real device. Only the opkg steps above were run, in OpenWrt 24.10 containers with test packages, not on Turris hardware.

## Configuration and architectures

Configuration is in `/etc/config/hostrecord` and `/etc/config/hostlog`, see the READMEs of the two projects. Both services are disabled or unconfigured until you set them up.

Architectures that are not in the list below are not built. Add one to the matrix in `.github/workflows/build.yml`.

| Architecture | 25.12 (apk) | 24.10 (ipk) | Typical devices |
|--------------|:-----------:|:-----------:|-----------------|
| `x86_64` | yes | yes (for testing) | PCs, VMs |
| `aarch64_cortex-a53` | yes | yes | Turris MOX, many arm64 routers |
| `arm_cortex-a9_vfpv3-d16` | yes | yes | Turris Omnia |
| `arm_cortex-a7_neon-vfpv4` | yes | no | many armv7 routers |
| `mipsel_24kc`, `mips_24kc` | yes | no | many older routers |

## Layout

```
net/hostrecord/    Makefile, files/hostrecord.{config,init}
utils/hostlog/     Makefile, files/hostlog.{config,init}
bump.sh            point a package at a released version
keys/              omnia-usign.pub, the public usign key of the 24.10 feed
scripts/           verify-ipk-feed.sh (checks the built 24.10 feed in an OpenWrt container),
                   make-fake-ipk-feed.sh (test helper, builds a small fake signed ipk feed)
.github/workflows/build.yml
```

Each Makefile downloads the tagged source tarball of the project (`codeload.github.com/kixorz/<project>/tar.gz/v<version>`), checks its sha256 (`PKG_HASH`) and builds it with the OpenWrt Go toolchain.

## Releasing a new version

1. Tag the project, for example `git tag v1.0.4 && git push --tags` in `hostlog`.
2. In this repository run `./bump.sh hostlog 1.0.4`. It downloads the tarball, and rewrites `PKG_VERSION`, `PKG_RELEASE` and `PKG_HASH`.
3. Commit and push to `main`: `git commit -am "hostlog 1.0.4" && git push`. The push builds and publishes the feed. To republish without a change, run `gh workflow run build.yml`.

If only the packaging changes (init script, config), raise `PKG_RELEASE` by one instead of the version.

## One-time setup

1. **Signing key for 25.12 (apk).** Generate a key pair and keep the private key secret:
   ```sh
   openssl ecparam -name prime256v1 -genkey -noout -out private-key.pem
   ```
   Add the contents of `private-key.pem` as the repository secret `APK_PRIVATE_KEY`. The workflow derives the public key from it and publishes it as `omnia.pem`. Without the secret the feed is unsigned.
2. **Signing key for 24.10 (ipk, usign).** Generate a usign key pair with the `usign` of the OpenWrt SDK, for example from its container:
   ```sh
   docker run --rm -v "$PWD:/out" --user "$(id -u):$(id -g)" --entrypoint \
     /builder/staging_dir/host/bin/usign ghcr.io/openwrt/sdk:x86_64-24.10.8 \
     -G -c "omnia feed" -s /out/usign.sec -p /out/usign.pub
   ```
   which is `usign -G -c "omnia feed" -s usign.sec -p usign.pub`. Add the contents of `usign.sec` as the repository secret `KEY_BUILD`. Commit the public key as `keys/omnia-usign.pub`; the workflow publishes it as `omnia-usign.pub`. It must be the pair of `KEY_BUILD`, otherwise routers reject the feed.
3. **GitHub Pages.** In Settings, Pages, set the source to "GitHub Actions".
4. Create the repository as `kixorz/openwrt-feed`, or change the URLs in this README and in the Makefiles' `URL` if you use another name.

With the GitHub CLI, steps 1 to 3 are:

```sh
gh secret set APK_PRIVATE_KEY -R kixorz/openwrt-feed < private-key.pem
gh secret set KEY_BUILD -R kixorz/openwrt-feed < usign.sec
gh api -X POST repos/kixorz/openwrt-feed/pages -f build_type=workflow
```

Keep `private-key.pem` and `usign.sec` in a password manager and out of git (`*.pem` is ignored, do not add `usign.sec`). If one is lost, every router of that release line needs the new public key.

## Workflow

- Pull requests build all architectures of both release lines and publish nothing.
- Pushes to `main` and manual runs also publish. The whole site is rebuilt each time, so the feeds always match the Makefiles in the repository.
- The build matrix in the workflow selects the SDK per release line and architecture. The site directory is the major release (`25.12`, `24.10`), the layout is `<release>/<arch>/omnia/`.
- The 25.12 feed is `packages.adb` (apk, signed with `APK_PRIVATE_KEY`). The 24.10 feed is `Packages`, `Packages.gz`, `Packages.sig` and the `.ipk` files (signed with the usign key `KEY_BUILD`).
- Before publishing, `scripts/verify-ipk-feed.sh` installs the assembled 24.10 feed in an official `openwrt/rootfs` container (key, `opkg update`, `opkg install`, files and modes) and checks that opkg rejects a missing key and a tampered `Packages`. A failure stops the deployment.
- Architectures build independently (`fail-fast: false`). One that fails is left out of the feed and the others are still published.

Run the check locally on an assembled site directory, with docker (other architectures than the host's need qemu binfmt):

```sh
scripts/verify-ipk-feed.sh site x86_64 24.10.8
```

`scripts/make-fake-ipk-feed.sh <dir> [arch] [release]` writes a small fake signed feed with throwaway keys into `<dir>` to try the script without a build.

## Notes

- `hostlog` stores its database in `/var/hostlog/logs.db` by default. `/var` is RAM on OpenWrt, so logs are lost on reboot and use memory. Point `db_path` at a USB drive for persistent logs, avoid internal flash because of wear.
- `hostlog` is enabled with `uci set hostlog.config.enabled=1; uci commit hostlog; /etc/init.d/hostlog restart`.
- The Go version of OpenWrt 25.12 builds both packages. 24.10 ships Go 1.23. `hostrecord` pins its AWS SDK dependencies to versions that build with Go 1.23, which is why `hostrecord` is only available for 24.10 from version 1.0.1 or later. Version 1.0.0 needs Go 1.24.

## License

MIT, see [LICENSE.md](LICENSE.md).
