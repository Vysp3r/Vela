//! Resolve and initialize the user's preference store before QML reads it.
use crate::runtime::{self, Error};
use serde_json::{Value, json};
use std::{
    fs, io,
    os::unix::fs::{OpenOptionsExt, PermissionsExt},
    path::{Path, PathBuf},
};

const MIGRATION_ERROR: Error = "Preferences migration failed. Original data is preserved; check storage permissions and JSON before retrying.";

fn xdg(variable: &str, default: &str) -> PathBuf {
    std::env::var_os(variable)
        .map(PathBuf::from)
        .filter(|path| path.is_absolute())
        .unwrap_or_else(|| {
            PathBuf::from(std::env::var_os("HOME").unwrap_or_default()).join(default)
        })
}

pub fn initialize(root: &Path) -> Result<Value, Error> {
    let config = xdg("XDG_CONFIG_HOME", ".config");
    let state = xdg("XDG_STATE_HOME", ".local/state");
    let path = initialize_at(root, &config, &state).map_err(|_| MIGRATION_ERROR)?;
    let path = path.to_str().ok_or(MIGRATION_ERROR)?;
    // History is optional. A damaged file must not prevent preferences loading.
    let history = history_path(&state).ok();
    Ok(json!({"path":path, "historyPath":history.as_deref().and_then(Path::to_str)}))
}

fn history_path(state: &Path) -> io::Result<PathBuf> {
    let path = state.join("vela/notifications.json");
    let flags = rustix::fs::OFlags::NOFOLLOW | rustix::fs::OFlags::NONBLOCK;
    match fs::OpenOptions::new()
        .read(true)
        .custom_flags(flags.bits() as i32)
        .open(&path)
    {
        Ok(file) => {
            let metadata = file.metadata()?;
            if !metadata.is_file() || metadata.len() > 1024 * 1024 {
                return Err(io::Error::other("Invalid notification history"));
            }
            if metadata.permissions().mode() & 0o777 != 0o600 {
                file.set_permissions(fs::Permissions::from_mode(0o600))?;
            }
        }
        Err(error) if error.kind() == io::ErrorKind::NotFound => {
            runtime::atomic_file(&path, b"[]")?
        }
        Err(error) => return Err(error),
    }
    Ok(path)
}

fn initialize_at(root: &Path, config: &Path, state: &Path) -> io::Result<PathBuf> {
    let destination = config.join("vela/preferences.json");
    let migration = state.join("vela/migration");
    // Retain the lock name used by older installers, including during an upgrade.
    let _lock = runtime::file_lock(&migration.join("migration.lock"))?;
    let flags = rustix::fs::OFlags::NOFOLLOW | rustix::fs::OFlags::NONBLOCK;
    match fs::OpenOptions::new()
        .read(true)
        .custom_flags(flags.bits() as i32)
        .open(&destination)
    {
        Ok(file) => {
            let metadata = file.metadata()?;
            if !metadata.is_file() {
                return Err(io::Error::other("Unsupported preference store"));
            }
            if metadata.permissions().mode() & 0o777 != 0o600 {
                file.set_permissions(fs::Permissions::from_mode(0o600))?;
            }
            return Ok(destination);
        }
        Err(error) if error.kind() == io::ErrorKind::NotFound => {}
        Err(error) => return Err(error),
    }

    let mut candidates = vec![
        root.join("preferences.json"),
        config.join("quickshell/vela/preferences.json"),
    ];
    if let Ok(manifest) = runtime::read(&state.join("vela/installation.json"))
        && let Ok(previous) = serde_json::from_slice::<Value>(&manifest)
        && let Some(path) = previous["root"]
            .as_str()
            .map(Path::new)
            .filter(|path| path.is_absolute())
    {
        candidates.push(path.join("preferences.json"));
    }
    if let Some(source) = candidates.iter().find(|path| path.is_file()) {
        let data = runtime::read(source).map_err(io::Error::other)?;
        if !serde_json::from_slice::<Value>(&data)?.is_object() {
            return Err(io::Error::other("Invalid legacy preferences"));
        }
        let backup = migration.join(format!("preferences-{}.json", runtime::sha256(&data)));
        if !backup.exists() {
            runtime::atomic_file(&backup, &data)?;
        }
        runtime::atomic_file(&destination, &data)?;
    } else {
        runtime::atomic_file(&destination, b"{\"favorites\":[]}\n")?;
    }
    Ok(destination)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn private_history_rejects_links_and_oversize_files() {
        let state = tempfile::tempdir().unwrap();
        let path = history_path(state.path()).unwrap();
        assert_eq!(fs::read(&path).unwrap(), b"[]");
        assert_eq!(path.metadata().unwrap().permissions().mode() & 0o777, 0o600);
        fs::File::create(&path).unwrap().set_len(1_048_577).unwrap();
        assert!(history_path(state.path()).is_err());
        fs::remove_file(&path).unwrap();
        std::os::unix::fs::symlink(state.path().join("other"), path).unwrap();
        assert!(history_path(state.path()).is_err());
    }

    #[test]
    fn migration_preserves_legacy_bytes_and_prefers_existing_destination() {
        let fixture = tempfile::tempdir().unwrap();
        let root = fixture.path();
        let config = root.join("config");
        let state = root.join("state");
        let legacy = b"{ \"favorites\": [\"my-app\"], \"unknown\": true }\n";
        fs::write(root.join("preferences.json"), legacy).unwrap();
        let destination = initialize_at(root, &config, &state).unwrap();
        let backup = state.join(format!(
            "vela/migration/preferences-{}.json",
            runtime::sha256(legacy)
        ));
        assert_eq!(fs::read(backup).unwrap(), legacy);
        fs::write(&destination, b"{}").unwrap();
        fs::set_permissions(&destination, fs::Permissions::from_mode(0o644)).unwrap();
        assert_eq!(initialize_at(root, &config, &state).unwrap(), destination);
        assert_eq!(fs::read(&destination).unwrap(), b"{}");
        assert_eq!(
            destination.metadata().unwrap().permissions().mode() & 0o777,
            0o600
        );
        fs::remove_file(&destination).unwrap();
        std::os::unix::fs::symlink(root.join("preferences.json"), destination).unwrap();
        assert!(initialize_at(root, &config, &state).is_err());
    }
}
