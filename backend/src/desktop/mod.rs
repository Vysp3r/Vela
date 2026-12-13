//! Vela desktop defaults, versioned checkpoints and recoverable file transactions.
mod archive;

use crate::runtime;
use regex::Regex;
use serde::{Deserialize, Serialize, de::DeserializeOwned};
use serde_json::{Value, json};
use std::{
    collections::{BTreeMap, BTreeSet},
    fs, io,
    os::unix::fs::{DirBuilderExt, PermissionsExt},
    path::{Path, PathBuf},
};

pub(crate) type Result<T> = std::result::Result<T, String>;
pub(crate) type Blobs = BTreeMap<String, Vec<u8>>;
pub(crate) type Files = BTreeMap<String, Entry>;
const CONFIG_TREES: &[&str] = &[
    "vela",
    "hypr",
    "uwsm",
    "gtk-3.0",
    "gtk-4.0",
    "qt5ct",
    "qt6ct",
    "fontconfig",
    "xdg-desktop-portal",
    "autostart",
    "environment.d",
];
const CONFIG_FILES: &[&str] = &[
    "mimeapps.list",
    "environment.d/90-vela-appearance.conf",
    "vela-theme/appearance.json",
    "vela-theme/palette.json",
];
const DATA_TREES: &[&str] = &["applications", "icons", "themes", "fonts", "vela/assets"];
const SYSTEM_FILES: &[&str] = &[
    "etc/greetd/config.toml",
    "etc/greetd/regreet.toml",
    "etc/greetd/regreet.css",
    "usr/share/wayland-sessions/vela.desktop",
    "etc/sddm.conf.d/10-vela.conf",
    "usr/share/sddm/vela-sessions/vela.desktop",
    "usr/share/sddm/themes/vela/Main.qml",
    "usr/share/sddm/themes/vela/metadata.desktop",
];
const UNITS: &[&str] = &[
    "vela.service",
    "hypridle.service",
    "hyprpolkitagent.service",
];
const LOCKING_DEFAULTS: [&str; 2] = ["config/hypr/hyprlock.conf", "config/hypr/hypridle.conf"];
const EXCLUDED: &[&str] = &[
    "__pycache__",
    ".git",
    ".agents",
    ".codex",
    ".local",
    "target",
    "backups",
    "migration",
    "desktop-backups",
];
const MAX_FILE: usize = 128 * 1024 * 1024;
const MAX_TOTAL: usize = 1024 * 1024 * 1024;
const INTEGRATION_FILES: [(&str, &[&str]); 3] = [
    (
        "vela-sddm-config",
        &[
            "integrations/desktop/sddm/10-vela.conf",
            "integrations/desktop/sddm/vela/Main.qml",
            "integrations/desktop/sddm/vela/metadata.desktop",
        ],
    ),
    (
        "vela-hyprlock-config",
        &["integrations/shared-theme/templates/hyprlock.conf"],
    ),
    (
        "vela-hypridle-config",
        &["integrations/desktop/hypridle.conf"],
    ),
];

#[derive(Clone, Debug, Deserialize, Serialize, PartialEq, Eq)]
#[serde(untagged, deny_unknown_fields)]
pub(crate) enum Entry {
    File { blob: String, mode: u32 },
    Link { link: String },
}
#[derive(Clone)]
pub(crate) struct Roots {
    pub(crate) home: PathBuf,
    pub(crate) source: PathBuf,
    pub(crate) system: PathBuf,
    pub(crate) config: PathBuf,
    pub(crate) data: PathBuf,
    pub(crate) state: PathBuf,
}
impl Roots {
    pub(crate) fn new(source: &Path, home: Option<&Path>, system: Option<&Path>) -> Result<Self> {
        let actual = PathBuf::from(std::env::var_os("HOME").ok_or("Home directory unavailable.")?);
        let home = std::path::absolute(home.unwrap_or(&actual)).map_err(error)?;
        let normal = actual == home;
        let xdg = |var, fallback| {
            if normal {
                runtime::xdg_home(var, fallback)
            } else {
                home.join(fallback)
            }
        };
        Ok(Self {
            source: source.canonicalize().map_err(error)?,
            system: std::path::absolute(system.unwrap_or_else(|| Path::new("/"))).map_err(error)?,
            config: xdg("XDG_CONFIG_HOME", ".config"),
            data: xdg("XDG_DATA_HOME", ".local/share"),
            state: xdg("XDG_STATE_HOME", ".local/state"),
            home,
        })
    }

    fn get(&self, group: &str) -> Option<&Path> {
        match group {
            "home" => Some(&self.home),
            "source" => Some(&self.source),
            "system" => Some(&self.system),
            "config" => Some(&self.config),
            "data" => Some(&self.data),
            "state" => Some(&self.state),
            _ => None,
        }
    }
}

fn error(error: impl std::fmt::Display) -> String {
    error.to_string()
}
fn exists(path: &Path) -> bool {
    path.exists() || path.is_symlink()
}
pub(crate) fn safe_parent(path: &Path) -> Result<()> {
    if let Some(link) = path.ancestors().skip(1).find(|parent| parent.is_symlink()) {
        return Err(format!(
            "Symlink parent requires manual review: {}",
            link.display()
        ));
    }
    Ok(())
}

pub(crate) fn read(path: &Path) -> Result<Vec<u8>> {
    runtime::read_optional(path, MAX_FILE)
        .map_err(|error| format!("{}: {error}", path.display()))?
        .ok_or_else(|| format!("Not a regular file: {}", path.display()))
}
pub(crate) fn read_json<T: DeserializeOwned>(path: &Path) -> Result<Option<T>> {
    runtime::read_optional(path, MAX_FILE)
        .map_err(error)?
        .map(|bytes| serde_json::from_slice(&bytes).map_err(error))
        .transpose()
}

fn encoded(value: &impl Serialize) -> Result<Vec<u8>> {
    // Python used ASCII, sorted keys and indent=2 for checkpoints and review seals.
    let sorted = serde_json::to_value(value).map_err(error)?;
    let raw = serde_json::to_string_pretty(&sorted).map_err(error)?;
    let mut output = String::with_capacity(raw.len() + 1);
    use std::fmt::Write;
    for character in raw.chars() {
        if character.is_ascii() && character != '\u{7f}' {
            output.push(character);
        } else {
            for unit in character.encode_utf16(&mut [0; 2]) {
                let _ = write!(output, "\\u{unit:04x}");
            }
        }
    }
    output.push('\n');
    Ok(output.into_bytes())
}

fn atomic(path: &Path, bytes: &[u8], mode: u32) -> Result<()> {
    safe_parent(path)?;
    runtime::atomic_file_mode(path, bytes, mode).map_err(error)
}

fn save(path: &Path, value: &impl Serialize) -> Result<()> {
    atomic(path, &encoded(value)?, 0o600)
}
fn store(r: &Roots) -> PathBuf {
    r.state.join("vela/desktop-backups")
}

pub(crate) fn lock(r: &Roots, blocking: bool) -> Result<fs::File> {
    let path = store(r).join("lock");
    safe_parent(&path)?;
    let file = runtime::open_lock(&path).map_err(error)?;
    rustix::fs::flock(
        &file,
        if blocking {
            rustix::fs::FlockOperation::LockExclusive
        } else {
            rustix::fs::FlockOperation::NonBlockingLockExclusive
        },
    )
    .map_err(error)?;
    Ok(file)
}
fn valid_relative(key: &str) -> bool {
    !key.is_empty()
        && key
            .split('/')
            .all(|part| !matches!(part, "" | "." | "..") && !part.contains(['\0', '\n', '\r']))
}
pub(crate) fn allowed(key: &str) -> bool {
    let Some((group, rel)) = key.split_once('/') else {
        return false;
    };
    if !valid_relative(key) {
        return false;
    }
    let below = |trees: &[&str]| {
        trees.iter().any(|tree| {
            rel.strip_prefix(tree)
                .is_some_and(|tail| tail.starts_with('/'))
        })
    };
    match group {
        "system" => SYSTEM_FILES.contains(&rel),
        "config" if CONFIG_FILES.contains(&rel) || rel == "quickshell/vela" => true,
        "config" if rel.starts_with("systemd/user/") => {
            let rest = rel.trim_start_matches("systemd/user/");
            UNITS.contains(&rest)
                || rest
                    .strip_prefix("graphical-session.target.wants/")
                    .is_some_and(|name| UNITS.contains(&name))
        }
        "config" => {
            below(CONFIG_TREES)
                && !rel.starts_with("vela/desktop/")
                && !rel.split('/').any(|p| EXCLUDED.contains(&p))
        }
        "home" => below(&[".themes", ".icons", ".fonts", ".local/bin"]),
        "data" => below(DATA_TREES),
        _ => false,
    }
}

pub(crate) fn target(key: &str, r: &Roots) -> Result<PathBuf> {
    if !allowed(key) {
        return Err(format!("Unsupported desktop path: {key}"));
    }
    let (group, relative) = key.split_once('/').ok_or("Invalid destination.")?;
    let path = r
        .get(group)
        .ok_or("Invalid destination group.")?
        .join(relative);
    safe_parent(&path)?;
    Ok(path)
}

fn record(path: &Path, blobs: &mut Blobs) -> Result<Entry> {
    let metadata = fs::symlink_metadata(path).map_err(error)?;
    if metadata.is_symlink() {
        let link = fs::read_link(path)
            .map_err(error)?
            .into_os_string()
            .into_string()
            .map_err(|_| "Symlink is not valid UTF-8.")?;
        return Ok(Entry::Link { link });
    }
    let bytes = read(path)?;
    let blob = runtime::sha256(&bytes);
    blobs.insert(blob.clone(), bytes);
    Ok(Entry::File {
        blob,
        mode: metadata.permissions().mode() & 0o777,
    })
}

pub(crate) fn stamp(path: &Path) -> Result<Option<Entry>> {
    match fs::symlink_metadata(path) {
        Ok(_) => record(path, &mut Blobs::new()).map(Some),
        Err(error) if error.kind() == io::ErrorKind::NotFound => Ok(None),
        Err(err) => Err(error(err)),
    }
}

fn defaults(r: &Roots) -> Result<(Files, Blobs)> {
    let available: BTreeSet<_> = INTEGRATION_FILES
        .iter()
        .filter_map(|(name, paths)| {
            paths
                .iter()
                .all(|path| r.source.join(path).is_file())
                .then_some(*name)
        })
        .collect();
    let sddm = available.contains("vela-sddm-config");
    let lock = available.contains("vela-hyprlock-config");
    let idle = lock && available.contains("vela-hypridle-config");
    let mut files = Files::new();
    let mut blobs = Blobs::new();
    for (key, path, enabled) in [
        (
            "config/hypr/hyprland.lua",
            "integrations/desktop/hyprland.lua",
            true,
        ),
        (
            "config/hypr/hyprlock.conf",
            "integrations/shared-theme/templates/hyprlock.conf",
            lock,
        ),
        (
            "config/hypr/hypridle.conf",
            "integrations/desktop/hypridle.conf",
            idle,
        ),
        ("config/uwsm/env", "integrations/desktop/uwsm-loader", true),
        (
            "config/xdg-desktop-portal/hyprland-portals.conf",
            "integrations/desktop/portals.conf",
            true,
        ),
        (
            "system/etc/sddm.conf.d/10-vela.conf",
            "integrations/desktop/sddm/10-vela.conf",
            sddm,
        ),
        (
            "system/usr/share/sddm/themes/vela/Main.qml",
            "integrations/desktop/sddm/vela/Main.qml",
            sddm,
        ),
        (
            "system/usr/share/sddm/themes/vela/metadata.desktop",
            "integrations/desktop/sddm/vela/metadata.desktop",
            sddm,
        ),
        (
            "system/usr/share/sddm/vela-sessions/vela.desktop",
            "integrations/desktop/vela.desktop",
            sddm,
        ),
        (
            "system/usr/share/wayland-sessions/vela.desktop",
            "integrations/desktop/vela.desktop",
            true,
        ),
        (
            "config/systemd/user/vela.service",
            "systemd/vela.service",
            true,
        ),
    ] {
        if enabled {
            let bytes = read(&r.source.join(path))?;
            let blob = runtime::sha256(&bytes);
            blobs.insert(blob.clone(), bytes);
            files.insert(
                key.into(),
                Entry::File {
                    blob,
                    mode: if key.starts_with("system/") {
                        0o644
                    } else {
                        0o600
                    },
                },
            );
        }
    }
    files.insert(
        "config/quickshell/vela".into(),
        Entry::Link {
            link: r.source.to_str().ok_or("Invalid Vela root.")?.into(),
        },
    );
    for unit in UNITS {
        if *unit == "hypridle.service" && !idle {
            continue;
        }
        let link = if *unit == "vela.service" {
            "../vela.service".into()
        } else {
            format!("/usr/lib/systemd/user/{unit}")
        };
        files.insert(
            format!("config/systemd/user/graphical-session.target.wants/{unit}"),
            Entry::Link { link },
        );
    }
    Ok((files, blobs))
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub(crate) struct Edit {
    pub(crate) key: String,
    pub(crate) path: PathBuf,
    pub(crate) before: Option<Entry>,
    pub(crate) after: Option<Entry>,
}
#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub(crate) struct Plan {
    pub(crate) changes: Vec<Edit>,
    preserved_overrides: Vec<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub(crate) source: Option<BTreeMap<String, String>>,
    pub(crate) seal: String,
}
#[derive(Serialize, Deserialize)]
struct Journal {
    changes: Vec<Edit>,
    attempted: Vec<usize>,
    phase: String,
}

fn has_service_start(r: &Roots, name: &str) -> Result<bool> {
    let name = name.strip_suffix(".service").unwrap_or(name);
    let term = if name == "vela" {
        "(?:qs|quickshell|noctalia|waybar)".into()
    } else {
        regex::escape(name)
    };
    let expression = Regex::new(&format!(r"(?:exec|exec_cmd).*?\b{term}\b")).map_err(error)?;
    for path in archive::walk(&r.config.join("hypr"), &r.source)? {
        if !path.is_symlink()
            && path
                .extension()
                .is_some_and(|ext| ext == "lua" || ext == "conf")
        {
            let bytes = read(&path)?;
            if String::from_utf8_lossy(&bytes).lines().any(|line| {
                !line.trim_start().starts_with('#')
                    && !line.trim_start().starts_with("--")
                    && expression.is_match(line)
                    && !line.contains("ipc call")
            }) {
                return Ok(true);
            }
        }
    }
    Ok(false)
}

pub(crate) fn plan(
    files: &Files,
    r: &Roots,
    system: bool,
    preserve: bool,
    existing_only: bool,
) -> Result<Plan> {
    let managed: Value = read_json(&store(r).join("managed.json"))?.unwrap_or_else(|| json!({}));
    let mut changes = Vec::new();
    let mut kept = Vec::new();
    for (key, after) in files {
        if key.starts_with("system/") != system {
            continue;
        }
        let path = target(key, r)?;
        let before = stamp(&path)?;
        if existing_only && !matches!(before, Some(Entry::File { .. })) {
            continue;
        }
        if preserve
            && before.is_none()
            && let Some((_, name)) = key.split_once("/graphical-session.target.wants/")
            && has_service_start(r, name)?
        {
            kept.push(format!(
                "{key} (existing compositor startup; review ownership)"
            ));
            continue;
        }
        if preserve
            && before.is_none()
            && key == "config/hypr/hyprland.lua"
            && exists(&r.config.join("hypr/hyprland.conf"))
        {
            kept.push("config/hypr/hyprland.conf (existing compositor entry point)".into());
            continue;
        }
        if before.as_ref() == Some(after) {
            continue;
        }
        if preserve
            && let Some(before) = &before
            && json!(before) != managed[key]
        {
            kept.push(key.clone());
            continue;
        }
        changes.push(Edit {
            key: key.clone(),
            path,
            before,
            after: Some(after.clone()),
        });
    }
    let mut value = Plan {
        changes,
        preserved_overrides: kept,
        source: None,
        seal: String::new(),
    };
    value.reseal()?;
    Ok(value)
}

impl Plan {
    pub(crate) fn reseal(&mut self) -> Result<()> {
        let mut value = serde_json::to_value(&*self).map_err(error)?;
        value.as_object_mut().ok_or("Invalid plan.")?.remove("seal");
        self.seal = runtime::sha256(&encoded(&value)?);
        Ok(())
    }
}

pub(crate) fn show_plan(plan: &Plan, blobs: &Blobs) -> Result<()> {
    for edit in &plan.changes {
        println!(
            "{} ({})",
            edit.path.display(),
            if edit.before.is_none() {
                "create"
            } else {
                "replace; recovery saved"
            }
        );
        match &edit.after {
            Some(Entry::Link { link }) => println!("  symlink → {link}"),
            Some(Entry::File { blob, .. }) => {
                let after = blobs.get(blob).ok_or("Missing desktop content.")?;
                let before = if matches!(edit.before, Some(Entry::File { .. })) {
                    read(&edit.path)?
                } else {
                    Vec::new()
                };
                match (std::str::from_utf8(&before), std::str::from_utf8(after)) {
                    (Ok(before), Ok(after)) if before.len() + after.len() < 40000 => {
                        print!(
                            "{}",
                            crate::setup::diff(&edit.path, before, after, "proposed")
                        );
                    }
                    (Ok(_), Ok(_)) => println!("  large file; SHA256 {blob}"),
                    _ => println!("  binary; SHA256 {blob}"),
                }
            }
            None => println!("  Remove the file."),
        }
    }
    for path in &plan.preserved_overrides {
        println!("Preserve personal override: {path}");
    }
    println!("{} changes. Apply token: {}", plan.changes.len(), plan.seal);
    Ok(())
}

fn put(path: &Path, entry: Option<&Entry>, blobs: &Blobs) -> Result<()> {
    safe_parent(path)?;
    match entry {
        None if exists(path) => fs::remove_file(path).map_err(error),
        None => Ok(()),
        Some(Entry::File { blob, mode }) => {
            let data = blobs
                .get(blob)
                .filter(|bytes| runtime::sha256(bytes) == *blob)
                .ok_or("Missing or damaged desktop content.")?;
            if *mode > 0o777 {
                return Err("Invalid file mode.".into());
            }
            atomic(path, data, *mode)
        }
        Some(Entry::Link { link }) => {
            if link.contains(['\0', '\n', '\r']) {
                return Err("Invalid desktop symlink.".into());
            }
            crate::setup::link(path, Path::new(link)).map_err(error)
        }
    }
}

fn recovery_directory(r: &Roots) -> Result<PathBuf> {
    const FORMAT: &[time::format_description::BorrowedFormatItem<'_>] =
        time::macros::format_description!("[year][month][day]T[hour][minute][second]");
    let stamp = time::OffsetDateTime::now_utc()
        .format(FORMAT)
        .map_err(error)?;
    let mut bytes = [0; 8];
    if rustix::rand::getrandom(&mut bytes, rustix::rand::GetRandomFlags::empty()).map_err(error)?
        != bytes.len()
    {
        return Err("Could not create recovery identifier.".into());
    }
    let token = bytes
        .iter()
        .map(|byte| format!("{byte:02x}"))
        .collect::<String>();
    let folder = store(r).join("recovery").join(format!("{stamp}-{token}"));
    safe_parent(&folder)?;
    fs::DirBuilder::new()
        .recursive(true)
        .mode(0o700)
        .create(&folder)
        .map_err(error)?;
    Ok(folder)
}

pub(crate) fn apply_plan(
    plan: &Plan,
    seal: &str,
    blobs: &Blobs,
    r: &Roots,
    manage: bool,
) -> Result<PathBuf> {
    if plan.seal != seal {
        return Err("Preview changed. Review the new plan before applying.".into());
    }
    for item in &plan.changes {
        if stamp(&target(&item.key, r)?)? != item.before {
            return Err("Destination changed since preview.".into());
        }
    }
    let folder = recovery_directory(r)?;
    for item in &plan.changes {
        if let Some(Entry::File { blob, .. }) = &item.before {
            let data = read(&target(&item.key, r)?)?;
            if runtime::sha256(&data) != *blob {
                return Err("Destination changed during backup.".into());
            }
            atomic(&folder.join(blob), &data, 0o600)?;
        }
    }
    let mut journal = Journal {
        changes: plan.changes.clone(),
        attempted: Vec::new(),
        phase: "applying".into(),
    };
    let journal_path = folder.join("journal.json");
    save(&journal_path, &journal)?;
    let mut applied = Files::new();
    let outcome: Result<()> = (|| {
        for (index, item) in plan.changes.iter().enumerate() {
            let path = target(&item.key, r)?;
            if stamp(&path)? != item.before {
                return Err("Destination changed during Apply.".into());
            }
            journal.attempted.push(index);
            save(&journal_path, &journal)?;
            if item.key.starts_with("system/") {
                fs::DirBuilder::new()
                    .recursive(true)
                    .mode(0o755)
                    .create(path.parent().ok_or("Invalid destination.")?)
                    .map_err(error)?;
            }
            put(&path, item.after.as_ref(), blobs)?;
            if let Some(entry) = &item.after {
                applied.insert(item.key.clone(), entry.clone());
            }
        }
        journal.phase = "applied".into();
        save(&journal_path, &journal)
    })();
    println!("Recovery journal: {}", folder.display());
    if manage && !applied.is_empty() {
        let ledger = store(r).join("managed.json");
        let mut managed: BTreeMap<String, Value> = read_json(&ledger)?.unwrap_or_default();
        for (key, entry) in applied {
            managed.insert(key, json!(entry));
        }
        save(&ledger, &managed)?;
    }
    outcome?;
    Ok(folder)
}

fn recover(folder: &Path, r: &Roots, apply: bool) -> Result<()> {
    let folder = folder.canonicalize().map_err(error)?;
    let recovery = store(r).join("recovery").canonicalize().map_err(error)?;
    if folder == recovery || !folder.starts_with(&recovery) {
        return Err("Not a Vela recovery directory.".into());
    }
    let mut journal: Journal =
        read_json(&folder.join("journal.json"))?.ok_or("Recovery journal unavailable.")?;
    let mut plans = Vec::new();
    let mut blobs = Blobs::new();
    for &index in journal.attempted.iter().rev() {
        let item = journal
            .changes
            .get(index)
            .ok_or("Invalid recovery journal.")?;
        let path = target(&item.key, r)?;
        let current = stamp(&path)?;
        if current != item.before && current != item.after {
            return Err(format!(
                "Later customization prevents recovery: {}",
                item.key
            ));
        }
        if let Some(Entry::File { blob, .. }) = &item.before {
            if !hash(blob, 64) {
                return Err("Invalid recovery content ID.".into());
            }
            let data = read(&folder.join(blob))?;
            if runtime::sha256(&data) != *blob {
                return Err("Recovery content damaged.".into());
            }
            blobs.insert(blob.clone(), data);
        }
        plans.push((path, item));
    }
    for (path, item) in plans {
        println!("Restore previous: {}", path.display());
        if apply {
            let current = stamp(&path)?;
            if current != item.before {
                if current != item.after {
                    return Err("Destination changed during recovery.".into());
                }
                put(&path, item.before.as_ref(), &blobs)?;
            }
        }
    }
    if apply {
        journal.phase = "recovered".into();
        save(&folder.join("journal.json"), &journal)?;
    }
    Ok(())
}

fn hash(value: &str, len: usize) -> bool {
    value.len() == len
        && value
            .bytes()
            .all(|byte| byte.is_ascii_digit() || (b'a'..=b'f').contains(&byte))
}

fn finish_lock_refresh(r: &Roots, path: &Path, ledger: &mut BTreeMap<String, Value>) -> Result<()> {
    let Some(pending) = ledger.remove("lockingRefresh") else {
        return Ok(());
    };
    for key in LOCKING_DEFAULTS {
        let change = &pending[key];
        if !change.is_null()
            && ledger.get(key) == change.get("before")
            && json!(stamp(&target(key, r)?)?) == change["after"]
        {
            ledger.insert(key.into(), change["after"].clone());
        }
    }
    save(path, ledger)
}

fn refresh_locking_defaults(r: &Roots) -> Result<()> {
    let path = store(r).join("managed.json");
    if !path.exists() {
        return Ok(());
    }
    let _lock = lock(r, false)?;
    let mut ledger = read_json::<BTreeMap<String, Value>>(&path)?.unwrap_or_default();
    finish_lock_refresh(r, &path, &mut ledger)?;
    let (mut files, blobs) = defaults(r)?;
    files.retain(|key, _| {
        LOCKING_DEFAULTS.contains(&key.as_str())
            && ledger
                .get(key)
                .is_some_and(|entry| entry["blob"].is_string())
    });
    if files.is_empty() {
        return Ok(());
    }
    let plan = plan(&files, r, false, true, true)?;
    if plan.changes.is_empty() {
        return Ok(());
    }
    let pending: BTreeMap<_, _> = plan
        .changes
        .iter()
        .map(|edit| (&edit.key, json!({"before":edit.before,"after":edit.after})))
        .collect();
    ledger.insert("lockingRefresh".into(), json!(pending));
    save(&path, &ledger)?;
    let outcome = apply_plan(&plan, &plan.seal, &blobs, r, false);
    finish_lock_refresh(r, &path, &mut ledger)?;
    outcome.map(|_| ())
}

const TIMER: &str = "[Unit]\nDescription=Save Vela changes every minute\n[Timer]\nOnStartupSec=60\nOnUnitInactiveSec=60\nAccuracySec=5\n[Install]\nWantedBy=timers.target\n";
fn unit_argument(path: &str) -> Result<String> {
    if path.contains(['\n', '\r', '\0']) {
        return Err("Invalid path for backup unit.".into());
    }
    Ok(format!(
        "\"{}\"",
        path.replace('\\', "\\\\")
            .replace('"', "\\\"")
            .replace('%', "%%")
    ))
}
fn backup_unit(r: &Roots, native: bool) -> Result<String> {
    let mut text = "[Unit]\nDescription=Vela desktop and source checkpoints\n[Service]\nType=oneshot\nUMask=0077\n".to_owned();
    for name in ["config", "data", "state"] {
        let path = r
            .get(name)
            .and_then(Path::to_str)
            .ok_or("Invalid backup path.")?;
        text.push_str(&format!(
            "Environment={}\n",
            unit_argument(&format!("XDG_{}_HOME={path}", name.to_uppercase()))?
        ));
    }
    let root = r.source.to_str().ok_or("Invalid Vela root.")?;
    if native {
        let executable = unit_argument(&format!("{root}/.local/bin/vela-backend"))?;
        text.push_str(&format!(
            "ExecStart={executable} desktop {} checkpoint\n",
            unit_argument(root)?
        ));
    } else {
        text.push_str(&format!(
            "ExecStart=/usr/bin/python3 {} checkpoint\n",
            unit_argument(&format!("{root}/services/desktop.py"))?
        ));
    }
    Ok(text)
}

async fn enable_backups(r: &Roots) -> Result<()> {
    if std::env::var_os("HOME").map(PathBuf::from).as_ref() != Some(&r.home) {
        return Err("Enable backups only for the current user.".into());
    }
    let directory = r.config.join("systemd/user");
    let service = directory.join("vela-backup.service");
    let timer = directory.join("vela-backup.timer");
    safe_parent(&service)?;
    let native = backup_unit(r, true)?;
    for (path, expected, old) in [
        (&service, native.as_str(), Some(backup_unit(r, false)?)),
        (&timer, TIMER, None),
    ] {
        if exists(path) {
            let previous = read(path)?;
            if previous != expected.as_bytes() && !old.is_some_and(|old| previous == old.as_bytes())
            {
                return Err(format!(
                    "Existing backup unit differs. Review it before replacement: {}",
                    path.display()
                ));
            }
        }
    }
    archive::software_inventory(r).await?;
    archive::checkpoint(r, &[])?;
    atomic(&service, native.as_bytes(), 0o600)?;
    atomic(&timer, TIMER.as_bytes(), 0o600)?;
    runtime::command("systemctl", &["--user", "daemon-reload"], 10).await?;
    runtime::command(
        "systemctl",
        &["--user", "enable", "--now", "vela-backup.timer"],
        10,
    )
    .await?;
    println!("Automatic checkpoints enabled. No snapshots are automatically deleted.");
    Ok(())
}

fn upgrade_backup_unit(r: &Roots) -> Result<()> {
    let directory = r.config.join("systemd/user");
    let path = directory.join("vela-backup.service");
    if !path.is_file() || path.is_symlink() || safe_parent(&path).is_err() {
        return Ok(());
    }
    if read(&path)? != backup_unit(r, false)?.as_bytes() {
        return Ok(());
    }
    let native = backup_unit(r, true)?;
    // Use a receipt until daemon-reload succeeds so the next login can retry.
    let pending = directory.join(".vela-backup-native-reload");
    atomic(
        &pending,
        runtime::sha256(native.as_bytes()).as_bytes(),
        0o600,
    )?;
    atomic(&path, native.as_bytes(), 0o600)
}

async fn finish_backup_unit_upgrade(r: &Roots) -> Result<()> {
    let directory = r.config.join("systemd/user");
    let pending = directory.join(".vela-backup-native-reload");
    if !pending.is_file() || pending.is_symlink() || safe_parent(&pending).is_err() {
        return Ok(());
    }
    let native = backup_unit(r, true)?;
    if read(&pending)? != runtime::sha256(native.as_bytes()).as_bytes()
        || read(&directory.join("vela-backup.service"))? != native.as_bytes()
    {
        return Ok(());
    }
    runtime::command("systemctl", &["--user", "daemon-reload"], 2).await?;
    fs::remove_file(pending).map_err(error)
}

const USAGE: &str = "Usage: vela-desktop [--home PATH] [--system-root PATH] COMMAND\n\
    Commands: status, checkpoint, enable-backups, defaults, refresh-locking-defaults, export, restore, recover, hyprland-migration, sddm-migration\n\
    defaults [--system] [--apply TOKEN]\n\
    export PATH [--revision HASH] [--source] [--include-source PATH]...\n\
    restore PATH [--system] [--apply TOKEN]\n\
    recover FOLDER [--system] [--apply]";

pub async fn run(source: &Path, args: &[String]) -> Result<()> {
    let mut args = args.iter().map(String::as_str).peekable();
    let mut home = None;
    let mut system_root = None;
    while let Some("--home" | "--system-root") = args.peek().copied() {
        let option = args.next().ok_or(USAGE)?;
        let value = Path::new(args.next().ok_or(USAGE)?);
        if option == "--home" {
            home = Some(value);
        } else {
            system_root = Some(value);
        }
    }
    let command = args.next().ok_or(USAGE)?;
    if matches!(command, "-h" | "--help") || args.peek() == Some(&"--help") {
        println!("{USAGE}");
        return Ok(());
    }
    if matches!(command, "hyprland-migration" | "sddm-migration") {
        let arguments = args.map(str::to_owned).collect::<Vec<_>>();
        return if command == "hyprland-migration" {
            crate::hyprland_migration::run(source, &arguments)
        } else {
            crate::sddm_migration::run(source, &arguments)
        };
    }
    let mut r = Roots::new(source, home, system_root)?;
    let mut system = false;
    let mut apply = false;
    let mut seal = None;
    let mut path = None;
    let mut revision = None;
    let mut source_export = false;
    let mut includes = Vec::new();
    while let Some(arg) = args.next() {
        match arg {
            "--system" if matches!(command, "defaults" | "restore" | "recover") => system = true,
            "--apply" if command == "recover" => apply = true,
            "--apply" if matches!(command, "defaults" | "restore") => {
                seal = Some(args.next().ok_or(USAGE)?);
                apply = true;
            }
            "--revision" if command == "export" => revision = Some(args.next().ok_or(USAGE)?),
            "--source" if command == "export" => source_export = true,
            "--include-source" if command == "export" => {
                includes.push(args.next().ok_or(USAGE)?.to_owned())
            }
            arg if !arg.starts_with('-')
                && path.is_none()
                && matches!(command, "export" | "restore" | "recover") =>
            {
                path = Some(Path::new(arg))
            }
            _ => return Err(USAGE.into()),
        }
    }
    if system {
        r.state = r.system.join("var/lib");
        if apply && r.system == Path::new("/") && !rustix::process::geteuid().is_root() {
            return Err("System Apply requires administrator rights. Preview with --system-root in a staging directory first.".into());
        }
    }
    if command == "refresh-locking-defaults" {
        refresh_locking_defaults(&r)?;
        if r.config.join("systemd/user/vela-backup.service").is_file() {
            {
                let _lock = lock(&r, false)?;
                upgrade_backup_unit(&r)?;
            }
            finish_backup_unit_upgrade(&r).await?;
        }
        return Ok(());
    }
    let mutating = !matches!(command, "defaults" | "restore" | "recover") || apply;
    let _lock = if mutating {
        Some(lock(&r, true)?)
    } else {
        None
    };
    match command {
        "status" => println!(
            "{}",
            String::from_utf8(encoded(&archive::status(&r)?)?).map_err(error)?
        ),
        "checkpoint" => {
            archive::checkpoint(&r, &[])?;
        }
        "enable-backups" => enable_backups(&r).await?,
        "export" => {
            let path = path.ok_or(USAGE)?;
            if !source_export && !includes.is_empty() {
                return Err("--include-source requires --source".into());
            }
            if revision.is_none() {
                archive::software_inventory(&r).await?;
                archive::checkpoint(&r, &includes)?;
            }
            archive::export_checkpoint(&r, path, revision, source_export, &includes)?;
        }
        "defaults" | "restore" => {
            let (files, blobs) = if command == "defaults" {
                defaults(&r)?
            } else {
                let (document, blobs) = archive::import_archive(path.ok_or(USAGE)?)?;
                if document.defaults_revision != runtime::sha256(&encoded(&defaults(&r)?.0)?) {
                    println!(
                        "Shared defaults are rendered for this installation. Use the matching source export when exact version parity is required."
                    );
                }
                for warning in &document.warnings {
                    println!("Needs attention: {warning}");
                }
                archive::remap(&document, blobs, &r)?
            };
            let reviewed = plan(&files, &r, system, command == "defaults", false)?;
            if let Some(seal) = seal {
                apply_plan(&reviewed, seal, &blobs, &r, command == "defaults")?;
            } else {
                show_plan(&reviewed, &blobs)?;
            }
        }
        "recover" => recover(path.ok_or(USAGE)?, &r, apply)?,
        _ => return Err(USAGE.into()),
    }
    Ok(())
}
