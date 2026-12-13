use super::{Client, Process, Result, json, private, stage_backend, timeout, wait};
use crate::capture;
use serde_json::Value;
use std::collections::HashMap;
use std::fs;
use std::io::{BufRead, BufReader};
use std::os::unix::fs::{PermissionsExt, symlink};
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::sync::{
    Arc,
    atomic::{AtomicBool, AtomicUsize, Ordering},
};
use zbus::{
    Connection,
    connection::Builder,
    zvariant::{ObjectPath, Value as Variant},
};

const LOGIN: &str = "org.freedesktop.login1";
const SESSION: &str = "/org/freedesktop/login1/session/fixture";
const USER: &str = "/org/freedesktop/login1/user/fixture";
const MANAGER: &str = "/org/freedesktop/login1";
const UPOWER: &str = "org.freedesktop.UPower";
const BATTERY: &str = "/org/freedesktop/UPower/devices/battery_BAT0";
const ACCESSORY: &str = "/org/freedesktop/UPower/devices/battery_mouse";
const MODERN: &str = "org.freedesktop.UPower.PowerProfiles";
const LEGACY: &str = "net.hadess.PowerProfiles";
const MODERN_PATH: &str = "/org/freedesktop/UPower/PowerProfiles";
const LEGACY_PATH: &str = "/net/hadess/PowerProfiles";

pub(super) struct Bus {
    _daemon: Process,
    pub(super) address: String,
}

impl Bus {
    pub(super) fn new(root: &Path) -> Result<Self> {
        let mut command = Command::new("dbus-daemon");
        command.arg(format!(
            "--config-file={}",
            root.join("tests/private-session.conf").display()
        ));
        let mut daemon = Process(
            command
                .args(["--nofork", "--print-address=1"])
                .stdout(Stdio::piped())
                .spawn()?,
        );
        let stdout = daemon.0.stdout.take().expect("D-Bus address pipe");
        let (send, receive) = std::sync::mpsc::sync_channel(1);
        std::thread::spawn(move || {
            let mut line = String::new();
            let result = BufReader::new(stdout).read_line(&mut line).map(|_| line);
            let _ = send.send(result);
        });
        let address = receive
            .recv_timeout(std::time::Duration::from_secs(5))??
            .trim()
            .to_owned();
        if address.is_empty() {
            return Err("Private D-Bus failed to start; socket access is required".into());
        }
        Ok(Self {
            _daemon: daemon,
            address,
        })
    }
}

#[derive(Default)]
struct Visibility {
    locked: AtomicBool,
    inactive: AtomicBool,
    reads: AtomicUsize,
}

struct LoginManager;

#[zbus::interface(name = "org.freedesktop.login1.Manager")]
impl LoginManager {
    fn get_session(&self, _name: &str) -> ObjectPath<'static> {
        ObjectPath::try_from(SESSION).unwrap()
    }
    fn get_user(&self, _uid: u32) -> ObjectPath<'static> {
        ObjectPath::try_from(USER).unwrap()
    }
}

struct LoginUser;

#[zbus::interface(name = "org.freedesktop.login1.User")]
impl LoginUser {
    #[zbus(property)]
    fn display(&self) -> (&str, ObjectPath<'static>) {
        ("fixture", ObjectPath::try_from(SESSION).unwrap())
    }
}

struct LoginSession(Arc<Visibility>);

#[zbus::interface(name = "org.freedesktop.login1.Session")]
impl LoginSession {
    #[zbus(property)]
    fn locked_hint(&self) -> bool {
        self.0.reads.fetch_add(1, Ordering::Relaxed);
        self.0.locked.load(Ordering::SeqCst)
    }
    #[zbus(property)]
    fn active(&self) -> bool {
        self.0.reads.fetch_add(1, Ordering::Relaxed);
        !self.0.inactive.load(Ordering::SeqCst)
    }
}

struct PowerManager;

#[zbus::interface(name = "org.freedesktop.UPower")]
impl PowerManager {
    fn enumerate_devices(&self) -> Vec<ObjectPath<'static>> {
        [BATTERY, ACCESSORY]
            .into_iter()
            .map(|path| ObjectPath::try_from(path).unwrap())
            .collect()
    }
}

struct Battery {
    supply: bool,
    enabled: AtomicBool,
    allow: Arc<AtomicBool>,
}

#[zbus::interface(name = "org.freedesktop.UPower.Device")]
impl Battery {
    #[zbus(property, name = "Type")]
    fn kind(&self) -> u32 {
        2
    }
    #[zbus(property)]
    fn power_supply(&self) -> bool {
        self.supply
    }
    #[zbus(property)]
    fn is_present(&self) -> bool {
        true
    }
    #[zbus(property)]
    fn model(&self) -> &str {
        "Fixture battery"
    }
    #[zbus(property)]
    fn charge_threshold_supported(&self) -> bool {
        true
    }
    #[zbus(property)]
    fn charge_threshold_enabled(&self) -> bool {
        self.enabled.load(Ordering::SeqCst)
    }
    #[zbus(property)]
    fn charge_start_threshold(&self) -> u32 {
        u32::MAX
    }
    #[zbus(property)]
    fn charge_end_threshold(&self) -> u32 {
        80
    }

    fn enable_charge_threshold(&self, enabled: bool) {
        if self.allow.load(Ordering::SeqCst) {
            self.enabled.store(enabled, Ordering::SeqCst);
        }
    }
}

struct Profiles {
    active: String,
    allow: Arc<AtomicBool>,
}

fn choices() -> Vec<HashMap<&'static str, Variant<'static>>> {
    ["balanced", "power-saver", "unknown-driver-profile"]
        .into_iter()
        .map(|name| HashMap::from([("Profile", Variant::from(name))]))
        .collect()
}

macro_rules! profile_interface {
    ($type:ident, $interface:literal) => {
        struct $type(Profiles);

        #[zbus::interface(name = $interface)]
        impl $type {
            #[zbus(property)]
            fn active_profile(&self) -> &str {
                &self.0.active
            }
            #[zbus(property)]
            fn set_active_profile(&mut self, profile: String) {
                if self.0.allow.load(Ordering::SeqCst) {
                    self.0.active = profile;
                }
            }
            #[zbus(property)]
            fn profiles(&self) -> Vec<HashMap<&'static str, Variant<'static>>> {
                choices()
            }
            #[zbus(property)]
            fn performance_degraded(&self) -> &str {
                "fixture-limited"
            }
        }
    };
}

profile_interface!(ModernProfiles, "org.freedesktop.UPower.PowerProfiles");
profile_interface!(LegacyProfiles, "net.hadess.PowerProfiles");

async fn login(bus: &Bus, state: Arc<Visibility>) -> Result<Connection> {
    Ok(Builder::address(bus.address.as_str())?
        .name(LOGIN)?
        .serve_at(MANAGER, LoginManager)?
        .serve_at(SESSION, LoginSession(state))?
        .serve_at(USER, LoginUser)?
        .build()
        .await?)
}

fn checked_request(command: &mut Command, request: Value, succeeds: bool) -> Result<Value> {
    use std::io::Write;
    let mut child = command
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()?;
    writeln!(child.stdin.take().unwrap(), "{request}")?;
    let result = child.wait_with_output()?;
    assert_eq!(
        result.status.success(),
        succeeds,
        "{}\n{}",
        String::from_utf8_lossy(&result.stdout),
        String::from_utf8_lossy(&result.stderr)
    );
    Ok(serde_json::from_slice(&result.stdout)?)
}

#[tokio::main(flavor = "current_thread")]
pub async fn services(root: &Path, binary: &Path) -> Result<()> {
    // Blocking fixture clients wait on the Rust backend while the mock server
    // runs on a separate runtime thread. Both are bound exclusively to this bus.
    let bus = Arc::new(Bus::new(root)?);
    let state = Arc::new(Visibility::default());
    let battery_allow = Arc::new(AtomicBool::new(true));
    let profile_allow = Arc::new(AtomicBool::new(true));
    let mut login_service = login(&bus, state.clone()).await?;
    let power_service = Builder::address(bus.address.as_str())?
        .name(UPOWER)?
        .name(MODERN)?
        .name(LEGACY)?
        .name("org.freedesktop.portal.Desktop")?
        .serve_at("/org/freedesktop/UPower", PowerManager)?
        .serve_at(
            BATTERY,
            Battery {
                supply: true,
                enabled: AtomicBool::new(false),
                allow: battery_allow.clone(),
            },
        )?
        .serve_at(
            ACCESSORY,
            Battery {
                supply: false,
                enabled: AtomicBool::new(false),
                allow: Arc::new(AtomicBool::new(true)),
            },
        )?
        .serve_at(
            MODERN_PATH,
            ModernProfiles(Profiles {
                active: "balanced".into(),
                allow: profile_allow.clone(),
            }),
        )?
        .serve_at(
            LEGACY_PATH,
            LegacyProfiles(Profiles {
                active: "balanced".into(),
                allow: Arc::new(AtomicBool::new(true)),
            }),
        )?
        .build()
        .await?;
    let (_network_service, network) = super::network::serve(&bus.address).await?;
    let runtime = tokio::runtime::Handle::current();
    let fixture_bus = bus.clone();
    let binary = binary.to_owned();
    let bluetooth_backend = binary.clone();
    tokio::task::spawn_blocking(move || -> std::result::Result<(), String> {
        let bus = fixture_bus;
        let run = || -> Result<()> {
            let base = tempfile::tempdir()?;
            let base = base.path();
            let power = |request, succeeds| {
                checked_request(private(&mut timeout("10s", &binary), base)
                    .env("DBUS_SYSTEM_BUS_ADDRESS", &bus.address).arg("power-action"), request, succeeds)
            };
            let initial = power(json!({"action":"read"}), true)?;
            assert_eq!(initial["profiles"], json!(["balanced", "power-saver"]));
            assert_eq!(initial["profileDetail"], "fixture-limited");
            assert_eq!(initial["batteries"], json!([{"path":BATTERY,"name":"Fixture battery","supported":true,"enabled":false,"start":null,"end":80}]));
            assert_eq!(power(json!({"action":"profile","profile":"power-saver"}), true)?["activeProfile"], "power-saver");
            assert!(power(json!({"action":"profile","profile":"performance"}), false)?["error"].as_str().unwrap().contains("power profile"));
            profile_allow.store(false, Ordering::SeqCst);
            assert!(power(json!({"action":"profile","profile":"balanced"}), false)?["error"].as_str().unwrap().contains("not applied"));
            assert_eq!(power(json!({"action":"charge","path":BATTERY,"enabled":true}), true)?["batteries"][0]["enabled"], true);
            assert!(power(json!({"action":"charge","path":ACCESSORY,"enabled":true}), false)?["error"].as_str().unwrap().contains("not supported"));
            assert!(power(json!({"action":"charge","path":BATTERY,"enabled":"false"}), false)?["error"].as_str().unwrap().contains("Invalid"));
            battery_allow.store(false, Ordering::SeqCst);
            assert!(power(json!({"action":"charge","path":BATTERY,"enabled":false}), false)?["error"].as_str().unwrap().contains("not confirmed"));
            runtime.block_on(power_service.release_name(MODERN))?;
            assert_eq!(power(json!({"action":"profile","profile":"power-saver"}), true)?["activeProfile"], "power-saver");
            runtime.block_on(power_service.release_name(LEGACY))?;
            runtime.block_on(power_service.release_name(UPOWER))?;
            let gone = power(json!({"action":"read"}), true)?;
            assert_eq!(gone["profiles"], json!([]));
            assert_eq!(gone["batteries"], json!([]));

            let bin = private_tools(base)?;
            symlink("/usr/bin/true", bin.join("xdg-desktop-portal"))?;
            let path = super::lifecycle::tool_path(&bin)?;
            let diagnostics: Value = serde_json::from_str(&capture(private(&mut timeout("5s", &binary), base)
                .env("PATH", &path).env("DBUS_SESSION_BUS_ADDRESS", &bus.address).arg("integration-diagnostics"))?)?;
            let rows = diagnostics["rows"].as_array().ok_or("Missing diagnostics")?;
            for (key, status) in [("permissions","Available"), ("portal","Owner detected"), ("documents","Not running")] {
                assert!(rows.iter().any(|row| row["key"] == key && row["status"] == status), "{diagnostics}");
            }
            let command = || {
                let mut command = Command::new(&binary);
                private(&mut command, base).env("DBUS_SYSTEM_BUS_ADDRESS", &bus.address)
                    .env("HYPRLAND_INSTANCE_SIGNATURE", "fixture").env("PATH", &path).env_remove("XDG_SESSION_ID");
                command
            };
            let mut client = Client::start(&mut command())?;
            for name in ["keep_awake","storage","storage_actions"] {
                assert_eq!(client.call("subscribe",json!({"subsystem":name}))?["ok"], false);
            }
            for name in ["keep_awake.start","storage.action"] {
                assert_eq!(client.call(name,json!({}))?["code"], "unknown_method");
            }
            let is_animation = |frame: &Value| frame["subsystem"] == "animation" && frame["type"] == "state";
            client.subscribe("animation")?;
            assert_eq!(client.receive(is_animation)?["data"], json!({"locked":false,"active":true}));
            let reads = state.reads.load(Ordering::Relaxed);
            std::thread::sleep(std::time::Duration::from_millis(150));
            assert_eq!(reads, state.reads.load(Ordering::Relaxed));
            for (locked, active) in [(true,true),(false,false),(false,true)] {
                state.locked.store(locked, Ordering::SeqCst);
                state.inactive.store(!active, Ordering::SeqCst);
                let props = HashMap::from([("LockedHint",Variant::from(locked)),("Active",Variant::from(active))]);
                runtime.block_on(login_service.emit_signal(None::<&str>, SESSION, "org.freedesktop.DBus.Properties",
                    "PropertiesChanged", &("org.freedesktop.login1.Session", props, Vec::<String>::new())))?;
                assert_eq!(client.receive(is_animation)?["data"], json!({"locked":locked,"active":active}));
            }
            client.subscribe("session")?;
            client.receive(|frame| frame["subsystem"] == "session" && frame["type"] == "state")?;
            runtime.block_on(login_service.emit_signal(None::<&str>, MANAGER, "org.freedesktop.login1.Manager", "PrepareForSleep", &(false,)))?;
            client.receive(|frame| frame["subsystem"] == "session" && frame["data"]["reconcile"] == true)?;
            client.close()?;
            let mut client = Client::start(command().env("XDG_SESSION_ID","fixture"))?;
            client.subscribe("animation")?;
            client.receive(is_animation)?;
            runtime.block_on(login_service.close())?;
            client.receive(|frame| frame["subsystem"] == "animation" && frame["type"] == "error")?;
            login_service = runtime.block_on(login(&bus, state.clone()))?;
            assert_eq!(client.receive(is_animation)?["data"], json!({"locked":false,"active":true}));
            client.subscribe("night_light")?;
            assert_eq!(client.call("night_light.set", json!({"enabled":true,"temperature":4000}))?["ok"], true);
            let pid = fs::read_to_string(base.join("child"))?;
            let pid = PathBuf::from(format!("/proc/{}", pid.trim()));
            assert!(pid.exists());
            assert_eq!(client.call("cancel", json!({"subsystem":"night_light"}))?["ok"], true);
            wait(4, || !pid.exists())?;
            client.subscribe("display_reads")?;
            let result = client.call("display.snapshot", json!({}))?;
            assert_eq!(result["ok"], true, "{result}");
            fs::write(base.join("stall"), "")?;
            let id = client.send("display.snapshot", json!({}))?;
            std::thread::sleep(std::time::Duration::from_millis(100));
            client.call("cancel", json!({"subsystem":"display_reads"}))?;
            assert_eq!(client.reply(id)?["code"], "cancelled");
            client.close()?;
            runtime.block_on(login_service.close())?;
            super::network::exercise(&bus.address, &binary, &network)?;
            println!("PASS: zbus private UPower, both profile interfaces, logind signals, portal diagnostics and backend recovery");
            Ok(())
        };
        run().map_err(|error| error.to_string())
    }).await??;
    super::bluetooth::run(&bluetooth_backend, &bus.address).await?;
    Ok(())
}

fn private_tools(base: &Path) -> Result<PathBuf> {
    let bin = base.join("bin");
    fs::create_dir(&bin)?;
    let sunset = bin.join("hyprsunset");
    fs::write(
        &sunset,
        r#"#!/bin/sh
case " $* " in *" --version "*) echo 'hyprsunset v0.4.0'; exit;; esac
echo "$$" > "$XDG_RUNTIME_DIR/child"
[ ! -f "$XDG_RUNTIME_DIR/night-fail" ] || exit 1
exec sleep 300
"#,
    )?;
    let hypr = bin.join("hyprctl");
    fs::write(
        &hypr,
        r#"#!/bin/sh
if [ -f "$XDG_RUNTIME_DIR/stall" ]; then exec sleep 300; fi
cat "$XDG_RUNTIME_DIR/monitors.json"
"#,
    )?;
    let pactl = bin.join("pactl");
    fs::write(&pactl, "#!/bin/sh\necho '[]'\n")?;
    for tool in [sunset, hypr, pactl] {
        fs::set_permissions(tool, fs::Permissions::from_mode(0o755))?;
    }
    fs::write(
        base.join("monitors.json"),
        json!([{"name":"DP-999","width":1920,"height":1080,"refreshRate":60,
        "disabled":false,"x":0,"y":0,"scale":1,"availableModes":["1920x1080@60.00Hz"]}])
        .to_string(),
    )?;
    Ok(bin)
}

#[tokio::main(flavor = "current_thread")]
pub async fn runtime_qml(root: &Path, binary: &Path) -> Result<()> {
    let bus = Bus::new(root)?;
    let _login = login(&bus, Arc::new(Visibility::default())).await?;
    let temporary = tempfile::tempdir()?;
    let base = temporary.path();
    let bin = private_tools(base)?;
    let path = super::lifecycle::tool_path(&bin)?;
    super::lifecycle::copy_tree(&root.join("services"), &base.join("services"))?;
    stage_backend(binary, base)?;
    fs::copy(
        root.join("tests/runtime-services.qml"),
        base.join("shell.qml"),
    )?;
    let theme = base.join("data/icons/VelaTest");
    fs::create_dir_all(theme.join("48/apps"))?;
    fs::write(
        theme.join("index.theme"),
        "[Icon Theme]\nName=Vela Test\nDirectories=48/apps\n[48/apps]\nSize=48\nType=Fixed\n",
    )?;
    fs::write(
        theme.join("48/apps/vela-test-style.svg"),
        r#"<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48"><rect width="48" height="48" fill="red"/></svg>"#,
    )?;
    let hicolor = base.join("data/icons/hicolor");
    fs::create_dir_all(hicolor.join("48/apps"))?;
    fs::write(
        hicolor.join("index.theme"),
        "[Icon Theme]\nName=Hicolor\nDirectories=48/apps\n[48/apps]\nSize=48\nType=Fixed\n",
    )?;
    fs::create_dir_all(base.join("data/applications"))?;
    fs::write(
        base.join("data/applications/vela-style.desktop"),
        "[Desktop Entry]\nType=Application\nName=Style Fixture\nExec=/bin/true\nIcon=vela-test-style\n",
    )?;
    for toolkit in ["gtk-3.0", "gtk-4.0"] {
        let directory = base.join("config").join(toolkit);
        fs::create_dir_all(&directory)?;
        fs::write(
            directory.join("settings.ini"),
            "[Settings]\ngtk-theme-name=Private\ngtk-cursor-theme-name=Private cursor\n",
        )?;
    }
    let qt = base.join("config/qt6ct/qt6ct.conf");
    fs::create_dir_all(qt.parent().unwrap())?;
    fs::write(
        &qt,
        "[Appearance]\nstyle=Fusion\ncustom_palette=true\n[Fonts]\nfixed=Monospace\n",
    )?;
    let configure = |command: &mut Command| {
        private(command, base)
            .env("PATH", &path)
            .env("GSETTINGS_BACKEND", "keyfile")
            .env("DBUS_SYSTEM_BUS_ADDRESS", &bus.address)
            .env("HYPRLAND_INSTANCE_SIGNATURE", "fixture")
            .env_remove("XDG_SESSION_ID");
    };
    let mut command = timeout("20s", "qs");
    configure(&mut command);
    command.arg("-p").arg(base.join("shell.qml"));
    let result = tokio::task::spawn_blocking(move || command.output()).await??;
    let log = String::from_utf8_lossy(&[result.stdout, result.stderr].concat()).into_owned();
    assert!(
        result.status.success()
            && log.contains("RUNTIME_QML_PASS")
            && !log.contains("RUNTIME_QML_FAIL"),
        "{log}"
    );
    let mut command = timeout("5s", "gsettings");
    configure(&mut command);
    assert_eq!(
        capture(command.args(["get", "org.gnome.desktop.interface", "color-scheme"]))?.trim(),
        "'prefer-dark'"
    );
    for toolkit in ["gtk-3.0", "gtk-4.0"] {
        let text = fs::read_to_string(base.join("config").join(toolkit).join("settings.ini"))?;
        for expected in [
            "gtk-theme-name=Private\n",
            "gtk-cursor-theme-name=Private cursor\n",
            "gtk-icon-theme-name=VelaTest\n",
            "gtk-font-name=",
        ] {
            assert!(text.contains(expected), "{text}");
        }
    }
    let text = fs::read_to_string(qt)?;
    for expected in [
        "custom_palette=true\n",
        "style=Fusion\n",
        "fixed=Monospace\n",
        "icon_theme=VelaTest\n",
        ",12,",
    ] {
        assert!(text.contains(expected), "{text}");
    }
    assert!(
        !fs::read_dir(base)?
            .filter_map(|entry| entry.ok())
            .any(|entry| entry
                .file_name()
                .to_string_lossy()
                .starts_with("vela-night-"))
    );
    println!(
        "RUNTIME_QML_PASS: display, brightness, Night Light, backend reconnection and explicit appearance choices"
    );
    Ok(())
}
