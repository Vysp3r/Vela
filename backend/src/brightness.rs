//! Exact connector mapping and identity checks; hardware tools remain authoritative.
use crate::runtime::{self, Error};
use serde_json::{Value, json};
use sha2::{Digest, Sha256};
use std::path::{Path, PathBuf};
#[derive(Clone, Debug, PartialEq)]
struct Device {
    kind: &'static str,
    device: String,
    token: String,
    path: PathBuf,
    maximum: i64,
}
pub fn connector(name: &str, root: &Path) -> Option<PathBuf> {
    if name.is_empty()
        || name.len() > 80
        || !name
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || b == b'_' || b == b'-')
    {
        return None;
    }
    let mut matches = std::fs::read_dir(root)
        .ok()?
        .flatten()
        .filter(|p| {
            p.file_name().to_str().is_some_and(|s| {
                s.starts_with("card") && s.split_once('-').is_some_and(|(_, n)| n == name)
            })
        })
        .map(|p| p.path());
    let first = matches.next()?;
    if matches.next().is_some() {
        None
    } else {
        Some(first)
    }
}
fn number(path: &Path) -> Result<i64, Error> {
    String::from_utf8(runtime::read(path)?)
        .map_err(|_| "Invalid hardware value.")?
        .trim()
        .parse()
        .map_err(|_| "Invalid hardware value.")
}
fn bus_name(path: &Path) -> Option<String> {
    let name = path.file_name()?.to_str()?.strip_prefix("i2c-")?;
    if name.is_empty() || !name.bytes().all(|b| b.is_ascii_digit()) {
        None
    } else {
        Some(name.to_owned())
    }
}
fn device_at(
    name: &str,
    drm: &Path,
    backlights: &Path,
    backlight_tool: bool,
    ddc_tool: bool,
) -> Result<Device, Error> {
    let connector = connector(name, drm).ok_or("Output mapping is ambiguous or unavailable")?;
    if String::from_utf8_lossy(&runtime::read(&connector.join("status"))?).trim() != "connected" {
        return Err("Display disconnected");
    }
    let bytes = runtime::read(&connector.join("edid"))?;
    if bytes.len() < 128 {
        return Err("No monitor identity");
    }
    let token = Sha256::digest(bytes)
        .iter()
        .map(|b| format!("{b:02x}"))
        .collect();
    let resolved = connector
        .canonicalize()
        .map_err(|_| "Display disconnected")?;
    let backlights: Vec<_> = std::fs::read_dir(backlights)
        .into_iter()
        .flatten()
        .flatten()
        .filter(|p| {
            p.path()
                .canonicalize()
                .is_ok_and(|p| p.ancestors().skip(1).any(|a| a == resolved))
        })
        .collect();
    if backlights.len() == 1 && backlight_tool {
        let path = backlights[0].path();
        let maximum = number(&path.join("max_brightness"))?;
        return Ok(Device {
            kind: "backlight",
            device: backlights[0].file_name().to_string_lossy().into_owned(),
            token,
            path,
            maximum,
        });
    }
    if ddc_tool {
        let aux: Vec<_> = std::fs::read_dir(&connector)
            .map_err(|_| "Output unavailable")?
            .flatten()
            .map(|p| p.path())
            .filter(|p| {
                bus_name(p).is_some()
                    && p.canonicalize()
                        .is_ok_and(|p| p.ancestors().skip(1).any(|a| a == resolved))
            })
            .collect();
        if aux.len() > 1 {
            return Err("Multiple connector I2C buses; refusing an ambiguous target");
        }
        let path = aux
            .first()
            .cloned()
            .unwrap_or_else(|| connector.join("ddc"));
        if let Some(device) = path.canonicalize().ok().and_then(|p| bus_name(&p)) {
            return Ok(Device {
                kind: "ddc",
                device,
                token,
                path: PathBuf::new(),
                maximum: 0,
            });
        }
    }
    Err("No unambiguous hardware brightness backend")
}
fn device(name: &str) -> Result<Device, Error> {
    device_at(
        name,
        Path::new("/sys/class/drm"),
        Path::new("/sys/class/backlight"),
        runtime::installed("brightnessctl"),
        runtime::installed("ddcutil"),
    )
}
fn parse_ddc(text: &str) -> Result<(i64, i64), Error> {
    let words: Vec<_> = text.split_whitespace().collect();
    for part in words.windows(5) {
        if part[..3] == ["VCP", "10", "C"] {
            return Ok((
                part[3]
                    .parse()
                    .map_err(|_| "Brightness read not supported")?,
                part[4]
                    .parse()
                    .map_err(|_| "Brightness read not supported")?,
            ));
        }
    }
    Err("Brightness read not supported")
}
fn values(current: i64, maximum: i64) -> Result<Value, Error> {
    if maximum <= 0 || current < 0 {
        return Err("Invalid hardware range");
    }
    Ok(
        json!({"current":current,"maximum":maximum,"percent":(current as f64*100.0/maximum as f64).round_ties_even() as i64}),
    )
}
async fn read(device: &Device) -> Result<Value, Error> {
    let (current, maximum) = if device.kind == "backlight" {
        (number(&device.path.join("brightness"))?, device.maximum)
    } else {
        let bus = PathBuf::from(format!("/dev/i2c-{}", device.device));
        if !bus.exists() {
            return Err("I2C device missing; the i2c-dev kernel interface may need configuration");
        }
        if rustix::fs::access(
            &bus,
            rustix::fs::Access::READ_OK | rustix::fs::Access::WRITE_OK,
        )
        .is_err()
        {
            return Err("DDC/CI device permissions unavailable; check active-session udev access");
        }
        parse_ddc(
            &runtime::command(
                "ddcutil",
                &[
                    "--noconfig",
                    "--bus",
                    &device.device,
                    "--terse",
                    "getvcp",
                    "10",
                ],
                8,
            )
            .await?,
        )?
    };
    values(current, maximum)
}
async fn snapshot() -> Result<Value, Error> {
    let monitors: Value =
        serde_json::from_str(&runtime::command("hyprctl", &["-j", "monitors", "all"], 5).await?)
            .map_err(|_| "Invalid display response.")?;
    let mut rows = vec![];
    for monitor in monitors
        .as_array()
        .ok_or("Invalid display response.")?
        .iter()
        .take(32)
    {
        let name = monitor["name"].as_str().ok_or("Invalid output.")?;
        let mut row = json!({"name":name,"label":monitor["model"].as_str().filter(|v|!v.is_empty()).unwrap_or(name),"available":false});
        let result = async {
            let dev = device(name)?;
            let value = read(&dev).await?;
            Ok::<_, Error>((dev, value))
        }
        .await;
        match result {
            Ok((dev, value)) => {
                row.as_object_mut()
                    .unwrap()
                    .extend(value.as_object().unwrap().clone());
                row["available"] = json!(true);
                row["token"] = json!(dev.token);
                row["backend"] = json!(dev.kind);
            }
            Err(error) => row["detail"] = json!(error),
        }
        rows.push(row);
    }
    Ok(json!({"outputs":rows}))
}
async fn write(request: &Value) -> Result<Value, Error> {
    let name = request["name"].as_str().ok_or("Invalid output.")?;
    let percent = request["percent"]
        .as_i64()
        .filter(|p| (0..=100).contains(p))
        .ok_or("Invalid brightness")?;
    let dev = device(name)?;
    if request["token"].as_str() != Some(&dev.token) {
        return Err("Display changed; refresh before adjusting");
    }
    let current = read(&dev).await?;
    let value = (percent as f64 * current["maximum"].as_i64().ok_or("Invalid range")? as f64
        / 100.0)
        .round_ties_even() as i64;
    // A slow DDC read can straddle hotplug: validate mapping as well as EDID again.
    if device(name)? != dev {
        return Err("Display changed; refresh before adjusting");
    }
    if dev.kind == "backlight" {
        runtime::command(
            "brightnessctl",
            &["--device", &dev.device, "set", &value.to_string()],
            5,
        )
        .await?;
    } else {
        runtime::command(
            "ddcutil",
            &[
                "--noconfig",
                "--bus",
                &dev.device,
                "setvcp",
                "10",
                &value.to_string(),
            ],
            8,
        )
        .await?;
    }
    let mut confirmed = read(&dev).await?;
    if device(name)? != dev || (confirmed["current"].as_i64().unwrap_or(-1000) - value).abs() > 1 {
        return Err("Display did not confirm brightness");
    }
    confirmed["name"] = json!(name);
    Ok(confirmed)
}
pub async fn request(value: Value) -> Result<Value, Error> {
    match value["action"].as_str() {
        Some("read") => snapshot().await,
        Some("write") => write(&value).await,
        _ => Err("Invalid brightness request."),
    }
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn ambiguity() {
        let dir = tempfile::tempdir().unwrap();
        std::fs::create_dir(dir.path().join("card0-DP-1")).unwrap();
        assert!(connector("DP-1", dir.path()).is_some());
        std::fs::create_dir(dir.path().join("card1-DP-1")).unwrap();
        assert!(connector("DP-1", dir.path()).is_none());
        assert!(connector("../x", dir.path()).is_none());
    }
    #[test]
    fn ranges() {
        assert!(values(1, 0).is_err());
        assert_eq!(values(1, 8).unwrap()["percent"], 12);
        assert_eq!(parse_ddc("VCP 10 C 50 100").unwrap(), (50, 100));
        assert!(parse_ddc("VCP 10 ERR").is_err());
    }
    #[test]
    fn exact_aux_mapping_and_hotplug_identity() {
        use std::os::unix::fs::symlink;
        let root = tempfile::tempdir().unwrap();
        let drm = root.path().join("drm");
        std::fs::create_dir(&drm).unwrap();
        let panel = drm.join("card1-DP-2");
        std::fs::create_dir(&panel).unwrap();
        std::fs::write(panel.join("status"), "connected").unwrap();
        std::fs::write(panel.join("edid"), [0u8; 128]).unwrap();
        let legacy = root.path().join("i2c-4");
        std::fs::create_dir(&legacy).unwrap();
        symlink(&legacy, panel.join("ddc")).unwrap();
        let read = || device_at("DP-2", &drm, &root.path().join("backlight"), false, true);
        let first = read().unwrap();
        assert_eq!(first.device, "4");
        std::fs::create_dir(panel.join("i2c-9")).unwrap();
        let aux = read().unwrap();
        assert_eq!(aux.device, "9");
        assert_ne!(first, aux);
        std::fs::write(panel.join("edid"), [1u8; 128]).unwrap();
        assert_ne!(aux.token, read().unwrap().token);
        std::fs::create_dir(panel.join("i2c-10")).unwrap();
        assert!(read().is_err());
        std::fs::write(panel.join("status"), "disconnected").unwrap();
        assert!(read().is_err());
    }
    #[test]
    fn backlight_requires_exact_ancestry() {
        use std::os::unix::fs::symlink;
        let root = tempfile::tempdir().unwrap();
        let drm = root.path().join("drm");
        std::fs::create_dir(&drm).unwrap();
        let panel = drm.join("card0-eDP-1");
        std::fs::create_dir(&panel).unwrap();
        std::fs::write(panel.join("status"), "connected").unwrap();
        std::fs::write(panel.join("edid"), [0u8; 128]).unwrap();
        let lights = root.path().join("lights");
        std::fs::create_dir(&lights).unwrap();
        let unrelated = root.path().join("unrelated");
        std::fs::create_dir(&unrelated).unwrap();
        symlink(&unrelated, lights.join("panel")).unwrap();
        assert!(device_at("eDP-1", &drm, &lights, true, false).is_err());
        std::fs::remove_file(lights.join("panel")).unwrap();
        let actual = panel.join("backlight");
        std::fs::create_dir(&actual).unwrap();
        std::fs::write(actual.join("max_brightness"), "100").unwrap();
        symlink(&actual, lights.join("panel")).unwrap();
        assert_eq!(
            device_at("eDP-1", &drm, &lights, true, false).unwrap().kind,
            "backlight"
        );
    }
}
