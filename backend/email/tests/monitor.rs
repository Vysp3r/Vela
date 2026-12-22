//! Run through tests/run-email.sh only, with an isolated keyring and TLS trust root.
use serde_json::{Value, json};
use std::{
    fs,
    process::Stdio,
    sync::{
        Arc,
        atomic::{AtomicUsize, Ordering::SeqCst},
    },
    time::Duration,
};
use tokio::{
    io::{AsyncBufReadExt, AsyncWriteExt, BufReader, Lines},
    net::TcpListener,
    process::{ChildStdin, ChildStdout, Command},
    sync::watch,
    time::{sleep, timeout},
};
use tokio_native_tls::{TlsAcceptor, native_tls};

#[derive(Clone, Default)]
struct Mailbox {
    ids: Vec<u32>,
    epoch: u32,
    restart: usize,
}

async fn server(
    idle: bool,
    start: bool,
    mut state: watch::Receiver<Mailbox>,
    commands: Arc<AtomicUsize>,
) -> u16 {
    let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
    let port = listener.local_addr().unwrap().port();
    let path = std::env::var("TMPDIR").unwrap();
    let cert = native_tls::Identity::from_pkcs8(
        &fs::read(format!("{path}/cert")).unwrap(),
        &fs::read(format!("{path}/key")).unwrap(),
    )
    .unwrap();
    let accept = TlsAcceptor::from(native_tls::TlsAcceptor::new(cert).unwrap());
    tokio::spawn(async move {
        loop {
            let (mut socket, _) = listener.accept().await.unwrap();
            let initial = state.borrow_and_update().restart;
            if start {
                socket.write_all(b"* OK mock\r\n").await.unwrap();
                let mut buf = BufReader::new(socket);
                let mut line = String::new();
                buf.read_line(&mut line).await.unwrap();
                assert!(line.contains(" STARTTLS"));
                socket = buf.into_inner();
                socket
                    .write_all(
                        format!("{} OK start\r\n", line.split_once(' ').unwrap().0).as_bytes(),
                    )
                    .await
                    .unwrap();
            }
            let Ok(mut conn) = accept.accept(socket).await else {
                continue;
            };
            if !start {
                conn.write_all(b"* OK mock\r\n").await.unwrap();
            }
            let mut lines = BufReader::new(conn);
            let mut tag = String::new();
            let mut seen = None;
            loop {
                let mut line = String::new();
                let read = tokio::select! {
                    read=lines.read_line(&mut line)=>read,
                    _=state.changed(), if !tag.is_empty()=>{
                        if idle && state.borrow().restart!=initial{break}
                        if !tag.is_empty(){let _=lines.get_mut().write_all(b"* 1 FETCH (FLAGS ())\r\n").await;}
                        continue
                    }
                };
                if !matches!(read,Ok(n) if n>0) {
                    break;
                }
                commands.fetch_add(1, SeqCst);
                let (id, cmd) = line.trim_end().split_once(' ').unwrap_or(("", "DONE"));
                let current = state.borrow().clone();
                let ids: Vec<_> = current
                    .ids
                    .iter()
                    .copied()
                    .filter(|v| Some(*v) != seen)
                    .collect();
                let mut reply = String::new();
                let mut end = format!("{id} OK done\r\n");
                if cmd.starts_with("LOGIN ") {
                    if !cmd.ends_with("\"fixture-only\"") {
                        end = format!("{id} NO login denied\r\n")
                    }
                } else if cmd == "CAPABILITY" {
                    reply = format!(
                        "* CAPABILITY IMAP4rev1{}\r\n",
                        if idle { " IDLE" } else { "" }
                    );
                } else if cmd.starts_with("SELECT ") || cmd.starts_with("EXAMINE ") {
                    reply = format!(
                        "* {} EXISTS\r\n* OK [UIDVALIDITY {}] valid\r\n* OK [UIDNEXT {}] next\r\n",
                        ids.len(),
                        current.epoch,
                        ids.iter().max().unwrap_or(&0) + 1
                    );
                } else if cmd == "UID SEARCH UNSEEN UNDELETED" {
                    reply = format!(
                        "* SEARCH{}\r\n",
                        ids.iter().map(|v| format!(" {v}")).collect::<String>()
                    );
                } else if cmd.starts_with("UID FETCH ") {
                    assert!(cmd.ends_with(
                        "(UID INTERNALDATE BODY.PEEK[HEADER.FIELDS (FROM SUBJECT)]<0.8192>)"
                    ));
                    for uid in cmd.split_whitespace().nth(2).unwrap().split(',') {
                        let h =
                            format!("From: Ada <a@example.invalid>\r\nSubject: Note {uid}\r\n\r\n");
                        reply += &format!(
                            "* 1 FETCH (UID {uid} INTERNALDATE \"21-Dec-2026 12:00:00 +0000\" BODY[HEADER.FIELDS (FROM SUBJECT)]<0> {{{}}}\r\n{h})\r\n",
                            h.len()
                        );
                    }
                } else if cmd == "IDLE" && idle {
                    tag = id.to_string();
                    end = "+ waiting\r\n".into();
                } else if cmd == "DONE" && !tag.is_empty() {
                    end = format!("{tag} OK idle ended\r\n");
                    tag.clear();
                } else if cmd == "UID STORE 4 +FLAGS.SILENT (\\Seen)" {
                    seen = Some(4);
                } else {
                    panic!("Unexpected IMAP operation")
                }
                if lines
                    .get_mut()
                    .write_all((reply + &end).as_bytes())
                    .await
                    .is_err()
                {
                    break;
                }
            }
        }
    });
    port
}
async fn send(input: &mut ChildStdin, data: Value) {
    input
        .write_all((data.to_string() + "\n").as_bytes())
        .await
        .unwrap();
}
async fn event(lines: &mut Lines<BufReader<ChildStdout>>) -> Value {
    let line = timeout(Duration::from_secs(10), lines.next_line())
        .await
        .unwrap()
        .unwrap()
        .unwrap();
    assert!(!line.contains("fixture-only"));
    let v: Value = serde_json::from_str(&line).unwrap();
    println!(
        "{:?} {:?} {:?} {:?}",
        v["id"], v["count"], v["fresh"], v["error"]
    );
    v
}
fn sample(pid: u32) -> (u64, String) {
    let stat = fs::read_to_string(format!("/proc/{pid}/stat")).unwrap();
    let ticks = stat
        .split_whitespace()
        .skip(13)
        .take(2)
        .map(|s| s.parse::<u64>().unwrap())
        .sum();
    let mem = fs::read_to_string(format!("/proc/{pid}/smaps_rollup")).unwrap();
    (
        ticks,
        mem.lines()
            .filter(|s| s.starts_with("Pss:") || s.starts_with("Rss:"))
            .collect::<Vec<_>>()
            .join(", "),
    )
}
#[tokio::test]
#[ignore = "requires tests/run-email.sh with an isolated keyring"]
async fn monitor() {
    assert_eq!(std::env::var("VELA_PRIVATE_MAIL_TEST").unwrap(), "yes");
    let commands = Arc::new(AtomicUsize::new(0));
    let (state, rx) = watch::channel(Mailbox {
        ids: vec![1, 2],
        epoch: 1,
        restart: 0,
    });
    let push = server(true, false, rx.clone(), commands.clone()).await;
    let poll = server(false, true, rx, commands.clone()).await;
    let mut child = Command::new(env!("CARGO_BIN_EXE_vela-email-notifier"))
        .kill_on_drop(true)
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .spawn()
        .unwrap();
    let pid = child.id().unwrap();
    let mut input = child.stdin.take().unwrap();
    let mut lines = BufReader::new(child.stdout.take().unwrap()).lines();
    let account = |id: &str, port: u16| json!({"id":id,"name":id,"address":"a@example.invalid","username":"a","host":"localhost","port":port,"startTls":port==poll,"webmail":"","folders":["INBOX"]});
    let a = account("push", push);
    let b = account("poll", poll);
    for v in [&a, &b] {
        send(
            &mut input,
            json!({"op":"save","account":v,"password":"fixture-only"}),
        )
        .await;
        assert!(event(&mut lines).await["error"].is_null());
    }
    send(
        &mut input,
        json!({"op":"test","account":a,"password":"wrong"}),
    )
    .await;
    assert_eq!(event(&mut lines).await["error"], "auth");
    let mut mismatch = a.clone();
    mismatch["host"] = json!("127.0.0.1");
    send(
        &mut input,
        json!({"op":"test","account":mismatch,"password":""}),
    )
    .await;
    assert_eq!(event(&mut lines).await["error"], "password");
    send(
        &mut input,
        json!({"op":"test","account":mismatch,"password":"fixture-only"}),
    )
    .await;
    assert_eq!(event(&mut lines).await["error"], "tls");
    let mut offline = Command::new(env!("CARGO_BIN_EXE_vela-email-notifier"))
        .env(
            "DBUS_SESSION_BUS_ADDRESS",
            "unix:path=/nonexistent/private-mail-test",
        )
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .kill_on_drop(true)
        .spawn()
        .unwrap();
    let mut pipe = offline.stdin.take().unwrap();
    send(&mut pipe, json!({"op":"test","account":a,"password":""})).await;
    assert_eq!(
        event(&mut BufReader::new(offline.stdout.take().unwrap()).lines()).await["error"],
        "keyring"
    );
    drop(pipe);
    assert!(offline.wait().await.unwrap().success());
    let config =
        json!({"op":"configure","accounts":[a,b],"idle":true,"limit":3,"poll":30,"generation":1});
    send(&mut input, config.clone()).await;
    for _ in 0..2 {
        let v = event(&mut lines).await;
        assert_eq!(v["count"], 2);
        assert_eq!(v["fresh"], 0);
        assert_eq!(v["messages"][0]["subject"], "Note 2");
        assert!(v["messages"][0]["time"].is_number());
    }
    sleep(Duration::from_millis(500)).await;
    let before = sample(pid).0;
    let n = commands.load(SeqCst);
    sleep(Duration::from_secs(6)).await;
    let (after, mem) = sample(pid);
    println!(
        "6s idle: {} ticks, {mem}, {} IMAP commands",
        after - before,
        commands.load(SeqCst) - n
    );
    assert_eq!(commands.load(SeqCst), n);
    state.send_modify(|s| s.ids = vec![2, 3, 4]);
    let v = event(&mut lines).await;
    assert_eq!(v["fresh"], 2);
    send(
        &mut input,
        json!({"op":"read","id":"push","folder":"INBOX","validity":1,"uid":4}),
    )
    .await;
    assert_eq!(event(&mut lines).await["count"], 2);
    state.send_modify(|s| s.ids = vec![1]);
    assert_eq!(event(&mut lines).await["fresh"], 0);
    state.send_modify(|s| s.restart += 1);
    assert_eq!(event(&mut lines).await["error"], "network");
    assert_eq!(event(&mut lines).await["fresh"], 0);
    state.send_modify(|s| {
        s.epoch = 2;
        s.ids = vec![10];
    });
    assert_eq!(event(&mut lines).await["fresh"], 0);
    send(
        &mut input,
        json!({"op":"read","id":"push","folder":"INBOX","validity":1,"uid":4}),
    )
    .await;
    assert_eq!(event(&mut lines).await["error"], "stale");
    assert_eq!(event(&mut lines).await["fresh"], 0);
    // Leave polling connected. Its next scheduled poll reconciles the reset.
    let v = timeout(Duration::from_secs(35), lines.next_line())
        .await
        .unwrap()
        .unwrap()
        .unwrap();
    let v: Value = serde_json::from_str(&v).unwrap();
    assert_eq!(v["id"], "poll");
    assert_eq!(v["count"], 1);
    assert_eq!(v["fresh"], 0);
    send(&mut input, config).await;
    for _ in 0..2 {
        assert_eq!(event(&mut lines).await["fresh"], 0);
    }
    send(
        &mut input,
        json!({"op":"configure","accounts":[],"idle":true,"limit":3,"poll":30,"generation":2}),
    )
    .await;
    for v in [&a, &b] {
        send(&mut input, json!({"op":"remove","account":v})).await;
        assert!(event(&mut lines).await["error"].is_null());
        send(&mut input, json!({"op":"test","account":v,"password":""})).await;
        assert_eq!(event(&mut lines).await["error"], "password");
    }
    drop(input);
    assert!(child.wait().await.unwrap().success());
    let stopped = commands.load(SeqCst);
    sleep(Duration::from_secs(6)).await;
    assert!(!std::path::Path::new(&format!("/proc/{pid}")).exists());
    assert_eq!(commands.load(SeqCst), stopped);
    println!("6s disabled: worker absent, 0 IMAP commands");
}
