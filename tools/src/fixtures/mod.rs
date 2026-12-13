mod actions;
mod audio;
mod bluetooth;
mod bus;
mod integration;
mod lifecycle;
mod network;
pub(crate) mod prepare;
mod wine;
mod workspace;

use crate::{Result, capture, digest, input, package, status, timeout};
use clap::{Subcommand, ValueEnum};
use serde_json::{Value, json};
use std::fs;
use std::path::{Path, PathBuf};
use std::process::{Child, Command, Stdio};
use std::thread;
use std::time::{Duration, Instant};

#[derive(Subcommand)]
pub enum Action {
    BackendArtifact,
    StageBackend {
        destination: PathBuf,
    },
    WineTray(wine::Options),
    Prepare {
        kind: prepare::Kind,
        destination: PathBuf,
        extra: Option<PathBuf>,
    },
    Fixture {
        case: Case,
        args: Vec<PathBuf>,
    },
}

#[derive(Clone, Copy, ValueEnum)]
pub enum Case {
    Core,
    Installation,
    Recovery,
    Actions,
    PrivateBus,
    PackagePayload,
    PackageLifecycle,
    PackageSmoke,
    SetupLifecycle,
    Supervisor,
    BackendSupervisor,
    TrayBridge,
    RuntimeServices,
    RustAudio,
    Audio,
    Integration,
    WorkspaceRecovery,
}

pub fn run(root: &Path, action: Action) -> Result<()> {
    match action {
        Action::BackendArtifact => println!("{}", backend(root)?.display()),
        Action::WineTray(options) => wine::run(root, options)?,
        Action::StageBackend { destination } => {
            let selected = if let Some(path) = std::env::var_os("VELA_SMOKE_BACKEND") {
                path.into()
            } else {
                backend(root)?
            };
            stage_backend(&selected, &destination)?;
        }
        Action::Prepare {
            kind,
            destination,
            extra,
        } => prepare::run(root, kind, &destination, extra.as_deref())?,
        Action::Fixture { case, args } => match case {
            Case::Core => {
                let backend = backend(root)?;
                lifecycle::installation(root)?;
                lifecycle::legacy(root, &backend)?;
                actions::run(&backend)?;
                lifecycle::package_payload(root, &backend)?;
                bus::services(root, &backend)?;
            }
            Case::Installation => lifecycle::installation(root)?,
            Case::Recovery => lifecycle::legacy(root, &backend(root)?)?,
            Case::Actions => actions::run(&backend(root)?)?,
            Case::PrivateBus => bus::services(root, &backend(root)?)?,
            Case::PackagePayload => lifecycle::package_payload(root, &backend(root)?)?,
            Case::PackageLifecycle => lifecycle::package_lifecycle(&args)?,
            Case::PackageSmoke => {
                lifecycle::package_smoke(root, args.first().map(PathBuf::as_path))?
            }
            Case::SetupLifecycle => lifecycle::setup(root, &backend(root)?)?,
            Case::Supervisor | Case::BackendSupervisor => {
                lifecycle::supervisor(root, matches!(case, Case::BackendSupervisor))?
            }
            Case::TrayBridge => lifecycle::tray_bridge(root, args.first().map(PathBuf::as_path))?,
            Case::RuntimeServices => bus::runtime_qml(root, &backend(root)?)?,
            Case::RustAudio | Case::Audio => audio::run(root, matches!(case, Case::RustAudio))?,
            Case::Integration => integration::run(root)?,
            Case::WorkspaceRecovery => workspace::run(root)?,
        },
    }
    Ok(())
}

pub fn backend_candidate(root: &Path) -> PathBuf {
    std::env::var_os("VELA_TEST_BACKEND")
        .filter(|value| !value.is_empty())
        .map(PathBuf::from)
        .unwrap_or_else(|| root.join(".local/bin/vela-backend"))
}

fn backend(root: &Path) -> Result<PathBuf> {
    let candidate = backend_candidate(root);
    let binary = candidate.canonicalize().map_err(|_| format!(
        "Backend unavailable: {}. Run scripts/vela-tools build-backend or set VELA_TEST_BACKEND.", candidate.display()
    ))?;
    let methods = [
        "night_light.set",
        "brightness.request",
        "display.snapshot",
        "tray.context_menu",
    ];
    let requests: String = std::iter::once("ping")
        .chain(methods)
        .enumerate()
        .map(|(id, method)| json!({"v":1,"id":id,"method":method}).to_string() + "\n")
        .collect();
    let result = input(&mut timeout("5s", &binary), requests.as_bytes())?;
    let frames: Vec<Value> = String::from_utf8(result.stdout)?
        .lines()
        .map(serde_json::from_str)
        .collect::<std::result::Result<_, _>>()?;
    let ready = frames.first().ok_or("Missing backend protocol greeting")?;
    if ready["type"] != "ready" || ready["v"] != 1 {
        return Err("Expected protocol v1 ready message".into());
    }
    if std::env::var("VELA_TEST_REQUIRE_BUILD_ID").as_deref() == Ok("1") {
        let build = &ready["build"];
        let source = build["source_sha256"].as_str().unwrap_or_default();
        let capabilities = ready["capabilities"]
            .as_array()
            .ok_or("Missing backend capabilities")?;
        if !regex::Regex::new("^[a-f0-9]{64}$")?.is_match(source)
            || ["version", "compiler", "profile"]
                .iter()
                .any(|key| build[key].as_str().is_none_or(str::is_empty))
            || methods
                .iter()
                .any(|method| !capabilities.contains(&json!(method)))
        {
            return Err("Incomplete backend build metadata or capabilities".into());
        }
    }
    let reply = |id: usize| {
        frames
            .iter()
            .find(|frame| frame["type"] == "response" && frame["id"] == id)
    };
    if !reply(0).is_some_and(|frame| frame["ok"] == true)
        || (1..=methods.len())
            .any(|id| !reply(id).is_some_and(|frame| frame["code"] == "busy_or_unavailable"))
    {
        return Err("Backend incompatible or failed preflight; no fallback was attempted".into());
    }
    eprintln!("Backend build: {}", ready["build"]);
    eprintln!(
        "VELA_TEST_BACKEND={} sha256={} protocol=1 runtime_methods={}",
        binary.display(),
        digest(&binary)?,
        methods.len()
    );
    Ok(binary)
}

fn stage_backend(binary: &Path, destination: &Path) -> Result<()> {
    let directory = destination.join(".local/bin");
    fs::create_dir_all(&directory)?;
    fs::copy(binary, directory.join("vela-backend"))?;
    Ok(())
}

fn private<'a>(command: &'a mut Command, base: &Path) -> &'a mut Command {
    command
        .env("HOME", base.join("home"))
        .env("XDG_CONFIG_HOME", base.join("config"))
        .env("XDG_STATE_HOME", base.join("state"))
        .env("XDG_DATA_HOME", base.join("data"))
        .env("XDG_CACHE_HOME", base.join("cache"))
        .env("XDG_RUNTIME_DIR", base)
        .env("QT_QPA_PLATFORM", "offscreen")
        .env(
            "DBUS_SYSTEM_BUS_ADDRESS",
            "unix:path=/tmp/vela-no-system-bus",
        )
        .env(
            "DBUS_SESSION_BUS_ADDRESS",
            "unix:path=/tmp/vela-no-session-bus",
        )
        .env("PIPEWIRE_REMOTE", "vela-no-pipewire")
        .env("PULSE_SERVER", "unix:/tmp/vela-no-pulse")
        .env_remove("DISPLAY")
        .env_remove("WAYLAND_DISPLAY")
        .env_remove("HYPRLAND_INSTANCE_SIGNATURE")
}

pub(crate) fn wait(seconds: u64, mut condition: impl FnMut() -> bool) -> Result<()> {
    let deadline = Instant::now() + Duration::from_secs(seconds);
    while Instant::now() < deadline {
        if condition() {
            return Ok(());
        }
        thread::sleep(Duration::from_millis(30));
    }
    Err("Timed out waiting for private fixture".into())
}

struct Process(Child);

impl Drop for Process {
    fn drop(&mut self) {
        let _ = self.0.kill();
        let _ = self.0.wait();
    }
}

struct Client {
    child: Process,
    stdin: Option<std::process::ChildStdin>,
    frames: std::sync::mpsc::Receiver<String>,
    pending: Vec<Value>,
    last_id: u64,
}

impl Client {
    fn start(command: &mut Command) -> Result<Self> {
        use std::io::{BufRead, BufReader};
        let mut child = Process(
            command
                .stdin(Stdio::piped())
                .stdout(Stdio::piped())
                .spawn()?,
        );
        let stdin = child.0.stdin.take();
        let stdout = child.0.stdout.take().expect("backend stdout");
        let (send, frames) = std::sync::mpsc::channel();
        thread::spawn(move || {
            for line in BufReader::new(stdout).lines() {
                let Ok(line) = line else { break };
                if send.send(line).is_err() {
                    break;
                }
            }
        });
        let mut client = Self {
            child,
            stdin,
            frames,
            pending: Vec::new(),
            last_id: 0,
        };
        client.receive(|frame| frame["subsystem"] == "backend" && frame["type"] == "ready")?;
        Ok(client)
    }

    fn send(&mut self, method: &str, params: Value) -> Result<u64> {
        use std::io::Write;
        self.last_id += 1;
        let stdin = self.stdin.as_mut().ok_or("Backend stdin is closed")?;
        writeln!(
            stdin,
            "{}",
            json!({"v":1,"id":self.last_id,"method":method,"params":params})
        )?;
        stdin.flush()?;
        Ok(self.last_id)
    }

    fn receive(&mut self, predicate: impl Fn(&Value) -> bool) -> Result<Value> {
        if let Some(index) = self.pending.iter().position(&predicate) {
            return Ok(self.pending.remove(index));
        }
        let deadline = Instant::now() + Duration::from_secs(8);
        loop {
            let line = self
                .frames
                .recv_timeout(deadline.saturating_duration_since(Instant::now()))
                .map_err(|error| format!("Backend response deadline or exit: {error}"))?;
            let value: Value = serde_json::from_str(&line)?;
            if predicate(&value) {
                return Ok(value);
            }
            self.pending.push(value);
        }
    }

    fn reply(&mut self, id: u64) -> Result<Value> {
        self.receive(|frame| frame["type"] == "response" && frame["id"] == id)
    }

    fn call(&mut self, method: &str, params: Value) -> Result<Value> {
        let id = self.send(method, params)?;
        self.reply(id)
    }

    fn subscribe(&mut self, name: &str) -> Result<()> {
        let reply = self.call("subscribe", json!({"subsystem":name}))?;
        assert_eq!(reply["ok"], true, "{reply}");
        Ok(())
    }

    fn close(&mut self) -> Result<()> {
        self.stdin.take();
        let mut exited = None;
        wait(5, || {
            exited = self.child.0.try_wait().ok().flatten();
            exited.is_some()
        })?;
        assert!(exited.unwrap().success());
        Ok(())
    }
}
