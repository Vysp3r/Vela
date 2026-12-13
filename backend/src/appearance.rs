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

fn settings(backend: Option<&gio::SettingsBackend>) -> Result<gio::Settings, &'static str> {
    let schema = gio::SettingsSchemaSource::default()
        .and_then(|source| source.lookup(SCHEMA, true))
        .filter(|schema| schema.has_key(KEY))
        .ok_or("Install gsettings-desktop-schemas to report the color scheme.")?;
    Ok(gio::Settings::new_full(&schema, backend, None))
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
