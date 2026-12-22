# Testing

Run commands from the repository root. Select checks for the changed behavior and record
which executable was tested, whether services were mocked, and any remaining live checks.
The [acceptance matrix](acceptance.md) tracks current coverage and outstanding live checks.

## Prerequisites and backend selection

Checks need the locked Rust/Cargo toolchain and feature dependencies in [Services](services.md).
The Rust action fixtures also require `dbus-run-session` and `update-desktop-database`
(from desktop-file-utils) for private NetworkManager and MIME-association tests.
Backend-dependent checks use the shared artifact resolver:

```sh
scripts/vela-tools backend-artifact
scripts/vela-tools fixture core
bash -n install.sh update.sh uninstall.sh
```

The resolver honors `VELA_TEST_BACKEND`, otherwise uses the shell’s relative backend entry point,
probes protocol/runtime capabilities without subscribing to host services, and reports
an executable SHA256. Missing or incompatible artifacts fail explicitly. A compatible existing binary does not prove
source freshness. For release validation, build and explicitly select the new artifact:

```sh
cargo build --locked --manifest-path backend/Cargo.toml
export VELA_TEST_BACKEND="$PWD/backend/target/debug/vela-backend"
scripts/vela-tools backend-artifact
```

For the Rust backend, run:

```sh
cargo test --locked --manifest-path backend/Cargo.toml
cargo fmt --manifest-path backend/Cargo.toml --check
cargo clippy --locked --manifest-path backend/Cargo.toml --all-targets -- -D warnings
```

## QML, navigation and private service checks

Use installed Qt/Quickshell imports. The original baseline is Quickshell 0.3.1;
record the actual Quickshell and Qt versions in each run.
Lint changed QML files and inspect warnings against installed `.qmltypes`:

```sh
/usr/lib/qt6/bin/qmllint -I /usr/lib/qt6/qml services/WallpaperService.qml
QT_QPA_PLATFORM=offscreen /usr/lib/qt6/bin/qmltestrunner -input tests/tst_settings_destinations.qml
bash tests/app-menu.sh
```

Choose the relevant `tests/tst_*.qml` cases for focused controls. The installed
QProcess exit-status metadata warning is known; the maintained baseline is described below.
Do not globally suppress warnings or treat an empty error count as full runtime validation.

UI wrappers need Quickshell, Cage, a private D-Bus session and a headless Wayland backend.
Socket restrictions inside a sandbox can prevent startup. Report that separately from
assertion failures. Run the normal/enlarged-size fixture for shared launcher/control changes:

```sh
sh tests/run-ui.sh
sh tests/run-tray-menu.sh
sh tests/run-settings-navigation.sh
sh tests/run-shell-smoke.sh
sh tests/run-workspace-ui.sh
sh tests/run-integration.sh
scripts/vela-tools fixture backend-supervisor
```

The tray menu fixture runs a native Qt tray exporter via `/usr/lib/qt6/bin/qml`
with a private Quickshell watcher and headless Cage. It checks normal and enlarged
45-entry menus at the window edge, height limits, scrolling to the last command,
keyboard navigation, dynamic updates and delivery of
a nested click back to the application.

The wrappers stage fixtures with mocked/disconnected host services. Screenshots are
written under `/tmp/vela-ui-evidence`; they may be overwritten by later runs.
Feature-specific wrappers live in `tests/run-*`; relevant component documents describe
coverage. For example, `sh tests/run-wallpaper-ui.sh` covers wallpaper editing and stalled
load/save recovery, and `sh tests/run-audio.sh` uses private virtual audio devices.
The core Rust fixtures use zbus on a private D-Bus to exercise both power profile service names,
charge limit validation and readback, and passive portal ownership diagnostics.

The full check also runs `fixture rust-audio` on a private PipeWire and D-Bus
session. It measures the tone on the requested output, checks the default output
for leakage, and verifies cancellation and rejection of a missing output.
`sh tests/run-workspace-ui.sh` also uses the selected backend with private Hyprland sockets.
It disconnects only the Quickshell event stream, then checks workspace feedback, dispatch,
preview updates and removal, idle request counts, and backend reconnection.
X11 tests need Xvfb. Do not count an unavailable prerequisite or skipped suite as a pass.
Start Xvfb on an explicitly selected, unused high-numbered display, as the scaling
and tray fixtures do. Never use `-displayfd` alone: probing from `:0` can replace
a live Xwayland filesystem socket when its abstract socket is disabled, then
remove that socket on exit. A private D-Bus session does not isolate X11 sockets.
The mandatory entry point below retains logs and reports every required suite.
Run the optional real Wine tray fixture with an unpacked Wine or Proton distribution,
Quickshell and sibling bridge and backend binaries. It builds the test app with
Wine headers and import libraries or MinGW-w64 GCC. Two icons must receive
distinct activation callbacks and matching native menu loops. The private watcher
starts after docking to exercise XEmbed even on Wine builds with native SNI.
The app, prefix, watcher and backend stay alive through five bridge generations.
Alternate SIGTERM and SIGKILL to exercise teardown and XFixes recovery. Each
generation checks both callbacks, cursor anchors, actual menu item bounds,
removal and rejection of stale identities. Xvfb has no window manager here.
Also repeat on XWayland with the same Wine processes, checking for unexpected
WM_STATE withdrawal on redock and comparing menu and click coordinates.

```sh
scripts/vela-tools wine-tray --wine-root /path/to/wine --bridge /path/to/vela-tray-bridge
```

## Package and lifecycle checks

```sh
scripts/vela-tools fixture package-payload
scripts/vela-tools fixture installation
scripts/vela-tools fixture package-smoke
lua tests/desktop-config.lua
lua tests/window-placement.lua
lua tests/workspace-cycle.lua
```

The package smoke stages the core-only runtime tree (without SDDM, lock or idle
templates). The package unit tests separately stage all split packages, verify
non-overlapping ownership and exercise every optional-template combination.
The package smoke uses the actual runtime source tree and loads it with default
solid color, image wallpaper and particles. By default it stages the explicitly selected/resolved main backend (the tray bridge remains inert):
it tests QML payload completeness and action loading, not a fresh backend build. To smoke an actual package,
pass its extracted root to `scripts/vela-tools fixture package-smoke /path/to/extracted-root`.
The packaging tests evaluate the staged Hyprland loader with private overrides and a fake
compositor API. Installation tests use disposable directories and `--no-service`.

For install/setup changes, also run `scripts/vela-tools fixture setup-lifecycle` and the
[split-package lifecycle check](packaging.md), supplying all six built archives. Never use the current desktop as a disposable
installation fixture. Private configuration must survive upgrade/removal.

## Live acceptance

Mocked QML, private buses and virtual hardware do not establish real clipboard paste,
notification/tray interaction, audio playback, portal behavior, or monitor recovery.
Use the [acceptance matrix](acceptance.md) and the focused feature document to record these
separately. Check only affected behavior on the real session.

Display switching, networking, lock/power actions and service restarts can disrupt the
session. Do not exercise them to validate unrelated work. Inspect a live service's cgroup
before stopping it; applications may share its lifetime.

## Mandatory validation entry point

```sh
scripts/vela-tools check fast
scripts/vela-tools check full
scripts/vela-tools check package
```

Before starting builds or fixtures, each mode reports missing executable
prerequisites together. Install Xvfb with `sudo pacman -S xorg-server-xvfb`
on Arch/CachyOS. This is a test dependency; it does not change the desktop session.

Each run prints its retained log directory and writes a per-suite `results.json`; choose a
stable directory with `--logs /path/to/evidence`. Every subprocess has a deadline and its
process group is cleaned up. Failures do not hide later suite results. Private UI buses use
`tests/private-session.conf`, which has no host service activation directories; portal/GVfs
processes cannot race fixture cleanup or create incidental FUSE mounts. The combined UI
wrapper has a 75-second default deadline (normal runs take about 40 seconds). Missing tools, failed
builds and skipped Qt tests make the run fail. The explicit
`tests/validation-manifest.json` inventories QML and Lua coverage. Rust fixtures are selected by the validation runner. All modes reject
missing, stale or duplicate entries before running suites; review it when adding/removing tests.
`fast` uses the explicitly selected or resolved backend. `full` builds
the Rust backend and tests only its fresh backend, then runs the UI fixture, navigation,
production-adapter and private service fixtures, including Xvfb. `package` builds release
executables, stages those exact binaries in the real manifest payload and smokes all three
wallpaper modes, alongside disposable installation/setup checks. This is not host pacman
installation or real hardware acceptance.

Full/package runs require a working Rust toolchain and Xvfb on PATH. Record the compiler
and artifact identities; an isolated replacement toolchain does not establish host-package
health. Build logs and extracted tools belong outside Git.

GitHub Actions runs the same build in an Arch container on a GitHub-hosted runner
for pull requests, pushes to main or version tags, and manual runs. The build job
has read-only repository access and retains validation logs. Successful main,
manual and tag runs also retain the validated packages. A successful tag push
hands those packages to a separate job that creates and fills the GitHub release
draft.

Release CI runs `full` in its disposable builder before creating packages, then
retains the recipe's checks against the release executables and disposable pacman
lifecycle checks. `build-validation/full/results.json` and suite logs are uploaded
with the combined build log as the separate `validation-logs` artifact, even after
a failure. Cargo outputs are excluded. A failed full suite prevents package
creation and publication; CI never activates the installed desktop.

## Reviewed QML lint exceptions

`scripts/vela-tools lint` lints every production QML file and compares exact warning messages,
source lines and counts with `tests/qml-lint-baseline.json`. New warnings and resolved stale
exceptions both fail. Errors cannot be recorded. To deliberately update, run
`scripts/vela-tools lint --record` and review the diff.

The reviewed Qt 6.12.1 / Quickshell 0.3.2 baseline retains exact metadata exceptions:
PanelWindow construction and margins, cross-module ShellScreen properties, BluetoothAdapter,
UntypedObjectModel.values, the environment map, and the Quickshell.Hyprland import and
its singleton references. Installed .qmltypes declare the screen and margin fields and
the Hyprland IPC singleton. Isolated composition and workspace fixtures exercise runtime
loading. Remaining dynamic delegate accesses retain focused coverage. No warning category
is globally disabled. Re-review the baseline when upgrading Qt/Quickshell.



## Compatibility and private configuration

[Legacy test files](../tests/fixtures/legacy/README.md) come from the former Python
writer and run through Rust restore, checkpoint export and recovery entry points.

Runtime protocol tests reject unsupported APIs. Placement compatibility and native
workspace cycling use isolated Lua fixtures. Optional lock templates are static;
disposable setup/installation checks verify private configuration is preserved.

## UI polish and responsiveness

`sh tests/run-polish-ui.sh` checks Shortcuts navigation, app-menu keyboard access, diagnostics
allowlisting, maximum text size, and reduced-motion closing. It records cold/warm
rendered-open latency and separate first-query and warm-query search p95 for 2,000
synthetic apps.
Timing results include fixture polling/render synchronization, use software rendering, and
are not real compositor input-latency guarantees. Run timing measurements without competing
build/test workloads. The full check includes the fixture.

`scripts/vela-tools benchmark-wallpaper --seconds 5 --output /tmp/vela-wallpaper.json`
records private software-renderer CPU/PSS and update intervals. Use the recorded actual
surface sizes rather than assuming the requested resolution was honored. Real GPU cost,
fullscreen throttling, battery impact and physical monitor behavior require separate live
measurement before adding a power/fullscreen policy.


## Performance regression budgets

Run `scripts/vela-tools benchmark-performance --output /tmp/vela-performance.json` with
no concurrent builds or benchmarks. It measures both particle styles at all densities,
one/two surfaces and paused state, plus rendered launcher opening, search and repeated
page/image/particle memory cycles. The JSON records failures and private log paths.
Budgets in `tests/performance-budgets.json` are calibrated fixture limits, not promises
for arbitrary hardware. See [Performance](performance.md) for live measurement boundaries.
`sh tests/run-wallpaper-activity.sh` injects lock, inactive-session and per-output fullscreen
transitions without using real locking or display actions. Runtime migration tests exercise
the new logind observer on a private bus, including zero idle polling and repeated release.


## Evidence format

`results.json` is a versioned object (`schema_version: 1`), with `suites` containing
per-suite command, exit code and duration. `provenance` records the starting Git revision,
dirty-tree flag, UTC start time, mode and Rust/Cargo/Quickshell/Qt/Lua versions.
Unavailable version or Git information is `null`, not a successful check.
`backend` records the selected executable path and SHA-256; before a full/package build
exists its hash is `null`. Logs and this machine-specific evidence stay outside Git.

The fast and full checks run the launcher binding lifetime test in isolation.
Use [focused benchmarks](performance.md#focused-benchmarks) for timing, search
memory, icon filesystem and preview inventory workloads.

The backend supervisor fixture also injects subsystem readiness, failures, reconnection,
operation completion/cancellation/destruction and sensitive payloads into the production
QML adapter. It verifies diagnostics without subscribing to host services.
It also exercises byte limits, reentrant rejection, request and response
pagination, and discarded stale icon results. The private runtime fixture
resolves a 4,096-name Unicode catalogue through the actual backend.


## SDDM login

See [login validation](login.md#validation-and-remaining-acceptance) for the isolated
migration and QML tests, real greeter preview and next-boot acceptance boundary.

## Optional email checks

Run in private scratch storage from the checkout. The integration test uses
OpenSSL, jq, gnome-keyring-daemon and a private session bus without activation.
The generated certificate is trusted only by the test processes. No external
provider or existing login is needed. The GUI fixture uses Cage with headless
wlroots, the production launcher and synthetic worker events. It exercises
the bell, grouped history, seen state, privacy, retention, dismissal and mail
counts independently. The private notification integration test also checks
replacement, hover expiry, transient exclusion and shell reload.

```sh
~/.local/bin/codex-build-tmp env PROFILE_FLAG=--release bash tests/run-email.sh
~/.local/bin/codex-build-tmp bash -ec '
  export CARGO_TARGET_DIR="$TMPDIR/build"
  cargo build --locked --manifest-path backend/Cargo.toml
  cargo build --locked --manifest-path tools/Cargo.toml
  export VELA_TEST_BACKEND="$CARGO_TARGET_DIR/debug/vela-backend"
  export VELA_TEST_TOOLS="$CARGO_TARGET_DIR/debug/vela-tools"
  bash tests/run-email-ui.sh
'
```

Pass an existing destination directory to the UI wrapper to export screenshots.
The mock reports Linux process CPU ticks, RSS, PSS and IMAP command deltas for
a quiet interval, then checks shutdown. These exclude compositor and keyring
costs. Verify real provider policies, suspend, mixed-DPI outputs and browser
launch separately in a consenting test session.
