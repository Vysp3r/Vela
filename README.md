<p align="center">
  <img src="launcher/vela-logo.svg" alt="" width="80" height="80">
</p>

<h1 align="center">Vela</h1>

<p align="center">
  A minimal, keyboard-first desktop shell for Hyprland.<br>
  Built with Quickshell and Rust.
</p>

<p align="center">
  <a href="https://github.com/Vysp3r/Vela/wiki/Installation">Installation</a> ·
  <a href="https://github.com/Vysp3r/Vela/wiki/Home">User guide</a> ·
  <a href="docs/README.md">Developer docs</a> ·
  <a href="CONTRIBUTING.md">Contributing</a> ·
  <a href="LICENSE.md">GPL-3.0-or-later</a>
</p>

Vela keeps your desktop clear and your controls within reach. Press
<kbd>Super</kbd> + <kbd>Space</kbd> (the default shortcut) to open the launcher.
Type to find an app or setting, check what’s playing, or open a tray menu.

<table>
  <tr>
    <th colspan="2">Launcher</th>
  </tr>
  <tr>
    <td colspan="2"><img src="assets/screenshots/launcher-overview.webp" alt="Vela launcher with pinned apps, tray icons, and active Ethernet and Bluetooth" width="100%"></td>
  </tr>
  <tr>
    <th width="50%">App search</th>
    <th width="50%">Settings</th>
  </tr>
  <tr>
    <td width="50%"><img src="assets/screenshots/launcher.webp" alt="Search results for terminal with Kitty selected" width="100%"></td>
    <td width="50%"><img src="assets/screenshots/settings.webp" alt="Vela Settings with Network selected under Connectivity, sample Wi-Fi networks, and Ethernet connected" width="100%"></td>
  </tr>
</table>

## Design philosophy

- **Keep the desktop clear.** Vela has no permanent bar or dock. The launcher
  and workspace previews appear on demand.
- **Put the keyboard first.** Search, move between results, and open a setting
  without reaching for the mouse.
- **Stay consistent.** Shared controls, spacing, and restrained motion take
  inspiration from the GNOME Human Interface Guidelines and libadwaita.
- **Respect your setup.** Review changes before applying them. Setup keeps
  backups so you can restore your configuration files.

## Features

- **Launcher** — Pin and reorder favorite apps, search for settings and actions,
  and access tray menus.
- **Desktop** — Switch workspaces with window previews, manage notifications,
  and control playback with media keys. Capture a region, window, display, or
  the full desktop.
- **Email** — Optional IMAP unread counts, notifications and quick actions in the launcher.
  Included in `vela-desktop` through `vela-email-notifier` and disabled by default.
- **Settings** — Manage sound, networking, Bluetooth, and displays. Customize
  themes, fonts, and per-display wallpapers.
- **Integration** — Set up Hyprland shortcuts and startup at login. Optional
  packages add an SDDM theme, lock screen styling, and idle settings.

## License

[GPL-3.0-or-later](LICENSE.md). See the [asset attribution](icons/ATTRIBUTION.md)
and [third-party dependency inventory](backend/DEPENDENCIES.md).
