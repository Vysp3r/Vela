//! On-demand power controls. Read back changes through the owning D-Bus service.
use crate::{protocol::LIMIT, runtime::Error};
use serde::{Deserialize, Serialize};
use serde_json::Value;
use std::{collections::HashMap, time::Duration};
use tokio::time::timeout;
use zbus::{
    Connection, Message, Proxy,
    proxy::{CacheProperties, MethodFlags},
    zvariant::{OwnedObjectPath, OwnedValue, Value as Variant},
};

const UPOWER: &str = "org.freedesktop.UPower";
const DEVICE: &str = "org.freedesktop.UPower.Device";
const PROPERTIES: &str = "org.freedesktop.DBus.Properties";
const PROFILE_SERVICES: [(&str, &str); 2] = [
    (
        "org.freedesktop.UPower.PowerProfiles",
        "/org/freedesktop/UPower/PowerProfiles",
    ),
    ("net.hadess.PowerProfiles", "/net/hadess/PowerProfiles"),
];
type Properties = HashMap<String, OwnedValue>;

#[derive(Deserialize)]
#[serde(tag = "action", rename_all = "lowercase")]
enum Request {
    Read,
    Profile { profile: String },
    Charge { path: String, enabled: bool },
}

struct Profiles {
    interface: &'static str,
    path: &'static str,
    choices: Vec<String>,
    active: String,
    detail: String,
}

#[derive(Serialize)]
struct Battery {
    path: String,
    name: String,
    supported: bool,
    enabled: bool,
    start: Option<u32>,
    end: Option<u32>,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct Snapshot {
    profiles: Vec<String>,
    active_profile: String,
    profile_detail: String,
    batteries: Vec<Battery>,
    charge_detail: &'static str,
}

fn string(properties: &Properties, key: &str) -> String {
    properties
        .get(key)
        .and_then(|value| <&str>::try_from(value).ok())
        .unwrap_or("")
        .to_owned()
}

fn flag(properties: &Properties, key: &str) -> bool {
    properties
        .get(key)
        .is_some_and(|value| bool::try_from(value).unwrap_or(false))
}

async fn read<B: Serialize + zbus::zvariant::DynamicType>(
    bus: &Connection,
    destination: &str,
    path: &str,
    interface: &str,
    member: &str,
    args: &B,
) -> Result<Message, ()> {
    let message = timeout(
        Duration::from_secs(4),
        bus.call_method(Some(destination), path, Some(interface), member, args),
    )
    .await
    .map_err(|_| ())?
    .map_err(|_| ())?;
    (message.body().len() <= LIMIT).then_some(message).ok_or(())
}

async fn properties(
    bus: &Connection,
    destination: &str,
    path: &str,
    interface: &str,
) -> Result<Properties, ()> {
    read(bus, destination, path, PROPERTIES, "GetAll", &(interface,))
        .await?
        .body()
        .deserialize()
        .map_err(|_| ())
}

async fn profiles(bus: &Connection) -> Option<Profiles> {
    for (interface, path) in PROFILE_SERVICES {
        let Ok(mut data) = properties(bus, interface, path, interface).await else {
            continue;
        };
        let choices = data
            .remove("Profiles")
            .and_then(|value| Vec::<Properties>::try_from(value).ok())
            .unwrap_or_default()
            .iter()
            .map(|item| string(item, "Profile"))
            .filter(|name| matches!(name.as_str(), "power-saver" | "balanced" | "performance"))
            .collect::<Vec<_>>();
        if !choices.is_empty() {
            let degraded = string(&data, "PerformanceDegraded");
            return Some(Profiles {
                interface,
                path,
                choices,
                active: string(&data, "ActiveProfile"),
                detail: if degraded.is_empty() {
                    string(&data, "PerformanceInhibited")
                } else {
                    degraded
                },
            });
        }
    }
    None
}

fn battery(path: String, data: Properties) -> Option<Battery> {
    if data.get("Type").and_then(|value| u32::try_from(value).ok()) != Some(2)
        || !flag(&data, "PowerSupply")
        || !flag(&data, "IsPresent")
    {
        return None;
    }
    let threshold = |key| {
        data.get(key)
            .and_then(|value| u32::try_from(value).ok())
            .filter(|value| *value <= 100)
    };
    Some(Battery {
        path,
        name: [string(&data, "Model"), string(&data, "NativePath")]
            .into_iter()
            .find(|name| !name.is_empty())
            .unwrap_or_else(|| "Battery".into()),
        supported: flag(&data, "ChargeThresholdSupported"),
        enabled: flag(&data, "ChargeThresholdEnabled"),
        start: threshold("ChargeStartThreshold"),
        end: threshold("ChargeEndThreshold"),
    })
}

async fn batteries(bus: &Connection) -> Result<Vec<Battery>, ()> {
    let paths: Vec<OwnedObjectPath> = read(
        bus,
        UPOWER,
        "/org/freedesktop/UPower",
        UPOWER,
        "EnumerateDevices",
        &(),
    )
    .await?
    .body()
    .deserialize()
    .map_err(|_| ())?;
    let results =
        futures_util::future::join_all(paths.into_iter().take(64).map(|path| async move {
            let data = properties(bus, UPOWER, path.as_str(), DEVICE).await.ok()?;
            battery(path.to_string(), data)
        }))
        .await;
    Ok(results.into_iter().flatten().collect())
}

async fn snapshot(bus: &Connection) -> Snapshot {
    let (profiles, batteries) = tokio::join!(profiles(bus), batteries(bus));
    let (profiles, active_profile, profile_detail) = match profiles {
        Some(profile) => (profile.choices, profile.active, profile.detail),
        None => (
            Vec::new(),
            String::new(),
            "Power profiles are unavailable.".into(),
        ),
    };
    let (batteries, charge_detail) = match batteries {
        Ok(rows) if rows.is_empty() => (rows, "No system battery reports charge controls."),
        Ok(rows) => (rows, ""),
        Err(()) => (Vec::new(), "UPower charge controls are unavailable."),
    };
    Snapshot {
        profiles,
        active_profile,
        profile_detail,
        batteries,
        charge_detail,
    }
}

async fn write<B: Serialize + zbus::zvariant::DynamicType>(
    bus: &Connection,
    destination: &str,
    path: &str,
    interface: &str,
    member: &str,
    args: &B,
) -> Result<(), Error> {
    timeout(Duration::from_secs(60), async {
        let proxy = zbus::proxy::Builder::<Proxy<'_>>::new(bus)
            .destination(destination)?
            .path(path)?
            .interface(interface)?
            .cache_properties(CacheProperties::No)
            .build()
            .await?;
        proxy
            .call_with_flags::<_, _, ()>(member, MethodFlags::AllowInteractiveAuth.into(), args)
            .await
    })
    .await
    .map_err(|_| "Power action timed out. Reopen Power to check the current settings.")?
    .map_err(|_| "Power action failed or authorization was denied.")?;
    Ok(())
}

pub async fn request(data: Value) -> Result<Value, Error> {
    if !data.is_object() {
        return Err("Invalid power request.");
    }
    let action = if data.get("action").is_none() {
        Request::Read
    } else {
        serde_json::from_value(data).map_err(|_| "Invalid power request.")?
    };
    let bus = timeout(Duration::from_secs(4), Connection::system())
        .await
        .map_err(|_| "System bus unavailable.")?
        .map_err(|_| "System bus unavailable.")?;
    match &action {
        Request::Read => {}
        Request::Profile { profile } => {
            let target = profiles(&bus)
                .await
                .filter(|target| target.choices.contains(profile))
                .ok_or("This power profile is no longer available.")?;
            write(
                &bus,
                target.interface,
                target.path,
                PROPERTIES,
                "Set",
                &(
                    target.interface,
                    "ActiveProfile",
                    Variant::from(profile.as_str()),
                ),
            )
            .await?;
        }
        Request::Charge { path, enabled } => {
            let present = batteries(&bus).await.unwrap_or_default();
            if !present.iter().any(|row| row.path == *path && row.supported) {
                return Err("Charge limits are not supported for this battery.");
            }
            write(
                &bus,
                UPOWER,
                path,
                DEVICE,
                "EnableChargeThreshold",
                &(*enabled,),
            )
            .await?;
        }
    }
    let current = snapshot(&bus).await;
    match action {
        Request::Profile { profile } if current.active_profile != profile => Err(
            "The requested profile was not applied. Reopen Power to check the current settings.",
        ),
        Request::Charge { path, enabled }
            if !current
                .batteries
                .iter()
                .any(|row| row.path == path && row.supported && row.enabled == enabled) =>
        {
            Err("Charge limits were not confirmed. Reopen Power to check the current settings.")
        }
        _ => serde_json::to_value(current).map_err(|_| "Power status unavailable."),
    }
}
