//! Private wallpaper preference validation and atomic publication.
use crate::runtime::{self, Error};
use serde_json::{Map, Value, json};
use std::{
    io::{Read, Write},
    os::unix::fs::OpenOptionsExt,
    path::Path,
};
fn defaults() -> Value {
    json!({"version":1,"enabled":false,"displays":{"*":{"path":"","color":"#000000","mode":"fill"}}})
}
fn color(s: &str) -> bool {
    s.len() == 7 && s.starts_with('#') && s.as_bytes()[1..].iter().all(u8::is_ascii_hexdigit)
}
fn image(path: &str, check: bool) -> Result<(), Error> {
    if path.len() > 4096 || path.contains('\0') {
        return Err("Invalid image path.");
    }
    if path.is_empty() {
        return Ok(());
    }
    let path = Path::new(path);
    if !path.is_absolute() {
        return Err("Choose an absolute local image path.");
    }
    if check {
        let ext = path
            .extension()
            .unwrap_or_default()
            .to_string_lossy()
            .to_ascii_lowercase();
        if !["png", "jpg", "jpeg", "webp", "bmp", "avif"].contains(&ext.as_str()) {
            return Err("Choose a PNG, JPEG, WebP, BMP or AVIF image.");
        }
        let mut f = std::fs::OpenOptions::new()
            .read(true)
            .custom_flags(rustix::fs::OFlags::NONBLOCK.bits() as i32)
            .open(path)
            .map_err(|_| "Image is missing or larger than 100 MiB.")?;
        let meta = f
            .metadata()
            .map_err(|_| "Image is missing or larger than 100 MiB.")?;
        if !meta.is_file() || meta.len() > 100 * 1024 * 1024 {
            return Err("Image is missing or larger than 100 MiB.");
        }
        let mut b = [0];
        if f.read(&mut b).map_err(|_| "Image unavailable.")? == 0 {
            return Err("Image is empty.");
        }
    }
    Ok(())
}
fn validate(v: &Value) -> Result<Value, Error> {
    if v["version"] != 1 || !v["enabled"].is_boolean() {
        return Err("Unsupported wallpaper settings.");
    }
    let displays = v["displays"]
        .as_object()
        .filter(|d| d.contains_key("*") && d.len() <= 64)
        .ok_or("Wallpaper display settings are invalid.")?;
    let mut result = defaults();
    result["enabled"] = v["enabled"].clone();
    result["displays"] = json!({});
    for (name, item) in displays {
        if name.is_empty() || name.chars().count() > 256 || !item.is_object() {
            return Err("Invalid display name.");
        }
        let path = item["path"].as_str().ok_or("Invalid image path.")?;
        let c = item["color"]
            .as_str()
            .filter(|v| color(v))
            .ok_or("Use a color in #RRGGBB format.")?;
        let mode = item["mode"]
            .as_str()
            .filter(|s| ["fill", "fit", "stretch", "center"].contains(s))
            .ok_or("Unsupported wallpaper layout.")?;
        let kind = item.get("type").and_then(Value::as_str).unwrap_or("image");
        if !["image", "particles"].contains(&kind) {
            return Err("Unsupported wallpaper type.");
        }
        image(path, false)?;
        let mut entry = json!({"path":path,"color":c.to_ascii_lowercase(),"mode":mode});
        if kind == "particles" {
            entry["type"] = json!(kind);
        }
        if let Some(options) = item.get("particles") {
            if !options.is_object() {
                return Err("Invalid particle options.");
            }
            let mut normalized = json!({});
            for (key, allowed, default) in [
                (
                    "density",
                    &["sparse", "normal", "dense"][..],
                    Some("normal"),
                ),
                ("speed", &["slow", "normal", "fast"][..], Some("normal")),
                ("style", &["drift", "starry"][..], None),
                ("shape", &["circle", "square", "diamond"][..], None),
            ] {
                let selected = options
                    .get(key)
                    .map(|v| v.as_str().ok_or("Invalid particle options."))
                    .transpose()?
                    .or(default);
                if let Some(v) = selected {
                    if !allowed.contains(&v) {
                        return Err("Unsupported particle option.");
                    }
                    normalized[key] = json!(v);
                } else if options.get(key).is_some() {
                    return Err("Invalid particle options.");
                }
            }
            let c = options
                .get("color")
                .map(|v| v.as_str().ok_or("Invalid particle color."))
                .transpose()?
                .unwrap_or("cool");
            if !["cool", "white", "warm"].contains(&c) && !color(c) {
                return Err("Use a particle color in #RRGGBB format.");
            }
            normalized["color"] = json!(c.to_ascii_lowercase());
            entry["particles"] = normalized;
        }
        result["displays"][name] = entry;
    }
    Ok(result)
}
fn load(path: &Path) -> Result<Value, Error> {
    if std::fs::symlink_metadata(path).is_err_and(|e| e.kind() == std::io::ErrorKind::NotFound) {
        return Ok(defaults());
    }
    let bytes = runtime::read(path)?;
    if bytes.len() > 512 * 1024 {
        return Err("Wallpaper settings are too large.");
    }
    validate(&serde_json::from_slice::<Value>(&bytes).map_err(|_| "Invalid wallpaper settings.")?)
}

fn png_size(path: &Path) -> Option<[u32; 2]> {
    // Qt treats @Nx filenames as high-DPI assets. Leave their geometry to Qt.
    if path.file_stem()?.to_string_lossy().contains('@') {
        return None;
    }
    let mut file = std::fs::OpenOptions::new()
        .read(true)
        .custom_flags(rustix::fs::OFlags::NONBLOCK.bits() as i32)
        .open(path)
        .ok()?;
    if !file.metadata().ok()?.is_file() {
        return None;
    }
    let mut header = [0; 24];
    file.read_exact(&mut header).ok()?;
    if &header[..16] != b"\x89PNG\r\n\x1a\n\0\0\0\x0dIHDR" {
        return None;
    }
    let width = u32::from_be_bytes(header[16..20].try_into().ok()?);
    let height = u32::from_be_bytes(header[20..24].try_into().ok()?);
    (width > 0 && height > 0 && width <= i32::MAX as u32 && height <= i32::MAX as u32)
        .then_some([width, height])
}

fn response(settings: Value) -> Value {
    let mut sizes = Map::new();
    if let Some(displays) = settings["displays"].as_object() {
        for entry in displays.values() {
            if entry["mode"] == "center"
                && entry["type"] != "particles"
                && let Some(path) = entry["path"].as_str().filter(|path| !path.is_empty())
            {
                sizes
                    .entry(path)
                    .or_insert_with(|| json!(png_size(Path::new(path))));
            }
        }
    }
    json!({"settings": settings, "pngSizes": sizes})
}

pub fn request(request: Value) -> Result<Value, Error> {
    let path = runtime::config_home().join("vela/wallpaper.json");
    match request["action"].as_str() {
        Some("load") => Ok(response(load(&path)?)),
        Some("save") => {
            load(&path)?; // Refuse replacing corrupt stores, including dangling links.
            let v = validate(&request["settings"])?;
            let target = request.get("target").and_then(Value::as_str).unwrap_or("*");
            if v["enabled"] == true
                && let Some(entry) = v["displays"].get(target)
                && entry["type"] != "particles"
            {
                image(entry["path"].as_str().unwrap_or(""), true)?;
            }
            std::fs::create_dir_all(path.parent().unwrap())
                .map_err(|_| "Could not save wallpaper settings.")?;
            let mut file = tempfile::Builder::new()
                .prefix(".wallpaper-")
                .tempfile_in(path.parent().unwrap())
                .map_err(|_| "Could not save wallpaper settings.")?;
            serde_json::to_writer_pretty(&mut file, &v)
                .map_err(|_| "Could not save wallpaper settings.")?;
            file.write_all(b"\n")
                .and_then(|_| file.as_file().sync_all())
                .map_err(|_| "Could not save wallpaper settings.")?;
            file.persist(&path)
                .map_err(|_| "Could not save wallpaper settings.")?;
            Ok(response(v))
        }
        _ => Err("Unknown wallpaper action."),
    }
}
#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn response_probes_centered_pngs_without_persisting_dimensions() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("wallpaper.png");
        let header = b"\x89PNG\r\n\x1a\n\0\0\0\x0dIHDR\0\0\x1e\0\0\0\x10\xe0";
        std::fs::write(&path, header).unwrap();
        let mut settings = defaults();
        settings["displays"]["*"]["path"] = json!(path);
        let key = path.to_str().unwrap();
        assert!(response(settings.clone())["pngSizes"].get(key).is_none());
        settings["displays"]["*"]["mode"] = json!("center");
        let result = response(settings.clone());
        assert_eq!(result["pngSizes"][key], json!([7680, 4320]));
        assert_eq!(result["settings"], settings);
        std::fs::write(&path, b"not a PNG").unwrap();
        assert!(response(settings)["pngSizes"][key].is_null());
    }

    #[test]
    fn validation_and_corrupt_store() {
        let mut v = defaults();
        assert!(validate(&v).is_ok());
        v["displays"]["*"]["color"] = json!("red");
        assert!(validate(&v).is_err());
        let d = tempfile::tempdir().unwrap();
        let p = d.path().join("settings");
        std::fs::write(&p, b"broken").unwrap();
        assert!(load(&p).is_err());
    }
}
