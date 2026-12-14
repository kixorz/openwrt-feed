# openwrt-feed

An OpenWrt package feed for [hostlog](https://github.com/kixorz/hostlog) and [hostrecord](https://github.com/kixorz/hostrecord). GitHub Actions builds the packages with the official OpenWrt SDK and publishes a signed apk feed on GitHub Pages.

| Package | Section | Description |
|---------|---------|-------------|
| `hostlog` | utils | Syslog server with a web UI, visibility scoring and MCP |
| `hostrecord` | net | Keeps an AWS Route 53 record in sync with an interface address |

This feed replaces the `hostlog-openwrt` fork of `openwrt/packages`, which is deprecated.

## Install on a router

Needs OpenWrt 25.12 or newer (apk). Replace `<arch>` with your device's package architecture, shown by `apk --print-arch` (for example `aarch64_cortex-a53`, `arm_cortex-a9_vfpv3-d16` for a Turris Omnia, `mipsel_24kc`, `x86_64`).

```sh
wget -O /etc/apk/keys/omnia.pem https://kixorz.github.io/openwrt-feed/omnia.pem
echo "https://kixorz.github.io/openwrt-feed/25.12/<arch>/omnia/packages.adb" \
  >> /etc/apk/repositories.d/customfeeds.list
apk update
apk add hostrecord        # or hostlog
```

Configuration is in `/etc/config/hostrecord` and `/etc/config/hostlog`, see the READMEs of the two projects. Both services are disabled or unconfigured until you set them up.

Architectures that are not in the list below are not built. Add one to the matrix in `.github/workflows/build.yml`.

| Architecture | Typical devices |
|--------------|-----------------|
| `x86_64` | PCs, VMs |
| `aarch64_cortex-a53` | Turris MOX, many arm64 routers |
| `arm_cortex-a9_vfpv3-d16` | Turris Omnia |
| `arm_cortex-a7_neon-vfpv4` | many armv7 routers |
| `mipsel_24kc`, `mips_24kc` | many older routers |

## Layout

```
net/hostrecord/    Makefile, files/hostrecord.{config,init}
utils/hostlog/     Makefile, files/hostlog.{config,init}
bump.sh            point a package at a released version
.github/workflows/build.yml
```

Each Makefile downloads the tagged source tarball of the project (`codeload.github.com/kixorz/<project>/tar.gz/v<version>`), checks its sha256 (`PKG_HASH`) and builds it with the OpenWrt Go toolchain.

## Releasing a new version

1. Tag the project, for example `git tag v1.0.4 && git push --tags` in `hostlog`.
2. In this repository run `./bump.sh hostlog 1.0.4`. It downloads the tarball, and rewrites `PKG_VERSION`, `PKG_RELEASE` and `PKG_HASH`.
3. Commit and push to `main`: `git commit -am "hostlog 1.0.4" && git push`. The push builds and publishes the feed. To republish without a change, run `gh workflow run build.yml`.

If only the packaging changes (init script, config), raise `PKG_RELEASE` by one instead of the version.

## One-time setup

1. **Signing key.** Generate a key pair and keep the private key secret:
   ```sh
   openssl ecparam -name prime256v1 -genkey -noout -out private-key.pem
   ```
   Add the contents of `private-key.pem` as the repository secret `APK_PRIVATE_KEY`. The workflow derives the public key from it and publishes it as `omnia.pem`. Without the secret the feed is unsigned.
2. **GitHub Pages.** In Settings, Pages, set the source to "GitHub Actions".
3. Create the repository as `kixorz/openwrt-feed`, or change the URLs in this README and in the Makefiles' `URL` if you use another name.

With the GitHub CLI, steps 1 and 2 are:

```sh
gh secret set APK_PRIVATE_KEY -R kixorz/openwrt-feed < private-key.pem
gh api -X POST repos/kixorz/openwrt-feed/pages -f build_type=workflow
```

Keep `private-key.pem` in a password manager and out of git (`*.pem` is ignored). If it is lost, every router needs the new public key.

## Workflow

- Pull requests build all architectures and publish nothing.
- Pushes to `main` and manual runs also publish. The whole site is rebuilt each time, so the feed always matches the Makefiles in the repository.
- `OPENWRT_RELEASE` in the workflow selects the SDK. The site directory is its major release (`25.12`).
- Architectures build independently (`fail-fast: false`). One that fails is left out of the feed and the others are still published.

## Notes

- `hostlog` stores its database in `/var/hostlog/logs.db` by default. `/var` is RAM on OpenWrt, so logs are lost on reboot and use memory. Point `db_path` at a USB drive for persistent logs, avoid internal flash because of wear.
- `hostlog` is enabled with `uci set hostlog.config.enabled=1; uci commit hostlog; /etc/init.d/hostlog restart`.
- The Go version of OpenWrt 25.12 builds both packages. 24.10 ships Go 1.23, which is too old for `hostrecord` (needs Go 1.24).

## License

MIT, see [LICENSE.md](LICENSE.md).
