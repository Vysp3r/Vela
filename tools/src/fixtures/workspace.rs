use super::{Result, Value, backend, json, private, stage_backend};
use std::collections::{HashMap, HashSet};
use std::fs;
use std::os::fd::AsFd;
use std::path::Path;
use std::process::Stdio;
use std::time::Duration;
use tokio::io::{AsyncBufReadExt, AsyncReadExt, AsyncWriteExt, BufReader};
use tokio::net::{UnixListener, UnixStream};
use tokio::process::Command;
use tokio::time::{sleep, timeout};

fn monitor(active: u32) -> Value {
    json!([{"name":"DP-1","id":0,"x":0,"y":0,"focused":true,
        "activeWorkspace":{"id":active,"name":active.to_string()}}])
}

fn workspaces(ids: &[u32]) -> Value {
    json!(
        ids.iter()
            .map(|id| json!({"id":id,"name":id.to_string(),"monitor":"DP-1","monitorID":0}))
            .collect::<Vec<_>>()
    )
}

#[tokio::main(flavor = "current_thread")]
pub async fn run(root: &Path) -> Result<()> {
    let temporary = tempfile::Builder::new()
        .prefix("vela-workspace-recovery-")
        .tempdir()?;
    let base = temporary.path();
    stage_backend(&backend(root)?, base)?;
    super::lifecycle::copy_tree(&root.join("services"), &base.join("services"))?;
    fs::copy(
        root.join("tests/workspace-recovery.qml"),
        base.join("shell.qml"),
    )?;
    let sockets = base.join("hypr/fixture");
    fs::create_dir_all(&sockets)?;
    let events = UnixListener::bind(sockets.join(".socket2.sock"))?;
    let requests = UnixListener::bind(sockets.join(".socket.sock"))?;
    let state = std::rc::Rc::new(std::cell::RefCell::new((
        HashMap::from([
            ("j/status", json!({"configProvider":"hyprlang"})),
            ("j/monitors", monitor(1)),
            ("j/workspaces", workspaces(&[1, 3])),
            ("j/clients", json!([])),
        ]),
        HashMap::<String, usize>::new(),
    )));
    let streams = std::rc::Rc::new(std::cell::RefCell::new(HashMap::<i32, UnixStream>::new()));
    let peers = streams.clone();
    let state_for_server = state.clone();
    tokio::task::LocalSet::new().run_until(async move {
        tokio::task::spawn_local(async move {
            while let Ok((socket, _)) = events.accept().await {
                let credentials = rustix::net::sockopt::socket_peercred(socket.as_fd()).expect("private Unix socket credentials");
                peers.borrow_mut().insert(credentials.pid.as_raw_nonzero().get(), socket);
            }
        });
        tokio::task::spawn_local(async move {
            while let Ok((mut socket, _)) = requests.accept().await {
                let state = state_for_server.clone();
                tokio::task::spawn_local(async move {
                    let mut buffer = [0; 256];
                    let Ok(count) = socket.read(&mut buffer).await else { return };
                    let request = String::from_utf8_lossy(&buffer[..count]).into_owned();
                    let reply = {
                        let (replies, counts) = &mut *state.borrow_mut();
                        *counts.entry(request.clone()).or_default() += 1;
                        if request == "dispatch workspace 3" { "ok".into() }
                        else { replies.get(request.as_str()).cloned().unwrap_or(Value::Null).to_string() }
                    };
                    let _ = socket.write_all(reply.as_bytes()).await;
                });
            }
        });
        let mut child = {
            let mut std = std::process::Command::new("sh");
            private(&mut std, base).env("HYPRLAND_INSTANCE_SIGNATURE", "fixture")
                .env_remove("QT_QPA_PLATFORMTHEME").args(["-c", "exec qs \"$@\" 2>&1", "vela-fixture", "-p"]).arg(base.join("shell.qml"))
                .stdout(Stdio::piped()).stderr(Stdio::inherit());
            Command::from(std).kill_on_drop(true).spawn()?
        };
        let pid = i32::try_from(child.id().ok_or("Missing Quickshell process")?)?;
        let mut lines = BufReader::new(child.stdout.take().unwrap()).lines();
        let mut seen = HashSet::new();
        let mut expect = async |marker: &str| -> Result<()> {
            timeout(Duration::from_secs(6), async {
                while let Some(line) = lines.next_line().await? {
                    eprintln!("{line}");
                    if ["TypeError","ReferenceError","Binding loop","Unable to assign"].iter().any(|problem| line.contains(problem)) {
                        return Err(format!("QML warning: {line}").into());
                    }
                    if line.contains(marker) { seen.insert(marker.to_owned()); return Ok(()) }
                }
                Err(format!("Quickshell exited before {marker}").into())
            }).await?
        };
        expect("WORKSPACE_FIXTURE_READY").await?;
        assert_eq!(streams.borrow().len(),2);
        drop(streams.borrow_mut().remove(&pid).ok_or("Missing Quickshell event socket")?);
        let backend_pid = *streams.borrow().keys().next().ok_or("Missing backend event socket")?;
        let mut backend = streams.borrow_mut().remove(&backend_pid).unwrap();
        let window = json!({"address":"0xabc","workspace":{"name":"2"},"class":"fixture",
            "at":[0,0],"size":[1280,720],"floating":false,"focusHistoryID":0,"title":"Private fixture title"});
        {
            let replies = &mut state.borrow_mut().0;
            replies.insert("j/monitors",monitor(2));
            replies.insert("j/workspaces",workspaces(&[2,3]));
            replies.insert("j/clients",json!([window]));
        }
        backend.write_all(b"createworkspacev2>>2,2\nworkspacev2>>2,2\ndestroyworkspacev2>>1,1\n").await?;
        expect("WORKSPACE_FIXTURE_PREVIEW").await?;
        assert_eq!(state.borrow().1.get("dispatch workspace 3"),Some(&1));
        state.borrow_mut().0.get_mut("j/clients").unwrap()[0]["title"] = json!("Changed private fixture title");
        expect("WORKSPACE_FIXTURE_UNCHANGED").await?;
        state.borrow_mut().0.get_mut("j/clients").unwrap()[0]["size"] = json!([640,720]);
        expect("WORKSPACE_FIXTURE_RESIZED").await?;
        state.borrow_mut().0.insert("j/clients",json!([]));
        expect("WORKSPACE_FIXTURE_CLOSED").await?;
        let count = state.borrow().1["j/clients"];
        sleep(Duration::from_millis(450)).await;
        assert_eq!(state.borrow().1["j/clients"],count);
        state.borrow_mut().0.insert("j/monitors",monitor(3));
        drop(backend);
        expect("WORKSPACE_FIXTURE_RECONNECTED").await?;
        assert!(streams.borrow().contains_key(&backend_pid));
        assert!(timeout(Duration::from_secs(3), child.wait()).await??.success());
        println!("PASS: workspace navigation and previews survive loss of Quickshell’s native event stream");
        Ok(())
    }).await
}
