# Upstream and local changes

Source: https://github.com/jmylchreest/xembsni
Revision: 7de94a2afdc8bed78afd448b4dbe49076de3b98a
Author: John Mylchreest. Upstream declares MIT OR Apache-2.0 in Cargo.toml.
This dependency declaration does not choose a license for Vela.

This is the tray-host crate from that revision, with a standalone manifest.
Local changes make the embedding container have empty X Shape bounding/input
regions: Hyprland otherwise clamps its offscreen position onto a visible edge.
The redirected child remains available for Composite pixmap capture.
After docking, empty Wine System Tray fallback windows belonging to the same
explorer.exe PID are unmapped, with restoration on bridge shutdown. Only visible
windows with their own exact "Wine System Tray" title qualify. Already hidden
windows and windows with mapped children are preserved. There are no compositor
window-hiding rules.
Retain these changes and recheck capture, input and reconnection when updating.

The tests include the same revision's bridge/tests/e2e.rs, plus an empty-shape
assertion in dock.rs. X server tests require VELA_TRAY_ISOLATED=1, set only by
Vela's disposable-server runner.

Click forwarding synchronizes the hidden container and client geometry with the
interaction position before sending button events. Wine otherwise receives the
X events but fails its Windows-side hit test against the offscreen rectangle.
The host shares the actual dock parent with TrayControl. For clients reporting
program positions it observes WM_NORMAL_HINTS updates after ConfigureNotify,
with a 50 ms upper bound because position updates are optional. It checks
parent ownership again before sending input. No pointer warp is performed.

Unmap before reparenting to root on shutdown. Otherwise X11 remaps the child
as a top-level window and the window manager can withdraw it during redock.
Use XFixes 2 save sets with root/unmap for abrupt connection loss. A client
that leaves the container must also leave the save set.

Send Added on first map. Registering an initially unmapped icon as Active
and immediately toggling Passive then Active can leave a watcher with a
stale initial snapshot. Subsequent hide/show cycles retain the SNI owner.
