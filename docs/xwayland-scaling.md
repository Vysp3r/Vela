# XWayland application scaling

Application-owned XWayland scaling is a host policy, not a Vela preference. With supported
Hyprland Lua configuration, `hl.config({xwayland = {force_zero_scaling = true}})` disables
compositor enlargement of XWayland surfaces. Keep the existing output resolutions/scales;
this setting does not make old X11 applications DPI-aware.

Vela's opt-in shared Hyprland integration maintains Xft DPI from the largest
active output scale through its existing startup/config/monitor-layout events, with a short
one-shot debounce. It merges only Xft.dpi into the X RESOURCE_MANAGER and preserves other
resources. No polling daemon or profile duplication is required. The personal UWSM environment
uses Qt automatic screen scaling with PassThrough rounding and retains native Wayland as
the preferred backend. There is no global GDK_SCALE or QT_SCALE_FACTOR that would double
scale native applications. Selected policies and their backups remain outside Git.

X11 DPI is global, so differently scaled simultaneous outputs cannot have perfect per-window
fractional scaling. GTK3 X11 font DPI can be fractional while widget scaling is integer;
legacy bitmap/toolkit apps can remain small or uneven. Applications that cache DPI require
restarting after changing profiles. Native Wayland applications keep compositor-provided
per-output scale. See [Qt High DPI](https://doc.qt.io/qt-6/highdpi.html).

The personal Steam desktop override preserves every installed action, URL field code and
launcher isolation. Its wrapper calculates the active scale immediately before launching,
passes Steam's legacy desktop scaling environment/argument and forwards all original
arguments. Steam was **not restarted**, and the current client's acceptance of those legacy
controls is not established. Newer Steam builds expose their own Accessibility/Desktop UI
Scale setting; verify a fresh launch and use that control if the legacy override is ignored.
No universal Steam/app scaling success is claimed.

Validated read-only/live on this host: installed Hyprland 0.56.2 supports the Lua setting;
force_zero_scaling is active, configuration errors are empty, desktop output modes/scales
remain unchanged and Xft.dpi is 144 at 150%. An isolated GTK X11 probe reported font DPI 144.
Saved desktop/TV profiles retain 150%/200%. No TV switch, shell restart or Steam restart was
performed. A fresh Steam launch, profile changes and other applications require visual checks.


The reusable implementation now lives in Rust (`vela-backend xwayland-scale`), invoked
by the shared compositor event hook through `integrations/hyprland/xwayland-scale.sh`.
It queries active output scales with a timeout, updates only Xft DPI through X11,
rejects invalid scales and preserves other X resources. `--print` is read-only;
`--steam` retains the previous wrapper's scaling arguments and forwards all supplied
Steam arguments. This is a bounded one-shot backend mode, not another persistent
service or Python worker. The shell wrapper resolves the same package/development
binary location as the existing installer. Enabling application-owned scaling and
choosing the largest-output policy remains an explicit private opt-in; fresh defaults
do not change XWayland scaling. Existing Steam processes are not restarted.
