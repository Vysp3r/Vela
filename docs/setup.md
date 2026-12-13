# Optional setup and ownership

Vela shows **Welcome to Vela** the first time the shell runs for a user without
previous setup history. It records that the welcome was shown independently of
setup completion. Reloading, restarting, or signing in again does not repeat
the prompt. `vela-backend setup-welcome` uses the same state file and lock as guided
setup. The welcome opens in a resizable window. Selecting Start setup invokes the
Rust transaction worker.

**Settings → About → Desktop setup** reopens the welcome. Contextual
**Review setup** buttons open their relevant step directly. Opening setup
dismisses the launcher so that keyboard input goes to the wizard. Launcher open
requests are ignored while the wizard is visible.
Shared capability state belongs to
`IntegrationService`; `SetupService` sends reviewed requests to `vela-backend setup`.
The Rust worker reads existing setup state and recovery journals.
Opening setup preserves review, skipped-step and recovery records without marking
setup complete. File work remains separate from verified operation.

`scripts/vela-tools fixture setup-lifecycle` checks that welcome is offered once across
separate launches and that showing it records no setup decisions. Use private
fixtures for transaction validation; host setup and login need separate acceptance.

## Walkthrough

1. **Welcome to Vela** introduces the launcher and explains what setup can change.
   **Start setup** begins the checks. **Open launcher** skips setup and shows the launcher.
2. Each feature is checked automatically. A short explanation describes what it does
   and what would change. File changes list every affected path as **Create** or
   **Update** before approval. No configuration or service changes happen during checks.
3. **Apply and continue** approves the displayed proposal and advances. **Later** leaves
   a proposed change for another time. Steps that need no changes use **Continue**;
   missing software also allows **Continue**, recording the feature as left for later.
   Setup does not install packages. **Back** returns to the previous feature.
4. **Technical details** groups the check result and its requirements. Proposed file
   changes and commands appear in separate, selectable monospace blocks when present.
   Failed checks offer a retry as the main action, with the option
   to leave the feature for later. Failed or stale proposals require a fresh check.
5. The summary groups features under **Changes saved**, **No changes needed**,
   and **Left for later**.
   **Finish setup** records the review and opens the launcher. **Undo
   setup changes** exposes recovery when backups exist; restoring files still requires
   a separate review and explicit approval.

The wizard keeps a centered, bounded content area even when tiled into a large window.
A symbolic icon and heading introduce each feature. The footer has Back, one primary
next action, and Later only when there is a proposed change or error. There is no
separate Review setup screen, duplicate Cancel review button or feature-settings jump
inside the walkthrough. Technical details stay collapsed when entering a feature.
Contextual setup notices appear only for missing software or required configuration,
not for available, idle or powered-off features.

The footer stays visible while long proposals scroll. Escape cancels a recovery review, otherwise
closes the window; it is disabled while a transaction is running. The window manager’s
close action also does not mark setup complete. Closing during a transaction does not
cancel the service worker. Review/recovery state remains in the setup service and
private transaction records.

## Steps

| Step | Selected setup and limits |
| --- | --- |
| Desktop defaults | Creates missing shared compositor, lock/idle, session-environment and portal files. Preserves existing private overrides. Greeter/system setup and full migration use the [desktop CLI](desktop-migration.md). |
| Login | Reuses the packaged Vela service when available. Proposes the startup and named Quickshell config links if absent. Uses graphical-session.target under an existing UWSM login. Refuses conflicting shell startup entries. Apps continue to launch through `uwsm app -t service`. |
| Launcher | Recognizes existing Vela bindings and the shared desktop loader. Otherwise previews a small Vela-owned Lua/conf include and an appended include in the existing Hyprland entry file. Ambiguous key conflicts require manual resolution. Preserves monitor, Steam and display-profile settings. |
| Lock | Preserves existing Hyprlock configuration. Renders the shared Vela lock-screen template only when absent. Adds or adjusts understood Hypridle locking directives and an automatic-lock listener only when needed, preserving comments and other listeners. A fresh idle file uses the shared five-minute lock and ten-minute display-blanking defaults. Custom sleep hooks/includes require manual review. Enables the vendor Hypridle unit for next login only when no existing startup is detected. Never locks or suspends for checking. |
| Audio | Detects conflicting audio servers; offers PipeWire sockets and WirePlumber startup links only when needed. No immediate restart, routing or volume change. |
| Network / Bluetooth | May explicitly enable the relevant system service for a future boot using a narrowly scoped Polkit action. No `--now`, radio power changes or connection changes. Already enabled services require no elevation. |
| Portals | Detects the portal executable on PATH or in its package-managed library directory. Creates a Hyprland-scoped preference file only if absent and preserves existing selections. |
| Night Light | Checks installed command support and competing configuration/processes. Choose Manual or Scheduled in Settings → Night Light. The Hyprsunset 0.4.0 workaround uses a private config passed only to Vela’s Hyprsunset process. |
| Brightness | Reuses vendor ddcutil/i2c-tools module-load and udev rules. Can explicitly load `i2c-dev` with Polkit when needed; never creates duplicate rules, adds groups or broad permissions. DDC/CI may need enabling in the monitor menu. Exact DRM/AUX mapping and readback remain in BrightnessService. |

System actions require an existing working Polkit authentication agent. Vela setup itself
must never run as root. The wizard does not install packages, configure a display manager,
convert a non-UWSM login, change monitor layouts, apply XWayland policy, or replace personal
Steam launch actions. Host-wide policies remain outside this workflow.

## Review, consent and recovery

Entering a feature automatically prepares an exact proposal, including file diffs,
affected paths, commands and a plain-language consequence. This does not apply it.
**Apply and continue** submits the preview token and digest; changed proposals,
changed input files, symlink boundaries and replayed transactions are refused.
Read-only steps use **Continue**, recording a review without claiming completed work
or verified hardware. Check again discards a stale preview.

Transactions are serialized with an advisory lock in `$XDG_STATE_HOME/vela/setup`. Each has
a journal (paths, hashes, step and action states), separate before/after files, and a random
identifier. Directories are private and snapshots/journals are 0600. Original modes are
preserved. Writes use same-directory temporary files and atomic replacement. The journal
records intent before a mutation, allowing recovery after interruption. Personal config
contents are not placed in diagnostic output or the journal; exact previews and backup
files are private and may contain personal configuration. Do not publish them.

**Undo setup changes → Review saved changes** shows the reverse changes; **Restore files** restores original bytes or removes newly created files only if their
current contents still match the applied proposal. Subsequent customization is preserved
by refusing automatic recovery. Keep the transaction directory for manual recovery when a
conflict needs review. A partially completed privileged command is not guessed or reversed:
review the command list and system service state. File recovery does not undo system service
enabling or unload a module. No service is stopped as recovery. Run Check again afterward.

These are per-file atomic transactions, not filesystem-wide atomic commits. Noncooperating
external writers can race the final checks; do not edit the same files during Apply. System
commands can finish even if their caller is interrupted; failures remain incomplete and
require a fresh check. Setup never automatically repeats a partially applied transaction.

## Storage migration

Preferences now live at `$XDG_CONFIG_HOME/vela/preferences.json`. On first access, when this
file is absent, Vela validates and copies the old checkout `preferences.json`, preserving
unknown keys and original bytes in a private hash-named backup under
`$XDG_STATE_HOME/vela/migration`. The old file is retained. An existing destination wins;
invalid legacy JSON or symlink destinations require repair rather than silent replacement.
Future saves retain unknown preference keys.

Package migration also checks the named Quickshell config link and a checkout recorded in
the existing installation manifest. If neither remains, copy the old preferences to the XDG
destination before launching the package. Vela does not scan arbitrary home directories. Do not delete the old
checkout/installation state until its installer has restored any backed-up links.

Development builds publish executables to `$XDG_DATA_HOME/vela/development/<checkout-hash>`
and Cargo targets to `$XDG_CACHE_HOME/vela/build`. They link the verified executables into the
checkout’s `.local/bin` directory. Rebuild existing development checkouts after updating
to create these links. The packaged runtime uses the same relative entry points, linked to
`/usr/lib/vela/vela-backend` and `/usr/lib/vela/vela-tray-bridge`. The Rust backend
initializes and migrates preferences for both the shell and the development installer. Existing rollback
and temporary inhibitor resources remain in runtime storage; notification content remains
memory-only. No credentials or notification content belong in setup state.

## Session diagnostics

`IntegrationService` reads bounded observations from `vela-backend integration-diagnostics`.
Setup calls the same Rust snapshot and retains its own transaction checks. Observations include
current-user authentication-agent processes (including duplicates), desktop/document
portal bus ownership, the document mount and existing lock configuration.

Diagnostics do not register an agent, activate portals, start locking or change startup
ownership. A process or bus owner is evidence of presence, not working authentication,
file access, capture or lock behavior. Idle portals may activate only when requested.
Reviewed setup transactions use the safeguards above; full desktop migration and
checkpoint recovery use the separate [desktop CLI](desktop-migration.md).

## Optional integration packages

Core Vela works without the SDDM, Hyprlock and Hypridle config packages. Desktop
defaults lists missing optional integrations and skips their templates. The locking
step requires Hyprlock/Hypridle tools and, only when the corresponding user config
is absent, `vela-hyprlock-config`/`vela-hypridle-config`. It reports missing package
names before preview rather than failing while reading an absent template.
Existing custom hooks retain their manual-review rules. Missing Hyprsunset is
reported by Night Light; install it separately or use the `vela-desktop` metapackage.
Vela tracks newly installed stock lock and idle files for [refresh at the next UWSM
login](desktop-migration.md#optional-packaged-defaults).

Previewed optional source templates are fingerprinted; removing or changing them
before Apply invalidates the proposal. Apply also rechecks software prerequisites.
Configuration and service activation still require explicit review. No package
install hook activates a locker, idle daemon or display manager. Without a working
locker, explicit sleep continues to fail closed when logind cannot confirm locking.
