use super::{Context, Result, STORAGE, ensure_no_symlink, fingerprint, read_json, read_text};
use crate::{diagnostics, runtime};
use regex::Regex;
use serde_json::{Value, json};
use std::{
    collections::{BTreeMap, BTreeSet},
    fs,
    path::{Path, PathBuf},
    sync::LazyLock,
};

const HYPRLOCK: &str = "integrations/shared-theme/templates/hyprlock.conf";
const HYPRIDLE: &str = "integrations/desktop/hypridle.conf";
const PORTALS: &str = "integrations/desktop/portals.conf";
const UNIT_ROOT: &str = "usr/lib/systemd/user";
const PORTAL_CONFIG: &str = "xdg-desktop-portal/hyprland-portals.conf";
const DAEMON_RELOAD: &[&str] = &["systemctl", "--user", "daemon-reload"];

pub enum Change {
    Write(String),
    Link(PathBuf),
}
#[derive(Default)]
pub struct Changes {
    pub files: Vec<(PathBuf, Change)>,
    pub commands: Vec<Vec<String>>,
    pub watched: BTreeSet<PathBuf>,
}
impl Changes {
    fn write(&mut self, ctx: &Context, path: PathBuf, content: String) -> Result<()> {
        ensure_no_symlink(&path, &ctx.config)?;
        if !exists(&path) || read_text(&path)? != content {
            self.files.push((path, Change::Write(content)));
        }
        Ok(())
    }
    fn link(&mut self, ctx: &Context, path: PathBuf, target: PathBuf) -> Result<()> {
        ensure_no_symlink(&path, &ctx.config)?;
        self.files.push((path, Change::Link(target)));
        Ok(())
    }
    fn command(&mut self, args: &[&str]) {
        self.commands
            .push(args.iter().map(|arg| arg.to_string()).collect());
    }
}

pub fn known_step(key: &str) -> bool {
    STEPS.iter().any(|(step, _, _)| *step == key)
}
fn requirements(key: &str) -> &'static [&'static str] {
    match key {
        "desktop" => &["Hyprland"],
        "startup" => &["qs", "uwsm", "systemctl"],
        "bindings" => &["hyprctl"],
        "locking" => &["hyprlock", "hypridle"],
        "audio" => &["wpctl", "pactl"],
        "network" => &["nmcli"],
        "bluetooth" => &["bluetoothctl"],
        "permissions" => &["xdg-desktop-portal"],
        "night" => &["hyprsunset"],
        "brightness" => &["brightnessctl", "ddcutil"],
        _ => &[],
    }
}
fn integrations(ctx: &Context) -> [(&'static str, bool); 3] {
    [
        ("vela-hypridle-config", ctx.root.join(HYPRIDLE).is_file()),
        ("vela-hyprlock-config", ctx.root.join(HYPRLOCK).is_file()),
        (
            "vela-sddm-config",
            ["10-vela.conf", "vela/Main.qml", "vela/metadata.desktop"]
                .iter()
                .all(|name| {
                    ctx.root
                        .join("integrations/desktop/sddm")
                        .join(name)
                        .is_file()
                }),
        ),
    ]
}
pub fn missing(ctx: &Context, key: &str) -> Result<Vec<&'static str>> {
    if !known_step(key) {
        return Err("Unknown setup step.");
    }
    let mut missing: Vec<_> = requirements(key)
        .iter()
        .copied()
        .filter(|&tool| {
            if tool == "xdg-desktop-portal" {
                !diagnostics::portal_installed()
            } else {
                !runtime::installed(tool)
            }
        })
        .collect();
    if key == "locking" {
        let available = integrations(ctx);
        for (relative, package) in [
            ("hypr/hyprlock.conf", "vela-hyprlock-config"),
            ("hypr/hypridle.conf", "vela-hypridle-config"),
        ] {
            if !ctx.config.join(relative).is_file() && !available.contains(&(package, true)) {
                missing.push(package);
            }
        }
    }
    Ok(missing)
}

fn exists(path: &Path) -> bool {
    path.exists() || path.is_symlink()
}

fn inspect(path: &Path) -> Result<String> {
    if !path.exists() {
        return Ok(String::new());
    }
    String::from_utf8(runtime::read(path)?).map_err(|_| "A configuration file is not valid UTF-8.")
}
fn inventory(folder: &Path) -> Result<Vec<fs::DirEntry>> {
    match fs::read_dir(folder) {
        Ok(entries) => {
            let entries = entries
                .take(4097)
                .collect::<io::Result<Vec<_>>>()
                .map_err(|_| STORAGE)?;
            if entries.len() > 4096 {
                return Err("Too many configuration entries to inspect safely.");
            }
            Ok(entries)
        }
        Err(error) if error.kind() == std::io::ErrorKind::NotFound => Ok(Vec::new()),
        Err(_) => Err(STORAGE),
    }
}
use std::io;
fn binding_files(ctx: &Context) -> Result<BTreeMap<PathBuf, String>> {
    let mut folders = vec![ctx.config.join("hypr")];
    let mut files = BTreeMap::new();
    let mut count = 0;
    let mut bytes = 0;
    while let Some(folder) = folders.pop() {
        for entry in inventory(&folder)? {
            count += 1;
            if count > 4096 {
                return Err("Too many compositor files to inspect safely.");
            }
            let path = entry.path();
            if entry.file_type().map_err(|_| STORAGE)?.is_dir() {
                folders.push(path);
            } else if matches!(
                path.extension().and_then(|ext| ext.to_str()),
                Some("lua" | "conf")
            ) && path.is_file()
            {
                let contents = inspect(&path)?;
                bytes += contents.len();
                if bytes > 4 * crate::protocol::LIMIT {
                    return Err("Compositor configuration is too large to inspect safely.");
                }
                files.insert(path, contents);
            }
        }
    }
    for name in ["bindings.lua", "bindings.conf"] {
        let path = ctx.config.join("vela").join(name);
        if path.is_file()
            && files
                .values()
                .any(|text| text.contains(path.to_str().unwrap_or("")))
        {
            files.insert(path.clone(), inspect(&path)?);
        }
    }
    Ok(files)
}
fn has_launcher_binding(ctx: &Context, files: &BTreeMap<PathBuf, String>) -> bool {
    let entry = ctx.config.join("hypr/hyprland.lua");
    files.iter().any(|(path, text)| {
        (text.contains("ipc call launcher") && text.contains("vela"))
            || (path == &entry
                && text.contains(
                    "VELA_DESKTOP = dofile(source .. \"/integrations/hyprland/desktop.lua\")",
                ))
    })
}

pub async fn status(ctx: &Context) -> Result<Value> {
    let saved = ctx.state()?;
    let raw = diagnostics::snapshot().await;
    let mut rows = Vec::new();
    for (key, title, description) in STEPS {
        let mut row = raw["rows"].as_array().into_iter().flatten().find(|row| row["key"] == key).cloned()
            .unwrap_or_else(|| json!({"key":key,"status":"Needs configuration","detail":description,"requirements":requirements(key).join(" · ")}));
        row["name"] = json!(title);
        row["explanation"] = json!(description);
        let missing = missing(ctx, key)?;
        if !missing.is_empty() {
            row["status"] = json!("Missing software");
            row["detail"] = json!(format!(
                "Missing: {}. Install the required packages, then check again.",
                missing.join(", ")
            ));
        } else if match key {
            "startup" => ctx
                .config
                .join("systemd/user/graphical-session.target.wants/vela.service")
                .exists(),
            "bindings" => has_launcher_binding(ctx, &binding_files(ctx)?),
            "locking" => {
                diagnostics::lock_configured(&read_text(&ctx.config.join("hypr/hypridle.conf"))?)
            }
            _ => false,
        } {
            row["status"] = json!("Configured; unverified");
        }
        if key == "desktop" && missing.is_empty() {
            let absent: Vec<_> = integrations(ctx)
                .iter()
                .filter_map(|(name, present)| (!present).then_some(*name))
                .collect();
            if !absent.is_empty() {
                row["detail"] = json!(format!(
                    "{description} Optional integrations not installed: {}. Their defaults are skipped.",
                    absent.join(", ")
                ));
            }
        }
        row["decision"] = json!(saved["steps"][key].as_str().unwrap_or("pending"));
        rows.push(row);
    }
    let complete = rows.iter().all(|row| row["status"] == "Verified operation");
    Ok(
        json!({"rows":rows,"reviewed":saved["reviewed"],"complete":complete,"recovery":ctx.recovery(),"error":""}),
    )
}

fn defaults(ctx: &Context, changes: &mut Changes) -> Result<()> {
    let ledger = read_json(
        &ctx.state
            .with_file_name("desktop-backups")
            .join("managed.json"),
    )?
    .unwrap_or_else(|| json!({}));
    let lock = runtime::installed("hyprlock") && ctx.root.join(HYPRLOCK).is_file();
    let idle = lock && runtime::installed("hypridle") && ctx.root.join(HYPRIDLE).is_file();
    for (relative, template, enabled) in [
        (
            "hypr/hyprland.lua",
            "integrations/desktop/hyprland.lua",
            true,
        ),
        ("hypr/hyprlock.conf", HYPRLOCK, lock),
        ("hypr/hypridle.conf", HYPRIDLE, idle),
        ("uwsm/env", "integrations/desktop/uwsm-loader", true),
        (PORTAL_CONFIG, PORTALS, true),
    ] {
        if !enabled {
            continue;
        }
        let path = ctx.config.join(relative);
        let template = ctx.root.join(template);
        changes.watched.insert(template.clone());
        if relative == "hypr/hyprland.lua" {
            let legacy = ctx.config.join("hypr/hyprland.conf");
            changes.watched.insert(legacy.clone());
            if exists(&legacy) && !exists(&path) {
                continue;
            }
        }
        let stamp = fingerprint(&path)?;
        let known = &ledger[format!("config/{relative}")];
        if stamp != "absent"
            && !known["blob"]
                .as_str()
                .zip(known["mode"].as_u64())
                .is_some_and(|(digest, mode)| stamp == format!("{digest}:0o{mode:o}"))
        {
            continue;
        }
        changes.watched.insert(path.clone());
        changes.write(ctx, path, read_required(&template)?)?;
    }
    Ok(())
}
fn read_required(path: &Path) -> Result<String> {
    if !path.is_file() {
        return Err("A required setup template is missing.");
    }
    read_text(path)
}
fn command_start(line: &str) -> bool {
    !line.trim_start().starts_with(['#']) && !line.trim_start().starts_with("--")
}
fn regex(expression: &str) -> Regex {
    Regex::new(expression).expect("valid built-in setup pattern")
}

async fn enabled(name: &str, user: bool) -> bool {
    let args = if user {
        vec!["--user", "is-enabled", name]
    } else {
        vec!["is-enabled", name]
    };
    runtime::command("systemctl", &args, 5)
        .await
        .is_ok_and(|reply| {
            matches!(
                reply.trim(),
                "enabled" | "enabled-runtime" | "static" | "indirect" | "alias"
            )
        })
}

async fn startup(ctx: &Context, changes: &mut Changes) -> Result<()> {
    static SHELL: LazyLock<Regex> = LazyLock::new(|| regex(r"\b(qs|quickshell|noctalia|waybar)\b"));
    static START: LazyLock<Regex> =
        LazyLock::new(|| regex(r"(?:exec|exec_cmd).*?\b(?:qs|quickshell|noctalia|waybar)\b"));
    let mut folders = vec![ctx.config.join("autostart")];
    folders.extend(
        inventory(&ctx.config.join("systemd/user"))?
            .into_iter()
            .map(|p| p.path())
            .filter(|path| path.extension().is_some_and(|ext| ext == "wants")),
    );
    for folder in folders {
        for entry in inventory(&folder)? {
            let path = entry.path();
            if entry.file_name() != "vela.service"
                && SHELL.is_match(&inspect(&path)?.to_lowercase())
            {
                return Err(
                    "Another shell startup entry exists. Disable it yourself before enabling Vela. Its files will not be replaced.",
                );
            }
            changes.watched.insert(path);
        }
    }
    for (path, text) in binding_files(ctx)? {
        changes.watched.insert(path);
        if text
            .lines()
            .filter(|line| command_start(line))
            .any(|line| START.is_match(line) && !line.contains("ipc call"))
        {
            return Err(
                "A compositor startup command may already launch a shell. Review it before adding the Vela service.",
            );
        }
    }
    let packaged = ctx.root == ctx.system("usr/share/quickshell/vela");
    let packaged_unit = ctx.system(&format!("{UNIT_ROOT}/vela.service"));
    let packaged = packaged && packaged_unit.is_file();
    if packaged {
        changes.watched.insert(packaged_unit.clone());
    }
    let mut unit = ctx.config.join("systemd/user/vela.service");
    if unit.exists() {
        if !inspect(&unit)?.contains("Vela desktop shell") {
            return Err("An existing vela.service needs manual review.");
        }
        changes.watched.insert(unit.clone());
    } else if packaged {
        unit = packaged_unit.clone();
    } else {
        let template = ctx.root.join("systemd/vela.service");
        changes.watched.insert(template.clone());
        changes.write(ctx, unit.clone(), read_required(&template)?)?;
    }
    let wants = ctx
        .config
        .join("systemd/user/graphical-session.target.wants/vela.service");
    if wants.is_symlink()
        && wants.canonicalize().is_ok_and(|path| {
            unit.canonicalize().is_ok_and(|unit| unit == path)
                || (packaged && path == packaged_unit)
        })
    {
        changes.watched.insert(wants);
    } else if exists(&wants) {
        return Err("An existing startup link needs manual review.");
    } else {
        changes.link(ctx, wants, unit)?;
    }
    if !changes.files.is_empty() {
        changes.command(DAEMON_RELOAD);
    }
    Ok(())
}

fn bindings(ctx: &Context, changes: &mut Changes) -> Result<()> {
    let files = binding_files(ctx)?;
    changes.watched.extend(files.keys().cloned());
    if has_launcher_binding(ctx, &files) {
        return Ok(());
    }
    let lua = ctx.config.join("hypr/hyprland.lua");
    let use_lua = lua.exists();
    let entry = if use_lua {
        lua
    } else {
        ctx.config.join("hypr/hyprland.conf")
    };
    if !entry.exists() {
        return Err(
            "No Hyprland entry file found. Start a Hyprland session and configure its entry file first.",
        );
    }
    static CONFLICT: LazyLock<Regex> =
        LazyLock::new(|| regex(r"SPACE|Space|XF86Audio(?:Play|Next|Prev)"));
    if files.values().any(|text| CONFLICT.is_match(text)) {
        return Err(
            "A proposed shortcut may already be assigned. Keep your binding or edit it manually.",
        );
    }
    let owned = ctx.config.join(if use_lua {
        "vela/bindings.lua"
    } else {
        "vela/bindings.conf"
    });
    if exists(&owned) {
        return Err("Vela binding file already exists. Review and include it manually.");
    }
    let path = owned
        .to_str()
        .filter(|path| !path.contains(['\n', '\r']))
        .ok_or(STORAGE)?;
    let mut text = if use_lua {
        "-- Vela launcher and media keys\nhl.bind(\"SUPER + Space\", hl.dsp.exec_cmd(\"qs -c vela ipc call launcher toggle\"))\n".to_owned()
    } else {
        "# Vela launcher and media keys\nbind = SUPER, SPACE, exec, qs -c vela ipc call launcher toggle\n".to_owned()
    };
    for (key, action) in [
        ("Play", "toggle"),
        ("Pause", "toggle"),
        ("Next", "next"),
        ("Prev", "previous"),
    ] {
        text.push_str(&if use_lua {
            format!("hl.bind(\"XF86Audio{key}\", hl.dsp.exec_cmd(\"qs -c vela ipc call media {action}\"), {{ locked = true }})\n")
        } else {
            format!("bindl = , XF86Audio{key}, exec, qs -c vela ipc call media {action}\n")
        });
    }
    let include = if use_lua {
        format!(
            "\n-- Vela shell integration\ndofile({})\n",
            serde_json::to_string(path).map_err(|_| STORAGE)?
        )
    } else {
        format!("\n# Vela shell integration\nsource = {path}\n")
    };
    changes.write(ctx, owned, text)?;
    let content = read_text(&entry)? + &include;
    changes.write(ctx, entry, content)
}

fn lock_update(text: &str) -> Result<String> {
    static SOURCE: LazyLock<Regex> = LazyLock::new(|| regex(r"(?m)^\s*source\s*="));
    static GENERAL: LazyLock<Regex> = LazyLock::new(|| regex(r"general\s*\{[^}]*\}"));
    static LOCK: LazyLock<Regex> =
        LazyLock::new(|| regex(r"on-timeout\s*=\s*(?:loginctl lock-session|[^\n]*hyprlock)"));
    let clean: String = text
        .lines()
        .map(|line| line.split('#').next().unwrap_or_default())
        .collect::<Vec<_>>()
        .join("\n");
    if SOURCE.is_match(&clean) {
        return Err("Included Hypridle configuration needs manual review.");
    }
    let blocks: Vec<_> = GENERAL
        .find_iter(text)
        .filter(|block| {
            command_start(
                text[..block.start()]
                    .rsplit('\n')
                    .next()
                    .unwrap_or_default(),
            )
        })
        .collect();
    let [block] = blocks.as_slice() else {
        return Err("Expected one Hypridle general block. Manual review is needed.");
    };
    let mut general = block.as_str().to_owned();
    for (key, value) in [
        ("lock_cmd", "pidof hyprlock || hyprlock"),
        ("before_sleep_cmd", "loginctl lock-session"),
        ("inhibit_sleep", "3"),
    ] {
        let pattern = regex(&format!(
            r"(?m)^([ \t]*{key}[ \t]*=[ \t]*)([^\n#]*)([^\n]*)$"
        ));
        let mut matches = pattern.captures_iter(&general);
        if let Some(found) = matches.next() {
            if matches.next().is_some() {
                return Err("Duplicate Hypridle directives need manual review.");
            }
            let old = found[2].trim();
            if key == "lock_cmd" && !old.contains("hyprlock") {
                return Err("An existing custom lock hook needs manual review.");
            }
            if key == "before_sleep_cmd" && old != value {
                return Err("An existing custom sleep hook needs manual review.");
            }
            if key == "inhibit_sleep" {
                let replacement = format!(
                    "{}{value}{}{}",
                    &found[1],
                    if found[3].is_empty() { "" } else { " " },
                    &found[3]
                );
                let range = found.get(0).ok_or(STORAGE)?.range();
                general.replace_range(range, &replacement);
            }
        } else {
            general.insert_str(general.len() - 1, &format!("    {key} = {value}\n"));
        }
    }
    let mut result = format!(
        "{}{}{}",
        &text[..block.start()],
        general,
        &text[block.end()..]
    );
    if !LOCK.is_match(&clean) {
        result.push_str("\n# Vela automatic locking\nlistener {\n    timeout = 300\n    on-timeout = loginctl lock-session\n}\n");
    }
    Ok(result)
}

async fn locking(ctx: &Context, changes: &mut Changes) -> Result<()> {
    let idle = ctx.config.join("hypr/hypridle.conf");
    let lock = ctx.config.join("hypr/hyprlock.conf");
    changes.watched.extend([idle.clone(), lock.clone()]);
    if !lock.exists() {
        let source = ctx.root.join(HYPRLOCK);
        changes.watched.insert(source.clone());
        changes.write(ctx, lock, read_required(&source)?)?;
    }
    if idle.exists() {
        let content = inspect(&idle)?;
        if !diagnostics::lock_configured(&content) {
            changes.write(ctx, idle, lock_update(&content)?)?;
        }
    } else {
        let source = ctx.root.join(HYPRIDLE);
        changes.watched.insert(source.clone());
        changes.write(ctx, idle, read_required(&source)?)?;
    }
    let unit = ctx.system(&format!("{UNIT_ROOT}/hypridle.service"));
    let wants = ctx
        .config
        .join("systemd/user/graphical-session.target.wants/hypridle.service");
    let files = binding_files(ctx)?;
    changes.watched.extend(files.keys().cloned());
    let starts: Vec<_> = files
        .values()
        .flat_map(|text| text.lines())
        .filter(|line| command_start(line) && line.contains("hypridle"))
        .collect();
    if starts
        .iter()
        .any(|line| line.contains("--config") || line.contains(" -c "))
    {
        return Err(
            "A custom Hypridle startup configuration is already selected. Review it manually.",
        );
    }
    if !exists(&wants) && starts.is_empty() && !enabled("hypridle.service", true).await {
        if !unit.is_file() {
            return Err("Hypridle user service is missing. Install Hypridle first.");
        }
        changes.watched.insert(unit.clone());
        changes.link(ctx, wants, unit)?;
    }
    changes.command(DAEMON_RELOAD);
    Ok(())
}

async fn audio(ctx: &Context, changes: &mut Changes) -> Result<()> {
    if fs::read_dir("/proc")
        .into_iter()
        .flatten()
        .take(8192)
        .flatten()
        .filter_map(|entry| fs::read_to_string(entry.path().join("comm")).ok())
        .any(|name| matches!(name.trim(), "pulseaudio" | "pipewire-media-session"))
    {
        return Err(
            "Another audio server or session manager is running. Resolve ownership manually before enabling PipeWire.",
        );
    }
    for (name, target) in [
        ("pipewire.socket", "sockets.target"),
        ("pipewire-pulse.socket", "sockets.target"),
        ("wireplumber.service", "graphical-session.target"),
    ] {
        let unit = ctx.system(&format!("{UNIT_ROOT}/{name}"));
        let override_path = ctx.config.join("systemd/user").join(name);
        if exists(&override_path) {
            changes.watched.insert(override_path.clone());
        }
        if override_path.is_symlink()
            && override_path
                .canonicalize()
                .is_ok_and(|path| path == Path::new("/dev/null"))
        {
            return Err("An audio unit is intentionally masked. Unmask it manually if desired.");
        }
        let wants = ctx
            .config
            .join(format!("systemd/user/{target}.wants/{name}"));
        if !exists(&wants) && !enabled(name, true).await {
            if !unit.exists() {
                return Err("A required PipeWire or WirePlumber unit is missing.");
            }
            changes.watched.insert(unit.clone());
            changes.link(
                ctx,
                wants,
                if override_path.exists() {
                    override_path
                } else {
                    unit
                },
            )?;
        }
    }
    if !changes.files.is_empty() {
        changes.command(DAEMON_RELOAD);
    }
    Ok(())
}

fn commands_for(key: &str) -> &'static [&'static str] {
    match key {
        "startup" | "locking" | "audio" => DAEMON_RELOAD,
        "network" => &[
            "pkexec",
            "/usr/bin/systemctl",
            "enable",
            "NetworkManager.service",
        ],
        "bluetooth" => &[
            "pkexec",
            "/usr/bin/systemctl",
            "enable",
            "bluetooth.service",
        ],
        "brightness" => &["pkexec", "/usr/bin/modprobe", "i2c-dev"],
        _ => &[],
    }
}
pub fn allowed_commands(key: &str, commands: &[Vec<String>]) -> bool {
    match commands {
        [] => true,
        [command] => !command.is_empty() && command == commands_for(key),
        _ => false,
    }
}

pub async fn changes(ctx: &Context, key: &str) -> Result<Changes> {
    let mut changes = Changes::default();
    match key {
        "desktop" => defaults(ctx, &mut changes)?,
        "startup" => startup(ctx, &mut changes).await?,
        "bindings" => bindings(ctx, &mut changes)?,
        "locking" => locking(ctx, &mut changes).await?,
        "audio" => audio(ctx, &mut changes).await?,
        "network" | "bluetooth" => {
            let command = commands_for(key);
            if !enabled(command[3], false).await {
                changes.command(command);
            }
        }
        "permissions" => {
            let path = ctx.config.join(PORTAL_CONFIG);
            changes.watched.insert(path.clone());
            if !path.exists() {
                changes.write(ctx, path, "# Vela initial Hyprland portal selection; customize freely\n[preferred]\ndefault=hyprland;gtk\norg.freedesktop.impl.portal.FileChooser=gtk\n".into())?;
            }
        }
        "brightness" => {
            let rule = ctx.system("usr/lib/udev/rules.d/60-ddcutil-i2c.rules");
            if !rule.exists() {
                return Err(
                    "Install ddcutil with its vendor udev rules. Broad device permissions are not safe.",
                );
            }
            changes.watched.insert(rule);
            if !ctx.system("sys/module/i2c_dev").exists() {
                changes.command(commands_for(key));
            }
        }
        "night" => {}
        _ => return Err("Unknown setup step."),
    }
    if matches!(key, "startup" | "bindings") {
        let link = ctx.config.join("quickshell/vela");
        if !exists(&link) {
            changes.link(ctx, link, ctx.root.clone())?;
        } else if link.is_symlink() && link.canonicalize().is_ok_and(|path| path == ctx.root) {
            changes.watched.insert(link);
        } else {
            return Err(
                "Another Vela configuration owns the named IPC path. Keep that installation or remove its link explicitly before setup.",
            );
        }
    }
    Ok(changes)
}
const STEPS: [(&str, &str, &str); 10] = [
    (
        "desktop",
        "Desktop defaults",
        "Install Vela’s shared compositor and portal defaults, plus installed optional lock/idle templates where configuration is absent. Existing personal configuration is preserved. Greeter system files use vela-desktop defaults --system.",
    ),
    (
        "startup",
        "Start Vela at login",
        "Use your existing UWSM graphical session. Applications remain in separate user services; Vela does not run XDG autostart entries.",
    ),
    (
        "bindings",
        "Open the launcher",
        "Add Super+Space and media keys to an existing Hyprland configuration. Vela’s shared desktop configuration already includes these shortcuts.",
    ),
    (
        "locking",
        "Lock your screen",
        "Automatic locking and lock-before-suspend protect an unattended session. Configuration checks do not prove a successful lock.",
    ),
    (
        "audio",
        "Sound",
        "PipeWire, WirePlumber and the PulseAudio compatibility service support sound controls and device selection.",
    ),
    (
        "network",
        "Network and VPN",
        "NetworkManager owns connections and credentials. VPN connections need the plugin for their protocol. Enabling startup here takes effect next boot; it does not disconnect networking.",
    ),
    (
        "bluetooth",
        "Bluetooth",
        "BlueZ manages accessories. Enabling startup takes effect next boot and does not power on a radio. An absent adapter is a normal hardware state.",
    ),
    (
        "permissions",
        "Desktop portals",
        "Portals provide screen selection and file dialogs.",
    ),
    (
        "night",
        "Night Light",
        "Use Settings → Night Light to schedule warmer colors. Resolve any existing color manager or personal Hyprsunset configuration first.",
    ),
    (
        "brightness",
        "Hardware brightness",
        "Enable DDC/CI in your monitor menu. Vela uses exact DRM output mapping and prefers connector-specific DisplayPort AUX buses. Package udev and module-load rules supply access; broad permissions are never added.",
    ),
];
pub fn consequence(key: &str, actionable: bool) -> &'static str {
    if !actionable {
        return "No settings need to change here. You can continue.";
    }
    match key {
        "desktop" => {
            "Add Vela’s desktop appearance and installed optional integration defaults where settings are missing. Existing settings are kept. New desktop settings may take effect immediately."
        }
        "startup" => "Start Vela automatically the next time you sign in.",
        "locking" => {
            "Set up screen locking before sleep. Add automatic locking after five minutes if no automatic lock is configured. A new idle configuration also turns the display off after ten minutes. Startup changes take effect next login."
        }
        "audio" => {
            "Start the sound services automatically the next time you sign in. Your current sound is unchanged."
        }
        "network" => {
            "Start the network service automatically when your computer boots. You may be asked for your administrator password. Your current connection is unchanged."
        }
        "bluetooth" => {
            "Start the Bluetooth service automatically when your computer boots. You may be asked for your administrator password. Bluetooth will not be switched on now."
        }
        "brightness" => {
            "Enable access to external monitor brightness controls now. You may be asked for your administrator password. The brightness itself will not change."
        }
        "bindings" => {
            "Add Super + Space to open Vela and media-key shortcuts for playback. These shortcuts may become available immediately."
        }
        "permissions" => {
            "Set up the screen-sharing and file-selection dialogs for apps. This takes effect next time you sign in."
        }
        _ => "No settings need to change here. You can use this feature from Vela’s settings.",
    }
}
