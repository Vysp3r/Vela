use crate::{Result, atomic, capture, input, output, remove, status, timeout, xdg};
use clap::Args;
use serde::{Deserialize, Serialize};
use serde_json::Value;
use sha2::{Digest, Sha256};
use std::fs::{self, File, OpenOptions};
use std::io::{self, Write};
use std::os::unix::fs::{PermissionsExt, symlink};
use std::os::unix::process::CommandExt;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};

const BACKENDS: [&str; 3] = ["vela-backend", "vela-tray-bridge", "vela-email-notifier"];

#[derive(Args)]
pub struct Options {
    /// Only manage files; do not contact systemd
    #[arg(long)]
    no_service: bool,
    /// Update from this checkout without fetching
    #[arg(long)]
    local: bool,
}

#[derive(PartialEq)]
pub enum Action {
    Install,
    Update,
    Uninstall,
}

#[derive(Deserialize, Serialize)]
struct Installation {
    root: PathBuf,
    links: Vec<Link>,
}

#[derive(Deserialize, Serialize)]
struct Link {
    path: PathBuf,
    target: PathBuf,
    backup: Option<PathBuf>,
}

impl Installation {
    fn load(root: &Path, manifest: &Path) -> Result<Self> {
        let data: Self = match fs::read(manifest) {
            Ok(bytes) => serde_json::from_slice(&bytes)?,
            Err(error) if error.kind() == io::ErrorKind::NotFound => Self {
                root: root.into(),
                links: Vec::new(),
            },
            Err(error) => return Err(error.into()),
        };
        if data.root != root {
            return Err(format!(
                "Another checkout owns this installation: {}. Uninstall it first.",
                data.root.display()
            )
            .into());
        }
        Ok(data)
    }

    fn save(&self, manifest: &Path) -> Result<()> {
        atomic(manifest, |file| {
            serde_json::to_writer_pretty(&mut *file, self)?;
            writeln!(file)?;
            Ok(())
        })
    }

    fn verify(&self, action: &str) -> Result<()> {
        for entry in &self.links {
            if exists(&entry.path)? && !owned(&entry.path, &entry.target) {
                return Err(format!(
                    "Refusing to {action} changed installation path: {}",
                    entry.path.display()
                )
                .into());
            }
        }
        Ok(())
    }
}

fn exists(path: &Path) -> io::Result<bool> {
    match path.symlink_metadata() {
        Ok(_) => Ok(true),
        Err(error) if error.kind() == io::ErrorKind::NotFound => Ok(false),
        Err(error) => Err(error),
    }
}

fn owned(path: &Path, target: &Path) -> bool {
    let Ok(link) = path.read_link() else {
        return false;
    };
    link == target
        || matches!((path.canonicalize(), target.canonicalize()), (Ok(a), Ok(b)) if a == b)
}

fn move_path(source: &Path, destination: &Path) -> Result<()> {
    match fs::rename(source, destination) {
        Ok(()) => Ok(()),
        Err(error) if error.kind() == io::ErrorKind::CrossesDevices => status(
            Command::new("mv")
                .arg("-T")
                .arg("--")
                .arg(source)
                .arg(destination),
        ),
        Err(error) => Err(error.into()),
    }
}

fn systemctl(args: &[&str]) -> Command {
    let mut command = Command::new("systemctl");
    command.arg("--user").args(args);
    command
}

pub fn manage(root: &Path, action: Action, options: Options) -> Result<()> {
    if !options.no_service {
        let result = systemctl(&["show-environment"])
            .stdout(Stdio::null())
            .status();
        match result {
            Err(error) if error.kind() == io::ErrorKind::NotFound => {
                return Err(
                    "systemctl is required; use --no-service for a manual installation.".into(),
                );
            }
            Ok(result) if result.success() => {}
            Ok(_) => return Err("Could not contact the systemd user manager.".into()),
            Err(error) => return Err(error.into()),
        }
    }
    let state = xdg("STATE", ".local/state")?.join("vela");
    fs::create_dir_all(&state)?;
    let lock = OpenOptions::new()
        .create(true)
        .truncate(false)
        .write(true)
        .open(state.join("install.lock"))?;
    lock.lock()?;
    let manifest = state.join("installation.json");
    let mut data = Installation::load(root, &manifest)?;
    if action == Action::Uninstall {
        return uninstall(&mut data, &manifest, options.no_service);
    }
    data.verify("replace")?;
    if action == Action::Update && !options.local {
        update(root)?;
        // The candidate owns deployment after the fast-forward. Release the lock
        // before entering its installer so it can acquire the same journal lock.
        drop(lock);
        let mut installer = Command::new(root.join("install.sh"));
        if options.no_service {
            installer.arg("--no-service");
        }
        return Err(installer.exec().into());
    }

    build(root)?;
    let storage: Value = serde_json::from_slice(
        &output(
            timeout("15s", root.join(".local/bin/vela-backend"))
                .arg("preferences")
                .arg(root),
        )?
        .stdout,
    )?;
    if storage["path"].as_str().is_none_or(str::is_empty) {
        return Err(storage["error"]
            .as_str()
            .unwrap_or("Preferences storage unavailable.")
            .to_owned()
            .into());
    }
    let config = xdg("CONFIG", ".config")?;
    for (source, dest) in [
        (root.to_owned(), config.join("quickshell/vela")),
        (
            root.join("systemd/vela.service"),
            config.join("systemd/user/vela.service"),
        ),
    ] {
        if !data.links.iter().any(|entry| entry.path == dest) {
            let backup = state.join("backups").join(data.links.len().to_string());
            if exists(&backup)? {
                return Err(format!("Backup already exists: {}", backup.display()).into());
            }
            let has_backup = exists(&dest)? && !owned(&dest, &source);
            data.links.push(Link {
                path: dest.clone(),
                target: source.clone(),
                backup: has_backup.then(|| backup.clone()),
            });
            data.save(&manifest)?;
            if has_backup {
                fs::create_dir_all(state.join("backups"))?;
                move_path(&dest, &backup)?;
            }
        }
        if !exists(&dest)? {
            fs::create_dir_all(dest.parent().expect("installation link parent"))?;
            symlink(source, dest)?;
        } else if !owned(&dest, &source) {
            return Err(format!(
                "Incomplete installation at {}; restore its backup before retrying.",
                dest.display()
            )
            .into());
        }
    }
    println!("Installed Vela from {}", root.display());
    if options.no_service {
        println!("Service management skipped.");
    } else {
        status(&mut systemctl(&["daemon-reload"]))?;
        status(&mut systemctl(&["enable", "vela.service"]))?;
        println!("Enabled for the next graphical login.");
    }
    println!(
        "To start now, first stop any other shell/notification daemon, then: systemctl --user start vela.service"
    );
    println!(
        "Updates do not restart the service; Quickshell may reload changed QML automatically."
    );
    Ok(())
}

fn uninstall(data: &mut Installation, manifest: &Path, no_service: bool) -> Result<()> {
    data.verify("remove")?;
    if data.links.is_empty() {
        println!("Vela is not installed by this checkout.");
        return Ok(());
    }
    if !no_service {
        status(&mut systemctl(&["disable", "--now", "vela.service"]))?;
    }
    while let Some(entry) = data.links.last() {
        if owned(&entry.path, &entry.target) {
            remove(&entry.path)?;
        }
        if let Some(backup) = &entry.backup
            && exists(backup)?
        {
            fs::create_dir_all(entry.path.parent().expect("installation link parent"))?;
            move_path(backup, &entry.path)?;
        }
        data.links.pop();
        data.save(manifest)?;
    }
    remove(manifest)?;
    if !no_service {
        status(&mut systemctl(&["daemon-reload"]))?;
    }
    println!("Uninstalled Vela; restored backed-up paths. Project and preferences are preserved.");
    Ok(())
}

fn development_dir(root: &Path) -> Result<PathBuf> {
    let digest = Sha256::digest(root.as_os_str().as_encoded_bytes());
    Ok(xdg("DATA", ".local/share")?
        .join("vela/development")
        .join(crate::hex(&digest[..8])))
}

fn publish(root: &Path, binaries: &Path) -> Result<()> {
    let destination = development_dir(root)?;
    let anchors = root.join(".local/bin");
    fs::create_dir_all(&destination)?;
    fs::create_dir_all(&anchors)?;
    let staging = tempfile::tempdir_in(&destination)?;
    let links = tempfile::tempdir_in(&anchors)?;
    for name in BACKENDS {
        let binary = staging.path().join(name);
        fs::copy(binaries.join(name), &binary)?;
        fs::set_permissions(&binary, fs::Permissions::from_mode(0o755))?;
        symlink(destination.join(name), links.path().join(name))?;
    }
    for name in BACKENDS {
        fs::rename(staging.path().join(name), destination.join(name))?;
        fs::rename(links.path().join(name), anchors.join(name))?;
    }
    Ok(())
}

pub fn build(root: &Path) -> Result<()> {
    let target = xdg("CACHE", ".cache")?.join("vela/build/backend");
    fs::create_dir_all(&target)?;
    let lock = OpenOptions::new()
        .create(true)
        .truncate(false)
        .write(true)
        .open(target.join("vela-build.lock"))?;
    lock.lock()?;
    status(
        Command::new("cargo")
            .args(["build", "--locked", "--release", "--manifest-path"])
            .arg(root.join("backend/Cargo.toml"))
            .arg("--target-dir")
            .arg(&target),
    )?;
    let binaries = target.join("release");
    let smoke = input(
        &mut timeout("10s", binaries.join("vela-backend")),
        b"{\"v\":1,\"id\":1,\"method\":\"shutdown\"}\n",
    )?;
    let replies: Vec<Value> = String::from_utf8(smoke.stdout)?
        .lines()
        .map(serde_json::from_str)
        .collect::<std::result::Result<_, _>>()?;
    if !replies
        .iter()
        .any(|reply| reply["type"] == "response" && reply["id"] == 1 && reply["ok"] == true)
    {
        return Err("Backend protocol smoke test failed; existing executable preserved.".into());
    }
    output(timeout("10s", binaries.join("vela-tray-bridge")).arg("--version"))?;
    publish(root, &binaries)?;
    println!("Built Vela backend with Cargo.lock.");
    Ok(())
}

fn update(root: &Path) -> Result<()> {
    if !root.join(".git").exists() {
        return Err(
            "No Git checkout yet. Use ./update.sh --local until a remote is configured.".into(),
        );
    }
    let git = || {
        let mut command = Command::new("git");
        command.current_dir(root);
        command
    };
    if !capture(git().args(["status", "--porcelain"]))?
        .trim()
        .is_empty()
    {
        return Err("Commit or stash local changes before updating, or use --local.".into());
    }
    output(git().args(["rev-parse", "--abbrev-ref", "@{upstream}"]))?;
    status(git().arg("fetch"))?;
    let revision = capture(git().args(["rev-parse", "@{upstream}"]))?;
    let revision = revision.trim();
    status(git().args(["merge-base", "--is-ancestor", "HEAD", revision]))?;
    let stage = tempfile::Builder::new().prefix("vela-update-").tempdir()?;
    let archive = stage.path().join("source.tar");
    status(
        git()
            .args(["archive", "--format=tar", "-o"])
            .arg(&archive)
            .arg(revision),
    )?;
    let candidate = stage.path().join("source");
    fs::create_dir(&candidate)?;
    tar::Archive::new(File::open(archive)?).unpack(&candidate)?;
    status(Command::new(candidate.join("scripts/vela-tools")).arg("build-backend"))?;
    let candidate_binaries = development_dir(&candidate)?;
    let published = publish(root, &candidate_binaries);
    fs::remove_dir_all(&candidate_binaries)?;
    published?;
    status(git().args(["merge", "--ff-only", revision]))?;
    Ok(())
}
