use crate::{
    network_state::*,
    protocol::{LIMIT, Output, state, status},
};
use futures_util::{FutureExt, StreamExt};
use serde_json::Value;
use std::{
    collections::{BTreeMap, BTreeSet},
    time::Duration,
};
use tokio::time::{Instant, timeout_at};
use zbus::{
    Connection, Message, MessageStream,
    zvariant::{OwnedObjectPath, OwnedValue},
};
const OM: &str = "org.freedesktop.DBus.ObjectManager";
const PROPS: &str = "org.freedesktop.DBus.Properties";
type Properties = BTreeMap<String, OwnedValue>;
type Interfaces = BTreeMap<String, Properties>;
type Inventory = std::collections::HashMap<OwnedObjectPath, Interfaces>;

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
enum Change {
    Ignored,
    Batched,
    Immediate,
}

fn connection_interface(interface: &str) -> bool {
    matches!(interface, DEVICE | ACTIVE | CONNECTION)
}

fn connection_property(interface: &str, property: &str) -> bool {
    connection_interface(interface)
        || matches!(
            (interface, property),
            (
                NM,
                "WirelessEnabled" | "WirelessHardwareEnabled" | "ActiveConnections"
            ) | (WIRELESS, "ActiveAccessPoint")
        )
}
fn flatten(v: Value) -> Value {
    match v {
        Value::Object(mut o)
            if o.len() == 2 && o.contains_key("signature") && o.contains_key("value") =>
        {
            flatten(o.remove("value").unwrap())
        }
        Value::Object(o) => Value::Object(o.into_iter().map(|(k, v)| (k, flatten(v))).collect()),
        Value::Array(a) => Value::Array(a.into_iter().map(flatten).collect()),
        v => v,
    }
}
fn properties(p: Properties) -> Result<Value, ()> {
    Ok(flatten(serde_json::to_value(p).map_err(|_| ())?))
}
fn interfaces(i: Interfaces) -> Result<BTreeMap<String, Value>, ()> {
    i.into_iter()
        .map(|(k, v)| Ok((k, properties(v)?)))
        .collect()
}
async fn call<B: serde::Serialize + zbus::zvariant::DynamicType>(
    c: &Connection,
    path: &str,
    interface: &str,
    method: &str,
    body: &B,
) -> Result<Message, ()> {
    let result = tokio::time::timeout(
        Duration::from_secs(3),
        c.call_method(Some(NM), path, Some(interface), method, body),
    )
    .await
    .map_err(|_| ())?
    .map_err(|_| ())?;
    if result.body().len() > LIMIT {
        return Err(());
    }
    Ok(result)
}
#[derive(Default)]
pub struct Cache {
    pub objects: Objects,
    pub profiles: BTreeMap<String, Value>,
    dirty_profiles: BTreeSet<String>,
    dirty_properties: BTreeSet<(String, String)>,
}
impl Cache {
    fn remove(&mut self, path: &str) {
        self.profiles.remove(path);
        self.dirty_profiles.remove(path);
        if let Some(i) = self.objects.get_mut(path) {
            i.remove(CONNECTION);
        }
    }
    fn signal(&mut self, m: Message, owner: &str) -> Result<Change, ()> {
        let h = m.header();
        if h.message_type() != zbus::message::Type::Signal {
            return Ok(Change::Ignored);
        }
        if m.body().len() > LIMIT {
            return Err(());
        }
        let member = h.member().map(|v| v.as_str()).unwrap_or("");
        let interface = h.interface().map(|v| v.as_str()).unwrap_or("");
        if interface == "org.freedesktop.DBus"
            && member == "NameOwnerChanged"
            && h.sender().map(|v| v.as_str()) == Some("org.freedesktop.DBus")
        {
            let (name, _, _): (String, String, String) = m.body().deserialize().map_err(|_| ())?;
            if name == NM {
                return Err(());
            }
        }
        if h.sender().map(|v| v.as_str()) != Some(owner) {
            return Ok(Change::Ignored);
        }
        let path = h.path().map(|p| p.as_str()).unwrap_or("").to_owned();
        let immediate = match (interface, member) {
            (OM, "InterfacesAdded") => {
                let (p, i): (OwnedObjectPath, Interfaces) =
                    m.body().deserialize().map_err(|_| ())?;
                let p = p.to_string();
                if i.contains_key(CONNECTION) {
                    self.dirty_profiles.insert(p.clone());
                }
                let immediate = i.keys().any(|key| connection_interface(key));
                self.objects.entry(p).or_default().extend(interfaces(i)?);
                immediate
            }
            (OM, "InterfacesRemoved") => {
                let (p, i): (OwnedObjectPath, Vec<String>) =
                    m.body().deserialize().map_err(|_| ())?;
                let p = p.to_string();
                let immediate = i.iter().any(|key| connection_interface(key));
                for interface in i {
                    if interface == CONNECTION {
                        self.remove(&p);
                    }
                    if let Some(v) = self.objects.get_mut(&p) {
                        v.remove(&interface);
                    }
                    self.dirty_properties.remove(&(p.clone(), interface));
                }
                if self.objects.get(&p).is_some_and(|v| v.is_empty()) {
                    self.objects.remove(&p);
                }
                immediate
            }
            (PROPS, "PropertiesChanged") => {
                let (i, p, invalidated): (String, Properties, Vec<String>) =
                    m.body().deserialize().map_err(|_| ())?;
                let immediate = p
                    .keys()
                    .chain(&invalidated)
                    .any(|key| connection_property(&i, key));
                let cached = self
                    .objects
                    .entry(path.clone())
                    .or_default()
                    .entry(i.clone())
                    .or_insert_with(|| serde_json::json!({}));
                let object = cached.as_object_mut().ok_or(())?;
                let Value::Object(changed) = properties(p)? else {
                    return Err(());
                };
                object.extend(changed);
                for k in &invalidated {
                    object.remove(k);
                }
                if !invalidated.is_empty() {
                    self.dirty_properties.insert((path.clone(), i.clone()));
                }
                if i == CONNECTION {
                    self.dirty_profiles.insert(path);
                }
                immediate
            }
            (CONNECTION, "Updated") => {
                self.dirty_profiles.insert(path);
                true
            }
            (CONNECTION, "Removed") => {
                self.remove(&path);
                true
            }
            ("org.freedesktop.NetworkManager.Settings", "NewConnection") => {
                let p: OwnedObjectPath = m.body().deserialize().map_err(|_| ())?;
                self.objects
                    .entry(p.to_string())
                    .or_default()
                    .entry(CONNECTION.into())
                    .or_insert(Value::Null);
                self.dirty_profiles.insert(p.to_string());
                true
            }
            _ => return Ok(Change::Ignored),
        };
        if self.objects.len() > 8192
            || self.dirty_profiles.len() > 8192
            || self.dirty_properties.len() > 16384
        {
            return Err(());
        }
        Ok(if immediate {
            Change::Immediate
        } else {
            Change::Batched
        })
    }
    async fn read_one(&mut self, c: &Connection) -> Result<bool, ()> {
        if let Some((p, i)) = self.dirty_properties.pop_first() {
            if self.objects.get(&p).is_some_and(|v| v.contains_key(&i)) {
                let reply = call(c, &p, PROPS, "GetAll", &i).await?;
                let props: Properties = reply.body().deserialize().map_err(|_| ())?;
                self.objects
                    .get_mut(&p)
                    .ok_or(())?
                    .insert(i, properties(props)?);
            }
            return Ok(true);
        }
        if let Some(p) = self.dirty_profiles.pop_first() {
            if self
                .objects
                .get(&p)
                .is_some_and(|v| v.contains_key(CONNECTION))
            {
                let reply = call(c, &p, CONNECTION, "GetSettings", &()).await?;
                let mut settings: Interfaces = reply.body().deserialize().map_err(|_| ())?;
                // Discard all unknown and secret settings before JSON conversion.
                let mut allow: BTreeMap<String, BTreeSet<String>> = BTreeMap::new();
                for key in option_keys().into_iter().chain(
                    [
                        "connection.uuid",
                        "connection.id",
                        "connection.type",
                        "connection.autoconnect",
                        "connection.metered",
                        "ipv4.address-data",
                        "ipv6.address-data",
                        "ipv4.dns-data",
                        "ipv6.dns-data",
                    ]
                    .map(String::from),
                ) {
                    let (g, k) = key.split_once('.').unwrap();
                    allow.entry(g.into()).or_default().insert(k.into());
                }
                settings.retain(|g, values| {
                    if let Some(keys) = allow.get(g) {
                        values.retain(|k, _| keys.contains(k));
                        true
                    } else {
                        false
                    }
                });
                self.profiles.insert(
                    p,
                    profile(&serde_json::to_value(interfaces(settings)?).map_err(|_| ())?),
                );
            }
            return Ok(true);
        }
        Ok(false)
    }
}
pub async fn run(out: &Output) -> Result<(), ()> {
    let mut c = tokio::time::timeout(Duration::from_secs(3), Connection::system())
        .await
        .map_err(|_| ())?
        .map_err(|_| ())?;
    c.set_max_queued(1024);
    let mut events = MessageStream::from(&c);
    for rule in [
        format!("type='signal',sender='{NM}'"),
        format!(
            "type='signal',sender='org.freedesktop.DBus',interface='org.freedesktop.DBus',member='NameOwnerChanged',arg0='{NM}'"
        ),
    ] {
        tokio::time::timeout(
            Duration::from_secs(3),
            c.call_method(
                Some("org.freedesktop.DBus"),
                "/org/freedesktop/DBus",
                Some("org.freedesktop.DBus"),
                "AddMatch",
                &rule,
            ),
        )
        .await
        .map_err(|_| ())?
        .map_err(|_| ())?;
    }
    let owner: String = tokio::time::timeout(
        Duration::from_secs(3),
        c.call_method(
            Some("org.freedesktop.DBus"),
            "/org/freedesktop/DBus",
            Some("org.freedesktop.DBus"),
            "GetNameOwner",
            &NM,
        ),
    )
    .await
    .map_err(|_| ())?
    .map_err(|_| ())?
    .body()
    .deserialize()
    .map_err(|_| ())?;
    let inventory: Inventory = call(&c, "/org/freedesktop", OM, "GetManagedObjects", &())
        .await?
        .body()
        .deserialize()
        .map_err(|_| ())?;
    if inventory.len() > 8192 {
        return Err(());
    }
    let mut cache = Cache::default();
    for (p, i) in inventory {
        if i.contains_key(CONNECTION) {
            cache.dirty_profiles.insert(p.to_string());
        }
        cache.objects.insert(p.to_string(), interfaces(i)?);
    }
    let mut last = Value::Null;
    let mut ready = false;
    loop {
        // Drain queued signals after every awaited read, before publishing. This
        // prevents a profile removed during GetSettings from being resurrected.
        for _ in 0..1024 {
            match events.next().now_or_never() {
                Some(Some(m)) => {
                    cache.signal(m.map_err(|_| ())?, &owner)?;
                }
                Some(None) => return Err(()),
                None => break,
            }
        }
        if cache.read_one(&c).await? {
            continue;
        }
        let current = snapshot(&cache.objects, &cache.profiles);
        if current != last {
            state(out, "network", current.clone()).await?;
            last = current;
        }
        if !ready {
            status(out, "network", true).await?;
            ready = true;
        }
        wait_for_update(&mut cache, &mut events, &owner).await?;
    }
}

async fn wait_for_update(
    cache: &mut Cache,
    events: &mut MessageStream,
    owner: &str,
) -> Result<(), ()> {
    let mut deadline = None;
    loop {
        let message = if let Some(deadline) = deadline {
            if Instant::now() >= deadline {
                return Ok(());
            }
            match timeout_at(deadline, events.next()).await {
                Ok(message) => message,
                Err(_) => return Ok(()),
            }
        } else {
            events.next().await
        };
        match cache.signal(message.ok_or(())?.map_err(|_| ())?, owner)? {
            Change::Immediate => return Ok(()),
            Change::Batched => {
                deadline.get_or_insert_with(|| Instant::now() + Duration::from_millis(200));
            }
            Change::Ignored => {}
        }
    }
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn connection_updates_bypass_scan_batching() {
        for (interface, property) in [
            (NM, "WirelessEnabled"),
            (NM, "WirelessHardwareEnabled"),
            (NM, "ActiveConnections"),
            (ACTIVE, "State"),
            (DEVICE, "ActiveConnection"),
            (WIRELESS, "ActiveAccessPoint"),
        ] {
            assert!(connection_property(interface, property));
        }
        for (interface, property) in [(AP, "Strength"), (AP, "LastSeen"), (WIRELESS, "LastScan")] {
            assert!(!connection_property(interface, property));
        }
    }

    #[test]
    fn removal_discards_pending_read() {
        let mut c = Cache::default();
        c.profiles
            .insert("/p".into(), serde_json::json!({"name":"old"}));
        c.dirty_profiles.insert("/p".into());
        c.remove("/p");
        assert!(c.profiles.is_empty());
        assert!(c.dirty_profiles.is_empty());
    }
    #[test]
    fn projection_discards_credentials() {
        let p = profile(
            &serde_json::json!({"connection":{"id":"test","uuid":"a","type":"802-11-wireless"},"802-11-wireless":{"ssid":[65,66]},"802-11-wireless-security":{"key-mgmt":"sae","psk":"SECRET"},"vpn":{"secrets":"SECRET"},"ipv4":{"address-data":[{"address":"10.0.0.1","prefix":24}]}}),
        );
        assert!(!p.to_string().contains("SECRET"));
        assert_eq!(p["ssid"], "AB");
        assert_eq!(p["options"]["ipv4.addresses"], "10.0.0.1/24");
        assert_eq!(p["autoconnect"], true);
    }
}

#[cfg(test)]
mod signal_tests {
    use super::*;
    use serde_json::json;
    fn signal<B: serde::Serialize + zbus::zvariant::DynamicType>(
        interface: &str,
        member: &str,
        body: &B,
    ) -> Message {
        Message::signal("/profile", interface, member)
            .unwrap()
            .sender(":1.42")
            .unwrap()
            .build(body)
            .unwrap()
    }
    #[test]
    fn external_updates_removal_and_invalidated_properties() {
        let mut c = Cache::default();
        c.objects.insert(
            "/profile".into(),
            BTreeMap::from([
                (CONNECTION.into(), json!({})),
                (NM.into(), json!({"Connectivity":4})),
            ]),
        );
        c.profiles.insert("/profile".into(), json!({"name":"old"}));
        c.signal(signal(CONNECTION, "Updated", &()), ":1.42")
            .unwrap();
        assert!(c.dirty_profiles.contains("/profile"));
        c.signal(signal(CONNECTION, "Removed", &()), ":1.42")
            .unwrap();
        assert!(c.profiles.is_empty());
        assert!(c.dirty_profiles.is_empty());
        let p: Properties = BTreeMap::from([("WirelessEnabled".into(), OwnedValue::from(true))]);
        c.signal(
            signal(PROPS, "PropertiesChanged", &(NM, p, vec!["Connectivity"])),
            ":1.42",
        )
        .unwrap();
        assert!(c.objects["/profile"][NM]["Connectivity"].is_null());
        assert_eq!(c.objects["/profile"][NM]["WirelessEnabled"], true);
        assert!(c.dirty_properties.contains(&("/profile".into(), NM.into())));
    }
    #[test]
    fn burst_coalesces_dirty_reads_and_rejects_foreign_sender() {
        let mut c = Cache::default();
        for _ in 0..100 {
            c.signal(signal(CONNECTION, "Updated", &()), ":1.42")
                .unwrap();
        }
        assert_eq!(c.dirty_profiles.len(), 1);
        assert_eq!(
            c.signal(signal(CONNECTION, "Removed", &()), ":1.99")
                .unwrap(),
            Change::Ignored
        );
        assert_eq!(c.dirty_profiles.len(), 1);
        let owner = Message::signal(
            "/org/freedesktop/DBus",
            "org.freedesktop.DBus",
            "NameOwnerChanged",
        )
        .unwrap()
        .sender("org.freedesktop.DBus")
        .unwrap()
        .build(&(NM, ":1.42", ":1.43"))
        .unwrap();
        assert!(c.signal(owner, ":1.42").is_err());
        assert!(Cache::default().objects.is_empty());
    }
}
