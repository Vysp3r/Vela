//! Claim the one-time welcome using the same state and lock as guided setup.
use crate::runtime::{self, Error};
use serde_json::{Value, json};
use std::path::Path;

const STATE_LIMIT: usize = 262144;
const UNAVAILABLE: Error =
    "Welcome check unavailable. Check setup storage permissions and try again.";

pub async fn check() -> Result<bool, Error> {
    if rustix::process::getuid().is_root() {
        return Err("Run Vela setup as your normal user.");
    }
    let directory = crate::setup::state_dir();
    claim(&directory).await
}

// Earlier versions used either a boolean or a login marker for shown state.
fn recorded(value: &Value) -> bool {
    match value {
        Value::Null => false,
        Value::Bool(value) => *value,
        Value::Number(value) => value.as_f64().is_none_or(|n| n != 0.0),
        Value::String(value) => !value.is_empty(),
        Value::Array(value) => !value.is_empty(),
        Value::Object(value) => !value.is_empty(),
    }
}

async fn claim(directory: &Path) -> Result<bool, Error> {
    let lock = runtime::open_lock(&directory.join("setup.lock")).map_err(|_| UNAVAILABLE)?;
    runtime::lock_async(&lock, 5)
        .await
        .map_err(|_| UNAVAILABLE)?;
    let state_path = directory.join("state.json");
    let mut state: Value =
        match runtime::read_optional(&state_path, STATE_LIMIT).map_err(|_| UNAVAILABLE)? {
            Some(bytes) => serde_json::from_slice(&bytes).map_err(|_| UNAVAILABLE)?,
            None => json!({"version":1,"steps":{},"reviewed":false}),
        };
    if !state.is_object() {
        return Err(UNAVAILABLE);
    }
    if recorded(&state["welcomeShown"]) || recorded(&state["prompted"]) {
        return Ok(false);
    }
    let reviewed = state.get("reviewed").ok_or(UNAVAILABLE)?;
    if recorded(reviewed) || recorded(state.get("steps").ok_or(UNAVAILABLE)?) {
        return Ok(false);
    }
    state["welcomeShown"] = json!(true);
    let mut bytes = serde_json::to_vec_pretty(&state).map_err(|_| UNAVAILABLE)?;
    bytes.push(b'\n');
    runtime::atomic_file(&state_path, &bytes).map_err(|_| UNAVAILABLE)?;
    Ok(true)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[tokio::test]
    async fn simultaneous_launches_claim_only_once() {
        let directory = tempfile::tempdir().unwrap();
        let (first, second) = tokio::join!(claim(directory.path()), claim(directory.path()));
        assert_ne!(first.unwrap(), second.unwrap());
        let state: Value =
            serde_json::from_slice(&std::fs::read(directory.path().join("state.json")).unwrap())
                .unwrap();
        assert_eq!(
            state,
            json!({"version":1,"steps":{},"reviewed":false,"welcomeShown":true})
        );
    }

    #[tokio::test]
    async fn preserves_legacy_history_and_invalid_state() {
        let directory = tempfile::tempdir().unwrap();
        let path = directory.path().join("state.json");
        for existing in [
            r#"{"version":1,"steps":{},"reviewed":false,"prompted":"previous-login"}"#,
            r#"{"version":1,"steps":{},"reviewed":true}"#,
            r#"{"version":1,"steps":{"bindings":"applied"},"reviewed":false}"#,
            r#"{"version":1,"steps":{},"reviewed":false,"welcomeShown":true}"#,
        ] {
            std::fs::write(&path, existing).unwrap();
            assert!(!claim(directory.path()).await.unwrap());
            assert_eq!(std::fs::read_to_string(&path).unwrap(), existing);
        }
        std::fs::write(&path, "bad json").unwrap();
        assert!(claim(directory.path()).await.is_err());
        assert_eq!(std::fs::read_to_string(&path).unwrap(), "bad json");
    }
}
