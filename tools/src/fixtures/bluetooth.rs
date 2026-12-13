use super::{Result, json, private};
use serde_json::Value;
use std::path::Path;
use std::process::Stdio;
use std::sync::{
    Arc, Mutex,
    atomic::{AtomicBool, Ordering},
};
use std::time::Duration;
use tokio::io::{AsyncBufReadExt, AsyncWriteExt, BufReader};
use zbus::{
    Connection,
    connection::Builder,
    fdo,
    message::Header,
    names::OwnedUniqueName,
    zvariant::{ObjectPath, OwnedObjectPath},
};

const ADAPTER: &str = "/org/bluez/hci0";
const DEVICE: &str = "/org/bluez/hci0/dev_AA_BB_CC_DD_EE_FF";

#[derive(Default)]
struct State {
    agent: Mutex<Option<(OwnedUniqueName, OwnedObjectPath)>>,
    passkey: AtomicBool,
    cancelled: AtomicBool,
    connected: AtomicBool,
    trusted: AtomicBool,
    alias: Mutex<String>,
}

struct Manager(Arc<State>);

#[zbus::interface(name = "org.bluez.AgentManager1")]
impl Manager {
    fn register_agent(
        &self,
        path: OwnedObjectPath,
        capability: &str,
        #[zbus(header)] header: Header<'_>,
    ) -> fdo::Result<()> {
        if capability != "KeyboardDisplay" {
            return Err(fdo::Error::InvalidArgs(
                "Unexpected pairing capability".into(),
            ));
        }
        let name = header
            .sender()
            .ok_or_else(|| fdo::Error::InvalidArgs("Missing caller".into()))?;
        self.0
            .agent
            .lock()
            .unwrap()
            .replace((name.to_owned().into(), path));
        Ok(())
    }

    fn unregister_agent(&self, path: ObjectPath<'_>) -> fdo::Result<()> {
        let mut agent = self.0.agent.lock().unwrap();
        if agent
            .as_ref()
            .is_none_or(|(_, registered)| registered.as_str() != path.as_str())
        {
            return Err(fdo::Error::InvalidArgs("Unexpected pairing agent".into()));
        }
        agent.take();
        Ok(())
    }
}

struct Device(Arc<State>);

#[zbus::interface(name = "org.bluez.Device1")]
impl Device {
    async fn pair(&self, #[zbus(connection)] bus: &Connection) -> fdo::Result<()> {
        let (name, path) = self
            .0
            .agent
            .lock()
            .unwrap()
            .clone()
            .ok_or_else(|| fdo::Error::Failed("Pairing agent missing".into()))?;
        let object = ObjectPath::try_from(DEVICE).unwrap();
        if self.0.passkey.load(Ordering::SeqCst) {
            let response = bus
                .call_method(
                    Some(name.as_str()),
                    path.as_str(),
                    Some("org.bluez.Agent1"),
                    "RequestPasskey",
                    &(&object,),
                )
                .await?;
            if response.body().deserialize::<u32>()? != 42 {
                return Err(fdo::Error::Failed("Unexpected passkey".into()));
            }
        } else {
            bus.call_method(
                Some(name.as_str()),
                path.as_str(),
                Some("org.bluez.Agent1"),
                "RequestConfirmation",
                &(&object, 42u32),
            )
            .await?;
        }
        Ok(())
    }

    fn cancel_pairing(&self) {
        self.0.cancelled.store(true, Ordering::SeqCst);
    }
    fn connect(&self) {
        self.0.connected.store(true, Ordering::SeqCst);
    }
    #[zbus(property)]
    fn trusted(&self) -> bool {
        self.0.trusted.load(Ordering::SeqCst)
    }
    #[zbus(property)]
    fn set_trusted(&self, trusted: bool) {
        self.0.trusted.store(trusted, Ordering::SeqCst);
    }
}

struct Adapter(Arc<State>);

#[zbus::interface(name = "org.bluez.Adapter1")]
impl Adapter {
    #[zbus(property)]
    fn alias(&self) -> String {
        self.0.alias.lock().unwrap().clone()
    }
    #[zbus(property)]
    fn set_alias(&self, alias: String) {
        *self.0.alias.lock().unwrap() = alias;
    }
    #[zbus(property)]
    fn powered(&self) -> bool {
        false
    }
    #[zbus(property)]
    fn set_powered(&self, _enabled: bool) -> fdo::Result<()> {
        Err(fdo::Error::Failed("fixture rfkill".into()))
    }
}

pub async fn run(binary: &Path, address: &str) -> Result<()> {
    let state = Arc::new(State::default());
    *state.alias.lock().unwrap() = "Fixture Bluetooth name".into();
    let _service = Builder::address(address)?
        .name("org.bluez")?
        .serve_at("/org/bluez", Manager(state.clone()))?
        .serve_at(DEVICE, Device(state.clone()))?
        .serve_at(ADAPTER, Adapter(state.clone()))?
        .build()
        .await?;
    let temporary = tempfile::Builder::new()
        .prefix("vela-bluetooth-")
        .tempdir()?;
    let command = |action: &str, path: &str, value: &str| {
        let mut command = crate::timeout("9s", binary);
        private(&mut command, temporary.path())
            .env("DBUS_SYSTEM_BUS_ADDRESS", address)
            .args(["bluetooth-action", action, path, value]);
        tokio::process::Command::from(command)
    };
    let reset = command("reset-name", ADAPTER, "").output().await?;
    assert!(reset.status.success() && state.alias.lock().unwrap().is_empty());
    let blocked = command("power", ADAPTER, "true").output().await?;
    let error: Value = serde_json::from_slice(&blocked.stdout)?;
    assert!(
        !blocked.status.success() && error["error"].is_string(),
        "{error}"
    );

    for mode in ["confirm", "passkey", "decline", "cancel"] {
        let success = matches!(mode, "confirm" | "passkey");
        state.passkey.store(mode == "passkey", Ordering::SeqCst);
        for flag in [&state.trusted, &state.connected, &state.cancelled] {
            flag.store(false, Ordering::SeqCst);
        }
        let mut child = command("pair", DEVICE, "")
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .kill_on_drop(true)
            .spawn()?;
        let mut stdin = child.stdin.take().unwrap();
        let mut stdout = BufReader::new(child.stdout.take().unwrap()).lines();
        let mut prompted = false;
        while let Some(line) =
            tokio::time::timeout(Duration::from_secs(9), stdout.next_line()).await??
        {
            let event: Value = serde_json::from_str(&line)?;
            if event["prompt"].as_str().is_none_or(str::is_empty) {
                continue;
            }
            prompted = true;
            if mode != "passkey" {
                assert_eq!(event["value"], "000042");
            }
            let reply = if mode == "cancel" {
                json!({"cancel":true})
            } else {
                json!({"accept":success,"value":"000042"})
            };
            stdin
                .write_all((reply.to_string() + "\n").as_bytes())
                .await?;
        }
        assert!(prompted);
        assert_eq!(child.wait().await?.success(), success);
        assert_eq!(state.trusted.load(Ordering::SeqCst), success);
        assert_eq!(state.connected.load(Ordering::SeqCst), success);
        if mode == "cancel" {
            assert!(state.cancelled.load(Ordering::SeqCst));
        }
        assert!(state.agent.lock().unwrap().is_none());
    }
    println!(
        "BLUETOOTH_AGENT_PASS: alias reset, blocked power, confirmation, passkey, decline and cancellation"
    );
    Ok(())
}
