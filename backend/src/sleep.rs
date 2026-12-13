//! Request sleep only after logind confirms that the session is locked.
use crate::runtime::Error;
use futures_util::StreamExt;
use std::time::Duration;
use tokio::time::timeout;
use zbus::{
    Connection, Proxy,
    proxy::{CacheProperties, MethodFlags},
    zvariant::OwnedObjectPath,
};

const SERVICE: &str = "org.freedesktop.login1";
const MANAGER: &str = "org.freedesktop.login1.Manager";
const MANAGER_PATH: &str = "/org/freedesktop/login1";
const SESSION: &str = "org.freedesktop.login1.Session";
const PROPERTIES: &str = "org.freedesktop.DBus.Properties";
const LOCK_ERROR: Error = "Sleep cancelled: the session did not confirm locking.";
const UNAVAILABLE: Error = "Sleep cancelled: logind is unavailable.";

async fn confirmed(session: &Proxy<'_>) -> bool {
    timeout(
        Duration::from_secs(3),
        session.get_property::<bool>("LockedHint"),
    )
    .await
    .is_ok_and(|value| value.unwrap_or(false))
}

async fn lock_and_confirm(
    manager: &Proxy<'_>,
    session: &Proxy<'_>,
    changes: &Proxy<'_>,
) -> Result<(), Error> {
    // Subscribe before reading or requesting the lock. A locker can confirm during
    // the method call. Read LockedHint directly after it and after subsequent signals.
    let mut events = timeout(
        Duration::from_secs(4),
        changes.receive_signal("PropertiesChanged"),
    )
    .await
    .map_err(|_| LOCK_ERROR)?
    .map_err(|_| LOCK_ERROR)?;
    if confirmed(session).await {
        return Ok(());
    }

    let id = timeout(Duration::from_secs(3), session.get_property::<String>("Id"))
        .await
        .map_err(|_| LOCK_ERROR)?
        .map_err(|_| LOCK_ERROR)?;
    if id.is_empty() {
        return Err(LOCK_ERROR);
    }
    timeout(
        Duration::from_secs(5),
        manager.call::<_, _, ()>("LockSession", &(id,)),
    )
    .await
    .map_err(|_| LOCK_ERROR)?
    .map_err(|_| LOCK_ERROR)?;

    let locked = timeout(Duration::from_secs(20), async {
        loop {
            if confirmed(session).await {
                return true;
            }
            if events.next().await.is_none() {
                return false;
            }
        }
    })
    .await
    .unwrap_or(false);
    if locked { Ok(()) } else { Err(LOCK_ERROR) }
}

pub async fn request(action: &str) -> Result<(), Error> {
    let (capability, method, deadline) = match action {
        "suspend" => ("CanSuspend", "Suspend", 15),
        "hibernate" => ("CanHibernate", "Hibernate", 30),
        _ => return Err("Unsupported sleep action."),
    };
    let bus = timeout(Duration::from_secs(5), Connection::system())
        .await
        .map_err(|_| UNAVAILABLE)?
        .map_err(|_| UNAVAILABLE)?;
    let manager = Proxy::new(&bus, SERVICE, MANAGER_PATH, MANAGER)
        .await
        .map_err(|_| UNAVAILABLE)?;
    let available: String = timeout(Duration::from_secs(5), manager.call(capability, &()))
        .await
        .map_err(|_| UNAVAILABLE)?
        .map_err(|_| UNAVAILABLE)?;
    if !matches!(available.as_str(), "yes" | "challenge") {
        return Err("Requested sleep action is unavailable.");
    }
    let id = std::env::var("XDG_SESSION_ID").unwrap_or_else(|_| "auto".into());
    let path: OwnedObjectPath = timeout(Duration::from_secs(5), manager.call("GetSession", &(id,)))
        .await
        .map_err(|_| UNAVAILABLE)?
        .map_err(|_| UNAVAILABLE)?;
    let session: Proxy<'_> = zbus::proxy::Builder::<Proxy<'_>>::new(&bus)
        .destination(SERVICE)
        .map_err(|_| UNAVAILABLE)?
        .path(path.as_str())
        .map_err(|_| UNAVAILABLE)?
        .interface(SESSION)
        .map_err(|_| UNAVAILABLE)?
        .cache_properties(CacheProperties::No)
        .build()
        .await
        .map_err(|_| UNAVAILABLE)?;
    let changes = Proxy::new(&bus, SERVICE, path.as_str(), PROPERTIES)
        .await
        .map_err(|_| UNAVAILABLE)?;
    lock_and_confirm(&manager, &session, &changes).await?;

    timeout(
        Duration::from_secs(deadline),
        manager.call_with_flags::<_, _, ()>(
            method,
            MethodFlags::AllowInteractiveAuth.into(),
            &(true,),
        ),
    )
    .await
    .map_err(|_| UNAVAILABLE)?
    .map_err(|_| "The requested sleep action failed.")?;
    Ok(())
}
