use crate::{Result, atomic, capture, digest, remove};
use flate2::{Compression, GzBuilder};
use regex::Regex;
use serde::{Deserialize, Serialize};
use std::collections::{BTreeMap, BTreeSet};
use std::fs::{self, File};
use std::io::{self, Write};
use std::os::unix::fs::{PermissionsExt, symlink};
use std::path::{Component, Path, PathBuf};
use std::process::Command;

pub const COMPONENTS: [&str; 6] = [
    "vela",
    "vela-sddm-config",
    "vela-hyprlock-config",
    "vela-hypridle-config",
    "vela-email-notifier",
    "vela-desktop",
];
const RUNTIME_FILES: [&str; 6] = [
    "shell.qml",
    "Theme.qml",
    "SharedPalette.qml",
    "State.qml",
    "ParticleWallpaper.qml",
    "LICENSE.md",
];

#[derive(Deserialize, Serialize)]
struct Manifest {
    version: u32,
    source: Vec<String>,
    runtime: Vec<String>,
}

pub fn component_for(path: &str) -> &str {
    if path.starts_with("integrations/desktop/sddm/") {
        "vela-sddm-config"
    } else {
        match path {
            "integrations/shared-theme/templates/hyprlock.conf" => "vela-hyprlock-config",
            "integrations/desktop/hypridle.conf" => "vela-hypridle-config",
            "services/email.enabled" => "vela-email-notifier",
            _ => "vela",
        }
    }
}

fn is_runtime(name: &str) -> bool {
    RUNTIME_FILES.contains(&name)
        || [
            "launcher/",
            "services/",
            "notifications/",
            "osd/",
            "icons/",
            "docs/",
            "systemd/",
            "integrations/shared-theme/",
            "integrations/desktop/",
            "integrations/hyprland/",
        ]
        .iter()
        .any(|prefix| name.starts_with(prefix))
        || (!name.contains('/') && name.ends_with(".qml"))
}

impl Manifest {
    fn read(root: &Path) -> Result<Self> {
        let manifest: Self =
            serde_json::from_slice(&fs::read(root.join("packaging/manifest.json"))?)?;
        if manifest.version != 1 {
            return Err("Unsupported package manifest".into());
        }
        Ok(manifest)
    }

    fn check_paths(root: &Path, names: &[String]) -> Result<()> {
        let mut seen = BTreeSet::new();
        for name in names {
            let path = Path::new(name);
            let parts: Vec<_> = path.components().collect();
            if parts.is_empty()
                || parts.iter().any(|p| !matches!(p, Component::Normal(_)))
                || parts
                    .iter()
                    .map(|p| p.as_os_str())
                    .collect::<PathBuf>()
                    .as_os_str()
                    != name.as_str()
                || !seen.insert(name)
            {
                return Err(format!("Invalid or duplicate package path: {name}").into());
            }
            let mut entry = root.to_owned();
            for part in parts {
                entry.push(part);
                if entry.symlink_metadata()?.is_symlink() {
                    return Err(format!("Symbolic link in package path: {name}").into());
                }
            }
            if !entry.is_file() {
                return Err(format!("Missing required package file: {name}").into());
            }
        }
        Ok(())
    }

    fn check_runtime(&self, root: &Path) -> Result<()> {
        Self::check_paths(root, &self.runtime)?;
        if RUNTIME_FILES
            .iter()
            .any(|required| !self.runtime.iter().any(|p| p == required))
        {
            return Err("Runtime manifest omits required root components".into());
        }
        Ok(())
    }

    fn check_tracked(&self, root: &Path) -> Result<()> {
        let probe = Command::new("git")
            .current_dir(root)
            .args(["rev-parse", "--show-toplevel"])
            .output();
        match probe {
            Ok(probe)
                if probe.status.success()
                    && Path::new(String::from_utf8(probe.stdout.clone())?.trim())
                        .canonicalize()?
                        == root => {}
            Ok(_) => return Ok(()),
            Err(error) if error.kind() == io::ErrorKind::NotFound => return Ok(()),
            Err(error) => return Err(error.into()),
        }
        let tracked = tracked(root)?;
        for (section, names) in [("source", &self.source), ("runtime", &self.runtime)] {
            let missing: Vec<_> = tracked
                .iter()
                .filter(|name| (section == "source" || is_runtime(name)) && !names.contains(name))
                .map(String::as_str)
                .collect();
            if !missing.is_empty() {
                return Err(format!(
                    "Tracked files omitted from {section} manifest: {}",
                    missing.join(", ")
                )
                .into());
            }
        }
        Ok(())
    }
}

fn tracked(root: &Path) -> Result<BTreeSet<String>> {
    Ok(capture(
        Command::new("git")
            .current_dir(root)
            .args(["ls-files", "-z"]),
    )?
    .split('\0')
    .filter(|s| !s.is_empty())
    .map(str::to_owned)
    .collect())
}

pub fn manifest(root: &Path, update: bool) -> Result<()> {
    if update {
        let source: Vec<_> = tracked(root)?.into_iter().collect();
        let runtime = source.iter().filter(|p| is_runtime(p)).cloned().collect();
        let manifest = Manifest {
            version: 1,
            source,
            runtime,
        };
        let path = root.join("packaging/manifest.json");
        atomic(&path, |file| {
            serde_json::to_writer_pretty(&mut *file, &manifest)?;
            writeln!(file)?;
            file.as_file()
                .set_permissions(fs::Permissions::from_mode(0o644))?;
            Ok(())
        })?;
    } else {
        let manifest = Manifest::read(root)?;
        manifest.check_tracked(root)?;
        Manifest::check_paths(root, &manifest.source)?;
        manifest.check_runtime(root)?;
        println!(
            "source {}\nruntime {}",
            manifest.source.len(),
            manifest.runtime.len()
        );
    }
    Ok(())
}

fn copy(source: &Path, target: &Path) -> Result<()> {
    fs::create_dir_all(target.parent().ok_or("Missing package path parent")?)?;
    fs::copy(source, target)?;
    Ok(())
}

fn write(path: &Path, content: &str, mode: u32) -> Result<()> {
    fs::create_dir_all(path.parent().ok_or("Missing package path parent")?)?;
    fs::write(path, content)?;
    fs::set_permissions(path, fs::Permissions::from_mode(mode))?;
    Ok(())
}

pub fn install(
    root: &Path,
    destination: &Path,
    component: &str,
    backend_dir: Option<&Path>,
) -> Result<()> {
    if !COMPONENTS.contains(&component) {
        return Err(format!("Unknown package component: {component}").into());
    }
    let manifest = Manifest::read(root)?;
    manifest.check_runtime(root)?;
    let share = destination.join("usr/share/quickshell/vela");
    let backend_dir = backend_dir
        .map(Path::to_owned)
        .unwrap_or_else(|| root.join("backend/target/release"));
    let backends: &[&str] = match component {
        "vela" => &["vela-backend", "vela-tray-bridge"],
        "vela-email-notifier" => &["vela-email-notifier"],
        _ => &[],
    };
    let shell = if component == "vela" {
        let shell = fs::read_to_string(root.join("shell.qml"))?;
        let marker = "    settings.watchFiles: true\n";
        if shell.matches(marker).count() != 1 {
            return Err("Expected one development source-watching setting in shell.qml".into());
        }
        for name in backends {
            if !backend_dir.join(name).is_file() {
                return Err(format!(
                    "Missing backend executable: {}",
                    backend_dir.join(name).display()
                )
                .into());
            }
        }
        Some(shell.replace(marker, "    settings.watchFiles: false\n"))
    } else {
        None
    };
    for path in manifest
        .runtime
        .iter()
        .filter(|p| component_for(p) == component)
    {
        copy(&root.join(path), &share.join(path))?;
    }
    copy(
        &root.join("LICENSE.md"),
        &destination
            .join("usr/share/licenses")
            .join(component)
            .join("LICENSE"),
    )?;
    if component == "vela-sddm-config" {
        copy(
            &root.join("packaging/95-vela-sddm-theme.hook"),
            &destination.join("usr/share/libalpm/hooks/95-vela-sddm-theme.hook"),
        )?;
    }
    if backends.is_empty() {
        return Ok(());
    }
    let anchors = share.join(".local/bin");
    fs::create_dir_all(&anchors)?;
    for name in backends {
        let installed = destination.join("usr/lib/vela").join(name);
        copy(&backend_dir.join(name), &installed)?;
        fs::set_permissions(&installed, fs::Permissions::from_mode(0o755))?;
        let anchor = anchors.join(name);
        remove(&anchor)?;
        symlink(Path::new("../../../../../lib/vela").join(name), anchor)?;
    }
    let Some(shell) = shell else { return Ok(()) };
    write(&share.join("shell.qml"), &shell, 0o644)?;
    let unit = fs::read_to_string(root.join("systemd/vela.service"))?.replace(
        "/usr/bin/qs --no-duplicate -c vela",
        "/usr/bin/vela --no-duplicate",
    );
    write(
        &destination.join("usr/lib/systemd/user/vela.service"),
        &unit,
        0o644,
    )?;
    write(
        &destination.join("usr/bin/vela"),
        "#!/bin/sh\nexport XDG_CONFIG_DIRS=\"${XDG_CONFIG_DIRS:-/etc/xdg}:/usr/share\"\nexec /usr/bin/qs -c vela \"$@\"\n",
        0o755,
    )?;
    write(
        &destination.join("usr/bin/vela-desktop"),
        "#!/bin/sh\nexec /usr/lib/vela/vela-backend desktop /usr/share/quickshell/vela \"$@\"\n",
        0o755,
    )?;
    let session = root.join("integrations/desktop/vela.desktop");
    if session.exists() {
        copy(
            &session,
            &destination.join("usr/share/wayland-sessions/vela.desktop"),
        )?;
    }
    write(
        &destination.join("usr/share/applications/vela.desktop"),
        "[Desktop Entry]\nType=Application\nName=Vela\nComment=Desktop shell and settings\nExec=vela --no-duplicate\nIcon=preferences-desktop\nCategories=Settings;\nTerminal=false\n",
        0o644,
    )
}

pub fn version(recipe: &str) -> Result<&str> {
    let pattern = Regex::new(r"(?m)^pkgver=([A-Za-z0-9._+]+)$")?;
    let versions: Vec<_> = pattern.captures_iter(recipe).collect();
    if versions.len() != 1 {
        return Err("Recipe must define one literal pkgver".into());
    }
    Ok(versions[0].get(1).expect("version capture").as_str())
}

pub fn dependency_name(dependency: &str) -> &str {
    dependency.split(['<', '>', '=']).next().unwrap_or_default()
}

pub fn fields(metadata: &str) -> BTreeMap<&str, Vec<&str>> {
    let mut fields = BTreeMap::<_, Vec<_>>::new();
    for (key, value) in metadata
        .lines()
        .filter_map(|line| line.trim().split_once(" = "))
    {
        fields.entry(key).or_default().push(value);
    }
    fields
}

fn validate_metadata(metadata: &str, version: &str) -> Result<()> {
    let mut sections = metadata.split("\npkgname = ");
    let base = fields(sections.next().unwrap_or_default());
    let archive = format!("vela-{version}.tar.gz");
    if base.get("pkgver").map(Vec::as_slice) != Some(&[version])
        || base.get("source").map(Vec::as_slice) != Some(&[archive.as_str()])
    {
        return Err("Recipe version and source archive metadata differ".into());
    }
    let release = base
        .get("pkgrel")
        .and_then(|v| v.first())
        .ok_or("Missing package release")?;
    let mut seen = BTreeSet::new();
    for section in sections {
        let (name, entries) = section
            .split_once('\n')
            .ok_or("Malformed package section")?;
        let required: &[&str] = match name {
            "vela" => &[],
            "vela-email-notifier" | "vela-sddm-config" | "vela-hyprlock-config" => &["vela"],
            "vela-hypridle-config" => &["vela", "vela-hyprlock-config"],
            "vela-desktop" => &COMPONENTS[..5],
            _ => return Err(format!("Unexpected split package: {name}").into()),
        };
        let expected: BTreeSet<_> = required
            .iter()
            .map(|dep| format!("{dep}={version}-{release}"))
            .collect();
        let actual: BTreeSet<_> = fields(entries)
            .get("depends")
            .into_iter()
            .flatten()
            .filter(|dep| COMPONENTS.contains(&dependency_name(dep)))
            .map(|dep| (*dep).to_owned())
            .collect();
        if !seen.insert(name) || actual != expected {
            return Err(format!("Invalid split package dependencies: {name}").into());
        }
    }
    if seen != BTreeSet::from(COMPONENTS) {
        return Err("Unexpected split package metadata".into());
    }
    Ok(())
}

pub fn source(root: &Path, output: &Path) -> Result<()> {
    let recipe = fs::read_to_string(root.join("packaging/PKGBUILD"))?;
    let version = version(&recipe)?;
    let mut manifest = Manifest::read(root)?;
    manifest.check_tracked(root)?;
    Manifest::check_paths(root, &manifest.source)?;
    manifest.source.sort();
    fs::create_dir_all(output)?;
    let name = format!("vela-{version}");
    let archive = output.join(format!("{name}.tar.gz"));
    let checksum = Regex::new(r"(?m)^sha256sums=\('[^']*'\)$")?;
    if checksum.find_iter(&recipe).count() != 1 {
        return Err("Recipe must define one source checksum".into());
    }
    // The embedded recipe and metadata cannot contain their own archive digest.
    let placeholder = "0".repeat(64);
    let embedded_recipe = checksum.replace(&recipe, format!("sha256sums=('{placeholder}')"));
    let metadata = fs::read_to_string(root.join("packaging/.SRCINFO"))?;
    let embedded_metadata = Regex::new(r"(?m)^\tsha256sums = [^\r\n]*$")?
        .replace(&metadata, format!("\tsha256sums = {placeholder}"));
    atomic(&archive, |file| {
        let zipped = GzBuilder::new().mtime(0).write(file, Compression::best());
        let mut tar = tar::Builder::new(zipped);
        for path in &manifest.source {
            let mut file = File::open(root.join(path))?;
            let metadata = file.metadata()?;
            let mut header = tar::Header::new_gnu();
            header.set_entry_type(tar::EntryType::Regular);
            header.set_mode(if metadata.permissions().mode() & 0o111 != 0 {
                0o755
            } else {
                0o644
            });
            header.set_mtime(0);
            header.set_uid(0);
            header.set_gid(0);
            let entry = Path::new(&name).join(path);
            let embedded = match path.as_str() {
                "packaging/PKGBUILD" => Some(embedded_recipe.as_bytes()),
                "packaging/.SRCINFO" => Some(embedded_metadata.as_bytes()),
                _ => None,
            };
            if let Some(bytes) = embedded {
                header.set_size(bytes.len() as u64);
                tar.append_data(&mut header, entry, bytes)?;
            } else {
                header.set_size(metadata.len());
                tar.append_data(&mut header, entry, &mut file)?;
            }
        }
        tar.into_inner()?
            .finish()?
            .as_file()
            .set_permissions(fs::Permissions::from_mode(0o644))?;
        Ok(())
    })?;
    let hash = digest(&archive)?;
    let recipe = checksum.replace(&recipe, format!("sha256sums=('{hash}')"));
    fs::write(output.join("PKGBUILD"), recipe.as_bytes())?;
    let metadata = capture(
        Command::new("makepkg")
            .arg("--printsrcinfo")
            .current_dir(output),
    )?;
    validate_metadata(&metadata, version)?;
    fs::write(output.join(".SRCINFO"), metadata)?;
    println!("{}", archive.display());
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn rejects_unreviewed_package_paths_before_staging() {
        let root = tempfile::tempdir().unwrap();
        let root = root.path();
        fs::create_dir(root.join("real")).unwrap();
        fs::write(root.join("real/file"), "fixture").unwrap();
        symlink("real", root.join("alias")).unwrap();
        symlink("real/file", root.join("linked")).unwrap();
        Manifest::check_paths(root, &["real/file".into()]).unwrap();
        for path in [
            "../outside",
            "/absolute",
            "real/../real/file",
            "real//file",
            "alias/file",
            "linked",
            "missing",
            "real",
            "",
        ] {
            assert!(
                Manifest::check_paths(root, &[path.into()]).is_err(),
                "{path}"
            );
        }
        assert!(Manifest::check_paths(root, &["real/file".into(), "real/file".into()]).is_err());
    }

    #[test]
    fn validates_exact_split_dependencies() {
        let metadata = include_str!("../../packaging/.SRCINFO");
        let version = version(include_str!("../../packaging/PKGBUILD")).unwrap();
        validate_metadata(metadata, version).unwrap();
        let loose_dependency =
            metadata.replace(&format!("depends = vela={version}-"), "depends = vela>=");
        assert!(validate_metadata(&loose_dependency, version).is_err());
        let duplicate = format!("{metadata}\npkgname = vela\n");
        assert!(validate_metadata(&duplicate, version).is_err());
        assert!(super::version("pkgver=1\npkgver=2\n").is_err());
    }
}
