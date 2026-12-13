//! Private desktop archives and content-addressed source checkpoints.
use std::{
    collections::{BTreeMap, BTreeSet},
    fs::{self, File, OpenOptions},
    io::{Read, Seek, SeekFrom, Write},
    os::unix::fs::OpenOptionsExt,
    path::{Component, Path, PathBuf},
    process::{Command, Stdio},
    sync::LazyLock,
};

use regex::Regex;
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use time::{OffsetDateTime, format_description::well_known::Rfc3339};
use zip::{CompressionMethod, ZipArchive, ZipWriter, write::SimpleFileOptions};

use super::{
    Blobs, CONFIG_FILES, CONFIG_TREES, DATA_TREES, EXCLUDED, Entry, Files, INTEGRATION_FILES,
    MAX_FILE, MAX_TOTAL, Result, Roots, SYSTEM_FILES, UNITS, allowed, atomic, defaults, encoded,
    read, read_json, record, safe_parent, save, store, target,
};
use crate::runtime;

const MAX_ENTRIES: usize = 30_000;

#[derive(Debug, Deserialize, Serialize)]
#[serde(rename_all = "camelCase")]
pub(super) struct Document {
    format: String,
    version: u32,
    files: Files,
    shared: Vec<String>,
    origins: BTreeMap<String, String>,
    assets: BTreeMap<String, String>,
    #[serde(default)]
    pub(super) warnings: Vec<String>,
    #[serde(default)]
    pub(super) defaults_revision: String,
    #[serde(default)]
    software: Value,
}

#[derive(Deserialize, Serialize)]
#[serde(rename_all = "camelCase")]
struct Snapshot {
    #[serde(default, skip_serializing_if = "Option::is_none")]
    private: Option<Document>,
    source: Files,
    #[serde(default)]
    source_tracked: Vec<String>,
}

fn is_hash(hash: &str) -> bool {
    hash.len() == 64
        && hash
            .bytes()
            .all(|b| b.is_ascii_digit() || (b'a'..=b'f').contains(&b))
}

fn text_path(path: &Path) -> Result<&str> {
    path.to_str()
        .ok_or_else(|| "Desktop path is not valid UTF-8.".into())
}

fn logical_path(group: &str, root: &Path, path: &Path) -> Result<String> {
    let rel = path
        .strip_prefix(root)
        .map_err(|_| "Desktop path escaped its root.")?;
    Ok(format!("{group}/{}", text_path(rel)?))
}

impl Document {
    fn validate(&self, blobs: &Blobs) -> Result<()> {
        if self.format != "vela-desktop-private" || self.version != 1 {
            return Err("Unsupported migration format.".into());
        }
        if self.files.len() > MAX_ENTRIES || self.shared.len() > MAX_ENTRIES {
            return Err("Archive exceeds the migration entry limit.".into());
        }
        let mut checked = BTreeSet::new();
        for (key, entry) in &self.files {
            if !allowed(key) {
                return Err("Invalid migration path.".into());
            }
            match entry {
                Entry::Link { link } if !link.contains(['\0', '\n']) => (),
                Entry::File { blob, mode } if *mode <= 0o777 && is_hash(blob) => {
                    if checked.insert(blob) {
                        checked_blob(blobs, blob)?;
                    }
                }
                Entry::Link { .. } => return Err("Invalid symlink in migration archive.".into()),
                Entry::File { .. } => {
                    return Err("Invalid mode or blob in migration archive.".into());
                }
            }
        }
        if self.shared.iter().any(|key| !allowed(key)) {
            return Err("Invalid default path.".into());
        }
        if self.origins.iter().any(|(key, value)| {
            key != "system" && (!value.starts_with('/') || value == "/" || value.contains('\0'))
        }) {
            return Err("Invalid origin paths.".into());
        }
        if self.assets.iter().any(|(path, key)| {
            path.is_empty() || path.contains('\0') || !self.files.contains_key(key)
        }) {
            return Err("Invalid asset map.".into());
        }
        Ok(())
    }
}

fn checked_blob<'a>(blobs: &'a Blobs, hash: &str) -> Result<&'a [u8]> {
    let content = blobs
        .get(hash)
        .ok_or("Missing or damaged backup content.")?;
    if runtime::sha256(content) != hash {
        return Err("Missing or damaged backup content.".into());
    }
    Ok(content)
}

fn excluded(name: &str) -> bool {
    EXCLUDED.contains(&name)
        || [".pyc", ".lock", ".previous", ".previous.json", "~"]
            .iter()
            .any(|end| name.ends_with(end))
        || name.contains("backup")
        || name.contains(".before-")
        || name == "gaming-monitor"
}

pub(super) fn walk(root: &Path, source: &Path) -> Result<Vec<PathBuf>> {
    let mut pending = vec![root.to_owned()];
    let mut files = Vec::new();
    let mut visited = 0;
    while let Some(path) = pending.pop() {
        let metadata = match fs::symlink_metadata(&path) {
            Ok(metadata) => metadata,
            Err(error) if error.kind() == std::io::ErrorKind::NotFound => continue,
            Err(error) => return Err(error.to_string()),
        };
        visited += 1;
        if visited > MAX_ENTRIES {
            return Err("Too many entries to scan for a desktop archive.".into());
        }
        if metadata.is_file() || metadata.is_symlink() {
            files.push(path);
        } else if metadata.is_dir() {
            for child in fs::read_dir(&path).map_err(|error| error.to_string())? {
                let child = child.map_err(|error| error.to_string())?;
                let name = child.file_name();
                let name = name.to_str().ok_or("Desktop path is not valid UTF-8.")?;
                if excluded(name)
                    || (path == source.join("packaging") && matches!(name, "src" | "pkg"))
                {
                    continue;
                }
                if pending.len() + visited >= MAX_ENTRIES {
                    return Err("Too many entries to scan for a desktop archive.".into());
                }
                pending.push(child.path());
            }
        }
    }
    files.sort();
    Ok(files)
}

#[derive(Default)]
struct Collected {
    files: Files,
    blobs: Blobs,
    assets: BTreeMap<String, String>,
    warnings: BTreeSet<String>,
    bytes: usize,
}

impl Collected {
    fn record(&mut self, key: String, path: &Path) -> Result<()> {
        if self.files.len() >= MAX_ENTRIES && !self.files.contains_key(&key) {
            return Err("Too many desktop files for one archive.".into());
        }
        let entry = self.add_blob(path)?;
        self.files.insert(key, entry);
        Ok(())
    }

    fn add_blob(&mut self, path: &Path) -> Result<Entry> {
        let count = self.blobs.len();
        let entry = record(path, &mut self.blobs)?;
        if count != self.blobs.len() {
            let Entry::File { blob, .. } = &entry else {
                return Err("Invalid checkpoint record.".into());
            };
            self.bytes = self
                .bytes
                .checked_add(self.blobs[blob].len())
                .ok_or("Desktop archive is too large.")?;
            if self.bytes > MAX_TOTAL {
                return Err("Desktop archive is too large.".into());
            }
        }
        Ok(entry)
    }
}

fn collect_tree(
    result: &mut Collected,
    group: &str,
    root: &Path,
    name: &str,
    source: &Path,
) -> Result<()> {
    for path in walk(&root.join(name), source)? {
        let key = logical_path(group, root, &path)?;
        if !allowed(&key) {
            continue;
        }
        if path.is_symlink() && path.is_file() && key != "config/quickshell/vela" {
            let resolved = path.canonicalize().map_err(|error| error.to_string())?;
            if resolved.starts_with(source) {
                result.record(key, &resolved)?;
                continue;
            }
        }
        if path.is_symlink() && path.is_dir() && key != "config/quickshell/vela" {
            let folder = path.canonicalize().map_err(|error| error.to_string())?;
            for asset in walk(&folder, source)? {
                let rel = asset
                    .strip_prefix(&folder)
                    .map_err(|_| "Invalid asset path.")?;
                let logical = format!("{key}/{}", text_path(rel)?);
                if !allowed(&logical) {
                    continue;
                }
                if asset.is_symlink() && asset.is_dir() {
                    result.warnings.insert(format!(
                        "Nested directory symlink needs manual migration: {logical}"
                    ));
                }
                let read_path = if asset.is_symlink() && asset.is_file() {
                    asset.canonicalize().map_err(|error| error.to_string())?
                } else {
                    asset
                };
                result.record(logical, &read_path)?;
            }
        } else {
            result.record(key, &path)?;
        }
    }
    Ok(())
}

fn referenced_helpers(r: &Roots, result: &mut Collected) -> Result<BTreeSet<String>> {
    let folder = r.home.join(".local/bin");
    let matcher = Regex::new(&format!(
        r#"{}/[^\s"'<>;|)]+"#,
        regex::escape(text_path(&folder)?)
    ))
    .map_err(|error| error.to_string())?;
    let mut references = BTreeSet::new();
    for entry in result.files.values() {
        let Entry::File { blob, .. } = entry else {
            continue;
        };
        if let Ok(text) = std::str::from_utf8(&result.blobs[blob]) {
            references.extend(matcher.find_iter(text).map(|name| name.as_str().to_owned()));
        }
    }
    let mut assets = BTreeSet::new();
    for name in references {
        let path = Path::new(&name);
        if !path.is_file() {
            result
                .warnings
                .insert(format!("Referenced helper missing: {name}"));
            continue;
        }
        let extension = path
            .extension()
            .and_then(|ext| ext.to_str())
            .unwrap_or("")
            .to_ascii_lowercase();
        if matches!(
            extension.as_str(),
            "png" | "svg" | "jpg" | "jpeg" | "webp" | "ico"
        ) {
            assets.insert(name);
            continue;
        }
        let resolved = path.canonicalize().map_err(|error| error.to_string())?;
        let metadata = fs::metadata(&resolved).map_err(|error| error.to_string())?;
        let key = logical_path("home", &r.home, path)?;
        if metadata.len() <= 2 * 1024 * 1024 && allowed(&key) && read(&resolved)?.starts_with(b"#!")
        {
            result.record(key, &resolved)?;
        } else {
            result.warnings.insert(format!(
                "Reinstall external application (binary excluded): {name}"
            ));
        }
    }
    Ok(assets)
}

fn collect(r: &Roots) -> Result<Collected> {
    let mut result = Collected::default();
    for name in CONFIG_TREES.iter().chain(CONFIG_FILES) {
        collect_tree(&mut result, "config", &r.config, name, &r.source)?;
    }
    for name in DATA_TREES {
        collect_tree(&mut result, "data", &r.data, name, &r.source)?;
    }
    for name in SYSTEM_FILES {
        collect_tree(&mut result, "system", &r.system, name, &r.source)?;
    }
    for name in [".themes", ".icons", ".fonts"] {
        collect_tree(&mut result, "home", &r.home, name, &r.source)?;
    }
    for name in UNITS {
        for prefix in [
            "systemd/user/",
            "systemd/user/graphical-session.target.wants/",
        ] {
            collect_tree(
                &mut result,
                "config",
                &r.config,
                &format!("{prefix}{name}"),
                &r.source,
            )?;
        }
    }
    collect_tree(
        &mut result,
        "config",
        &r.config,
        "quickshell/vela",
        &r.source,
    )?;
    let mut assets = referenced_helpers(r, &mut result)?;
    for (path, object, field) in [
        ("vela/wallpaper.json", "displays", "path"),
        ("vela/preferences.json", "appOverrides", "icon"),
    ] {
        let candidate = r.config.join(path);
        // Desktop collection already keeps symlink records. Follow explicitly selected
        // settings when discovering external assets, as with an included helper.
        let settings = if candidate.is_file() {
            read_json::<Value>(
                &candidate
                    .canonicalize()
                    .map_err(|error| error.to_string())?,
            )?
        } else {
            None
        };
        if let Some(settings) = settings
            && let Some(entries) = settings[object].as_object()
        {
            assets.extend(
                entries
                    .values()
                    .filter_map(|value| value[field].as_str())
                    .map(str::to_owned),
            );
        }
    }
    for name in assets {
        let path = Path::new(&name);
        if !path.is_absolute() {
            continue;
        }
        if !path.is_file() {
            result
                .warnings
                .insert(format!("Referenced asset missing: {name}"));
            continue;
        }
        let filename = path
            .file_name()
            .and_then(|name| name.to_str())
            .ok_or("Invalid archive asset name.")?;
        let path = path.canonicalize().map_err(|error| error.to_string())?;
        let entry = result.add_blob(&path)?;
        let Entry::File { blob, .. } = &entry else {
            return Err("Invalid archive asset.".into());
        };
        let key = format!("data/vela/assets/{blob}/{filename}");
        if !allowed(&key) || (result.files.len() >= MAX_ENTRIES && !result.files.contains_key(&key))
        {
            return Err("Invalid asset path or too many desktop files.".into());
        }
        result.files.insert(key.clone(), entry);
        result.assets.insert(name, key);
    }
    Ok(result)
}

pub(super) fn private_snapshot(r: &Roots) -> Result<(Document, Blobs)> {
    let Collected {
        mut files,
        mut blobs,
        assets,
        warnings,
        ..
    } = collect(r)?;
    let (defaults, _) = defaults(r)?;
    // The managed ledger also carries bookkeeping keys such as lockingRefresh.
    let ledger = read_json::<Value>(&store(r).join("managed.json"))?.unwrap_or_default();
    let mut shared = Vec::new();
    files.retain(|key, entry| {
        if let Some(default) = defaults.get(key) {
            let managed = serde_json::from_value::<Entry>(ledger[key].clone()).ok();
            let same_content = matches!((&*entry, default),
                (Entry::File { blob, .. }, Entry::File { blob: standard, .. }) if blob == standard);
            if entry == default || managed.as_ref() == Some(entry) || same_content {
                shared.push(key.clone());
                return false;
            }
        }
        true
    });
    let used: BTreeSet<_> = files
        .values()
        .filter_map(|entry| match entry {
            Entry::File { blob, .. } => Some(blob),
            Entry::Link { .. } => None,
        })
        .collect();
    blobs.retain(|hash, _| used.contains(hash));
    let mut origins = BTreeMap::new();
    for (key, path) in [
        ("home", &r.home),
        ("source", &r.source),
        ("system", &r.system),
        ("config", &r.config),
        ("data", &r.data),
        ("state", &r.state),
    ] {
        origins.insert(key.into(), text_path(path)?.to_owned());
    }
    let document = Document {
        format: "vela-desktop-private".into(),
        version: 1,
        files,
        shared,
        origins,
        assets,
        warnings: warnings.into_iter().collect(),
        defaults_revision: runtime::sha256(&encoded(&defaults)?),
        software: read_json(&store(r).join("software.json"))?.unwrap_or_else(|| json!({})),
    };
    Ok((document, blobs))
}

fn zip_error(error: impl std::fmt::Display) -> String {
    format!("Desktop ZIP: {error}")
}

fn write_zip(
    output: &Path,
    write_entries: impl FnOnce(&mut ZipWriter<&mut File>) -> Result<()>,
) -> Result<()> {
    safe_parent(output)?;
    let mut raw = OpenOptions::new()
        .write(true)
        .create_new(true)
        .mode(0o600)
        .open(output)
        .map_err(zip_error)?;
    let result = (|| {
        let mut writer = ZipWriter::new(&mut raw);
        write_entries(&mut writer)?;
        writer.finish().map_err(zip_error)?;
        raw.sync_all().map_err(zip_error)
    })();
    if result.is_err() {
        let _ = fs::remove_file(output);
    }
    result
}

fn write_member(
    archive: &mut ZipWriter<&mut File>,
    name: &str,
    mode: u32,
    bytes: &[u8],
) -> Result<()> {
    let options = SimpleFileOptions::default()
        .compression_method(CompressionMethod::Deflated)
        .unix_permissions(mode);
    archive.start_file(name, options).map_err(zip_error)?;
    archive.write_all(bytes).map_err(zip_error)
}

fn export_archive(output: &Path, document: &Document, blobs: &Blobs) -> Result<()> {
    document.validate(blobs)?;
    let manifest = encoded(document)?;
    if manifest.len() > MAX_FILE
        || blobs.len() >= MAX_ENTRIES
        || blobs.values().any(|bytes| bytes.len() > MAX_FILE)
        || blobs
            .values()
            .try_fold(manifest.len(), |len, bytes| len.checked_add(bytes.len()))
            .is_none_or(|len| len > MAX_TOTAL)
    {
        return Err("Desktop archive exceeds limits.".into());
    }
    write_zip(output, |archive| {
        write_member(archive, "manifest.json", 0o600, &manifest)?;
        for (hash, content) in blobs {
            if !is_hash(hash) {
                return Err("Invalid archive content hash.".into());
            }
            write_member(archive, &format!("blobs/{hash}"), 0o600, content)?;
        }
        Ok(())
    })
}

// The ZIP reader indexes members by filename, which would hide duplicate raw
// names. Check the advertised directory count before the library allocates its
// table, then compare it with the unique-member count after parsing.
fn published_zip_entries(file: &mut File, length: u64) -> Result<usize> {
    const END_SIZE: usize = 22;
    const MAX_COMMENT: usize = 65_535;
    let tail_size = length.min((END_SIZE + MAX_COMMENT) as u64) as usize;
    let tail_start = length - tail_size as u64;
    let mut tail = vec![0; tail_size];
    file.seek(SeekFrom::Start(tail_start)).map_err(zip_error)?;
    file.read_exact(&mut tail).map_err(zip_error)?;
    let end = (0..=tail_size.saturating_sub(END_SIZE))
        .rev()
        .find(|&offset| {
            let Some(fixed) = tail.get(offset..offset + END_SIZE) else {
                return false;
            };
            &fixed[..4] == b"PK\x05\x06"
                && offset + END_SIZE + le16(&fixed[20..22]) as usize == tail_size
        })
        .ok_or("Desktop archive end record is missing.")?;
    let fixed = &tail[end..end + END_SIZE];
    let disk = le16(&fixed[4..6]);
    let directory_disk = le16(&fixed[6..8]);
    let entries = le16(&fixed[10..12]);
    if disk != 0 || directory_disk != 0 || le16(&fixed[8..10]) != entries {
        return Err("Multi-volume desktop ZIPs are unsupported.".into());
    }

    // Python can also write the ZIP64 end record even when individual
    // members remain within Vela's limits.
    let end_offset = tail_start + end as u64;
    let mut locator = [0; 20];
    let mut count = u64::from(entries);
    if end_offset >= locator.len() as u64 {
        file.seek(SeekFrom::Start(end_offset - locator.len() as u64))
            .map_err(zip_error)?;
        file.read_exact(&mut locator).map_err(zip_error)?;
        if &locator[..4] == b"PK\x06\x07" {
            let offset = le64(&locator[8..16]);
            if locator[4..8] != [0; 4] || locator[16..20] != [1, 0, 0, 0] || offset >= end_offset {
                return Err("Invalid desktop ZIP64 locator.".into());
            }
            file.seek(SeekFrom::Start(offset)).map_err(zip_error)?;
            let mut zip64 = [0; 56];
            file.read_exact(&mut zip64).map_err(zip_error)?;
            if &zip64[..4] != b"PK\x06\x06"
                || zip64[16..24] != [0; 8]
                || zip64[24..32] != zip64[32..40]
            {
                return Err("Invalid desktop ZIP64 end record.".into());
            }
            count = le64(&zip64[32..40]);
        }
    }
    if count > MAX_ENTRIES as u64 {
        return Err("Desktop archive exceeds the entry limit.".into());
    }
    Ok(count as usize)
}

fn le16(bytes: &[u8]) -> u16 {
    u16::from_le_bytes(bytes.try_into().expect("two-byte ZIP field"))
}
fn le64(bytes: &[u8]) -> u64 {
    u64::from_le_bytes(bytes.try_into().expect("eight-byte ZIP field"))
}

pub(super) fn import_archive(path: &Path) -> Result<(Document, Blobs)> {
    let mut file = OpenOptions::new()
        .read(true)
        .custom_flags(rustix::fs::OFlags::NONBLOCK.bits() as i32)
        .open(path)
        .map_err(zip_error)?;
    let metadata = file.metadata().map_err(zip_error)?;
    if !metadata.is_file() || metadata.len() > (MAX_TOTAL + 16 * 1024 * 1024) as u64 {
        return Err("Desktop archive exceeds limits or is not a regular file.".into());
    }
    let expected = published_zip_entries(&mut file, metadata.len())?;
    let mut archive = ZipArchive::new(file).map_err(zip_error)?;
    if archive.len() != expected {
        return Err("Desktop archive contains duplicate entries.".into());
    }
    let mut names = BTreeSet::new();
    let mut records = Vec::with_capacity(archive.len());
    let mut total = 0;
    // Inspect every member before decompressing any content. Paths are logical
    // archive keys. They are never extracted to the file system.
    for index in 0..archive.len() {
        let member = archive.by_index(index).map_err(zip_error)?;
        let name = member.name().to_owned();
        let size = usize::try_from(member.size()).map_err(zip_error)?;
        total = usize::checked_add(total, size).ok_or("Desktop archive exceeds limits.")?;
        if size > MAX_FILE || total > MAX_TOTAL || !names.insert(name.clone()) {
            return Err("Desktop archive exceeds limits or contains duplicate entries.".into());
        }
        if (name != "manifest.json"
            && name
                .strip_prefix("blobs/")
                .is_none_or(|hash| !is_hash(hash)))
            || !member.is_file()
            || member.encrypted()
        {
            return Err("Unsupported archive member.".into());
        }
        records.push((name, size));
    }
    let mut manifest = None;
    let mut blobs = Blobs::new();
    for (index, (name, size)) in records.into_iter().enumerate() {
        let member = archive.by_index(index).map_err(zip_error)?;
        let mut bytes = Vec::new();
        member
            .take(size as u64 + 1)
            .read_to_end(&mut bytes)
            .map_err(zip_error)?;
        if bytes.len() != size {
            return Err("Desktop archive member has an invalid size.".into());
        }
        if name == "manifest.json" {
            manifest = Some(serde_json::from_slice::<Document>(&bytes).map_err(zip_error)?);
        } else {
            let hash = name
                .strip_prefix("blobs/")
                .ok_or("Invalid archive member.")?;
            if runtime::sha256(&bytes) != hash {
                return Err("Missing or damaged backup content.".into());
            }
            blobs.insert(hash.into(), bytes);
        }
    }
    let document = manifest.ok_or("Desktop archive manifest is missing.")?;
    document.validate(&blobs)?;
    Ok((document, blobs))
}

struct Replacements {
    pattern: Option<Regex>,
    originals: Vec<String>,
    destinations: BTreeMap<String, String>,
}

fn append_remapped(result: &mut String, text: &str) -> Result<()> {
    if result.len() + text.len() > MAX_FILE {
        return Err("Remapped backup content is too large.".into());
    }
    result.push_str(text);
    Ok(())
}

impl Replacements {
    fn new(r: &Roots, doc: &Document) -> Result<Self> {
        let mut destinations = BTreeMap::new();
        for (key, path) in [
            ("home", &r.home),
            ("source", &r.source),
            ("config", &r.config),
            ("data", &r.data),
            ("state", &r.state),
        ] {
            if let Some(origin) = doc.origins.get(key) {
                let path = text_path(path)?;
                if origin != path {
                    destinations.insert(origin.to_owned(), path.to_owned());
                }
            }
        }
        for (origin, key) in &doc.assets {
            destinations.insert(origin.clone(), text_path(&target(key, r)?)?.to_owned());
        }
        let mut originals = destinations.keys().cloned().collect::<Vec<_>>();
        originals.sort_by_key(|key| std::cmp::Reverse(key.len()));
        let pattern = if originals.is_empty() {
            None
        } else {
            let source = originals
                .iter()
                .map(|value| regex::escape(value))
                .collect::<Vec<_>>()
                .join("|");
            Some(Regex::new(&source).map_err(|_| "Desktop archive path map exceeds limits.")?)
        };
        Ok(Self {
            pattern,
            originals,
            destinations,
        })
    }

    fn apply(&self, value: &str) -> Result<String> {
        let Some(pattern) = &self.pattern else {
            return Ok(value.to_owned());
        };
        let mut result = String::new();
        let mut scanned = 0;
        let mut copied = 0;
        while let Some(found) = pattern.find_at(value, scanned) {
            let start = found.start();
            let boundary = |end: usize| {
                value[end..]
                    .chars()
                    .next()
                    .is_none_or(|next| !(next.is_alphanumeric() || matches!(next, '_' | '.' | '-')))
            };
            let matched = if boundary(found.end()) {
                Some(found.as_str())
            } else {
                // A shorter prefix can still meet the boundary, for example a
                // home folder followed by the slash of a non-matching asset.
                self.originals
                    .iter()
                    .find(|key| {
                        value[start..].starts_with(key.as_str()) && boundary(start + key.len())
                    })
                    .map(String::as_str)
            };
            if let Some(old) = matched {
                let replacement = &self.destinations[old];
                append_remapped(&mut result, &value[copied..start])?;
                append_remapped(&mut result, replacement)?;
                scanned = start + old.len();
                copied = scanned;
            } else {
                scanned = start
                    + found
                        .as_str()
                        .chars()
                        .next()
                        .expect("nonempty origin")
                        .len_utf8();
            }
        }
        append_remapped(&mut result, &value[copied..])?;
        Ok(result)
    }

    fn apply_json(&self, value: &str) -> Result<String> {
        static STRING: LazyLock<Regex> = LazyLock::new(|| {
            Regex::new(r#""(?:[^"\\]|\\.)*""#).expect("valid JSON string pattern")
        });
        // Paths may be escaped in existing JSON, especially archives made by
        // Python with ensure_ascii enabled. Decode individual strings while
        // preserving all unchanged tokens and surrounding formatting.
        let mut result = String::new();
        let mut end = 0;
        for token in STRING.find_iter(value) {
            append_remapped(&mut result, &value[end..token.start()])?;
            let original = token.as_str();
            if let Ok(decoded) = serde_json::from_str::<String>(original) {
                let updated = self.apply(&decoded)?;
                if updated == decoded {
                    append_remapped(&mut result, original)?;
                } else {
                    let encoded =
                        serde_json::to_string(&updated).map_err(|error| error.to_string())?;
                    append_remapped(&mut result, &encoded)?;
                }
            } else {
                append_remapped(&mut result, original)?;
            }
            end = token.end();
        }
        append_remapped(&mut result, &value[end..])?;
        Ok(result)
    }
}

pub(super) fn remap(doc: &Document, mut blobs: Blobs, r: &Roots) -> Result<(Files, Blobs)> {
    doc.validate(&blobs)?;
    let replacements = Replacements::new(r, doc)?;
    let mut files = Files::new();
    let mut new_bytes = 0usize;
    for (key, original) in &doc.files {
        let entry = match original {
            Entry::Link { link } => {
                let link = replacements.apply(link)?;
                if link.contains(['\0', '\n']) {
                    return Err("Invalid remapped symlink.".into());
                }
                Entry::Link { link }
            }
            Entry::File { blob, mode } if !key.starts_with("data/vela/assets/") => {
                let bytes = &blobs[blob];
                if let Ok(text) = std::str::from_utf8(bytes) {
                    let content = if key.ends_with(".json") {
                        replacements.apply_json(text)?
                    } else {
                        replacements.apply(text)?
                    }
                    .into_bytes();
                    let hash = runtime::sha256(&content);
                    if !blobs.contains_key(&hash) {
                        new_bytes = new_bytes
                            .checked_add(content.len())
                            .ok_or("Remapped backup content is too large.")?;
                        if content.len() > MAX_FILE || new_bytes > MAX_TOTAL {
                            return Err("Remapped backup content is too large.".into());
                        }
                        blobs.insert(hash.clone(), content);
                    }
                    Entry::File {
                        blob: hash,
                        mode: *mode,
                    }
                } else {
                    original.clone()
                }
            }
            _ => original.clone(),
        };
        files.insert(key.clone(), entry);
    }
    let (defaults, more) = defaults(r)?;
    blobs.extend(more);
    for key in &doc.shared {
        let entry = defaults.get(key).ok_or_else(|| {
            format!("Archive needs an unavailable default. Install its Vela integration package before restoring: {key}")
        })?;
        files.insert(key.clone(), entry.clone());
    }
    Ok((files, blobs))
}

fn source_path(r: &Roots, name: &str) -> Result<PathBuf> {
    let path = Path::new(name);
    if name.is_empty()
        || name.contains('\0')
        || path.components().any(|part| {
            let Component::Normal(name) = part else {
                return true;
            };
            name.to_str().is_none_or(|name| {
                EXCLUDED.contains(&name) || matches!(name, "preferences.json" | ".aws")
            })
        })
        || path
            .components()
            .map(|part| part.as_os_str().to_string_lossy())
            .collect::<Vec<_>>()
            .join("/")
            != name
        || [".zip", ".tar.gz", ".baseline"]
            .iter()
            .any(|end| name.ends_with(end))
        || ["packaging/src/", "packaging/pkg/"]
            .iter()
            .any(|prefix| name.starts_with(prefix))
    {
        return Err(format!("Invalid or private source path: {name}"));
    }
    Ok(r.source.join(path))
}

fn command_output(program: &str, args: &[&str]) -> Result<(Vec<u8>, bool)> {
    let mut process = Command::new("timeout")
        .arg("10s")
        .arg(program)
        .args(args)
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .spawn()
        .map_err(|error| error.to_string())?;
    let mut bytes = Vec::new();
    let read = process
        .stdout
        .take()
        .ok_or("Cannot read desktop command output.")?
        .take(MAX_FILE as u64 + 1)
        .read_to_end(&mut bytes);
    if read.is_err() || bytes.len() > MAX_FILE {
        let _ = process.kill();
        let _ = process.wait();
        return Err("Desktop command output unavailable or too large.".into());
    }
    let status = process.wait().map_err(|error| error.to_string())?;
    if status.code() == Some(124) {
        return Err("Desktop command timed out.".into());
    }
    Ok((bytes, status.success()))
}

#[derive(Deserialize)]
struct Manifest {
    source: Vec<String>,
}

fn source_paths(r: &Roots) -> Result<Vec<String>> {
    let names: BTreeSet<String> = if r.source.join(".git").exists() {
        let (output, ok) = command_output(
            "git",
            &["-C", text_path(&r.source)?, "ls-files", "--cached", "-z"],
        )?;
        if !ok {
            return Err("Could not read the Vela source index.".into());
        }
        let output =
            std::str::from_utf8(&output).map_err(|_| "Git index contains an invalid filename.")?;
        output
            .split('\0')
            .filter(|path| !path.is_empty())
            .map(str::to_owned)
            .collect()
    } else if r.source == Path::new("/usr/share/quickshell/vela") {
        let mut args = vec!["-Qlq", "vela"];
        args.extend(INTEGRATION_FILES.iter().map(|(package, _)| *package));
        let (output, _) = command_output("pacman", &args)?;
        // Optional integration packages may be absent. Pacman still returns its
        // verified ownership records for the installed packages.
        let output = std::str::from_utf8(&output)
            .map_err(|_| "Package listing contains an invalid filename.")?;
        let prefix = format!("{}/", text_path(&r.source)?);
        output
            .lines()
            .filter(|path| !path.ends_with('/'))
            .filter_map(|path| path.strip_prefix(&prefix))
            .map(str::to_owned)
            .collect()
    } else {
        read_json::<Manifest>(&r.source.join("packaging/manifest.json"))?
            .map_or_else(BTreeSet::new, |manifest| {
                manifest.source.into_iter().collect()
            })
    };
    if names.len() > MAX_ENTRIES {
        return Err("Vela source has too many tracked files.".into());
    }
    Ok(names.into_iter().collect())
}

fn capture_source(
    r: &Roots,
    include_source: &[String],
    blobs: Blobs,
) -> Result<(Files, Vec<String>, Blobs)> {
    // Count private and source content together when collecting a checkpoint.
    let bytes = blobs
        .values()
        .try_fold(0usize, |total, content| total.checked_add(content.len()))
        .ok_or("Desktop checkpoint is too large.")?;
    let mut result = Collected {
        blobs,
        bytes,
        ..Default::default()
    };
    for relative in source_paths(r)? {
        let Ok(path) = source_path(r, &relative) else {
            continue;
        };
        if path.is_file() && path.canonicalize().is_ok_and(|canonical| canonical == path) {
            result.record(relative, &path)?;
        }
    }
    let tracked = result.files.keys().cloned().collect();
    for relative in include_source {
        let path = source_path(r, relative)?;
        if !path.is_file() || !path.canonicalize().is_ok_and(|canonical| canonical == path) {
            return Err(format!(
                "Source include must be a regular file inside the checkout: {relative}"
            ));
        }
        if !result.files.contains_key(relative) {
            result.record(relative.to_owned(), &path)?;
        }
    }
    Ok((result.files, tracked, result.blobs))
}

pub(super) fn checkpoint(r: &Roots, include_source: &[String]) -> Result<String> {
    let folder = store(r);
    let (private, blobs) = private_snapshot(r)?;
    let (source, source_tracked, blobs) = capture_source(r, include_source, blobs)?;
    let mut snapshot = Snapshot {
        private: Some(private),
        source,
        source_tracked,
    };
    let contents = encoded(&snapshot)?;
    if contents.len() > MAX_FILE {
        return Err("Desktop checkpoint manifest is too large.".into());
    }
    let revision = runtime::sha256(&contents);
    for (hash, bytes) in blobs {
        let destination = folder.join("blobs").join(&hash);
        safe_parent(&destination)?;
        if destination.exists() {
            if runtime::sha256(&read(&destination)?) != hash {
                return Err("Stored checkpoint content is damaged.".into());
            }
        } else {
            atomic(&destination, &bytes, 0o600)?;
        }
    }
    let manifest = folder.join("snapshots").join(format!("{revision}.json"));
    safe_parent(&manifest)?;
    if manifest.exists() {
        if read(&manifest)? != contents {
            return Err("Stored checkpoint manifest is damaged.".into());
        }
    } else {
        atomic(&manifest, &contents, 0o600)?;
    }
    let checked_at = OffsetDateTime::now_utc()
        .format(&Rfc3339)
        .map_err(|_| "Cannot format checkpoint timestamp.")?;
    let warnings = snapshot
        .private
        .take()
        .expect("checkpoint includes private manifest")
        .warnings;
    save(
        &folder.join("latest.json"),
        &json!({
            "revision":revision, "checkedAt":checked_at, "warnings":warnings,
        }),
    )?;
    println!("Checkpoint: {revision}");
    for warning in warnings {
        println!("Needs attention: {warning}");
    }
    Ok(revision)
}

fn read_stored_blob(folder: &Path, hash: &str) -> Result<Vec<u8>> {
    if !is_hash(hash) {
        return Err("Invalid checkpoint content hash.".into());
    }
    let path = folder.join("blobs").join(hash);
    safe_parent(&path)?;
    let bytes = read(&path)?;
    if runtime::sha256(&bytes) != hash {
        return Err("Damaged checkpoint content.".into());
    }
    Ok(bytes)
}

pub(super) fn export_checkpoint(
    r: &Roots,
    output: &Path,
    revision: Option<&str>,
    source: bool,
    include_source: &[String],
) -> Result<()> {
    let folder = store(r);
    let latest = if revision.is_none() {
        read_json::<Value>(&folder.join("latest.json"))?.unwrap_or_default()
    } else {
        Value::Null
    };
    let revision = revision
        .or_else(|| latest["revision"].as_str())
        .filter(|hash| is_hash(hash))
        .ok_or("Invalid snapshot revision.")?;
    let manifest = folder.join("snapshots").join(format!("{revision}.json"));
    safe_parent(&manifest)?;
    let contents = read(&manifest)?;
    if runtime::sha256(&contents) != revision {
        return Err("Damaged checkpoint manifest.".into());
    }
    let snapshot: Snapshot =
        serde_json::from_slice(&contents).map_err(|error| error.to_string())?;
    if !source {
        let private = snapshot
            .private
            .as_ref()
            .ok_or("Checkpoint does not include a private desktop archive.")?;
        let mut blobs = Blobs::new();
        let mut total = 0usize;
        for entry in private.files.values() {
            let Entry::File { blob, .. } = entry else {
                continue;
            };
            if !blobs.contains_key(blob) {
                let content = read_stored_blob(&folder, blob)?;
                total = total
                    .checked_add(content.len())
                    .ok_or("Desktop archive exceeds limits.")?;
                if total > MAX_TOTAL {
                    return Err("Desktop archive exceeds limits.".into());
                }
                blobs.insert(blob.to_owned(), content);
            }
        }
        export_archive(output, private, &blobs)?;
    } else {
        let names = snapshot
            .source_tracked
            .iter()
            .chain(include_source)
            .collect::<BTreeSet<_>>();
        if names.is_empty() {
            return Err("No verified source paths in this checkpoint. Take a new checkpoint or select saved files with --include-source.".into());
        }
        if names.len() > MAX_ENTRIES {
            return Err("Source archive exceeds the entry limit.".into());
        }
        let mut entries = Vec::with_capacity(names.len());
        for relative in names {
            source_path(r, relative)?;
            let Some(Entry::File { blob, mode }) = snapshot.source.get(relative) else {
                return Err(format!(
                    "Source path is missing from the checkpoint: {relative}"
                ));
            };
            if *mode > 0o777 {
                return Err("Invalid checkpoint source file mode.".into());
            }
            entries.push((relative, blob, *mode));
        }
        write_zip(output, |archive| {
            let mut total = 0usize;
            for (relative, blob, mode) in entries {
                let content = read_stored_blob(&folder, blob)?;
                total = total
                    .checked_add(content.len())
                    .ok_or("Source archive exceeds limits.")?;
                if total > MAX_TOTAL {
                    return Err("Source archive exceeds limits.".into());
                }
                write_member(archive, &format!("Vela/{relative}"), mode, &content)?;
            }
            Ok(())
        })?;
    }
    println!("Exported: {}", output.display());
    Ok(())
}

pub(super) async fn software_inventory(r: &Roots) -> Result<()> {
    let (arch, flatpak) = tokio::join!(
        runtime::command("pacman", &["-Qqe"], 20),
        runtime::command("flatpak", &["list", "--app", "--columns=application"], 20),
    );
    let names = |list: std::result::Result<String, _>| {
        list.ok()
            .map(|list| list.lines().map(str::to_owned).collect::<BTreeSet<_>>())
    };
    save(
        &store(r).join("software.json"),
        &json!({
            "archExplicitPackages": names(arch),
            "flatpakApplications": names(flatpak),
        }),
    )
}

pub(super) fn status(r: &Roots) -> Result<Value> {
    let (doc, _) = private_snapshot(r)?;
    Ok(json!({
        "sharedFiles":doc.shared,
        "privateFiles":doc.files.keys().collect::<Vec<_>>(),
        "warnings":doc.warnings,
        "backupDirectory":text_path(&store(r))?,
        "latest":read_json::<Value>(&store(r).join("latest.json"))?,
    }))
}
