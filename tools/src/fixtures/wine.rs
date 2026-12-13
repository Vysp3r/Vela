use super::{Process, Result, bus::Bus, lifecycle::private_xvfb, private, status, timeout, wait};
use clap::Args;
use std::fs::{self, File};
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};

#[derive(Args)]
pub struct Options {
    /// Wine distribution with headers and import libraries
    #[arg(long)]
    wine_root: PathBuf,
    /// Built vela-tray-bridge executable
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
    let object = base.join("fixture.obj");
    let executable = base.join("fixture.exe");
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
    let output = File::create(&log)?;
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
        let bridge = spawn(&bridge, &[])?;
        let _app = spawn(&wine.join("bin/wine"), &[&executable])?;
        let expect = |marker, seconds| {
            wait(seconds, || {
                fs::read_to_string(&log).is_ok_and(|log| log.contains(marker))
            })
            .map_err(|error| format!("{error}\n{}", fs::read_to_string(&log).unwrap_or_default()))
        };
        expect("published item", 40)?;
        let service = format!("org.kde.StatusNotifierItem-{}-1", bridge.0.id());
        let mut menu = timeout("10s", "busctl");
        configure(&mut menu);
        status(menu.args([
            "--user",
            "call",
            &service,
            "/StatusNotifierItem",
            "org.kde.StatusNotifierItem",
            "ContextMenu",
            "ii",
            "100",
            "100",
        ]))?;
        expect("WINE_TRAY_MENU_PASS", 10)?;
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
