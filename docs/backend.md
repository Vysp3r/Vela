# Rust backend and protocol v1

`backend/` builds a standalone `vela-backend` executable. QML remains the UI and keeps
its service interfaces. `services/Backend.qml` is a shared singleton: consumers acquire
named subscriptions, and `ProcessSupervisor.qml` owns one executable. There are no C++
plugins, Qt bindings or extra Python supervisors. Native Quickshell Bluetooth,
PipeWire volume/mute/default-device/stream bindings, MPRIS, tray and notifications remain.

## Modules and boundaries

- `network.rs` subscribes before reading NetworkManager's inventory, caches properties
  and allowlisted profile settings, and suppresses identical state. Wi-Fi scan bursts
  and other background updates coalesce for up to 200 ms. Device and active connection
  changes, radio toggles, hardware radio blocks and saved profile changes can flush
  the pending batch early.
  Updated/NewConnection/Removed and ObjectManager signals invalidate profiles;
  invalidated properties reread their interface. Queued signals are drained between
  awaited reads and before publishing, including removals during profile reads.
  Owner changes, failed calls and bus loss rebuild only this subsystem's cache.
  `network_state.rs` preserves Network/VPN payloads, Wi-Fi AP selection, saved profiles,
  editor defaults and active-connection matching. No GetSecrets or recurring CLI snapshots.
- `audio.rs` uses libpulse's asynchronous API to observe hardware profiles. Its library
  mainloop thread sleeps on card/server events. Context access and destruction stay
  locked, callbacks wake a coalescing channel, and no lock crosses await. Subscription
  and card queries recheck readiness under the mainloop lock so a disconnect during
  debounce returns to the audio reconnect loop. Volume,
  mute, stream grouping and default-device selection remain native Quickshell APIs.
  There is no `audio.routes` method, stream-move worker or restoration event.
- `display.rs` reads Hyprland socket2. Monitor arrival, removal and config reload invalidate
  display settings snapshots. Workspace lifecycle and focus events also invalidate the
  switcher's snapshot. Connect and reconnect refresh both consumers. The switcher coalesces
  bursts for 35 ms and reads `j/monitors` and `j/workspaces` on the request socket. It
  publishes only fields used for workspace navigation and skips unchanged snapshots.
  `display_read.rs` owns full display settings snapshots and capabilities.
- `notifications.rs` uses a dedicated session-bus connection with BecomeMonitor, narrowly
  matched to Notify method calls at the standard path/interface. It borrows the first
  string only to decode the replacement ID, never deserializes the content fields, and
  releases the message before awaiting output. No notification content is logged,
  cached, persisted or included in the protocol. Quickshell still owns notifications.

Appearance and desktop style validate the GSettings schema path and required string
keys before opening the settings object. An incompatible schema returns an operation
error without writing settings. PulseAudio and GLib/GIO remain linked at startup,
so their shared libraries must be installed even when their services are inactive.

Optional `session`, `night_light`, `display_reads` and `brightness` extend the same executable.
Their ownership and cancellation contracts are described below.

Each observed subsystem has independent 1, 2, 4, 8, 16, 30-second failure backoff, reset after a
60-second stable run. Healthy services do not poll. A failed subsystem retains its last
QML state with an error while unrelated subscriptions continue. Transport failure restarts
the process, then restores subscriptions. QML destruction stops the direct child, and
`setpriv --pdeathsig TERM` covers shell termination. Rollback workers and UWSM app launches
remain outside this lifetime.

## Wire contract

stdin and stdout must be pipes. Each frame is one UTF-8 JSON object followed by LF.
Every message has `v: 1`. stdout contains protocol only; stderr contains fixed, sanitized
transport/panic diagnostics. Unknown major versions receive `unsupported_version`.
Requests require an unsigned integer `id`, a `method`, and optional `params`; unknown
request-envelope fields are rejected. QML uses monotonically increasing numeric IDs.
Clients must keep IDs unique while requests are outstanding.

```json
{"v":1,"id":1,"method":"subscribe","params":{"subsystem":"network"}}
{"v":1,"id":2,"method":"subscribe","params":{"subsystem":"audio"}}
{"v":1,"id":3,"method":"cancel","params":{"subsystem":"audio"}}
{"v":1,"id":4,"method":"ping"}
{"v":1,"id":5,"method":"shutdown"}
```

`subscribe` is idempotent, with one task per name (`network`, `audio`,
`display`, `notifications`, plus the optional runtime modules described below). No subsystem connects until subscribed. `cancel` stops that
subscription, closes its resources, and responds `cancelled` to outstanding audio requests.
Cancellation cannot undo a move already accepted by the audio server. Resubscribe to
recover. `ping` tests transport; `shutdown` acknowledges, cancels tasks and drains output.
Network refreshes need no request: action/external-change signals invalidate the cache.

```json
{"v":1,"type":"ready","subsystem":"backend"}
{"v":1,"type":"response","id":1,"ok":true,"code":null}
{"v":1,"type":"state","subsystem":"network","data":{"network":{},"vpn":{}}}
{"v":1,"type":"ready","subsystem":"network"}
{"v":1,"type":"error","subsystem":"network","code":"unavailable","message":"Service unavailable; reconnecting"}
{"v":1,"type":"event","subsystem":"notifications","data":{"replacesId":42}}
```

A successful subscribe response acknowledges registration; subsystem `ready` confirms
connection/setup. `state` carries a complete subsystem payload: Network/VPN retain the
existing adapter shapes; audio is `{cards:[...]}` and display state is `{refresh:true}`.
The display observer also emits `type:event` with `data.workspaceSnapshot`. Its `monitors`
carry `name`, `x`, `y`, `focused` and `activeWorkspace.name`. Its `workspaces` carry `id`,
`name` and `monitor.name`. State and response messages may interleave. Match responses
by ID. Consumers must tolerate additional response fields.
Protocol errors without a recoverable ID use `type:error, subsystem:protocol`.

Input frames, output frames and accepted D-Bus bodies are limited to 1 MiB. Framing reads
bounded chunks, handles partial lines, rejects oversized or truncated frames and never
logs malformed bytes. Malformed complete JSON gets an error and the next line remains
usable. Oversized/truncated frames close transport after the error. D-Bus's own decoder
allocates incoming messages before Vela's application-level body limit; its upstream
transport limit still applies. Network inventory is capped at 8192 objects; dirty queues
are bounded by object/interface counts. Audio list results cap at 8192 items.

The output queue holds 64 messages; full queues await capacity for at most five seconds.
A stalled stdout writer exits after five seconds, causing supervisor recovery rather than
unbounded growth or silent loss of replacement events. Audio has eight queued requests
and one active request, with a 25-second deadline starting at admission, including queue
and reconnect time. Expired work is rejected before mutation. Cancellation/timeout drops
client operations and stops issuing further moves. QML and Rust limit compact JSON parameters to 65,536 UTF-8 bytes. The separate
1 MiB frame limit includes the envelope and newline. QML accepts eight pending
callbacks with a 30-second deadline and fails them on transport loss.
`Backend.send` returns a positive ID on admission or a negative rejection code
(decoded by `Backend.rejection`). Rejected callbacks run synchronously and never
enter the pending map. Scoped operations wait for the initial handshake, then
finish immediately on rejection, releasing their subscription before reporting
completion. A busy operation refuses a second start without taking ownership.

## Build and retained implementations

Run `scripts/vela-tools build-backend` before editing QML that depends on a changed
protocol/executable. It runs `cargo build --locked --release`, smoke-tests the protocol,
then atomically installs the backend in `$XDG_DATA_HOME/vela/development/<checkout-hash>`. Cargo.lock pins registry versions and
checksums. A C linker, pkg-config, libpulse and GLib/GIO development files
are required. Record the actual toolchain with each validation run. No package manager is invoked. See the
[dependency/license inventory](../backend/DEPENDENCIES.md) and [GPL-3.0-or-later license](../LICENSE.md).
Generated binaries and Cargo target files are ignored. A network-free rebuild can use
`CARGO_NET_OFFLINE=true` after dependencies have been fetched. Rust cache location follows
Cargo's normal configuration; validation used a temporary cache.

Install/local update builds before installing links. Remote update fetches and checks
fast-forward ancestry, extracts the candidate to a temporary directory, builds/tests its
executable, publishes it, and only then fast-forwards the watched checkout. A failed build
leaves source activation and the prior executable alone. The candidate executable must
remain compatible with the old QML protocol during the short activation interval; a future
breaking protocol change needs a coordinated deployment rather than this v1 workflow.
Missing executable/connection errors stay visible in adapters; rebuild and the supervisor
retries automatically. No shell service restart is forced.

Retained intentionally:

- Audio and network mutations use scoped Rust action modules described below.
- Runtime NetworkManager and VPN state comes from the Rust backend. Saved behavioral payloads exercise network state parsing.
- Bluetooth pairing uses a separate invocation of the Rust executable. Display transaction/apply capability checks, independent display rollback,
  installation/development scripts and UWSM launch isolation remain unchanged.

No hardware actions or service restarts are needed for private tests; see [Testing](testing.md).

## Optional runtime requests (v1 extension)

Subscribe to the module before submitting work; cancel releases its resources. Every
response may include `data` on success or a fixed sanitized `message` on failure.
`BackendOperation.qml` correlates request IDs, owns scoped subscriptions and clears input
immediately after sending. It waits for subscription replay to finish after a handshake.
`BackendSnapshot.qml` preserves fixed-window coalescing and unchanged-result suppression.

| Subscription | Method | Parameters / result |
| --- | --- | --- |
| `appearance` | `appearance.set` | `{light:bool}`; response `{colorScheme:"prefer-light" or "prefer-dark"}`. Updates the GSettings color scheme and switches Adwaita or adw-gtk3 users to `adw-gtk3` (light) or `adw-gtk3-dark` (dark). Other GTK themes and toolkit files are preserved. |
| `desktop_style` | `appearance.style` | `{action:"read",icons:[names]}` or `{action:"apply",family,size,theme,icons:[names]}`; returns current font, point size, installed icon themes and resolved icon URLs. Reads never write configuration. Apply patches only font/icon defaults with staged toolkit files and rollback. |
| `session` | no action | `state: {reconcile:true}` |
| `night_light` | `night_light.set` | `{enabled,temperature}`; `state: {applied,error,requestId}` |
| `display_reads` | `display.snapshot` | `{}`; full existing display snapshot in response `data` |
| `display_reads` | `display.preview` | Accepts `{}` or `{revision}`. Returns `data.revision` and `data.windows` with current window addresses, icon identities, workspaces and geometry. A matching revision returns `data.unchanged: true` with the revision. |
| `brightness` | `brightness.request` | `{action:"read"}` or `{action:"write",name,token,percent}`; existing result shape |

Large icon catalogues use a single desktop_style subscription. The first
read/apply supplies metadata once. Further `appearance.style` requests use
`{action:"icons",theme,icons}` on that subscription. They require the original
theme to remain current. Each reply's `processed` counts consumed names,
including misses, so long encoded file URIs can shorten a page. The client
advances by this count and publishes the map only after the last page. A
failed continuation preserves the previous map. Successful settings writes
are saved once even if a later icon lookup fails. A fresh read/apply replaces
the worker's directory snapshot. Disconnect recovery retries reads only.

The preview revision hashes the ordered fields that reach QML. Titles and other unused
compositor fields do not affect it. The UI keeps its current preview objects after an
unchanged response. It continues the visible-only refresh cadence for resize and reflow.

Night Light state IDs reject stale activation results. Success confirms child liveness only.

Runtime action modules have one active and one queued request, 64 KiB parameter bounds
and 25-second deadlines. Their cancellation responds to
active and queued work. Cancellation and hardware action limits are described below. Existing audio limits
and callbacks are unchanged.

## Legacy tray menu fallback

`tray_actions` accepts bounded `tray.context_menu` requests containing Id, Title,
and integer x/y screen coordinates. It resolves a unique registered SNI item and
calls its native ContextMenu method; no shell command is constructed. See
[Wine tray integration](https://github.com/Vysp3r/Vela/wiki/Tray-Icons). `vela-tray-bridge` is a separate Rust binary from
the backend Cargo build, supervised by TrayService for XEmbed window ownership.

The patched xembsni publisher opens a fresh session-bus connection for each
docked icon. Its SNI Id is `vela-xembed/<unique bus owner>/<WM_CLASS instance>`.
The title stays human-readable. The owner survives watcher re-registration and
visibility changes, and changes on redock or bridge restart. The backend checks
the watcher registration, unique owner, fixed path, full Id and Active status.
A title update cannot redirect a bridged request. Native fallback still requires
one matching Id and Title because Quickshell 0.3.1 exposes no bus address.
Property reads and ContextMenu use the same unique owner. Activation and
secondary activation go directly through the selected Quickshell item.

The bridge publishes an icon on its first map request. TrayService hides
subsequently passive items while retaining their session order.
Only unambiguous stable application names are eligible for preference storage.
Duplicate WM_CLASS values, generated XIDs and native Wine window IDs use
session keys. Vela forwards legacy clicks to the application, which owns the
menu and its command handling.

The bridge keeps embedded windows unmapped during root handoff, including
connection loss via XFixes 2 save sets. Only a registered container can move
for an action. After sending absolute ConfigureNotify, the bridge observes
program position changes on the host event loop. The previous 50 ms grace
period is an upper bound for clients with stale position hints. Clients
without those hints and unchanged positions proceed immediately.

## Selecting test artifacts

All main-backend protocol and integration fixtures use `scripts/vela-tools backend-artifact`.
`VELA_TEST_BACKEND=/absolute/path/to/vela-backend` selects an explicit executable;
otherwise the tests follow the same checkout entry point as the shell,
`.local/bin/vela-backend`. A missing or incompatible selected artifact fails without
fallback.

The preflight checks protocol v1, ping and the four optional runtime operation methods without
subscribing or touching host services, with a five-second deadline. It reports the
resolved path and executable SHA-256 so results identify the binary actually tested.
This proves protocol compatibility, not source freshness: for release validation,
build first and explicitly select that newly built artifact. An installed development
build can support local checks when the compiler is unavailable; label that evidence.
`VELA_TEST_OPTIONAL_BACKEND=1` explicitly allows backend-dependent unittest classes
to skip unavailable prerequisites; integration scripts still require a working backend.

Notification and supervisor fixtures stage the production transport with the selected
executable at its runtime entry point. Notifications wait for the observer's ready event before
assertions. The notification wrapper has a 120-second deadline, with five-second
subprocess deadlines; these isolated fixtures do not establish live-session behavior.

The protocol v1 `ready` frame also advertises runtime method capabilities and a `build`
object: package version, deterministic SHA256 of backend build inputs (including vendored
sources), compiler version and build profile. The identity works outside Git and changes
when build inputs change. It is diagnostic identity, not an authenticity signature or a
reproducible-binary claim. The test resolver reports this identity alongside the executable's
SHA256; legacy binaries are explicitly labeled as having unreported build identity.


## Animation visibility

The optional `animation` subscription publishes `{locked, active}` from logind session
properties. It subscribes before the initial snapshot, observes owner loss and reconnects
through the existing supervisor, suppresses duplicate state and releases its bus connection
on cancellation. User services without `XDG_SESSION_ID` resolve the user's Display session.
It never locks, suspends or changes display power. Native Hyprland state handles fullscreen
coverage in QML; DPMS retains compositor frame scheduling.

## Local diagnostics

About → Copy diagnostics builds the report on demand and exports only allowlisted build identity, transport status,
fixed subsystem names/statuses, pending callback and active scoped-operation counts,
and a session-local successful-reconnection counter capped at one million. Unsubscribed modules show
Inactive; subscribed modules distinguish Starting, Available and Reconnecting.
Transport loss clears readiness so old subsystem state cannot appear healthy.
Reconnect counts exclude deliberate stop/start after the last subscription is released.

No device names, clipboard contents, request parameters, arbitrary errors or cached
payloads are copied. Diagnostics do not acquire subscriptions or start a health poll.
Package installations direct recovery to the Vela package; development installations
point to the existing backend build script. The transport protocol is unchanged.

## Optional runtime ownership

- `session` connects while a Night Light schedule needs it. Logind/timedate signals,
  realtime timerfd cancellation and inotify watches reconcile resume, clock steps
  and timezone-file replacement. The native minute clock remains a fallback.
- `night_light` exists while a transform is requested. It refuses competing color
  managers/configuration and owns one Hyprsunset child with private configuration.
  Cancel/EOF kills and reaps that child and removes its files. Temperature edits
  serialize. Liveness does not establish physical color rendering. Its modes are
  Off, Manual and Scheduled.
- `display` observes compositor events. `display_reads` provides bounded, request-only
  snapshots with cached DRM and EDID capabilities. Unknown support remains unknown.
  QML coalesces refreshes; guarded display apply/rollback stays independent.
  Workspace preview reads use `j/clients` while a switcher is visible. The backend
  projects geometry, focus order and icon identity without forwarding window titles.
- `brightness` exists while reads/writes run. QML retains latest-value debounce and
  serial writes. Exact connector ancestry, unique AUX/DDC mapping, EDID identity,
  hotplug revalidation and readback protect writes. Startup never restores brightness.

Actions admit one active and one queued request, with 64 KiB parameters and 25-second
admission deadlines. External output is bounded and owned children are reaped on
cancellation. Cancelling cannot undo hardware work already accepted. A DRM ioctl
already in the kernel can finish in its bounded blocking worker; cancelled work does
not accumulate additional blocking jobs. Named pipes/non-regular stores are refused.

### Runtime helpers and validation

Screen-lock and sleep policy, backend startup and display transactions use Rust.
Display recovery runs independently in a user systemd service. Hyprsunset, hyprctl,
pactl, ddcutil and brightnessctl remain where needed. Vela reads CTA-861
capabilities in Rust without linking libdisplay-info. When startup fails, the shell reports
the missing library name from loader diagnostics and suggests a package update or checkout
rebuild. Only the library name is retained from the diagnostic.

Build and test in the development container, then explicitly select its executable:

```sh
VELA_TEST_BACKEND=/absolute/path/to/vela-backend \
  scripts/vela-tools fixture core
VELA_TEST_BACKEND=/absolute/path/to/vela-backend scripts/vela-tools fixture runtime-services
```

The private bus models logind visibility/resume; mock tools never change the host.
Tests cover Night Light child ownership, refused competing configuration, brightness/
display reads, cancellation, reconnect and descriptor release. Unsupported runtime APIs
must fail explicitly. Application administration CLI commands must also fail without
starting the protocol server.

Private fixtures do not establish live suspend/resume,
timezone changes, CTM/HDR output, DDC/backlight access or physical hotplug behavior.

## Action workers

| Component | Runtime entry point | Ownership |
| --- | --- | --- |
| Audio profiles and output test | `audio.action`, subscription `audio_actions` | Fresh profile validation before `pactl` mutation; bounded `pw-play` stream pinned to an output serial for tests |
| Network edits | `network.action`, subscription `network_actions` | Existing shared backend; bounded actions, typed options, secret-preserving D-Bus updates |
| Bluetooth actions and pairing | `vela-backend bluetooth-action` | Separate invocation for interactive pairing; native QML discovery remains |
| Power profiles and charge limits | `vela-backend power-action` | One request, interactive system D-Bus authorization and verified readback |
| Integration diagnostics | `vela-backend integration-diagnostics` | Read-only snapshot for About and Setup with passive portal observations |
| Guided setup | `vela-backend setup` | Revision-checked previews, explicit approval and journaled recovery |
| First-run welcome | `vela-backend setup-welcome` | One-time claim under the same lock and state file as guided setup |
| Preferences startup | `vela-backend preferences` | One request, locked legacy migration and private backup |
| Automatic lock and sleep policy | `vela-backend session-settings` | Checked revision, independent Hypridle ownership and verified activation |
| Suspend and hibernate | `vela-backend sleep` | Explicit user action, fresh logind lock confirmation and interactive authorization |
| Display trials | `vela-backend display-action` | Serialized display changes and independent systemd rollback |
| Screenshots | `vela-backend capture` | One request, owned frozen overlay and selection children |
| Wallpaper settings | `vela-backend wallpaper` | One request with existing private JSON format |

The Quickshell adapters launch the backend directly through the runtime entry point.
The development tools use a separate locked Rust crate. The package’s desktop migration
and checkpoints use the runtime Rust CLI. The compatibility tests use static data from
the former Python tools.

Audio/network requests use protocol v1, correlated IDs and scoped subscriptions.
Their queues admit one active and one pending operation. Network requests have a
50-second admission-to-completion deadline and a 55-second QML deadline. Secrets
stay in protocol input and D-Bus calls, never CLI arguments, diagnostics or error text.
Getting existing secrets must succeed before an update with a replacement password.
Unknown settings and secrets are retained. Cancelling cannot undo operations already
accepted by NetworkManager or hardware; refresh before retrying uncertain outcomes.

Bluetooth retains a separate lifetime for its outgoing-only pairing agent, a 90-second
pairing deadline, prompt validation, cancellation and agent unregistration. Trust is
set only after successful pairing. No discovery observer is added.

Capture retains visible-window checks, a private exclusive 0600 PNG file, signature
validation, cancellation and clipboard-copy warnings. Capture filenames retain
timestamps and unique suffixes.

Wallpaper writes reject corrupt/non-regular stores and validate only the edited image,
so disconnected displays can retain unavailable image paths. All writes remain atomic.
Load and save replies include a separate `pngSizes` map for centered wallpapers.
Keys are local image paths. Values are pixel width and height from the PNG header,
or null when unavailable. The map is computed on reply and stays out of the store.

### Action dependencies and validation

Rust `gio` provides capture URI and timestamp bindings to the existing GLib/Gio runtime;
the locked versions require Rust 1.92 or newer. Test fixtures use zbus and disposable
processes, stores and compositor sockets. External compositor and audio tools remain
where required.

Build before changing QML callers. Run Rust tests, formatting and Clippy, and
`scripts/vela-tools fixture core` against the selected executable. It submits real
requests with private tools and storage, and tests protocol errors, terminal
arguments, capture cleanup, wallpaper recovery and D-Bus observations.

Run the full and package checks for staged QML, screenshot lifecycle, private
compositor/audio fixtures and disposable installation coverage. Record live reload
separately. Private fixtures do not establish real device pairing, network reconnection,
audio-profile changes, clipboard paste, capture rendering.

## Optional IMAP worker

`backend/email` builds the separate `vela-email-notifier` workspace binary.
The optional package owns the executable, its relative anchor and
`services/email.enabled`. The shell checks the marker at startup. Core has no
link to IMAP, TLS or keyring libraries. `EmailService.qml` uses the existing
ProcessSupervisor to run one child while monitoring accounts or performing
an explicit account operation. Disabling monitoring releases its session
subscription and stops the child when edits finish. No systemd mail service.

The private newline JSON pipe accepts configure, refresh, reconnect, read,
test, save and remove. A configuration generation invalidates old results and
cancels the previous task set. A snapshot identifies an account ID, folder,
UIDVALIDITY and the most recent unread UIDs. Only test and save accept a
password. Preferences whitelist public account fields. The keyring stores an
encrypted-session Secret Service item by opaque ID and verifies host, port,
TLS mode and username before reusing the password. Missing or locked keyrings
produce a local error. Removal must delete the item before dropping the account.
Webmail links require HTTPS. Password or app-password LOGIN runs only over
certificate-verified implicit TLS or mandatory STARTTLS. OAuth is unsupported.

We selected [async-imap](https://docs.rs/async-imap/0.12.0/async_imap/) for
its Tokio client, tagged commands and typed responses. [imap-next](https://docs.rs/imap-next/)
would require implementing more session management around its protocol engine.
IDLE uses the tagged API to observe pre-continuation changes and rejection.
Up to 12 accounts with eight folders each use one connection per selected
folder. Provider connection limits still apply. IDLE renews after 25 minutes,
with 30–3600 second polling if disabled, unadvertised or rejected. Network
and logind events request reconnection. Transport errors retry with jitter
and exponential backoff. Authentication refusal pauses until a manual refresh
or configuration change.

Each scan selects the folder and searches UNSEEN UNDELETED UIDs. Read actions
check the mailbox generation before UID STORE. Header fetches request only
INTERNALDATE and up to 8192 bytes of From and Subject via BODY.PEEK for missing
recent entries. The panel merges folder results by received time and limits
the list per account. No mail cache is written. A first scan, configuration
replacement or UIDVALIDITY change takes a silent baseline. Reconnects retain
the in-memory UID high-water mark. Mail received while Vela was stopped appears
in counts and the optional startup summary. Moving a message into another
monitored folder can give it a new UID and count as a delivery there.

Settings live under Notifications → Email. The Spacemail preset uses the
[provider’s login page](https://www.spaceship.com/en-GB/knowledgebase/login-to-spacemail-webmail/).
The launcher bell opens [notification history](ui.md) and an Email tab when
monitoring is active. Its tooltip and the Email tab retain per-account counts.
The popup uses the launcher’s selected display, logical coordinates and theme
scale. Vela has no independent persistent panel or configurable edge. When
Open webmail is enabled, clicking a live mail card or its Open webmail action
requests the configured HTTPS site in the default browser. Grouped alerts
prefer the first account with unread mail and a URL. The URL opens webmail,
with no assumption that an IMAP UID maps to a browser message link.
Notifications use the native NotificationWindow card, DND and
preview policy. A 900 ms burst becomes one card. Single-message actions target
the original mailbox and UID. Sender and subject privacy apply to notifications.
