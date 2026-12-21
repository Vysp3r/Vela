# Architecture

`shell.qml` is the composition root. It instantiates the theme, preferences, shared state, system services, IPC handlers, launcher, notification surface, reload notice, and volume OSD. Dependencies are passed to the launcher explicitly.

| Path | Responsibility |
| --- | --- |
| `Theme.qml`, `SharedPalette.qml` | Semantic UI tokens and shared palette |
| `State.qml` | Launcher visibility and active detail page |
| `launcher/` | Launcher window, app tiles, search, detail pages, controls |
| `backend/` | Standalone Rust process, Cargo.lock, protocol and subsystem tests |
| `services/` | Native service adapters, preferences, Rust backend adapter and retained action workers |
| `notifications/` | Notification ownership, rendering, reload feedback |
| `osd/` | Transient feedback, workspace previews and wallpaper surfaces |
| `icons/` | Bundled symbolic assets and light variants |
| `systemd/` | Graphical-session user unit |
| `scripts/`, root `*.sh` | Bash entry points for checkout tools |
| `tools/` | Separate Rust crate for checkout installation, package assembly and validation |
| `integrations/` | Hyprland examples and optional login/lock templates |
| `tests/` | Isolated Quickshell harnesses, Lua tests and static compatibility data |

Keep related behavior in existing modules instead of growing the composition root. Historical shell implementations are retained in Git rather than shipped as fallback files. Resolve project assets relative to the shell, never to a developer's absolute home path.

## Service implementation language

Prefer Rust from the outset for new runtime services and system integrations, especially
persistent observers, background workers, multimedia, and performance-sensitive work.
Avoid introducing a Python runtime helper as a temporary implementation with an expected
Rust rewrite later. Extend the existing `backend/` modules and versioned protocol when
their lifetime fits; use a separate Rust service only when independent ownership or
lifetime requires it.

Keep UI in QML and prefer existing native reactive Quickshell APIs for functionality
they already provide. QML service adapters should expose backend state and actions to
the UI without duplicating system observation or adding shell polling.

Vela uses Rust for checkout installation, package assembly and test fixtures.
The development tools have their own locked crate and are excluded from runtime packages.
Preserve established safety and recovery behavior when migrating a service.

## Service ownership

Network and VPN share `NetworkEvents.qml`, which consumes the persistent Rust NetworkManager
cache through `Backend.qml`. That singleton also serves audio helpers, display
events, optional comfort modules and notification replacement IDs. It owns one supervised process; modules reconnect
independently. See [backend modules and protocol](backend.md). Display rollback and temporary
pairing keep their separate lifetimes.

`NightLightService` owns scheduling/backend lifetime, `BrightnessService` serializes
hardware operations, and `IntegrationService` merges bounded diagnostics. Notification
visibility/expiry remain in NotificationStore and PrivacyPolicy; tray ordering stays
in TrayService/Preferences. At the 256-ID limit, tray moves discard inactive IDs
before visible ones. `WindowService` supplies monitor-local workspace ordering,
activation and preview geometry to `WorkspaceOsd`. `WorkspaceFeedback` owns its transient
visibility. The switcher reads monitor, workspace and preview snapshots through the
reconnecting Rust backend. Activation uses the native Hyprland request API. Native
models provide initial state and a fallback while the backend subscription is unavailable.
Workspace order follows numbered IDs, then named workspaces alphabetically, with no
drag reordering. Legacy saved orders are ignored and retained in the private
preference payload when other settings are saved. This keeps the switcher and
Super+wheel navigation aligned with the compositor's workspace ordering without
rewriting IDs or animation settings. A single geometry refresh timer in
`WindowService` runs at 200 ms only while one or more
workspace popups are visible, since compositor events omit resize/reflow geometry.
The popups share a backend read subscription across refreshes. Hiding the last
popup stops the timer and releases the shared subscription.

`SetupService.qml` bridges the optional setup window and the Rust setup transaction engine.
The shell starts its Rust executables through `.local/bin` relative to its configuration root.
The main backend initializes the preference store and migrates legacy preferences.
See [setup ownership](setup.md) and [package paths](packaging.md).

Launcher services and IPC outlive the launcher's visual tree. `LauncherWindow.qml`
loads its content on demand and unloads it after five seconds closed, unless an editor
requires temporary retention. Settings categories save explicit session-only draft
values through `launcher/UiState.js` before unloading. They restore into fresh controls;
focus history uses object names rather than retaining controls. See
[Settings lifecycle](ui.md#keyboard-scrolling-and-lifecycle) and
[memory checks](performance.md).


The optional `animation` backend subscription observes logind lock/active state only
while an animated wallpaper is enabled. `WallpaperActivity` combines that state with
the native Hyprland monitor/window cache; it owns no private settings or polling loop.

## Desktop ownership

`integrations/hyprland/desktop.lua` owns shared compositor behavior and exports a small
configuration API. The stable desktop entry loads it before private overrides. Keep
hardware identities and deliberate deviations in XDG configuration; app-specific
compatibility and reusable hardware code can be shared. Do not duplicate the full
implementation privately. See [desktop migration](desktop-migration.md).
The bounded XWayland DPI command extends the existing Rust executable; compositor
Lua owns event timing, so no additional persistent observer is needed.

The launch-origin fallback is part of that existing native compositor adapter. It
reads at most 64 KiB of the opening PID's procfs environment synchronously and retains
only the workspace marker. This small Lua exception avoids a new observer/process
and handles placement when a window opens. Moving
this lookup to an asynchronous worker would introduce races with native placement and
manual moves. No environment contents are logged or persisted.

The launcher task catalogue and Settings registry own navigation metadata and IPC page
resolution. Compatibility names and numeric section IDs normalize at the navigation
boundary; search and presentation use current labels. `Backend.qml`
retains allowlisted handshake build metadata and bounded service-health diagnostics for About. Diagnostic copying
uses the native Quickshell clipboard API and does not acquire a new backend subscription.

Settings navigation uses one ordered list of peer destinations in
`SettingsDestinations.js`, shared by search, the sidebar and page loaders. Sidebar
selection replaces the current page without building a history trail. Search and
contextual links retain a Back snapshot containing their query, scroll and focus;
narrow layouts return to the same section in the list. Draft retention stays in
`UiState.js` and is independent of navigation. Shortcuts uses `KeyboardHelpPage.qml`,
and About retains backend diagnostics.

Screen Lock is implemented by `ScreenLockPage.qml`. The top-center workspace
switcher remains independent of Settings.

Hiding the last workspace preview or losing the display snapshot also cancels
the scoped geometry read. A delayed reply cannot update a reopened popup.
The last successful inventory and its revision stay together for quick
reopening. Subsequent changed inventories destroy removed window objects.
