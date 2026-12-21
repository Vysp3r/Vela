//! Native context menus for SNI clients without a DBusMenu export.
use crate::runtime::Error;
use serde::Deserialize;
use serde_json::{Value, json};

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct MenuRequest {
    id: String,
    title: String,
    x: i32,
    y: i32,
}

pub async fn context_menu(params: Value) -> Result<Value, Error> {
    let request: MenuRequest = serde_json::from_value(params).map_err(|_| "Invalid tray item.")?;
    if request.id.is_empty() || request.id.len() > 4096 || request.title.len() > 4096 {
        return Err("Invalid tray identity.");
    }
    let bus = zbus::Connection::session()
        .await
        .map_err(|_| "Session bus unavailable.")?;
    dispatch(&bus, request).await
}

async fn dispatch(bus: &zbus::Connection, request: MenuRequest) -> Result<Value, Error> {
    let watcher = zbus::Proxy::new(
        bus,
        "org.kde.StatusNotifierWatcher",
        "/StatusNotifierWatcher",
        "org.kde.StatusNotifierWatcher",
    )
    .await
    .map_err(|_| "Tray unavailable.")?;
    let addresses: Vec<String> = watcher
        .get_property("RegisteredStatusNotifierItems")
        .await
        .map_err(|_| "Tray unavailable.")?;
    if addresses.len() > 256 {
        return Err("Too many tray items.");
    }
    // Quickshell exposes Id and Title, but no SNI address. Our publisher
    // includes the unique bus owner, which cannot move to a new process.
    let bridge = request.id.strip_prefix("vela-xembed/").map(|suffix| {
        suffix
            .split_once('/')
            .map(|(owner, _)| owner)
            .unwrap_or_default()
    });
    let dbus = zbus::fdo::DBusProxy::new(bus)
        .await
        .map_err(|_| "Tray unavailable.")?;
    let mut matched = None;
    for address in &addresses {
        let (service, path) = match address.find('/') {
            Some(index) => (&address[..index], &address[index..]),
            None => (address.as_str(), "/StatusNotifierItem"),
        };
        let Ok(name) = zbus::names::BusName::try_from(service) else {
            continue;
        };
        let Ok(owner) = dbus.get_name_owner(name).await else {
            continue;
        };
        if let Some(expected) = bridge
            && (owner.as_str() != expected || path != "/StatusNotifierItem")
        {
            continue;
        }
        // Pin both property reads and the action to the same connection,
        // even if a well-known name changes hands during discovery.
        let Ok(proxy) = zbus::Proxy::new(bus, owner, path, "org.kde.StatusNotifierItem").await
        else {
            continue;
        };
        if proxy.get_property::<String>("Id").await.as_deref().ok() != Some(request.id.as_str()) {
            continue;
        }
        if bridge.is_some() {
            if proxy.get_property::<String>("Status").await.as_deref().ok() != Some("Active") {
                return Err("Tray item is no longer active.");
            }
        } else if proxy
            .get_property::<String>("Title")
            .await
            .unwrap_or_default()
            != request.title
        {
            continue;
        }
        if matched.is_some() {
            return Err("Multiple identical tray items; open the application instead.");
        }
        matched = Some(proxy);
    }
    let proxy = matched.ok_or("Tray item disappeared.")?;
    proxy
        .call::<_, _, ()>("ContextMenu", &(request.x, request.y))
        .await
        .map_err(|_| "Application menu unavailable.")?;
    Ok(json!({}))
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::sync::{Arc, Mutex};
    use tokio::io::AsyncBufReadExt;
    #[derive(Clone)]
    struct BridgeItem {
        id: String,
        active: Arc<std::sync::atomic::AtomicBool>,
        calls: Arc<Mutex<Vec<(i32, i32)>>>,
    }

    #[zbus::interface(name = "org.kde.StatusNotifierItem")]
    impl BridgeItem {
        #[zbus(property)]
        fn id(&self) -> &str {
            &self.id
        }

        #[zbus(property)]
        fn status(&self) -> &str {
            if self.active.load(std::sync::atomic::Ordering::Relaxed) {
                "Active"
            } else {
                "Passive"
            }
        }

        #[zbus(property)]
        fn title(&self) -> &str {
            "explorer.exe"
        }

        fn context_menu(&self, x: i32, y: i32) {
            self.calls.lock().unwrap().push((x, y));
        }
    }

    async fn publish(address: &str, name: &str) -> (zbus::Connection, BridgeItem) {
        let connection = zbus::connection::Builder::address(address)
            .unwrap()
            .name(name)
            .unwrap()
            .build()
            .await
            .unwrap();
        let item = BridgeItem {
            id: format!(
                "vela-xembed/{}/explorer.exe",
                connection.unique_name().unwrap()
            ),
            active: Arc::new(std::sync::atomic::AtomicBool::new(true)),
            calls: Arc::default(),
        };
        connection
            .object_server()
            .at("/StatusNotifierItem", item.clone())
            .await
            .unwrap();
        (connection, item)
    }

    struct Watcher(Arc<Mutex<Vec<String>>>);
    #[zbus::interface(name = "org.kde.StatusNotifierWatcher")]
    impl Watcher {
        #[zbus(property)]
        fn registered_status_notifier_items(&self) -> Vec<String> {
            self.0.lock().unwrap().clone()
        }
    }
    struct Item(Arc<Mutex<Vec<(i32, i32)>>>);
    #[zbus::interface(name = "org.kde.StatusNotifierItem")]
    impl Item {
        #[zbus(property)]
        fn id(&self) -> &str {
            "wine-test"
        }
        #[zbus(property)]
        fn title(&self) -> &str {
            "Tray fixture"
        }
        fn context_menu(&self, x: i32, y: i32) {
            self.0.lock().unwrap().push((x, y));
        }
    }
    #[tokio::test]
    async fn private_bus_routes_menu_and_rejects_ambiguous_or_missing_items() {
        // Always launch a private bus. Never inspect or activate host tray items.
        let mut daemon = tokio::process::Command::new("dbus-daemon")
            .args(["--session", "--nofork", "--print-address=1"])
            .stdout(std::process::Stdio::piped())
            .kill_on_drop(true)
            .spawn()
            .unwrap();
        let mut address = String::new();
        tokio::io::BufReader::new(daemon.stdout.take().unwrap())
            .read_line(&mut address)
            .await
            .unwrap();
        let entries = Arc::new(Mutex::new(vec![
            "org.kde.StatusNotifierWatcher/Item".to_string(),
        ]));
        let calls = Arc::new(Mutex::new(Vec::new()));
        let server = zbus::connection::Builder::address(address.trim())
            .unwrap()
            .name("org.kde.StatusNotifierWatcher")
            .unwrap()
            .serve_at("/StatusNotifierWatcher", Watcher(entries.clone()))
            .unwrap()
            .serve_at("/Item", Item(calls.clone()))
            .unwrap()
            .build()
            .await
            .unwrap();
        let client = zbus::connection::Builder::address(address.trim())
            .unwrap()
            .build()
            .await
            .unwrap();
        let request = || MenuRequest {
            id: "wine-test".into(),
            title: "Tray fixture".into(),
            x: 42,
            y: -17,
        };
        dispatch(&client, request()).await.unwrap();
        assert_eq!(*calls.lock().unwrap(), vec![(42, -17)]);
        entries
            .lock()
            .unwrap()
            .push("org.kde.StatusNotifierWatcher/Item".into());
        assert!(
            dispatch(&client, request())
                .await
                .unwrap_err()
                .contains("identical")
        );
        entries.lock().unwrap().clear();
        assert!(
            dispatch(&client, request())
                .await
                .unwrap_err()
                .contains("disappeared")
        );
        assert_eq!(calls.lock().unwrap().len(), 1);
        let first = "org.kde.StatusNotifierItem-42-1";
        let second = "org.kde.StatusNotifierItem-42-2";
        let (original, a) = publish(address.trim(), first).await;
        let (_other, b) = publish(address.trim(), second).await;
        *entries.lock().unwrap() = vec![first.into(), format!("{second}/StatusNotifierItem")];
        let select = |item: &BridgeItem| MenuRequest {
            id: item.id.clone(),
            title: "old title".into(),
            ..request()
        };
        for item in [&b, &a] {
            dispatch(&client, select(item)).await.unwrap();
            assert_eq!(*item.calls.lock().unwrap(), vec![(42, -17)]);
        }
        a.active.store(false, std::sync::atomic::Ordering::Relaxed);
        assert!(dispatch(&client, select(&a)).await.is_err());
        a.active.store(true, std::sync::atomic::Ordering::Relaxed);
        dispatch(&client, select(&a)).await.unwrap();
        entries.lock().unwrap().remove(0);
        assert!(dispatch(&client, select(&a)).await.is_err());
        original.close().await.unwrap();
        let (_replacement, replacement) = publish(address.trim(), first).await;
        entries.lock().unwrap().push(first.into());
        assert!(dispatch(&client, select(&a)).await.is_err());
        assert!(replacement.calls.lock().unwrap().is_empty());
        dispatch(&client, select(&replacement)).await.unwrap();
        assert_eq!(replacement.calls.lock().unwrap().len(), 1);
        assert_eq!(a.calls.lock().unwrap().len(), 2);
        assert_eq!(b.calls.lock().unwrap().len(), 1);
        drop(server);
        daemon.kill().await.unwrap();
    }
}
