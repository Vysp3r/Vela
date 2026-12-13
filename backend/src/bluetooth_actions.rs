//! Outgoing-only BlueZ pairing agent and bounded explicit actions.
use serde_json::{Value, json};
use std::{
    io::Write,
    sync::{Arc, Mutex},
    time::Duration,
};
use tokio::{
    io::BufReader,
    sync::{Notify, oneshot},
};
use zbus::{
    Connection,
    zvariant::{ObjectPath, OwnedObjectPath, Value as Variant},
};
const BLUEZ: &str = "org.bluez";
const AGENT_PATH: &str = "/org/vela/BluetoothAgent";
const DEVICE: &str = "org.bluez.Device1";
const ADAPTER: &str = "org.bluez.Adapter1";
const MANAGER: &str = "org.bluez.AgentManager1";
fn emit(v: Value) {
    let _ = writeln!(std::io::stdout(), "{v}");
}
#[derive(Debug, zbus::DBusError)]
#[zbus(prefix = "org.bluez.Error")]
enum AgentError {
    Rejected(String),
}
fn rejected() -> AgentError {
    AgentError::Rejected("Pairing declined or cancelled".into())
}
struct Pending {
    kind: &'static str,
    reply: oneshot::Sender<Value>,
}
#[derive(Clone)]
struct Agent {
    device: String,
    pending: Arc<Mutex<Option<Pending>>>,
    released: Arc<Notify>,
}
impl Agent {
    fn check(&self, device: &ObjectPath<'_>) -> Result<(), AgentError> {
        if device.as_str() == self.device {
            Ok(())
        } else {
            Err(rejected())
        }
    }
    async fn request(
        &self,
        device: ObjectPath<'_>,
        kind: &'static str,
        value: String,
    ) -> Result<Value, AgentError> {
        self.check(&device)?;
        let (tx, rx) = oneshot::channel();
        {
            let mut pending = self.pending.lock().unwrap();
            if pending.is_some() {
                return Err(rejected());
            }
            *pending = Some(Pending { kind, reply: tx });
        }
        emit(json!({"prompt":kind,"value":value}));
        rx.await.map_err(|_| rejected())
    }
    fn respond(&self, value: Value) {
        let mut pending = self.pending.lock().unwrap();
        let Some(p) = pending.as_ref() else {
            return;
        };
        if value["accept"] != true {
            pending.take();
            emit(json!({"prompt":"","value":""}));
            return;
        }
        let text = value["value"].as_str().unwrap_or("");
        if p.kind == "pin" && !valid_pin(text) || p.kind == "passkey" && !valid_passkey(text) {
            emit(
                json!({"error":"Enter 1–16 characters for a PIN or up to six digits for a passkey."}),
            );
            return;
        }
        if let Some(p) = pending.take() {
            let _ = p.reply.send(value);
        }
        emit(json!({"prompt":"","value":""}));
    }
}
fn valid_pin(v: &str) -> bool {
    (1..=16).contains(&v.len()) && v.bytes().all(|c| (32..127).contains(&c))
}
fn valid_passkey(v: &str) -> bool {
    (1..=6).contains(&v.len()) && v.bytes().all(|c| c.is_ascii_digit())
}
#[zbus::interface(name = "org.bluez.Agent1")]
impl Agent {
    async fn request_pin_code(&self, device: ObjectPath<'_>) -> Result<String, AgentError> {
        let v = self.request(device, "pin", String::new()).await?;
        Ok(v["value"].as_str().unwrap_or("").into())
    }
    async fn request_passkey(&self, device: ObjectPath<'_>) -> Result<u32, AgentError> {
        let v = self.request(device, "passkey", String::new()).await?;
        v["value"]
            .as_str()
            .unwrap_or("")
            .parse()
            .map_err(|_| rejected())
    }
    async fn request_confirmation(
        &self,
        device: ObjectPath<'_>,
        passkey: u32,
    ) -> Result<(), AgentError> {
        self.request(device, "confirm", format!("{passkey:06}"))
            .await
            .map(|_| ())
    }
    async fn request_authorization(&self, device: ObjectPath<'_>) -> Result<(), AgentError> {
        self.request(device, "authorize", String::new())
            .await
            .map(|_| ())
    }
    async fn authorize_service(
        &self,
        device: ObjectPath<'_>,
        _uuid: String,
    ) -> Result<(), AgentError> {
        self.request(device, "authorize", String::new())
            .await
            .map(|_| ())
    }
    fn display_pin_code(&self, device: ObjectPath<'_>, pincode: String) -> Result<(), AgentError> {
        self.check(&device)?;
        emit(json!({"prompt":"display","value":pincode}));
        Ok(())
    }
    fn display_passkey(
        &self,
        device: ObjectPath<'_>,
        passkey: u32,
        entered: u16,
    ) -> Result<(), AgentError> {
        self.check(&device)?;
        emit(json!({"prompt":"display","value":format!("{passkey:06}"),"entered":entered}));
        Ok(())
    }
    fn cancel(&self) {
        self.pending.lock().unwrap().take();
        emit(json!({"prompt":"","value":""}));
    }
    fn release(&self) {
        self.pending.lock().unwrap().take();
        self.released.notify_one();
    }
}
async fn call<B: serde::Serialize + zbus::zvariant::DynamicType>(
    bus: &Connection,
    path: &str,
    interface: &str,
    method: &str,
    body: &B,
    seconds: u64,
) -> Result<zbus::Message, String> {
    tokio::time::timeout(
        Duration::from_secs(seconds),
        bus.call_method(Some(BLUEZ), path, Some(interface), method, body),
    )
    .await
    .map_err(|_| "Bluetooth operation timed out.".to_owned())?
    .map_err(error_text)
}
fn error_text(error: zbus::Error) -> String {
    let reason = match &error {
        zbus::Error::MethodError(name, _, _) => name.as_str().rsplit('.').next().unwrap_or(""),
        _ => "",
    };
    match reason {
        "AuthenticationCanceled"=>"Pairing was cancelled. You can try again when the device is ready.",
        "AuthenticationRejected"=>"Pairing was declined. Check the device and try again.",
        "AuthenticationFailed"=>"The code was not accepted. Put the device in pairing mode and try again.",
        "AuthenticationTimeout"=>"The device did not respond. Keep it nearby and try pairing again.",
        "ConnectionAttemptFailed"=>"Could not connect. Check that the device is on, nearby, and not connected elsewhere.",
        "Blocked"=>"Bluetooth is blocked by the system. Check airplane mode or the wireless switch.",
        "NotReady"=>"Bluetooth is not ready. Turn it on and try again.",
        "InProgress"=>"The device is already busy. Wait a moment and try again.",
        "DoesNotExist"|"UnknownObject"=>"The device is no longer available. Search for it again.",
        "NotAuthorized"=>"Bluetooth permission was denied. Check your system Bluetooth permissions.",
        "ServiceUnknown"=>"The Bluetooth service is unavailable.",
        _=>"Bluetooth could not finish the action. Check the device and permissions, then try again."
    }.into()
}
async fn set(
    bus: &Connection,
    path: &str,
    interface: &str,
    name: &str,
    value: Variant<'_>,
) -> Result<(), String> {
    call(
        bus,
        path,
        "org.freedesktop.DBus.Properties",
        "Set",
        &(interface, name, value),
        10,
    )
    .await
    .map(|_| ())
}
async fn pair(bus: &Connection, path: &str) -> Result<(), String> {
    let agent = Agent {
        device: path.into(),
        pending: Default::default(),
        released: Arc::new(Notify::new()),
    };
    bus.object_server()
        .at(AGENT_PATH, agent.clone())
        .await
        .map_err(error_text)?;
    let object = ObjectPath::try_from(AGENT_PATH).unwrap();
    call(
        bus,
        "/org/bluez",
        MANAGER,
        "RegisterAgent",
        &(&object, "KeyboardDisplay"),
        10,
    )
    .await?;
    let result=async {
        let input=tokio::net::unix::pipe::Receiver::from_owned_fd(rustix::io::dup(std::io::stdin()).map_err(|_|"Pairing input unavailable.")?).map_err(|_|"Pairing input unavailable.")?;
        let mut reader=BufReader::new(input);
        let mut term=tokio::signal::unix::signal(tokio::signal::unix::SignalKind::terminate()).map_err(|_|"Pairing input unavailable.")?;
        let read=async {
            loop {
                let frame=crate::protocol::frame(&mut reader).await;
                let Ok(Some(bytes))=frame else {break;};
                if bytes.len()>8192{break;}
                match serde_json::from_slice::<Value>(&bytes){
                    Ok(v) if v["cancel"]==true=>break,
                    Ok(v)=>agent.respond(v),
                    Err(_)=>emit(json!({"error":"Invalid pairing response."}))
                }
            }
        };
        tokio::select! {
            result=call(bus,path,DEVICE,"Pair",&(),95)=>result.map(|_|()),
            _=read=>Err("Pairing cancelled. You can try again when the device is ready.".into()),
            _=term.recv()=>Err("Pairing cancelled.".into()),
            _=tokio::signal::ctrl_c()=>Err("Pairing cancelled.".into()),
            _=tokio::time::sleep(Duration::from_secs(90))=>Err("Pairing timed out.".into()),
            _=agent.released.notified()=>Err("The Bluetooth pairing agent was released. Try pairing again.".into())
        }
    }.await;
    agent.pending.lock().unwrap().take();
    if result.is_err() {
        let _ = call(bus, path, DEVICE, "CancelPairing", &(), 3).await;
    }
    let _ = call(
        bus,
        "/org/bluez",
        MANAGER,
        "UnregisterAgent",
        &(&object,),
        3,
    )
    .await;
    let _ = bus.object_server().remove::<Agent, _>(AGENT_PATH).await;
    result?;
    set(bus, path, DEVICE, "Trusted", Variant::from(true)).await?;
    if call(bus, path, DEVICE, "Connect", &(), 20).await.is_err() {
        emit(json!({"notice":"Paired successfully. Use Connect when the device is ready."}));
    }
    Ok(())
}
async fn execute(action: &str, path: &str, value: &str) -> Result<(), String> {
    if !path.starts_with("/org/bluez/hci") || ObjectPath::try_from(path).is_err() {
        return Err("Bluetooth device is no longer available. Search again.".into());
    }
    let bus = Connection::system().await.map_err(error_text)?;
    match action {
        "pair" => pair(&bus, path).await,
        "connect" | "disconnect" => call(
            &bus,
            path,
            DEVICE,
            if action == "connect" {
                "Connect"
            } else {
                "Disconnect"
            },
            &(),
            30,
        )
        .await
        .map(|_| ()),
        "forget" => {
            let reply = call(
                &bus,
                path,
                "org.freedesktop.DBus.Properties",
                "Get",
                &(DEVICE, "Adapter"),
                10,
            )
            .await?;
            let v: zbus::zvariant::OwnedValue = reply
                .body()
                .deserialize()
                .map_err(|_| "Invalid Bluetooth adapter.")?;
            let adapter = OwnedObjectPath::try_from(v).map_err(|_| "Invalid Bluetooth adapter.")?;
            call(
                &bus,
                adapter.as_str(),
                ADAPTER,
                "RemoveDevice",
                &(ObjectPath::try_from(path).unwrap(),),
                10,
            )
            .await
            .map(|_| ())
        }
        "trusted" | "blocked" => {
            set(
                &bus,
                path,
                DEVICE,
                if action == "trusted" {
                    "Trusted"
                } else {
                    "Blocked"
                },
                Variant::from(value == "true"),
            )
            .await
        }
        "power" | "discoverable" => {
            set(
                &bus,
                path,
                ADAPTER,
                if action == "power" {
                    "Powered"
                } else {
                    "Discoverable"
                },
                Variant::from(value == "true"),
            )
            .await
        }
        "name" => set(&bus, path, ADAPTER, "Alias", Variant::from(value)).await,
        "reset-name" => set(&bus, path, ADAPTER, "Alias", Variant::from("")).await,
        _ => Err("Unknown Bluetooth action.".into()),
    }
}
pub async fn run() -> Result<(), ()> {
    let args: Vec<_> = std::env::args().skip(2).collect();
    let result = if args.len() < 2 || args.len() > 3 {
        Err("Invalid Bluetooth action.".into())
    } else {
        execute(
            &args[0],
            &args[1],
            args.get(2).map(String::as_str).unwrap_or(""),
        )
        .await
    };
    match result {
        Ok(()) => Ok(()),
        Err(error) => {
            emit(json!({"error":error}));
            Err(())
        }
    }
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn pin_and_passkey_boundaries() {
        assert!(valid_pin("1234"));
        assert!(!valid_pin("a\nb"));
        assert!(!valid_pin("é"));
        assert!(valid_passkey("000001"));
        assert!(!valid_passkey("1234567"));
    }

    #[test]
    fn blocked_adapter_error_has_actionable_feedback() {
        let call = zbus::Message::method_call("/org/bluez/hci0", "Set")
            .unwrap()
            .build(&())
            .unwrap();
        let reply = zbus::Message::error(&call.header(), "org.bluez.Error.Blocked")
            .unwrap()
            .build(&"fixture rfkill")
            .unwrap();
        assert!(error_text(zbus::Error::from(reply)).contains("blocked by the system"));
    }
}
