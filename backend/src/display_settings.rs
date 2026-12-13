//! Display writes share one transaction lock with independent rollback.
use crate::{
    display_read,
    protocol::LIMIT,
    runtime::{self, Error},
};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use std::{
    collections::HashSet,
    path::{Path, PathBuf},
    time::Duration,
};

const PENDING: Error = "Keep or revert the pending display changes first.";
const STORAGE: Error = "Display settings could not be read or saved.";
const TIMEOUT: f64 = 35.0;

#[derive(Clone, Debug, Serialize, Deserialize)]
struct Output {
    name: String,
    enabled: bool,
    mode: String,
    x: i32,
    y: i32,
    scale: f64,
    transform: i32,
    vrr: i32,
    cm: String,
    bitdepth: u8,
}

fn state_path() -> PathBuf {
    runtime::runtime_dir().join("vela-display-settings-state.json")
}

fn session() -> Result<String, Error> {
    std::env::var("HYPRLAND_INSTANCE_SIGNATURE")
        .ok()
        .filter(|s| !s.is_empty())
        .ok_or("No Hyprland session.")
}

fn read_json(path: &Path) -> Result<Option<Value>, Error> {
    runtime::read_optional(path, LIMIT)
        .map_err(|_| STORAGE)?
        .map(|data| serde_json::from_slice(&data).map_err(|_| STORAGE))
        .transpose()
}

pub fn transaction() -> Result<Option<Value>, Error> {
    let last = read_json(&state_path())?;
    Ok(last.filter(|state| session().is_ok_and(|session| state["instance"] == session)))
}

fn save_state(state: &Value) -> Result<(), Error> {
    let data = serde_json::to_vec(state).map_err(|_| STORAGE)?;
    runtime::atomic_file(&state_path(), &data).map_err(|_| STORAGE)
}

fn now() -> f64 {
    let time = rustix::time::clock_gettime(rustix::time::ClockId::Monotonic);
    time.tv_sec as f64 + time.tv_nsec as f64 / 1e9
}

fn output_mode(mode: &str) -> Option<(&str, f64)> {
    display_read::mode(mode).filter(|(_, rate)| (1.0..=1000.0).contains(rate))
}

fn resolve_mode(mode: &str, live: &Value) -> Result<String, Error> {
    let (resolution, rate) = output_mode(mode).ok_or("Invalid display mode.")?;
    if live["mode"] == mode
        || live["modes"]
            .as_array()
            .is_some_and(|modes| modes.iter().any(|value| value == mode))
    {
        return Ok(mode.to_owned());
    }
    live["modes"]
        .as_array()
        .into_iter()
        .flatten()
        .filter_map(Value::as_str)
        .filter_map(|item| output_mode(item).map(|(size, hz)| (item, size, hz)))
        .filter(|(_, size, hz)| *size == resolution && *hz <= rate)
        .max_by(|a, b| a.2.total_cmp(&b.2))
        .map(|(item, _, _)| item.to_owned())
        .ok_or("No advertised refresh rate at or below the selected rate at this resolution.")
}

fn validate(data: Value, live: Option<&[Value]>, recovery: bool) -> Result<Vec<Output>, Error> {
    let rows: Vec<Output> =
        serde_json::from_value(data).map_err(|_| "Invalid display settings.")?;
    let limit = if recovery { 32 } else { 16 };
    if rows.is_empty() || rows.len() > limit {
        return Err("Invalid number of displays.");
    }
    let mut names = HashSet::new();
    let mut result = Vec::new();
    for mut row in rows {
        if row.name.is_empty()
            || row.name.len() > 100
            || !row
                .name
                .bytes()
                .all(|c| c.is_ascii_alphanumeric() || b"_.:-".contains(&c))
            || !names.insert(row.name.clone())
        {
            return Err("Invalid or duplicate display connector.");
        }
        if recovery && !row.enabled {
            // Rollback only needs the connector name to disable this output.
            result.push(row);
            continue;
        }
        if output_mode(&row.mode).is_none()
            || !(-32768..=32768).contains(&row.x)
            || !(-32768..=32768).contains(&row.y)
            || !(0..=7).contains(&row.transform)
            || !(-1..=3).contains(&row.vrr)
            || !(0.5..=4.0).contains(&row.scale)
            || !matches!(
                row.cm.as_str(),
                "auto" | "srgb" | "dcip3" | "dp3" | "adobe" | "wide" | "edid" | "hdr" | "hdredid"
            )
            || !matches!(row.bitdepth, 8 | 10)
        {
            return Err("Invalid display mode, position, scale or color settings.");
        }
        if let Some(outputs) = live {
            let Some(current) = outputs.iter().find(|item| item["name"] == row.name) else {
                if row.enabled {
                    return Err(
                        "A display is disconnected. Discard edits and review the connected displays.",
                    );
                }
                continue;
            };
            if current["mirror"]
                .as_str()
                .is_some_and(|mirror| mirror != "none")
            {
                return Err(
                    "Mirrored displays must be configured in Hyprland before editing here.",
                );
            }
            if row.enabled {
                row.mode = resolve_mode(&row.mode, current)?;
            }
        }
        if row.cm.starts_with("hdr") {
            row.bitdepth = 10;
        }
        result.push(row);
    }
    if !result.iter().any(|row| row.enabled) {
        return Err("Keep at least one display enabled.");
    }
    Ok(result)
}

fn rule(row: &Output) -> String {
    // All interpolated strings are constrained by validate().
    if !row.enabled {
        return format!("hl.monitor({{output=\"{}\",disabled=true}})", row.name);
    }
    format!(
        "hl.monitor({{output=\"{}\",disabled=false,mode=\"{}\",position=\"{}x{}\",scale={},transform={},cm=\"{}\",bitdepth={},vrr={}}})",
        row.name, row.mode, row.x, row.y, row.scale, row.transform, row.cm, row.bitdepth, row.vrr
    )
}

async fn apply_output(row: &Output) -> Result<(), Error> {
    let result = runtime::command("hyprctl", &["eval", &rule(row)], 4).await?;
    if result.trim() != "ok" {
        return Err("Hyprland rejected the display configuration.");
    }
    Ok(())
}

fn matches_monitor(row: &Output, state: &Value) -> bool {
    let Some((size, rate)) = output_mode(&row.mode) else {
        return false;
    };
    let Some((width, height)) = size.split_once('x') else {
        return false;
    };
    state["name"] == row.name
        && state["disabled"] != true
        && state["width"].as_u64() == width.parse().ok()
        && state["height"].as_u64() == height.parse().ok()
        && state["refreshRate"]
            .as_f64()
            .is_some_and(|actual| (actual - rate).abs() < 1.0)
        && state["scale"]
            .as_f64()
            .is_some_and(|actual| (actual - row.scale).abs() < 0.01)
        && state["x"] == row.x
        && state["y"] == row.y
        && state["transform"].as_i64().unwrap_or(0) == i64::from(row.transform)
}

async fn apply_layout(outputs: &[Output]) -> Result<(), Error> {
    for row in outputs.iter().filter(|row| row.enabled) {
        apply_output(row).await?;
    }
    tokio::time::timeout(Duration::from_secs(8), async {
        loop {
            let monitors = display_read::monitors().await?;
            let monitors = monitors.as_array().ok_or("Invalid monitor response.")?;
            if outputs
                .iter()
                .filter(|row| row.enabled)
                .all(|row| monitors.iter().any(|state| matches_monitor(row, state)))
            {
                return Ok::<(), Error>(());
            }
            tokio::time::sleep(Duration::from_millis(250)).await;
        }
    })
    .await
    .map_err(|_| "Display verification timed out. Restoring previous settings.")??;
    for row in outputs.iter().filter(|row| !row.enabled) {
        apply_output(row).await?;
    }
    Ok(())
}

async fn arm(token: &str, instance: &str) -> Result<(), Error> {
    let executable =
        std::env::current_exe().map_err(|_| "Display rollback executable unavailable.")?;
    let executable = executable
        .to_str()
        .ok_or("Display rollback executable unavailable.")?;
    let instance = format!("HYPRLAND_INSTANCE_SIGNATURE={instance}");
    let runtime = format!("XDG_RUNTIME_DIR={}", runtime::runtime_dir().display());
    use zbus::zvariant::Value as Variant;
    let argv = vec![executable, "display-action", "rollback", token];
    let unit = format!("vela-display-settings-{token}.service");
    let properties = vec![
        ("Type", Variant::from("exec")),
        ("Environment", Variant::new(vec![instance, runtime])),
        ("ExecStart", Variant::new(vec![(executable, argv, false)])),
    ];
    let auxiliaries: Vec<(&str, Vec<(&str, Variant<'_>)>)> = Vec::new();
    let bus = crate::user_systemd::connection().await?;
    let manager = crate::user_systemd::manager(&bus).await?;
    crate::user_systemd::job(
        &manager,
        "StartTransientUnit",
        &(unit, "fail", properties, auxiliaries),
    )
    .await
    .map_err(|_| "Could not start independent display rollback. No display settings changed.")
}

fn keep(state: &mut Value) -> Result<(), Error> {
    let saved = runtime::config_home().join("vela/display-settings.lua");
    let outputs = validate(state["target"].clone(), None, false)?;
    let previous = runtime::read_optional(&saved, LIMIT).map_err(|_| STORAGE)?;
    let policy = serde_json::to_string(&outputs).map_err(|_| STORAGE)?;
    let mut text = format!(
        "-- {policy}\n-- Generated by Vela after Keep. Loaded after private display defaults.\n"
    );
    for row in outputs
        .iter()
        .filter(|row| row.enabled)
        .chain(outputs.iter().filter(|row| !row.enabled))
    {
        text.push_str(&rule(row));
        text.push('\n');
    }
    runtime::atomic_file(&saved, text.as_bytes()).map_err(|_| STORAGE)?;
    state["done"] = json!(true);
    state["kept"] = json!(true);
    if let Err(error) = save_state(state) {
        match previous {
            Some(bytes) => runtime::atomic_file(&saved, &bytes),
            None => std::fs::remove_file(&saved),
        }
        .map_err(|_| "Could not restore the previous saved display settings.")?;
        return Err(error);
    }
    Ok(())
}

async fn revert(state: &mut Value) -> Result<(), Error> {
    let monitors = display_read::monitors().await?;
    let live = monitors.as_array().ok_or("Invalid monitor response.")?;
    let before = state["before"].as_array().ok_or(STORAGE)?;
    let present: Vec<Value> = before
        .iter()
        .filter(|row| live.iter().any(|item| item["name"] == row["name"]))
        .cloned()
        .collect();
    if !present.iter().any(|row| row["enabled"] == true) {
        return Err("Previous displays are disconnected. Leaving current displays enabled.");
    }
    let before = validate(json!(present), None, true)?;
    apply_layout(&before).await?;
    state["done"] = json!(true);
    state["kept"] = json!(false);
    save_state(state)
}

async fn apply(payload: &str, instance: String, previous: Option<Value>) -> Result<(), Error> {
    let old_trial = read_json(&runtime::runtime_dir().join("vela-display-state.json"))?;
    if old_trial
        .as_ref()
        .is_some_and(|state| state["instance"] == instance && state["confirmed"] != true)
        || previous.as_ref().is_some_and(|state| state["done"] != true)
    {
        return Err(PENDING);
    }
    let request: Value = serde_json::from_str(payload).map_err(|_| "Invalid display request.")?;
    let snapshot = display_read::snapshot().await?;
    let live = snapshot["outputs"]
        .as_array()
        .ok_or("Invalid monitor response.")?;
    let target = validate(
        if request.is_array() {
            request
        } else {
            request["outputs"].clone()
        },
        Some(live),
        false,
    )?;
    // Validate the recovery settings before arming a trial that depends on them.
    validate(json!(live), None, true)?;
    let mut random = [0_u8; 16];
    rustix::rand::getrandom(&mut random, rustix::rand::GetRandomFlags::empty())
        .ok()
        .filter(|len| *len == random.len())
        .ok_or("Display rollback token unavailable.")?;
    let token: String = random.iter().map(|byte| format!("{byte:02x}")).collect();
    // The worker waits for this transaction lock before reading the journal.
    // Starting it first makes cancellation before arming leave no pending trial.
    arm(&token, &instance).await?;
    let mut state = json!({"instance":instance,"token":token,"done":false,"before":live,"target":target,"deadline":now()+TIMEOUT});
    save_state(&state)?;
    if let Err(error) = apply_layout(&target).await {
        revert(&mut state).await?;
        return Err(error);
    }
    Ok(())
}

async fn transaction_lock() -> Result<std::fs::File, Error> {
    let file = runtime::open_lock(&runtime::runtime_dir().join("vela-display-state.lock"))
        .map_err(|_| STORAGE)?;
    runtime::lock_async(&file, 90)
        .await
        .map_err(|_| "Display operation is still busy.")?;
    Ok(file)
}

pub async fn request(action: &str, payload: &str) -> Result<(), Error> {
    if !matches!(action, "apply" | "revert" | "confirm" | "rollback") {
        return Err("Unknown display settings action.");
    }
    let instance = session()?;
    let mut lock = transaction_lock().await?;
    if action == "rollback" {
        let Some(state) =
            transaction()?.filter(|state| state["token"] == payload && state["done"] != true)
        else {
            return Ok(());
        };
        let remaining = (state["deadline"].as_f64().ok_or(STORAGE)? - now()).clamp(0.0, TIMEOUT);
        drop(lock);
        tokio::time::sleep(Duration::from_secs_f64(remaining)).await;
        lock = transaction_lock().await?;
    }
    let _lock = lock;
    let current = transaction()?;
    if action == "apply" {
        return apply(payload, instance, current).await;
    }
    let Some(mut state) =
        current.filter(|state| state["token"] == payload && state["done"] != true)
    else {
        return if action == "rollback" {
            Ok(())
        } else {
            Err("These display changes are no longer pending.")
        };
    };
    if action == "confirm" {
        if now() >= state["deadline"].as_f64().ok_or(STORAGE)? {
            return Err("Confirmation expired. Automatic revert is pending.");
        }
        keep(&mut state)
    } else {
        revert(&mut state).await
    }
}
