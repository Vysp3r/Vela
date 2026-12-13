use crate::runtime::Error;
use futures_util::StreamExt;
use std::time::Duration;
use tokio::time::timeout;
use zbus::{Connection, Proxy, zvariant::OwnedObjectPath};

pub const SERVICE: &str = "org.freedesktop.systemd1";
pub const UNIT: &str = "org.freedesktop.systemd1.Unit";
pub const PROPERTIES: &str = "org.freedesktop.DBus.Properties";
const ERR: Error = "The user service manager did not confirm the operation.";

pub async fn connection() -> Result<Connection, Error> {
    timeout(Duration::from_secs(5), Connection::session())
        .await
        .map_err(|_| ERR)?
        .map_err(|_| ERR)
}

pub async fn manager(bus: &Connection) -> Result<Proxy<'_>, Error> {
    Proxy::new(
        bus,
        SERVICE,
        "/org/freedesktop/systemd1",
        "org.freedesktop.systemd1.Manager",
    )
    .await
    .map_err(|_| ERR)
}

pub async fn call<B, R>(proxy: &Proxy<'_>, name: &'static str, body: &B) -> Result<R, Error>
where
    B: serde::Serialize + zbus::zvariant::DynamicType,
    R: for<'de> zbus::zvariant::DynamicDeserialize<'de>,
{
    timeout(Duration::from_secs(5), proxy.call(name, body))
        .await
        .map_err(|_| ERR)?
        .map_err(|_| ERR)
}

pub async fn job<B>(proxy: &Proxy<'_>, name: &'static str, body: &B) -> Result<(), Error>
where
    B: serde::Serialize + zbus::zvariant::DynamicType,
{
    let mut events = timeout(Duration::from_secs(5), proxy.receive_signal("JobRemoved"))
        .await
        .map_err(|_| ERR)?
        .map_err(|_| ERR)?;
    // Each job uses a fresh connection owned by the caller.
    call::<_, ()>(proxy, "Subscribe", &()).await?;
    let expected: OwnedObjectPath = call(proxy, name, body).await?;
    let result = timeout(Duration::from_secs(8), async {
        while let Some(message) = events.next().await {
            if let Ok((_, path, _, result)) = message
                .body()
                .deserialize::<(u32, OwnedObjectPath, String, String)>()
                && path == expected
            {
                return result == "done";
            }
        }
        false
    })
    .await
    .unwrap_or(false);
    let _ = call::<_, ()>(proxy, "Unsubscribe", &()).await;
    if result { Ok(()) } else { Err(ERR) }
}
