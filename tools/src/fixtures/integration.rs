use super::{Process, Result, Value, backend, capture, json, stage_backend, timeout, wait};
use std::fs::{self, File};
use std::path::Path;
use std::process::{Command, Stdio};

pub fn run(root: &Path) -> Result<()> {
    if std::env::var("VELA_ISOLATED_TEST").as_deref() != Ok("1") {
        return Err("Use the private-bus integration wrapper".into());
    }
    let runtime = std::env::var("XDG_RUNTIME_DIR")?;
    let runtime = Path::new(&runtime);
    if !runtime.starts_with("/tmp") || std::env::var_os("DBUS_SESSION_BUS_ADDRESS").is_none() {
        return Err("Integration fixture requires a private runtime directory and bus".into());
    }
    let temporary = tempfile::tempdir_in(runtime)?;
    let base = temporary.path();
    for (folder, files) in [
        (
            "services",
            &[
                "PrivacyPolicy.js",
                "Email.js",
                "Snapshot.qml",
                "NetworkService.qml",
                "BackendOperation.qml",
                "VpnService.qml",
                "ProcessSupervisor.qml",
                "NetworkEvents.qml",
                "Backend.qml",
                "qmldir",
            ][..],
        ),
        (
            "notifications",
            &[
                "NotificationStore.qml",
                "NotificationHistory.qml",
                "NotificationWindow.qml",
                "NotificationCard.qml",
            ][..],
        ),
        (
            "launcher",
            &[
                "StatusButton.qml",
                "AppIcon.qml",
                "ShellToolTip.qml",
                "FadeVisibility.qml",
            ][..],
        ),
    ] {
        fs::create_dir(base.join(folder))?;
        for file in files {
            fs::copy(root.join(folder).join(file), base.join(folder).join(file))?;
        }
    }
    stage_backend(&backend(root)?, base)?;
    super::lifecycle::copy_tree(&root.join("icons"), &base.join("icons"))?;
    for file in ["Theme.qml", "SharedPalette.qml"] {
        fs::copy(root.join(file), base.join(file))?;
    }
    let path = base.join("notifications/NotificationWindow.qml");
    let mut text = fs::read_to_string(&path)?.replace("PanelWindow {", "FloatingWindow {");
    for line in [
        "    PopupMonitor { id: popupMonitor }\n",
        "    screen: popupMonitor.screen\n",
        "    focusable: false\n",
        "    aboveWindows: true\n",
        "    exclusionMode: ExclusionMode.Ignore\n",
        "    anchors { top: true; right: true }\n",
    ] {
        text = text.replace(line, "");
    }
    fs::write(path, text.replace("NotificationStore { id: store; preferences: root.preferences; onShown: popupMonitor.select() }", "required property var store"))?;
    let apps = base.join("data/applications");
    fs::create_dir_all(&apps)?;
    fs::write(
        apps.join("org.vela.test.Equibop.desktop"),
        "[Desktop Entry]\nType=Application\nName=Equibop\nExec=true\nIcon=org.vela.test.Equibop\n",
    )?;
    let harness = base.join("shell.qml");
    fs::copy(root.join("tests/harness.qml"), &harness)?;
    let signals = runtime.join("signals.log");
    let _monitor = Process(
        Command::new("stdbuf")
            .args([
                "-oL",
                "gdbus",
                "monitor",
                "--session",
                "--dest",
                "org.freedesktop.Notifications",
                "--object-path",
                "/org/freedesktop/Notifications",
            ])
            .stdout(File::create(&signals)?)
            .spawn()?,
    );
    let log = runtime.join("integration.log");
    let stream = File::create(&log)?;
    let _child = Process(
        Command::new("qs")
            .arg("-p")
            .arg(&harness)
            .env("HOME", base.join("home"))
            .env("XDG_CONFIG_HOME", base.join("config"))
            .env("XDG_STATE_HOME", base.join("state"))
            .env("XDG_DATA_HOME", base.join("data"))
            .env("XDG_CACHE_HOME", base.join("cache"))
            .stdout(stream.try_clone()?)
            .stderr(stream)
            .stdin(Stdio::null())
            .spawn()?,
    );
    let call = |method, args: &[&str]| -> Result<String> {
        capture(
            timeout("5s", "gdbus")
                .args([
                    "call",
                    "--session",
                    "--dest",
                    "org.freedesktop.Notifications",
                    "--object-path",
                    "/org/freedesktop/Notifications",
                    "--method",
                    &format!("org.freedesktop.Notifications.{method}"),
                ])
                .args(args),
        )
    };
    let parse_id = |reply: String| -> Result<u32> {
        Ok(reply
            .split_whitespace()
            .nth(1)
            .ok_or("Notification reply lacks ID")?
            .trim_end_matches([',', ')'])
            .parse()?)
    };
    let notify = |summary: &str, expiry: u32, hints: &str, replacing: u32| {
        parse_id(call(
            "Notify",
            &[
                "test",
                &replacing.to_string(),
                "",
                summary,
                "",
                "[]",
                hints,
                &expiry.to_string(),
            ],
        )?)
    };
    let close = |id: u32| call("CloseNotification", &[&id.to_string()]);
    let ipc = |method, delay_ms| -> Result<()> {
        let mut response = None;
        wait(5, || {
            let result = timeout("5s", "qs")
                .arg("-p")
                .arg(&harness)
                .args(["ipc", "--any-display", "call", "test", method])
                .output();
            if let Ok(result) = result
                && !String::from_utf8_lossy(&result.stdout).contains("Not ready")
            {
                response = Some(result);
                return true;
            }
            false
        })?;
        let response = response.unwrap();
        assert!(
            response.status.success(),
            "{}",
            String::from_utf8_lossy(&response.stderr)
        );
        std::thread::sleep(std::time::Duration::from_millis(delay_ms));
        Ok(())
    };
    let state = || -> Value {
        fs::read_to_string(&log)
            .ok()
            .and_then(|text| {
                text.lines().rev().find_map(|line| {
                    let value = line.split_once("TEST_STATE ")?.1;
                    serde_json::from_str(value).ok()
                })
            })
            .unwrap_or_default()
    };
    let expect = |predicate: &dyn Fn(Value) -> bool| -> Result<()> {
        wait(3, || predicate(state())).map_err(|error| format!("{error}: {}", state()).into())
    };

    wait(10, || state()["observerReady"] == true)?;
    let initial = state();
    ipc("networkScanBurst", 600)?;
    assert_eq!(state()["profileReads"], initial["profileReads"]);
    assert_eq!(state()["vpnReads"], initial["vpnReads"]);
    assert_eq!(
        state()["networkReads"],
        initial["networkReads"].as_u64().unwrap() + 1
    );
    ipc("networkEdit", 600)?;
    assert_eq!(state()["networkProfiles"], json!([{"uuid":"edited"}]));
    ipc("networkFailProfile", 500)?;
    assert!(
        state()["networkError"]
            .as_str()
            .is_some_and(|value| !value.is_empty())
    );
    assert_eq!(state()["networkProfiles"], json!([{"uuid":"edited"}]));
    ipc("networkRecoverProfile", 3300)?;
    assert_eq!(state()["networkError"], "");
    assert_eq!(state()["networkProfiles"], json!([{"uuid":"recovered"}]));
    ipc("networkDelete", 600)?;
    assert_eq!(state()["networkProfiles"], json!([]));
    ipc("refreshBurst", 700)?;
    assert_eq!(state()["snapshots"], 1);
    assert_eq!(state()["snapshotReads"], 2);
    ipc("startEvents", 900)?;
    assert!((3..9).contains(&state()["snapshotReads"].as_u64().unwrap()));
    ipc("stopEvents", 800)?;
    assert_eq!(state()["generation"], 42);
    let settled = state()["snapshotReads"].clone();
    std::thread::sleep(std::time::Duration::from_millis(400));
    assert_eq!(state()["snapshotReads"], settled);
    ipc("failSnapshot", 400)?;
    assert!(
        state()["snapshotError"]
            .as_str()
            .is_some_and(|value| !value.is_empty())
    );
    assert_eq!(state()["generation"], 42);
    ipc("recoverSnapshot", 400)?;
    assert_eq!(state()["snapshotError"], "");
    assert_eq!(state()["generation"], 42);
    let previous = state()["snapshots"].as_u64().unwrap();
    ipc("invalidateSnapshot", 400)?;
    assert_eq!(state()["snapshots"], previous + 1);
    let queued: Vec<_> = (0..6)
        .map(|i| notify(&format!("queued-{i}"), 0, "{}", 0))
        .collect::<Result<_>>()?;
    expect(&|state| state["live"] == 6 && state["cards"] == 3)?;
    close(queued[0])?;
    expect(&|state| {
        state["live"] == 5 && state["cards"] == 3 && state["cardIds"] == json!(queued[1..4])
    })?;
    for &id in &queued[1..] {
        close(id)?;
    }
    expect(&|state| state["live"] == 0 && state["cards"] == 0)?;
    let queued: Vec<_> = (0..3)
        .map(|i| notify(&format!("persistent-{i}"), 0, "{}", 0))
        .collect::<Result<_>>()?;
    notify("expires-in-queue", 200, "{}", 0)?;
    std::thread::sleep(std::time::Duration::from_millis(500));
    assert_eq!(state()["live"], 3);
    let action = parse_id(call(
        "Notify",
        &[
            "test",
            "0",
            "",
            "queued-action",
            "",
            "['open', 'Open']",
            "{}",
            "0",
        ],
    )?)?;
    expect(&|state| state["live"] == 4 && state["cards"] == 3)?;
    ipc("invokeQueuedAction", 200)?;
    assert_eq!(state()["live"], 3);
    for id in queued {
        close(id)?;
    }
    ipc("clearHistory", 200)?;
    notify("hover", 800, "{}", 0)?;
    expect(&|s| s["live"] == 1)?;
    ipc("pauseFirst", 1000)?;
    assert_eq!(state()["live"], 1);
    ipc("resumeFirst", 200)?;
    expect(&|s| s["live"] == 0 && s["history"] == json!(["hover"]))?;
    let identical = notify("identical", 700, "{}", 0)?;
    std::thread::sleep(std::time::Duration::from_millis(450));
    notify("identical", 700, "{}", identical)?;
    std::thread::sleep(std::time::Duration::from_millis(450));
    assert_eq!(state()["live"], 1);
    expect(&|state| state["live"] == 0)?;
    let persistent = notify("persistent", 0, "{}", 0)?;
    notify("replaced", 0, "{}", persistent)?;
    expect(&|state| state["summaries"] == json!(["replaced"]))?;
    let transient = notify("transient", 0, "{'transient': <true>}", 0)?;
    let critical = notify("critical", 100, "{'urgency': <byte 2>}", 0)?;
    let timed = notify("timed", 2500, "{}", 0)?;
    expect(&|state| state["live"] == 4)?;
    ipc("reload", 1000)?;
    assert_eq!(state()["live"], 4);
    assert_eq!(
        state()["history"],
        json!(["timed", "critical", "replaced", "identical", "hover"])
    );
    expect(&|state| state["live"] == 3)?;
    for id in [persistent, transient, critical] {
        close(id)?;
    }
    expect(&|state| state["live"] == 0)?;
    assert_eq!(state()["history"], json!(["timed", "identical", "hover"]));
    let signal_log = fs::read_to_string(&signals)?;
    assert!(signal_log.contains(&format!("NotificationClosed (uint32 {timed}, uint32 1)")));
    assert!(signal_log.contains(&format!(
        "NotificationClosed (uint32 {persistent}, uint32 3)"
    )));
    ipc("dndOn", 0)?;
    notify("quiet", 0, "{}", 0)?;
    notify("urgent", 0, "{'urgency': <byte 2>}", 0)?;
    expect(&|state| state["visible"] == 1 && state["live"] == 2)?;
    ipc("reload", 600)?;
    assert_eq!(state()["dnd"], true);
    assert_eq!(state()["visible"], 1);
    ipc("dndBriefly", 200)?;
    assert_eq!(state()["dnd"], true);
    expect(&|state| state["dnd"] == false && state["visible"] == 1)?;
    ipc("dismissFirst", 200)?;
    assert_eq!(state()["live"], 1);
    assert_eq!(signal_log.matches("ActionInvoked").count(), 1);
    assert!(signal_log.contains(&format!("ActionInvoked (uint32 {action}, 'open')")));
    for (name, icon, hints, expected) in [
        (
            "",
            "",
            "{'desktop-entry': <'org.vela.test.Equibop'>}",
            "Equibop",
        ),
        (
            "App",
            "",
            "{'desktop-entry': <'org.vela.test.Equibop.desktop'>}",
            "Equibop",
        ),
        ("App", "org.vela.test.Equibop", "{}", "Equibop"),
        (
            "Named sender",
            "",
            "{'desktop-entry': <'org.vela.test.missing'>}",
            "Named sender",
        ),
        ("", "", "{}", "App"),
    ] {
        call(
            "Notify",
            &[
                name,
                "0",
                icon,
                "Name resolution test",
                "",
                "[]",
                hints,
                "0",
            ],
        )?;
        expect(&|state| {
            state["appNames"]
                .as_array()
                .and_then(|entries| entries.last())
                .is_some_and(|value| value == expected)
        })?;
    }
    println!(
        "PASS: notification queue, expiry, promotion, actions, DND and reload; network and snapshot coalescing"
    );
    Ok(())
}
