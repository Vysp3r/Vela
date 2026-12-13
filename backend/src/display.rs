use crate::{
    protocol::{LIMIT, Output, emit, frame, state, status},
    runtime::{Error, sha256},
};
use serde::{Deserialize, Serialize, de::DeserializeOwned};
use serde_json::{Value, json};
use std::{path::Path, time::Duration};
use tokio::{
    io::{AsyncReadExt, AsyncWriteExt, BufReader},
    net::UnixStream,
    sync::watch,
    time::{sleep, timeout},
};

fn event_name(line: &[u8]) -> &str {
    std::str::from_utf8(line)
        .ok()
        .and_then(|line| line.split_once(">>"))
        .map_or("", |(name, _)| name)
}

fn display_changed(name: &str) -> bool {
    matches!(
        name,
        "monitoradded"
            | "monitoraddedv2"
            | "monitorremoved"
            | "monitorremovedv2"
            | "configreloaded"
    )
}

fn workspace_changed(name: &str) -> bool {
    matches!(
        name,
        "workspacev2"
            | "focusedmon"
            | "focusedmonv2"
            | "createworkspacev2"
            | "destroyworkspacev2"
            | "moveworkspacev2"
            | "renameworkspace"
    )
}

#[derive(Deserialize, Serialize)]
struct WorkspaceName {
    name: String,
}

#[derive(Deserialize, Serialize)]
#[serde(rename_all = "camelCase")]
struct Monitor {
    name: String,
    x: i32,
    y: i32,
    focused: bool,
    active_workspace: WorkspaceName,
}

#[derive(Deserialize)]
struct Workspace {
    id: i32,
    name: String,
    monitor: String,
}

#[derive(Deserialize, Serialize)]
struct PreviewWindow {
    address: String,
    workspace: WorkspaceName,
    class: String,
    at: [i32; 2],
    size: [i32; 2],
    floating: bool,
    #[serde(rename(deserialize = "focusHistoryID", serialize = "focusIndex"))]
    focus_index: i32,
}

fn socket_directory() -> Option<std::path::PathBuf> {
    let runtime = std::env::var_os("XDG_RUNTIME_DIR")?;
    let instance = std::env::var_os("HYPRLAND_INSTANCE_SIGNATURE")?;
    Some(Path::new(&runtime).join("hypr").join(instance))
}

async fn request<T: DeserializeOwned>(path: &Path, command: &[u8]) -> Option<T> {
    timeout(Duration::from_millis(500), async {
        let mut socket = UnixStream::connect(path).await.ok()?;
        socket.write_all(command).await.ok()?;
        let mut reply = Vec::new();
        socket
            .take((LIMIT + 1) as u64)
            .read_to_end(&mut reply)
            .await
            .ok()?;
        if reply.len() > LIMIT {
            return None;
        }
        serde_json::from_slice(&reply).ok()
    })
    .await
    .ok()?
}

async fn workspace_snapshot(path: &Path) -> Option<Value> {
    let (monitors, workspaces) = tokio::join!(
        request::<Vec<Monitor>>(path, b"j/monitors"),
        request::<Vec<Workspace>>(path, b"j/workspaces"),
    );
    let workspaces: Vec<_> = workspaces?
        .into_iter()
        .map(|w| json!({"id": w.id, "name": w.name, "monitor": {"name": w.monitor}}))
        .collect();
    let snapshot = json!({"monitors": monitors?, "workspaces": workspaces});
    // Leave room for the protocol envelope even with unusually large names.
    (serde_json::to_vec(&snapshot).ok()?.len() < LIMIT / 2).then_some(snapshot)
}

pub async fn workspace_previews(revision: Option<&str>) -> Result<Value, Error> {
    let directory = socket_directory().ok_or("Hyprland is unavailable.")?;
    let windows: Vec<PreviewWindow> = request(&directory.join(".socket.sock"), b"j/clients")
        .await
        .ok_or("Workspace previews are unavailable.")?;
    preview_response(windows, revision)
}

fn preview_response(windows: Vec<PreviewWindow>, revision: Option<&str>) -> Result<Value, Error> {
    let encoded =
        serde_json::to_vec(&windows).map_err(|_| "Invalid workspace preview response.")?;
    if encoded.len() >= LIMIT / 2 {
        return Err("Workspace preview response is too large.");
    }
    let current = sha256(&encoded);
    if revision == Some(current.as_str()) {
        return Ok(json!({"revision": current, "unchanged": true}));
    }
    Ok(json!({"revision": current, "windows": windows}))
}

async fn publish_workspaces(
    path: &Path,
    mut changes: watch::Receiver<()>,
    out: &Output,
) -> Result<(), ()> {
    let mut previous = None;
    changes.mark_changed();
    while changes.changed().await.is_ok() {
        // Read once per burst, while the event reader keeps draining socket2.
        sleep(Duration::from_millis(35)).await;
        changes.borrow_and_update();
        let Some(snapshot) = workspace_snapshot(path).await else {
            continue;
        };
        // Another event during the two reads may have changed one of the replies.
        if !changes.has_changed().unwrap_or(false) && previous.as_ref() != Some(&snapshot) {
            emit(
                out,
                json!({"v":1,"type":"event","subsystem":"display","data":{"workspaceSnapshot":snapshot}}),
            )
            .await?;
            previous = Some(snapshot);
        }
    }
    Err(())
}

pub async fn run(out: &Output) -> Result<(), ()> {
    let directory = socket_directory().ok_or(())?;
    let stream = UnixStream::connect(directory.join(".socket2.sock"))
        .await
        .map_err(|_| ())?;
    status(out, "display", true).await?;
    state(out, "display", json!({"refresh":true})).await?;

    let (changed, changes) = watch::channel(());
    let read_events = async {
        let mut reader = BufReader::new(stream);
        while let Some(line) = frame(&mut reader).await.map_err(|_| ())? {
            let name = event_name(&line);
            let display = display_changed(name);
            if display {
                state(out, "display", json!({"refresh":true})).await?;
            }
            if display || workspace_changed(name) {
                changed.send_replace(());
            }
        }
        Err(())
    };
    let request_socket = directory.join(".socket.sock");
    tokio::select! {
        result = read_events => result,
        result = publish_workspaces(&request_socket, changes, out) => result,
    }
}
#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn filtering() {
        for s in ["monitoradded>>x", "monitorremovedv2>>1", "configreloaded>>"] {
            assert!(display_changed(event_name(s.as_bytes())));
        }
        for s in [
            "activewindow>>x",
            "monitoraddedExtra>>x",
            "monitoradded",
            "monitoradded>x>>",
        ] {
            assert!(!display_changed(event_name(s.as_bytes())));
        }
        for s in [
            "workspacev2>>1,1",
            "focusedmon>>DP-1,1",
            "destroyworkspacev2>>1,1",
        ] {
            let name = event_name(s.as_bytes());
            assert!(workspace_changed(name));
            assert!(!display_changed(name));
        }
        assert!(!workspace_changed(event_name(
            b"activewindow>>sensitive,title"
        )));
    }
}
