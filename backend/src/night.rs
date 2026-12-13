//! Own only the child we created; never address a global Hyprsunset IPC socket.
use crate::{
    protocol::{Output, state},
    runtime::{self, Error, Work},
};
use serde_json::json;
use std::{
    path::PathBuf,
    process::{Child, Command, Stdio},
    time::Duration,
};
use tokio::sync::mpsc;
struct Owned {
    child: Child,
    _config: tempfile::TempDir,
}
impl Drop for Owned {
    fn drop(&mut self) {
        // SIGKILL is confined to the direct owned PID. Reap before removing its
        // private configuration, including when the module future is cancelled.
        let _ = self.child.kill();
        let _ = self.child.wait();
    }
}
fn temperature(value: &serde_json::Value) -> Result<i64, Error> {
    value
        .as_i64()
        .filter(|v| (2500..=6500).contains(v))
        .ok_or("Invalid temperature.")
}
pub(crate) const MISSING: Error =
    "Hyprsunset is not installed. Install it before enabling Night Light.";
pub(crate) const UNSUPPORTED: Error =
    "Hyprsunset command support could not be verified. No color change was attempted.";

fn ownership() -> Result<(), Error> {
    if !runtime::installed("hyprsunset") {
        return Err(MISSING);
    }
    for entry in std::fs::read_dir("/proc")
        .map_err(|_| "Color-manager ownership unavailable.")?
        .take(8192)
        .flatten()
    {
        if let Ok(name) = std::fs::read_to_string(entry.path().join("comm"))
            && ["hyprsunset", "gammastep", "redshift", "wlsunset"].contains(&name.trim())
        {
            return Err("A color manager is already running. Vela will not compete with it.");
        }
    }
    let mut homes = vec![
        runtime::config_home(),
        PathBuf::from(std::env::var_os("HOME").unwrap_or_default()).join(".config"),
        PathBuf::from("/etc/xdg"),
    ];
    homes.extend(std::env::split_paths(
        &std::env::var_os("XDG_CONFIG_DIRS").unwrap_or_else(|| "/etc/xdg".into()),
    ));
    if homes
        .iter()
        .any(|p| p.join("hypr/hyprsunset.conf").exists())
    {
        return Err(
            "Existing Hyprsunset configuration found. Resolve color-manager ownership before enabling Vela Night Light.",
        );
    }
    Ok(())
}
pub(crate) async fn probe() -> Result<(), Error> {
    ownership()?;
    let version = runtime::command(
        "hyprsunset",
        &["--temperature", "4000", "--gamma", "100", "--version"],
        5,
    )
    .await
    .map_err(|_| UNSUPPORTED)?;
    let supported = version
        .split_whitespace()
        .collect::<Vec<_>>()
        .windows(2)
        .any(|parts| {
            parts[0] == "hyprsunset"
                && parts[1]
                    .strip_prefix('v')
                    .and_then(|number| number.split_once('.'))
                    .is_some_and(|(major, minor)| {
                        major.parse::<u32>().is_ok()
                            && minor.as_bytes().first().is_some_and(u8::is_ascii_digit)
                    })
        });
    if !supported {
        return Err(UNSUPPORTED);
    }
    Ok(())
}

async fn start(value: &serde_json::Value) -> Result<Owned, Error> {
    use std::io::Write;
    use std::os::unix::fs::{DirBuilderExt, OpenOptionsExt};
    let temperature = temperature(value)?;
    probe().await?;
    let config = tempfile::Builder::new()
        .prefix("vela-night-")
        .tempdir_in(runtime::runtime_dir())
        .map_err(|_| "Private color configuration unavailable.")?;
    std::fs::DirBuilder::new()
        .mode(0o700)
        .create(config.path().join("hypr"))
        .map_err(|_| "Private color configuration unavailable.")?;
    std::fs::OpenOptions::new()
        .write(true)
        .create_new(true)
        .mode(0o600)
        .open(config.path().join("hypr/hyprsunset.conf"))
        .and_then(|mut f| f.write_all(b"max-gamma = 100\n"))
        .map_err(|_| "Private color configuration unavailable.")?;
    let child = Command::new("setpriv")
        .args([
            "--pdeathsig",
            "TERM",
            "hyprsunset",
            "--temperature",
            &temperature.to_string(),
            "--gamma",
            "100",
        ])
        .env("XDG_CONFIG_HOME", config.path())
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .spawn()
        .map_err(|_| "Night Light backend unavailable.")?;
    let mut owned = Owned {
        child,
        _config: config,
    };
    tokio::time::sleep(Duration::from_millis(300)).await;
    if owned
        .child
        .try_wait()
        .map_err(|_| "Night Light backend unavailable.")?
        .is_some()
    {
        return Err("Hyprsunset could not acquire color management.");
    }
    Ok(owned)
}
pub async fn run(out: Output, mut rx: mpsc::Receiver<Work>) {
    let mut owned: Option<Owned> = None;
    let mut active_id = 0;
    let Ok(mut exits) = tokio::signal::unix::signal(tokio::signal::unix::SignalKind::child())
    else {
        return;
    };
    loop {
        tokio::select! {
            work=rx.recv()=>{
                let Some(work)=work else {return;};
                owned.take();
                active_id=work.request.id;
                let result=if work.request.params["enabled"]==false {Ok(json!({"applied":false}))}
                    else if work.request.params["enabled"]!=true {Err("Invalid Night Light request.")}
                    else {match tokio::time::timeout_at(work.deadline,start(&work.request.params["temperature"])).await {
                        Ok(Ok(child))=>{owned=Some(child);Ok(json!({"applied":true}))},Ok(Err(e))=>Err(e),Err(_)=>Err("Night Light request timed out."),
                    }};
                let _=state(&out,"night_light",json!({"applied":owned.is_some(),"requestId":active_id,"error":result.as_ref().err().copied().unwrap_or("")})).await;
                work.completion.reply(result).await;
            },
            _=exits.recv(),if owned.is_some()=>{
                if owned.as_mut().is_some_and(|p|p.child.try_wait().ok().flatten().is_some()) {
                    owned.take();
                    let _=state(&out,"night_light",json!({"applied":false,"requestId":active_id,"error":"The owned color backend stopped. Retry from Display comfort."})).await;
                }
            }
        }
    }
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn bounded_temperature() {
        for value in [
            json!(2499),
            json!(6501),
            json!(4000.5),
            json!("4000"),
            json!(true),
        ] {
            assert!(temperature(&value).is_err());
        }
        assert_eq!(temperature(&json!(4000)).unwrap(), 4000);
    }
    #[test]
    fn drop_reaps_and_removes_configuration() {
        let config = tempfile::tempdir().unwrap();
        let path = config.path().to_owned();
        let child = Command::new("sleep").arg("30").spawn().unwrap();
        let pid = child.id();
        drop(Owned {
            child,
            _config: config,
        });
        assert!(!path.exists());
        assert!(!PathBuf::from(format!("/proc/{pid}")).exists());
    }
}
