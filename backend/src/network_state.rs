//! Pure NetworkManager projection. Settings are allowlisted before entering cache.
use serde_json::{Value, json};
use std::collections::{BTreeMap, BTreeSet};
pub const NM: &str = "org.freedesktop.NetworkManager";
pub const ROOT: &str = "/org/freedesktop/NetworkManager";
pub const CONNECTION: &str = "org.freedesktop.NetworkManager.Settings.Connection";
pub const DEVICE: &str = "org.freedesktop.NetworkManager.Device";
pub const WIRELESS: &str = "org.freedesktop.NetworkManager.Device.Wireless";
pub const AP: &str = "org.freedesktop.NetworkManager.AccessPoint";
pub const ACTIVE: &str = "org.freedesktop.NetworkManager.Connection.Active";
pub type Objects = BTreeMap<String, BTreeMap<String, Value>>;
pub fn text(v: &Value) -> &str {
    v.as_str().unwrap_or("")
}
pub fn num(v: &Value) -> i64 {
    v.as_i64().unwrap_or(0)
}
fn list(v: &Value) -> Vec<Value> {
    v.as_array().cloned().unwrap_or_default()
}
pub fn ssid(v: &Value) -> String {
    String::from_utf8_lossy(&ssid_bytes(v)).into_owned()
}
fn ssid_bytes(v: &Value) -> Vec<u8> {
    match v {
        Value::String(s) => s.as_bytes().to_vec(),
        Value::Array(values) => values.iter().map(|v| num(v) as u8).collect(),
        _ => Vec::new(),
    }
}
fn add_raw_ssid(row: &mut Value, bytes: &[u8]) {
    if bytes.contains(&0) || std::str::from_utf8(bytes).is_err() {
        row["ssidBytes"] = json!(bytes);
    }
}
pub fn option_keys() -> Vec<String> {
    let mut keys = vec![
        "connection.autoconnect-priority".into(),
        "ipv6.ip6-privacy".into(),
    ];
    for family in ["ipv4", "ipv6"] {
        for key in [
            "method",
            "addresses",
            "gateway",
            "dns",
            "dns-search",
            "ignore-auto-dns",
            "never-default",
            "route-metric",
        ] {
            keys.push(format!("{family}.{key}"));
        }
    }
    for group in ["802-11-wireless", "802-3-ethernet"] {
        for key in ["mtu", "cloned-mac-address"] {
            keys.push(format!("{group}.{key}"));
        }
    }
    for key in ["ssid", "hidden", "band", "powersave"] {
        keys.push(format!("802-11-wireless.{key}"));
    }
    keys.push("802-11-wireless-security.key-mgmt".into());
    keys
}
pub fn profile(s: &Value) -> Value {
    let c = &s["connection"];
    let w = &s["802-11-wireless"];
    let security = text(&s["802-11-wireless-security"]["key-mgmt"]);
    let mut options = BTreeMap::new();
    for key in option_keys() {
        let (group, name) = key.split_once('.').unwrap();
        let section = &s[group];
        let v = &section[name];
        let value = match name {
            "addresses" => Some(
                list(&section["address-data"])
                    .iter()
                    .map(|a| format!("{}/{}", text(&a["address"]), num(&a["prefix"])))
                    .collect::<Vec<_>>()
                    .join(","),
            ),
            "dns" => Some(
                if section["dns-data"].is_array() {
                    list(&section["dns-data"])
                        .iter()
                        .map(|v| text(v).to_owned())
                        .collect::<Vec<_>>()
                } else {
                    list(&section["dns"])
                        .iter()
                        .filter_map(|v| {
                            if group == "ipv4" {
                                Some(
                                    std::net::Ipv4Addr::from((num(v) as u32).to_ne_bytes())
                                        .to_string(),
                                )
                            } else {
                                let bytes: Vec<u8> = list(v).iter().map(|v| num(v) as u8).collect();
                                <[u8; 16]>::try_from(bytes)
                                    .ok()
                                    .map(|b| std::net::Ipv6Addr::from(b).to_string())
                            }
                        })
                        .collect()
                }
                .join(","),
            ),
            "dns-search" => Some(list(v).iter().map(text).collect::<Vec<_>>().join(",")),
            _ if v.is_null() => None,
            "ssid" => Some(ssid(v)),
            _ if v.is_boolean() => Some(if v == true { "yes" } else { "no" }.to_owned()),
            _ if v.is_string() => Some(text(v).to_owned()),
            _ => Some(v.to_string()),
        };
        if let Some(value) = value {
            options.insert(key, value);
        }
    }
    let mut row = json!({"uuid":text(&c["uuid"]),"name":text(&c["id"]),"type":text(&c["type"]),"ssid":ssid(&w["ssid"]),"device":"", "autoconnect":c["autoconnect"].as_bool().unwrap_or(true),"metered":match num(&c["metered"]) {1=>"yes",2=>"no",_=>"unknown"},"personal":matches!(security,"wpa-psk"|"sae"),"security":security,"options":options});
    add_raw_ssid(&mut row, &ssid_bytes(&w["ssid"]));
    row
}
fn device_state(v: &Value) -> &'static str {
    match num(v) {
        0 => "unknown",
        10 => "unmanaged",
        20 => "unavailable",
        30 => "disconnected",
        100 => "connected",
        110 => "disconnecting",
        120 => "failed",
        _ => "connecting",
    }
}
fn objects<'a>(o: &'a Objects, i: &'a str) -> impl Iterator<Item = (&'a String, &'a Value)> {
    o.iter().filter_map(move |(p, v)| v.get(i).map(|v| (p, v)))
}
fn get<'a>(o: &'a Objects, p: &str, i: &str) -> &'a Value {
    o.get(p).and_then(|v| v.get(i)).unwrap_or(&Value::Null)
}

const AP_PRIVACY: i64 = 1;
const AP_PSK: i64 = 0x100;
const AP_8021X: i64 = 0x200;
const AP_SAE: i64 = 0x400;
const AP_OWE: i64 = 0x800 | 0x1000;
const AP_SUITE_B: i64 = 0x2000;

struct ApSecurity {
    privacy: bool,
    wpa: i64,
    rsn: i64,
}
impl ApSecurity {
    fn from_ap(ap: &Value) -> Self {
        Self {
            privacy: num(&ap["Flags"]) & AP_PRIVACY != 0,
            wpa: num(&ap["WpaFlags"]),
            rsn: num(&ap["RsnFlags"]),
        }
    }
    fn label_and_join_method(&self) -> (&'static str, &'static str) {
        let flags = self.wpa | self.rsn;
        match flags {
            _ if flags & AP_SUITE_B != 0 => ("WPA3 Enterprise", ""),
            _ if self.rsn & AP_8021X != 0 => ("WPA2 Enterprise", ""),
            _ if self.wpa & AP_8021X != 0 => ("WPA Enterprise", ""),
            _ if flags & AP_SAE != 0 && flags & AP_PSK != 0 => ("WPA2/WPA3 Personal", "sae"),
            _ if flags & AP_SAE != 0 => ("WPA3 Personal", "sae"),
            _ if flags & AP_OWE != 0 => ("Enhanced Open", "owe"),
            _ if self.rsn & AP_PSK != 0 => ("WPA2 Personal", "wpa-psk"),
            _ if self.wpa & AP_PSK != 0 => ("WPA Personal", "wpa-psk"),
            0 if self.privacy => ("WEP", ""),
            0 => ("Open network", "open"),
            _ => ("Unknown security", ""),
        }
    }
    fn matches_key_management(&self, method: &str) -> bool {
        let flags = self.wpa | self.rsn;
        match method {
            "" => !self.privacy && flags == 0,
            "none" | "ieee8021x" => self.privacy && flags == 0,
            // NetworkManager's WPA-PSK setting supports both PSK and SAE.
            "wpa-psk" => flags & AP_PSK != 0 || self.rsn & AP_SAE != 0,
            "sae" => flags & AP_SAE != 0,
            "owe" => flags & AP_OWE != 0,
            "wpa-eap" => flags & AP_8021X != 0,
            "wpa-eap-suite-b-192" => self.rsn & AP_SUITE_B != 0,
            _ => false,
        }
    }
}

fn nearby_networks<'a>(
    objects: &Objects,
    wireless: &Value,
    active_uuid: &str,
    profiles: impl Iterator<Item = &'a Value>,
) -> Vec<Value> {
    use std::{cmp::Reverse, fmt::Write};

    let mut saved = BTreeMap::<Vec<u8>, Vec<&Value>>::new();
    for profile in profiles.filter(|p| p["type"] == "802-11-wireless") {
        let bytes = ssid_bytes(profile.get("ssidBytes").unwrap_or(&profile["ssid"]));
        saved.entry(bytes).or_default().push(profile);
    }
    let rank = |row: &Value| {
        (
            row["active"].as_bool().unwrap_or(false),
            !text(&row["uuid"]).is_empty(),
            num(&row["signal"]),
        )
    };
    let mut networks = BTreeMap::<(Vec<u8>, &str), Value>::new();
    for path in list(&wireless["AccessPoints"]) {
        let ap = get(objects, text(&path), AP);
        let bytes = ssid_bytes(&ap["Ssid"]);
        if bytes.is_empty() {
            continue;
        }
        let security = ApSecurity::from_ap(ap);
        let (label, join_method) = security.label_and_join_method();
        let active = path == wireless["ActiveAccessPoint"];
        let uuid = if active && !active_uuid.is_empty() {
            active_uuid
        } else {
            saved
                .get(&bytes)
                .into_iter()
                .flatten()
                .filter(|p| security.matches_key_management(text(&p["security"])))
                .max_by_key(|p| (text(&p["uuid"]) == active_uuid, Reverse(text(&p["uuid"]))))
                .map(|p| text(&p["uuid"]))
                .unwrap_or("")
        };
        let mut key = format!("{label}:");
        for byte in &bytes {
            let _ = write!(key, "{byte:02x}");
        }
        let mut row = json!({
            "key": key, "ssid": String::from_utf8_lossy(&bytes), "active": active,
            "signal": num(&ap["Strength"]), "security": label, "joinSecurity": join_method,
            "uuid": uuid,
        });
        if let Some(bssid) = ap["HwAddress"].as_str() {
            row["bssid"] = json!(bssid);
        }
        add_raw_ssid(&mut row, &bytes);
        let group = (bytes, label);
        if networks
            .get(&group)
            .is_none_or(|old| rank(&row) > rank(old))
        {
            networks.insert(group, row);
        }
    }
    let mut networks: Vec<Value> = networks.into_values().collect();
    networks.sort_by_key(|n| {
        (
            !n["active"].as_bool().unwrap_or(false),
            -num(&n["signal"]),
            text(&n["ssid"]).to_owned(),
        )
    });
    networks
}

pub fn snapshot(o: &Objects, saved_profiles: &BTreeMap<String, Value>) -> Value {
    let devices: Vec<Value> = objects(o, DEVICE).map(|(_,d)| { let a = get(o,text(&d["ActiveConnection"]),ACTIVE); json!({"name":text(&d["Interface"]),"type":match num(&d["DeviceType"]) {1=>"ethernet",2=>"wifi",16=>"tun",29=>"wireguard",30=>"wifi-p2p",32=>"loopback",_=>"other"},"state":device_state(&d["State"]),"connection":a["Id"].as_str().unwrap_or("--"),"uuid":text(&a["Uuid"])}) }).collect();
    let mut profiles: Vec<Value> = saved_profiles
        .values()
        .filter(|p| matches!(text(&p["type"]), "802-11-wireless" | "802-3-ethernet"))
        .cloned()
        .collect();
    profiles.sort_by_key(|p| text(&p["uuid"]).to_owned());
    for p in &mut profiles {
        p["device"] = json!(
            devices
                .iter()
                .filter(|d| d["uuid"] == p["uuid"])
                .map(|d| text(&d["name"]))
                .collect::<Vec<_>>()
                .join(",")
        );
    }
    let wifi = devices
        .iter()
        .find(|d| d["type"] == "wifi")
        .cloned()
        .unwrap_or(Value::Null);
    let radio = get(o, ROOT, NM);
    let hardware_enabled = radio["WirelessHardwareEnabled"].as_bool();
    let enabled =
        radio["WirelessEnabled"].as_bool().unwrap_or(false) && hardware_enabled != Some(false);
    let wifi_path = objects(o, DEVICE)
        .find(|(_, d)| !wifi.is_null() && d["Interface"] == wifi["name"])
        .map(|(path, _)| path.as_str())
        .unwrap_or("");
    let wireless = get(o, wifi_path, WIRELESS);
    let networks = if !wifi.is_null() && enabled {
        let available = get(o, wifi_path, DEVICE)["AvailableConnections"]
            .as_array()
            .map(|paths| paths.iter().map(text).collect::<BTreeSet<_>>());
        let candidates = saved_profiles
            .iter()
            .filter(|(path, _)| {
                available
                    .as_ref()
                    .is_none_or(|paths| paths.contains(path.as_str()))
            })
            .map(|(_, profile)| profile);
        nearby_networks(o, wireless, text(&wifi["uuid"]), candidates)
    } else {
        Vec::new()
    };
    let vpn_profiles: Vec<Value> = objects(o,ACTIVE).filter(|(_,a)| matches!(text(&a["Type"]),"vpn"|"wireguard")).map(|(_,a)| {
        let mut device = list(&a["Devices"]).iter().map(|p| text(&get(o,text(p),DEVICE)["Interface"])).collect::<Vec<_>>().join(",");
        if device.is_empty() { device = devices.iter().filter(|d| d["uuid"] == a["Uuid"]).map(|d| text(&d["name"])).collect::<Vec<_>>().join(","); }
        json!({"name":text(&a["Id"]),"uuid":text(&a["Uuid"]),"type":text(&a["Type"]),"device":device,"state":match num(&a["State"]) {1=>"connecting",2=>"active",3=>"disconnecting",4=>"disconnected",_=>"unknown"}})
    }).collect();
    let vpn_devices: Vec<Value> = devices
        .iter()
        .filter(|d| {
            matches!(text(&d["type"]), "tun" | "wireguard")
                || text(&d["name"]).starts_with("tun")
                || text(&d["name"]).starts_with("wg")
        })
        .map(|d| json!({"name":d["name"],"state":d["state"]}))
        .collect();
    let mut network = json!({"devices":devices,"wifi":wifi,"wifiEnabled":enabled,"profiles":profiles,"networks":networks,"connectivity":num(&radio["Connectivity"]),"lastScan":wireless["LastScan"].as_i64().unwrap_or(-1)});
    if let Some(hardware_enabled) = hardware_enabled {
        network["wifiHardwareEnabled"] = json!(hardware_enabled);
    }
    json!({"network":network,"vpn":{"visible":!vpn_profiles.is_empty() || vpn_devices.iter().any(|d| matches!(text(&d["state"]),"connecting"|"disconnecting"|"failed")),"profiles":vpn_profiles,"devices":vpn_devices}})
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn same_name_networks_match_only_compatible_available_profiles() {
        let mut objects = Objects::from([
            (
                ROOT.into(),
                BTreeMap::from([(NM.into(), json!({"WirelessEnabled": true}))]),
            ),
            (
                "/wifi".into(),
                BTreeMap::from([
                    (
                        DEVICE.into(),
                        json!({"Interface": "wlan0", "DeviceType": 2,
                    "AvailableConnections": ["/saved-open", "/saved-psk", "/saved-suite"]}),
                    ),
                    (
                        WIRELESS.into(),
                        json!({"AccessPoints": ["/open", "/secure", "/transition", "/enterprise", "/wep"]}),
                    ),
                ]),
            ),
        ]);
        for (path, flags, privacy) in [
            ("/open", 0, false),
            ("/secure", AP_PSK, true),
            ("/transition", AP_PSK | AP_SAE, true),
            ("/enterprise", AP_SUITE_B, true),
            ("/wep", 0, true),
        ] {
            objects.insert(
                path.into(),
                BTreeMap::from([(AP.into(), json!({
                    "Ssid": "Same name", "Strength": 75, "RsnFlags": flags, "Flags": i64::from(privacy),
                }))]),
            );
        }
        let profiles = [
            ("/saved-open", "open", ""),
            ("/saved-psk", "psk", "wpa-psk"),
            ("/saved-suite", "suite", "wpa-eap-suite-b-192"),
            ("/unavailable-psk", "first-psk", "wpa-psk"),
            ("/unavailable-wep", "wep", "none"),
        ]
        .into_iter()
        .map(|(path, uuid, security)| {
            (
                path.into(),
                profile(&json!({
                    "connection": {"uuid": uuid, "type": "802-11-wireless"},
                    "802-11-wireless": {"ssid": "Same name"},
                    "802-11-wireless-security": {"key-mgmt": security},
                })),
            )
        })
        .collect();
        let state = snapshot(&objects, &profiles);
        let networks = state["network"]["networks"].as_array().unwrap();
        assert_eq!(networks.len(), 5);
        let keys: BTreeSet<&str> = networks.iter().map(|n| text(&n["key"])).collect();
        assert_eq!(keys.len(), 5);
        for (label, uuid, join_method) in [
            ("Open network", "open", "open"),
            ("WPA2 Personal", "psk", "wpa-psk"),
            ("WPA2/WPA3 Personal", "psk", "sae"),
            ("WPA3 Enterprise", "suite", ""),
            ("WEP", "", ""),
        ] {
            let row = networks.iter().find(|n| n["security"] == label).unwrap();
            assert_eq!(row["uuid"], uuid, "{label}");
            assert_eq!(row["joinSecurity"], join_method, "{label}");
        }
    }

    #[test]
    fn ssid_matching_preserves_octets_that_display_the_same() {
        let objects = Objects::from([
            (
                "/one".into(),
                BTreeMap::from([(AP.into(), json!({"Ssid":[255]}))]),
            ),
            (
                "/two".into(),
                BTreeMap::from([(AP.into(), json!({"Ssid":[254]}))]),
            ),
        ]);
        let saved = profile(&json!({
            "connection": {"uuid": "saved", "type": "802-11-wireless"},
            "802-11-wireless": {"ssid": [255]},
        }));
        let networks = nearby_networks(
            &objects,
            &json!({"AccessPoints": ["/one", "/two"]}),
            "",
            [&saved].into_iter(),
        );
        assert_eq!(networks.len(), 2);
        assert_eq!(networks[0]["ssid"], networks[1]["ssid"]);
        assert_ne!(networks[0]["key"], networks[1]["key"]);
        assert_eq!(networks[0]["uuid"], "");
        assert_eq!(networks[1]["uuid"], "saved");
        assert_eq!(networks[1]["ssidBytes"], json!([255]));
    }

    #[test]
    fn python_behavioral_fixtures() {
        // Expected payloads captured from the existing Python behavioral fixtures.
        let cases: Value =
            serde_json::from_str(include_str!("../tests/fixtures/network.json")).unwrap();
        for case in cases.as_array().unwrap() {
            let objects: Objects = serde_json::from_value(case["objects"].clone()).unwrap();
            let profiles = case["settings"]
                .as_object()
                .unwrap()
                .iter()
                .map(|(p, s)| (p.clone(), profile(s)))
                .collect();
            assert_eq!(
                snapshot(&objects, &profiles),
                case["expected"],
                "{}",
                case["name"]
            );
        }
    }
}
