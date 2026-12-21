//! Publish the resolved preference and matching GTK 3 theme.
use gio::prelude::*;
use serde::Deserialize;
use serde_json::{Value, json};

const SCHEMA: &str = "org.gnome.desktop.interface";
const KEY: &str = "color-scheme";
const GTK_THEME: &str = "gtk-theme";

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
    interface_settings(backend, &[KEY, GTK_THEME])
}

fn apply(settings: &gio::Settings, light: bool) -> Result<Value, &'static str> {
    let scheme = if light { "prefer-light" } else { "prefer-dark" };
    let theme = if light { "adw-gtk3" } else { "adw-gtk3-dark" };
    let current = settings.string(GTK_THEME);
    // Keep explicitly selected third-party themes. Reconcile GTK even if the
    // color scheme was already set by an earlier version of Vela.
    let switch_theme = matches!(
        current.as_str(),
        "Adwaita" | "Adwaita-dark" | "adw-gtk3" | "adw-gtk3-dark"
    ) && current != theme;
    let switch_scheme = settings.string(KEY) != scheme;
    if switch_scheme {
        settings
            .set_string(KEY, scheme)
            .map_err(|_| "The system color scheme could not be updated.")?;
    }
    if switch_theme {
        settings
            .set_string(GTK_THEME, theme)
            .map_err(|_| "The GTK theme could not be updated.")?;
    }
    if switch_scheme || switch_theme {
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
    fn follows_mode_and_repairs_stale_gtk_theme() {
        let backend = gio::memory_settings_backend_new();
        let settings = settings(Some(&backend)).unwrap();
        settings.set_string(KEY, "prefer-dark").unwrap();
        settings.set_string(GTK_THEME, "Adwaita").unwrap();
        for (light, theme) in [
            (false, "adw-gtk3-dark"),
            (true, "adw-gtk3"),
            (true, "adw-gtk3"),
            (false, "adw-gtk3-dark"),
        ] {
            apply(&settings, light).unwrap();
            assert_eq!(settings.string(GTK_THEME), theme);
        }
    }

    #[test]
    fn reports_both_schemes_without_changing_custom_theme() {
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
