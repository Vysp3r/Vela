//! Explicit font/icon choices. Reads never change desktop configuration.
use crate::runtime::{self, Error};
use gio::{glib, prelude::*};
use serde::Deserialize;
use serde_json::{Value, json};
use std::{
    collections::{BTreeMap, HashMap, HashSet},
    io::Write,
    path::{Path, PathBuf},
};

#[derive(Deserialize)]
#[serde(tag = "action", rename_all = "lowercase", deny_unknown_fields)]
enum Request {
    Read {
        icons: Vec<String>,
    },
    Icons {
        theme: String,
        icons: Vec<String>,
    },
    Apply {
        family: String,
        size: f64,
        theme: String,
        icons: Vec<String>,
    },
}

fn valid_text(value: &str) -> bool {
    !value.trim().is_empty() && value.len() <= 200 && !value.chars().any(char::is_control)
}
fn valid_theme(value: &str) -> bool {
    valid_text(value)
        && value != "."
        && value != ".."
        && !value.contains('/')
        && !value.contains('\\')
}
fn settings(backend: Option<&gio::SettingsBackend>) -> Result<gio::Settings, Error> {
    crate::appearance::interface_settings(backend, &["font-name", "icon-theme"])
}
fn keyfile(path: &Path) -> Option<glib::KeyFile> {
    let data = String::from_utf8(runtime::read(path).ok()?).ok()?;
    let file = glib::KeyFile::new();
    file.load_from_data(&data, glib::KeyFileFlags::NONE).ok()?;
    Some(file)
}
fn icon_roots() -> Vec<PathBuf> {
    let home = PathBuf::from(std::env::var_os("HOME").unwrap_or_default());
    let mut paths = vec![home.join(".icons")];
    let data = std::env::var_os("XDG_DATA_HOME")
        .map(PathBuf::from)
        .unwrap_or_else(|| home.join(".local/share"));
    paths.push(data.join("icons"));
    for dir in std::env::split_paths(
        &std::env::var_os("XDG_DATA_DIRS").unwrap_or_else(|| "/usr/local/share:/usr/share".into()),
    ) {
        if dir.is_absolute() {
            paths.push(dir.join("icons"));
        }
    }
    paths
}
fn themes(settings: &gio::Settings, roots: &[PathBuf]) -> BTreeMap<String, String> {
    let current = settings.string("icon-theme");
    let default = settings.default_value("icon-theme");
    let default = default.as_ref().and_then(|value| value.str());
    let mut found = BTreeMap::new();
    for root in roots {
        let Ok(entries) = std::fs::read_dir(root) else {
            continue;
        };
        for entry in entries.flatten().take(1024) {
            let id = entry.file_name().to_string_lossy().into_owned();
            if !valid_theme(&id) || found.contains_key(&id) {
                continue;
            }
            let Some(file) = keyfile(&entry.path().join("index.theme")) else {
                continue;
            };
            // Cursor-only themes do not advertise icon directories.
            if file.string("Icon Theme", "Directories").is_err() {
                continue;
            }
            // Adwaita can be installed as a hidden base theme and still be the
            // desktop's default. Retain explicit choices of hidden themes too.
            if file.boolean("Icon Theme", "Hidden").unwrap_or(false)
                && id != current
                && Some(id.as_str()) != default
            {
                continue;
            }
            found.insert(
                id.clone(),
                file.string("Icon Theme", "Name")
                    .map(|s| s.to_string())
                    .unwrap_or(id),
            );
        }
    }
    found
}
fn theme_dirs(roots: &[PathBuf], theme: &str, seen: &mut Vec<String>, dirs: &mut Vec<PathBuf>) {
    if !valid_theme(theme) || seen.iter().any(|s| s == theme) || seen.len() >= 32 {
        return;
    }
    seen.push(theme.to_owned());
    let mut inherited = Vec::new();
    // A theme can be split between the user's and system icon roots.
    let Some(file) = roots
        .iter()
        .find_map(|root| keyfile(&root.join(theme).join("index.theme")))
    else {
        return;
    };
    let names = format!(
        "{},{}",
        file.string("Icon Theme", "Directories").unwrap_or_default(),
        file.string("Icon Theme", "ScaledDirectories")
            .unwrap_or_default()
    );
    let mut ranked = Vec::new();
    for name in names
        .split(',')
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .take(2048)
    {
        if Path::new(name).is_absolute()
            || Path::new(name)
                .components()
                .any(|c| c == std::path::Component::ParentDir)
        {
            continue;
        }
        let size = file.integer(name, "Size").unwrap_or(48).clamp(1, 4096);
        let scale = file.integer(name, "Scale").unwrap_or(1).clamp(1, 8);
        let target = 48;
        let kind = file.string(name, "Type").unwrap_or_default();
        let distance = if kind == "Scalable" {
            let min = file.integer(name, "MinSize").unwrap_or(size).clamp(1, 4096) * scale;
            let max = file.integer(name, "MaxSize").unwrap_or(size).clamp(1, 4096) * scale;
            (min - target).max(0) + (target - max).max(0)
        } else {
            (size * scale - target).abs()
        };
        ranked.push((distance, name));
    }
    ranked.sort_by_key(|(distance, _)| *distance);
    for (_, name) in ranked {
        for root in roots {
            dirs.push(root.join(theme).join(name));
        }
    }
    if let Ok(parents) = file.string("Icon Theme", "Inherits") {
        inherited.extend(parents.split(',').map(str::trim).map(str::to_owned));
    }
    for parent in inherited {
        theme_dirs(roots, &parent, seen, dirs);
    }
}
fn icon_dirs(roots: &[PathBuf], theme: &str) -> Vec<PathBuf> {
    let mut dirs = Vec::new();
    let mut seen = Vec::new();
    theme_dirs(roots, theme, &mut seen, &mut dirs);
    theme_dirs(roots, "hicolor", &mut seen, &mut dirs);
    dirs.extend(roots.iter().cloned());
    dirs.push(PathBuf::from("/usr/share/pixmaps"));
    // Preserve the first spelling and precedence. Don't canonicalize symlinks.
    let mut unique = HashSet::new();
    dirs.retain(|dir| unique.insert(dir.clone()) && dir.is_dir());
    dirs
}

fn find_icon(dirs: &[PathBuf], name: &str) -> Option<String> {
    let files = ["svg", "png", "xpm"].map(|ext| format!("{name}.{ext}"));
    for dir in dirs {
        for file in &files {
            let path = dir.join(file);
            if path.is_file() {
                return glib::filename_to_uri(&path, None)
                    .ok()
                    .map(|uri| uri.to_string());
            }
        }
    }
    None
}

#[derive(Default)]
pub struct IconLookup {
    theme: Option<String>,
    dirs: Vec<PathBuf>,
}

fn resolve_batch(
    dirs: &[PathBuf],
    icons: &[String],
    mut budget: usize,
) -> (BTreeMap<String, String>, usize) {
    let mut resolved = BTreeMap::new();
    let mut lookups = HashMap::new();
    for (index, icon) in icons.iter().enumerate() {
        let mut name = icon.as_str();
        loop {
            if let Some(uri) = lookups.entry(name).or_insert_with(|| find_icon(dirs, name)) {
                // Validated names have no controls. GLib percent-encodes URI
                // quotes and backslashes. Include quotes, colon and comma.
                let Some(left) = budget.checked_sub(2 * icon.len() + uri.len() + 6) else {
                    return (resolved, index);
                };
                budget = left;
                resolved.insert(icon.clone(), uri.clone());
                break;
            }
            let Some((shorter, _)) = name.rsplit_once('-') else {
                break;
            };
            name = shorter;
        }
    }
    (resolved, icons.len())
}

fn snapshot(settings: &gio::Settings, mut available: BTreeMap<String, String>) -> Value {
    let font = settings.string("font-name");
    let (family, size) = font
        .rsplit_once(' ')
        .and_then(|(family, size)| size.parse::<f64>().ok().map(|size| (family, size)))
        .unwrap_or((&font, 11.0));
    let theme = settings.string("icon-theme");
    // Preserve a current, missing theme as a visible choice, without inventing an installed theme.
    available
        .entry(theme.to_string())
        .or_insert_with(|| format!("{theme} (unavailable)"));
    let themes: Vec<_> = available
        .into_iter()
        .map(|(id, name)| json!({"id": id, "name": name}))
        .collect();
    json!({"family":family,"size":size,"theme":theme.as_str(),"themes":themes})
}

// Patch only named keys; retain other keys, comments, groups and palette choices.
fn ini_set(source: &str, group: &str, key: &str, value: &str) -> String {
    let mut lines: Vec<String> = source.lines().map(str::to_owned).collect();
    let heading = format!("[{group}]");
    let start = lines.iter().position(|line| line.trim() == heading);
    if let Some(start) = start {
        let end = (start + 1..lines.len())
            .find(|&i| lines[i].trim().starts_with('['))
            .unwrap_or(lines.len());
        let mut replaced = false;
        for line in &mut lines[start + 1..end] {
            if line
                .split_once('=')
                .is_some_and(|(name, _)| name.trim() == key)
            {
                *line = format!("{key}={value}");
                replaced = true;
            }
        }
        if !replaced {
            lines.insert(end, format!("{key}={value}"));
        }
    } else {
        if !lines.is_empty() {
            lines.push(String::new());
        }
        lines.extend([heading, format!("{key}={value}")]);
    }
    lines.join("\n") + "\n"
}
struct Change {
    path: PathBuf,
    old: Option<Vec<u8>>,
    staged: tempfile::NamedTempFile,
}
fn stage(path: PathBuf, values: &[(&str, &str, String)]) -> Result<Change, Error> {
    let old = match std::fs::symlink_metadata(&path) {
        Ok(meta) if meta.is_file() => Some(runtime::read(&path)?),
        Ok(_) => {
            return Err(
                "Appearance configuration must be a regular file; linked settings were preserved.",
            );
        }
        Err(error) if error.kind() == std::io::ErrorKind::NotFound => None,
        Err(_) => return Err("Appearance configuration could not be read."),
    };
    let mut text = String::from_utf8(old.clone().unwrap_or_default())
        .map_err(|_| "Appearance configuration is not UTF-8.")?;
    if !text.is_empty() {
        let file = glib::KeyFile::new();
        file.load_from_data(&text, glib::KeyFileFlags::KEEP_COMMENTS)
            .map_err(|_| "Appearance configuration is invalid; original data was preserved.")?;
    }
    for (group, key, value) in values {
        text = ini_set(&text, group, key, value);
    }
    let parent = path.parent().ok_or("Appearance path unavailable.")?;
    std::fs::create_dir_all(parent).map_err(|_| "Appearance directory could not be created.")?;
    let mut staged = tempfile::NamedTempFile::new_in(parent)
        .map_err(|_| "Appearance configuration is not writable.")?;
    staged
        .write_all(text.as_bytes())
        .and_then(|()| staged.as_file().sync_all())
        .map_err(|_| "Appearance configuration could not be staged.")?;
    Ok(Change { path, old, staged })
}
fn restore(path: &Path, old: Option<&[u8]>) -> Result<(), Error> {
    if let Some(old) = old {
        let mut file =
            tempfile::NamedTempFile::new_in(path.parent().ok_or("Appearance path unavailable.")?)
                .map_err(|_| "Appearance rollback failed.")?;
        file.write_all(old)
            .map_err(|_| "Appearance rollback failed.")?;
        file.persist(path)
            .map_err(|_| "Appearance rollback failed.")?;
    } else {
        std::fs::remove_file(path).map_err(|_| "Appearance rollback failed.")?;
    }
    Ok(())
}
fn apply(
    settings: &gio::Settings,
    config: &Path,
    family: &str,
    size: f64,
    theme: &str,
) -> Result<(), Error> {
    if !settings.is_writable("font-name") || !settings.is_writable("icon-theme") {
        return Err("Desktop font or icon settings are read-only.");
    }
    let font = format!("{family} {size}");
    let mut changes = Vec::new();
    for toolkit in ["gtk-3.0", "gtk-4.0"] {
        changes.push(stage(
            config.join(toolkit).join("settings.ini"),
            &[
                ("Settings", "gtk-font-name", font.clone()),
                ("Settings", "gtk-icon-theme-name", theme.to_owned()),
            ],
        )?);
    }
    // Respect the selected Qt platform integration; never change session environment.
    for toolkit in ["qt5ct", "qt6ct"] {
        let path = config.join(toolkit).join(format!("{toolkit}.conf"));
        if path.exists() || runtime::installed(toolkit) {
            let qt_font = format!("\"{family},{size},-1,5,400,0,0,0,0,0,0,0,0,0,0,0,1,,0,0\"");
            changes.push(stage(
                path,
                &[
                    ("Appearance", "icon_theme", theme.to_owned()),
                    ("Fonts", "general", qt_font),
                ],
            )?);
        }
    }
    let old_font = settings.string("font-name");
    let old_theme = settings.string("icon-theme");
    let mut published = Vec::new();
    let result = (|| {
        for change in changes {
            change
                .staged
                .persist(&change.path)
                .map_err(|_| "Appearance configuration could not be saved.")?;
            published.push((change.path, change.old));
        }
        settings
            .set_string("font-name", &font)
            .map_err(|_| "Desktop font could not be saved.")?;
        settings
            .set_string("icon-theme", theme)
            .map_err(|_| "Desktop icon theme could not be saved.")?;
        gio::Settings::sync();
        Ok(())
    })();
    if result.is_err() {
        let mut restored = settings.set_string("font-name", &old_font).is_ok()
            && settings.set_string("icon-theme", &old_theme).is_ok();
        gio::Settings::sync();
        for (path, old) in published.iter().rev() {
            restored &= restore(path, old.as_deref()).is_ok();
        }
        if !restored {
            return Err(
                "Appearance update failed and could not fully restore previous settings. Check toolkit configuration permissions.",
            );
        }
    }
    result
}
fn resolve_style(
    settings: &gio::Settings,
    roots: &[PathBuf],
    request: Request,
    lookup: &mut IconLookup,
) -> Result<Value, Error> {
    let continuation = matches!(request, Request::Icons { .. });
    let (mut data, icons) = match request {
        Request::Icons { theme, icons } => {
            if lookup.theme.as_ref() != Some(&theme) || settings.string("icon-theme") != theme {
                return Err("Icon theme changed. Refresh appearance settings.");
            }
            (json!({"theme":theme}), icons)
        }
        Request::Read { icons } => (snapshot(settings, themes(settings, roots)), icons),
        Request::Apply {
            family,
            size,
            theme,
            icons,
        } => {
            let available = themes(settings, roots);
            if !available.contains_key(&theme) {
                return Err(
                    "The selected icon theme is no longer installed. Reopen Color Scheme to reload choices.",
                );
            }
            // Only a different selection can change hidden-theme eligibility.
            let changed = settings.string("icon-theme") != theme;
            if serde_json::to_vec(&available).map_or(true, |v| {
                v.len() + available.len() * 24 + 2048 > crate::protocol::LIMIT
            }) {
                return Err("Theme metadata too large.");
            }
            apply(settings, &runtime::config_home(), &family, size, &theme)?;
            let choices = if changed {
                themes(settings, roots)
            } else {
                available
            };
            (snapshot(settings, choices), icons)
        }
    };
    if !continuation {
        let theme = data["theme"].as_str().unwrap_or_default();
        lookup.theme = (!icons.is_empty()).then(|| theme.to_owned());
        lookup.dirs = if icons.is_empty() {
            Vec::new()
        } else {
            icon_dirs(roots, theme)
        };
    }
    // Reserve the response envelope (including a u64 ID), processed count
    // and newline. Continue long URI lists without repeating the mutation.
    let overhead = serde_json::to_vec(&data)
        .map_err(|_| "Invalid theme metadata.")?
        .len()
        + 256;
    let budget = crate::protocol::LIMIT
        .checked_sub(overhead)
        .ok_or("Theme metadata too large.")?;
    let (paths, count) = resolve_batch(&lookup.dirs, &icons, budget);
    data["icons"] = Value::Object(
        paths
            .into_iter()
            .map(|(k, v)| (k, Value::String(v)))
            .collect(),
    );
    data["processed"] = json!(count);
    Ok(data)
}

pub async fn request(params: Value, lookup: &mut IconLookup) -> Result<Value, Error> {
    let request: Request =
        serde_json::from_value(params).map_err(|_| "Invalid font or icon request.")?;
    let icons = match &request {
        Request::Read { icons } | Request::Apply { icons, .. } | Request::Icons { icons, .. } => {
            icons
        }
    };
    if icons.len() > 4096 || icons.iter().any(|s| !valid_theme(s)) {
        return Err("Invalid icon names.");
    }
    if let Request::Apply {
        family,
        size,
        theme,
        ..
    } = &request
        && (!valid_text(family)
            || family.contains([',', '"', '\\', '='])
            || !size.is_finite()
            || !(8.0..=20.0).contains(size)
            || !valid_theme(theme)
            || theme.contains(['=', '"']))
    {
        return Err("Choose a valid font, size (8–20 pt), and installed icon theme.");
    }
    let mut active = std::mem::take(lookup);
    let (result, next) = tokio::task::spawn_blocking(move || {
        let result = settings(None)
            .and_then(|settings| resolve_style(&settings, &icon_roots(), request, &mut active));
        (result, active)
    })
    .await
    .map_err(|_| "Fonts and icons could not be updated.")?;
    *lookup = next;
    result
}

#[cfg(test)]
mod tests {
    use super::*;
    fn resolve_icons(roots: &[PathBuf], theme: &str, icons: &[String]) -> BTreeMap<String, String> {
        resolve_batch(&icon_dirs(roots, theme), icons, crate::protocol::LIMIT).0
    }
    #[test]
    fn installed_hidden_default_and_current_themes_remain_selectable() {
        let backend = gio::memory_settings_backend_new();
        let settings = settings(Some(&backend)).unwrap();
        let default = settings.default_value("icon-theme").unwrap();
        let default = default.str().unwrap();
        settings.set_string("icon-theme", "FixtureCurrent").unwrap();
        let dir = tempfile::tempdir().unwrap();
        for id in [default, "FixtureCurrent", "FixtureInherited"] {
            let path = dir.path().join(id);
            std::fs::create_dir(&path).unwrap();
            std::fs::write(
                path.join("index.theme"),
                format!("[Icon Theme]\nName={id}\nDirectories=16x16/apps\nHidden=true\n"),
            )
            .unwrap();
        }
        let roots = [dir.path().to_owned()];
        let choices = themes(&settings, &roots);
        assert_eq!(choices.get(default).unwrap(), default);
        assert_eq!(choices["FixtureCurrent"], "FixtureCurrent");
        assert!(!choices.contains_key("FixtureInherited"));
        let style = snapshot(&settings, choices);
        assert!(
            style["themes"]
                .as_array()
                .unwrap()
                .contains(&json!({"id": "FixtureCurrent", "name": "FixtureCurrent"}))
        );
    }
    #[test]
    fn only_explicit_keys_change_and_linked_files_are_preserved() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("settings.ini");
        let original = "# private\n[Settings]\ngtk-theme-name=Private\ngtk-font-name=Old 10\ngtk-icon-theme-name=Old\n[Other]\nkey=value\n";
        std::fs::write(&path, original).unwrap();
        let change = stage(
            path.clone(),
            &[("Settings", "gtk-font-name", "New 12".into())],
        )
        .unwrap();
        assert_eq!(std::fs::read_to_string(&path).unwrap(), original);
        change.staged.persist(&path).unwrap();
        assert_eq!(
            std::fs::read_to_string(&path).unwrap(),
            original.replace("Old 10", "New 12")
        );
        let link = dir.path().join("linked.ini");
        std::os::unix::fs::symlink(&path, &link).unwrap();
        assert!(stage(link, &[]).is_err());
    }
    #[test]
    fn private_apply_preserves_palettes_cursor_and_fixed_font() {
        let backend = gio::memory_settings_backend_new();
        let settings = settings(Some(&backend)).unwrap();
        settings.set_string("gtk-theme", "Private").unwrap();
        settings
            .set_string("cursor-theme", "Private cursor")
            .unwrap();
        let dir = tempfile::tempdir().unwrap();
        std::fs::create_dir(dir.path().join("qt6ct")).unwrap();
        let qt = dir.path().join("qt6ct/qt6ct.conf");
        std::fs::write(
            &qt,
            "[Appearance]\ncustom_palette=true\nstyle=Fusion\n[Fonts]\nfixed=Monospace\n",
        )
        .unwrap();
        apply(&settings, dir.path(), "Adwaita Sans", 12.0, "Adwaita").unwrap();
        assert_eq!(settings.string("font-name"), "Adwaita Sans 12");
        assert_eq!(settings.string("icon-theme"), "Adwaita");
        assert_eq!(settings.string("gtk-theme"), "Private");
        assert_eq!(settings.string("cursor-theme"), "Private cursor");
        let qt = std::fs::read_to_string(qt).unwrap();
        assert!(qt.contains("custom_palette=true\nstyle=Fusion"));
        assert!(qt.contains("fixed=Monospace"));
        assert!(qt.contains("general=\"Adwaita Sans,12,"));
        assert!(
            std::fs::read_to_string(dir.path().join("gtk-4.0/settings.ini"))
                .unwrap()
                .contains("gtk-icon-theme-name=Adwaita")
        );
    }
    #[test]
    fn preparation_failure_does_not_publish_other_files_or_gsettings() {
        let backend = gio::memory_settings_backend_new();
        let settings = settings(Some(&backend)).unwrap();
        let before = settings.string("font-name");
        let dir = tempfile::tempdir().unwrap();
        std::fs::create_dir(dir.path().join("gtk-3.0")).unwrap();
        std::fs::create_dir(dir.path().join("gtk-4.0")).unwrap();
        let first = dir.path().join("gtk-3.0/settings.ini");
        std::fs::write(&first, "[Settings]\nprivate=keep\n").unwrap();
        std::fs::write(dir.path().join("gtk-4.0/settings.ini"), "invalid").unwrap();
        assert!(apply(&settings, dir.path(), "Adwaita Sans", 12.0, "Adwaita").is_err());
        assert_eq!(
            std::fs::read_to_string(first).unwrap(),
            "[Settings]\nprivate=keep\n"
        );
        assert_eq!(settings.string("font-name"), before);
    }
    #[test]
    fn inherited_icons_split_roots_cycles_and_encoded_paths() {
        let dir = tempfile::tempdir().unwrap();
        let roots = vec![dir.path().join("user"), dir.path().join("system")];
        for (root, theme, inherits) in [
            (&roots[0], "Child", "Parent"),
            (&roots[1], "Parent", "Child"),
        ] {
            std::fs::create_dir_all(root.join(theme).join("48x48/apps")).unwrap();
            std::fs::write(root.join(theme).join("index.theme"), format!("[Icon Theme]\nName={theme}\nDirectories=48x48/apps\nInherits={inherits}\n[48x48/apps]\nSize=48\nType=Fixed\n")).unwrap();
        }
        let app_dir = roots[1].join("Child/48x48/apps");
        std::fs::create_dir_all(&app_dir).unwrap();
        std::fs::write(app_dir.join("app #1.svg"), "svg").unwrap();
        std::fs::write(roots[1].join("Parent/48x48/apps/inherited.png"), "png").unwrap();
        let icons = resolve_icons(
            &roots,
            "Child",
            &["app #1".into(), "inherited".into(), "missing".into()],
        );
        assert!(icons["app #1"].contains("app%20%231.svg"));
        assert!(icons["inherited"].ends_with("Parent/48x48/apps/inherited.png"));
        assert!(!icons.contains_key("missing"));
    }
    #[tokio::test]
    async fn invalid_requests_are_rejected_without_configuration_access() {
        for value in [
            json!({"action":"read","icons":["../escape"]}),
            json!({"action":"apply","family":"Injected\nkey=value","size":12,"theme":"Adwaita","icons":[]}),
            json!({"action":"apply","family":"Sans","size":99,"theme":"Adwaita","icons":[]}),
        ] {
            assert!(request(value, &mut IconLookup::default()).await.is_err());
        }
    }

    #[test]
    fn continuation_checks_theme_and_bounds_expanded_urls() {
        let backend = gio::memory_settings_backend_new();
        let settings = settings(Some(&backend)).unwrap();
        settings.set_string("icon-theme", "Fixture").unwrap();
        let dir = tempfile::tempdir().unwrap();
        let mut root = dir.path().to_owned();
        for _ in 0..5 {
            root.push(" ".repeat(200));
        }
        std::fs::create_dir_all(&root).unwrap();
        std::fs::write(root.join("灯.svg"), "svg").unwrap();
        let names: Vec<_> = (0..4096).map(|i| format!("灯-{i}")).collect();
        let mut lookup = IconLookup::default();
        let roots = [root];
        let mut start = 0;
        while start < names.len() {
            let icons = names[start..].to_vec();
            let request = if start == 0 {
                Request::Read { icons }
            } else {
                Request::Icons {
                    theme: "Fixture".into(),
                    icons,
                }
            };
            let data = resolve_style(&settings, &roots, request, &mut lookup).unwrap();
            let count = data["processed"].as_u64().unwrap() as usize;
            assert!(count > 0 && count < names.len());
            assert_eq!(data["icons"].as_object().unwrap().len(), count);
            assert!(serde_json::to_vec(&data).unwrap().len() + 100 < crate::protocol::LIMIT);
            start += count;
        }
        settings.set_string("icon-theme", "Changed").unwrap();
        assert!(
            resolve_style(
                &settings,
                &roots,
                Request::Icons {
                    theme: "Fixture".into(),
                    icons: names
                },
                &mut lookup
            )
            .is_err()
        );
    }

    #[test]
    fn ordered_directories_and_batch_local_fallbacks() {
        let dir = tempfile::tempdir().unwrap();
        let roots = ["user", "system"].map(|r| dir.path().join(r));
        for root in &roots {
            for sub in ["small", "scalable", "fixed"] {
                std::fs::create_dir_all(root.join("Fixture").join(sub)).unwrap();
            }
        }
        let user = roots[0].join("Fixture");
        let system = roots[1].join("Fixture");
        std::fs::write(system.join("index.theme"),"[Icon Theme]\nDirectories=small,scalable,fixed,missing,../unsafe\nScaledDirectories=scalable\n[small]\nSize=16\n[scalable]\nType=Scalable\nMinSize=32\nMaxSize=64\n[fixed]\nSize=24\nScale=2\n").unwrap();
        let dirs = icon_dirs(&roots, "Fixture");
        assert_eq!(
            dirs[..6],
            ["scalable", "fixed", "small"]
                .map(|d| [user.join(d), system.join(d)])
                .concat()
        );
        assert_eq!(dirs.iter().filter(|p| p.ends_with("scalable")).count(), 2);
        for name in ["fixed/app.svg", "scalable/app.svg", "small/app.svg"] {
            std::fs::write(system.join(name), "svg").unwrap();
        }
        for ext in ["xpm", "png"] {
            std::fs::write(user.join(format!("scalable/app.{ext}")), ext).unwrap();
        }
        let names = ["app-one", "app-two", "velaLate-a", "velaLate-b"].map(String::from);
        let first = resolve_icons(&roots, "Fixture", &names);
        assert_eq!(first.len(), 2);
        assert!(first["app-one"].ends_with("/user/Fixture/scalable/app.png"));
        assert_eq!(first["app-one"], first["app-two"]);
        std::fs::create_dir(user.join("missing")).unwrap();
        std::fs::write(user.join("missing/velaLate.xpm"), "xpm").unwrap();
        std::fs::write(user.join("scalable/app.svg"), "svg").unwrap();
        let next = resolve_icons(&roots, "Fixture", &names);
        assert!(next["app-one"].ends_with("/scalable/app.svg"));
        assert!(next["velaLate-b"].ends_with("/missing/velaLate.xpm"));
    }

    #[test]
    fn sparse_theme_workloads() {
        use rustix::time::{ClockId, clock_gettime};
        let dir = tempfile::tempdir().unwrap();
        let roots = ["user", "local", "system"].map(|r| dir.path().join(r));
        let theme = roots[2].join("Sparse");
        let dirs: Vec<_> = (0..20).map(|i| format!("apps{i}")).collect();
        for name in dirs.iter().step_by(5) {
            std::fs::create_dir_all(theme.join(name)).unwrap();
        }
        std::fs::write(
            theme.join("index.theme"),
            format!(
                "[Icon Theme]\nDirectories={}\nScaledDirectories=apps0\n",
                dirs.join(",")
            ),
        )
        .unwrap();
        let hits: Vec<_> = (0..128).map(|i| format!("velaFixture{i}")).collect();
        for (i, name) in hits.iter().enumerate() {
            std::fs::write(theme.join(format!("apps{}/{name}.png", i % 4 * 5)), "png").unwrap();
        }
        let cpu = || {
            let t = clock_gettime(ClockId::ProcessCPUTime);
            t.tv_sec * 1_000_000 + t.tv_nsec / 1000
        };
        let measure = std::env::var_os("VELA_ICON_BENCH").is_some();
        for stride in [1, 2, 129] {
            let names: Vec<_> = hits
                .iter()
                .enumerate()
                .map(|(i, name)| {
                    if (i + 1) % stride == 0 {
                        name.clone()
                    } else {
                        format!("velaMissing-{i}")
                    }
                })
                .collect();
            let mut samples = Vec::new();
            for i in 0..if measure { 23 } else { 1 } {
                let start = std::time::Instant::now();
                let before = cpu();
                let found = resolve_icons(&roots, "Sparse", &names);
                let used = cpu() - before;
                if i >= 3 {
                    samples.push((start.elapsed().as_micros(), used));
                }
                assert_eq!(found.len(), 128 / stride);
                for (i, name) in hits.iter().enumerate() {
                    if (i + 1) % stride == 0 {
                        assert!(found[name].ends_with(&format!("/apps{}/{name}.png", i % 4 * 5)));
                    }
                }
            }
            if measure {
                samples.sort();
                println!(
                    "{} hits: wall median/p95 us {}/{}, total CPU us {}",
                    128 / stride,
                    samples[10].0,
                    samples[18].0,
                    samples.iter().map(|v| v.1).sum::<i64>()
                );
            }
        }
    }
}
