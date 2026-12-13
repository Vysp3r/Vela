//! Reviewed guided setup. Keep journal fields compatible with the original Python worker.
mod plan;

use crate::{
    protocol::LIMIT,
    runtime::{self, Error},
};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use std::{
    collections::BTreeMap,
    fs, io,
    os::unix::fs::{DirBuilderExt, PermissionsExt},
    path::{Component, Path, PathBuf},
};

const STORAGE: Error = "Setup could not finish. Check storage or service access, then retry. Original files and transaction backups are retained.";
const STALE: Error = "Configuration changed since preview. Check again and generate a new preview.";
const PARTIAL: Error = "Setup stopped after a partial failure. Use Review recovery. Completed system commands are listed separately and are not automatically reversed.";
const CUSTOMIZED: Error = "A file was customized after setup. Restore its private backup manually. Automatic recovery refused.";
type Result<T> = std::result::Result<T, Error>;

pub fn state_dir() -> PathBuf {
    runtime::xdg_home("XDG_STATE_HOME", ".local/state").join("vela/setup")
}

struct Context {
    root: PathBuf,
    config: PathBuf,
    state: PathBuf,
    system: PathBuf,
}

impl Context {
    fn new(root: &Path) -> Result<Self> {
        Ok(Self {
            root: root.canonicalize().map_err(|_| STORAGE)?,
            config: runtime::config_home(),
            state: state_dir(),
            system: "/".into(),
        })
    }

    fn system(&self, relative: &str) -> PathBuf {
        self.system.join(relative)
    }

    fn state(&self) -> Result<Value> {
        read_state(&self.state)
    }

    fn remember(&self, key: &str, decision: &str) -> Result<()> {
        let mut state = self.state()?;
        state["steps"][key] = json!(decision);
        save_json(&self.state.join("state.json"), &state)
    }

    fn journal_path(&self, token: &str) -> Result<PathBuf> {
        if token.len() != 32
            || !token
                .bytes()
                .all(|c| c.is_ascii_digit() || (b'a'..=b'f').contains(&c))
        {
            return Err("Invalid transaction.");
        }
        let folder = self.state.join("transactions").join(token);
        ensure_no_symlink(&folder, &self.state)?;
        Ok(folder)
    }

    fn journal(&self, token: &str, seal: Option<&str>) -> Result<(PathBuf, Journal)> {
        let folder = self.journal_path(token)?;
        let content =
            read_optional(&folder.join("journal.json"))?.ok_or("Setup transaction unavailable.")?;
        if seal.is_some_and(|seal| runtime::sha256(&content) != seal) {
            return Err("The reviewed proposal changed. Review it again.");
        }
        let state: Journal = serde_json::from_slice(&content).map_err(|_| STORAGE)?;
        if !plan::known_step(&state.key)
            || state.applied.iter().any(|&i| i >= state.entries.len())
            || state.entries.iter().any(|entry| {
                entry.mode > 0o777 || (entry.target.is_none() && entry.after.is_none())
            })
        {
            return Err(STORAGE);
        }
        Ok((folder, state))
    }

    fn recovery(&self) -> Vec<String> {
        let directory = self.state.join("transactions");
        if ensure_no_symlink(&directory, &self.state).is_err() {
            return Vec::new();
        }
        let Ok(entries) = fs::read_dir(directory) else {
            return Vec::new();
        };
        let mut tokens: Vec<_> = entries
            .take(4096)
            .flatten()
            .filter_map(|entry| {
                let token = entry.file_name().into_string().ok()?;
                self.journal(&token, None)
                    .is_ok_and(|(_, state)| state.recoverable())
                    .then_some(token)
            })
            .collect();
        tokens.sort();
        tokens
    }
}

#[derive(Serialize, Deserialize)]
struct Entry {
    path: PathBuf,
    before: String,
    target: Option<PathBuf>,
    mode: u32,
    #[serde(skip_serializing_if = "Option::is_none")]
    after: Option<String>,
}

#[derive(Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
struct Journal {
    key: String,
    entries: Vec<Entry>,
    commands: Vec<Vec<String>>,
    watches: BTreeMap<PathBuf, String>,
    phase: String,
    applied: Vec<usize>,
    command_done: Vec<Vec<String>>,
}

impl Entry {
    fn after_stamp(&self) -> String {
        if let Some(target) = &self.target {
            format!("link:{}", target.display())
        } else {
            format!(
                "{}:0o{:o}",
                self.after.as_deref().unwrap_or_default(),
                self.mode
            )
        }
    }
}
impl Journal {
    fn recoverable(&self) -> bool {
        matches!(
            self.phase.as_str(),
            "applying" | "partial" | "applied" | "recovering"
        )
    }
    fn save(&self, folder: &Path) -> Result<()> {
        save_json(&folder.join("journal.json"), self)
    }
}

pub fn read_state(directory: &Path) -> Result<Value> {
    let data = read_json(&directory.join("state.json"))?
        .unwrap_or_else(|| json!({"version":1,"steps":{},"reviewed":false}));
    if !data["steps"].is_object() || !data["reviewed"].is_boolean() {
        return Err(STORAGE);
    }
    Ok(data)
}

pub fn save_json(path: &Path, value: &impl Serialize) -> Result<()> {
    let mut bytes = serde_json::to_vec_pretty(value).map_err(|_| STORAGE)?;
    bytes.push(b'\n');
    runtime::atomic_file(path, &bytes).map_err(|_| STORAGE)
}

fn read_optional(path: &Path) -> Result<Option<Vec<u8>>> {
    runtime::read_optional(path, LIMIT).map_err(|_| STORAGE)
}
fn read_json(path: &Path) -> Result<Option<Value>> {
    read_optional(path)?
        .map(|bytes| serde_json::from_slice(&bytes).map_err(|_| STORAGE))
        .transpose()
}
fn read_text(path: &Path) -> Result<String> {
    String::from_utf8(read_optional(path)?.unwrap_or_default())
        .map_err(|_| "A configuration file is not valid UTF-8.")
}
fn fingerprint(path: &Path) -> Result<String> {
    match fs::symlink_metadata(path) {
        Ok(meta) if meta.is_symlink() => {
            let target = fs::read_link(path).map_err(|_| STORAGE)?;
            Ok(format!("link:{}", target.to_str().ok_or(STORAGE)?))
        }
        Ok(meta) if meta.is_file() => {
            let bytes = read_optional(path)?.ok_or(STALE)?;
            Ok(format!(
                "{}:0o{:o}",
                runtime::sha256(&bytes),
                meta.permissions().mode() & 0o777
            ))
        }
        Ok(_) => Err("A configuration path is not a regular file."),
        Err(error) if error.kind() == io::ErrorKind::NotFound => Ok("absent".into()),
        Err(_) => Err(STORAGE),
    }
}

fn ensure_no_symlink(path: &Path, root: &Path) -> Result<()> {
    let relative = path
        .strip_prefix(root)
        .map_err(|_| "Path outside user configuration.")?;
    if !root.is_absolute()
        || relative
            .components()
            .any(|part| !matches!(part, Component::Normal(_)))
    {
        return Err("Path outside user configuration.");
    }
    for parent in path.ancestors().take_while(|parent| *parent != root) {
        if parent.is_symlink() {
            return Err("A configuration symlink needs manual review. No target was changed.");
        }
    }
    Ok(())
}

fn new_transaction(ctx: &Context) -> Result<(String, PathBuf)> {
    let mut bytes = [0; 16];
    let length = rustix::rand::getrandom(&mut bytes, rustix::rand::GetRandomFlags::empty())
        .map_err(|_| STORAGE)?;
    if length != bytes.len() {
        return Err(STORAGE);
    }
    let token: String = bytes.iter().map(|byte| format!("{byte:02x}")).collect();
    let folder = ctx.journal_path(&token)?;
    fs::DirBuilder::new()
        .recursive(true)
        .mode(0o700)
        .create(folder.parent().ok_or(STORAGE)?)
        .map_err(|_| STORAGE)?;
    fs::DirBuilder::new()
        .mode(0o700)
        .create(&folder)
        .map_err(|_| STORAGE)?;
    Ok((token, folder))
}

pub(crate) fn diff(path: &Path, old: &str, new: &str, label: &str) -> String {
    if old == new {
        return String::new();
    }
    use std::fmt::Write;
    let old: Vec<_> = old.split_inclusive('\n').collect();
    let new: Vec<_> = new.split_inclusive('\n').collect();
    let prefix = old.iter().zip(&new).take_while(|(a, b)| a == b).count();
    let suffix = old[prefix..]
        .iter()
        .rev()
        .zip(new[prefix..].iter().rev())
        .take_while(|(a, b)| a == b)
        .count();
    let start = prefix.saturating_sub(2);
    let end_old = old.len() - suffix;
    let end_new = new.len() - suffix;
    let context = suffix.min(2);
    let len_old = end_old + context - start;
    let len_new = end_new + context - start;
    let name = path.display();
    let mut text = format!(
        "--- {name} (current)\n+++ {name} ({label})\n@@ -{},{} +{},{} @@\n",
        start + usize::from(len_old > 0),
        len_old,
        start + usize::from(len_new > 0),
        len_new
    );
    for (mark, lines) in [
        (' ', &old[start..prefix]),
        ('-', &old[prefix..end_old]),
        ('+', &new[prefix..end_new]),
        (' ', &old[end_old..end_old + context]),
    ] {
        for line in lines {
            let _ = write!(text, "{mark}{line}");
            if !line.ends_with('\n') {
                text.push_str("\n\\ No newline at end of file\n");
            }
        }
    }
    text
}

async fn preview(ctx: &Context, key: &str) -> Result<Value> {
    let missing = plan::missing(ctx, key)?;
    if !missing.is_empty() {
        return Ok(
            json!({"error":format!("Install required software before applying this step: {}", missing.join(", "))}),
        );
    }
    let plan::Changes {
        files,
        commands,
        watched,
    } = plan::changes(ctx, key).await?;
    let (token, folder) = new_transaction(ctx)?;
    let mut entries = Vec::new();
    let mut diffs = Vec::new();
    let mut summaries = Vec::new();
    for (index, (path, change)) in files.into_iter().enumerate() {
        ensure_no_symlink(&path, &ctx.config)?;
        let before = fingerprint(&path)?;
        let mode = fs::metadata(&path).map_or(0o600, |meta| meta.permissions().mode() & 0o777);
        let (after, target) = match change {
            plan::Change::Write(content) => {
                runtime::atomic_file(&folder.join(format!("after-{index}")), content.as_bytes())
                    .map_err(|_| STORAGE)?;
                diffs.push(diff(&path, &read_text(&path)?, &content, "proposed"));
                (Some(runtime::sha256(content.as_bytes())), None)
            }
            plan::Change::Link(target) => {
                diffs.push(format!(
                    "{}\nCreate startup symlink → {}\n",
                    path.display(),
                    target.display()
                ));
                (None, Some(target))
            }
        };
        summaries.push(
            json!({"path":path,"action":if before == "absent" {"Create"} else {"Update"},
            "kind":if target.is_some() {"link"} else {"file"}}),
        );
        entries.push(Entry {
            path,
            before,
            target,
            mode,
            after,
        });
    }
    let watches = watched
        .into_iter()
        .map(|path| Ok((path.clone(), fingerprint(&path)?)))
        .collect::<Result<_>>()?;
    let actionable = !entries.is_empty() || !commands.is_empty();
    let state = Journal {
        key: key.into(),
        entries,
        commands,
        watches,
        phase: "preview".into(),
        applied: Vec::new(),
        command_done: Vec::new(),
    };
    state.save(&folder)?;
    let diff = if diffs.is_empty() {
        "No file changes.".to_owned()
    } else {
        diffs.join("\n")
    };
    let seal = runtime::sha256(&read_optional(&folder.join("journal.json"))?.ok_or(STORAGE)?);
    Ok(
        json!({"token":token,"seal":seal,"key":key,"diff":diff,"commands":state.commands,
        "consequence":plan::consequence(key, actionable),"fileChanges":summaries,"actionable":actionable}),
    )
}

pub(crate) fn link(path: &Path, target: &Path) -> Result<()> {
    let parent = path.parent().ok_or(STORAGE)?;
    fs::DirBuilder::new()
        .recursive(true)
        .mode(0o700)
        .create(parent)
        .map_err(|_| STORAGE)?;
    let temp = tempfile::tempdir_in(parent).map_err(|_| STORAGE)?;
    let staged = temp.path().join("link");
    std::os::unix::fs::symlink(target, &staged).map_err(|_| STORAGE)?;
    fs::rename(staged, path).map_err(|_| STORAGE)?;
    fs::File::open(parent)
        .and_then(|directory| directory.sync_all())
        .map_err(|_| STORAGE)
}

async fn apply(ctx: &Context, token: &str, seal: &str) -> Result<Value> {
    let (folder, mut state) = ctx.journal(token, Some(seal))?;
    if state.phase != "preview" {
        return Err("Generate a fresh preview before applying again.");
    }
    let missing = plan::missing(ctx, &state.key)?;
    if !missing.is_empty() {
        return Ok(
            json!({"error":format!("Setup prerequisites changed. Install {} and review again.", missing.join(", "))}),
        );
    }
    if !plan::allowed_commands(&state.key, &state.commands) {
        return Err("Unexpected setup command. Generate a fresh proposal.");
    }
    for (path, stamp) in &state.watches {
        if fingerprint(path)? != *stamp {
            return Err(STALE);
        }
    }
    // Re-plan against the current inventory as well as the reviewed fingerprints.
    // This catches conflicts in files that were created after the preview.
    let current = plan::changes(ctx, &state.key).await?;
    if current.commands != state.commands || current.files.len() != state.entries.len() {
        return Err(STALE);
    }
    for entry in &state.entries {
        let matches = match current
            .files
            .iter()
            .find(|(path, _)| path == &entry.path)
            .map(|(_, change)| change)
        {
            Some(plan::Change::Write(text)) => {
                entry.target.is_none()
                    && entry
                        .after
                        .as_ref()
                        .is_some_and(|hash| *hash == runtime::sha256(text.as_bytes()))
            }
            Some(plan::Change::Link(target)) => entry.target.as_ref() == Some(target),
            None => false,
        };
        if !matches {
            return Err(STALE);
        }
    }
    let mut after = Vec::new();
    for (index, entry) in state.entries.iter().enumerate() {
        ensure_no_symlink(&entry.path, &ctx.config)?;
        if fingerprint(&entry.path)? != entry.before {
            return Err(STALE);
        }
        if entry.target.is_none() {
            let bytes = read_optional(&folder.join(format!("after-{index}")))?.ok_or(STALE)?;
            if Some(runtime::sha256(&bytes)) != entry.after {
                return Err("Staged content changed. Generate a fresh preview.");
            }
            after.push(Some(bytes));
        } else {
            after.push(None);
        }
    }
    state.phase = "applying".into();
    state.save(&folder)?;
    let applied: Result<()> = async {
        for (index, staged) in after.iter().enumerate() {
            let entry = &state.entries[index];
            ensure_no_symlink(&entry.path, &ctx.config)?;
            if fingerprint(&entry.path)? != entry.before {
                return Err(STALE);
            }
            if entry.before != "absent" {
                let bytes = read_optional(&entry.path)?.ok_or(STALE)?;
                if !entry
                    .before
                    .starts_with(&format!("{}:", runtime::sha256(&bytes)))
                {
                    return Err(STALE);
                }
                runtime::atomic_file(&folder.join(format!("before-{index}")), &bytes)
                    .map_err(|_| STORAGE)?;
            }
            state.applied.push(index);
            state.save(&folder)?;
            if let Some(target) = &entry.target {
                link(&entry.path, target)?;
            }
            if let Some(bytes) = staged {
                runtime::atomic_file_mode(&entry.path, bytes, entry.mode).map_err(|_| STORAGE)?;
            }
        }
        for command in state.commands.clone() {
            let arguments: Vec<_> = command[1..].iter().map(String::as_str).collect();
            runtime::command(&command[0], &arguments, 90).await?;
            state.command_done.push(command);
            state.save(&folder)?;
        }
        record_defaults(ctx, &state).await?;
        ctx.remember(
            &state.key,
            if state.entries.is_empty() && state.commands.is_empty() {
                "reviewed"
            } else {
                "applied"
            },
        )?;
        state.phase = "applied".into();
        state.save(&folder)
    }
    .await;
    if applied.is_err() {
        state.phase = "partial".into();
        state.save(&folder)?;
        return Err(PARTIAL);
    }
    Ok(
        json!({"message":"Selected work saved. Session and hardware operation remain unverified.","token":token}),
    )
}

async fn record_defaults(ctx: &Context, state: &Journal) -> Result<()> {
    if !matches!(state.key.as_str(), "desktop" | "locking") {
        return Ok(());
    }
    let updates = state
        .entries
        .iter()
        .filter_map(|entry| {
            let relative = entry.path.strip_prefix(&ctx.config).ok()?.to_str()?;
            if state.key == "locking"
                && (!matches!(relative, "hypr/hyprlock.conf" | "hypr/hypridle.conf")
                    || entry.before != "absent")
            {
                return None;
            }
            let stamp = entry.target.as_ref().map_or_else(
                || json!({"blob":entry.after,"mode":entry.mode}),
                |target| json!({"link":target}),
            );
            Some((format!("config/{relative}"), stamp))
        })
        .collect::<Vec<_>>();
    if updates.is_empty() {
        return Ok(());
    }
    let folder = ctx.state.with_file_name("desktop-backups");
    ensure_no_symlink(&folder, ctx.state.parent().ok_or(STORAGE)?)?;
    let lock = runtime::open_lock(&folder.join("lock")).map_err(|_| STORAGE)?;
    runtime::lock_async(&lock, 5).await.map_err(|_| STORAGE)?;
    let path = folder.join("managed.json");
    let mut ledger = read_json(&path)?.unwrap_or_else(|| json!({}));
    let object = ledger.as_object_mut().ok_or(STORAGE)?;
    object.extend(updates);
    save_json(&path, &ledger)
}

fn recovery_preview(ctx: &Context, token: &str) -> Result<Value> {
    let (folder, state) = ctx.journal(token, None)?;
    if !state.recoverable() {
        return Err("No applied files to recover.");
    }
    let mut diffs = Vec::new();
    for &index in state.applied.iter().rev() {
        let entry = &state.entries[index];
        ensure_no_symlink(entry.path.parent().ok_or(STORAGE)?, &ctx.config)?;
        if entry.target.is_some() {
            diffs.push(format!(
                "{}\nRemove the Vela-created startup link if unchanged.\n",
                entry.path.display()
            ));
        } else {
            let previous = if entry.before == "absent" {
                String::new()
            } else {
                read_text(&folder.join(format!("before-{index}")))?
            };
            diffs.push(diff(
                &entry.path,
                &read_text(&entry.path)?,
                &previous,
                "recovered",
            ));
        }
    }
    let seal = runtime::sha256(&read_optional(&folder.join("journal.json"))?.ok_or(STORAGE)?);
    let diff = if diffs.is_empty() {
        "No files to recover.".to_owned()
    } else {
        diffs.join("\n")
    };
    Ok(
        json!({"token":token,"seal":seal,"recovery":true,"actionable":true,"diff":diff,
        "commands":state.command_done,"consequence":"Restore the shown files only if unchanged since Apply. The listed completed system commands will NOT be reversed. No service is stopped."}),
    )
}

fn recover(ctx: &Context, token: &str, seal: &str) -> Result<Value> {
    let (folder, mut state) = ctx.journal(token, Some(seal))?;
    if !state.recoverable() {
        return Err("This transaction has no applied files to recover.");
    }
    let mut restores = Vec::new();
    for &index in state.applied.iter().rev() {
        let entry = &state.entries[index];
        ensure_no_symlink(entry.path.parent().ok_or(STORAGE)?, &ctx.config)?;
        let current = fingerprint(&entry.path)?;
        if current != entry.before && current != entry.after_stamp() {
            return Err(CUSTOMIZED);
        }
        let backup = if entry.before == "absent" || current == entry.before {
            None
        } else {
            let bytes = read_optional(&folder.join(format!("before-{index}")))?
                .ok_or("Setup backup is missing.")?;
            if format!("{}:0o{:o}", runtime::sha256(&bytes), entry.mode) != entry.before {
                return Err("Setup backup changed. Automatic recovery refused.");
            }
            Some(bytes)
        };
        restores.push((index, backup));
    }
    state.phase = "recovering".into();
    state.save(&folder)?;
    for (index, backup) in restores {
        let entry = &state.entries[index];
        ensure_no_symlink(entry.path.parent().ok_or(STORAGE)?, &ctx.config)?;
        let current = fingerprint(&entry.path)?;
        if current != entry.before {
            if current != entry.after_stamp() {
                return Err(CUSTOMIZED);
            }
            if entry.before == "absent" {
                fs::remove_file(&entry.path).map_err(|_| STORAGE)?;
            } else {
                runtime::atomic_file_mode(&entry.path, &backup.ok_or(STALE)?, entry.mode)
                    .map_err(|_| STORAGE)?;
            }
        }
        state.applied.retain(|&i| i != index);
        state.save(&folder)?;
    }
    ctx.remember(&state.key, "pending")?;
    state.phase = "rolled-back".into();
    state.save(&folder)?;
    Ok(
        json!({"message":"Files recovered. System commands are not reversed.","commands":state.command_done}),
    )
}

async fn dispatch(ctx: &Context, request: Value) -> Result<Value> {
    let key = || {
        request["key"]
            .as_str()
            .filter(|key| plan::known_step(key))
            .ok_or("Unknown setup step.")
    };
    let token = || request["token"].as_str().ok_or("Invalid transaction.");
    let seal = || {
        request["seal"]
            .as_str()
            .ok_or("Review and approve the proposal first.")
    };
    match request["action"].as_str() {
        Some("status") => plan::status(ctx).await,
        Some("preview") => preview(ctx, key()?).await,
        Some("apply") => apply(ctx, token()?, seal()?).await,
        Some("preview-recovery") => recovery_preview(ctx, token()?),
        Some("recover") => recover(ctx, token()?, seal()?),
        Some("skip") => {
            ctx.remember(key()?, "skipped")?;
            Ok(json!({"message":"Skipped. This feature remains incomplete."}))
        }
        Some("finish") => {
            let mut state = ctx.state()?;
            state["reviewed"] = json!(true);
            save_json(&ctx.state.join("state.json"), &state)?;
            Ok(
                json!({"message":"Review finished. Skipped and unverified features remain listed in Setup.","reviewed":true}),
            )
        }
        _ => Err("Unknown setup action."),
    }
}

pub async fn request(root: &Path, data: Value) -> Result<Value> {
    if rustix::process::getuid().is_root() {
        return Err("Run Vela setup as your normal user, never root.");
    }
    let ctx = Context::new(root)?;
    ensure_no_symlink(
        &ctx.state,
        &runtime::xdg_home("XDG_STATE_HOME", ".local/state"),
    )?;
    let lock = runtime::open_lock(&ctx.state.join("setup.lock")).map_err(|_| STORAGE)?;
    runtime::lock_async(&lock, 5)
        .await
        .map_err(|_| "Setup is busy. Try again shortly.")?;
    match dispatch(&ctx, data).await {
        Ok(value) => Ok(value),
        Err(error) => Ok(json!({"error":error,"recovery":ctx.recovery()})),
    }
}
