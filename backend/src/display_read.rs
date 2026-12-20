//! Read-only snapshots. Transaction writes/apply/rollback stay in their independent workers.
use crate::runtime::{self, Error};
use serde_json::{Value, json};
use std::{
    collections::BTreeMap,
    os::fd::{AsFd, BorrowedFd},
    path::Path,
};
struct Card(std::fs::File);
impl AsFd for Card {
    fn as_fd(&self) -> BorrowedFd<'_> {
        self.0.as_fd()
    }
}
impl drm::Device for Card {}
impl drm::control::Device for Card {}
fn drm_properties(connector: &Path) -> Option<Value> {
    use drm::control::Device;
    let card = connector.file_name()?.to_str()?.split_once('-')?.0;
    let card = Card(std::fs::File::open(Path::new("/dev/dri").join(card)).ok()?);
    let id = std::fs::read_to_string(connector.join("connector_id"))
        .ok()?
        .trim()
        .parse::<u32>()
        .ok()?;
    let handle: drm::control::connector::Handle = std::num::NonZeroU32::new(id)?.into();
    let props = card.get_properties(handle).ok()?;
    let mut result = json!({});
    for (handle, value) in props.iter() {
        let prop = card.get_property(*handle).ok()?;
        result[prop.name().to_str().ok()?] = json!(value);
    }
    if let Ok(info) = card.get_connector(handle, false) {
        for mode in info.modes() {
            if mode
                .mode_type()
                .contains(drm::control::ModeTypeFlags::PREFERRED)
            {
                let (w, h) = mode.size();
                if w > 0 && h > 0 {
                    result["preferredResolution"] = json!(format!("{w}x{h}"));
                    break;
                }
            }
        }
    }
    Some(result)
}
fn edid(bytes: &[u8]) -> Option<(bool, bool)> {
    if bytes.len() < 128 || bytes[..8] != [0, 255, 255, 255, 255, 255, 255, 0] {
        return None;
    }
    let size = (bytes[126] as usize + 1) * 128;
    if bytes.len() < size
        || bytes[..size]
            .as_chunks::<128>()
            .0
            .iter()
            .any(|b| b.iter().map(|v| *v as u32).sum::<u32>() % 256 != 0)
    {
        return None;
    }
    if bytes[18] != 1 {
        return None;
    }
    let mut hdr = false;
    let mut wide = false;
    for ext in bytes[128..size].as_chunks::<128>().0 {
        // CTA-861 revision 3+ puts data blocks before the detailed timings.
        if ext[0] != 0x02 || ext[1] < 3 || ext[2] == 0 {
            continue;
        }
        let mut blocks = ext[..127].get(4..usize::from(ext[2]))?;
        while let Some((&header, rest)) = blocks.split_first() {
            let (payload, next) = rest.split_at_checked(usize::from(header & 0x1f))?;
            blocks = next;
            if header >> 5 != 7 {
                continue;
            }
            match payload {
                // Colorimetry: BT.2020 RGB, independent of YCC support.
                [0x05, colors, _, ..] => wide |= colors & 0x80 != 0,
                // HDR Static Metadata: both PQ and descriptor type 1.
                [0x06, eotfs, types, ..] => hdr |= eotfs & 4 != 0 && types & 1 != 0,
                [] | [0x05 | 0x06, ..] => return None,
                _ => {}
            }
        }
    }
    Some((hdr, wide))
}
fn capabilities(name: &str) -> Value {
    let mut result = json!({"vrr":null,"hdr":null,"wideColor":null});
    let matches: Vec<_> = std::fs::read_dir("/sys/class/drm")
        .into_iter()
        .flatten()
        .flatten()
        .map(|p| p.path())
        .filter(|p| {
            p.file_name().and_then(|s| s.to_str()).is_some_and(|s| {
                s.starts_with("card") && s.split_once('-').is_some_and(|(_, n)| n == name)
            }) && std::fs::read_to_string(p.join("status")).is_ok_and(|s| s.trim() == "connected")
        })
        .collect();
    if matches.len() != 1 {
        return result;
    }
    let connector = &matches[0];
    let props = drm_properties(connector);
    if let Some(props) = &props {
        if let Some(v) = props["vrr_capable"].as_u64() {
            result["vrr"] = json!(v != 0);
        }
        if !props["preferredResolution"].is_null() {
            result["preferredResolution"] = props["preferredResolution"].clone();
        }
    }
    if let Some((hdr, wide)) = runtime::read(&connector.join("edid"))
        .ok()
        .and_then(|b| edid(&b))
    {
        result["wideColor"] = json!(wide);
        result["hdr"] = if !hdr {
            json!(false)
        } else {
            props
                .as_ref()
                .map(|p| json!(p.get("HDR_OUTPUT_METADATA").is_some()))
                .unwrap_or(Value::Null)
        };
    }
    result
}
pub(crate) fn mode(value: &str) -> Option<(&str, f64)> {
    let (resolution, refresh) = value.split_once('@')?;
    let (w, h) = resolution.split_once('x')?;
    if w.starts_with('0')
        || h.starts_with('0')
        || w.is_empty()
        || h.is_empty()
        || !w.bytes().chain(h.bytes()).all(|b| b.is_ascii_digit())
        || refresh.is_empty()
        || !refresh.bytes().all(|b| b.is_ascii_digit() || b == b'.')
    {
        return None;
    }
    Some((resolution, refresh.parse().ok()?))
}
fn outputs(monitors: &Value, last: &Value, detect: impl Fn(&str) -> Value) -> Result<Value, Error> {
    let mut known = BTreeMap::new();
    if last["done"] == true
        && let Some(rows) = last[if last["kept"] == true {
            "target"
        } else {
            "before"
        }]
        .as_array()
    {
        for row in rows {
            if let Some(name) = row["name"].as_str() {
                known.insert(name, row);
            }
        }
    }
    let mut rows = vec![];
    let monitors = monitors
        .as_array()
        .filter(|m| m.len() <= 32)
        .ok_or("Invalid monitor inventory.")?;
    for m in monitors {
        let name = m["name"].as_str().ok_or("Invalid monitor.")?;
        let caps = detect(name);
        let mut modes: Vec<String> = vec![];
        for v in m["availableModes"]
            .as_array()
            .into_iter()
            .flatten()
            .filter_map(Value::as_str)
        {
            let v = v.strip_suffix("Hz").unwrap_or(v);
            if mode(v).is_some() && !modes.iter().any(|m| m == v) {
                modes.push(v.to_owned());
            }
        }
        let resolution = format!("{}x{}", m["width"], m["height"]);
        let refresh = m["refreshRate"].as_f64().ok_or("Invalid monitor rate.")?;
        let selected = modes
            .iter()
            .filter(|s| mode(s).is_some_and(|(r, _)| r == resolution))
            .min_by(|a, b| {
                (mode(a).unwrap().1 - refresh)
                    .abs()
                    .total_cmp(&(mode(b).unwrap().1 - refresh).abs())
            })
            .cloned()
            .unwrap_or_else(|| {
                if m["disabled"] == true && !modes.is_empty() {
                    modes[0].clone()
                } else {
                    format!("{resolution}@{refresh:.2}")
                }
            });
        let resolved = m["colorManagementPreset"].as_str().unwrap_or("srgb");
        let depth = if m["currentFormat"]
            .as_str()
            .unwrap_or("")
            .contains("2101010")
        {
            10
        } else {
            8
        };
        let automatic = if depth == 10 && caps["wideColor"] == true {
            "wide"
        } else {
            "srgb"
        };
        let previous = known.get(name).copied().unwrap_or(&Value::Null);
        let color = if previous["cm"] == "auto" && resolved == automatic {
            "auto"
        } else {
            resolved
        };
        let mut colors = vec!["srgb", "auto"];
        if caps["wideColor"] == true {
            colors.extend(["wide", "edid"]);
        }
        if caps["hdr"] == true {
            colors.extend(["hdr", "hdredid"]);
        }
        rows.push(json!({"name":name,"description":m["description"].as_str().unwrap_or(name),"model":m["model"].as_str().unwrap_or(""),"enabled":m["disabled"]!=true,"mode":selected,"modes":modes,"x":if m["disabled"]==true{json!(0)}else{m["x"].clone()},"y":if m["disabled"]==true{json!(0)}else{m["y"].clone()},"scale":m["scale"],"transform":m.get("transform").unwrap_or(&json!(0)),"cm":color,"resolvedColorMode":resolved,"bitdepth":depth,"vrr":previous["vrr"].as_i64().unwrap_or(-1),"vrrActive":m["vrr"].as_bool().unwrap_or_else(||m["vrr"].as_u64().unwrap_or(0)!=0),"mirror":m["mirrorOf"].as_str().unwrap_or("none"),"capabilities":caps,"recommendations":{"colorMode":"auto","resolution":caps["preferredResolution"],"vrr":if caps["vrr"]==true{2}else{0}},"supportedVrrModes":if caps["vrr"]==true{vec![-1,0,1,2,3]}else{vec![-1,0]},"supportedColorModes":colors}));
    }
    Ok(json!(rows))
}
pub async fn monitors() -> Result<Value, Error> {
    serde_json::from_str(&runtime::command("hyprctl", &["monitors", "all", "-j"], 12).await?)
        .map_err(|_| "Invalid monitor response.")
}

pub async fn snapshot() -> Result<Value, Error> {
    let monitors = monitors().await?;
    let last = crate::display_settings::transaction()?.unwrap_or_else(|| json!({}));
    // Kept output policies survive compositor sessions. Runtime transactions
    // still win for rollback snapshots within the current session.
    let last_outputs = if last["done"] == true {
        last.clone()
    } else {
        let saved = runtime::read(&runtime::config_home().join("vela/display-settings.lua"))
            .ok()
            .and_then(|bytes| String::from_utf8(bytes).ok())
            .and_then(|text| text.lines().next()?.strip_prefix("-- ").map(str::to_owned))
            .and_then(|text| serde_json::from_str::<Value>(&text).ok())
            .unwrap_or_else(|| json!([]));
        json!({"done":true,"kept":true,"target":saved})
    };
    // DRM ioctls run in the backend's single bounded blocking slot.
    static DRM_SLOT: std::sync::OnceLock<std::sync::Arc<tokio::sync::Semaphore>> =
        std::sync::OnceLock::new();
    let permit = DRM_SLOT
        .get_or_init(|| std::sync::Arc::new(tokio::sync::Semaphore::new(1)))
        .clone()
        .acquire_owned()
        .await
        .map_err(|_| "Display discovery unavailable.")?;
    let outputs = tokio::task::spawn_blocking(move || {
        let _permit = permit;
        outputs(&monitors, &last_outputs, capabilities)
    })
    .await
    .map_err(|_| "Display discovery unavailable.")??;
    let pending = last.as_object().is_some_and(|o| !o.is_empty()) && last["done"] != true;
    let now = rustix::time::clock_gettime(rustix::time::ClockId::Monotonic);
    let remaining =
        (last["deadline"].as_f64().unwrap_or(0.0) - now.tv_sec as f64 - now.tv_nsec as f64 / 1e9)
            .max(0.0) as i64;
    Ok(
        json!({"outputs":outputs,"settingsPending":pending,"settingsToken":if pending{last["token"].as_str().unwrap_or("")}else{""},"settingsRemaining":if pending{remaining}else{0},"mode":"Displays"}),
    )
}
#[cfg(test)]
mod tests {
    use super::*;
    fn checksum(block: &mut [u8]) {
        block[127] = 0u8.wrapping_sub(block[..127].iter().copied().fold(0, u8::wrapping_add));
    }
    fn monitor(collections: &[&[u8]]) -> Vec<u8> {
        let mut bytes = vec![0; 128];
        bytes[..8].copy_from_slice(&[0, 255, 255, 255, 255, 255, 255, 0]);
        bytes[18] = 1;
        bytes[19] = 4;
        bytes[126] = collections.len() as u8;
        checksum(&mut bytes);
        for data in collections {
            let mut ext = [0; 128];
            ext[..4].copy_from_slice(&[2, 3, 4 + data.len() as u8, 0]);
            ext[4..4 + data.len()].copy_from_slice(data);
            checksum(&mut ext);
            bytes.extend(ext);
        }
        bytes
    }
    #[test]
    fn cta_capabilities() {
        assert_eq!(edid(&monitor(&[])), Some((false, false)));
        let pq = [0xe4, 6, 5, 1, 90];
        let rgb = [0xe3, 5, 0x80, 0];
        assert_eq!(edid(&monitor(&[&pq, &rgb])), Some((true, true)));
        assert_eq!(edid(&monitor(&[&pq])), Some((true, false)));
        assert_eq!(edid(&monitor(&[&rgb])), Some((false, true)));
        let other = [
            0x63, 6, 4, 1, 0xe3, 5, 0x60, 0, 0xe3, 6, 4, 0, 0xe3, 6, 8, 1,
        ];
        assert_eq!(edid(&monitor(&[&other])), Some((false, false)));
    }
    #[test]
    fn invalid_cta_is_unknown() {
        assert_eq!(edid(&monitor(&[&[0xe3, 6, 4]])), None);
        assert_eq!(edid(&monitor(&[&[0xe2, 5, 0x80]])), None);
        let mut bytes = monitor(&[&[0xe3, 6, 4, 1]]);
        assert_eq!(edid(&bytes[..255]), None);
        for offset in [3, 128, 255] {
            bytes[130] = offset;
            checksum(&mut bytes[128..]);
            assert_eq!(edid(&bytes), None);
        }
        bytes[130] = 4;
        checksum(&mut bytes[128..]);
        assert_eq!(edid(&bytes), Some((false, false)));
        bytes[130] = 8;
        assert_eq!(edid(&bytes), None);
    }
    #[test]
    fn invalid_edid() {
        assert!(edid(&[0; 128]).is_none());
        let mut b = [0u8; 128];
        b[..8].copy_from_slice(&[0, 255, 255, 255, 255, 255, 255, 0]);
        assert!(edid(&b).is_none());
    }
    #[test]
    fn modes() {
        assert!(mode("0x100@60").is_none());
        assert!(mode("1920x1080@NaN").is_none());
        assert!(mode("1920x1080@60.00").is_some());
    }
    #[test]
    fn snapshot_policy() {
        let m = json!([{"name":"DP-1","width":1920,"height":1080,"refreshRate":59.95,"disabled":false,"x":0,"y":0,"scale":1,"availableModes":["1920x1080@60.00Hz","1920x1080@59.94Hz"],"currentFormat":"XRGB2101010","colorManagementPreset":"wide"}]);
        let last = json!({"done":true,"kept":true,"target":[{"name":"DP-1","cm":"auto","vrr":2}]});
        let r = outputs(
            &m,
            &last,
            |_| json!({"hdr":null,"wideColor":true,"vrr":true}),
        )
        .unwrap();
        assert_eq!(r[0]["cm"], "auto");
        assert_eq!(r[0]["mode"], "1920x1080@59.94");
        assert_eq!(
            r[0]["supportedColorModes"],
            json!(["srgb", "auto", "wide", "edid"])
        );
    }
}
