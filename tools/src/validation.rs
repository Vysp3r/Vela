use crate::{Result, atomic, digest, fixtures, timeout};
use clap::{Args, Subcommand, ValueEnum};
use rustix::process::{Signal, kill_process_group};
use serde::Deserialize;
use serde_json::{Value, json};
use std::collections::{BTreeMap, BTreeSet};
use std::fs::{self, File};
use std::io::Write;
use std::os::unix::fs::PermissionsExt;
use std::os::unix::process::CommandExt;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::thread;
use std::time::{Duration, Instant};

const QML_LINT: &str = "/usr/lib/qt6/bin/qmllint";
const QML_TEST: &str = "/usr/lib/qt6/bin/qmltestrunner";
const WRAPPERS: &[&str] = &[
    "ui",
    "polish-ui",
    "tray-menu",
    "settings-navigation",
    "shell-smoke",
    "integration",
    "wallpaper-ui",
    "wallpaper-activity",
    "memory",
    "audio",
    "capture-preferences",
    "notification-ui",
    "windows-ui",
    "workspace-ui",
    "setup-ui",
];

#[derive(Subcommand)]
pub enum Action {
    Check(Check),
    Lint {
        #[arg(long)]
        record: bool,
    },
}

#[derive(Args)]
pub struct Check {
    mode: Mode,
    #[arg(long)]
    logs: Option<PathBuf>,
}

#[derive(Clone, Copy, PartialEq, ValueEnum)]
enum Mode {
    Fast,
    Full,
    Package,
}

impl Mode {
    fn as_str(self) -> &'static str {
        match self {
            Self::Fast => "fast",
            Self::Full => "full",
            Self::Package => "package",
        }
    }
}

#[derive(Deserialize)]
struct Inventory {
    qml: Vec<String>,
    lua: Vec<String>,
}

pub fn run(root: &Path, action: Action) -> Result<()> {
    match action {
        Action::Check(options) => check(root, options),
        Action::Lint { record } => lint(root, record),
    }
}

fn inventory(root: &Path) -> Result<Inventory> {
    let inventory: Inventory =
        serde_json::from_slice(&fs::read(root.join("tests/validation-manifest.json"))?)?;
    let files: Vec<_> = fs::read_dir(root.join("tests"))?.collect::<std::io::Result<_>>()?;
    for (kind, pattern, listed) in [
        ("qml", Some("tst_"), &inventory.qml),
        ("lua", None, &inventory.lua),
    ] {
        let actual: BTreeSet<_> = files
            .iter()
            .filter_map(|entry| {
                let name = entry.file_name().into_string().ok()?;
                (name.ends_with(&format!(".{kind}"))
                    && pattern.is_none_or(|prefix| name.starts_with(prefix)))
                .then(|| format!("tests/{name}"))
            })
            .collect();
        let declared: BTreeSet<_> = listed.iter().cloned().collect();
        if declared.len() != listed.len() {
            return Err(format!("Validation inventory mismatch: duplicate {kind} entries").into());
        }
        if actual != declared {
            let mismatched: Vec<_> = actual.symmetric_difference(&declared).cloned().collect();
            return Err(format!(
                "Validation inventory mismatch ({kind}): {}",
                mismatched.join(", ")
            )
            .into());
        }
    }
    Ok(inventory)
}

fn executable(name: &str) -> bool {
    let check = |path: &Path| {
        path.metadata()
            .is_ok_and(|metadata| metadata.is_file() && metadata.permissions().mode() & 0o111 != 0)
    };
    if name.contains('/') {
        check(Path::new(name))
    } else {
        std::env::split_paths(&std::env::var_os("PATH").unwrap_or_default())
            .any(|path| check(&path.join(name)))
    }
}

fn prerequisites(mode: Mode) -> Result<()> {
    let mut tools = vec![
        "bash",
        "cargo",
        "rustc",
        "lua",
        "Xvfb",
        "dbus-daemon",
        "dbus-run-session",
        "setpriv",
        "update-desktop-database",
        "timeout",
        QML_TEST,
        QML_LINT,
    ];
    if mode != Mode::Fast {
        tools.extend(["cc", "pkg-config", "qs", "cage"]);
    }
    if mode == Mode::Full {
        tools.extend([
            "/usr/lib/qt6/bin/qml",
            "pipewire",
            "pipewire-pulse",
            "wireplumber",
            "pactl",
            "pacat",
            "pw-dump",
            "pw-link",
            "pw-loopback",
            "pw-play",
        ]);
    }
    let missing: Vec<_> = tools.into_iter().filter(|name| !executable(name)).collect();
    if missing.is_empty() {
        Ok(())
    } else {
        Err(format!(
            "Missing validation prerequisites:\n  {}\nSee docs/testing.md",
            missing.join("\n  ")
        )
        .into())
    }
}

fn identity(root: &Path, command: &[&str]) -> Option<String> {
    let output = timeout("5s", command[0])
        .args(&command[1..])
        .current_dir(root)
        .output()
        .ok()?;
    if !output.status.success() {
        return None;
    }
    let data = if output.stdout.is_empty() {
        output.stderr
    } else {
        output.stdout
    };
    Some(
        String::from_utf8_lossy(&data)
            .trim()
            .chars()
            .take(1000)
            .collect(),
    )
}

struct Suite {
    name: String,
    args: Vec<String>,
    limit: u64,
}

impl Suite {
    fn new(name: impl Into<String>, args: &[&str], limit: u64) -> Self {
        Self {
            name: name.into(),
            args: args.iter().map(|arg| (*arg).into()).collect(),
            limit,
        }
    }
}

fn suites(root: &Path, mode: Mode, logs: &Path, inventory: Inventory) -> Result<Vec<Suite>> {
    let self_path = std::env::current_exe()?;
    let self_path = self_path
        .to_str()
        .ok_or("Invalid validation executable path")?;
    let native = |name, args: &[&str], limit| {
        let mut command = vec![
            self_path,
            "--root",
            root.to_str().expect("UTF-8 checkout path"),
        ];
        command.extend(args);
        Suite::new(name, &command, limit)
    };
    let rust = || {
        [
            "installation",
            "recovery",
            "actions",
            "private-bus",
            "package-payload",
        ]
        .map(|case| native(case, &["fixture", case], 180))
    };
    let mut base = Vec::from(rust());
    base.push(native("qml-lint", &["lint"], 180));
    base.push(Suite::new(
        "launcher-bindings",
        &[
            "bash",
            "tests/benchmark-launcher.sh",
            "LauncherBindings::test_lifetime",
        ],
        45,
    ));
    for name in ["install.sh", "update.sh", "uninstall.sh", "desktop.sh"] {
        base.push(Suite::new(
            format!("syntax-{name}"),
            &["bash", "-n", name],
            15,
        ));
    }
    for (files, executable) in [(inventory.lua, "lua"), (inventory.qml, QML_TEST)] {
        for file in &files {
            let name = Path::new(file)
                .file_stem()
                .and_then(|s| s.to_str())
                .ok_or("Invalid inventory path")?;
            let args = if executable == "lua" {
                vec![executable, file]
            } else if file == "tests/tst_app_menu.qml" {
                vec!["bash", "tests/app-menu.sh"]
            } else {
                vec![executable, "-input", file]
            };
            base.push(Suite::new(name, &args, 45));
        }
    }
    if mode == Mode::Fast {
        return Ok(base);
    }

    let target = logs.join("build/backend");
    let target = target.to_str().ok_or("Invalid log path")?;
    let mut all = vec![
        Suite::new(
            "backend-fmt",
            &[
                "cargo",
                "fmt",
                "--manifest-path",
                "backend/Cargo.toml",
                "--check",
            ],
            60,
        ),
        Suite::new(
            "tools-fmt",
            &[
                "cargo",
                "fmt",
                "--manifest-path",
                "tools/Cargo.toml",
                "--check",
            ],
            60,
        ),
        Suite::new(
            "tools-test",
            &[
                "cargo",
                "test",
                "--locked",
                "--manifest-path",
                "tools/Cargo.toml",
            ],
            600,
        ),
        Suite::new(
            "tools-clippy",
            &[
                "cargo",
                "clippy",
                "--locked",
                "--manifest-path",
                "tools/Cargo.toml",
                "--all-targets",
                "--",
                "-D",
                "warnings",
            ],
            600,
        ),
        Suite::new(
            "backend-test",
            &[
                "cargo",
                "test",
                "--locked",
                "--manifest-path",
                "backend/Cargo.toml",
                "--target-dir",
                target,
            ],
            600,
        ),
        Suite::new(
            "backend-clippy",
            &[
                "cargo",
                "clippy",
                "--locked",
                "--manifest-path",
                "backend/Cargo.toml",
                "--target-dir",
                target,
                "--all-targets",
                "--",
                "-D",
                "warnings",
            ],
            600,
        ),
        Suite::new(
            "backend-build",
            &[
                "cargo",
                "build",
                "--locked",
                "--manifest-path",
                "backend/Cargo.toml",
                "--target-dir",
                target,
            ],
            900,
        ),
    ];
    if mode == Mode::Package {
        all.last_mut()
            .expect("backend build")
            .args
            .push("--release".into());
    }
    all.push(native("backend-identity", &["backend-artifact"], 15));
    if mode == Mode::Package {
        let payload = logs.join("payload");
        let binaries = logs.join("build/backend/release");
        all.extend(rust());
        all.extend([
            native(
                "package-stage",
                &[
                    "package-install",
                    payload.to_str().ok_or("Invalid payload path")?,
                    "--backend-dir",
                    binaries.to_str().ok_or("Invalid backend path")?,
                ],
                60,
            ),
            native(
                "package-smoke",
                &[
                    "fixture",
                    "package-smoke",
                    payload.to_str().ok_or("Invalid payload path")?,
                ],
                180,
            ),
            native("setup-lifecycle", &["fixture", "setup-lifecycle"], 180),
        ]);
        return Ok(all);
    }
    all.extend(base);
    for name in WRAPPERS {
        let script = format!("tests/run-{name}.sh");
        all.push(Suite::new(*name, &["sh", &script], 180));
    }
    for name in [
        "supervisor",
        "backend-supervisor",
        "runtime-services",
        "tray-bridge",
        "package-smoke",
        "setup-lifecycle",
        "rust-audio",
    ] {
        all.push(native(name, &["fixture", name], 180));
    }
    Ok(all)
}

pub(crate) fn execute(command: &mut Command, log: &Path, limit: u64) -> Result<i32> {
    let mut stream = File::create(log)?;
    let mut child = command
        .process_group(0)
        .stdin(Stdio::null())
        .stdout(stream.try_clone()?)
        .stderr(stream.try_clone()?)
        .spawn()?;
    let group = rustix::process::Pid::from_child(&child);
    let end = Instant::now() + Duration::from_secs(limit);
    let result = loop {
        match child.try_wait() {
            Ok(Some(status)) => break Ok(status.code().unwrap_or(1)),
            Err(error) => break Err(error),
            Ok(None) if Instant::now() >= end => {
                let _ = writeln!(stream, "\nVALIDATION TIMEOUT");
                break Ok(124);
            }
            Ok(None) => thread::sleep(Duration::from_millis(30)),
        }
    };
    let _ = kill_process_group(group, Signal::TERM);
    if child.try_wait()?.is_none() {
        thread::sleep(Duration::from_millis(100));
    }
    let _ = kill_process_group(group, Signal::KILL);
    child.wait()?;
    Ok(result?)
}

fn check(root: &Path, options: Check) -> Result<()> {
    let inventory = inventory(root)?;
    prerequisites(options.mode)?;
    let mode = options.mode;
    let logs = match options.logs {
        Some(logs) => logs,
        None => tempfile::Builder::new()
            .prefix("vela-check-")
            .tempdir()?
            .keep(),
    };
    fs::create_dir_all(&logs)?;
    let logs = logs.canonicalize()?;
    let backend = if mode == Mode::Fast {
        fixtures::backend_candidate(root)
    } else {
        logs.join(if mode == Mode::Full {
            "build/backend/debug/vela-backend"
        } else {
            "build/backend/release/vela-backend"
        })
    };
    let tools = BTreeMap::from([
        ("rustc", identity(root, &["rustc", "--version"])),
        ("cargo", identity(root, &["cargo", "--version"])),
        ("quickshell", identity(root, &["qs", "--version"])),
        ("qt", identity(root, &[QML_LINT, "--version"])),
        ("lua", identity(root, &["lua", "-v"])),
    ]);
    let provenance = json!({"mode":mode.as_str(),
        "started_at":identity(root, &["date", "-u", "+%Y-%m-%dT%H:%M:%SZ"]),
        "revision":identity(root, &["git", "rev-parse", "HEAD"]),
        "dirty":identity(root, &["git", "status", "--porcelain"]).map(|value| !value.is_empty()),
        "tools":tools});
    println!("Logs: {}", logs.display());
    let mut results = Vec::new();
    let mut failed = false;
    let binary = std::env::current_exe()?;
    let mut checksum = None;
    for suite in suites(root, mode, &logs, inventory)? {
        let start = Instant::now();
        let log = logs.join(format!("{}.log", suite.name));
        let mut command = Command::new(&suite.args[0]);
        command
            .args(&suite.args[1..])
            .current_dir(root)
            .env("QT_QPA_PLATFORM", "offscreen")
            .env("VELA_TEST_BACKEND", &backend)
            .env("VELA_TEST_TOOLS", &binary)
            .env_remove("VELA_TEST_OPTIONAL_BACKEND");
        if mode != Mode::Fast {
            command.env("VELA_TEST_REQUIRE_BUILD_ID", "1");
        }
        let mut code = match execute(&mut command, &log, suite.limit) {
            Ok(code) => code,
            Err(error) => {
                fs::write(&log, error.to_string())?;
                127
            }
        };
        let output = String::from_utf8_lossy(&fs::read(&log)?).into_owned();
        if code == 0 && output.contains("SKIP ") {
            code = 1;
        }
        if checksum.is_none() || suite.name == "backend-build" {
            checksum = digest(&backend).ok();
        }
        let seconds = (start.elapsed().as_secs_f64() * 100.0).round() / 100.0;
        failed |= code != 0;
        println!(
            "{} {} ({seconds}s)",
            if code == 0 { "PASS" } else { "FAIL" },
            suite.name
        );
        results
            .push(json!({"suite":suite.name,"code":code,"seconds":seconds,"command":suite.args}));
        let payload = json!({"schema_version":1,"provenance":provenance,
            "backend":{"path":backend.canonicalize().unwrap_or_else(|_| backend.clone()),"sha256":checksum},
            "suites":results});
        atomic(&logs.join("results.json"), |file| {
            serde_json::to_writer_pretty(&mut *file, &payload)?;
            writeln!(file)?;
            Ok(())
        })?;
    }
    if failed {
        return Err(format!("Validation failed; see {}", logs.display()).into());
    }
    Ok(())
}

fn qml_files(folder: &Path, nested: bool, files: &mut Vec<PathBuf>) -> Result<()> {
    for entry in fs::read_dir(folder)? {
        let entry = entry?;
        let kind = entry.file_type()?;
        if nested && kind.is_dir() {
            qml_files(&entry.path(), true, files)?;
        } else if kind.is_file() && entry.path().extension().is_some_and(|ext| ext == "qml") {
            files.push(entry.path());
        }
    }
    Ok(())
}

fn lint(root: &Path, record: bool) -> Result<()> {
    let mut qml = Vec::new();
    qml_files(root, false, &mut qml)?;
    for folder in ["launcher", "services", "notifications", "osd"] {
        qml_files(&root.join(folder), true, &mut qml)?;
    }
    qml.sort();
    let pattern = regex::Regex::new(r"^(Warning|Error): .*?:(\d+):\d+: (.*)")?;
    let mut actual = Vec::new();
    for path in qml {
        let result = timeout("30s", QML_LINT)
            .args(["-I", "/usr/lib/qt6/qml"])
            .arg(&path)
            .output()?;
        let diagnostics = [result.stdout, result.stderr].concat();
        let diagnostics = String::from_utf8_lossy(&diagnostics);
        let source = fs::read_to_string(&path)?;
        let source: Vec<_> = source.lines().collect();
        let before = actual.len();
        for line in diagnostics
            .lines()
            .filter_map(|line| pattern.captures(line))
        {
            let index = line[2]
                .parse::<usize>()?
                .checked_sub(1)
                .ok_or("Invalid QML diagnostic line")?;
            let anchor = source
                .get(index)
                .ok_or("Invalid QML diagnostic location")?
                .trim();
            actual.push(json!({"file":path.strip_prefix(root)?,"kind":&line[1],"message":&line[3],"source":anchor}));
        }
        if !result.status.success() && actual.len() == before {
            return Err(format!(
                "Lint failed without diagnostics: {}\n{diagnostics}",
                path.display()
            )
            .into());
        }
    }
    let baseline = root.join("tests/qml-lint-baseline.json");
    if record {
        if actual.iter().any(|row| row["kind"] == "Error") {
            return Err("Cannot baseline errors".into());
        }
        fs::write(baseline, serde_json::to_string_pretty(&actual)? + "\n")?;
        println!(
            "Recorded {} warnings; review every new exception.",
            actual.len()
        );
        return Ok(());
    }
    let expected: Vec<Value> = serde_json::from_slice(&fs::read(baseline)?)?;
    let tally = |rows: &[Value]| {
        let mut map = BTreeMap::new();
        for row in rows {
            *map.entry(row.to_string()).or_insert(0usize) += 1;
        }
        map
    };
    let expected = tally(&expected);
    let count = tally(&actual);
    let diff = |label, from: &BTreeMap<String, usize>, to: &BTreeMap<String, usize>| {
        let mut total = 0;
        for (row, count) in to {
            let delta = count.saturating_sub(from.get(row).copied().unwrap_or(0));
            if delta > 0 {
                println!("{label} {delta} {row}");
            }
            total += delta;
        }
        total
    };
    let added = diff("NEW", &expected, &count);
    let removed = diff("RESOLVED (update baseline)", &count, &expected);
    println!(
        "QML lint: {} known warnings, {added} new, {removed} resolved",
        actual.len()
    );
    if added != 0 || removed != 0 {
        return Err("QML lint baseline changed".into());
    }
    Ok(())
}
