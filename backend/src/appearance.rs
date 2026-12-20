//! Publish the shell's resolved preference without changing toolkit themes.
use gio::prelude::*;
use serde::Deserialize;
use serde_json::{Value, json};

const SCHEMA: &str = "org.gnome.desktop.interface";
const KEY: &str = "color-scheme";

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Parameters {
    light: bool,
}

pub(crate) fn interface_settings(
    backend: Option<&gio::SettingsBackend>,
    keys: &[&str],
) -> Result<gio::Settings, &'static str> {
    // GSettings requires a fixed path with new_full(..., None) and string
    // accessors require string keys. Check before entering the native API.
    let schema = gio::SettingsSchemaSource::default()
        .and_then(|source| source.lookup(SCHEMA, true))
        .filter(|schema| {
            schema.path().is_some()
                && keys
                    .iter()
                    .all(|key| schema.has_key(key) && schema.key(key).value_type().as_str() == "s")
        })
        .ok_or("Install or update gsettings-desktop-schemas to configure appearance.")?;
    Ok(gio::Settings::new_full(&schema, backend, None))
}

fn settings(backend: Option<&gio::SettingsBackend>) -> Result<gio::Settings, &'static str> {
    interface_settings(backend, &[KEY])
}

fn apply(settings: &gio::Settings, light: bool) -> Result<Value, &'static str> {
    let scheme = if light { "prefer-light" } else { "prefer-dark" };
    if settings.string(KEY) != scheme {
        settings
            .set_string(KEY, scheme)
            .map_err(|_| "The system color scheme could not be updated.")?;
        gio::Settings::sync();
    }
    Ok(json!({"colorScheme": scheme}))
}

pub async fn set(params: Value) -> Result<Value, &'static str> {
    let params: Parameters = serde_json::from_value(params).map_err(|_| "Invalid color scheme.")?;
    // Dconf flushing can block; keep it outside the protocol/event loop.
    tokio::task::spawn_blocking(move || apply(&settings(None)?, params.light))
        .await
        .map_err(|_| "The system color scheme could not be updated.")?
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn rejects_missing_and_non_string_keys() {
        let backend = gio::memory_settings_backend_new();
        for key in ["vela-missing-key", "text-scaling-factor"] {
            assert!(interface_settings(Some(&backend), &[KEY, key]).is_err());
        }
    }

    #[test]
    fn reports_both_schemes_without_changing_theme() {
        let backend = gio::memory_settings_backend_new();
        let settings = settings(Some(&backend)).unwrap();
        settings.set_string("gtk-theme", "Private theme").unwrap();
        for light in [false, true, true, false] {
            let expected = if light { "prefer-light" } else { "prefer-dark" };
            assert_eq!(apply(&settings, light).unwrap()["colorScheme"], expected);
            assert_eq!(settings.string(KEY), expected);
            assert_eq!(settings.string("gtk-theme"), "Private theme");
        }
    }

    #[tokio::test]
    async fn rejects_invalid_requests_before_accessing_settings() {
        for params in [
            json!({}),
            json!({"light": "true"}),
            json!({"light": true, "theme": "Adwaita"}),
        ] {
            assert_eq!(set(params).await.unwrap_err(), "Invalid color scheme.");
        }
    }
}
