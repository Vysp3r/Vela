# Working on Vela

Vela is a Quickshell desktop shell for Hyprland. Read [README.md](README.md) first, then only the relevant documents in [docs/](docs/README.md).

## Core rules

- Treat this checkout as the canonical source. Inspect `~/.config/quickshell/vela` before editing: a development link allows automatic live reload. For an installed-package desktop, keep the link at `/usr/share/quickshell/vela`; build in the development container and export artifacts explicitly. Never install or switch the live desktop as a build side effect.
- Preserve existing functionality and IPC targets (`launcher`, `media`, `notifications`). Use `vela` for configuration/service names and new project-specific identifiers.
- Keep GNOME HIG / libadwaita-inspired restraint: centralized tokens, clear hierarchy, restrained motion, and no heavy glass/blur effects. See [UI guidance](docs/ui.md).
- Prefer native reactive Quickshell APIs. Check installed `.qmltypes` before relying on an API; the development baseline is Quickshell 0.3.1.
- Prefer Rust from the outset for new runtime services, system integrations, persistent workers, and performance-sensitive processing. Extend the existing Rust backend when lifetimes fit; keep UI and native Quickshell adapters in QML. Build, development, packaging and validation use Rust and Bash, with QML and Lua for their respective tests. Keep Python out of Vela tooling. See [service implementation guidance](docs/architecture.md#service-implementation-language).
- Classify every desktop change as shared behavior/default or private choice/hardware data. Put reusable fixes (including app compatibility and hardware integration code) in Vela; keep selected policies, device values and deliberate exceptions private. Do not grow a second complete personal desktop implementation. See [desktop migration](docs/desktop-migration.md).
- Keep state, filtering, and system interaction in their existing services. Avoid shell polling and duplicated configuration.
- Preserve unrelated user changes. Do not overwrite personal Hyprland, UWSM, portal, monitor, theme, or application settings as a side effect of shell work.
- Do not restart/stop a live shell service without inspecting its cgroup for applications. Do not exercise lock, power, network disconnect, or display switching just to validate unrelated changes.
- Keep preferences, local backups, credentials, runtime state, and machine logs out of Git. Do not publish or choose a license without the user's direction.

## Before finishing

Commit completed, validated work in focused local Git commits with clear messages so changes have a useful history and can be reverted. Review the staged diff, include relevant tests and documentation, and leave unrelated user changes uncommitted. Never commit private/runtime data or push/publish without explicit authorization.

Run checks appropriate to the change from [testing](docs/testing.md). For installation changes, run the disposable lifecycle tests. Explain what changed, what was actually validated, and any live-session checks that remain. Static checks and isolated harnesses do not establish that real Wayland, D-Bus, tray menus, or hardware actions work.

Update the relevant focused document when behavior, dependencies, or workflows change. Keep implementation contracts in `docs/` and current user guides in the GitHub wiki. Delete obsolete documents; use Git history for earlier plans and results. Keep this file concise.
