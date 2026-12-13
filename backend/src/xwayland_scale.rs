//! Opt-in, one-shot X11 DPI integration, invoked by debounced compositor events.
use serde_json::Value;
use std::{io, os::unix::process::CommandExt, process::Command, time::Duration};
use x11rb::{
    connection::Connection,
    protocol::xproto::{AtomEnum, ConnectionExt, PropMode},
    wrapper::ConnectionExt as _,
};

fn scale(monitors: &Value) -> Result<f64, ()> {
    let mut selected: Option<f64> = None;
    for monitor in monitors.as_array().ok_or(())? {
        if monitor["disabled"].as_bool() == Some(true) {
            continue;
        }
        let value = monitor["scale"].as_f64().ok_or(())?;
        if !value.is_finite() || !(0.5..=4.0).contains(&value) {
            return Err(());
        }
        selected = Some(selected.unwrap_or(value).max(value));
    }
    selected.ok_or(())
}
fn resources(old: &str, scale: f64) -> String {
    let mut lines: Vec<&str> = old
        .lines()
        .filter(|line| {
            !line
                .split_once(':')
                .is_some_and(|(key, _)| matches!(key.trim(), "Xft.dpi" | "Xft*dpi"))
        })
        .collect();
    while lines.last() == Some(&"") {
        lines.pop();
    }
    let mut result = lines.join("\n");
    if !result.is_empty() {
        result.push('\n');
    }
    result.push_str(&format!("Xft.dpi: {}\n", (96.0 * scale).round() as u32));
    result
}
fn apply(scale: f64) -> Result<(), Box<dyn std::error::Error>> {
    let (conn, screen) = x11rb::connect(None)?;
    let root = conn.setup().roots[screen].root;
    let old = conn
        .get_property(
            false,
            root,
            AtomEnum::RESOURCE_MANAGER,
            AtomEnum::STRING,
            0,
            262144,
        )?
        .reply()?;
    if old.bytes_after != 0 {
        return Err(io::Error::other("X resources too large").into());
    }
    let text = std::str::from_utf8(&old.value)?;
    let next = resources(text, scale);
    if next.as_bytes() != old.value {
        conn.change_property8(
            PropMode::REPLACE,
            root,
            AtomEnum::RESOURCE_MANAGER,
            AtomEnum::STRING,
            next.as_bytes(),
        )?
        .check()?;
        conn.flush()?;
    }
    Ok(())
}
pub async fn run() -> Result<(), ()> {
    let args: Vec<String> = std::env::args().skip(2).collect();
    if !args.is_empty() && args[0] != "--print" && args[0] != "--steam" {
        return Err(());
    }
    let mut cmd = tokio::process::Command::new("hyprctl");
    cmd.args(["-j", "monitors"]).kill_on_drop(true);
    let output = tokio::time::timeout(Duration::from_secs(3), cmd.output())
        .await
        .map_err(|_| ())?
        .map_err(|_| ())?;
    if !output.status.success() {
        return Err(());
    }
    let value = scale(&serde_json::from_slice(&output.stdout).map_err(|_| ())?)?;
    if args.first().map(String::as_str) == Some("--print") {
        println!("{value}");
        return Ok(());
    }
    // Bound X server communication independently of the compositor query.
    tokio::time::timeout(
        Duration::from_secs(3),
        tokio::task::spawn_blocking(move || apply(value).map_err(|_| ())),
    )
    .await
    .map_err(|_| ())?
    .map_err(|_| ())??;
    if args.first().map(String::as_str) == Some("--steam") {
        let _ = Command::new("/usr/bin/steam")
            .arg("-forcedesktopscaling")
            .arg(value.to_string())
            .args(&args[1..])
            .env("STEAM_FORCE_DESKTOPUI_SCALING", value.to_string())
            .exec();
        return Err(());
    }
    Ok(())
}
#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;
    #[test]
    fn mixed_outputs_and_invalid_values() {
        assert_eq!(
            scale(&json!([{"scale":1.5},{"scale":2},{"disabled":true,"scale":9}])),
            Ok(2.0)
        );
        for value in [
            json!([]),
            json!([{"scale":0}]),
            json!([{"scale":5}]),
            json!([{}]),
        ] {
            assert!(scale(&value).is_err());
        }
    }
    #[test]
    fn preserve_other_resources_and_replace_duplicates() {
        assert_eq!(
            resources("Other: yes\n Xft.dpi : 96\nXft*dpi: 192\n", 1.5),
            "Other: yes\nXft.dpi: 144\n"
        );
        let result = resources("", 2.0);
        assert_eq!(resources(&result, 2.0), result);
    }
}
