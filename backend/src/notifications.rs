use crate::protocol::{LIMIT, Output, emit, status};
use futures_util::StreamExt;
use serde_json::json;
use zbus::{Connection, MessageStream};
const RULE: &str = "type='method_call',interface='org.freedesktop.Notifications',member='Notify',path='/org/freedesktop/Notifications'";
pub async fn run(out: &Output) -> Result<(), ()> {
    // This dedicated connection becomes a monitor and is never used for calls again.
    let connection = tokio::time::timeout(std::time::Duration::from_secs(3), Connection::session())
        .await
        .map_err(|_| ())?
        .map_err(|_| ())?;
    let mut stream = MessageStream::from(&connection);
    tokio::time::timeout(
        std::time::Duration::from_secs(3),
        connection.call_method(
            Some("org.freedesktop.DBus"),
            "/org/freedesktop/DBus",
            Some("org.freedesktop.DBus.Monitoring"),
            "BecomeMonitor",
            &(&[RULE][..], 0u32),
        ),
    )
    .await
    .map_err(|_| ())?
    .map_err(|_| ())?;
    status(out, "notifications", true).await?;
    while let Some(message) = stream.next().await {
        let message = message.map_err(|_| ())?;
        if message.body().len() > LIMIT {
            return Err(());
        }
        let id = replacement_id(&message);
        drop(message); // Release the entire body before awaiting output/backpressure.
        if let Some(id) = id {
            emit(
                out,
                json!({"v":1,"type":"event","subsystem":"notifications","data":{"replacesId":id}}),
            )
            .await?;
        }
    }
    Err(())
}

fn replacement_id(message: &zbus::Message) -> Option<u32> {
    let h = message.header();
    if h.message_type() != zbus::message::Type::MethodCall
        || h.interface().map(|v| v.as_str()) != Some("org.freedesktop.Notifications")
        || h.member().map(|v| v.as_str()) != Some("Notify")
        || h.path().map(|v| v.as_str()) != Some("/org/freedesktop/Notifications")
    {
        return None;
    }
    let body = message.body();
    if body.signature().to_string() != "(susssasa{sv}i)" {
        return None;
    }
    // Borrow only the app name to reach the ID; never decode content fields.
    let ((_, id), _) = body.data().deserialize::<(&str, u32)>().ok()?;
    (id > 0).then_some(id)
}

#[cfg(test)]
mod tests {
    #[test]
    fn prefix_decode() {
        let message = zbus::Message::method_call("/org/freedesktop/Notifications", "Notify")
            .unwrap()
            .interface("org.freedesktop.Notifications")
            .unwrap()
            .build(&(
                "app",
                42u32,
                "icon",
                "summary",
                "body",
                Vec::<&str>::new(),
                std::collections::HashMap::<String, zbus::zvariant::OwnedValue>::new(),
                1000i32,
            ))
            .unwrap();
        let body = message.body();
        assert_eq!(body.signature().to_string(), "(susssasa{sv}i)");
        let ((_, id), _) = body.data().deserialize::<(&str, u32)>().unwrap();
        assert_eq!(id, 42);
        assert_eq!(super::replacement_id(&message), Some(42));
    }
}
