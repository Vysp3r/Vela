# SDDM login and migration

The optional `vela-sddm-config` package provides a Qt 6 QML theme in
`integrations/desktop/sddm/vela`. It matches the shared Hyprlock template's OLED black
palette, Adwaita Sans typography, and centered clock, date and outlined password field.
SDDM places the editable username above the password in matching 324 × 58 logical-pixel
fields, with the session selector and login button below. The centered form scales to
fit small displays.
The greeter is independent of the user's Quickshell
process and settings. It uses Qt Quick Controls Basic, with no Plasma, shader,
image or virtual-keyboard dependencies. Passwords are cleared immediately after
submission and on failure; repeated submission is disabled while authenticating.
If the remembered session is no longer available, the selector defaults to the first
available session. The greeter requires a valid selection to submit a login.

The shared `10-vela.conf` uses SDDM's X11 greeter, avoiding an additional greeter
compositor. This does **not** make the desktop X11: its Wayland session directory
contains **Vela (Hyprland)**, whose command is
`uwsm start -e -D Hyprland hyprland.desktop`. The ordinary system session entries
are preserved. The dedicated directory avoids accidentally choosing unmanaged
Hyprland. Existing X11 sessions remain available if installed. Additional sessions,
autologin, monitor layouts, scaling and keyboard policies are private choices,
never inferred from the current machine. The helper refuses existing private SDDM
configuration so it can be reviewed before switching.

## Dependencies and preview

Install `vela-sddm-config` alongside the matching core package. It brings SDDM and
GNOME Keyring; Qt, fonts, UWSM and Hyprland come through core dependencies. A checkout
contains the template sources but still needs those tools installed separately.
Installing core Vela alone does not install or configure SDDM.
On Arch, SDDM brings Xorg and its authentication helper. Installation alone does
not enable SDDM. Keep greetd, ReGreet, Cage and their configurations installed until
the replacement has passed real login acceptance. Cage remains a Vela test dependency.

From a checkout, preview without authenticating or switching services:

```sh
sddm-greeter-qt6 --test-mode --theme "$PWD/integrations/desktop/sddm/vela"
```

This opens a test window on the current display. For isolated rendering use a
private Xvfb display with an explicitly unused high display number, for example
`:179`; never probe from `:0`. The theme is interpreted QML and needs no binary
build. Test-mode rendering with the installed SDDM Qt 6 executable is its runtime
load check. Do not enter real credentials in a preview.

## Next-boot switch

From an installed package, run the preview and apply commands below. In a built
checkout, replace `vela-desktop` with `./desktop.sh`.

```sh
vela-desktop sddm-migration
sudo vela-desktop sddm-migration --apply
```

Preview checks prerequisites, PAM hooks, existing configuration and the current
display-manager owner. Apply rechecks, saves a mode-0600 recovery record under
`/var/lib/vela/sddm-migration.json`, installs root-owned copies of the theme, session
and configuration, and atomically changes `display-manager.service` **last**.
Both supported units use only that alias for enablement; extra enablement links
are refused. No `start`, `stop`, `restart`, `isolate` or live desktop action runs.
A failed write restores the prior files. An interrupted operation retains recovery
data. Reapplying the same migration is idempotent.

The user defaults installer does not switch login managers. Its separate
`defaults --system` step can stage the same shared files while preserving existing
overrides. Do not mix defaults recovery and migration rollback without reviewing
which operation owns the files.

Check `readlink /etc/systemd/system/display-manager.service`,
`systemctl is-enabled sddm greetd`, and `systemctl get-default`. A console-only
installation needs `sudo systemctl set-default graphical.target` before its next
normal boot. Do not reboot until ready. greetd continues serving the current boot;
a logout before reboot may still show ReGreet.

## Theme upgrades

Installing or upgrading `vela-sddm-config` refreshes both files in the active migrated
theme when they still match Vela's migration record. An edit to either file preserves
the entire theme. The refresh updates the rollback record alongside the files and
keeps its pre-migration contents. An interrupted refresh can be retried or rolled back.
The updated theme loads when the greeter next opens.

For a development checkout or a manual retry, inspect and apply the theme-only refresh
with the same script. Its migration record requires administrator access.

```sh
sudo vela-desktop sddm-migration --refresh-theme
sudo vela-desktop sddm-migration --refresh-theme --apply
```

## GNOME Keyring

Inspect `/etc/pam.d/sddm`. Arch/CachyOS already supplies these optional hooks
(the leading `-` suppresses missing-module logging):

```pam
-auth       optional    pam_gnome_keyring.so
-session    optional    pam_gnome_keyring.so auto_start
```

The migration checks these hooks and the installed module; it never replaces PAM
or copies greetd's authentication stack. On a distribution without these hooks,
back up and review its SDDM PAM configuration before adding them after the existing
`auth` and `session` stacks. Preserve distribution authentication and password
change rules. The Login keyring password must match the account password.
Passwordless/fingerprint login cannot supply that password. Keyring secrets remain
private. See the [GNOME Keyring PAM manual](https://wiki.gnome.org/Projects/GnomeKeyring/Pam/Manual).

## Rollback from a TTY

Press Ctrl+Alt+F3 and log in locally if the new greeter fails. Use the same package or checkout that performed the migration:

```sh
sudo vela-desktop sddm-migration --rollback
sudo vela-desktop sddm-migration --rollback --apply
```

Rollback restores the saved next-boot owner and previous files without stopping
SDDM or the current desktop. It refuses to overwrite later edits. Reboot normally
when ready. If the helper is unavailable, with the retained greetd configuration
and packages verified, use `sudo systemctl disable sddm.service` followed by
`sudo systemctl enable greetd.service`, without `--now`, then reboot when ready.
Do not uninstall the fallback packages or delete the recovery record beforehand.

## Validation and remaining acceptance

```sh
scripts/vela-tools fixture package-lifecycle /path/to/all-five-split-archives-*.pkg.tar.zst
QT_QPA_PLATFORM=offscreen /usr/lib/qt6/bin/qmltestrunner -input tests/tst_sddm.qml
```

Disposable tests cover preview, apply, repeat apply, rollback, private-file/PAM
preservation, missing hooks, conflicting policy/enablement, later edits and injected
write failure. QML tests cover masked password entry, keyboard navigation,
submission arguments, busy state, password clearing, failure recovery and invalid
user/session prevention. Layout checks cover the shared positions, field dimensions
and control bounds at desktop and compact sizes. Visual comparison can use the actual
SDDM test greeter on Xvfb and Hyprlock on a separate nested compositor. Package, desktop-default and setup lifecycle tests remain
required. `qmllint` reports five expected context-property warnings for `sddm`,
`userModel` and `sessionModel`, injected by SDDM; actual greeter loading checks them.
See [SDDM's theme API](https://github.com/sddm/sddm/wiki/Theming).

At the next real boot verify physical displays, scaling, keyboard layout and focus,
successful and failed password authentication, session selection, Hyprland under
UWSM, Vela startup and GNOME Keyring unlock. Inspect `loginctl session-status`,
`systemctl --user status graphical-session.target vela.service`, and
`journalctl -b -u sddm`. Open an application using the Login keyring and confirm it
does not ask for a separate unlock. None of these live checks is established by
Xvfb, software rendering, mocked authentication or file inspection.
