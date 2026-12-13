//! Screenshot requests with owned selection overlays and exclusive output files.
use crate::runtime::{self, Error};
use gio::prelude::*;
use serde_json::{Value, json};
use std::{
    collections::{BTreeMap, BTreeSet},
    io::{Read, Seek, SeekFrom},
    path::PathBuf,
    process::Stdio,
    time::Duration,
};
use tokio::{
    io::{AsyncReadExt, AsyncWriteExt},
    process::{Child, Command},
};
pub fn geometry(text: &str) -> Option<(i64, i64, u64, u64)> {
    let (at, size) = text.split_once(' ')?;
    let (x, y) = at.split_once(',')?;
    let (w, h) = size.split_once('x')?;
    if ![x, y].iter().all(|v| {
        v.strip_prefix('-')
            .unwrap_or(v)
            .bytes()
            .all(|b| b.is_ascii_digit())
    }) || ![w, h]
        .iter()
        .all(|v| !v.starts_with('0') && v.bytes().all(|b| b.is_ascii_digit()))
    {
        return None;
    }
    let (x, y, w, h) = (
        x.parse().ok()?,
        y.parse().ok()?,
        w.parse().ok()?,
        h.parse().ok()?,
    );
    if w == 0 || h == 0 {
        None
    } else {
        Some((x, y, w, h))
    }
}
pub async fn query(kind: &str) -> Result<Value, Error> {
    serde_json::from_str(&runtime::command("hyprctl", &["-j", kind], 5).await?)
        .map_err(|_| "Invalid Hyprland response.")
}
fn boxes(monitors: &Value, clients: &Value) -> Result<BTreeMap<String, String>, Error> {
    let monitors = monitors
        .as_array()
        .ok_or("Invalid Hyprland window information.")?;
    let clients = clients
        .as_array()
        .ok_or("Invalid Hyprland window information.")?;
    if monitors.iter().chain(clients).any(|r| !r.is_object()) {
        return Err("Invalid Hyprland window information.");
    }
    let connected: BTreeSet<_> = monitors.iter().filter_map(|m| m["id"].as_i64()).collect();
    let visible: BTreeSet<_> = monitors
        .iter()
        .flat_map(|m| {
            [
                m["activeWorkspace"]["id"].as_i64(),
                m["specialWorkspace"]["id"].as_i64(),
            ]
        })
        .flatten()
        .filter(|id| *id != 0)
        .collect();
    let mut result = BTreeMap::new();
    for c in clients {
        let Some(workspace) = c["workspace"]["id"].as_i64() else {
            continue;
        };
        let pinned = c["pinned"] == true;
        if c["mapped"] != true
            || c["hidden"] == true
            || (pinned
                && !c["monitor"]
                    .as_i64()
                    .is_some_and(|v| connected.contains(&v)))
            || (!pinned && !visible.contains(&workspace))
        {
            continue;
        }
        let (Some(at), Some(size), Some(address)) = (
            c["at"].as_array(),
            c["size"].as_array(),
            c["address"].as_str(),
        ) else {
            continue;
        };
        if at.len() != 2 || size.len() != 2 || address.is_empty() {
            continue;
        }
        let (Some(x), Some(y), Some(w), Some(h)) = (
            at[0].as_i64(),
            at[1].as_i64(),
            size[0].as_i64(),
            size[1].as_i64(),
        ) else {
            continue;
        };
        if w > 0 && h > 0 {
            result.insert(address.to_owned(), format!("{x},{y} {w}x{h}"));
        }
    }
    Ok(result)
}
async fn window_boxes() -> Result<BTreeMap<String, String>, Error> {
    boxes(&query("monitors").await?, &query("clients").await?)
}
fn capture_path(value: &str) -> Result<PathBuf, Error> {
    if value.contains('\0') {
        return Err("Invalid capture folder.");
    }
    if value.starts_with("davs://") || value.starts_with("dav://") {
        return gio::File::for_uri(value).path()
            .ok_or("WebDAV folder unavailable. Mount the share in Files first, or use its local mount path.");
    }
    Ok(PathBuf::from(value))
}

pub async fn directory(kind: &str, fallback: &str, folder: &str) -> Result<PathBuf, Error> {
    let key = "screenshotDirectory";
    let preferences = runtime::read(&runtime::config_home().join("vela/preferences.json"))
        .ok()
        .and_then(|bytes| serde_json::from_slice::<Value>(&bytes).ok());
    if let Some(value) = preferences.as_ref().and_then(|v| v.get(key)) {
        let value = value.as_str().ok_or("Invalid capture folder preference.")?;
        if !value.is_empty() {
            let path = capture_path(value)?;
            if !path.is_absolute() || value.contains('\0') {
                return Err("Capture folder must be an absolute local or mounted path.");
            }
            if !path.is_dir() {
                return Err("Capture folder unavailable. Create it or mount the share first.");
            }
            return Ok(path);
        }
    }
    let mut base = PathBuf::from(std::env::var_os("HOME").ok_or("Home directory unavailable.")?)
        .join(fallback);
    if runtime::installed("xdg-user-dir") {
        let value = runtime::command("xdg-user-dir", &[kind], 5).await?;
        if std::path::Path::new(value.trim()).is_absolute() {
            base = PathBuf::from(value.trim());
        }
    }
    let path = base.join(folder);
    use std::os::unix::fs::DirBuilderExt;
    std::fs::DirBuilder::new()
        .recursive(true)
        .mode(0o700)
        .create(&path)
        .map_err(|_| "Could not create capture directory.")?;
    Ok(path)
}
pub fn child(program: &str, args: &[&str]) -> Command {
    let mut c = Command::new("setpriv");
    c.args(["--pdeathsig", "TERM", "--", program])
        .args(args)
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .kill_on_drop(true);
    c
}
pub async fn selection(mode: &str, input: Option<String>) -> Result<Option<String>, Error> {
    let args = match mode {
        "output" => vec!["-o", "-r"],
        "window" => vec!["-r"],
        _ => vec![],
    };
    let mut cmd = child("slurp", &args);
    cmd.stderr(Stdio::piped());
    if input.is_some() {
        cmd.stdin(Stdio::piped());
    }
    let mut c = cmd.spawn().map_err(|_| "Selection tool unavailable.")?;
    let work = async {
        if let Some(input) = input {
            c.stdin
                .take()
                .ok_or("Selection unavailable.")?
                .write_all(input.as_bytes())
                .await
                .map_err(|_| "Selection failed.")?;
        }
        let mut out = Vec::new();
        let mut errors = Vec::new();
        let mut stdout = c.stdout.take().ok_or("Selection unavailable.")?.take(4097);
        let mut stderr = c.stderr.take().ok_or("Selection unavailable.")?.take(4097);
        tokio::try_join!(
            stdout.read_to_end(&mut out),
            stderr.read_to_end(&mut errors)
        )
        .map_err(|_| "Selection failed.")?;
        if out.len() > 4096 || errors.len() > 4096 {
            return Err("Invalid selection response.");
        }
        let status = c.wait().await.map_err(|_| "Selection failed.")?;
        let error = String::from_utf8_lossy(&errors).trim().to_ascii_lowercase();
        if status.code() == Some(1) && (error.is_empty() || error == "selection cancelled") {
            return Ok(None);
        }
        if !status.success() {
            return Err("Region selection failed. Check that the compositor supports slurp.");
        }
        let text = String::from_utf8(out)
            .map_err(|_| "Invalid selection response.")?
            .trim()
            .to_owned();
        geometry(&text).ok_or("The selected region is invalid.")?;
        Ok(Some(text))
    };
    tokio::time::timeout(Duration::from_secs(120), work)
        .await
        .map_err(|_| "Selection timed out.")?
}
fn check_freeze(freeze: &mut Option<Child>) -> Result<(), Error> {
    if let Some(child) = freeze
        && child
            .try_wait()
            .map_err(|_| "Screen freeze unavailable.")?
            .is_some()
    {
        return Err("Screen freeze ended before capture. Try again.");
    }
    Ok(())
}
async fn capture(request: &Value) -> Result<Value, Error> {
    let mut freeze = None;
    let result = capture_with_freeze(request, &mut freeze).await;
    release_freeze(&mut freeze).await;
    result
}

async fn release_freeze(freeze: &mut Option<Child>) {
    let Some(mut child) = freeze.take() else {
        return;
    };
    // hyprpicker unlinks its shared-memory files on SIGTERM. SIGKILL (including
    // Tokio's kill_on_drop) leaks them and can fill XDG_RUNTIME_DIR, crashing
    // both the picker and compositor on their next shared-memory access.
    if matches!(child.try_wait(), Ok(None))
        && let Some(pid) = child
            .id()
            .and_then(|id| rustix::process::Pid::from_raw(id as i32))
    {
        let _ = rustix::process::kill_process(pid, rustix::process::Signal::TERM);
    }
    if tokio::time::timeout(Duration::from_secs(2), child.wait())
        .await
        .is_err()
    {
        let _ = child.kill().await;
    }
}

async fn capture_with_freeze(request: &Value, freeze: &mut Option<Child>) -> Result<Value, Error> {
    let mode = request
        .get("mode")
        .and_then(Value::as_str)
        .unwrap_or("region");
    let copy = match request.get("copy") {
        Some(v) => v.as_bool().ok_or("Invalid screenshot request.")?,
        None => runtime::read(&runtime::config_home().join("vela/preferences.json"))
            .ok()
            .and_then(|v| serde_json::from_slice::<Value>(&v).ok())
            .is_some_and(|v| v["screenshotCopyToClipboard"] == true),
    };
    if !["region", "output", "desktop", "window", "active-window"].contains(&mode) {
        return Err("Invalid screenshot request.");
    }
    let selecting = ["region", "output", "window"].contains(&mode);
    if !runtime::installed("grim") {
        return Err("Install grim to take screenshots.");
    }
    if selecting
        && (!runtime::installed("slurp")
            || !runtime::installed("hyprpicker")
            || !runtime::installed("setpriv"))
    {
        return Err("Install slurp, hyprpicker and util-linux to select screenshots.");
    }
    let mut args = vec!["-t".to_owned(), "png".to_owned()];
    if mode == "active-window" {
        let active = query("activewindow").await?;
        let boxes = window_boxes().await?;
        let geom = active["address"]
            .as_str()
            .and_then(|a| boxes.get(a))
            .ok_or("No visible active window to capture.")?;
        args.extend(["-g".to_owned(), geom.clone()]);
    }
    let boxes = if mode == "window" {
        window_boxes().await?
    } else {
        BTreeMap::new()
    };
    if mode == "window" && boxes.is_empty() {
        return Err("No visible windows to capture.");
    }
    *freeze = if selecting {
        Some(
            child("hyprpicker", &["-r", "-z"])
                .stdout(Stdio::null())
                .spawn()
                .map_err(|_| "Screen freeze unavailable.")?,
        )
    } else {
        None
    };
    if selecting {
        tokio::time::sleep(Duration::from_millis(200)).await;
        check_freeze(freeze)?;
        let input = if boxes.is_empty() {
            None
        } else {
            Some(boxes.values().cloned().collect::<Vec<_>>().join("\n") + "\n")
        };
        let Some(geom) = selection(mode, input).await? else {
            return Ok(json!({"cancelled":true}));
        };
        if mode == "window" && !boxes.values().any(|v| v == &geom) {
            return Err("The selected window is invalid.");
        }
        args.extend(["-g".to_owned(), geom]);
    }
    let directory = directory("PICTURES", "Pictures", "Screenshots").await?;
    let mut file = tempfile::Builder::new()
        .prefix(&stamp("Screenshot")?)
        .suffix(".png")
        .tempfile_in(directory)
        .map_err(|_| "Could not create screenshot.")?;
    check_freeze(freeze)?;
    let output = file
        .as_file()
        .try_clone()
        .map_err(|_| "Screenshot file unavailable.")?;
    let mut grim = Command::new("grim")
        .args(&args)
        .arg("-")
        .stdin(Stdio::null())
        .stdout(Stdio::from(output))
        .stderr(Stdio::null())
        .kill_on_drop(true)
        .spawn()
        .map_err(|_| "Screenshot tool unavailable.")?;
    let status = tokio::time::timeout(Duration::from_secs(30), grim.wait())
        .await
        .map_err(|_| "Screenshot operation timed out.")?
        .map_err(|_| "Screenshot failed.")?;
    check_freeze(freeze)?;
    let mut signature = [0; 8];
    file.seek(SeekFrom::Start(0))
        .map_err(|_| "Screenshot failed.")?;
    if !status.success()
        || file.read_exact(&mut signature).is_err()
        || &signature != b"\x89PNG\r\n\x1a\n"
    {
        return Err("Screenshot failed. Check compositor screenshot support.");
    }
    release_freeze(freeze).await;
    let (file, path) = file.keep().map_err(|_| "Could not save screenshot.")?;
    let mut response = json!({"path":path,"copied":false});
    if copy {
        let operation = async {
            let mut file = file;
            file.seek(SeekFrom::Start(0)).map_err(|_| ())?;
            let mut child = Command::new("wl-copy")
                .args(["--type", "image/png"])
                .stdin(Stdio::from(file))
                .stdout(Stdio::null())
                .stderr(Stdio::null())
                .kill_on_drop(true)
                .spawn()
                .map_err(|_| ())?;
            child
                .wait()
                .await
                .map_err(|_| ())
                .and_then(|s| if s.success() { Ok(()) } else { Err(()) })
        };
        if matches!(
            tokio::time::timeout(Duration::from_secs(10), operation).await,
            Ok(Ok(()))
        ) {
            response["copied"] = json!(true);
        } else {
            response["warning"] = json!("Screenshot saved, but clipboard copy failed.");
        }
    }
    Ok(response)
}
pub async fn request(request: Value) -> Result<Value, Error> {
    match request["action"].as_str() {
        Some("capture") => capture(&request).await,
        Some("capabilities") => {
            let mut caps = serde_json::Map::new();
            for name in [
                "grim",
                "slurp",
                "wl-copy",
                "hyprctl",
                "setpriv",
                "hyprpicker",
            ] {
                caps.insert(name.into(), json!(runtime::installed(name)));
            }
            let result = json!({"capabilities":caps});
            Ok(result)
        }
        _ => Err("Unknown capture action."),
    }
}

pub fn stamp(kind: &str) -> Result<String, Error> {
    let now = gio::glib::DateTime::now_local()
        .and_then(|d| d.format("%Y-%m-%d_%H-%M-%S-"))
        .map_err(|_| "System clock unavailable.")?;
    Ok(format!("{kind}-{now}"))
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn reject_hidden_and_disconnected_windows() {
        let monitors = json!([{"id":0,"activeWorkspace":{"id":1}}]);
        let mut c = json!({"address":"a","workspace":{"id":1},"mapped":true,"at":[-100,0],"size":[100,200]});
        assert_eq!(
            boxes(&monitors, &json!([c.clone()])).unwrap()["a"],
            "-100,0 100x200"
        );
        c["hidden"] = json!(true);
        assert!(boxes(&monitors, &json!([c.clone()])).unwrap().is_empty());
        c["hidden"] = json!(false);
        c["pinned"] = json!(true);
        c["monitor"] = json!(2);
        assert!(boxes(&monitors, &json!([c])).unwrap().is_empty());
    }
    #[test]
    fn geometry_validation() {
        assert_eq!(geometry("-10,20 30x40"), Some((-10, 20, 30, 40)));
        for v in ["+1,2 3x4", "1,2 0x4", "1,2 3x4\n", "1,2 03x4"] {
            assert!(geometry(v).is_none());
        }
    }
}
