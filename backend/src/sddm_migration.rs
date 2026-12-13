//! Reviewed next-boot SDDM changes and theme refreshes.
use crate::runtime;
use base64::Engine as _;
use base64::engine::general_purpose::STANDARD;
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use std::{
    collections::BTreeMap,
    fs,
    path::{Path, PathBuf},
    sync::LazyLock,
};

type Result<T> = std::result::Result<T, String>;
type Images = BTreeMap<String, Option<Image>>;
const ALIAS: &str = "etc/systemd/system/display-manager.service";
const STATE: &str = "var/lib/vela/sddm-migration.json";
const SDDM: &str = "/usr/lib/systemd/system/sddm.service";
const GREETD: &str = "/usr/lib/systemd/system/greetd.service";
const THEME: [&str; 2] = [
    "usr/share/sddm/themes/vela/Main.qml",
    "usr/share/sddm/themes/vela/metadata.desktop",
];
const FILES: [&str; 5] = [
    "etc/sddm.conf.d/10-vela.conf",
    "usr/share/sddm/vela-sessions/vela.desktop",
    THEME[0],
    THEME[1],
    ALIAS,
];
const MAX_CONFIG: usize = 1024 * 1024;
const MAX_JOURNAL: usize = 16 * MAX_CONFIG;

#[derive(Clone, Debug, Deserialize, PartialEq, Serialize)]
#[serde(untagged, deny_unknown_fields)]
enum Image {
    Link { link: String },
    File { data: String, mode: u32 },
}

#[derive(Deserialize, Serialize)]
struct Journal {
    before: Images,
    after: Images,
    #[serde(default, skip_serializing_if = "Images::is_empty")]
    theme_update: Images,
}

fn io_error(path: &Path, error: impl std::fmt::Display) -> String {
    format!("{}: {error}", path.display())
}

fn target(root: &Path, name: &str) -> Result<PathBuf> {
    let path = root.join(name);
    for parent in path.ancestors().skip(1).take_while(|p| *p != root) {
        if parent.is_symlink() {
            return Err(format!("Symlink parent: {}", parent.display()));
        }
    }
    Ok(path)
}

fn text(path: &Path) -> Result<Option<String>> {
    runtime::read_optional(path, MAX_CONFIG)
        .map_err(|error| io_error(path, error))?
        .map(|bytes| String::from_utf8(bytes).map_err(|error| io_error(path, error)))
        .transpose()
}

fn read(path: &Path) -> Result<Option<Image>> {
    use std::os::unix::fs::PermissionsExt;
    match fs::symlink_metadata(path) {
        Ok(meta) if meta.file_type().is_symlink() => {
            let path_value = fs::read_link(path).map_err(|error| io_error(path, error))?;
            let link = path_value
                .to_str()
                .ok_or_else(|| io_error(path, "invalid symlink target"))?;
            Ok(Some(Image::Link { link: link.into() }))
        }
        Ok(meta) => {
            let bytes = runtime::read_optional(path, MAX_CONFIG)
                .map_err(|error| io_error(path, error))?
                .ok_or_else(|| io_error(path, "file changed while reading"))?;
            Ok(Some(Image::File {
                data: STANDARD.encode(bytes),
                mode: meta.permissions().mode() & 0o777,
            }))
        }
        Err(error) if error.kind() == std::io::ErrorKind::NotFound => Ok(None),
        Err(error) => Err(io_error(path, error)),
    }
}

fn put(path: &Path, image: Option<&Image>) -> Result<()> {
    let parent = path.parent().ok_or_else(|| io_error(path, "no parent"))?;
    match image {
        None => match fs::remove_file(path) {
            Ok(()) => {}
            Err(error) if error.kind() == std::io::ErrorKind::NotFound => return Ok(()),
            Err(error) => return Err(io_error(path, error)),
        },
        Some(Image::File { data, mode }) => {
            let bytes = STANDARD
                .decode(data)
                .map_err(|error| io_error(path, error))?;
            fs::create_dir_all(parent).map_err(|error| io_error(parent, error))?;
            return runtime::atomic_file_mode(path, &bytes, *mode)
                .map_err(|error| io_error(path, error));
        }
        Some(Image::Link { link }) => {
            fs::create_dir_all(parent).map_err(|error| io_error(parent, error))?;
            let temporary =
                tempfile::tempdir_in(parent).map_err(|error| io_error(parent, error))?;
            let staged = temporary.path().join("link");
            std::os::unix::fs::symlink(link, &staged).map_err(|error| io_error(path, error))?;
            fs::rename(staged, path).map_err(|error| io_error(path, error))?;
        }
    }
    fs::File::open(parent)
        .and_then(|directory| directory.sync_all())
        .map_err(|error| io_error(parent, error))
}

fn link(value: &str) -> Option<Image> {
    Some(Image::Link { link: value.into() })
}

fn template(path: &Path) -> Result<Option<Image>> {
    let content = runtime::read_optional(path, MAX_CONFIG)
        .map_err(|error| io_error(path, error))?
        .ok_or_else(|| io_error(path, "missing Vela template"))?;
    Ok(Some(Image::File {
        data: STANDARD.encode(content),
        mode: 0o644,
    }))
}

fn theme(source: &Path) -> Result<Images> {
    let base = source.join("integrations/desktop/sddm/vela");
    THEME
        .into_iter()
        .zip(["Main.qml", "metadata.desktop"])
        .map(|(name, file)| Ok((name.into(), template(&base.join(file))?)))
        .collect()
}

fn payload(source: &Path) -> Result<Images> {
    let base = source.join("integrations/desktop");
    let mut images = theme(source)?;
    images.insert(FILES[0].into(), template(&base.join("sddm/10-vela.conf"))?);
    images.insert(FILES[1].into(), template(&base.join("vela.desktop"))?);
    images.insert(ALIAS.into(), link(SDDM));
    Ok(images)
}

fn valid_image(image: &Option<Image>) -> bool {
    match image {
        None => true,
        Some(Image::Link { link }) => !link.is_empty() && !link.contains(['\0', '\n', '\r']),
        Some(Image::File { data, mode }) => {
            *mode <= 0o777
                && data.len() <= (MAX_CONFIG.div_ceil(3)) * 4
                && STANDARD
                    .decode(data)
                    .is_ok_and(|bytes| bytes.len() <= MAX_CONFIG)
        }
    }
}

fn read_journal(state: &Path) -> Result<Option<Journal>> {
    let Some(bytes) =
        runtime::read_optional(state, MAX_JOURNAL).map_err(|error| io_error(state, error))?
    else {
        return Ok(None);
    };
    let journal: Journal =
        serde_json::from_slice(&bytes).map_err(|error| io_error(state, error))?;
    if !journal.before.keys().eq(journal.after.keys())
        || journal
            .after
            .keys()
            .any(|key| !FILES.contains(&key.as_str()))
        || journal
            .theme_update
            .keys()
            .any(|key| !THEME.contains(&key.as_str()) || !journal.after.contains_key(key))
        || journal
            .before
            .values()
            .chain(journal.after.values())
            .chain(journal.theme_update.values())
            .any(|value| !valid_image(value))
    {
        return Err(io_error(state, "unsupported migration record"));
    }
    Ok(Some(journal))
}

fn save_journal(state: &Path, journal: &Journal) -> Result<()> {
    let bytes = serde_json::to_vec_pretty(journal).map_err(|error| io_error(state, error))?;
    runtime::atomic_file(state, &bytes).map_err(|error| io_error(state, error))
}

fn read_images(root: &Path, names: &[&str]) -> Result<Images> {
    names
        .iter()
        .map(|&name| Ok((name.into(), read(&target(root, name)?)?)))
        .collect()
}

fn refresh(source: &Path, root: &Path, state: &Path, apply: bool) -> Result<Value> {
    let Some(mut journal) = read_journal(state)? else {
        return Ok(json!({"action":"no SDDM migration"}));
    };
    let sddm = link(SDDM);
    if journal.after.get(ALIAS) != Some(&sddm) || read(&target(root, ALIAS)?)? != sddm {
        return Ok(json!({"action":"SDDM migration inactive"}));
    }
    let current = read_images(root, &THEME)?;
    for (name, image) in &current {
        if !journal.after.contains_key(name)
            || (Some(image) != journal.after.get(name)
                && Some(image) != journal.theme_update.get(name))
        {
            return Ok(json!({"action":"theme customization kept","path":name}));
        }
    }
    let desired = theme(source)?;
    let changed: Vec<_> = THEME
        .into_iter()
        .filter(|&name| current[name] != desired[name])
        .collect();
    if changed.is_empty() && journal.theme_update.is_empty() {
        return Ok(json!({"action":"theme already current"}));
    }
    if apply {
        if !changed.is_empty() {
            journal.after.extend(current.clone());
            journal.theme_update = desired.clone();
            save_journal(state, &journal)?;
            for &name in &changed {
                let path = target(root, name)?;
                if read(&path)? != current[name] {
                    return Err(format!("Later changes preserved: {name}"));
                }
                put(&path, desired[name].as_ref())?;
            }
        }
        journal.after.extend(desired);
        journal.theme_update.clear();
        save_journal(state, &journal)?;
    }
    Ok(
        json!({"action":if apply {"theme refreshed"} else {"theme refresh preview"},"paths":changed}),
    )
}

fn no_custom_config(root: &Path) -> Result<()> {
    let overrides = root.join("etc/sddm.conf.d");
    let mut paths = conf_files(&overrides)?;
    paths.push(root.join("etc/sddm.conf"));
    for path in paths {
        if path == overrides.join("10-vela.conf") {
            continue;
        }
        if let Some(contents) = text(&path)?
            && contents
                .lines()
                .map(str::trim)
                .any(|line| !line.is_empty() && !line.starts_with(['#', ';']))
        {
            return Err(format!(
                "Review existing SDDM configuration first: {}",
                path.display()
            ));
        }
    }
    Ok(())
}

fn conf_files(directory: &Path) -> Result<Vec<PathBuf>> {
    let entries = match fs::read_dir(directory) {
        Ok(entries) => entries,
        Err(error) if error.kind() == std::io::ErrorKind::NotFound => return Ok(Vec::new()),
        Err(error) => return Err(io_error(directory, error)),
    };
    let mut paths = Vec::new();
    for entry in entries {
        let path = entry.map_err(|error| io_error(directory, error))?.path();
        if path
            .extension()
            .is_some_and(|extension| extension == "conf")
        {
            paths.push(path);
        }
    }
    paths.sort();
    Ok(paths)
}

fn vendor_options(root: &Path) -> Result<BTreeMap<String, BTreeMap<String, String>>> {
    let mut sections: BTreeMap<String, BTreeMap<String, String>> = BTreeMap::new();
    for path in conf_files(&root.join("usr/lib/sddm/sddm.conf.d"))? {
        let Some(contents) = text(&path)? else {
            continue;
        };
        let mut section: Option<String> = None;
        let mut previous: Option<(String, usize)> = None;
        for raw in contents.lines() {
            let line = raw.trim();
            if line.is_empty() || line.starts_with(['#', ';']) {
                continue;
            }
            let indent = raw.len() - raw.trim_start().len();
            if let Some(name) = line
                .strip_prefix('[')
                .and_then(|header| header.split_once(']').map(|(name, _)| name))
            {
                section = Some(name.into());
                previous = None;
                continue;
            }
            let name = section
                .as_ref()
                .ok_or_else(|| io_error(&path, "vendor configuration needs a section"))?;
            let options = sections.entry(name.clone()).or_default();
            if let Some((key, earlier)) = &previous
                && indent > *earlier
            {
                let option = options
                    .get_mut(key)
                    .ok_or_else(|| io_error(&path, "invalid continued option"))?;
                option.push('\n');
                option.push_str(line);
                continue;
            }
            let (key, value) = line
                .split_once(['=', ':'])
                .ok_or_else(|| io_error(&path, "vendor configuration needs manual review"))?;
            let key = key.trim().to_ascii_lowercase();
            options.insert(key.clone(), value.trim().into());
            previous = Some((key, indent));
        }
    }
    Ok(sections)
}

fn vendor_policy(root: &Path) -> Result<()> {
    let sections = vendor_options(root)?;
    let option = |section, key| {
        sections
            .get(section)
            .and_then(|options| {
                options
                    .get(key)
                    .or_else(|| sections.get("DEFAULT").and_then(|d| d.get(key)))
            })
            .map(String::as_str)
    };
    let relogin = option("Autologin", "relogin");
    if option("Autologin", "user").is_some_and(|value| !value.trim().is_empty())
        || relogin.is_some_and(|value| {
            !matches!(
                value.to_ascii_lowercase().as_str(),
                "false" | "no" | "off" | "0"
            )
        })
    {
        return Err("Existing automatic login policy needs manual review".into());
    }
    if option("Wayland", "sessioncommand")
        .is_some_and(|value| value != "/usr/share/sddm/scripts/wayland-session")
    {
        return Err("Custom session wrapper needs manual review".into());
    }
    Ok(())
}

fn check_units(root: &Path) -> Result<()> {
    let alias = read(&target(root, ALIAS)?)?;
    if alias.is_some() && alias != link(GREETD) && alias != link(SDDM) {
        return Err("Unexpected display-manager owner; review manually".into());
    }
    if alias == link(GREETD) && !root.join("etc/greetd/config.toml").is_file() {
        return Err("Missing greetd rollback configuration".into());
    }
    let mut pending = vec![root.join("etc/systemd/system")];
    while let Some(directory) = pending.pop() {
        let entries = match fs::read_dir(&directory) {
            Ok(entries) => entries,
            Err(error) if error.kind() == std::io::ErrorKind::NotFound => continue,
            Err(error) => return Err(io_error(&directory, error)),
        };
        for entry in entries {
            let entry = entry.map_err(|error| io_error(&directory, error))?;
            let path = entry.path();
            let file_type = entry.file_type().map_err(|error| io_error(&path, error))?;
            if file_type.is_dir() {
                pending.push(path);
            } else if file_type.is_symlink() && entry.file_name() != "display-manager.service" {
                let link = fs::read_link(&path).map_err(|error| io_error(&path, error))?;
                if link
                    .file_name()
                    .is_some_and(|name| name == "sddm.service" || name == "greetd.service")
                {
                    return Err(format!("Unexpected enablement link: {}", path.display()));
                }
            }
        }
    }
    Ok(())
}

fn check(root: &Path) -> Result<()> {
    for name in [
        "usr/bin/sddm",
        "usr/bin/sddm-greeter-qt6",
        "usr/bin/uwsm",
        "usr/bin/Hyprland",
        "usr/lib/security/pam_gnome_keyring.so",
        "usr/share/wayland-sessions/hyprland.desktop",
        "usr/lib/systemd/system/sddm.service",
    ] {
        if !root.join(name).is_file() {
            return Err(format!("Missing prerequisite: {name}"));
        }
    }
    static AUTH: LazyLock<regex::Regex> = LazyLock::new(|| {
        regex::Regex::new(r"(?m)^-?auth[^\S\n]+optional[^\S\n]+pam_gnome_keyring\.so(?:\s|$)")
            .expect("PAM auth pattern")
    });
    static SESSION: LazyLock<regex::Regex> = LazyLock::new(|| {
        regex::Regex::new(r"(?m)^-?session[^\S\n]+optional[^\S\n]+pam_gnome_keyring\.so[^\S\n]+auto_start(?:\s|$)").expect("PAM session pattern")
    });
    let pam = text(&root.join("etc/pam.d/sddm"))?.unwrap_or_default();
    if !AUTH.is_match(&pam) || !SESSION.is_match(&pam) {
        return Err("Review SDDM PAM: GNOME Keyring hook missing".into());
    }
    no_custom_config(root)?;
    vendor_policy(root)?;
    check_units(root)
}

fn rollback(root: &Path, state: &Path, apply: bool) -> Result<Value> {
    let journal = read_journal(state)?.ok_or_else(|| "No SDDM migration record".to_owned())?;
    let names: Vec<_> = FILES
        .into_iter()
        .filter(|&name| journal.after.contains_key(name))
        .collect();
    let unchanged = |name: &str, current: &Option<Image>| {
        current == &journal.after[name]
            || current == &journal.before[name]
            || journal
                .theme_update
                .get(name)
                .is_some_and(|expected| current == expected)
    };
    for &name in &names {
        if !unchanged(name, &read(&target(root, name)?)?) {
            return Err(format!("Later changes preserved: {name}"));
        }
    }
    if apply {
        // Publish the previous next-boot owner before its supporting files.
        for &name in names.iter().rev() {
            let path = target(root, name)?;
            let current = read(&path)?;
            if !unchanged(name, &current) {
                return Err(format!("Later changes preserved: {name}"));
            }
            if current != journal.before[name] {
                put(&path, journal.before[name].as_ref())?;
            }
        }
        put(state, None)?;
    }
    Ok(json!({"action":"rollback","paths":names}))
}

fn migrate(source: &Path, root: &Path, state: &Path, apply: bool) -> Result<Value> {
    check(root)?;
    let after = payload(source)?;
    let before = read_images(root, &FILES)?;
    if let Some(existing) = read_journal(state)? {
        if existing.after == after && before == after {
            return Ok(json!({"action":"already installed","rollback":state}));
        }
        return Err("Existing migration differs; roll back or review before updating".into());
    }
    for name in FILES.into_iter().filter(|&name| name != ALIAS) {
        if before[name].is_some() && before[name] != after[name] {
            return Err(format!("Existing customization preserved: {name}"));
        }
    }
    if apply {
        let journal = Journal {
            before,
            after,
            theme_update: Images::new(),
        };
        save_journal(state, &journal)?;
        // Publish the new alias only after its configuration and theme are in place.
        for name in FILES {
            let path = target(root, name)?;
            if read(&path)? != journal.before[name] {
                return Err(format!("Later changes preserved: {name}"));
            }
            if let Err(error) = put(&path, journal.after[name].as_ref()) {
                // Keep recovery data if restoring the original files is interrupted.
                rollback(root, state, true)?;
                return Err(error);
            }
        }
    }
    Ok(json!({"action":if apply {"apply"} else {"preview"},"paths":FILES,"rollback":state}))
}

enum Operation {
    Migrate,
    Rollback,
    Refresh,
}
const USAGE: &str =
    "Usage: vela-desktop sddm-migration [--root PATH] [--apply] [--rollback | --refresh-theme]";

pub fn run(source: &Path, args: &[String]) -> Result<()> {
    let mut root = PathBuf::from("/");
    let mut operation = Operation::Migrate;
    let mut apply = false;
    let mut args = args.iter();
    while let Some(arg) = args.next() {
        match arg.as_str() {
            "-h" | "--help" => {
                println!("{USAGE}");
                return Ok(());
            }
            "--root" => root = PathBuf::from(args.next().ok_or(USAGE)?),
            "--apply" => apply = true,
            "--rollback" if matches!(operation, Operation::Migrate) => {
                operation = Operation::Rollback
            }
            "--refresh-theme" if matches!(operation, Operation::Migrate) => {
                operation = Operation::Refresh
            }
            _ => return Err(USAGE.into()),
        }
    }
    let root = root
        .canonicalize()
        .map_err(|error| io_error(&root, error))?;
    let state = target(&root, STATE)?;
    let _lock = if apply
        && (!matches!(operation, Operation::Refresh) || state.exists() || state.is_symlink())
    {
        let path = target(&root, "var/lib/vela/sddm-migration.lock")?;
        let lock = runtime::open_lock(&path).map_err(|error| io_error(&path, error))?;
        rustix::fs::flock(&lock, rustix::fs::FlockOperation::NonBlockingLockExclusive)
            .map_err(|error| io_error(&path, error))?;
        Some(lock)
    } else {
        None
    };
    let result = match operation {
        Operation::Migrate => migrate(source, &root, &state, apply),
        Operation::Rollback => rollback(&root, &state, apply),
        Operation::Refresh => refresh(source, &root, &state, apply),
    }?;
    println!(
        "{}",
        serde_json::to_string_pretty(&result).map_err(|error| error.to_string())?
    );
    Ok(())
}
