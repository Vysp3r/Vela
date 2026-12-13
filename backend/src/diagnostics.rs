//! Bounded, read-only observations. Return only fixed descriptions and counts.
use crate::{night, runtime};
use serde::Serialize;
use serde_json::{Value, json};
use std::{collections::HashSet, os::unix::fs::MetadataExt, time::Duration};
use zbus::{Connection, fdo::DBusProxy, names::BusName};

const DESKTOP: &str = "org.freedesktop.portal.Desktop";
const DOCUMENTS: &str = "org.freedesktop.portal.Documents";

#[derive(Serialize)]
struct Row {
    key: &'static str,
    name: &'static str,
    status: &'static str,
    requirements: &'static str,
    detail: String,
}

fn row(
    key: &'static str,
    name: &'static str,
    status: &'static str,
    requirements: &'static str,
    detail: impl Into<String>,
) -> Row {
    Row {
        key,
        name,
        status,
        requirements,
        detail: detail.into(),
    }
}

fn status(installed: bool, configured: bool, connected: bool) -> &'static str {
    match (installed, configured, connected) {
        (false, _, _) => "Missing software",
        (true, false, _) => "Needs configuration",
        (true, true, false) => "Temporarily unavailable",
        (true, true, true) => "Available",
    }
}

fn process_observations() -> (HashSet<String>, usize) {
    const AGENTS: [&str; 5] = [
        "polkit-gnome-auth",
        "polkit-kde-auth",
        "hyprpolkitagent",
        "lxqt-policykit",
        "mate-polkit",
    ];
    let mut processes = HashSet::new();
    let mut agents = 0;
    let uid = rustix::process::getuid().as_raw();
    let Ok(entries) = std::fs::read_dir("/proc") else {
        return (processes, agents);
    };
    for entry in entries.take(8192).flatten() {
        if entry.file_name().to_string_lossy().parse::<u32>().is_err() {
            continue;
        }
        let path = entry.path();
        let Ok(comm) = std::fs::read_to_string(path.join("comm")) else {
            continue;
        };
        let name = comm.trim();
        if ["pipewire", "NetworkManager", "bluetoothd"].contains(&name) {
            processes.insert(name.to_owned());
        }
        if path.metadata().is_ok_and(|metadata| metadata.uid() == uid) {
            let target = path.join("exe").read_link().ok();
            let executable = target
                .as_deref()
                .and_then(|path| path.file_name())
                .and_then(|name| name.to_str());
            if AGENTS.iter().any(|prefix| {
                name.starts_with(prefix) || executable.is_some_and(|name| name.starts_with(prefix))
            }) {
                agents += 1;
            }
        }
    }
    (processes, agents)
}

fn authentication(agents: usize) -> Row {
    row(
        "authentication",
        "Authentication agent",
        match agents {
            0 => "Not detected",
            1 => "Process detected",
            _ => "Multiple processes detected",
        },
        "One graphical polkit authentication agent per session",
        format!(
            "Detected {agents} agent processes for this user. Registration and authentication prompts require session verification. Manage startup through your existing session configuration; Vela does not launch an agent."
        ),
    )
}

async fn owners() -> (Option<bool>, Option<bool>) {
    let result = tokio::time::timeout(Duration::from_secs(3), async {
        let conn = Connection::session().await.ok()?;
        let proxy = DBusProxy::new(&conn).await.ok()?;
        let (desktop, documents) = tokio::join!(
            proxy.name_has_owner(BusName::from_static_str(DESKTOP).ok()?),
            proxy.name_has_owner(BusName::from_static_str(DOCUMENTS).ok()?),
        );
        Some((desktop.ok(), documents.ok()))
    })
    .await;
    result.ok().flatten().unwrap_or_default()
}

fn portal_row(
    key: &'static str,
    name: &'static str,
    bus_name: &'static str,
    owner: Option<bool>,
    mount: Option<bool>,
) -> Row {
    let mut detail = if owner == Some(true) {
        "Session bus owner detected. File choosing, sharing and sandbox access require separate functional checks."
    } else {
        "No running owner observed; an idle portal may activate when requested. Check Setup for portal selection."
    }.to_owned();
    match mount {
        Some(true) => detail.push_str(" Document mount present."),
        Some(false) => detail.push_str(
            " Document mount not observed; bus ownership alone does not prove file access.",
        ),
        None => {}
    }
    row(
        key,
        name,
        match owner {
            Some(true) => "Owner detected",
            Some(false) => "Not running",
            None => "Unavailable",
        },
        bus_name,
        detail,
    )
}

fn document_mount() -> bool {
    let runtime = runtime::runtime_dir();
    runtime
        .metadata()
        .ok()
        .zip(runtime.join("doc").symlink_metadata().ok())
        .is_some_and(|(parent, doc)| {
            doc.is_dir() && (doc.dev() != parent.dev() || doc.ino() == parent.ino())
        })
}

pub fn lock_configured(content: &str) -> bool {
    lock_observation(content) == (true, true)
}

fn lock_observation(content: &str) -> (bool, bool) {
    let uncommented = content
        .lines()
        .map(|line| line.split('#').next().unwrap_or_default())
        .collect::<Vec<_>>()
        .join("\n");
    let configured = uncommented.contains("lock_cmd") && uncommented.contains("hyprlock");
    let assignments = || {
        uncommented
            .lines()
            .filter_map(|line| line.split_once('='))
            .map(|(key, value)| (key.trim(), value.trim()))
    };
    let await_lock = assignments().any(|(key, value)| key == "inhibit_sleep" && value == "3")
        && assignments()
            .any(|(key, value)| key == "before_sleep_cmd" && value == "loginctl lock-session");
    (configured, await_lock)
}

fn locking() -> Row {
    let content = runtime::read(&runtime::config_home().join("hypr/hypridle.conf"))
        .ok()
        .and_then(|bytes| String::from_utf8(bytes).ok())
        .unwrap_or_default();
    let (configured, await_lock) = lock_observation(&content);
    let command = if configured {
        "lock command configured."
    } else {
        "lock command missing."
    };
    let wait = if await_lock {
        "Wait-for-lock requested."
    } else {
        "Wait-for-lock not established."
    };
    row(
        "locking",
        "Screen locking",
        status(
            runtime::installed("hyprlock") && runtime::installed("hypridle"),
            configured && await_lock,
            false,
        ),
        "Hyprlock · Hypridle · lock notification protocol",
        format!(
            "Default file: {command} {wait} Running configuration and actual locking require session verification."
        ),
    )
}

pub fn portal_installed() -> bool {
    [
        "xdg-desktop-portal",
        "/usr/lib/xdg-desktop-portal",
        "/usr/libexec/xdg-desktop-portal",
    ]
    .into_iter()
    .any(runtime::installed)
}

pub async fn snapshot() -> Value {
    let ((desktop, documents), night) = tokio::join!(owners(), night::probe());
    let (processes, agents) = process_observations();
    let portal_installed = portal_installed();
    let (night_status, night_detail) = match night {
        Ok(()) => (
            "Ready to enable",
            "Hyprsunset is available. Choose Manual or Scheduled in Settings → Night Light. Color rendering and HDR remain unverified.",
        ),
        Err(night::MISSING) => ("Missing software", night::MISSING),
        Err(night::UNSUPPORTED) => ("Unsupported", night::UNSUPPORTED),
        Err(detail) => ("Needs configuration", detail),
    };
    let rows = [
        locking(),
        row(
            "permissions",
            "Desktop portals",
            status(portal_installed, true, desktop == Some(true)),
            "Desktop portal · Hyprland and GTK backends",
            "Screen selection and file dialogs are provided by the configured portals.",
        ),
        row(
            "night",
            "Night Light",
            night_status,
            "Hyprsunset · Hyprland CTM protocol",
            night_detail,
        ),
        row(
            "brightness",
            "Display brightness",
            status(
                runtime::installed("brightnessctl") || runtime::installed("ddcutil"),
                true,
                false,
            ),
            "Backlight or DDC/CI · device permissions",
            "Open Settings → Brightness to check output mappings and read hardware values.",
        ),
        row(
            "audio",
            "Audio",
            status(
                runtime::installed("wpctl"),
                true,
                processes.contains("pipewire"),
            ),
            "PipeWire · WirePlumber · native links",
            "Playback and microphone controls use the shared audio service.",
        ),
        row(
            "network",
            "Network and VPN",
            status(
                runtime::installed("nmcli"),
                true,
                processes.contains("NetworkManager"),
            ),
            "NetworkManager · D-Bus · VPN plugins",
            "Device and VPN state comes from the shared network service. A disabled radio is an intentional state.",
        ),
        row(
            "bluetooth",
            "Bluetooth",
            status(
                runtime::installed("bluetoothctl"),
                true,
                processes.contains("bluetoothd"),
            ),
            "BlueZ · adapter",
            "Check adapter availability and state in Settings → Bluetooth.",
        ),
        row(
            "media",
            "Media controls",
            "Temporarily unavailable",
            "Native MPRIS",
            "Players appear when applications publish MPRIS.",
        ),
        row(
            "tray",
            "Status icons",
            "Temporarily unavailable",
            "Native StatusNotifierItem",
            "Applications choose whether to publish tray items.",
        ),
        authentication(agents),
        portal_row("portal", "Desktop portal", DESKTOP, desktop, None),
        portal_row(
            "documents",
            "Document portal",
            DOCUMENTS,
            documents,
            Some(document_mount()),
        ),
    ];
    json!({ "rows": rows })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn observations_preserve_unknown_and_idle_states() {
        assert_eq!(status(false, true, false), "Missing software");
        assert_eq!(status(true, false, false), "Needs configuration");
        assert_eq!(status(true, true, false), "Temporarily unavailable");
        assert_eq!(status(true, true, true), "Available");
        assert_eq!(authentication(2).status, "Multiple processes detected");
        assert_eq!(
            portal_row("portal", "Desktop portal", DESKTOP, None, None).status,
            "Unavailable"
        );
        assert_eq!(
            portal_row("portal", "Desktop portal", DESKTOP, Some(false), None).status,
            "Not running"
        );
        let documents = portal_row(
            "documents",
            "Document portal",
            DOCUMENTS,
            Some(true),
            Some(false),
        );
        assert_eq!(documents.status, "Owner detected");
        assert!(documents.detail.contains("does not prove file access"));
    }
}
