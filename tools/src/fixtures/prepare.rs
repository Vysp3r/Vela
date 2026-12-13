use super::{Result, json};
use clap::ValueEnum;
use flate2::{Compression, write::ZlibEncoder};
use std::fs;
use std::io::Write;
use std::path::Path;

#[derive(Clone, Copy, ValueEnum)]
pub enum Kind {
    Launcher,
    UiCheck,
    SettingsNavigation,
    Polish,
    Memory,
    WallpaperImage,
    ShellSmoke,
}

pub fn run(root: &Path, kind: Kind, destination: &Path, extra: Option<&Path>) -> Result<()> {
    match kind {
        Kind::Launcher => launcher(destination),
        Kind::UiCheck => check_ui(destination, extra.ok_or("Missing desktop-entry directory")?),
        Kind::WallpaperImage => image(destination, 1, 1, &[0x12, 0x34, 0x56, 0xff]),
        Kind::ShellSmoke => shell_smoke(root, destination),
        Kind::SettingsNavigation | Kind::Polish | Kind::Memory => {
            let ui = fs::read_to_string(root.join("tests/ui.qml"))?;
            let (source, _) = ui
                .split_once("    property int step: 0")
                .ok_or("Missing UI fixture step marker")?;
            let mut source = source.to_owned();
            let fragment = match kind {
                Kind::SettingsNavigation => {
                    source.push_str("    property int step: 0\n");
                    "settings-navigation.inc"
                }
                Kind::Memory => {
                    image(
                        extra.ok_or("Missing memory image output")?,
                        3840,
                        2160,
                        &[0x33, 0x66, 0x99],
                    )?;
                    source = source.replace(
                        "import Quickshell\n",
                        "import Quickshell\nimport Quickshell.Io\n",
                    );
                    "memory.inc"
                }
                _ => "polish.inc",
            };
            source.push_str(&fs::read_to_string(root.join("tests").join(fragment))?);
            fs::write(destination, source)?;
            Ok(())
        }
    }
}

fn launcher(path: &Path) -> Result<()> {
    let mut source = fs::read_to_string(path)?.replace(
        "PanelWindow {",
        "FloatingWindow {\n    implicitWidth: 1280\n    implicitHeight: 720",
    );
    if std::env::var_os("VELA_SETTINGS_ROUTES").is_none_or(|value| value.is_empty()) {
        source = source.replace(
            "function settingsRoute(page) {",
            "function settingsRoute(page) { return \"\";",
        );
    }
    for line in [
        "    focusable: appState.launcherOpen\n",
        "    aboveWindows: true\n",
        "    exclusionMode: ExclusionMode.Ignore\n",
        "    anchors { top: true; bottom: true; left: true; right: true }\n",
    ] {
        source = source.replace(line, "");
    }
    fs::write(path, source)?;
    Ok(())
}

fn check_ui(preferences: &Path, apps: &Path) -> Result<()> {
    let data: serde_json::Value = serde_json::from_slice(&fs::read(preferences)?)?;
    assert!(fs::read_to_string(apps.join("c.desktop"))?.contains("Name=Some audio\n"));
    for app in fs::read_dir(apps)? {
        let name = app?.file_name().to_string_lossy().into_owned();
        assert!(!(name.starts_with("vela-custom-") && name.ends_with(".desktop")));
    }
    assert!(data.get("streamRoutes").is_none() && data.get("interfaceStyle").is_none());
    assert_eq!(data["lightTheme"], true);
    assert_eq!(data["favorites"], json!(["c", "b"]));
    println!(
        "PASS: staged pages in normal/scaled sizes, action search, pin reorder and persistence"
    );
    Ok(())
}

fn write_chunk(out: &mut fs::File, kind: &[u8; 4], data: &[u8]) -> Result<()> {
    out.write_all(&u32::try_from(data.len())?.to_be_bytes())?;
    out.write_all(kind)?;
    out.write_all(data)?;
    let mut crc = crc32fast::Hasher::new();
    crc.update(kind);
    crc.update(data);
    out.write_all(&crc.finalize().to_be_bytes())?;
    Ok(())
}

pub(crate) fn image(path: &Path, width: u32, height: u32, color: &[u8]) -> Result<()> {
    let mut out = fs::File::create(path)?;
    out.write_all(b"\x89PNG\r\n\x1a\n")?;
    let mut header = Vec::new();
    header.extend(width.to_be_bytes());
    header.extend(height.to_be_bytes());
    header.extend([8, if color.len() == 4 { 6 } else { 2 }, 0, 0, 0]);
    write_chunk(&mut out, b"IHDR", &header)?;
    let mut pixels = vec![0];
    for _ in 0..width {
        pixels.extend(color);
    }
    let mut data = ZlibEncoder::new(Vec::new(), Compression::default());
    for _ in 0..height {
        data.write_all(&pixels)?;
    }
    write_chunk(&mut out, b"IDAT", &data.finish()?)?;
    write_chunk(&mut out, b"IEND", &[])?;
    Ok(())
}

fn shell_smoke(root: &Path, destination: &Path) -> Result<()> {
    let patterns = [
        r"(?m)^\s*WlrLayershell\.(?:layer|keyboardFocus|namespace|exclusiveZone|anchors|margins):[^\n]*\n",
        r"(?m)^\s*(?:focusable|aboveWindows|exclusionMode):[^\n]*\n",
        r"(?m)^\s*anchors\s*\{\s*(?:(?:top|bottom|left|right):\s*(?:true|false)\s*;?\s*)+\}\s*\n",
        r"(?m)^\s*margins\s*\{[^\n]*\}\s*\n",
        r"(?m)^\s*margins\.(?:top|bottom|left|right):[^\n]*\n",
    ].iter().map(|pattern| regex::Regex::new(pattern)).collect::<std::result::Result<Vec<_>,_>>()?;
    fn convert(folder: &Path, patterns: &[regex::Regex]) -> Result<()> {
        for entry in fs::read_dir(folder)? {
            let entry = entry?;
            let path = entry.path();
            if entry.file_type()?.is_dir() {
                convert(&path, patterns)?;
            } else if path.extension().is_some_and(|ext| ext == "qml") {
                let source = fs::read_to_string(&path)?;
                if !source.contains("PanelWindow {") {
                    continue;
                }
                let mut source = source.replace("PanelWindow {", "FloatingWindow {");
                for pattern in patterns {
                    source = pattern.replace_all(&source, "\n").into_owned();
                }
                fs::write(path, source.replace("            anchors.top: true", ""))?;
            }
        }
        Ok(())
    }
    convert(destination, &patterns)?;
    let mode = std::env::var("VELA_SMOKE_WALLPAPER").unwrap_or_else(|_| "default".into());
    match mode.as_str() {
        "default" => {}
        "image" | "particles" => {
            let path = destination.join("wallpaper.png");
            image(&path, 1, 1, &[0x33, 0x66, 0x99])?;
            let config = destination.join("config/vela");
            fs::create_dir_all(&config)?;
            fs::write(
                config.join("wallpaper.json"),
                json!({"version":1,"enabled":true,
                "displays":{"*":{"type": mode,"path":path,"color":"#000000","mode":"fill"}}})
                .to_string(),
            )?;
        }
        _ => return Err(format!("Unknown wallpaper smoke mode: {mode}").into()),
    }
    let watching = std::env::var("VELA_SMOKE_WATCH_FILES").unwrap_or_else(|_| "true".into());
    if !matches!(watching.as_str(), "true" | "false") {
        return Err("Invalid source-watching expectation".into());
    }
    let checks = fs::read_to_string(root.join("tests/shell-smoke.inc"))?
        .replace("EXPECTED_WATCHING", &watching);
    let shell = destination.join("shell.qml");
    let source = fs::read_to_string(&shell)?
        .replacen("    id: root", &format!("    id: root\n{checks}"), 1)
        .replacen(
            "    LauncherWindow {",
            "    LauncherWindow {\n        id: smokeLauncher",
            1,
        );
    fs::write(shell, source)?;
    Ok(())
}
