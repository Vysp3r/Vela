//! Install a reviewed staged set of Hyprland files without rewriting arbitrary Lua.
use crate::{
    desktop::{self, Blobs, Edit, Entry, Files, Plan, Roots},
    runtime,
};
use std::{
    collections::BTreeMap,
    fs,
    path::{Path, PathBuf},
};

type Result<T> = std::result::Result<T, String>;
const ENTRY_FILE: &str = "config/hypr/hyprland.lua";
const USAGE: &str =
    "Usage: vela-backend hyprland-migration SOURCE STAGE [--home HOME] [--apply TOKEN]";

fn stage_files(stage: &Path, roots: &Roots) -> Result<(Files, Blobs)> {
    let mut files = Files::new();
    let mut blobs = Blobs::new();
    let mut total = 0_usize;
    for group in ["config", "data"] {
        let base = stage.join(group);
        if base.is_symlink() {
            return Err("Stage must contain regular files, not symlinks".into());
        }
        if !base.exists() {
            continue;
        }
        let mut directories = vec![base.clone()];
        while let Some(directory) = directories.pop() {
            for entry in fs::read_dir(directory).map_err(|error| error.to_string())? {
                let entry = entry.map_err(|error| error.to_string())?;
                let kind = entry.file_type().map_err(|error| error.to_string())?;
                let path = entry.path();
                if kind.is_dir() {
                    directories.push(path);
                    continue;
                }
                if !kind.is_file() {
                    return Err("Stage must contain regular files, not symlinks".into());
                }
                let relative = path
                    .strip_prefix(&base)
                    .map_err(|error| error.to_string())?;
                let relative = relative.to_str().ok_or("Invalid staged path")?;
                let key = format!("{group}/{relative}");
                desktop::target(&key, roots)?;
                let bytes = desktop::read(&path)?;
                total = total.checked_add(bytes.len()).ok_or("Stage is too large")?;
                if total > 1024 * 1024 * 1024 || files.len() >= 30000 {
                    return Err("Stage is too large".into());
                }
                let blob = runtime::sha256(&bytes);
                files.insert(
                    key,
                    Entry::File {
                        blob: blob.clone(),
                        mode: 0o600,
                    },
                );
                blobs.insert(blob, bytes);
            }
        }
    }
    Ok((files, blobs))
}

fn prepare(stage: &Path, roots: &Roots) -> Result<(Plan, Blobs)> {
    let stage = stage.canonicalize().map_err(|error| error.to_string())?;
    let (files, blobs) = stage_files(&stage, roots)?;
    let mut plan = desktop::plan(&files, roots, false, false, false)?;
    let removes: Vec<String> = desktop::read_json(&stage.join("remove.json"))?.unwrap_or_default();
    let mut unique = std::collections::BTreeSet::new();
    for key in removes {
        if files.contains_key(&key) || key == ENTRY_FILE || !unique.insert(key.clone()) {
            return Err("Conflicting removal".into());
        }
        let path = desktop::target(&key, roots)?;
        if let Some(before) = desktop::stamp(&path)? {
            plan.changes.push(Edit {
                key,
                path,
                before: Some(before),
                after: None,
            });
        }
    }
    // Install includes first, then switch the entry point, then remove obsolete includes.
    plan.changes.sort_by(|a, b| {
        let priority = |edit: &Edit| {
            if edit.after.is_none() {
                2
            } else if edit.key == ENTRY_FILE {
                1
            } else {
                0
            }
        };
        (priority(a), &a.key).cmp(&(priority(b), &b.key))
    });
    let mut source = BTreeMap::new();
    for path in fs::read_dir(roots.source.join("integrations/hyprland"))
        .map_err(|error| error.to_string())?
    {
        let path = path.map_err(|error| error.to_string())?.path();
        if path.is_file() {
            let relative = path
                .strip_prefix(&roots.source)
                .map_err(|error| error.to_string())?;
            let name = relative.to_str().ok_or("Invalid shared source path")?;
            source.insert(name.to_owned(), runtime::sha256(&desktop::read(&path)?));
        }
    }
    plan.source = Some(source);
    plan.reseal()?;
    Ok((plan, blobs))
}

pub fn run(source: &Path, args: &[String]) -> Result<()> {
    let mut stage = None;
    let mut home = None;
    let mut token = None;
    let mut args = args.iter();
    while let Some(arg) = args.next() {
        match arg.as_str() {
            "-h" | "--help" => {
                println!("{USAGE}");
                return Ok(());
            }
            "--home" => home = Some(PathBuf::from(args.next().ok_or(USAGE)?)),
            "--apply" => token = Some(args.next().ok_or(USAGE)?.as_str()),
            arg if !arg.starts_with('-') && stage.is_none() => stage = Some(PathBuf::from(arg)),
            _ => return Err(USAGE.into()),
        }
    }
    let stage = stage.ok_or(USAGE)?;
    let roots = Roots::new(source, home.as_deref(), None)?;
    let _lock = if token.is_some() {
        Some(desktop::lock(&roots, true)?)
    } else {
        None
    };
    let (value, blobs) = prepare(&stage, &roots)?;
    for item in &value.changes {
        println!(
            "{} {}",
            if item.after.is_none() {
                "Remove"
            } else {
                "Write"
            },
            item.path.display()
        );
    }
    println!("Apply token: {}", value.seal);
    if let Some(seal) = token {
        desktop::apply_plan(&value, seal, &blobs, &roots, false)?;
    }
    Ok(())
}
