use super::{Client, Result, json, private};
use std::collections::HashMap;
use std::fs;
use std::os::unix::fs::PermissionsExt;
use std::path::Path;
use std::process::Command;
use std::sync::{
    Arc, Mutex,
    atomic::{AtomicBool, Ordering},
};
use zbus::{
    Connection,
    connection::Builder,
    fdo,
    zvariant::{ObjectPath, OwnedValue, Str, Value},
};

const NAME: &str = "org.freedesktop.NetworkManager";
const SETTINGS: &str = "/org/freedesktop/NetworkManager/Settings";
const PROFILE: &str = "/org/freedesktop/NetworkManager/Settings/1";
const UUID: &str = "a8fad055-2838-31d9-9af6-6a87d5a2b2cf";
const SECURITY: &str = "802-11-wireless-security";
type Group = HashMap<String, OwnedValue>;
type Settings = HashMap<String, Group>;

fn text(value: &str) -> OwnedValue {
    OwnedValue::from(Str::from(value))
}

#[derive(Default)]
pub struct State {
    updated: Mutex<Option<Settings>>,
    created: Mutex<Option<Settings>>,
    denied: AtomicBool,
}

struct Profile(Arc<State>);

#[zbus::interface(name = "org.freedesktop.NetworkManager.Settings.Connection")]
impl Profile {
    fn get_settings(&self) -> Settings {
        HashMap::from([
            (
                "connection".into(),
                HashMap::from([
                    ("id".into(), text("Old")),
                    ("uuid".into(), text(UUID)),
                    ("type".into(), text("802-11-wireless")),
                    ("autoconnect".into(), true.into()),
                    ("vendor-data".into(), text("keep")),
                ]),
            ),
            (
                SECURITY.into(),
                HashMap::from([
                    ("key-mgmt".into(), text("wpa-psk")),
                    ("psk-flags".into(), 0u32.into()),
                ]),
            ),
            (
                "ipv4".into(),
                HashMap::from([
                    ("method".into(), text("auto")),
                    (
                        "route-data".into(),
                        OwnedValue::try_from(Value::from(Vec::<Group>::new())).unwrap(),
                    ),
                ]),
            ),
        ])
    }

    fn get_secrets(&self, _setting: &str) -> fdo::Result<Settings> {
        if self.0.denied.load(Ordering::SeqCst) {
            return Err(fdo::Error::AccessDenied("private secret error".into()));
        }
        Ok(HashMap::from([(
            SECURITY.into(),
            HashMap::from([
                ("psk".into(), text("old-secret")),
                ("vendor-secret".into(), text("preserve-secret")),
            ]),
        )]))
    }

    fn update(&self, value: Settings) {
        self.0.updated.lock().unwrap().replace(value);
    }
}

struct Manager(Arc<State>);

#[zbus::interface(name = "org.freedesktop.NetworkManager.Settings")]
impl Manager {
    fn get_connection_by_uuid(&self, identifier: &str) -> fdo::Result<ObjectPath<'static>> {
        if identifier != UUID {
            return Err(fdo::Error::InvalidArgs("missing fixture profile".into()));
        }
        Ok(ObjectPath::try_from(PROFILE).unwrap())
    }

    fn add_connection(&self, config: Settings) -> ObjectPath<'static> {
        self.0.created.lock().unwrap().replace(config);
        ObjectPath::try_from(PROFILE).unwrap()
    }
}

pub async fn serve(address: &str) -> Result<(Connection, Arc<State>)> {
    let state = Arc::new(State::default());
    let service = Builder::address(address)?
        .name(NAME)?
        .serve_at(SETTINGS, Manager(state.clone()))?
        .serve_at(PROFILE, Profile(state.clone()))?
        .build()
        .await?;
    Ok((service, state))
}

pub fn exercise(address: &str, binary: &Path, state: &State) -> Result<()> {
    let temporary = tempfile::Builder::new()
        .prefix("vela-network-actions-")
        .tempdir()?;
    let base = temporary.path();
    let script = base.join("nmcli");
    fs::write(
        &script,
        r#"#!/bin/sh
printf '%s\n' "$*" >> "$XDG_RUNTIME_DIR/calls"
case "$*" in
    *"ifname fake-timeout") exit 3 ;;
    *"ifname fake-gone") exit 10 ;;
    *"device disconnect fake-busy") echo 'private nmcli error containing a secret' >&2; exit 6 ;;
    *"connection modify"*) [ ! -f "$XDG_RUNTIME_DIR/prevent-autoconnect" ] || exit 1 ;;
esac
echo 802-11-wireless
"#,
    )?;
    fs::set_permissions(script, fs::Permissions::from_mode(0o700))?;
    let mut command = Command::new(binary);
    let mut client = Client::start(
        private(&mut command, base)
            .env("DBUS_SYSTEM_BUS_ADDRESS", address)
            .env("PATH", super::lifecycle::tool_path(base)?),
    )?;
    client.subscribe("network_actions")?;
    let save = json!({"action":"save","uuid":UUID,"name":"Renamed","autoconnect":false,"metered":"yes",
        "password":"new-secret","options":{"ipv4.method":"manual","ipv4.addresses":"10.0.0.2/24","ipv4.dns":"1.1.1.1"}});
    let reply = client.call("network.action", save.clone())?;
    assert_eq!(reply["ok"], true, "{reply}");
    let updated = state
        .updated
        .lock()
        .unwrap()
        .take()
        .ok_or("Profile not updated")?;
    assert_eq!(<&str>::try_from(&updated["connection"]["id"])?, "Renamed");
    assert_eq!(
        <&str>::try_from(&updated["connection"]["vendor-data"])?,
        "keep"
    );
    assert_eq!(<&str>::try_from(&updated[SECURITY]["psk"])?, "new-secret");
    assert_eq!(
        <&str>::try_from(&updated[SECURITY]["vendor-secret"])?,
        "preserve-secret"
    );
    assert!(updated["ipv4"].contains_key("route-data"));
    let addresses: Vec<Group> = updated["ipv4"]["address-data"].try_clone()?.try_into()?;
    assert_eq!(<&str>::try_from(&addresses[0]["address"])?, "10.0.0.2");
    assert_eq!(u32::try_from(&addresses[0]["prefix"])?, 24);
    let dns: Vec<String> = updated["ipv4"]["dns-data"].try_clone()?.try_into()?;
    assert_eq!(dns, ["1.1.1.1"]);
    state.denied.store(true, Ordering::SeqCst);
    let reply = client.call("network.action", save)?;
    assert_eq!(reply["ok"], false);
    assert!(state.updated.lock().unwrap().is_none());
    assert!(!reply.to_string().contains("secret"));

    let join = json!({"action":"join","ssid":"Private fixture","security":"wpa-psk","password":"join-secret","device":"fake0"});
    assert_eq!(client.call("network.action", join)?["ok"], true);
    let created = state
        .created
        .lock()
        .unwrap()
        .take()
        .ok_or("Profile not created")?;
    assert_eq!(<&str>::try_from(&created[SECURITY]["psk"])?, "join-secret");
    assert!(!bool::try_from(&created["connection"]["autoconnect"])?);
    let ssid: Vec<u8> = created["802-11-wireless"]["ssid"].try_clone()?.try_into()?;
    assert_eq!(ssid, b"Private fixture");
    assert_eq!(
        client.call(
            "network.action",
            json!({"action":"join","ssid":"Fixture","ssidBytes":[70,0,255],
        "security":"open","device":"fake0","bssid":"12:34:56:78:9a:bc"})
        )?["ok"],
        true
    );
    let created = state
        .created
        .lock()
        .unwrap()
        .take()
        .ok_or("Profile not created")?;
    let ssid: Vec<u8> = created["802-11-wireless"]["ssid"].try_clone()?.try_into()?;
    assert_eq!(ssid, b"F\x00\xff");
    assert!(!created.contains_key(SECURITY));
    assert!(
        fs::read_to_string(base.join("calls"))?
            .lines()
            .any(|line| line.ends_with("ifname fake0 ap 12:34:56:78:9a:bc"))
    );
    assert_eq!(
        client.call(
            "network.action",
            json!({"action":"connect","uuid":UUID,"device":"fake1"})
        )?["ok"],
        true
    );
    assert_eq!(
        fs::read_to_string(base.join("calls"))?.lines().last(),
        Some(format!("--wait 30 connection up uuid {UUID} ifname fake1").as_str())
    );
    for (request, message) in [
        (
            json!({"action":"connect","uuid":UUID,"device":"fake-timeout"}),
            "Connecting took too long",
        ),
        (
            json!({"action":"disconnect","device":"fake-busy"}),
            "Could not disconnect",
        ),
        (
            json!({"action":"join","ssid":"Gone fixture","security":"open","device":"fake-gone"}),
            "The profile was saved",
        ),
    ] {
        let result = client.call("network.action", request)?;
        assert_eq!(result["ok"], false);
        assert!(
            result["message"]
                .as_str()
                .unwrap_or_default()
                .contains(message),
            "{result}"
        );
        assert!(!result.to_string().contains("secret"));
    }
    fs::write(base.join("prevent-autoconnect"), "")?;
    let result = client.call(
        "network.action",
        json!({"action":"join","ssid":"Other fixture","security":"open","device":"fake0"}),
    )?;
    assert_eq!(result["ok"], true, "{result}");
    assert!(
        result["data"]["notice"]
            .as_str()
            .unwrap_or_default()
            .starts_with("Connected.")
    );
    client.close()?;
    println!(
        "NETWORK_ACTIONS_PASS: private settings updates, exact SSID bytes, denied credentials and scoped errors"
    );
    Ok(())
}
