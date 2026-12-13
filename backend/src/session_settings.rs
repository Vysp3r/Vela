//! Persist Vela-owned lock and sleep policy with compatible revision and backup files.
use crate::{
    idle,
    runtime::{self, Error},
};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use std::path::{Path, PathBuf};

const HEADER: &str = "# Vela owned idle policy v1\n";
const DELAYS: [u32; 7] = [0, 60, 300, 600, 900, 1800, 3600];
const STORAGE: Error = "Session settings could not be read or saved.";
pub const MAX_SIZE: usize = 32768;
pub const EDITED: Error = "The idle policy was edited outside Vela. Review it manually.";

#[derive(Clone, Debug, Deserialize, Serialize)]
#[serde(default, rename_all = "camelCase")]
pub struct Policy {
    lock_seconds: u32,
    suspend_seconds: u32,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub extra_config: Option<String>,
}
impl Default for Policy {
    fn default() -> Self {
        Self {
            lock_seconds: 300,
            suspend_seconds: 0,
            extra_config: None,
        }
    }
}

impl Policy {
    fn parse(data: Value) -> Result<Self, Error> {
        let policy: Self =
            serde_json::from_value(data).map_err(|_| "Choose a supported idle delay.")?;
        if !DELAYS.contains(&policy.lock_seconds) || !DELAYS.contains(&policy.suspend_seconds) {
            return Err("Choose a supported idle delay.");
        }
        if policy.suspend_seconds != 0
            && (policy.lock_seconds == 0 || policy.suspend_seconds <= policy.lock_seconds)
        {
            return Err("Automatic suspend must occur after automatic locking.");
        }
        if policy.extra_config.as_deref().is_some_and(|path| {
            !path.starts_with('/')
                || path.len() > 1024
                || path.trim() != path
                || path.contains(['\0', '\n', '\r', '#', '$', '*', '?', '[', ']'])
        }) {
            return Err(
                "Choose an absolute path without source expansion for additional idle rules.",
            );
        }
        Ok(policy)
    }

    pub fn render(&self) -> String {
        // Keep byte-for-byte compatibility with version 1 files and their revision IDs.
        let extra = self
            .extra_config
            .as_ref()
            .map(|path| format!("\"extraConfig\": {}, ", python_json_string(path)))
            .unwrap_or_default();
        let mut text = format!(
            "{HEADER}# {{{extra}\"lockSeconds\": {}, \"suspendSeconds\": {}}}\n",
            self.lock_seconds, self.suspend_seconds
        );
        text.push_str("general {\n    lock_cmd = pidof hyprlock || hyprlock\n    before_sleep_cmd = loginctl lock-session\n    inhibit_sleep = 3\n    ignore_dbus_inhibit = false\n    ignore_systemd_inhibit = false\n}\n");
        for (delay, command) in [
            (self.lock_seconds, "loginctl lock-session"),
            (self.suspend_seconds, "systemctl suspend"),
        ] {
            if delay > 0 {
                text.push_str(&format!(
                    "listener {{\n    timeout = {delay}\n    on-timeout = {command}\n}}\n"
                ));
            }
        }
        if let Some(path) = &self.extra_config {
            text.push_str(&format!("source = {path}\n"));
        }
        text
    }
}

fn python_json_string(value: &str) -> String {
    let mut result = String::new();
    for character in serde_json::to_string(value)
        .expect("string is serializable")
        .chars()
    {
        if character.is_ascii() && character != '\u{7f}' {
            result.push(character);
        } else {
            for unit in character.encode_utf16(&mut [0; 2]) {
                result.push_str(&format!("\\u{unit:04x}"));
            }
        }
    }
    result
}

pub fn location() -> PathBuf {
    runtime::config_home().join("vela/idle.conf")
}

pub fn read_text(path: &Path) -> Result<Option<String>, Error> {
    runtime::read_optional(path, MAX_SIZE)
        .map_err(|_| STORAGE)?
        .map(|bytes| String::from_utf8(bytes).map_err(|_| STORAGE))
        .transpose()
}

pub fn read_owned(path: &Path) -> Result<Option<(String, Policy)>, Error> {
    let Some(text) = read_text(path)? else {
        return Ok(None);
    };
    let policy = text
        .strip_prefix(HEADER)
        .and_then(|body| body.lines().next())
        .and_then(|line| line.strip_prefix("# "))
        .and_then(|line| serde_json::from_str(line).ok())
        .and_then(|json| Policy::parse(json).ok())
        .filter(|policy| text == policy.render())
        .ok_or(EDITED)?;
    Ok(Some((text, policy)))
}

pub fn revision(policy: Option<&(String, Policy)>) -> String {
    runtime::sha256(policy.map(|(text, _)| text.as_bytes()).unwrap_or_default())
}

pub fn save(path: &Path, bytes: &[u8]) -> Result<(), Error> {
    runtime::atomic_file(path, bytes).map_err(|_| STORAGE)
}

pub async fn request(request: Value) -> Result<Value, Error> {
    if !request.is_object() {
        return Err("Invalid session request.");
    }
    let action = request.get("action").map_or(Some("status"), Value::as_str);
    let policy = || Policy::parse(request.get("policy").cloned().unwrap_or_else(|| json!({})));
    if action == Some("preview") {
        return Ok(json!({"preview": policy()?.render()}));
    }
    if !matches!(action, Some("status" | "reconcile" | "save" | "restore")) {
        return Err("Unsupported session settings action.");
    }
    let path = location();
    let lock = if action == Some("status") {
        None
    } else {
        Some(runtime::open_lock(&path.with_extension("lock")).map_err(|_| STORAGE)?)
    };
    if let Some(lock) = &lock {
        runtime::lock_async(lock, 35)
            .await
            .map_err(|_| "Session settings are busy.")?;
    }
    let backup_path = path.with_extension("previous");
    let mut saved = read_owned(&path)?;
    let mut backup = read_owned(&backup_path)?;
    let editing = matches!(action, Some("save" | "restore"));
    if editing {
        if request["revision"] != revision(saved.as_ref()) {
            return Err("The policy changed. Refresh and review before saving.");
        }
        let mut edited = if action == Some("restore") {
            backup
                .as_ref()
                .map(|(_, policy)| policy.clone())
                .ok_or("No earlier Vela policy is available.")?
        } else {
            policy()?
        };
        if let Some(extra) = saved
            .as_ref()
            .and_then(|(_, policy)| policy.extra_config.clone())
        {
            edited.extra_config = Some(extra);
        }
        let text = edited.render();
        if let Some(current) = &saved
            && current.0 != text
        {
            save(&backup_path, current.0.as_bytes())?;
            backup = saved.clone();
        }
        save(&path, text.as_bytes())?;
        saved = Some((text, edited));
    }

    let mut rev = revision(saved.as_ref());
    let mut activation = idle::observe(&path, &rev);
    if action == Some("reconcile") || (editing && request["activate"] == true) {
        match activation.state {
            "external" => activation = idle::connect(&path, &rev).await,
            "pending" => activation = idle::activate(&path, &rev).await,
            _ => {}
        }
        saved = read_owned(&path)?;
        backup = read_owned(&backup_path)?;
        rev = revision(saved.as_ref());
    }
    let exists = saved.is_some();
    let (preview, policy) = saved.unwrap_or_else(|| {
        let policy = Policy::default();
        (policy.render(), policy)
    });
    let mut result = json!({"policy":policy,"path":path,"exists":exists,
        "integration":activation.message,"activation":activation,"revision":rev,
        "preview":preview,"canRestore":backup.is_some()});
    if matches!(action, Some("status" | "reconcile")) {
        result["hypridleAvailable"] = json!(runtime::installed("hypridle"));
        result["hyprlockAvailable"] = json!(runtime::installed("hyprlock"));
    }
    Ok(result)
}
