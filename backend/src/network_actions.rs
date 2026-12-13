//! Explicit NetworkManager edits. Secrets use D-Bus only and errors are sanitized.
use crate::runtime::{self, CommandError, Error};
use serde_json::Value;
use std::{collections::BTreeMap, net::IpAddr, time::Duration};
use zbus::{
    Connection,
    zvariant::{OwnedObjectPath, OwnedValue, Value as Variant},
};
const NM: &str = "org.freedesktop.NetworkManager";
const SETTINGS: &str = "org.freedesktop.NetworkManager.Settings";
const PROFILE: &str = "org.freedesktop.NetworkManager.Settings.Connection";
const FAILURE: &str = "NetworkManager could not finish the action. Check the password, adapter, and permissions, then try again.";
type Config = BTreeMap<String, BTreeMap<String, OwnedValue>>;
fn string(v: &str) -> OwnedValue {
    OwnedValue::from(zbus::zvariant::Str::from(v))
}
fn text<'a>(v: &'a Value, key: &str) -> Result<&'a str, Error> {
    v[key].as_str().ok_or("Invalid connection options.")
}
fn password_valid(p: &str, security: &str) -> bool {
    if security == "sae" {
        (1..=63).contains(&p.len())
    } else {
        (8..=63).contains(&p.len()) || p.len() == 64 && p.bytes().all(|b| b.is_ascii_hexdigit())
    }
}
async fn nm(args: &[&str]) -> Result<String, Error> {
    runtime::command("nmcli", args, 40)
        .await
        .map_err(|_| FAILURE)
}
async fn run(args: &[&str]) -> Result<(), Error> {
    run_with_status(args).await.map_err(|_| FAILURE)
}
async fn run_with_status(args: &[&str]) -> Result<(), CommandError> {
    let mut command = vec!["--wait", "30"];
    command.extend_from_slice(args);
    runtime::command_with_status("nmcli", &command, 40)
        .await
        .map(|_| ())
}

#[derive(Clone, Copy)]
enum ConnectionAction {
    Join,
    Wifi,
    Wired,
    Disconnect,
}
impl ConnectionAction {
    fn error(self, error: CommandError) -> Error {
        match (self, error) {
            (Self::Join, CommandError::TimedOut | CommandError::Exit(Some(3))) => {
                "Connecting took too long. The profile was saved. Check the current connection before retrying."
            }
            (Self::Disconnect, CommandError::TimedOut | CommandError::Exit(Some(3))) => {
                "Disconnecting took too long. Check the current connection before retrying."
            }
            (_, CommandError::TimedOut | CommandError::Exit(Some(3))) => {
                "Connecting took too long. Check the current connection before retrying."
            }
            (Self::Join, CommandError::Exit(Some(8))) => {
                "The profile was saved. Try connecting again from the Network list when NetworkManager returns."
            }
            (_, CommandError::Exit(Some(8))) => {
                "NetworkManager is unavailable. Try again when it is running."
            }
            (Self::Join, CommandError::Exit(Some(10))) => {
                "The Wi-Fi network or adapter is no longer available. The profile was saved. Search for networks before retrying."
            }
            (Self::Disconnect, CommandError::Exit(Some(10))) => {
                "The network adapter is no longer available."
            }
            (Self::Wifi, CommandError::Exit(Some(10))) => {
                "The Wi-Fi network or adapter is no longer available. Search for networks and try again."
            }
            (Self::Wired, CommandError::Exit(Some(10))) => {
                "The wired network adapter is no longer available."
            }
            (Self::Join, _) => {
                "Could not connect to Wi-Fi. The profile was saved. Check its password and the signal before retrying."
            }
            (Self::Wifi, _) => {
                "Could not connect to Wi-Fi. Check the signal, credentials, and permissions, then try again."
            }
            (Self::Wired, _) => {
                "Could not connect to the wired network. Check the cable and permissions, then try again."
            }
            (Self::Disconnect, _) => {
                "Could not disconnect. Check the current connection and your permissions, then try again."
            }
        }
    }

    async fn run(self, args: &[&str]) -> Result<(), Error> {
        run_with_status(args)
            .await
            .map_err(|error| self.error(error))
    }
}

fn uuid(v: &str) -> bool {
    v.len() == 36
        && v.bytes().enumerate().all(|(i, c)| {
            if [8, 13, 18, 23].contains(&i) {
                c == b'-'
            } else {
                c.is_ascii_hexdigit()
            }
        })
}
async fn profile_type(id: &str) -> Result<String, Error> {
    if !uuid(id) {
        return Err("Invalid connection identifier.");
    }
    let kind = runtime::command_with_status(
        "nmcli",
        &["-g", "connection.type", "connection", "show", "uuid", id],
        40,
    )
    .await
    .map_err(|error| match error {
        CommandError::Exit(Some(10)) => "The saved network connection is no longer available.",
        CommandError::Exit(Some(8)) => {
            "NetworkManager is unavailable. Try again when it is running."
        }
        CommandError::TimedOut | CommandError::Exit(Some(3)) => {
            "Looking up the saved network connection took too long. Try again."
        }
        _ => FAILURE,
    })?
    .trim()
    .to_owned();
    if !["802-11-wireless", "802-3-ethernet"].contains(&kind.as_str()) {
        return Err("This connection type cannot be edited here.");
    }
    Ok(kind)
}
fn address(value: &str, version: u8, prefix: bool) -> bool {
    let (ip, bits) = if prefix {
        let Some((a, b)) = value.split_once('/') else {
            return false;
        };
        (a, Some(b))
    } else {
        (value, None)
    };
    let Ok(ip) = ip.parse::<IpAddr>() else {
        return false;
    };
    if ip.is_ipv6() != (version == 6) {
        return false;
    }
    bits.is_none_or(|p| {
        p.parse::<u8>()
            .is_ok_and(|n| n <= if version == 6 { 128 } else { 32 })
    })
}
fn options(value: &Value, kind: &str) -> Result<BTreeMap<String, String>, Error> {
    let mut result = BTreeMap::new();
    for (key, raw) in value.as_object().ok_or("Invalid connection options.")? {
        if key.starts_with("802-")
            && !key.starts_with(&format!("{kind}."))
            && !(kind == "802-11-wireless" && key == "802-11-wireless-security.key-mgmt")
        {
            return Err("Unsupported connection option.");
        }
        let value = if let Some(s) = raw.as_str() {
            s.to_owned()
        } else {
            raw.to_string()
        };
        let mut value = if key == "802-11-wireless.ssid" {
            value
        } else {
            value.trim().to_owned()
        };
        let (group, name) = key
            .split_once('.')
            .ok_or("Unsupported connection option.")?;
        let ip = group == "ipv4" || group == "ipv6";
        let link = group == "802-11-wireless" || group == "802-3-ethernet";
        let range = match (group, name) {
            ("connection", "autoconnect-priority") => Some((-999, 999)),
            ("ipv6", "ip6-privacy") => Some((-1, 2)),
            ("802-11-wireless", "powersave") => Some((0, 3)),
            (_, "route-metric") if ip => Some((-1, 4294967295)),
            (_, "mtu") if link => Some((0, 65535)),
            _ => None,
        };
        let valid = if let Some((min, max)) = range {
            match value.parse::<i64>() {
                Ok(n) if (min..=max).contains(&n) => {
                    value = n.to_string();
                    true
                }
                _ => false,
            }
        } else if ip && name == "method" {
            ["auto", "manual", "link-local", "disabled", "shared"].contains(&value.as_str())
                || group == "ipv6" && ["dhcp", "ignore"].contains(&value.as_str())
        } else if ip && ["ignore-auto-dns", "never-default"].contains(&name)
            || key == "802-11-wireless.hidden"
        {
            ["yes", "no"].contains(&value.as_str())
        } else if ip && ["addresses", "gateway", "dns"].contains(&name) {
            let parts = value
                .split(|c: char| c == ',' || c.is_whitespace())
                .filter(|s| !s.is_empty())
                .collect::<Vec<_>>();
            let valid = (name != "gateway" || parts.len() <= 1)
                && parts
                    .iter()
                    .all(|p| address(p, if group == "ipv6" { 6 } else { 4 }, name == "addresses"));
            value = parts.join(",");
            valid
        } else if ip && name == "dns-search" {
            let parts = value
                .split(|c: char| c == ',' || c.is_whitespace())
                .filter(|s| !s.is_empty())
                .collect::<Vec<_>>();
            let valid = parts.iter().all(|s| {
                *s == "~." || {
                    let s = s
                        .strip_prefix('~')
                        .unwrap_or(s)
                        .strip_suffix('.')
                        .unwrap_or(s.strip_prefix('~').unwrap_or(s));
                    !s.is_empty()
                        && s.split('.').all(|p| {
                            !p.is_empty()
                                && p.bytes()
                                    .all(|c| c.is_ascii_alphanumeric() || b"_-".contains(&c))
                        })
                }
            });
            value = parts.join(",");
            valid
        } else if link && name == "cloned-mac-address" {
            ["", "preserve", "permanent", "random", "stable"].contains(&value.as_str())
                || value == "stable-ssid" && kind == "802-11-wireless"
                || value.len() == 17
                    && value.bytes().enumerate().all(|(i, c)| {
                        if i % 3 == 2 {
                            c == b':'
                        } else {
                            c.is_ascii_hexdigit()
                        }
                    })
        } else {
            match key.as_str() {
                "802-11-wireless.ssid" => (1..=32).contains(&value.len()),
                "802-11-wireless.band" => ["", "a", "bg"].contains(&value.as_str()),
                "802-11-wireless-security.key-mgmt" => ["wpa-psk", "sae"].contains(&value.as_str()),
                _ => return Err("Unsupported connection option."),
            }
        };
        if !valid {
            return Err("Check connection options. Enter valid values before saving.");
        }
        result.insert(key.clone(), value);
    }
    for family in ["ipv4", "ipv6"] {
        let method = result
            .get(&format!("{family}.method"))
            .cloned()
            .unwrap_or_default();
        if ["disabled", "link-local"].contains(&method.as_str()) {
            for key in ["addresses", "gateway", "dns", "dns-search"] {
                result.insert(format!("{family}.{key}"), String::new());
            }
        }
        if method == "manual"
            && result
                .get(&format!("{family}.addresses"))
                .is_none_or(|s| s.is_empty())
        {
            return Err("Add an IP address and prefix for manual addressing.");
        }
    }
    Ok(result)
}
fn apply(config: &mut Config, options: &BTreeMap<String, String>) -> Result<(), Error> {
    for (key, value) in options {
        let (group, name) = key.split_once('.').ok_or("Invalid connection option.")?;
        let section = config.entry(group.to_owned()).or_default();
        let (name, v) = match name {
            "ssid" => (
                name,
                OwnedValue::try_from(Variant::from(value.as_bytes().to_vec()))
                    .map_err(|_| FAILURE)?,
            ),
            "route-metric" => (
                name,
                OwnedValue::from(value.parse::<i64>().map_err(|_| FAILURE)?),
            ),
            "mtu" | "powersave" => (
                name,
                OwnedValue::from(value.parse::<u32>().map_err(|_| FAILURE)?),
            ),
            "ip6-privacy" | "autoconnect-priority" => (
                name,
                OwnedValue::from(value.parse::<i32>().map_err(|_| FAILURE)?),
            ),
            "ignore-auto-dns" | "never-default" | "hidden" => {
                (name, OwnedValue::from(value == "yes"))
            }
            "addresses" => {
                section.remove("addresses");
                let mut addresses = Vec::<std::collections::HashMap<String, OwnedValue>>::new();
                for p in value.split(',').filter(|p| !p.is_empty()) {
                    let (ip, prefix) = p.split_once('/').ok_or(FAILURE)?;
                    let ip = ip.parse::<IpAddr>().map_err(|_| FAILURE)?.to_string();
                    addresses.push(std::collections::HashMap::from([
                        ("address".to_owned(), string(&ip)),
                        (
                            "prefix".to_owned(),
                            OwnedValue::from(prefix.parse::<u32>().map_err(|_| FAILURE)?),
                        ),
                    ]));
                }
                (
                    "address-data",
                    OwnedValue::try_from(Variant::from(addresses)).map_err(|_| FAILURE)?,
                )
            }
            "dns" | "dns-search" => {
                if name == "dns" {
                    section.remove("dns");
                }
                (
                    if name == "dns" { "dns-data" } else { name },
                    OwnedValue::try_from(Variant::from(
                        value
                            .split(',')
                            .filter(|s| !s.is_empty())
                            .map(str::to_owned)
                            .collect::<Vec<_>>(),
                    ))
                    .map_err(|_| FAILURE)?,
                )
            }
            _ => {
                if name == "gateway" {
                    section.remove("addresses");
                }
                (name, string(value))
            }
        };
        section.insert(name.to_owned(), v);
    }
    Ok(())
}
async fn call<B: serde::Serialize + zbus::zvariant::DynamicType>(
    bus: &Connection,
    path: &str,
    interface: &str,
    method: &str,
    body: &B,
) -> Result<zbus::Message, Error> {
    let result = tokio::time::timeout(
        Duration::from_secs(10),
        bus.call_method(Some(NM), path, Some(interface), method, body),
    )
    .await
    .map_err(|_| FAILURE)?
    .map_err(|_| FAILURE)?;
    if result.body().len() > runtime_limit() {
        return Err(FAILURE);
    }
    Ok(result)
}
fn runtime_limit() -> usize {
    crate::protocol::LIMIT
}
fn join_ssid(data: &Value) -> Result<Vec<u8>, Error> {
    const INVALID_SSID: &str = "Enter a network name of 1–32 bytes.";
    let bytes = match data.get("ssidBytes") {
        Some(raw) => raw
            .as_array()
            .filter(|values| (1..=32).contains(&values.len()))
            .ok_or(INVALID_SSID)?
            .iter()
            .map(|v| {
                v.as_u64()
                    .and_then(|n| u8::try_from(n).ok())
                    .ok_or(INVALID_SSID)
            })
            .collect::<Result<Vec<_>, _>>()?,
        None => text(data, "ssid")?.as_bytes().to_vec(),
    };
    if !(1..=32).contains(&bytes.len()) {
        return Err(INVALID_SSID);
    }
    Ok(bytes)
}

fn join_bssid(data: &Value) -> Result<Option<&str>, Error> {
    let Some(value) = data.get("bssid") else {
        return Ok(None);
    };
    let bssid = value.as_str().ok_or("Invalid Wi-Fi access point.")?;
    if bssid.len() != 17
        || !bssid.bytes().enumerate().all(|(i, c)| {
            if i % 3 == 2 {
                c == b':'
            } else {
                c.is_ascii_hexdigit()
            }
        })
    {
        return Err("Invalid Wi-Fi access point.");
    }
    Ok(Some(bssid))
}

async fn join(data: &Value) -> Result<Value, Error> {
    let ssid = join_ssid(data)?;
    let security = text(data, "security")?;
    let password = data.get("password").and_then(Value::as_str).unwrap_or("");
    if !["open", "wpa-psk", "sae", "owe"].contains(&security) {
        return Err("This network needs a setup method that Vela does not yet support.");
    }
    if ["wpa-psk", "sae"].contains(&security) && !password_valid(password, security) {
        return Err("Check the Wi-Fi password length (usually 8–63 characters).");
    }
    let device = text(data, "device")?;
    let bssid = join_bssid(data)?;
    let name = String::from_utf8_lossy(&ssid).replace('\0', "\u{fffd}");
    let id = String::from_utf8(runtime::read(std::path::Path::new(
        "/proc/sys/kernel/random/uuid",
    ))?)
    .map_err(|_| FAILURE)?
    .trim()
    .to_owned();
    let mut config = Config::from([
        (
            "connection".into(),
            BTreeMap::from([
                ("id".into(), string(&name)),
                ("uuid".into(), string(&id)),
                ("type".into(), string("802-11-wireless")),
                ("autoconnect".into(), OwnedValue::from(false)),
            ]),
        ),
        (
            "802-11-wireless".into(),
            BTreeMap::from([
                (
                    "ssid".into(),
                    OwnedValue::try_from(Variant::from(ssid)).map_err(|_| FAILURE)?,
                ),
                ("mode".into(), string("infrastructure")),
            ]),
        ),
        (
            "ipv4".into(),
            BTreeMap::from([("method".into(), string("auto"))]),
        ),
        (
            "ipv6".into(),
            BTreeMap::from([("method".into(), string("auto"))]),
        ),
    ]);
    if security != "open" {
        let s = config.entry("802-11-wireless-security".into()).or_default();
        s.insert("key-mgmt".into(), string(security));
        if security != "owe" {
            s.insert("psk".into(), string(password));
        }
    }
    let bus = Connection::system().await.map_err(|_| FAILURE)?;
    call(
        &bus,
        "/org/freedesktop/NetworkManager/Settings",
        SETTINGS,
        "AddConnection",
        &(config,),
    )
    .await?;
    let mut activation = vec!["connection", "up", "uuid", &id, "ifname", device];
    if let Some(bssid) = bssid {
        activation.extend(["ap", bssid]);
    }
    ConnectionAction::Join.run(&activation).await?;
    let autoconnect = runtime::command(
        "nmcli",
        &[
            "--wait",
            "5",
            "connection",
            "modify",
            "uuid",
            &id,
            "connection.autoconnect",
            "yes",
        ],
        6,
    )
    .await;
    if autoconnect.is_err() {
        return Ok(serde_json::json!({
            "notice": "Connected. Check automatic connection in this network's settings."
        }));
    }
    Ok(serde_json::json!({}))
}
async fn save(data: &Value) -> Result<(), Error> {
    let id = text(data, "uuid")?;
    let kind = profile_type(id).await?;
    let empty = serde_json::json!({});
    let options = options(data.get("options").unwrap_or(&empty), &kind)?;
    if options.contains_key("802-11-wireless-security.key-mgmt") {
        let current = nm(&[
            "-g",
            "802-11-wireless-security.key-mgmt",
            "connection",
            "show",
            "uuid",
            id,
        ])
        .await?;
        if !["wpa-psk", "sae"].contains(&current.trim()) {
            return Err("Security type changes are available for personal Wi-Fi networks only.");
        }
    }
    let name = text(data, "name")?.trim();
    if name.is_empty() || name.chars().count() > 128 {
        return Err("Enter a connection name (up to 128 characters).");
    }
    let auto = data["autoconnect"]
        .as_bool()
        .ok_or("Invalid connection options.")?;
    let metered = text(data, "metered")?;
    let meter = match metered {
        "unknown" => 0u32,
        "yes" => 1,
        "no" => 2,
        _ => return Err("Invalid connection options."),
    };
    let password = data.get("password").and_then(Value::as_str).unwrap_or("");
    if password.is_empty() {
        let mut args = vec![
            "connection",
            "modify",
            "uuid",
            id,
            "connection.id",
            name,
            "connection.autoconnect",
            if auto { "yes" } else { "no" },
            "connection.metered",
            metered,
        ];
        for (key, value) in &options {
            args.extend([key.as_str(), value.as_str()]);
        }
        return run(&args).await;
    }
    let bus = Connection::system().await.map_err(|_| FAILURE)?;
    let path: OwnedObjectPath = call(
        &bus,
        "/org/freedesktop/NetworkManager/Settings",
        SETTINGS,
        "GetConnectionByUuid",
        &(id,),
    )
    .await?
    .body()
    .deserialize()
    .map_err(|_| FAILURE)?;
    let mut config: Config = call(&bus, path.as_str(), PROFILE, "GetSettings", &())
        .await?
        .body()
        .deserialize()
        .map_err(|_| FAILURE)?;
    let old_security = config
        .get("802-11-wireless-security")
        .and_then(|s| s.get("key-mgmt"))
        .and_then(|v| <&str>::try_from(v).ok())
        .unwrap_or("");
    let security = options
        .get("802-11-wireless-security.key-mgmt")
        .map(String::as_str)
        .unwrap_or(old_security);
    if !["wpa-psk", "sae"].contains(&security) || !password_valid(password, security) {
        return Err(
            "Check the Wi-Fi password; this editor supports personal Wi-Fi passwords only.",
        );
    }
    let secrets: Config = call(
        &bus,
        path.as_str(),
        PROFILE,
        "GetSecrets",
        &("802-11-wireless-security",),
    )
    .await?
    .body()
    .deserialize()
    .map_err(|_| FAILURE)?;
    for (key, values) in secrets {
        config.entry(key).or_default().extend(values);
    }
    config
        .entry("802-11-wireless-security".into())
        .or_default()
        .insert("psk".into(), string(password));
    let connection = config.entry("connection".into()).or_default();
    connection.insert("id".into(), string(name));
    connection.insert("autoconnect".into(), OwnedValue::from(auto));
    connection.insert("metered".into(), OwnedValue::from(meter));
    apply(&mut config, &options)?;
    call(&bus, path.as_str(), PROFILE, "Update", &(config,)).await?;
    Ok(())
}
pub async fn action(data: Value) -> Result<Value, Error> {
    match text(&data, "action")? {
        "join" => return join(&data).await,
        "save" => save(&data).await?,
        "connect" => {
            let id = text(&data, "uuid")?;
            let connection = if profile_type(id).await? == "802-11-wireless" {
                ConnectionAction::Wifi
            } else {
                ConnectionAction::Wired
            };
            let mut activation = vec!["connection", "up", "uuid", id];
            if data.get("device").is_some() {
                activation.extend(["ifname", text(&data, "device")?]);
            }
            connection.run(&activation).await?;
        }
        "forget" => {
            let id = text(&data, "uuid")?;
            profile_type(id).await?;
            run(&["connection", "delete", "uuid", id]).await?;
        }
        "disconnect" => {
            ConnectionAction::Disconnect
                .run(&["device", "disconnect", text(&data, "device")?])
                .await?
        }
        "wired" => {
            ConnectionAction::Wired
                .run(&["device", "connect", text(&data, "device")?])
                .await?
        }
        "scan" => run(&["device", "wifi", "rescan", "ifname", text(&data, "device")?]).await?,
        "radio" => {
            run(&[
                "radio",
                "wifi",
                if data["enabled"].as_bool().ok_or("Invalid radio option.")? {
                    "on"
                } else {
                    "off"
                },
            ])
            .await?
        }
        _ => return Err("Unsupported network action."),
    }
    Ok(serde_json::json!({}))
}
#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;
    #[test]
    fn credentials_and_options() {
        assert!(!password_valid("short", "wpa-psk"));
        assert!(password_valid("x", "sae"));
        assert!(options(&json!({"ipv4.addresses":"::1/64"}), "802-11-wireless").is_err());
        assert!(options(&json!({"ipv4.method":"manual"}), "802-11-wireless").is_err());
        assert!(options(&json!({"802-11-wireless.ssid":"test"}), "802-3-ethernet").is_err());
        let o = options(
            &json!({"ipv4.method":"disabled","ipv4.dns":"1.1.1.1"}),
            "802-11-wireless",
        )
        .unwrap();
        assert_eq!(o["ipv4.dns"], "");
    }
    #[test]
    fn dbus_edits_preserve_unknown_fields() {
        let mut c = Config::from([(
            "ipv4".into(),
            BTreeMap::from([
                ("vendor".into(), string("preserve")),
                ("addresses".into(), string("old")),
            ]),
        )]);
        let o = options(
            &json!({"ipv4.addresses":"10.0.0.2/24","ipv4.dns":"1.1.1.1"}),
            "802-3-ethernet",
        )
        .unwrap();
        apply(&mut c, &o).unwrap();
        assert!(c["ipv4"].contains_key("vendor"));
        assert!(!c["ipv4"].contains_key("addresses"));
        assert!(c["ipv4"].contains_key("address-data"));
    }
}
