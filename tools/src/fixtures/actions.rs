use super::{Result, Value, capture, input, json, private, timeout};
use std::fs;
use std::os::unix::fs::PermissionsExt;
use std::path::Path;
use std::process::{Command, Stdio};

fn tool(bin: &Path, name: &str, script: &str) -> Result<()> {
    let path = bin.join(name);
    fs::write(&path, format!("#!/bin/sh\n{script}\n"))?;
    fs::set_permissions(path, fs::Permissions::from_mode(0o700))?;
    Ok(())
}

fn request(command: &mut Command, value: Value) -> Result<Value> {
    use std::io::Write;
    let mut child = command
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()?;
    writeln!(child.stdin.take().expect("backend request pipe"), "{value}")?;
    let result = child.wait_with_output()?;
    if result.stdout.is_empty() {
        return Err(String::from_utf8_lossy(&result.stderr).into_owned().into());
    }
    Ok(serde_json::from_slice(&result.stdout)?)
}

pub fn run(backend: &Path) -> Result<()> {
    let temporary = tempfile::Builder::new().prefix("vela-actions-").tempdir()?;
    let base = temporary.path();
    let home = base.join("home");
    let bin = base.join("bin");
    fs::create_dir(&home)?;
    fs::create_dir(&bin)?;
    let path = super::lifecycle::tool_path(&bin)?;
    let command = || {
        let mut command = timeout("8s", backend);
        private(&mut command, base)
            .env("PATH", &path)
            .current_dir(base);
        command
    };

    let frames = input(&mut command(), b"not json SECRET\n{\"v\":2,\"id\":1,\"method\":\"ping\"}\n{\"v\":1,\"id\":2,\"method\":\"ping\"}\n")?;
    assert!(
        ![frames.stdout.as_slice(), frames.stderr.as_slice()]
            .concat()
            .windows(6)
            .any(|bytes| bytes == b"SECRET")
    );
    let frames: Vec<Value> = String::from_utf8(frames.stdout)?
        .lines()
        .map(serde_json::from_str)
        .collect::<std::result::Result<_, _>>()?;
    assert_eq!(frames[0]["type"], "ready");
    assert_eq!(frames[1]["code"], "invalid_request");
    assert_eq!(frames[2]["code"], "unsupported_version");
    assert_eq!(frames[3]["ok"], true);
    for (payload, code) in [
        (vec![b'a'; 1024 * 1024 + 1], "frame_too_large"),
        (vec![b'{'], "truncated_frame"),
    ] {
        let result = input(&mut command(), &payload)?;
        let line = String::from_utf8(result.stdout)?;
        let frame: Value =
            serde_json::from_str(line.lines().last().ok_or("Missing protocol error")?)?;
        assert_eq!(frame["code"], code);
    }
    for name in ["autostart", "default-apps", "system-info", "input-watchdog"] {
        let result = command().arg(name).output()?;
        assert!(!result.status.success() && result.stdout.is_empty());
        assert!(String::from_utf8_lossy(&result.stderr).contains("command unavailable"));
    }

    tool(
        &bin,
        "xdg-terminal-exec",
        r#"
if [ "${1:-}" = --print-id ]; then echo fixture.desktop; exit; fi
printf '%s\n' "$PWD" "${VELA_LAUNCH_WORKSPACE:-}" "$@"
"#,
    )?;
    let args = ["printf", "two words", "$(touch unwanted)", "--flag"];
    let launched = capture(
        command()
            .env("VELA_LAUNCH_WORKSPACE", "4")
            .arg("terminal")
            .args(args),
    )?;
    let mut expected = vec![base.to_str().unwrap(), "4", "--"];
    expected.extend(args);
    assert_eq!(launched.lines().collect::<Vec<_>>(), expected);
    assert!(!base.join("unwanted").exists());
    assert_eq!(
        capture(command().arg("terminal"))?.lines().last(),
        Some("--")
    );
    tool(&bin, "xdg-terminal-exec", "exit 1")?;
    let missing = command().arg("terminal").output()?;
    assert!(!missing.status.success());
    assert!(String::from_utf8_lossy(&missing.stderr).contains("xdg-terminals.list"));

    let config = base.join("config/vela");
    fs::create_dir_all(&config)?;
    let screenshot = |mode, copy| {
        request(
            command().arg("capture"),
            json!({"action":"capture","mode":mode,"copy":copy}),
        )
    };
    tool(&bin, "grim", r#"printf '\211PNG\r\n\032\nfixture'"#)?;
    tool(&bin, "wl-copy", "exit 1")?;
    let screenshot_dir = base.join("Mounted share with spaces");
    fs::create_dir(&screenshot_dir)?;
    fs::write(
        config.join("preferences.json"),
        json!({"screenshotDirectory":screenshot_dir}).to_string(),
    )?;
    let reply = screenshot("desktop", true)?;
    let saved = Path::new(reply["path"].as_str().ok_or_else(|| reply.to_string())?);
    assert_eq!(saved.parent(), Some(screenshot_dir.as_path()));
    assert_eq!(saved.metadata()?.permissions().mode() & 0o777, 0o600);
    assert_eq!(fs::read(saved)?, b"\x89PNG\r\n\x1a\nfixture");
    assert_eq!(reply["copied"], false);
    tool(&bin, "grim", "echo invalid-image")?;
    assert!(screenshot("desktop", false)?["error"].is_string());
    assert_eq!(fs::read_dir(&screenshot_dir)?.count(), 1);
    fs::write(
        config.join("preferences.json"),
        json!({"screenshotDirectory":screenshot_dir.join("missing")}).to_string(),
    )?;
    assert!(screenshot("desktop", false)?["error"].is_string());
    assert!(!screenshot_dir.join("missing").exists());

    fs::write(config.join("preferences.json"), "{}")?;
    tool(
        &bin,
        "hyprpicker",
        r#"
trap 'rm -f "$HOME/overlay.buffer"; exit 0' TERM
touch "$HOME/overlay.buffer"
echo "$$" > "$HOME/overlay.pid"
while :; do sleep .05; done
"#,
    )?;
    tool(
        &bin,
        "hyprctl",
        r#"
case "$*" in
    *monitors) echo '[{"id":0,"activeWorkspace":{"id":1}}]' ;;
    *) echo '[{"address":"visible","mapped":true,"workspace":{"id":1},"at":[-10,0],"size":[20,30]},{"address":"hidden","mapped":true,"hidden":true,"workspace":{"id":1},"at":[0,0],"size":[99,99]}]' ;;
esac
"#,
    )?;
    tool(
        &bin,
        "slurp",
        r#"[ "$(cat)" = '-10,0 20x30' ] || exit 3; echo '-10,0 20x30'"#,
    )?;
    tool(
        &bin,
        "grim",
        r#"[ "$*" = '-t png -g -10,0 20x30 -' ] || exit 3; printf '\211PNG\r\n\032\nfixture'"#,
    )?;
    let reply = screenshot("window", false)?;
    assert!(reply["path"].is_string(), "{reply}");
    let pid = fs::read_to_string(home.join("overlay.pid"))?;
    assert!(!Path::new("/proc").join(pid.trim()).exists());
    assert!(!home.join("overlay.buffer").exists());
    tool(&bin, "slurp", "exit 1")?;
    assert_eq!(screenshot("region", false)?["cancelled"], true);
    assert!(!home.join("overlay.buffer").exists());

    let wallpaper = |value| request(command().arg("wallpaper"), value);
    let mut settings = wallpaper(json!({"action":"load"}))?["settings"].clone();
    settings["displays"]["*"]["type"] = json!("particles");
    settings["displays"]["*"]["particles"] =
        json!({"density":"dense","speed":"slow","color":"#AABBCC"});
    let save = json!({"action":"save","settings":settings});
    let saved = wallpaper(save.clone())?;
    assert_eq!(
        saved["settings"]["displays"]["*"]["particles"]["color"],
        "#aabbcc"
    );
    let store = config.join("wallpaper.json");
    assert_eq!(store.metadata()?.permissions().mode() & 0o777, 0o600);
    fs::write(&store, "corrupt")?;
    assert!(wallpaper(save)?["error"].is_string());
    assert_eq!(fs::read_to_string(&store)?, "corrupt");
    fs::remove_file(&store)?;
    crate::status(Command::new("mkfifo").arg(&store))?;
    assert!(wallpaper(json!({"action":"load"}))?["error"].is_string());
    use std::os::unix::fs::FileTypeExt;
    assert!(store.metadata()?.file_type().is_fifo());
    println!(
        "PASS: bounded protocol, terminal arguments, capture ownership, and wallpaper recovery"
    );
    Ok(())
}
