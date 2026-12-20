use super::{Process, Result, bus::Bus, lifecycle::private_xvfb, private, status, timeout, wait};
use clap::Args;
use std::fs::{self, File};
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};

#[derive(Args)]
pub struct Options {
    /// Wine or Proton files directory (uses MinGW if headers are absent)
    #[arg(long)]
    wine_root: PathBuf,
    /// Built vela-tray-bridge executable alongside vela-backend
    #[arg(long)]
    bridge: PathBuf,
    #[arg(long, default_value = "Xvfb")]
    xvfb: PathBuf,
}

pub fn run(root: &Path, options: Options) -> Result<()> {
    let wine = options.wine_root.canonicalize()?;
    let bridge = options.bridge.canonicalize()?;
    let temporary = tempfile::Builder::new()
        .prefix("vela-wine-tray-")
        .tempdir()?;
    let base = temporary.path();
    let executable = base.join("fixture.exe");
    if !wine.join("include/wine/windows/windows.h").exists() {
        status(
            timeout("30s", "x86_64-w64-mingw32-gcc")
                .arg("-nostartfiles")
                .arg(root.join("tests/fixtures/wine-tray-menu.c"))
                .arg("-o")
                .arg(&executable)
                .args(["-lshell32", "-luser32"]),
        )?;
    } else {
        let object = base.join("fixture.obj");
        status(
            timeout("30s", "clang")
                .arg("--target=x86_64-windows-gnu")
                .arg("-I")
                .arg(wine.join("include/wine/windows"))
                .arg("-I")
                .arg(wine.join("include/wine/msvcrt"))
                .arg("-c")
                .arg(root.join("tests/fixtures/wine-tray-menu.c"))
                .arg("-o")
                .arg(&object),
        )?;
        status(
            timeout("30s", "lld-link")
                .args(["/entry:mainCRTStartup", "/subsystem:console"])
                .arg(format!("/out:{}", executable.display()))
                .arg(object)
                .arg(format!(
                    "/libpath:{}",
                    wine.join("lib/wine/x86_64-windows").display()
                ))
                .args([
                    "libuser32.a",
                    "libshell32.a",
                    "libkernel32.a",
                    "libmsvcrt.a",
                ]),
        )?;
    }
    let prefix = base.join("prefix");
    fs::create_dir(&prefix)?;
    let (_server, display) = private_xvfb(base, &options.xvfb)?;
    let bus = Bus::new(root)?;
    let configure = |command: &mut Command| {
        private(command, base)
            .env("WINEPREFIX", &prefix)
            .env("WINEDEBUG", "-all")
            .env("WINEDLLOVERRIDES", "winemenubuilder.exe=d")
            .env("DISPLAY", &display)
            .env("DBUS_SESSION_BUS_ADDRESS", &bus.address)
            .env_remove("WINELOADER")
            .env_remove("WINESERVER")
            .env_remove("WINEDLLPATH");
    };
    let log = base.join("fixture.log");
    let output = File::options().create(true).append(true).open(&log)?;
    let spawn = |binary: &Path, args: &[&Path]| -> Result<Process> {
        let mut command = Command::new(binary);
        configure(&mut command);
        Ok(Process(
            command
                .args(args)
                .stdout(output.try_clone()?)
                .stderr(output.try_clone()?)
                .spawn()?,
        ))
    };
    let result = (|| -> Result<()> {
        // Use a real Quickshell watcher, isolated from the user's bus and shell.
        std::os::unix::fs::symlink(root.join("services"), base.join("services"))?;
        let watcher = base.join("watcher.qml");
        fs::copy(root.join("tests/fixtures/wine-watcher.qml"), &watcher)?;
        let mut command = Command::new(bridge.with_file_name("vela-backend"));
        configure(&mut command);
        let mut backend = super::Client::start(&mut command)?;
        backend.subscribe("tray_actions")?;
        let expect = |marker: &str, seconds| {
            wait(seconds, || {
                fs::read_to_string(&log).is_ok_and(|log| log.contains(marker))
            })
            .map_err(|error| format!("{error}\n{}", fs::read_to_string(&log).unwrap_or_default()))
        };
        let mut previous: Vec<String> = Vec::new();
        let mut host = spawn(&bridge, &[])?;
        let _app = spawn(&wine.join("bin/wine"), &[&executable])?;
        expect("published item", 60)?;
        let _watcher = spawn(Path::new("qs"), &[Path::new("-p"), &watcher])?;
        const ROUNDS: usize = 5;
        for round in 0..ROUNDS {
            expect("WATCHER_READY", 10)?;
            let menu = |id: &str, x, y| {
                serde_json::json!({
                    "id": id, "title":"explorer.exe", "x":x, "y":y
                })
            };
            for id in &previous {
                let result = backend.call("tray.context_menu", menu(id, 100, 120))?;
                if result["ok"] != false {
                    return Err("Stale menu request succeeded".into());
                }
            }
            let mut callbacks = Vec::new();
            for index in 0..2 {
                let mut command = timeout("10s", "qs");
                configure(&mut command);
                let output = command
                    .arg("-p")
                    .arg(&watcher)
                    .args(["ipc", "call", "fixture", "activate", &index.to_string()])
                    .output()?;
                let value = String::from_utf8(output.stdout)?;
                let id = value.trim();
                eprintln!("Generation {} icon {} ({id})", round + 1, index + 1);
                if !id.starts_with("vela-xembed/:") || previous.iter().any(|old| old == id) {
                    return Err(format!(
                        "Unexpected Quickshell identity {value:?}: {}",
                        String::from_utf8_lossy(&output.stderr)
                    )
                    .into());
                }
                previous.push(id.to_string());
                wait(10, || {
                    fs::read_to_string(&log)
                        .is_ok_and(|log| log.matches("ACTIVATE_").count() > index)
                })
                .map_err(|error| {
                    format!("{error}\n{}", fs::read_to_string(&log).unwrap_or_default())
                })?;
                let text = fs::read_to_string(&log)?;
                let callback = text
                    .lines()
                    .filter_map(|line| line.strip_prefix("ACTIVATE_"))
                    .nth(index)
                    .ok_or("Missing activation")?
                    .to_owned();
                if !matches!(callback.as_str(), "1" | "2") || callbacks.contains(&callback) {
                    return Err("Duplicate or unexpected Wine activation".into());
                }
                let x = 100 + round * 37 + index * 11;
                let y = 120 + round * 23 + index * 17;
                let response = backend.call("tray.context_menu", menu(id, x, y))?;
                if response["ok"] != true {
                    return Err(format!("Menu failed: {response}").into());
                }
                expect(&format!("MENU_{callback}"), 10)?;
                expect(&format!("X_{x}\nY_{y}\n"), 1)?;
                callbacks.push(callback);
            }
            output.set_len(0)?;
            if round % 2 == 0 {
                status(
                    Command::new("kill")
                        .arg("-TERM")
                        .arg(host.0.id().to_string()),
                )?;
            } else {
                host.0.kill()?;
            }
            expect("WATCHER_EMPTY", 10)?;
            wait(10, || matches!(host.0.try_wait(), Ok(Some(_))))?;
            output.set_len(0)?;
            if round + 1 < ROUNDS {
                host = spawn(&bridge, &[])?;
            }
        }
        backend.close()?;
        Ok(())
    })();
    let mut shutdown = timeout("10s", wine.join("bin/wineserver"));
    configure(&mut shutdown);
    let _ = shutdown
        .arg("-k")
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status();
    result?;
    println!("WINE_TRAY_MENU_PASS: real Wine callback and native menu loop on a private X server");
    Ok(())
}
