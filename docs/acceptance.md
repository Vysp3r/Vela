# Current acceptance

This matrix covers retained Vela behavior. Recorded fixture checks and live desktop
observations are separate: a fixture pass never establishes physical input, portal,
service or hardware acceptance. [Current feature scope](features.md) defines
the supported behavior.

## Vela 0.1.19 baseline

The [GitHub Actions build](https://github.com/Vysp3r/Vela/actions/runs/49142538900)
at `1572e32` passed all 57 validation suites with a fresh backend, Quickshell 0.3.2
and Qt 6.12.1. It built all five Arch packages, ran staged package checks, and
passed disposable pacman installation, monolithic-to-split migration, upgrade
and removal while preserving private files. The lifecycle check also passed
against the same archives after the GitHub-only release workflow changes.
See [Testing](testing.md) for current commands and the evidence format.

All five archive checksums matched. The optional packages contained their expected
SDDM, Hyprlock, and Hypridle files, and the desktop metapackage required matching
versions. The packaged SDDM theme passed the Qt Quick tests and rendered in the
actual test greeter on a private Xvfb display. Hypridle parsed the packaged config
and registered both expected timers in an isolated run. Hyprlock rendering,
authentication and live login remain separate checks.

## Settings release preview — 2026-12-13

An isolated Vela 0.1.19 preview on a CachyOS Hyprland VM received QEMU keyboard
input and reported focus and route changes through the Settings sidebar. Power &
Lock displayed the guest's Balanced profile. The custom Hypridle startup produced
a manual-review message with no Retry button. The VM had no system battery, and
the host exposed peripheral batteries only. Physical system-battery readings,
charge limits and live lock or sleep actions remain unverified.

## Tray menus on CachyOS — 2026-12-20

On a disposable Hyprland 0.57.2 VM with Quickshell 0.3.2, QEMU input confirmed
that the Qt DBusMenu fixture stayed in the launcher, received its nested action
and dismissed on outside click. Two matching Wine icons opened distinct menus
and received their own commands. With GE-Proton 11-19, Everything 1.4.1.1032
requested both a File menu and a tray menu at specific X11 positions. The
updated placement hook preserved those positions. With the search window
hidden, Escape dismissed fresh menus opened under the pointer through both
XEmbed and Wine's native SNI.

### Redocking

Before the fix, reparenting a mapped icon to root exposed it to the window
manager. Wine traced a top-level map followed by unexpected WM_STATE withdrawal
on redock. It received the correct ConfigureNotify and button pair but kept
an old Windows rectangle. A request for (433, 511) opened at (640, 400).
The previously observed (10, 10) is also consistent with a 20 px icon whose
cached origin is (0, 0). The X tree alone cannot verify placement.

A second race occurred when Wine docked before setting XEMBED_MAPPED.
The bridge published Active, Passive and Active during initial registration.
Quickshell sometimes retained Passive after the final signal. The bridge
now publishes on the first map and retains the item through later hides.

After unmapping before handoff, three successive shell generations in the VM
placed all nine direct SNI requests at their requested pixels. Everything
and both fixture icons stayed running across restarts in separate prefixes.
QEMU clicks selected both distinct commands each time, including when item
order changed. A bottom-right request at (1275, 794) fit the 164 × 152 menu
at (1116, 648). Reused container IDs worked. The isolated X11 test also
checks XEmbed notification, visibility and absence of root remapping.

The packaged binaries also passed the nine requests. On a second virtual
output at 2× beside a 1× output, the launcher opened a fixture menu at the
click (1577, 480) and QEMU input selected the correct command. Removing the
output caused Wine to clear XEMBED_MAPPED for the icon left there. Moving
the container after withdrawal did not restore Wine's cached rectangle.
Reconnecting the output restored the icon. Using it on the remaining output
before disconnecting kept it visible. Respect the client's visibility flag
and report offscreen tray withdrawal to Wine. Physical hotplug remains untested.

Proton Experimental 11.0 (20261209) on Xvfb lost activation after the first
restart on both the original and updated bridges. Wine mapped both buttons
correctly, then dropped WM_LBUTTONDOWN and WM_LBUTTONUP. The redocked window
retained WS_CHILD. Report this with the [Wine fixture](testing.md) to Proton.
Check how [Explorer](https://github.com/ValveSoftware/wine/blob/experimental_11.0/programs/explorer/systray.c)
leaves the fallback tray when the [X11 driver](https://github.com/ValveSoftware/wine/blob/experimental_11.0/dlls/winex11.drv/window.c)
still reports the icon as embedded. Resending clicks risks duplicate actions.

### Application-owned menu dismissal

With both Everything windows hidden, XEmbed and native SNI menus could stay
open simultaneously. The override-redirect popups declined keyboard focus.
Clicking a Wayland terminal moved compositor focus there while X input focus
remained on root. Escape reached the terminal. Re-entering the popup did not
always restore keyboard dismissal. Clicking another X11 window with a visible
owner dismissed the menu. A Wayland click could still fail with a visible owner.

Nested Cage with a private XWayland instance reproduced the outside-click
failure without Quickshell. Wine traced no outside ButtonPress. On plain
Xvfb the same hidden app received an outside ButtonPress on its popup and
closed it. Escape away from the popup still failed there. This implicates
cross-client input delivery and Wine's menu focus assumptions. These checks
do not isolate a specific compositor defect or establish grab ownership.
Report pointer delivery to Wine and XWayland, and hidden-owner keyboard
handling to Wine with a TrackPopupMenu reproducer.

Source review of [Plasma](https://github.com/KDE/plasma-workspace/blob/master/xembed-sni-proxy/sniproxy.cpp)
found pointer warping on Wayland. [GNOME AppIndicator](https://github.com/ubuntu/gnome-shell-extension-appindicator/blob/master/indicatorStatusIcon.js)
toggles a shell menu on secondary click. Neither establishes reliable dismissal
of application-owned Wine menus. Physical mixed-scale outputs and live
Plasma/GNOME sessions remain unverified.

## Retained features

| Area | Recorded fixture coverage | Live acceptance still required |
| --- | --- | --- |
| Launcher, search and Settings | Canonical routes and compatibility aliases, ranking, keyboard navigation, scaled/narrow layouts, unload and draft retention | Physical focus return, long-label reachability, IME input and actual input latency |
| Backend recovery and diagnostics | Independent subsystem state, redacted diagnostics, callback/operation lifetimes, restart and reconnection | Recovery indication during a real service outage |
| Screenshots | Region/output/window geometry, selection safety, preferences and private capture operations | Mixed-scale physical capture, file chooser/clipboard delivery and application paste |
| Notifications and tray | Live expiry, replacement IDs, actions, DND, preview privacy, reload bookkeeping, private D-Bus and XEmbed | External application menus, notification actions and placement on physical outputs |
| Sound, Network and Bluetooth | Native adapters, validation and private/mock service operations, queued device actions | Audible playback, device removal, actual reconnect and pairing, authorization |
| Monitors | Capability parsing, staged drafts, guarded transactions, independent watchdog and recovery | Physical mode/layout changes and timed rollback in a deliberate recovery session |
| Color Scheme, fonts and icons | Schedule validation, private Gio/toolkit writes, rollback, immediate selection and read-only refresh on opening | Application font/icon adoption, portal propagation and visual inspection; applications may need reopening |
| Wallpaper, Night Light and Brightness | Per-display persistence, particle lifecycle and software-renderer budgets; injected session/fullscreen changes; private comfort adapters | Image fallback, actual GPU/power cost, mixed outputs and wake; hardware warmth/brightness writes |
| Workspace switcher | Monitor-local order and dispatch, timing, geometry refresh while visible, overflow, legacy preference preservation, mock Hyprland event recovery and workspace-group hotplug rules | Physical click/focus, modifier-wheel delivery over the popup, compositor animation direction, real event recovery and occupied/empty workspace behavior when a monitor disconnects and reconnects |
| Power, battery and Screen Lock | Private/mock logind and power actions, native battery logic, idle-policy queueing, startup reconciliation and activation receipts | Real login ordering, Wayland idle registration, lock/suspend/resume, battery signals, profiles and firmware charge limits |
| Installation, optional setup and recovery | Split-package payloads, disposable install/upgrade/removal, private-file preservation and reviewed setup transactions | Optional host review/apply/recovery and greeter/login behavior; no adoption of private policy is implied |

The workspace switcher was also observed in a temporary recovery helper on a real
Hyprland 0.57 session on 2026-11-02. It appeared on a workspace change and matched
current window geometry, with no sampled hidden refreshes. That observation did not
validate physical input or install a package; the helper was session-local.

## Completing live acceptance

Choose an affected retained feature and record the tested revision, actual observation
and outcome. Keep pass, fail, untested and blocked distinct, with a specific reason.
A successful reload does not establish focus behavior, and a successful capture command
does not establish correct pixels or clipboard paste in a real application.

Display changes, lock/suspend, network disconnection and power actions need a deliberate
session and recovery path. Do not run them as incidental UI validation. Inspect the
shell service's cgroup before any stop or restart; launched applications may share its
lifetime. Keep private device identities, settings, paths, logs and screenshots outside
Git. Update only affected rows after collecting new evidence.
