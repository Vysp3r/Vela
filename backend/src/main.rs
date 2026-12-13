#![forbid(unsafe_code)]
mod animation;
mod appearance;
mod audio;
mod backoff;
mod bluetooth_actions;
mod brightness;
mod capture;
mod desktop;
mod desktop_style;
mod diagnostics;
mod display;
mod display_read;
mod display_settings;
mod hyprland_migration;
mod idle;
mod network;
mod network_actions;
mod network_state;
mod night;
mod notifications;
mod power;
mod preferences;
mod protocol;
mod runtime;
mod sddm_migration;
mod session;
mod session_settings;
mod setup;
mod sleep;
mod terminal;
mod tray;
mod user_systemd;
mod wallpaper;
mod welcome;
mod xwayland_scale;
use futures_util::FutureExt;
use protocol::{Output, Request, emit};
use serde_json::{Value, json};
use std::{collections::BTreeMap, time::Duration};
use tokio::{
    io::{AsyncWriteExt, BufReader},
    sync::mpsc,
};
async fn supervise(name: &'static str, out: Output) {
    let mut backoff = backoff::Backoff::default();
    loop {
        let start = tokio::time::Instant::now();
        let _ = std::panic::AssertUnwindSafe(async {
            match name {
                "network" => network::run(&out).await,
                "session" => session::observe(&out).await,
                "animation" => animation::run(&out).await,
                "display" => display::run(&out).await,
                "notifications" => notifications::run(&out).await,
                _ => Err(()),
            }
        })
        .catch_unwind()
        .await;
        if protocol::status(&out, name, false).await.is_err() {
            return;
        }
        tokio::time::sleep(backoff.failed(start.elapsed())).await;
    }
}
async fn run() -> Result<(), ()> {
    // Quickshell supplies pipes. Nonblocking pipe registration avoids Tokio's
    // uncancellable stdin blocking thread and makes EOF/signal exit immediate.
    let input = tokio::net::unix::pipe::Receiver::from_owned_fd(
        rustix::io::dup(std::io::stdin()).map_err(|_| ())?,
    )
    .map_err(|_| ())?;
    let mut output = tokio::net::unix::pipe::Sender::from_owned_fd(
        rustix::io::dup(std::io::stdout()).map_err(|_| ())?,
    )
    .map_err(|_| ())?;
    let (tx, mut rx) = mpsc::channel::<Value>(64);
    let writer = async move {
        while let Some(v) = rx.recv().await {
            let mut bytes = serde_json::to_vec(&v).map_err(|_| ())?;
            bytes.push(b'\n');
            if bytes.len() > protocol::LIMIT {
                return Err(());
            }
            tokio::time::timeout(Duration::from_secs(5), output.write_all(&bytes))
                .await
                .map_err(|_| ())?
                .map_err(|_| ())?;
        }
        Ok::<(), ()>(())
    };
    let mut term = tokio::signal::unix::signal(tokio::signal::unix::SignalKind::terminate())
        .map_err(|_| ())?;
    let reader = async move {
        let mut reader = BufReader::new(input);
        let mut tasks = BTreeMap::new();
        let mut runtime_requests: BTreeMap<&'static str, mpsc::Sender<runtime::Work>> =
            BTreeMap::new();
        let runtime_pending: runtime::Pending = Default::default();
        emit(
            &tx,
            json!({"v":1,"type":"ready","subsystem":"backend",
            "build":{"version":env!("CARGO_PKG_VERSION"),"source_sha256":env!("VELA_SOURCE_SHA256"),
                     "compiler":env!("VELA_BUILD_COMPILER"),"profile":env!("VELA_BUILD_PROFILE")},
            "capabilities":["appearance.set", "appearance.style", "night_light.set","brightness.request",
                            "display.snapshot","display.preview","tray.context_menu","audio.action","network.action"]}),
        )
        .await?;
        // Explicit subscription keeps offscreen harnesses and unused features from
        // connecting to host services; one task per name, no duplicate watchers.
        loop {
            let line = match protocol::frame(&mut reader).await {
                Ok(Some(line)) => line,
                Ok(None) => break,
                Err(code) => {
                    emit(
                        &tx,
                        json!({"v":1,"type":"error","subsystem":"protocol","code":code}),
                    )
                    .await?;
                    break;
                }
            };
            let r: Request = match serde_json::from_slice(&line) {
                Ok(r) => r,
                Err(_) => {
                    emit(&tx,json!({"v":1,"type":"error","subsystem":"protocol","code":"invalid_request"})).await?;
                    continue;
                }
            };
            let mut code = None;
            if r.v != 1 {
                code = Some("unsupported_version");
            } else {
                match r.method.as_str() {
                    "ping" => {}
                    "appearance.set" | "appearance.style" | "night_light.set"
                    | "brightness.request" | "display.snapshot" | "display.preview"
                    | "tray.context_menu" | "audio.action" | "network.action" => {
                        let name = match r.method.as_str() {
                            "appearance.set" => "appearance",
                            "appearance.style" => "desktop_style",
                            "night_light.set" => "night_light",
                            "brightness.request" => "brightness",
                            "display.snapshot" | "display.preview" => "display_reads",
                            "tray.context_menu" => "tray_actions",
                            "audio.action" => "audio_actions",
                            "network.action" => "network_actions",
                            _ => unreachable!(),
                        };
                        let id = r.id;
                        if runtime_pending.borrow().contains(&id) {
                            code = Some("duplicate_id");
                        } else if let Some(sender) = runtime_requests
                            .get(name)
                            .filter(|s| s.capacity() > 0 && !s.is_closed())
                        {
                            let limit = 65536;
                            if serde_json::to_vec(&r.params).map_or(true, |v| v.len() > limit) {
                                code = Some("invalid_params");
                            } else {
                                runtime_pending.borrow_mut().insert(id);
                                let seconds = if name == "network_actions" { 50 } else { 25 };
                                let work = runtime::Work {
                                    request: r,
                                    deadline: tokio::time::Instant::now()
                                        + Duration::from_secs(seconds),
                                    completion: runtime::Completion {
                                        id,
                                        pending: runtime_pending.clone(),
                                        out: tx.clone(),
                                    },
                                };
                                let _ = sender.try_send(work);
                                continue;
                            }
                        } else {
                            code = Some("busy_or_unavailable");
                        }
                    }
                    "subscribe" => {
                        if let Some(name) = r.params["subsystem"].as_str().and_then(|s| {
                            [
                                "network",
                                "display",
                                "notifications",
                                "audio",
                                "session",
                                "animation",
                                "appearance",
                                "desktop_style",
                                "night_light",
                                "brightness",
                                "display_reads",
                                "tray_actions",
                                "audio_actions",
                                "network_actions",
                            ]
                            .into_iter()
                            .find(|n| *n == s)
                        }) {
                            tasks.entry(name).or_insert_with(|| {
                                if [
                                    "appearance",
                                    "desktop_style",
                                    "night_light",
                                    "brightness",
                                    "display_reads",
                                    "tray_actions",
                                    "audio_actions",
                                    "network_actions",
                                ]
                                .contains(&name)
                                {
                                    let (sender, receiver) = mpsc::channel(1);
                                    runtime_requests.insert(name, sender);
                                    if name == "night_light" {
                                        tokio::task::spawn_local(night::run(tx.clone(), receiver))
                                    } else {
                                        tokio::task::spawn_local(runtime::run(
                                            name,
                                            tx.clone(),
                                            receiver,
                                        ))
                                    }
                                } else if name == "audio" {
                                    tokio::task::spawn_local(audio::run(tx.clone()))
                                } else {
                                    tokio::task::spawn_local(supervise(name, tx.clone()))
                                }
                            });
                        } else {
                            code = Some("unknown_subsystem");
                        }
                    }
                    "cancel" => {
                        if let Some(name) = r.params["subsystem"].as_str() {
                            runtime_requests.remove(name);
                            if let Some(task) = tasks.remove(name) {
                                task.abort();
                                let _ = task.await;
                            }
                        } else {
                            code = Some("invalid_params");
                        }
                    }
                    "shutdown" => {
                        emit(&tx, json!({"v":1,"type":"response","id":r.id,"ok":true})).await?;
                        break;
                    }
                    _ => code = Some("unknown_method"),
                }
            }
            emit(
                &tx,
                json!({"v":1,"type":"response","id":r.id,"ok":code.is_none(),"code":code}),
            )
            .await?;
        }
        for (_, task) in tasks {
            task.abort();
            let _ = task.await;
        }
        Ok::<(), ()>(())
    };
    tokio::pin!(writer);
    tokio::select! { result=&mut writer => result, result=reader => { result?; tokio::time::timeout(Duration::from_secs(5), &mut writer).await.map_err(|_| ())? }, _=term.recv()=>Ok(()), _=tokio::signal::ctrl_c()=>Ok(()) }
}
fn main() {
    // Sanitize panic output too: never print request/D-Bus contents.
    std::panic::set_hook(Box::new(|_| eprintln!("Vela backend internal failure")));
    let runtime = tokio::runtime::Builder::new_current_thread()
        .enable_all()
        .max_blocking_threads(1)
        .build()
        .expect("runtime unavailable");
    let result = if std::env::args().nth(1).as_deref() == Some("terminal") {
        runtime.block_on(terminal::run())
    } else if std::env::args().nth(1).as_deref() == Some("xwayland-scale") {
        runtime.block_on(xwayland_scale::run())
    } else if std::env::args().nth(1).as_deref() == Some("bluetooth-action") {
        runtime.block_on(bluetooth_actions::run())
    } else if let Some(command @ ("desktop" | "hyprland-migration" | "sddm-migration")) =
        std::env::args().nth(1).as_deref()
    {
        let mut args = std::env::args().skip(2);
        let source = args.next().unwrap_or_default();
        let rest: Vec<_> = args.collect();
        let source = std::path::Path::new(&source);
        let result = match command {
            "desktop" => runtime.block_on(desktop::run(source, &rest)),
            "hyprland-migration" => hyprland_migration::run(source, &rest),
            "sddm-migration" => sddm_migration::run(source, &rest),
            _ => unreachable!(),
        };
        result.map_err(|error| eprintln!("Vela desktop: {error}"))
    } else if std::env::args().nth(1).as_deref() == Some("display-action") {
        let mut args = std::env::args().skip(2);
        let action = args.next().unwrap_or_default();
        let payload = args.next().unwrap_or_default();
        runtime
            .block_on(display_settings::request(&action, &payload))
            .map_err(|error| eprintln!("{error}"))
    } else if std::env::args().nth(1).as_deref() == Some("setup-welcome") {
        let reply = match runtime.block_on(welcome::check()) {
            Ok(show) => json!({"show":show}),
            Err(error) => json!({"error":error}),
        };
        println!("{reply}");
        Ok(())
    } else if std::env::args().nth(1).as_deref() == Some("preferences") {
        let result = std::env::args_os()
            .nth(2)
            .ok_or("Preference source path unavailable.")
            .and_then(|root| preferences::initialize(std::path::Path::new(&root)));
        println!("{}", result.unwrap_or_else(|error| json!({"error":error})));
        Ok(())
    } else if std::env::args().nth(1).as_deref() == Some("sleep") {
        runtime
            .block_on(sleep::request(&std::env::args().nth(2).unwrap_or_default()))
            .map_err(|error| eprintln!("{error}"))
    } else if std::env::args().nth(1).as_deref() == Some("integration-diagnostics") {
        println!("{}", runtime.block_on(diagnostics::snapshot()));
        Ok(())
    } else if let Some(
        kind @ ("capture" | "wallpaper" | "power-action" | "session-settings" | "setup"),
    ) = std::env::args().nth(1).as_deref()
    {
        runtime.block_on(cli_request(kind))
    } else if std::env::args().nth(1).is_some() {
        eprintln!("Vela backend command unavailable");
        Err(())
    } else {
        runtime.block_on(tokio::task::LocalSet::new().run_until(run()))
    };
    runtime.shutdown_timeout(Duration::from_millis(100));
    if result.is_err() {
        if std::env::args().nth(1).is_none() {
            eprintln!("Vela backend transport unavailable; rebuild or reconnect");
        }
        std::process::exit(1);
    }
}

async fn cli_request(kind: &str) -> Result<(), ()> {
    let work = async {
        let input = tokio::net::unix::pipe::Receiver::from_owned_fd(
            rustix::io::dup(std::io::stdin()).map_err(|_| "Input unavailable.")?,
        )
        .map_err(|_| "Input unavailable.")?;
        let mut reader = BufReader::new(input);
        let bytes = protocol::frame(&mut reader)
            .await
            .map_err(|_| "Invalid request.")?
            .ok_or("Request missing.")?;
        let request: Value = serde_json::from_slice(&bytes).map_err(|_| "Invalid request.")?;
        match kind {
            "capture" => capture::request(request).await,
            "wallpaper" => wallpaper::request(request),
            "power-action" => power::request(request).await,
            "session-settings" => session_settings::request(request).await,
            "setup" => {
                let root = std::env::args_os()
                    .nth(2)
                    .ok_or("Setup source path unavailable.")?;
                setup::request(std::path::Path::new(&root), request).await
            }
            _ => Err("Unknown operation."),
        }
    };
    let mut term = tokio::signal::unix::signal(tokio::signal::unix::SignalKind::terminate())
        .map_err(|_| ())?;
    let result = tokio::select! {
        result = work => result,
        _ = term.recv() => Err("Operation cancelled."),
        _ = tokio::signal::ctrl_c() => Err("Operation cancelled.")
    };
    match result {
        Ok(value) => {
            println!("{value}");
            Ok(())
        }
        Err(error) => {
            println!("{}", json!({"error":error}));
            Err(())
        }
    }
}
