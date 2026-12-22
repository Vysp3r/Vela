# Arch packaging

The local recipe is `packaging/PKGBUILD`, with generated `packaging/.SRCINFO`. It builds the
locked Rust backends once and produces six split packages from one source archive.
Each runtime file has exactly one package owner. Package staging disables
`ShellRoot.settings.watchFiles` in the installed entry point; development source
keeps it enabled. This works through the user config symlink as well as the system
config directory and avoids partial reloads during package transactions. No install/remove hooks
write to a home directory, enable a service, start an application or configure hardware.

```sh
scripts/vela-tools package-source /tmp/vela-package
cd /tmp/vela-package
makepkg --syncdeps
```

Review the package-manager transaction before installing dependencies. `scripts/vela-tools package-source`
creates a deterministic local source tarball, fills its SHA-256 checksum and generates
matching metadata in the output directory. The recipe `pkgver` is the authoritative
version; generation checks the archive name and exact split-package dependencies against
the generated metadata. No Git repository is required. It excludes
preferences, `.local`, Cargo targets, setup state and Git metadata. Recreate
the archive and metadata after any source change. The generated recipe and metadata
contain the archive checksum. Their copies inside the archive use a fixed placeholder
so recording the actual checksum in Git does not change the archive it describes.

`prepare()` fetches locked Rust dependencies; `build()` and Rust checks use `--frozen`.
Source-archive determinism does not establish binary or full-package reproducibility.
The core recipe lists PulseAudio, GLib/GIO and libgcc shared objects alongside their
provider packages. Makepkg records SONAME versions and ELF class in the binary package.
Arch supplies libc, libm and the ELF loader through glibc without individual SONAME
provides. CI compares each executable's direct `readelf -Wd` requirements with the
owning package’s metadata after disposable installation. Use a matching `.so`
dependency for new native libraries. Review any provider without SONAME metadata
explicitly. The lifecycle fixture also runs `ldd -r` with loader overrides removed
to catch unresolved dependencies, missing symbols and a return of libdisplay-info.

## GitHub release downloads

Successful main-branch, version-tag and manually triggered GitHub validation runs retain a
`native-packages` artifact with the six split packages, SHA-256 checksums, recipe,
and corresponding source archive. Only builds that pass the disposable pacman
lifecycle checks produce this artifact. Push a `v<version>` tag matching `pkgver`
to GitHub to create a release draft. The workflow adds the validated assets and
generated release notes. A rerun fills missing uploads and checks existing assets
against the build. Review the draft and publish it on GitHub to lock the tag and
assets under release immutability.

For each release, bump `pkgver`, preserve exact split-package dependencies,
regenerate `.SRCINFO`, and update the reviewed source manifest when files change.
See [Testing](testing.md#mandatory-validation-entry-point) for the release checks.

## Core and optional integration packages

| Package | Payload and dependencies |
| --- | --- |
| `vela` | Shell, Rust backends, setup/recovery tools, general appearance and Hyprland integration. Does not require SDDM, Hyprlock, Hypridle, Hyprsunset or GNOME Keyring. |
| `vela-sddm-config` | `integrations/desktop/sddm/`: theme, config template and reviewed migration helper. Requires the matching Vela version, SDDM and GNOME Keyring for its supported login workflow. |
| `vela-hyprlock-config` | `integrations/shared-theme/templates/hyprlock.conf`. Requires matching Vela and Hyprlock. |
| `vela-hypridle-config` | `integrations/desktop/hypridle.conf`. Requires matching Vela, Hypridle and `vela-hyprlock-config` for its supported lock-before-sleep defaults. |
| `vela-email-notifier` | IMAP worker and capability marker. Requires matching Vela, OpenSSL, system CA certificates and an org.freedesktop.secrets provider. |
| `vela-desktop` | Metapackage for matching core and all four optional packages, plus Hyprsunset. No duplicate configuration payload; desktop applications remain optional. |

For a local source build or downloaded release archives, install only the generated
core `vela-<version>-<release>-x86_64.pkg.tar.zst`
for an existing desktop. Install the integration archives you want in the same
`pacman -U` transaction; the idle package also needs the lock package. For the
complete recommended desktop, install all six generated archives together.
When published through a local repository, selecting `vela-desktop` resolves the
matching integration packages automatically. The `vela-desktop` command itself
continues to belong to the core package; it is not supplied by the metapackage.

Templates retain their paths beneath `/usr/share/quickshell/vela`; package
installation does not copy them to home directories or `/etc`, enable units, or
switch display managers. Use setup or the reviewed SDDM migration separately.
Core-only setup skips absent templates. The locking step names the missing
integration package when a needed configuration cannot be created. Existing
custom lock/idle files can be used with their required tools without the template
packages. Explicit suspend/hibernate still refuse to sleep without confirmed locking.

Upgrade the old monolithic core and selected integrations in one transaction to
transfer template ownership. Applied user files and SDDM migration copies remain
outside package ownership. The `vela-sddm-config` post-transaction hook refreshes
the unmodified theme files recorded by an active SDDM migration. See [theme
upgrades](login.md#theme-upgrades) for its preservation and rollback contract.
The Vela UWSM environment refreshes [managed Hyprlock and Hypridle
defaults](desktop-migration.md#optional-packaged-defaults) at the next login.
Removing an integration package does not remove those
copies, disable an already-enabled service, or reverse a login migration. Use
reviewed recovery before removing software needed by an active locking/login setup.
The split does not uninstall existing SDDM, Hyprlock or Hypridle installations.

Development checkouts contain all templates, so existing checkout workflows remain
available. The wizard omits lock/idle defaults when their tools are unavailable;
no packages are installed automatically. Hyprsunset is an optional core dependency
and Night Light reports its absence.

## Payload and paths

| Path | Ownership |
| --- | --- |
| `/usr/share/quickshell/vela` | Read-only QML, integration helpers, assets and focused docs |
| `/usr/lib/vela/vela-email-notifier` | Optional shell-owned IMAP child, started only when needed |
| `/usr/lib/vela/vela-backend`, `vela-tray-bridge` | Compiled shared and XEmbed tray backends |
| `/usr/lib/systemd/user/vela.service` | Packaged graphical-session unit; not automatically enabled |
| `/usr/bin/vela` | Quickshell launcher; adds `/usr/share` to its child config search path |
| `/usr/share/applications/vela.desktop` | Explicit launch entry, not an autostart entry |

Run `vela` to open the shell. See [setup ownership](setup.md) for transaction components and
entry-point limits. With the named user config link installed, existing
`qs -c vela ipc call launcher toggle` commands work unchanged.
The launcher, media and notifications IPC targets are preserved. A development config link
retains precedence over packaged QML. Package updates/removal never remove user preferences,
setup backups or personal config. On removal, disable Vela startup explicitly when safe and
use setup recovery or the checkout uninstaller for the user-owned links; package removal
cannot safely stop a live shell that may contain legacy applications.

## Dependency audit

Core feature software is required; desktop applications and VPN plugins listed below
are optional. Hardware and enabled services are separate. Power-profile providers and ALSA routing are optional.
Hyprland 0.56.2 or newer is required for the shared Lua desktop configuration.

| Runtime area | Required packages |
| --- | --- |
| Desktop appearance | qt5-wayland (native Wayland support for Qt 5 applications), gtk3 (Qt GTK platform theme), fontconfig, glib2, gsettings-desktop-schemas (light/dark preference and GTK theme), adw-gtk-theme (GTK 3 light and dark variants) |
| QML / native APIs | quickshell >= 0.3.1, qt6-base, qt6-declarative (Quick Controls, Dialogs, Shapes, Models), qt6-svg, adwaita-icon-theme |
| Session / commands | hyprland, uwsm, systemd, util-linux (`setpriv --pdeathsig`), procps-ng (`pidof`), glib2, polkit, hyprpolkitagent (installed, not automatically started), bash, coreutils, xdg-terminal-exec, xdg-utils |
| Audio | pipewire, pipewire-pulse, wireplumber, libpulse |
| Network / VPN | networkmanager; VPN plugins are optional and must be installed separately for the chosen VPN type. WireGuard support is native to NetworkManager. Arbitrary third-party providers are compatibility-only and require their own plugin; Vela does not create provider-specific profiles. |
| Bluetooth | bluez, bluez-utils |
| Battery | upower |
| Terminal selection | xdg-terminal-exec; install a supported terminal separately |
| Portals | xdg-desktop-portal, xdg-desktop-portal-hyprland, xdg-desktop-portal-gtk |
| Screenshots / clipboard | grim, slurp, hyprpicker, wl-clipboard |
| Local clock display | System IANA timezone database (tzdata) |
| Display / comfort | brightnessctl, ddcutil, i2c-tools; lock/idle and Night Light are optional as listed above |

Screen recording is delegated to external applications such as OBS; Vela has no recorder dependency.

### Optional desktop applications

The optional `exo` package provides `exo-desktop-item-edit` for the launcher’s **Modify** action.

LibreWolf and Thunar are optional dependencies, not installed automatically with
Vela. For Thunar, `gvfs` supports trash, removable storage and remote filesystems;
add `gvfs-mtp` for Android MTP file transfer and `gvfs-dnssd` for WebDAV and
network service discovery. These packages are optional too. Install the applications
and integrations you want to use. `tumbler` adds thumbnail previews;
`thunar-volman` manages removable devices, and `thunar-archive-plugin` with
`file-roller` adds archive actions to Thunar.
These applications are suggestions only; Vela has no shared browser, file-manager,
editor or calculator shortcuts. Terminal actions and Super+Return use `xdg-terminal-exec`; Kitty is not required.
Install a supported terminal and optionally select its desktop-entry ID in
`~/.config/xdg-terminals.list`. Desktop-specific lists take precedence. Vela does
not write this preference. See [upstream configuration](https://github.com/Vladimir-csp/xdg-terminal-exec#configuration).

This package change does not uninstall existing applications or change personal
shortcuts and MIME defaults.

### Optional VPN plugins

To enable plugin-based VPN support, install the NetworkManager plugin matching
your VPN before importing or activating its connection. Vela does not install
plugins automatically. WireGuard is built into NetworkManager and needs no plugin.

| VPN type | Arch/CachyOS package |
| --- | --- |
| OpenVPN | `networkmanager-vpn-plugin-openvpn` |
| OpenConnect | `networkmanager-vpn-plugin-openconnect` |
| L2TP | `networkmanager-vpn-plugin-l2tp` |
| PPTP | `networkmanager-vpn-plugin-pptp` |
| SSTP | `networkmanager-vpn-plugin-sstp` |
| VPNC | `networkmanager-vpn-plugin-vpnc` |
| IKEv2/IPsec (strongSwan) | `networkmanager-strongswan` |

These are optional package dependencies; removing their mandatory requirement
does not uninstall any plugins already installed on your system.

Build dependencies: Cargo/Rust, pkgconf and the ordinary
Arch `base-devel` toolchain. Native libraries used by the Rust backends are runtime
requirements too. Test-only dependencies include cage, qt6-tools,
xorg-server-xvfb and hyprsunset, in addition to runtime and build dependencies. Git is needed only for remote development-checkout updates;
it is not required to run the package. A Polkit agent must be running in the session for
selected privileged setup actions; installing Polkit alone does not provide one.

Optional packages: `power-profiles-daemon` (or a compatible provider such as
`tuned-ppd`) for advertised power profiles, and `pipewire-alsa` for ALSA application
routing. Preserve an existing power-management provider. See the
[No Desktop installation sequence](https://github.com/Vysp3r/Vela/wiki/Installation#cachyos-with-no-desktop) for
bootstrap tools, startup and the separate SDDM migration.

## Publication gates

Vela uses **GPL-3.0-or-later**. GitHub attests to the immutable release tag,
commit, and assets when the maintainer publishes the draft.

Bundled icon provenance and notices are recorded in [asset attribution](../icons/ATTRIBUTION.md).
Clean-environment binary reproducibility remains a separate acceptance gate.

References: [Arch package guidelines](https://wiki.archlinux.org/title/Arch_package_guidelines),
[AUR submission guidelines](https://wiki.archlinux.org/title/AUR_submission_guidelines),
[Quickshell package](https://archlinux.org/packages/extra/x86_64/quickshell/).

The desktop payload includes all root QML components (including `ParticleWallpaper.qml`),
`integrations/hyprland` with its shared Lua modules and executable helpers, core desktop templates, the `vela-desktop` CLI and a Vela UWSM login-session entry. SDDM/lock/idle templates belong to their optional packages. Adwaita fonts are a core dependency; Cage is a test dependency. Installing the package does not replace greeter configuration or switch the active display manager; use the reviewed [desktop defaults workflow](desktop-migration.md).

## Payload validation

```sh
scripts/vela-tools fixture package-payload
scripts/vela-tools fixture package-smoke
# Or validate the QML tree from an already staged/extracted package:
scripts/vela-tools fixture package-smoke /tmp/vela-package-root
```

The payload test stages real runtime sources and evaluates the packaged desktop loader
under a fake Hyprland API, using a private config link. It verifies shared helper executable
permissions and preserves private configuration through the disposable upgrade/removal test.
It checks disjoint ownership, metapackage dependencies, all sixteen optional-package
combinations (including incomplete manually staged ones), core-only setup, and
private-file preservation after removing optional package payloads.
Lua is required. The shell smoke requires Quickshell, Cage and `dbus-run-session`; missing
prerequisites fail rather than skip. It loads only staged QML/helpers under a private
headless compositor and bus, with default solid color, an image, and particles. Layer-shell
windows are adapted to floating windows because Cage does not implement that protocol.

Without a package root, the smoke stages the explicitly selected or resolved main backend;
the tray bridge is inert. This checks QML payload composition and action loading, but does
not establish that the selected backend was freshly built. Host services and hardware are
disconnected during this composition check. Validate real binary builds, package-manager lifecycle and a fresh
session separately. Neither command changes installed files or personal desktop policy.

To validate actual package transactions, pass all six built archives:

```sh
scripts/vela-tools fixture package-lifecycle /path/to/vela-0.1.0-2-x86_64.pkg.tar.zst \
  /path/to/vela-email-notifier-0.1.0-2-x86_64.pkg.tar.zst \
  /path/to/vela-{sddm-config,hyprlock-config,hypridle-config,desktop}-0.1.0-2-any.pkg.tar.zst
```

Substitute the built version and release in these paths; omit any debug archive.
Pacman operates on a temporary root and database, with external dependencies represented
by `--assume-installed`. It checks split dependency failures, upgrades both a synthetic
older monolithic payload and a complete split installation, verifies template ownership, and exercises
the user-side login refresh before removing the packages. The fixture preserves private
configuration throughout. Repository resolution and the real desktop session need
separate validation. The fixture runs the SDDM refresh command against its temporary root.

## Reviewed file manifest

`packaging/manifest.json` lists every source-archive and runtime file. Both packagers read
this manifest without Git, reject missing files and symlinked paths, and exclude everything
not listed, including scratch/backup files inside runtime directories. Maintainers add and
review files in Git, then run `scripts/vela-tools package-manifest --update` and review the
manifest diff. `scripts/vela-tools package-manifest` verifies both lists and, in the checkout, rejects
tracked files omitted from the source or applicable runtime list. Source archives operate
from the manifest alone without Git. Do not regenerate
from an unreviewed index: tracked private data would still be a mistake.

The locked Rust/native compatibility review is in
[dependency review](dependency-review.md).

Rust capture workers use `gio` bindings and link the existing GLib/Gio runtime libraries.
Their locked crate versions require Rust 1.92 or newer. Guided setup, desktop migration,
checkpointing, and login or display recovery ship as Rust commands. Vela declares no
direct Python dependency. UWSM retains its distribution dependencies for managed login
and app launching.

## Container builds and explicit host activation

Keep the project bind mount at `/workspace` and all build output, caches and test
state in the container's private home. No host config, credentials, session bus or
additional host directories are needed for package checks. In the container:

```sh
/workspace/scripts/vela-tools package-source ~/build/vela-package
cd ~/build/vela-package
makepkg --syncdeps
```

The recipe sets a package-local `CARGO_TARGET_DIR` for build and checks and stages
all three binaries from that directory, regardless of the inherited environment.
Install all declared build/check dependencies in the container. Hyprsunset is a
check dependency because mandatory tests reject skipped optional-tool checks;
it remains optional on the host. The recipe exports the fresh backend identity for
all check commands, including the packaged QML smoke.

Export selected archives explicitly with `podman cp`; do not mount a host artifact
or home directory into the container. Inspect package metadata, dependencies and
binary linkage, run the disposable package lifecycle, and preview `pacman -U`
before installing on the host. A successful build does not activate anything.

For an existing checkout installation, inventory the shell link, user service and
its enabled link, checkpoint/update commands.
Retarget these to their matching `/usr` package paths only after reviewing the
transaction and preserving exact rollback records. Leave private preferences,
credentials, desktop overrides, applied lock/idle configuration and the login
manager intact. Core installation needs no optional integration packages.
Inspect the live service cgroup and activate after logout; verify the next session
uses `/usr/share/quickshell/vela` and `/usr/lib/vela` before retiring host tools.
Package fixtures do not establish real login, hardware or session acceptance.
