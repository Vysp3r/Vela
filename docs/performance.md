# Performance

The shared shell prioritizes idle behavior and bounded work. Wallpaper preferences,
monitor policies and devices remain private. Performance work does not change those
choices, stop applications, or exercise lock/power/display actions.

## Repeatable measurements

Run without competing builds or tests:

```sh
scripts/vela-tools benchmark-performance --output /tmp/vela-performance.json
```

The runner measures both particle styles, sparse/balanced/dense densities, one/two
surfaces and paused animation. It also runs cold/warm launcher opening, first and
subsequent queries against 2,000 apps, and five navigation/unload cycles including a 4K
image preview and dense particles. The desktop image case uses the production
WallpaperImage component with a shared 4K source on two outputs. Decoding starts
at the fixture's existing surface size sample, after Cage has configured its
floating windows. This avoids a second decode at a transient requested size.
Raw logs and process data stay in `/tmp`.

`tests/performance-budgets.json` defines the private software-renderer limits:

| Workload | Limit |
| --- | --- |
| Animated wallpaper, up to two dense surfaces | 6% of one logical CPU |
| Paused wallpaper | 0.5% of one CPU |
| Wallpaper fixture PSS | 160 MiB |
| Particle update interval p95 | 70 ms |
| Rendered launcher opening, including transition and test synchronization | 500 ms |
| First-query and warm-query search p95, each | 50 ms |
| Closed UI PSS/private-dirty growth after warmup | 16 MiB |

These are development-host regression limits. Actual surface dimensions are recorded;
Cage may constrain them. They are not GPU-time, power or physical input-latency budgets.
A failure requires investigation, not automatically increasing the threshold.

## Implementation constraints

Particles cache origins, scaled motion coefficients and fade distances when the
surface size or options change. Each animation step updates visual properties in
one pass, with one remainder per axis. Resizing also refreshes paused particles.
Motion pauses for confirmed session lock/inactivity and fullscreen coverage on the
matching output, without replaying hidden time. Missing observer state falls back
to normal animation and reconnects; the observer is released when not needed.
Image previews do not populate Qt's shared image cache.
Desktop wallpaper surfaces allow Qt to share an image when multiple outputs use
the same path and decode parameters. For centered PNGs on unscaled outputs, the
wallpaper worker reads the image dimensions from the header and Qt retains only
the visible region when it is smaller than the image. Qt can still decode the
whole image before clipping. Other formats and high-DPI outputs use native
centering.

The audio adapter keeps the default output and input tracked for global feedback.
The visible Sound tab tracks the other nodes it displays. Hidden audio pages
release those node references, and grouping runs only in the Applications tab.

Application ranking keeps a sorted prefix of at most 40 matches before merging
Settings and shell actions. Equal scores/labels preserve model order. Focused tests
compare bounded ranking against a full-sort oracle. Literal scoring walks precomputed
fields directly and skips name-token matching for single-word queries already
checked against the full names. The typo pass runs only when at least one word
can use edit-distance matching and stops as soon as a word needs more than one edit.
Ranking allocates result objects only for candidates that pass the cutoff.
Repeat the search microbenchmark
without concurrent workloads:

```sh
QT_QPA_PLATFORM=offscreen /usr/lib/qt6/bin/qmltestrunner -input tests/benchmark-search.qml
```

The launcher builds its normalized application index when an open launcher has a
nonempty query. It shares the index across successive queries and updates it as
desktop entries change. Closing the launcher or clearing the query releases the
index. Index construction reuses the lowercased display name when it matches the
entry name and splits name tokens once. The launcher fixture times the first
query after clearing the field and a subsequent edit that reuses the index.
The memory fixture keeps a query, changes synthetic desktop entries after
unloading and checks that the closed results and index stay empty.
Application icon fallbacks load when the main icon is unavailable and the icon is
visible. Default icon-theme startup uses Qt's lookups. When desktop entries change,
Vela resolves only names that Qt misses, including icons from newly installed apps.
When a theme is applied or already configured, Vela resolves icon overrides for
the catalog and refreshes them as desktop entries change. Workspace previews keep
one backend read subscription while a switcher is visible, with unchanged geometry
returned as a revision.
Current fixture coverage and remaining live checks are tracked in [acceptance](acceptance.md).

Manual Light, Dark and OLED modes leave the automatic-theme scheduling clock
disabled. Selecting Automatic enables the clock and reads the current time.

## Live acceptance

Read-only baseline sampling uses `scripts/vela-tools profile-process-tree PID --seconds 10`.
Inspect the descendants first: launched applications can share the shell cgroup/tree.
Use PSS rather than adding RSS values. A single high reading is not a memory-leak diagnosis.
For a controlled static, closed-shell workload, aim for at most 0.5% of one logical CPU;
compare post-warmup memory across repeated identical cycles rather than enforcing a
portable whole-shell RAM ceiling.

Measure actual GPU rendering, one/multiple outputs, visible/fullscreen wallpaper,
lock/unlock and DPMS off/wake separately. The installed native API has no reactive DPMS
property; compositor frame scheduling remains the power-off throttle. No polling or
stale DPMS snapshot gate is added. Mixed-output DPMS and physical wake behavior remain
unverified until a deliberate live acceptance session.

## Focused benchmarks

Run `bash tests/benchmark-launcher.sh` for isolated binding checks and 2,000/8,000
entry measurements. It instruments the launcher's real index and rank calls
in a temporary Qt test. Each query has five warmups and 40 clear/type/edit
cycles. First and warm wall times are median/p95 milliseconds. CPU ticks
(`getconf CLK_TCK` per second) include the intervening edit to “e”.
Memory pairs are PSS and private dirty in KiB from Linux smaps after warmup,
at the sampled peak and at the end. Use the same Qt build and repeat in fresh
processes. Pass `LauncherBindings::test_lifetime` for just the regression test.

Icon lookup preserves ranked directory and root order, drops duplicate and
unavailable paths before probing files and shares exact and fallback lookups
within a batch. A new catalogue refresh scans again. Repeat the sparse-theme
fixture with 128 names, three warmups and 20 timed samples per hit ratio:

```sh
VELA_ICON_BENCH=1 cargo test --locked --manifest-path backend/Cargo.toml --bin vela-backend sparse_theme_workloads -- --nocapture
```

Measure preview model retention in the development container with a private
home, no compositor and Linux process memory access enabled for the test only.

```sh
base=$(mktemp -d)
cp -r services "$base/"
cp tests/benchmark-previews.qml "$base/shell.qml"
for count in 32 256 1000; do
    sandbox=$(mktemp -d)
    env -u HYPRLAND_INSTANCE_SIGNATURE HOME="$sandbox" XDG_RUNTIME_DIR="$sandbox" \
        QT_QPA_PLATFORM=offscreen QML_XHR_ALLOW_FILE_READ=1 VELA_PREVIEW_COUNT="$count" \
        timeout 10 qs -p "$base/shell.qml"
done
```

The probe creates and drops 25 independent inventories without forcing
collection. Compare PSS/private-dirty KiB before, with the model held and
after deferred destruction. Rebuild median/p95 exclude five warmups, IPC
and rendering. The production cache retains the last successful inventory
and revision while hidden. The workspace UI test separately checks owner
counts, delayed replies, disconnects and the hidden request count.
