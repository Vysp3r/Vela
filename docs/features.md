# Current feature scope

Vela is a minimal, keyboard-first desktop shell for Hyprland built with Quickshell
and a shared Rust backend. Current user workflows are documented in the
[Vela wiki](https://github.com/Vysp3r/Vela/wiki/Home).

- Application discovery, search and favorites.
- A passive local clock/date and a now-playing summary with MPRIS playback shortcuts.
- Launcher bell with grouped history, unseen dot, optional Email tab, Do Not Disturb and preview privacy.
- Live notification actions and hover-paused expiry.
- Native StatusNotifierItem tray support and a Rust Wine/XEmbed bridge.
- Region, display, visible-window and full-desktop PNG screenshots.
- Per-display static wallpapers, colors and optional animated particles.
- Monitor-local workspace previews and workspace cycling in compositor order.
- Settings categories for Connectivity, Sound, Displays, Power & Lock, Appearance,
  Notifications, Shortcuts and About, with direct search for subpages and controls.
- Guarded monitor arrangement/mode/color changes with independent timed rollback.
- Scheduled color mode and Night Light; laptop-backlight/DDC brightness controls.
- Explicit interface font, size and icon-theme defaults for Vela and applications.
- Battery/UPS state, supported power profiles/charge limits and confirmed session actions.
- Keyboard navigation, readability preferences and reduced motion.
- Arch split packages on GitHub Releases, optional login and locking templates,
  reviewed desktop setup, private checkpoints and recovery.

Keep implementation, validation and recovery guidance with the source. Maintain
current user guides in the wiki; update both when a change affects their contracts.
Delete obsolete documentation rather than maintaining an archive in either location.
Use Git history to retrieve earlier behavior, plans and validation records.

Personal preferences, hardware identities, selected policies, credentials, backups
and raw validation artifacts remain outside Git. Current coverage and outstanding
live checks belong in [acceptance](acceptance.md), not the feature list.
