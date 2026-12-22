use super::{
    Process, Result, Value, backend, capture, json, package, private, stage_backend, status,
    timeout, wait,
};
use crate::output;
use std::collections::{BTreeMap, BTreeSet};
use std::fs::{self, File};
use std::os::unix::fs::{PermissionsExt, symlink};
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::thread;
use std::time::Duration;

fn write(path: &Path, data: impl AsRef<[u8]>, mode: u32) -> Result<()> {
    fs::create_dir_all(path.parent().ok_or("Fixture path needs a parent")?)?;
    fs::write(path, data)?;
    fs::set_permissions(path, fs::Permissions::from_mode(mode))?;
    Ok(())
}

pub(super) fn copy_tree(source: &Path, dest: &Path) -> Result<()> {
    fs::create_dir_all(dest)?;
    for item in fs::read_dir(source)? {
        let item = item?;
        let from = item.path();
        let to = dest.join(item.file_name());
        let kind = item.file_type()?;
        if kind.is_dir() {
            copy_tree(&from, &to)?;
        } else if kind.is_symlink() {
            if !to.is_symlink() {
                symlink(from.read_link()?, to)?;
            }
        } else {
            fs::copy(from, to)?;
        }
    }
    Ok(())
}

pub(super) fn tool_path(bin: &Path) -> Result<std::ffi::OsString> {
    let mut paths = vec![bin.into()];
    paths.extend(std::env::split_paths(
        &std::env::var_os("PATH").unwrap_or_default(),
    ));
    Ok(std::env::join_paths(paths)?)
}

pub fn installation(root: &Path) -> Result<()> {
    let temporary = tempfile::Builder::new()
        .prefix("vela-install-test-")
        .tempdir()?;
    let base = temporary.path();
    let checkout = base.join("project with spaces");
    let bin = base.join("bin");
    fs::create_dir(&checkout)?;
    fs::create_dir_all(checkout.join("scripts"))?;
    fs::create_dir_all(checkout.join("systemd"))?;
    for file in [
        "install.sh",
        "update.sh",
        "uninstall.sh",
        "scripts/vela-tools",
        "systemd/vela.service",
    ] {
        fs::copy(root.join(file), checkout.join(file))?;
    }
    write(&checkout.join(".gitignore"), ".local/\n", 0o644)?;
    let cargo = bin.join("cargo");
    write(
        &cargo,
        r#"#!/bin/sh
set -eu
if [ "$1" = run ]; then
    shift
    while [ "$1" != -- ]; do shift; done
    shift
    exec "$VELA_FIXTURE_TOOLS" "$@"
fi
[ "$1" = build ] && [ "$2" = --locked ] && [ "$3" = --release ]
[ ! -e "$VELA_FIXTURE_FAIL" ] || exit 7
while [ "$1" != --target-dir ]; do shift; done
dest="$2/release"
mkdir -p "$dest"
cat > "$dest/vela-backend" <<'BACKEND'
#!/bin/sh
case "${1:-}" in
    --version) echo 'vela fixture' ;;
    preferences) echo '{"path":"fixture-preferences.json"}' ;;
    *) cat >/dev/null; echo '{"v":1,"type":"response","id":1,"ok":true}' ;;
esac
BACKEND
chmod 755 "$dest/vela-backend"
cp "$dest/vela-backend" "$dest/vela-tray-bridge"
cp "$dest/vela-backend" "$dest/vela-email-notifier"
"#,
        0o755,
    )?;
    let destination = base.join("config/quickshell/vela");
    let unit = base.join("config/systemd/user/vela.service");
    let fail = base.join("fail-build");
    let tools = std::env::current_exe()?;
    let path = tool_path(&bin)?;
    let call = |checkout: &Path, action: &str, args: &[&str], succeeds: bool| -> Result<String> {
        let mut command = timeout("30s", checkout.join(format!("{action}.sh")));
        let result = private(&mut command, base)
            .env("PATH", &path)
            .env("VELA_FIXTURE_TOOLS", &tools)
            .env("VELA_FIXTURE_FAIL", &fail)
            .arg("--no-service")
            .args(args)
            .output()?;
        let diagnostic =
            String::from_utf8_lossy(&[result.stdout, result.stderr].concat()).into_owned();
        assert_eq!(result.status.success(), succeeds, "{action}: {diagnostic}");
        Ok(diagnostic)
    };
    assert!(call(&checkout, "update", &[], false)?.contains("No Git checkout"));
    fs::write(&fail, "")?;
    call(&checkout, "install", &[], false)?;
    assert!(!destination.exists());
    fs::remove_file(&fail)?;
    write(&destination.join("keep.txt"), "original", 0o640)?;
    fs::create_dir_all(unit.parent().unwrap())?;
    symlink("/nonexistent/original-vela.service", &unit)?;
    call(&checkout, "install", &[], true)?;
    assert_eq!(destination.canonicalize()?, checkout);
    for name in ["vela-backend", "vela-tray-bridge", "vela-email-notifier"] {
        let anchor = destination.join(".local/bin").join(name);
        assert!(anchor.is_symlink());
        assert!(
            anchor
                .canonicalize()?
                .starts_with(base.join("data/vela/development"))
        );
    }
    call(&checkout, "install", &[], true)?;
    call(&checkout, "update", &["--local"], true)?;
    let binary = checkout.join(".local/bin/vela-backend");
    let previous = fs::read(&binary)?;
    fs::write(&fail, "")?;
    call(&checkout, "update", &["--local"], false)?;
    assert_eq!(fs::read(&binary)?, previous);
    fs::remove_file(&fail)?;
    let other = base.join("other checkout");
    copy_tree(&checkout, &other)?;
    assert!(call(&other, "install", &[], false)?.contains("Another checkout"));
    fs::remove_file(&destination)?;
    write(&destination.join("foreign.txt"), "private", 0o600)?;
    call(&checkout, "install", &[], false)?;
    call(&checkout, "uninstall", &[], false)?;
    assert_eq!(
        fs::read_to_string(destination.join("foreign.txt"))?,
        "private"
    );
    fs::remove_dir_all(&destination)?;
    symlink(&checkout, &destination)?;
    call(&checkout, "uninstall", &[], true)?;
    assert_eq!(
        fs::read_to_string(destination.join("keep.txt"))?,
        "original"
    );
    assert_eq!(
        unit.read_link()?,
        Path::new("/nonexistent/original-vela.service")
    );
    call(&checkout, "uninstall", &[], true)?;

    let git = |directory: &Path, args: &[&str]| {
        capture(
            Command::new("git")
                .current_dir(directory)
                .args([
                    "-c",
                    "user.email=fixture@example.invalid",
                    "-c",
                    "user.name=Vela fixture",
                ])
                .args(args),
        )
    };
    git(&checkout, &["init", "-b", "main"])?;
    git(&checkout, &["add", "."])?;
    git(&checkout, &["commit", "-m", "Initial fixture"])?;
    let original = git(&checkout, &["rev-parse", "HEAD"])?;
    git(
        base,
        &["clone", "--bare", checkout.to_str().unwrap(), "origin.git"],
    )?;
    let origin = base.join("origin.git");
    git(
        &checkout,
        &["remote", "add", "origin", origin.to_str().unwrap()],
    )?;
    git(&checkout, &["fetch", "origin"])?;
    git(&checkout, &["branch", "--set-upstream-to=origin/main"])?;
    git(base, &["clone", "origin.git", "candidate"])?;
    let candidate = base.join("candidate");
    fs::write(candidate.join("source-change"), "new candidate")?;
    git(&candidate, &["add", "source-change"])?;
    git(&candidate, &["commit", "-m", "Updated fixture"])?;
    git(&candidate, &["push", "origin", "main"])?;
    call(&checkout, "install", &[], true)?;
    fs::write(&fail, "")?;
    call(&checkout, "update", &[], false)?;
    assert_eq!(git(&checkout, &["rev-parse", "HEAD"])?, original);
    assert_eq!(fs::read(binary)?, previous);
    assert!(!checkout.join("source-change").exists());
    fs::remove_file(&fail)?;
    call(&checkout, "update", &[], true)?;
    assert_eq!(
        fs::read_to_string(checkout.join("source-change"))?,
        "new candidate"
    );
    call(&checkout, "uninstall", &[], true)?;
    let fixture = root.join("tests/fixtures/legacy/installation");
    let state = base.join("state/vela");
    let saved = fs::read_to_string(fixture.join("installation.json"))?.replace(
        "/vela-legacy-fixture",
        base.to_str().ok_or("Invalid fixture path")?,
    );
    fs::rename(&destination, state.join("backups/0"))?;
    fs::rename(&unit, state.join("backups/1"))?;
    fs::copy(fixture.join("keep.txt"), state.join("backups/0/keep.txt"))?;
    assert_eq!(
        state.join("backups/1").read_link()?,
        Path::new(fs::read_to_string(fixture.join("unit-link-target"))?.trim())
    );
    write(&state.join("installation.json"), saved, 0o600)?;
    symlink(&checkout, &destination)?;
    symlink(checkout.join("systemd/vela.service"), &unit)?;
    call(&checkout, "update", &["--local"], true)?;
    call(&checkout, "uninstall", &[], true)?;
    assert_eq!(
        fs::read_to_string(destination.join("keep.txt"))?,
        "original"
    );
    assert_eq!(
        unit.read_link()?,
        Path::new("/nonexistent/original-vela.service")
    );
    println!(
        "PASS: install, local and remote update, build failures, ownership and backup restoration"
    );
    Ok(())
}

fn setup_action(
    binary: &Path,
    root: &Path,
    base: &Path,
    bin: &Path,
    request: Value,
) -> Result<Value> {
    let mut command = timeout("15s", binary);
    private(&mut command, base)
        .env("PATH", tool_path(bin)?)
        .arg("setup")
        .arg(root);
    // Reviewed setup failures have structured replies even when the command exits nonzero.
    let mut child = command
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()?;
    std::io::Write::write_all(
        &mut child.stdin.take().unwrap(),
        (request.to_string() + "\n").as_bytes(),
    )?;
    let result = child.wait_with_output()?;
    if result.stdout.is_empty() {
        return Err(String::from_utf8_lossy(&result.stderr).into_owned().into());
    }
    Ok(serde_json::from_slice(&result.stdout)?)
}

pub fn legacy(root: &Path, binary: &Path) -> Result<()> {
    let temporary = tempfile::Builder::new()
        .prefix("vela-legacy-test-")
        .tempdir()?;
    let base = temporary.path();
    let fixtures = root.join("tests/fixtures/legacy");
    let desktop = |args: &[&Path], ok: bool| -> Result<String> {
        let mut command = timeout("15s", binary);
        let result = private(&mut command, base)
            .arg("desktop")
            .arg(root)
            .arg("--system-root")
            .arg(base)
            .args(args)
            .output()?;
        let message =
            String::from_utf8_lossy(&[result.stdout, result.stderr].concat()).into_owned();
        assert_eq!(result.status.success(), ok, "{message}");
        Ok(message)
    };
    let restore = Path::new("restore");
    let archive = fixtures.join("private.zip");
    let review = desktop(&[restore, &archive], true)?;
    let token =
        regex::Regex::new(r"(?im)^(?:\d+ changes?\. )?(?:Apply|Review) token: ([0-9a-f]{64})$")?;
    let token = token
        .captures(&review)
        .ok_or(review.as_str())?
        .get(1)
        .unwrap()
        .as_str();
    desktop(
        &[restore, &archive, Path::new("--apply"), Path::new(token)],
        true,
    )?;
    let prefs = base.join("config/vela/preferences.json");
    let wallpaper: Value =
        serde_json::from_slice(&fs::read(base.join("config/vela/wallpaper.json"))?)?;
    let image = Path::new(wallpaper["displays"]["*"]["path"].as_str().unwrap());
    assert!(image.starts_with(base.join("data/vela/assets")));
    assert_eq!(fs::read(image)?, b"\xffsynthetic image");
    let helper = base.join("home/.local/bin/demo");
    let value: Value = serde_json::from_slice(&fs::read(&prefs)?)?;
    assert_eq!(value["directory"], json!(base.join("home/Documents")));
    assert_eq!(helper.metadata()?.permissions().mode() & 0o777, 0o750);
    assert!(
        fs::read_to_string(base.join("config/hypr/hyprland.lua"))?
            .contains(helper.to_str().unwrap())
    );
    assert!(base.join("config/uwsm/env").is_file());

    let store = base.join("state/vela/desktop-backups");
    copy_tree(&fixtures.join("checkpoint"), &store)?;
    let archive = base.join("checkpoint.zip");
    let latest: Value = serde_json::from_slice(&fs::read(store.join("latest.json"))?)?;
    let revision = Path::new(
        latest["revision"]
            .as_str()
            .ok_or("Missing legacy revision")?,
    );
    desktop(
        &[
            Path::new("export"),
            &archive,
            Path::new("--source"),
            Path::new("--revision"),
            revision,
        ],
        true,
    )?;
    assert_eq!(fs::metadata(&archive)?.permissions().mode() & 0o777, 0o600);
    let file = "Vela/backend/example.sh";
    assert_eq!(
        capture(Command::new("bsdtar").arg("-xOf").arg(&archive).arg(file))?,
        "#!/bin/sh\nprintf fixture\n"
    );
    let extracted = base.join("checkpoint-export");
    fs::create_dir(&extracted)?;
    status(
        Command::new("bsdtar")
            .arg("-xf")
            .arg(&archive)
            .arg("-C")
            .arg(&extracted),
    )?;
    assert_eq!(
        fs::metadata(extracted.join(file))?.permissions().mode() & 0o777,
        0o751
    );

    let recovery = store.join("recovery/20260101T000000-01234567");
    copy_tree(&fixtures.join("desktop-recovery"), &recovery)?;
    let applied = fs::read(recovery.join("applied-content"))?;
    write(&prefs, &applied, 0o600)?;
    desktop(&[Path::new("recover"), &recovery], true)?;
    fs::write(&prefs, b"{\"personal\":true}\n")?;
    assert!(
        desktop(
            &[Path::new("recover"), &recovery, Path::new("--apply")],
            false
        )?
        .contains("customization")
    );
    assert_eq!(fs::read(&prefs)?, b"{\"personal\":true}\n");
    fs::write(&prefs, applied)?;
    desktop(
        &[Path::new("recover"), &recovery, Path::new("--apply")],
        true,
    )?;
    assert_eq!(fs::read(&prefs)?, b"{\"old\":true}\n");
    assert_eq!(fs::metadata(&prefs)?.permissions().mode() & 0o777, 0o640);

    let bin = base.join("tools");
    fs::create_dir(&bin)?;
    for name in ["hyprctl", "xdg-desktop-portal", "qs", "uwsm"] {
        symlink("/usr/bin/true", bin.join(name))?;
    }
    write(
        &bin.join("systemctl"),
        "#!/bin/sh\ncase \"$*\" in *is-enabled*) exit 1;; esac\nexit 0\n",
        0o755,
    )?;
    let setup = |request| setup_action(binary, root, base, &bin, request);
    let token = "00000000000000000000000000000001";
    let transaction = base.join("state/vela/setup/transactions").join(token);
    copy_tree(&fixtures.join("setup-recovery"), &transaction)?;
    let journal = transaction.join("journal.json");
    let data = fs::read_to_string(&journal)?.replace(
        "/vela-legacy-fixture/config",
        base.join("config").to_str().unwrap(),
    );
    write(&journal, data, 0o600)?;
    let destination = base.join("config/xdg-desktop-portal/hyprland-portals.conf");
    let applied = fs::read(transaction.join("after-0"))?;
    write(&destination, &applied, 0o600)?;
    let review = setup(json!({"action":"preview-recovery","token":token}))?;
    assert!(review["seal"].is_string(), "{review}");
    let recover = json!({"action":"recover","token":token,"seal":review["seal"]});
    fs::write(&destination, "Private portal settings")?;
    assert!(
        setup(recover.clone())?["error"]
            .as_str()
            .unwrap_or_default()
            .contains("customized")
    );
    fs::write(&destination, applied)?;
    assert!(setup(recover)?.get("error").is_none());
    assert!(!destination.exists());

    // Exercise the native proposal and rollback against a file with private content and mode.
    let base = tempfile::tempdir()?;
    let setup = |request| setup_action(binary, root, base.path(), &bin, request);
    let path = base.path().join("config/hypr/hyprland.conf");
    let before = "# Keep my monitor\nmonitor = preferred\n";
    write(&path, before, 0o640)?;
    let preview = setup(json!({"action":"preview","key":"bindings"}))?;
    assert_eq!(preview["actionable"], true, "{preview}");
    assert_eq!(fs::read_to_string(&path)?, before);
    assert!(setup(json!({"action":"apply","token":preview["token"]}))?["error"].is_string());
    let applied = setup(json!({"action":"apply","token":preview["token"],"seal":preview["seal"]}))?;
    assert!(applied.get("error").is_none(), "{applied}");
    assert!(fs::read_to_string(&path)?.starts_with(before));
    assert!(base.path().join("config/quickshell/vela").is_symlink());
    let review = setup(json!({"action":"preview-recovery","token":preview["token"]}))?;
    let recovered =
        setup(json!({"action":"recover","token":preview["token"],"seal":review["seal"]}))?;
    assert!(recovered.get("error").is_none(), "{recovered}");
    assert_eq!(fs::read_to_string(&path)?, before);
    assert_eq!(path.metadata()?.permissions().mode() & 0o777, 0o640);
    assert!(!base.path().join("config/quickshell/vela").is_symlink());
    println!("PASS: native setup review and recovery, Python-era archive, checkpoint and journals");
    Ok(())
}

fn files(root: &Path, directory: &Path, entries: &mut BTreeSet<PathBuf>) -> Result<()> {
    if !directory.exists() {
        return Ok(());
    }
    for entry in fs::read_dir(directory)? {
        let entry = entry?;
        let kind = entry.file_type()?;
        if kind.is_dir() {
            files(root, &entry.path(), entries)?;
        } else {
            entries.insert(entry.path().strip_prefix(root)?.into());
        }
    }
    Ok(())
}

fn fake_binaries(root: &Path, binary: &Path) -> Result<PathBuf> {
    let bins = root.join("backends");
    fs::create_dir_all(&bins)?;
    symlink(binary, bins.join("vela-backend"))?;
    write(&bins.join("vela-tray-bridge"), "#!/bin/sh\nexit 1\n", 0o755)?;
    write(
        &bins.join("vela-email-notifier"),
        "#!/bin/sh\nexit 1\n",
        0o755,
    )?;
    Ok(bins)
}

pub fn package_payload(root: &Path, binary: &Path) -> Result<()> {
    let temporary = tempfile::Builder::new()
        .prefix("vela-package-test-")
        .tempdir()?;
    let base = temporary.path();
    let bins = fake_binaries(base, binary)?;
    let mut owned = BTreeMap::new();
    let mut seen = BTreeSet::new();
    for component in package::COMPONENTS {
        let staged = base.join(component);
        package::install(root, &staged, component, Some(&bins))?;
        let mut entries = BTreeSet::new();
        files(&staged, &staged, &mut entries)?;
        assert!(entries.is_disjoint(&seen) && entries.iter().all(|path| path.starts_with("usr")));
        seen.extend(entries.iter().cloned());
        owned.insert(component, entries);
    }
    assert_eq!(owned["vela-desktop"].len(), 1);
    assert!(
        owned["vela-sddm-config"]
            .contains(Path::new("usr/share/libalpm/hooks/95-vela-sddm-theme.hook"))
    );
    let tools = base.join("tools");
    fs::create_dir(&tools)?;
    for name in ["Hyprland", "hyprctl", "hyprland", "hyprlock", "hypridle"] {
        symlink("/usr/bin/true", tools.join(name))?;
    }
    for bits in 0..16 {
        let staged = base.join(format!("combination-{bits}"));
        fs::create_dir(&staged)?;
        status(
            Command::new("cp")
                .arg("-al")
                .arg(base.join("vela/."))
                .arg(&staged),
        )?;
        let selected: Vec<_> = package::COMPONENTS[1..5]
            .iter()
            .enumerate()
            .filter_map(|(index, name)| (bits & (1 << index) != 0).then_some(*name))
            .collect();
        for name in &selected {
            status(
                Command::new("cp")
                    .arg("-al")
                    .arg(base.join(name).join("."))
                    .arg(&staged),
            )?;
        }
        let share = staged.join("usr/share/quickshell/vela");
        assert_eq!(
            share.join("services/email.enabled").is_file(),
            bits & 8 != 0
        );
        assert_eq!(
            share.join(".local/bin/vela-email-notifier").is_file(),
            bits & 8 != 0
        );
        let setup = |request| setup_action(binary, &share, &staged, &tools, request);
        let defaults = |system| -> Result<String> {
            let mut command = timeout("15s", binary);
            private(&mut command, &staged)
                .env("PATH", tool_path(&tools)?)
                .args(["desktop"])
                .arg(&share)
                .arg("--system-root")
                .arg(&staged)
                .arg("defaults");
            if system {
                command.arg("--system");
            }
            capture(&mut command)
        };
        assert_eq!(
            defaults(true)?.contains("etc/sddm.conf.d/10-vela.conf"),
            bits & 1 != 0
        );
        let defaults = defaults(false)?;
        let idle = bits & 6 == 6;
        assert_eq!(defaults.contains("/hypr/hyprlock.conf"), bits & 2 != 0);
        assert_eq!(defaults.contains("/hypr/hypridle.conf"), idle);
        assert_eq!(
            defaults.contains("/graphical-session.target.wants/hypridle.service"),
            idle
        );
        let locking = |result: Value| -> Value {
            result["rows"]
                .as_array()
                .unwrap()
                .iter()
                .find(|row| row["key"] == "locking")
                .unwrap()
                .clone()
        };
        let info = locking(setup(json!({"action":"status"}))?);
        for name in &package::COMPONENTS[2..4] {
            assert_eq!(
                info["detail"].as_str().unwrap_or_default().contains(name),
                !selected.contains(name)
            );
        }
        assert!(
            setup(json!({"action":"preview","key":"desktop"}))?
                .get("error")
                .is_none()
        );
        if !idle {
            assert!(
                setup(json!({"action":"preview","key":"locking"}))?["error"]
                    .as_str()
                    .unwrap_or_default()
                    .contains("vela-hypr")
            );
        }
        for name in ["hyprlock.conf", "hypridle.conf"] {
            write(
                &staged.join("config/hypr").join(name),
                "# personal configuration\n",
                0o600,
            )?;
        }
        assert_ne!(
            locking(setup(json!({"action":"status"}))?)["status"],
            "Missing software"
        );
        if bits == 0 {
            let config = staged.join("config");
            fs::create_dir_all(config.join("quickshell"))?;
            symlink(&share, config.join("quickshell/vela"))?;
            status(
                private(&mut timeout("5s", "sh"), &staged)
                    .arg(root.join("tests/uwsm-env.sh"))
                    .current_dir(&share),
            )?;
            status(
                private(&mut timeout("15s", "lua"), &staged)
                    .arg(root.join("tests/desktop-config.lua"))
                    .current_dir(&share)
                    .env("VELA_TEST_DESKTOP_LOADER", "1"),
            )?;
        }
        for name in selected {
            for file in &owned[name] {
                fs::remove_file(staged.join(file))?;
            }
        }
        assert!(share.join("shell.qml").is_file());
        assert_eq!(
            fs::read_to_string(staged.join("config/hypr/hyprlock.conf"))?,
            "# personal configuration\n"
        );
    }
    let generated = capture(
        Command::new("makepkg")
            .arg("--printsrcinfo")
            .current_dir(root.join("packaging")),
    )?;
    assert_eq!(
        generated,
        fs::read_to_string(root.join("packaging/.SRCINFO"))?
    );
    for (key, deps) in package::fields(&generated) {
        if ["depends", "makedepends", "checkdepends"].contains(&key) {
            assert!(
                !deps
                    .iter()
                    .any(|dep| package::dependency_name(dep).starts_with("python"))
            );
        }
    }
    println!(
        "PASS: six disjoint payloads, all sixteen optional package combinations and recipe metadata"
    );
    Ok(())
}

pub fn package_smoke(root: &Path, payload: Option<&Path>) -> Result<()> {
    let temporary = tempfile::Builder::new()
        .prefix("vela-package-smoke-")
        .tempdir()?;
    let staged = if let Some(payload) = payload {
        payload.canonicalize()?
    } else {
        let bins = fake_binaries(temporary.path(), &backend(root)?)?;
        let staged = temporary.path().join("payload");
        package::install(root, &staged, "vela", Some(&bins))?;
        staged
    };
    let share = staged.join("usr/share/quickshell/vela");
    for name in ["vela-backend", "vela-tray-bridge"] {
        let anchor = share.join(".local/bin").join(name);
        assert!(
            anchor.is_symlink() && anchor.canonicalize()? == staged.join("usr/lib/vela").join(name)
        );
        assert!(anchor.metadata()?.permissions().mode() & 0o111 != 0);
    }
    for mode in ["default", "image", "particles"] {
        println!("Package shell smoke: wallpaper={mode}");
        status(
            timeout("30s", "sh")
                .arg(root.join("tests/run-shell-smoke.sh"))
                .env("VELA_SMOKE_SOURCE", &share)
                .env("VELA_SMOKE_WALLPAPER", mode)
                .env("VELA_SMOKE_WATCH_FILES", "false")
                .env("VELA_SMOKE_BACKEND", share.join(".local/bin/vela-backend")),
        )?;
    }
    Ok(())
}

fn qs(base: &Path, seconds: &str) -> Command {
    let mut command = timeout(seconds, "qs");
    private(&mut command, base)
        .arg("-p")
        .arg(base.join("shell.qml"));
    command
}

fn marker(command: &mut Command, expected: &str, forbidden: &str) -> Result<()> {
    let data = output(command)?;
    let log = String::from_utf8_lossy(&[data.stdout, data.stderr].concat()).into_owned();
    assert!(log.contains(expected) && !log.contains(forbidden), "{log}");
    Ok(())
}

pub fn setup(root: &Path, binary: &Path) -> Result<()> {
    let temporary = tempfile::Builder::new()
        .prefix("vela-setup-life-")
        .tempdir()?;
    let base = temporary.path();
    copy_tree(&root.join("services"), &base.join("services"))?;
    stage_backend(binary, base)?;
    fs::copy(
        root.join("tests/setup-lifecycle.qml"),
        base.join("shell.qml"),
    )?;
    for (expected, session) in [("yes", "fixture"), ("no", "fixture"), ("no", "next-login")] {
        marker(
            qs(base, "8s")
                .env("EXPECT_PROMPT", expected)
                .env("XDG_SESSION_ID", session),
            "SETUP_LIFECYCLE_PASS",
            "SETUP_FAIL",
        )?;
    }
    let state: Value =
        serde_json::from_slice(&fs::read(base.join("state/vela/setup/state.json"))?)?;
    assert_eq!(
        state,
        json!({"version":1,"steps":{},"reviewed":false,"welcomeShown":true})
    );
    assert!(!base.join("config").exists());
    println!("PASS: setup welcome once across launches and logins, followed by explicit review");
    Ok(())
}

pub fn supervisor(root: &Path, native: bool) -> Result<()> {
    let temporary = tempfile::Builder::new()
        .prefix("vela-supervisor-")
        .tempdir()?;
    let base = temporary.path();
    let services = base.join("services");
    let shell = base.join("shell.qml");
    fs::create_dir(&services)?;
    fs::copy(
        root.join("services/ProcessSupervisor.qml"),
        services.join("ProcessSupervisor.qml"),
    )?;
    let fixture = if native {
        for name in [
            "Backend.qml",
            "BackendOperation.qml",
            "DesktopAppearanceService.qml",
            "qmldir",
        ] {
            fs::copy(root.join("services").join(name), services.join(name))?;
        }
        stage_backend(&backend(root)?, base)?;
        let applications = base.join("data/applications");
        fs::create_dir_all(&applications)?;
        fs::write(
            applications.join("vela-test-style.desktop"),
            "[Desktop Entry]\nType=Application\nName=Style Fixture\nExec=/bin/true\nIcon=vela-test-style\n",
        )?;
        fs::copy(root.join("tests/backend-diagnostics.qml"), &shell)?;
        marker(&mut qs(base, "15s"), "DIAGNOSTICS_PASS", "DIAGNOSTICS_FAIL")?;
        "backend-lifecycle.qml"
    } else {
        let source = fs::read_to_string(root.join("tests/supervisor.qml"))?
            .replace("\"../services\"", "\"services\"");
        fs::write(&shell, source)?;
        marker(&mut qs(base, "15s"), "SUPERVISOR_PASS", "SUPERVISOR_FAIL")?;
        "supervisor-lifecycle.qml"
    };
    fs::copy(root.join("tests").join(fixture), &shell)?;
    let log = base.join("log");
    let stream = File::create(&log)?;
    let mut child = Process(
        private(&mut Command::new("qs"), base)
            .arg("-p")
            .arg(&shell)
            .stdout(stream.try_clone()?)
            .stderr(stream)
            .spawn()?,
    );
    let pids = |count| -> Result<Vec<u32>> {
        let mut found = Vec::new();
        wait(5, || {
            found = fs::read_to_string(&log)
                .unwrap_or_default()
                .lines()
                .filter_map(|line| line.split_once("CHILD_PID ")?.1.trim().parse().ok())
                .collect();
            found.len() >= count
        })
        .map_err(|error| format!("{error}\n{}", fs::read_to_string(&log).unwrap_or_default()))?;
        Ok(found)
    };
    pids(1)?;
    thread::sleep(Duration::from_millis(1100));
    output(qs(base, "5s").args(["ipc", "--any-display", "call", "test", "reload"]))?;
    let pids = pids(2)?;
    let gone = |pid: u32| !Path::new("/proc").join(pid.to_string()).exists();
    wait(3, || gone(pids[0]))?;
    rustix::process::kill_process(
        rustix::process::Pid::from_child(&child.0),
        rustix::process::Signal::TERM,
    )?;
    wait(5, || child.0.try_wait().is_ok_and(|state| state.is_some()))?;
    wait(3, || pids.iter().copied().all(gone))?;
    println!("PASS: supervisor recovery, reload and child cleanup");
    Ok(())
}

fn check_dependencies(dynamic: &str, declared: &BTreeSet<String>) -> Result<()> {
    let mut needed = 0;
    for line in dynamic.lines().filter(|line| line.contains("(NEEDED)")) {
        let soname = line
            .split_once('[')
            .and_then(|(_, s)| s.strip_suffix(']'))
            .ok_or_else(|| format!("Invalid readelf dependency: {line}"))?;
        needed += 1;
        let dependency = match soname {
            // Arch glibc does not provide individual SONAME dependencies.
            "libc.so.6" | "libm.so.6" | "ld-linux-x86-64.so.2" => "glibc".to_owned(),
            _ => {
                let (name, abi) = soname
                    .rsplit_once(".so.")
                    .ok_or_else(|| format!("Review unversioned dependency {soname}"))?;
                format!("{name}.so={abi}-64")
            }
        };
        if !declared.contains(&dependency) {
            return Err(
                format!("{soname} requires a matching package dependency: {dependency}").into(),
            );
        }
    }
    if needed == 0 {
        return Err("No dynamic dependencies found in readelf output".into());
    }
    Ok(())
}

#[test]
fn checks_actual_sonames_against_core_metadata() {
    let dynamic =
        "0x1 (NEEDED) Shared library: [libc.so.6]\n0x1 (NEEDED) Shared library: [libexample.so.4]";
    for wrong in [
        "libexample",
        "libexample.so",
        "libexample.so=3-64",
        "libexample.so=4-32",
    ] {
        assert!(
            check_dependencies(dynamic, &BTreeSet::from(["glibc".into(), wrong.into()])).is_err()
        );
    }
    let valid = BTreeSet::from(["glibc".into(), "libexample.so=4-64".into()]);
    check_dependencies(dynamic, &valid).unwrap();
    assert!(check_dependencies("", &valid).is_err());
}

pub fn package_lifecycle(archives: &[PathBuf]) -> Result<()> {
    assert_eq!(
        archives.len(),
        package::COMPONENTS.len(),
        "Pass all six actual Vela split-package archives"
    );
    let mut packages = BTreeMap::new();
    let mut versions = BTreeSet::new();
    let mut external = BTreeSet::new();
    let mut core_dependencies = BTreeSet::new();
    let mut mail_dependencies = BTreeSet::new();
    for archive in archives {
        let archive = archive.canonicalize()?;
        let metadata = capture(
            Command::new("bsdtar")
                .arg("-xOf")
                .arg(&archive)
                .arg(".PKGINFO"),
        )?;
        let fields = package::fields(&metadata);
        let name = fields["pkgname"][0];
        assert!(package::COMPONENTS.contains(&name));
        assert!(packages.insert(name.to_owned(), archive).is_none());
        versions.insert(fields["pkgver"][0].to_owned());
        for dep in fields.get("depend").into_iter().flatten() {
            if name == "vela-email-notifier" {
                mail_dependencies.insert((*dep).to_owned());
            }
            if name == "vela" {
                core_dependencies.insert((*dep).to_owned());
            }
            let name = package::dependency_name(dep);
            assert!(!name.starts_with("python"), "Unexpected dependency: {dep}");
            if !package::COMPONENTS.contains(&name) {
                external.insert(dep.replace(">=", "=").replace("<=", "="));
            }
        }
    }
    assert_eq!(versions.len(), 1);
    let version = versions.first().unwrap();
    let temporary = tempfile::Builder::new().prefix("vela-pacman-").tempdir()?;
    let base = temporary.path();
    let root = base.join("root");
    let db = root.join("var/lib/pacman");
    let home = root.join("home/test");
    let config = home.join(".config");
    let personal = config.join("personal");
    let hook_name = "95-vela-sddm-theme.hook";
    let hooks = base.join("hooks");
    let cache = base.join("cache");
    let pacman_config = base.join("pacman.conf");
    for directory in [&db, &hooks, &cache] {
        fs::create_dir_all(directory)?;
    }
    symlink("/dev/null", hooks.join(hook_name))?;
    write(&personal, "preserve", 0o600)?;
    write(
        &pacman_config,
        "[options]\nArchitecture = auto\nSigLevel = Never\nLocalFileSigLevel = Never\n",
        0o600,
    )?;
    let environment = |command: &mut Command| {
        private(command, base)
            .env("HOME", &home)
            .env("XDG_CONFIG_HOME", &config)
            .env("XDG_STATE_HOME", home.join("state"))
            .env("XDG_DATA_HOME", home.join("data"));
    };
    let pacman = |action: &str, args: &[&Path], succeeds: bool| -> Result<String> {
        let mut command = timeout("60s", "fakeroot");
        environment(&mut command);
        command
            .arg("pacman")
            .arg("--root")
            .arg(&root)
            .arg("--dbpath")
            .arg(&db)
            .arg("--logfile")
            .arg(base.join("pacman.log"))
            .arg("--cachedir")
            .arg(&cache)
            .arg("--config")
            .arg(&pacman_config)
            .arg("--hookdir")
            .arg(&hooks)
            .arg("--noconfirm");
        if !action.starts_with("-Q") {
            command.arg("--noscriptlet");
            for dep in &external {
                command.arg("--assume-installed").arg(dep);
            }
        }
        let result = command.arg(action).args(args).output()?;
        let message =
            String::from_utf8_lossy(&[result.stdout, result.stderr].concat()).into_owned();
        assert_eq!(result.status.success(), succeeds, "{message}");
        Ok(message)
    };
    let staged = base.join("old");
    fs::create_dir(&staged)?;
    status(
        Command::new("bsdtar")
            .arg("-xf")
            .arg(&packages["vela"])
            .arg("-C")
            .arg(&staged),
    )?;
    let runtime = Path::new("usr/share/quickshell/vela");
    for name in &package::COMPONENTS[1..5] {
        let component = base.join(name);
        fs::create_dir(&component)?;
        status(
            Command::new("bsdtar")
                .arg("-xf")
                .arg(&packages[*name])
                .arg("-C")
                .arg(&component),
        )?;
        copy_tree(&component.join(runtime), &staged.join(runtime))?;
    }
    let retired = runtime.join("services/desktop.py");
    fs::write(staged.join(&retired), "# Legacy runtime helper fixture\n")?;
    let info = staged.join(".PKGINFO");
    let previous = if let Some((base, release)) = version.rsplit_once('-') {
        if release.parse::<u32>()? == 1 {
            format!("{base}-0")
        } else {
            format!("{base}-{}", release.parse::<u32>()? - 1)
        }
    } else {
        return Err("Missing package release".into());
    };
    fs::write(
        &info,
        fs::read_to_string(&info)?.replace(
            &format!("pkgver = {version}"),
            &format!("pkgver = {previous}"),
        ),
    )?;
    let old = base.join("old.pkg.tar");
    status(
        Command::new("bsdtar")
            .arg("-cf")
            .arg(&old)
            .arg("-C")
            .arg(&staged)
            .args([".PKGINFO", ".BUILDINFO", "usr"]),
    )?;
    pacman("-U", &[&old], true)?;
    let template = root
        .join(runtime)
        .join("integrations/shared-theme/templates/hyprlock.conf");
    assert!(pacman("-Qo", &[&template], true)?.contains("is owned by vela "));
    assert!(root.join(&retired).is_file());
    let initial = fs::read_dir(&config)?.count();
    assert_eq!(initial, 1);
    assert!(
        pacman("-U", &[&packages["vela-desktop"]], false)?
            .to_lowercase()
            .contains("depend")
    );
    let old_default = "# previous Vela default\n";
    let user_files = [
        (config.join("hypr/hyprlock.conf"), template.clone()),
        (
            config.join("hypr/hypridle.conf"),
            root.join(runtime)
                .join("integrations/desktop/hypridle.conf"),
        ),
    ];
    let mut managed = serde_json::Map::new();
    for (path, _) in &user_files {
        write(path, old_default, 0o600)?;
        managed.insert(
            format!("config/{}", path.strip_prefix(&config)?.display()),
            json!({"blob":crate::digest(path)?,"mode":0o600}),
        );
    }
    let ledger = home.join("state/vela/desktop-backups/managed.json");
    write(&ledger, serde_json::to_vec(&managed)?, 0o600)?;
    let parts: Vec<_> = package::COMPONENTS
        .iter()
        .map(|name| packages[*name].as_path())
        .collect();
    pacman("-U", &parts, true)?;
    for name in ["vela-backend", "vela-tray-bridge", "vela-email-notifier"] {
        let binary = root.join("usr/lib/vela").join(name);
        let dynamic = capture(
            Command::new("readelf")
                .env("LC_ALL", "C")
                .arg("-Wd")
                .arg(&binary),
        )?;
        check_dependencies(
            &dynamic,
            if name == "vela-email-notifier" {
                &mail_dependencies
            } else {
                &core_dependencies
            },
        )
        .map_err(|e| format!("{name}: {e}"))?;
        // ldd can report missing symbols without a nonzero exit code.
        let result = output(
            Command::new("ldd")
                .env("LC_ALL", "C")
                .env_remove("LD_LIBRARY_PATH")
                .env_remove("LD_PRELOAD")
                .arg("-r")
                .arg(&binary),
        )?;
        let linked = String::from_utf8([result.stdout, result.stderr].concat())?;
        assert!(
            !linked.contains("not found")
                && !linked.contains("undefined symbol")
                && !linked.contains("libdisplay-info.so"),
            "Unexpected runtime dependencies for {name}:\n{linked}"
        );
    }
    assert!(pacman("-Qo", &[&template], true)?.contains("is owned by vela-hyprlock-config "));
    for name in package::COMPONENTS {
        assert!(pacman("-Q", &[Path::new(name)], true)?.contains(version));
    }
    assert!(!root.join(retired).exists());
    for (path, _) in &user_files {
        assert_eq!(fs::read_to_string(path)?, old_default);
    }
    let share = root.join(runtime);
    fs::create_dir(config.join("quickshell"))?;
    symlink(&share, config.join("quickshell/vela"))?;
    let mut refresh = timeout("10s", "sh");
    environment(&mut refresh);
    status(
        refresh
            .args(["-c", "IN_UWSM_ENV_PRELOADER=true; . \"$1\"", "vela-test"])
            .arg(share.join("integrations/desktop/uwsm-env")),
    )?;
    let refreshed: Vec<_> = user_files
        .iter()
        .map(|(path, template)| -> Result<_> {
            let content = fs::read(path)?;
            assert_eq!(content, fs::read(template)?);
            Ok((path, content))
        })
        .collect::<Result<_>>()?;

    let hook = root.join("usr/share/libalpm/hooks").join(hook_name);
    let theme = "usr/share/sddm/themes/vela";
    let alias = "etc/systemd/system/display-manager.service";
    let link = "/usr/lib/systemd/system/sddm.service";
    fs::create_dir_all(root.join(alias).parent().unwrap())?;
    symlink(link, root.join(alias))?;
    let mut after = serde_json::Map::new();
    after.insert(alias.into(), json!({"link":link}));
    for file in ["Main.qml", "metadata.desktop"] {
        let name = format!("{theme}/{file}");
        write(&root.join(&name), "older managed theme", 0o644)?;
        after.insert(
            name,
            json!({"data":"b2xkZXIgbWFuYWdlZCB0aGVtZQ==","mode":0o644}),
        );
    }
    let before: serde_json::Map<_, _> =
        after.keys().map(|key| (key.clone(), Value::Null)).collect();
    write(
        &root.join("var/lib/vela/sddm-migration.json"),
        json!({"after":after,"before":before}).to_string(),
        0o600,
    )?;
    let hook = fs::read_to_string(hook)?;
    let command = hook
        .lines()
        .find_map(|line| line.strip_prefix("Exec = "))
        .ok_or("Missing SDDM hook command")?;
    let mut words = command.split_whitespace();
    let binary = words.next().ok_or("Missing SDDM backend")?;
    let subcommand = words.next().ok_or("Missing SDDM subcommand")?;
    let source = words.next().ok_or("Missing SDDM source")?;
    assert_eq!(binary, "/usr/lib/vela/vela-backend");
    assert_eq!(subcommand, "sddm-migration");
    let mut refresh = timeout("10s", root.join(binary.trim_start_matches('/')));
    environment(&mut refresh);
    status(
        refresh
            .arg(subcommand)
            .arg(root.join(source.trim_start_matches('/')))
            .args(words)
            .arg("--root")
            .arg(&root),
    )?;
    assert_eq!(root.join(alias).read_link()?, Path::new(link));
    assert_eq!(
        fs::read(root.join(theme).join("Main.qml"))?,
        fs::read(share.join("integrations/desktop/sddm/vela/Main.qml"))?
    );
    pacman("-R", &[Path::new("vela-hyprlock-config")], false)?;
    let parts: Vec<_> = package::COMPONENTS.iter().rev().map(Path::new).collect();
    pacman("-R", &parts, true)?;
    assert!(!template.exists() && !root.join("usr/lib/vela/vela-backend").exists());
    assert_eq!(fs::read_to_string(personal)?, "preserve");
    for (path, bytes) in refreshed {
        assert_eq!(fs::read(path)?, bytes);
    }
    // Also exercise a regular upgrade after all packages have split ownership.
    let mut previous_archives = Vec::new();
    for name in package::COMPONENTS {
        let split = base.join(format!("previous-{name}"));
        fs::create_dir(&split)?;
        status(
            Command::new("bsdtar")
                .arg("-xf")
                .arg(&packages[name])
                .arg("-C")
                .arg(&split),
        )?;
        let info = split.join(".PKGINFO");
        let old_info = fs::read_to_string(&info)?
            .replace(
                &format!("pkgver = {version}"),
                &format!("pkgver = {previous}"),
            )
            .replace(&format!("={version}"), &format!("={previous}"));
        fs::write(info, old_info)?;
        let archive = base.join(format!("previous-{name}.pkg.tar"));
        status(
            Command::new("bsdtar")
                .arg("-cf")
                .arg(&archive)
                .arg("-C")
                .arg(&split)
                .args([".PKGINFO", ".BUILDINFO", "usr"]),
        )?;
        previous_archives.push(archive);
    }
    let previous_paths: Vec<_> = previous_archives.iter().map(PathBuf::as_path).collect();
    pacman("-U", &previous_paths, true)?;
    for name in package::COMPONENTS {
        assert!(pacman("-Q", &[Path::new(name)], true)?.contains(&previous));
    }
    let archive_paths: Vec<_> = archives.iter().map(PathBuf::as_path).collect();
    pacman("-U", &archive_paths, true)?;
    for name in package::COMPONENTS {
        assert!(pacman("-Q", &[Path::new(name)], true)?.contains(version));
    }
    pacman("-R", &parts, true)?;
    assert_eq!(fs::read_to_string(config.join("personal"))?, "preserve");
    println!(
        "PASS: monolithic migration and upgrade/removal of all six split packages preserved private files"
    );
    Ok(())
}

pub(super) fn private_xvfb(directory: &Path, xvfb: &Path) -> Result<(Process, String)> {
    use std::io::{BufRead, BufReader};
    let log = directory.join("display-number");
    let output = File::create(&log)?;
    // Start well above :0. Let Xvfb refuse a collision on this specific display.
    let number = 1000 + std::process::id() % 30_000;
    let display = format!(":{number}");
    let server = Process(
        Command::new(xvfb)
            .arg(&display)
            .args([
                "-displayfd",
                "1",
                "-screen",
                "0",
                "800x600x24",
                "-nolisten",
                "tcp",
                "-noreset",
            ])
            .stdout(output)
            .stderr(Stdio::inherit())
            .spawn()?,
    );
    wait(10, || {
        BufReader::new(File::open(&log).unwrap())
            .lines()
            .next()
            .is_some_and(|entry| entry.is_ok_and(|line| line == number.to_string()))
    })?;
    Ok((server, display))
}

pub fn tray_bridge(root: &Path, xvfb: Option<&Path>) -> Result<()> {
    let directory = tempfile::tempdir()?;
    let (_server, display) =
        private_xvfb(directory.path(), xvfb.unwrap_or_else(|| Path::new("Xvfb")))?;
    status(
        timeout("180s", "dbus-run-session")
            .arg("--")
            .args(["cargo", "test", "--locked", "--manifest-path"])
            .arg(root.join("backend/Cargo.toml"))
            .args(["-p", "xembsni-tray-host", "--", "--test-threads=1"])
            .env("DISPLAY", display)
            .env("VELA_TRAY_ISOLATED", "1")
            .env_remove("WAYLAND_DISPLAY")
            .env_remove("HYPRLAND_INSTANCE_SIGNATURE"),
    )?;
    println!("TRAY_BRIDGE_PASS: private XEmbed capture, visibility, input and SNI registration");
    Ok(())
}
