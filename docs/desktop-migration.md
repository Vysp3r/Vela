# Shared desktop defaults and private migration

Vela now has two layers. `integrations/desktop/` owns the generic Hyprland layout,
window appearance and shortcuts, UWSM environment, idle policy, portal selection,
SDDM configuration, QML theme and Vela login-session entry. Lock-screen visuals
use `integrations/shared-theme/templates/`; the SDDM theme
uses the same OLED palette and Adwaita Sans. Package dependencies include SDDM,
GNOME Keyring and Adwaita fonts. Cage is a test dependency. No username,
monitor connector, personal favorite or GPU-specific policy is a shared default.
Narrow application compatibility fixes can be shared; broad application policies remain private. The shell starts with no pinned personal applications.

Setup's **Desktop defaults** step installs the shared Hyprland configuration on a
fresh machine. This configuration enables automatic direct scanout for applications
with game content type (`render.direct_scanout = 2`). VRR, refresh rate and color
depth remain independently configured. Private overrides can disable it. Existing
preserved Hyprland configurations must update their own render setting; Vela does
not enforce it at runtime. In a live session, use
`hyprctl eval 'hl.config({ render = { direct_scanout = 0 } })'` for a temporary test.
Validate launcher, notification and fullscreen transitions on the actual driver;
setting direct scanout to `0` is a private workaround for affected systems.

Shared defaults also enable `misc.mouse_move_enables_dpms` and
`misc.key_press_enables_dpms`, allowing the compositor to wake blanked displays
directly on input alongside Hypridle's resume command. These options do not wake a
suspended computer or guarantee recovery from a monitor/driver link failure.
Physical idle/wake validation remains needed.

The private layer contains actual preferences and deviations from those defaults.
The defaults installer preserves existing configurations. An explicit migration should
extract their private values and deviations instead of keeping a complete private implementation. They are **not** copied into the distributable source.
For a fresh desktop, `~/.config/vela/overrides/hyprland.lua` and `shortcuts.lua` load
after the shared compositor settings. Confirmed display settings load last.
Preferences, display and wallpaper services keep their existing XDG ownership.
Toolkit settings remain private.

The shared UWSM environment defaults Qt Widgets to the GTK 3 platform theme
and Fusion style so applications can use the GTK palette selected by Vela.
If either `QT_QPA_PLATFORMTHEME` or `QT_STYLE_OVERRIDE` is already set, Vela
leaves both alone. Vela does not set `GTK_THEME`. Start a new login session
after updating the environment. Applications with their own palettes or
sandboxed runtimes may need separate configuration or a restart.

## Install the shared desktop

Install Vela and its dependencies first. The package installs a **Vela (Hyprland)**
UWSM session entry and the `vela-desktop` command. From a checkout use `./desktop.sh`
in place of `vela-desktop` in all examples. Checkout installs still need `./install.sh`
to build the backends and install the named Quickshell configuration.

```sh
vela-desktop defaults
vela-desktop defaults --apply TOKEN_FROM_PREVIEW
```

Preview prints paths and textual changes. Apply requires that exact plan digest;
changed destinations or changed defaults invalidate it. Existing unmanaged files
are preserved. Previously installed, unchanged shared files can be updated; edited
ones become overrides. A legacy `hyprland.conf` prevents creating a competing
`hyprland.lua`. Detected compositor startup commands prevent adding a second daemon
startup link. Review the preserved-path messages and resolve any competing startup
owner before login. Setup's **Desktop defaults** step offers the same missing user
configuration through the normal setup transaction; Login owns startup separately.

System configuration is a separate administrator operation:

```sh
sudo vela-desktop --home /home/YOUR_USER defaults --system
sudo vela-desktop --home /home/YOUR_USER defaults --system --apply TOKEN_FROM_PREVIEW
```

This writes only the reviewed SDDM theme/configuration and UWSM session entries.
Existing system files are preserved as overrides. It never switches display managers
or restarts services. Follow the separate [login migration](login.md) to preview,
check PAM, save rollback data and switch the next-boot owner. PAM/account
authentication and package-owned service units remain owned by their packages.

You can stage and inspect files without touching your desktop:

```sh
vela-desktop --home /tmp/vela-demo --system-root /tmp/vela-system defaults
vela-desktop --home /tmp/vela-demo --system-root /tmp/vela-system defaults --system
```

Applying user defaults/imports to a running session may trigger compositor or shell
automatic reload. Migrate from a text console before starting the destination desktop.
No Apply command starts a shell, locks, sleeps, switches displays, enables radios,
runs imported scripts, or installs software.

## Automatic checkpoints

```sh
vela-desktop enable-backups
vela-desktop status
```

This creates an immediate checkpoint and enables a separate `vela-backup.timer`
user timer. Every 60 seconds after the preceding run completes, it snapshots saved
source and private settings. It does not restart `vela.service`. The unit uses an
explicit Rust backend and captured XDG paths. No process or hardware polling is used.

Checkpoints are stored in `$XDG_STATE_HOME/vela/desktop-backups` (normally
`~/.local/state/vela/desktop-backups`). Content-addressed blobs deduplicate unchanged
files. Private settings and working source have separate manifests within each
checkpoint. Source selection uses Git's index in a checkout, the source manifest in a
release archive, or package ownership in an Arch installation. It captures the working
contents of those files, including uncommitted edits. Git metadata, build products,
local preferences and other untracked files are excluded from the default selection.
Snapshots are retained indefinitely; check disk space and copy exports to another
physical device. This is a saved-file checkpoint, not a capture of every edit or
unsaved editor buffer, and same-drive copies do not protect against drive loss.

`latest.json` records the last successful check and unresolved dependencies. A failed
scan leaves the preceding snapshot intact; inspect `systemctl --user status
vela-backup.service` and its journal if that timestamp stops advancing. Stop future
checkpoints with `systemctl --user disable --now vela-backup.timer`; saved snapshots
remain. After moving the checkout, review/update the backup unit's helper path.

## Export and move

```sh
vela-desktop export /media/backup/vela-private.zip
vela-desktop export /media/backup/vela-source.zip --source
```

Export refreshes the installed Arch/Flatpak application inventory and takes a fresh
checkpoint. Both ZIPs use mode 0600 and refuse to overwrite existing files. The private
ZIP can contain personal commands, environment values and paths. Use
`--source --include-source PATH` to add a specific checkout-relative file to the source
ZIP. Repeat the option for each file. Only regular files within the source root qualify.

Use `--revision HASH` with both exports to select the same saved checkpoint. Hashes
are the filenames under `snapshots/`. Repeat any `--include-source` paths to export
explicitly selected files saved in that revision. Older checkpoints lack a verified
source file list and require explicit file selection for source export. Their private
exports remain available. An installed package can export its installed payload. Use a
checkout or release source archive to export the full buildable source tree.

The private archive includes:

- Full Vela preferences, clocks, wallpaper and shortcut settings.
- Hyprland configuration and scripts, UWSM environment, portal choices and autostart.
- GTK/Qt/font configuration, appearance preferences, local fonts, themes and icons.
- Personal desktop entries, MIME defaults, referenced wallpaper images and custom icons.
- Referenced small helper scripts in `~/.local/bin` and relevant startup links.
- Greeter overrides, plus a software inventory for reinstalling applications.

Unchanged shared files are references to Vela defaults, not duplicate private copies.
Use the matching source export to reproduce the exact shared version; importing with
a newer Vela uses its newer defaults. Absolute home, XDG and checkout paths are remapped
in text and symlinks. Bundled images/icons are restored under the destination's
`$XDG_DATA_HOME/vela/assets` and their references are rewritten.

On the destination, install the matching Vela source/package and required software,
then preview and apply:

```sh
vela-desktop defaults
vela-desktop defaults --apply TOKEN_FROM_PREVIEW
vela-desktop restore /media/backup/vela-private.zip
vela-desktop restore /media/backup/vela-private.zip --apply TOKEN_FROM_PREVIEW
sudo vela-desktop --home /home/YOUR_USER restore /media/backup/vela-private.zip --system
sudo vela-desktop --home /home/YOUR_USER restore /media/backup/vela-private.zip --system --apply TOKEN_FROM_PREVIEW
vela-desktop enable-backups
```

Inspect `manifest.json` in the private archive for `software` and `warnings`.
Package installation is never automated from an imported archive. Network credentials,
SSH keys, browser/game data, application binaries/AppImages, arbitrary system policy,
GPU drivers and custom PAM configuration are not included. Install those separately.
Nested directory symlinks and missing assets are reported as unresolved. Executable
paths outside the selected desktop scope may need manual adjustment; path remapping
cannot translate monitor IDs, device names or application-specific command semantics.
Review imported hardware profiles before applying them on another machine.

## Recovery and validation

Apply verifies the complete file plan before writing. It refuses paths outside the
supported desktop scope, symlink parents, malformed archives, hash mismatches and stale
previews. It never extracts archive paths. Existing content is durably saved before
mutation; journal intent precedes each atomic replacement. A partial failure retains
a recovery directory. Existing extra files are never deleted by a restore.

```sh
vela-desktop recover /path/printed/by/apply
vela-desktop recover /path/printed/by/apply --apply
```

System recovery uses `sudo`, the same `--home`, and `--system`; its journals are in
`/var/lib/vela/desktop-backups`. Recovery refuses later edits and verifies saved hashes.
These are per-file transactions, not filesystem snapshots: avoid simultaneous external
writers while applying. Archives must come from a trusted source; desktop files and
configuration can run commands when the next desktop session starts.

Private ZIP export, reviewed restore, system greeter restoration and source export
use the CLI workflows above. Existing private archives and checkpoints remain preserved. Tests in
`scripts/vela-tools fixture core` uses disposable homes and system roots to cover defaults, migration,
assets, corruption, path boundaries, idempotence, stale plans, partial failure,
recovery and source checkpoint history. They do not establish real login,
authentication, lock-before-sleep, hardware behavior or cross-machine boot.

## Shared Hyprland implementation and an existing desktop

The installed `hypr/hyprland.lua` is a small loader: it loads
`quickshell/vela/integrations/hyprland/desktop.lua`, then
`vela/overrides/hyprland.lua`, `vela/overrides/shortcuts.lua`, and finally
`vela/display-settings.lua`. Fresh Setup/Desktop defaults use this same loader.
The UWSM defaults source the repository environment. Shared fixes therefore arrive
with source updates without re-copying a personal configuration.

Shared ownership includes token-preserving UWSM launch dispatch, native child-window
workspace tracking, floating placement and bounded offscreen recovery, native monitor-local workspace cycling, standard window,
media, volume and screenshot shortcuts, restrained appearance defaults, and narrow
Steam/portal/XWayland rules. It does not force every game fullscreen, float every
launcher, impose general application sizes, or suppress maximization globally.
Untitled floating XWayland windows that intersect their output keep their
requested position and workspace. Hyprland exposes Wine menus this way, including
both tray menus and menus attached to application controls. The placement hook
cannot distinguish every such popup from an untitled utility, so the same
exception applies to both. Fully offscreen windows still get position recovery
except for the existing Godot and Packet Tracer menu exemptions. Named Godot
dialogs retain ordinary floating placement.
Cisco Packet Tracer's named XWayland dialogs open floating, while the main
workspace follows Hyprland's usual layout. Untitled menus and floating popups
titled `Cisco Packet Tracer` keep their requested position and workspace so they
stay anchored to their controls.
Super+mouse move/resize is blocked on the workspace under the pointer while it
contains a fully fullscreen window. Exit fullscreen with Super+F before dragging;
this prevents Hyprland's drag action from implicitly leaving fullscreen. An open
special workspace is checked independently, and an already-started drag always
receives its release callback. Explicit keyboard workspace moves remain available.
The guard invokes native drag/resize dispatcher objects through `hl.dispatch` and
forwards their result; these objects are not callable Lua functions.
The static lock template and SDDM theme retain independent ownership.

`VELA_DESKTOP` exposes `bind`/`unbind` (replace shared bindings without double actions),
`apps`, `launch`, `numberedWorkspaces`, `displayLayout`, `workspaceGroups` and the opt-in
`xwaylandScaling()`. App strings are trusted private command configuration. The
shared Super+1–3 bindings select workspace positions on the focused monitor using
Hyprland's `m~` selector. They use the physical number row to avoid layout-dependent
digit symbols. Private overrides can replace or disable them with
`SUPER + code:10` through `SUPER + code:12`.

`workspaceGroups` keeps each configured set of slots available while its monitor
is connected. When a monitor disappears, Hyprland moves its windows to an
available output and lets its empty slots expire. Incoming occupied workspaces
can replace empty slots on the receiving monitor, down to that monitor's configured
workspace count. All occupied workspaces are kept, including above that count.
Reconnecting the monitor restores its configured slots and Hyprland's normal
workspace placement.

Private files contain connector identities, modes/positions/scales, color/HDR/VRR and
audio selections; workspace counts/names/order/assignments; preferred apps and custom
shortcuts/controller mappings; input preferences, chosen colors/animations, wallpaper,
favorites, idle timeouts, autostart entries and deliberate per-app exceptions. Existing
Vela preference/display/appearance stores are reused and are not rewritten by the split.
A private login display table is startup policy; the display editor retains
explicit Apply/Keep confirmation. No second settings database is introduced.

For an existing arbitrary Lua config, review its executable behavior before extracting
it. Stage the resulting files outside Git under `config/` and `data/`. An optional
`remove.json` lists obsolete desktop path keys such as `config/hypr/config/binds.lua`.
Never place personal staged files in the checkout. Validate with a disposable config
root whose `quickshell/vela` points to this source:

```sh
VELA_VERIFY_CONFIG=1 XDG_CONFIG_HOME=/path/to/stage/config \
  Hyprland --verify-config -c /path/to/stage/config/hypr/hyprland.lua
vela-desktop hyprland-migration /path/to/stage
vela-desktop hyprland-migration /path/to/stage --apply REVIEWED_TOKEN
```

The parser flag skips only scaling event registration: Hyprland 0.56.2's verifier
crashes in `CConfigManager::cleanTimers` when destroying registered timers without
an event-loop manager. Normal sessions must not set this flag. The Lua behavior
fixture separately checks runtime debounce registration.

The migration tool uses the existing desktop transaction/recovery engine. It checks
stage and destination hashes, installs new includes first, changes the entry point,
then removes obsolete includes. Before any mutation it backs up every replaced or
removed private file into the printed mode-0700 recovery directory outside Git.
Recovery restores obsolete includes before restoring the old entry point and removes
new private files. It refuses to overwrite later edits. Review staged files and avoid
concurrent configuration writers; this is a journaled per-file transaction, not an
atomic filesystem snapshot. Source integration hashes are included in the plan seal.

```sh
./desktop.sh recover /path/printed/by/migration
./desktop.sh recover /path/printed/by/migration --apply
```

Restore personal configuration **before** reverting shared-source commits. If a
backend binary was updated, retain and restore its private pre-migration backup as
well; replacing the executable does not restart an already running backend. Neither
migration nor recovery restarts the compositor or applications. Hyprland may reload
configuration automatically; compare read-only monitor/window snapshots afterward.
For later modifications, classify behavior versus selected values first and update
the shared implementation whenever the fix applies beyond the individual desktop.

## Optional packaged defaults

Packaged desktop defaults include only installed integration payloads. Core Vela
omits SDDM and lock/idle templates; install the matching `vela-sddm-config`,
`vela-hyprlock-config`, and `vela-hypridle-config` packages as needed. The idle
package requires the lock package. Full checkouts still contain every template.
Absent integrations add no default files or idle startup link, and do not delete
existing user configuration. If a private archive references a shared default
whose package is absent, restore stops with an explanatory error before applying;
install the relevant integration package and preview again.

At the next login through Vela’s shared UWSM environment, Vela refreshes existing
Hyprlock and Hypridle defaults that still match the copies recorded by setup or
`vela-desktop defaults`. Hypridle can then start with the updated stock config.
The refresh preserves edited, untracked, and deleted configs and leaves the idle
policy configured in Vela Settings intact. Run `vela-desktop refresh-locking-defaults`
as your desktop user to refresh those managed files on demand. A running Hypridle
keeps its current configuration until its next start.
If a refresh is interrupted, the next run checks which replacements took effect and
continues from the recorded file versions.
The SDDM package refreshes its managed theme at package upgrade time. See [theme
upgrades](login.md#theme-upgrades).
