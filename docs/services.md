# System services

| Component | Implementation and requirements |
| --- | --- |
| Audio | `AudioService.qml`, native Quickshell PipeWire service; Rust/libpulse for profile observation; Rust `audio.action` uses `pactl` for profile changes and `pw-play` for output tests |
| Media | `MediaService.qml`, native MPRIS now-playing summary and playback shortcuts |
| Tray | `TrayService.qml`, native SystemTray/menu APIs, bundled Rust `vela-tray-bridge` for Wine/XEmbed icons; see [tray integration](https://github.com/Vysp3r/Vela/wiki/Tray-Icons) |
| Network | `NetworkService.qml`, shared Rust NetworkManager cache, Rust `network_actions.rs`, `nmcli`, NetworkManager D-Bus and explicit CLI actions |
| Bluetooth | `BluetoothService.qml`, native Quickshell Bluetooth state/discovery; Rust `bluetooth_actions.rs`, BlueZ D-Bus |
| VPN | `VpnService.qml`, shared Rust NetworkManager cache, NetworkManager connections |
| Displays | `DisplayService.qml`, Rust display snapshots and transactions, Hyprland, independent systemd rollback |
| Actions | `SystemActions.qml`, UWSM, systemd, xdg-terminal-exec, Hyprlock, bluetoothctl |

`Snapshot.qml` handles retained bounded display snapshots. `Backend.qml` owns the shared Rust
backend through `ProcessSupervisor.qml` and `setpriv --pdeathsig TERM`. The Rust modules
reconnect independently; no Python supervisor or separate persistent CLI observer remains.
See [Rust backend, protocol and dependency boundaries](backend.md).

App and settings launches should remain independent UWSM services so restarting Vela does not terminate them. Existing legacy shell cgroups can still contain applications from older implementations.

Display transactions share a lock and use `$XDG_RUNTIME_DIR/vela-display-settings-state.json`.
Rust confirms that an independent `vela-display-settings-<token>.service` worker has
started before changing outputs. The worker rechecks the compositor session, token,
and transaction state before restoring the last layout. Only Keep Changes writes
the startup rules. Read-only snapshots and monitor events feed the editor.

Display snapshots and transaction validation use read-only connector properties
through the Rust drm crate and kernel DRM ioctls. Rust validates EDID block
checksums and bounds before reading CTA-861
HDR static metadata (PQ and type 1) and BT.2020 RGB colorimetry. HDR also needs
the DRM HDR_OUTPUT_METADATA property. When monitor
data is inaccessible, Vela treats capabilities as unknown and offers conservative
choices while preserving current settings.

Audio volume, mute, defaults, device discovery and stream metadata remain native PipeWire bindings. Quickshell 0.3.1 exposes descriptions and channels read-only and does not expose hardware profile setters; bounded `pactl` operations handle profile changes. Card `object.id` is matched to native node `device.id`. Profile availability accepts both boolean and string formats, retains Off and the active profile, and is revalidated before mutation. The persistent libpulse subscription drives debounced profile refresh; there is no idle polling.

An output test plays a short, quiet generated tone through the selected card’s exact
PipeWire node serial with fallback and reconnection disabled. Defaults and device
volume stay as configured. The test stops when its view closes or the target disappears.
Arch supplies `pw-play` through `pipewire-audio`, a dependency of `pipewire-pulse`.

Application streams are grouped by stable application identity with independent volume,
mute and media labels. Unknown streams remain separate. There are no routing overrides,
combined-output modules or restoration workers; the session manager owns routing.

Media metadata display is normalized centrally: blank Hangul/Braille filler padding and repeated whitespace are collapsed, visually empty titles use Untitled media, and empty albums are hidden. Meaningful Unicode, emoji joiners, and visible artist characters are retained. The launcher header uses these display values.

## Bluetooth

Computer-name edits save on editing completion. The service queues the last requested
name while another action is running, keeps it scoped to the same adapter, and reports
failed renames without an automatic retry loop. Use computer name clears the BlueZ
adapter alias so the advertised name follows the system name.

`BluetoothService.qml` observes the native Quickshell 0.3.1 default adapter and its devices. Discovery is user initiated, lasts at most one minute, and stops when leaving or hiding the page. Power, visibility, computer naming, connection, trust, blocking, and forgetting use bounded BlueZ D-Bus actions through `vela-backend bluetooth-action`. The terminal action remains available internally as a fallback, but the page does not launch it.

When BlueZ exposes a blocked power state, the launcher and Bluetooth page show the
system radio block and the page disables power changes until the block clears. A BlueZ
blocked error also provides guidance on systems that omit the adapter power state.

Outgoing pairing registers a temporary KeyboardDisplay agent on the same bus connection that calls Pair. JSON lines carry confirmation, PIN/passkey entry, displayed codes, and cancellation between the worker and the page. Requests from unrelated devices are rejected. Pairing has a 90-second deadline, cancels on page exit or input EOF, and unregisters its agent on completion. The shell does not take over the system default agent for unsolicited incoming requests. Successful pairing trusts the device and attempts connection; if connection fails, the page explains that pairing succeeded and Connect can be retried.

“Allow automatic connections” changes BlueZ's Trusted property for a paired device. It permits trusted reconnection without another authorization prompt; it is not a timer that repeatedly connects a device, and does not guarantee reconnection for every accessory/profile. Turning it off revokes trust without disconnecting or unpairing. Block device is the stronger control for preventing connections. Forget requires confirmation and removes the device from its owning adapter.

Blocked devices reported by BlueZ remain under Your devices, where they can be managed
while Bluetooth is off.

About links launch through `SystemActions.openUrl`, using `uwsm app -t service -- xdg-open` so the browser remains independent of the shell service.

## Network settings

Plugin-based VPN connections require installing the matching optional NetworkManager
plugin first; see the [VPN package list](packaging.md#optional-vpn-plugins). Vela does
not install plugins. WireGuard needs no additional plugin.

The Network page replaces the terminal-based connection editor. Snapshots include saved Wi-Fi and wired profiles, including networks out of range. Rust `network_actions.rs` handles explicit scans, connect/disconnect, Wi-Fi power, profile name, automatic connection, metered usage, password replacement, and confirmed deletion. The same Rust module allowlists and validates IPv4/IPv6 method, addresses/prefixes, gateway, DNS, search domains, default-route policy and route metric; connection priority, IPv6 privacy, MAC address policy, MTU, Wi-Fi name, hidden status, band, power saving and personal security mode. VPN profiles remain with VpnService. No idle scan polling is added.

Credentials travel to the bounded worker through stdin, never command arguments, Vela preferences, or logs. Personal Wi-Fi creation and password updates use NetworkManager D-Bus; other actions use bounded nmcli commands. Only edited advanced fields are sent; choosing Disabled or Local link only also clears incompatible addresses, gateway and DNS for that protocol. Unrelated routes, certificates, security secrets, and other settings are preserved. All non-secret edits are one nmcli modify operation. Edits combined with a password are applied in a single D-Bus Update after validation, using typed address-data and dns-data. Save does not reconnect an active network; changes take effect on its next connection. A failed new connection can leave a saved profile with automatic connection off, editable through its settings gear. NetworkManager/Polkit permissions still apply.

New connections support open, WPA/WPA2 personal, WPA3 personal, and enhanced-open networks. Existing enterprise profiles can be activated, but enterprise/WEP and certificate setup, static route-table editing, creation of hidden networks, and adapter selection are not exposed. Existing hidden networks can be edited. Nearby Wi-Fi uses the first detected wireless adapter. Passwords are managed by NetworkManager; Vela does not display stored passwords.

Nearby results group access points by SSID bytes and advertised security, with distinct
labels for open, personal, enterprise, and legacy modes. Vela matches existing profiles
by key management and uses the adapter's available connection list when provided.
New profiles use the selected access point for initial activation. Saved profiles use
the selected adapter and NetworkManager's access point selection.

The Network page and launcher summary show NetworkManager's cached sign-in required or
limited internet access state for an active connection. An unknown result leaves the
connection summary alone. A hardware radio block suppresses nearby Wi-Fi, disables Wi-Fi
power and connection actions, and leaves saved profiles editable. These states only use
NetworkManager events and its configured connectivity checks.

The Network page keeps action progress and results above the scrolling connection list.
The Network page labels the connection groups Wi-Fi and Ethernet. The nearby list and
its empty state appear only while a Wi-Fi adapter can search for networks. The adapter
card only shows a toggle when an adapter exists. Wi-Fi and
Ethernet controls reflect activation and teardown while NetworkManager is working.
New joins resolve their access point again from the latest scan at submission. Timeouts
ask users to check the current state before retrying. If a new profile was saved before
activation failed, its settings remain available for password changes and retry. A join
that connects successfully but cannot enable automatic connection reports that separately.

NetworkManager D-Bus contracts: [saved connection settings](https://www.networkmanager.dev/docs/api/latest/gdbus-org.freedesktop.NetworkManager.Settings.Connection.html) and [profile creation](https://networkmanager.dev/docs/api/latest/gdbus-org.freedesktop.NetworkManager.Settings.html).

IP settings contracts: [IPv4](https://www.networkmanager.dev/docs/api/latest/settings-ipv4.html) and [IPv6](https://www.networkmanager.dev/docs/api/latest/settings-ipv6.html).

## Performance and observer lifetime

The [Rust backend](backend.md) preserves the prior NetworkManager property/profile cache,
200 ms burst coalescing, unchanged-state suppression and separate Network/VPN adapter
updates. Reads are asynchronous and bounded; no per-event Python or CLI snapshot runs.
NetworkManager owner/bus failure rebuilds only its module. QML retains prior state with
an error until recovery. External profile settings pass through an allowlist, and no
GetSecrets call is made. Full non-secret editor options remain available immediately.

The same process now owns libpulse hardware-profile observation, Hyprland
socket events and the dedicated notification replacement monitor. Native Quickshell services,
temporary pairing, infrequent actions, capability detection and independent rollback remain.
The shared supervisor handles process lifetime; subsystem reconnects happen inside Rust.

`BackendSnapshot.schedule()` coalesces Rust display snapshot bursts in a fixed 200 ms
window; `refresh()` bypasses that delay for explicit action feedback. At most one worker
and one queued refresh are retained. Successful identical snapshots suppress `updated`
while clearing errors. Display transactions and rollback refresh remain independent.

## Display comfort

NightLightService owns scheduled Hyprsunset requests; the optional session subscription
provides timerfd/inotify and resume events. BrightnessService owns exact output mapping
and confirmed hardware writes. See [comfort](https://github.com/Vysp3r/Vela/wiki/Display-Comfort).
The workspace popup uses `WindowService` and the backend's reconnecting compositor
observer. See [input and shortcuts](https://github.com/Vysp3r/Vela/wiki/Input-and-Shortcuts).

## Setup and dependency ownership

Core feature software is required by the [Arch recipe](packaging.md), independently
of hardware presence or service enablement. VPN plugins are optional dependencies
and must be installed for the selected VPN type. [Setup](setup.md) owns its reviewed
transactions. IntegrationService retains shared capability state and native service
events. Explicit service refresh requests run bounded diagnostics, never continuous
polling.

## Power and screen locking

PowerService uses native Quickshell UPower objects for live battery readings and warnings.
Settings → Power & Lock, the launcher battery icon and the low-battery notice share the same
controls. Power profiles and charge-limit toggles use the Rust backend’s on-demand
D-Bus worker, which validates each request against current capabilities and confirms
changes through readback. Opening Power & Lock checks available controls and current
values, with loading and read errors shown on the page.
SessionSettingsService submits automatic lock and sleep policy edits to Rust. The backend
preserves the existing policy file and its revision format, verifies Hypridle's independent
systemd cgroup and waits for the replacement process before reporting activation. Explicit
suspend or hibernate checks logind for a fresh lock confirmation before requesting sleep.
When Hypridle starts with a custom configuration, Settings explains that it needs
manual review. Retry is available for activation failures and failed saves.
See [power](https://github.com/Vysp3r/Vela/wiki/Power-and-Lock) and [session](https://github.com/Vysp3r/Vela/wiki/Session-and-Idle-Policy).

## Supervised child diagnostics

`ProcessSupervisor` uses process startup/exit and capped reconnect backoff for its failure
state. Child stderr does not become an error by itself. The supervisor retains at most
16 severity/count records, coalesces repeated severities, and never stores or echoes raw
child payloads. This keeps informational tray startup out of warnings and avoids flooding
logs or retaining sensitive text. `status`, `error`, `unavailable`/`recovered` and `retryNow()`
provide recoverable lifecycle state; a started process is not proof of protocol readiness.
Portal, PipeWire and MPRIS library logs are separate from this child channel and still need
flow-specific diagnosis before being classified as user-visible failures.

## Terminal launching

Super+Return and the internal Bluetooth terminal fallback use `vela-backend terminal`
inside independent UWSM app services. The Rust wrapper checks `xdg-terminal-exec
--print-id` with a five-second deadline, then replaces itself with the resolver,
preserving command arguments, working directory and workspace launch metadata.
Missing resolver/terminal selection produces a desktop notification and a stderr
message; notification delivery is bounded and can be unavailable without a daemon.
Terminal choice belongs to standard `xdg-terminals.list` files, not Vela preferences.
Explicit private `V.apps.terminal` overrides remain supported and bypass the wrapper.
Desktop-entry launches retain UWSM's existing `Terminal=true` handling.

Validation: fake-resolver tests cover empty launches, literal command arguments,
working directory/workspace metadata and missing-terminal errors. An isolated
xdg-terminal-exec 0.14.4 check used synthetic desktop entries to verify standard
preference selection and terminal-specific execution arguments. These do not
establish a real terminal window, focus, UWSM cgroup or notification display.
