//! Optional, read-only session visibility for animated wallpaper. No idle polling.
use crate::protocol::{Output, state, status};
use futures_util::StreamExt;
use serde_json::json;
use std::time::Duration;

pub async fn run(out: &Output) -> Result<(), ()> {
    let connection = zbus::Connection::system().await.map_err(|_| ())?;
    let manager = zbus::Proxy::new(
        &connection,
        "org.freedesktop.login1",
        "/org/freedesktop/login1",
        "org.freedesktop.login1.Manager",
    )
    .await
    .map_err(|_| ())?;
    let path: zbus::zvariant::OwnedObjectPath = if let Ok(session) = std::env::var("XDG_SESSION_ID")
    {
        tokio::time::timeout(
            Duration::from_secs(3),
            manager.call("GetSession", &(session,)),
        )
        .await
        .map_err(|_| ())?
        .map_err(|_| ())?
    } else {
        // User services can live outside the session scope. logind's user Display
        // identifies the graphical session without assuming a machine-specific ID.
        let uid = rustix::process::getuid().as_raw();
        let path: zbus::zvariant::OwnedObjectPath =
            manager.call("GetUser", &(uid,)).await.map_err(|_| ())?;
        let user = zbus::Proxy::new(
            &connection,
            "org.freedesktop.login1",
            path,
            "org.freedesktop.login1.User",
        )
        .await
        .map_err(|_| ())?;
        let (_, session): (String, zbus::zvariant::OwnedObjectPath) =
            user.get_property("Display").await.map_err(|_| ())?;
        session
    };
    let session = zbus::Proxy::new(
        &connection,
        "org.freedesktop.login1",
        path,
        "org.freedesktop.login1.Session",
    )
    .await
    .map_err(|_| ())?;
    let mut locked_changes = session.receive_property_changed::<bool>("LockedHint").await;
    let mut active_changes = session.receive_property_changed::<bool>("Active").await;
    let bus = zbus::fdo::DBusProxy::new(&connection)
        .await
        .map_err(|_| ())?;
    let mut owners = bus
        .receive_name_owner_changed_with_args(&[(0, "org.freedesktop.login1")])
        .await
        .map_err(|_| ())?;
    status(out, "animation", true).await?;
    let mut previous = None;
    loop {
        let locked: bool = session.get_property("LockedHint").await.map_err(|_| ())?;
        let active: bool = session.get_property("Active").await.map_err(|_| ())?;
        if previous != Some((locked, active)) {
            state(out, "animation", json!({"locked":locked,"active":active})).await?;
            previous = Some((locked, active));
        }
        tokio::select! {
            value = locked_changes.next() => { value.ok_or(())?.get().await.map_err(|_| ())?; },
            value = active_changes.next() => { value.ok_or(())?.get().await.map_err(|_| ())?; },
            value = owners.next() => {
                let value = value.ok_or(())?;
                if value.args().map_err(|_| ())?.name().as_str() == "org.freedesktop.login1" { return Err(()); }
            },
            _ = connection.closed() => return Err(()),
        }
    }
}
