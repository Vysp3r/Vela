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
ConfigureNotify is followed by a 50 ms client-processing grace period; no pointer
warp is performed. The e2e fixture checks announced, actual and event coordinates
for activation and a context menu at a different screen position.
