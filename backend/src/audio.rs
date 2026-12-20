//! libpulse is driven by one necessary library mainloop thread. All context and
//! operation access/destruction is locked; callbacks only send bounded messages.
//! No lock is held across await and no Vela-owned unsafe code is used.
use crate::protocol::{Output, state, status};
use futures_util::FutureExt;
use pulse::{
    callbacks::ListResult,
    context::{
        Context, FlagSet, State,
        subscribe::{Facility, InterestMaskSet},
    },
    mainloop::threaded::Mainloop,
    operation::Operation,
};
use serde_json::{Value, json};
use std::{
    cell::RefCell,
    io::{Seek, Write},
    rc::Rc,
    time::Duration,
};
use tokio::sync::{oneshot, watch};
struct Pulse {
    context: Option<Context>,
    mainloop: Mainloop,
}
struct Locked<'a>(&'a mut Mainloop);
impl<'a> Locked<'a> {
    fn new(mainloop: &'a mut Mainloop) -> Self {
        mainloop.lock();
        Self(mainloop)
    }
}
impl Drop for Locked<'_> {
    fn drop(&mut self) {
        self.0.unlock();
    }
}
impl Pulse {
    fn with<T>(&mut self, f: impl FnOnce(&mut Context) -> T) -> T {
        let _lock = Locked::new(&mut self.mainloop);
        f(self.context.as_mut().unwrap())
    }

    // A disconnect can race the debounce timer or the initial ready notification.
    // libpulse-binding asserts on a null operation, so check under the same lock.
    fn with_ready<T>(&mut self, f: impl FnOnce(&mut Context) -> T) -> Result<T, ()> {
        self.with(|context| {
            if context.get_state() != State::Ready {
                return Err(());
            }
            Ok(f(context))
        })
    }
}
impl Drop for Pulse {
    fn drop(&mut self) {
        {
            let _lock = Locked::new(&mut self.mainloop);
            if let Some(mut context) = self.context.take() {
                context.set_state_callback(None);
                context.set_subscribe_callback(None);
                context.disconnect();
            }
        }
        self.mainloop.stop();
    }
}
struct Pending<T: ?Sized> {
    pulse: Rc<RefCell<Pulse>>,
    operation: Option<Operation<T>>,
}
impl<T: ?Sized> Drop for Pending<T> {
    fn drop(&mut self) {
        let mut p = self.pulse.borrow_mut();
        let _lock = Locked::new(&mut p.mainloop);
        if let Some(mut op) = self.operation.take() {
            if op.get_state() == pulse::operation::State::Running {
                op.cancel();
            }
            drop(op);
        }
    }
}
fn pending<T: ?Sized>(p: &Rc<RefCell<Pulse>>, op: Operation<T>) -> Pending<T> {
    Pending {
        pulse: p.clone(),
        operation: Some(op),
    }
}
async fn receive<T>(r: oneshot::Receiver<T>) -> Result<T, ()> {
    tokio::time::timeout(Duration::from_secs(5), r)
        .await
        .map_err(|_| ())?
        .map_err(|_| ())
}
macro_rules! list_callback {
    ($ty:ty, $project:expr) => {{
        let (tx, rx) = oneshot::channel();
        let mut tx = Some(tx);
        let mut values = Vec::new();
        let cb = move |item: ListResult<&$ty>| match item {
            ListResult::Item(v) => {
                if values.len() < 8192 {
                    values.push(($project)(v));
                } else if let Some(tx) = tx.take() {
                    let _ = tx.send(Err(()));
                }
            }
            ListResult::End => {
                if let Some(tx) = tx.take() {
                    let _ = tx.send(Ok(std::mem::take(&mut values)));
                }
            }
            ListResult::Error => {
                if let Some(tx) = tx.take() {
                    let _ = tx.send(Err(()));
                }
            }
        };
        (cb, rx)
    }};
}
async fn cards(p: &Rc<RefCell<Pulse>>) -> Result<Value, ()> {
    let (cb, rx) = list_callback!(
        pulse::context::introspect::CardInfo,
        |c: &pulse::context::introspect::CardInfo| {
            let name = c.name.as_deref().unwrap_or("");
            let active = c
                .active_profile
                .as_ref()
                .and_then(|p| p.name.as_deref())
                .unwrap_or("");
            let profiles:Vec<Value>=c.profiles.iter().filter(|p| p.available || p.name.as_deref()==Some(active) || p.name.as_deref()==Some("off")).map(|p| {let name=p.name.as_deref().unwrap_or("");json!({"name":name,"description":if name=="off" {"Off — disable device"} else {p.description.as_deref().unwrap_or(name)}})}).collect();
            json!({"name":name,"description":c.proplist.get_str("device.description").unwrap_or_else(||name.into()),"deviceId":c.proplist.get_str("object.id").unwrap_or_default(),"activeProfile":active,"profiles":profiles,"hasOutput":c.profiles.iter().any(|p|p.n_sinks>0),"hasInput":c.profiles.iter().any(|p|p.n_sources>0)})
        }
    );
    let op = p
        .borrow_mut()
        .with_ready(|c| c.introspect().get_card_info_list(cb))?;
    let _pending = pending(p, op);
    Ok(json!({"cards":receive(rx).await??}))
}
async fn connected(out: &Output) -> Result<(), ()> {
    let mut mainloop = Mainloop::new().ok_or(())?;
    let context = Context::new(&mainloop, "Vela helpers").ok_or(())?;
    mainloop.start().map_err(|_| ())?;
    let p = Rc::new(RefCell::new(Pulse {
        context: Some(context),
        mainloop,
    }));
    let (wake, mut changes) = watch::channel(0u64);
    let state_wake = wake.clone();
    p.borrow_mut()
        .with(|c| {
            c.set_state_callback(Some(Box::new(move || {
                state_wake.send_modify(|v| *v = v.wrapping_add(1));
            })));
            c.connect(None, FlagSet::NOAUTOSPAWN, None)
        })
        .map_err(|_| ())?;
    tokio::time::timeout(Duration::from_secs(5), async {
        loop {
            let current = p.borrow_mut().with(|c| c.get_state());
            match current {
                State::Ready => return Ok(()),
                State::Failed | State::Terminated => return Err(()),
                _ => {
                    changes.changed().await.map_err(|_| ())?;
                }
            }
        }
    })
    .await
    .map_err(|_| ())??;
    p.borrow_mut().with(|c| {
        c.set_subscribe_callback(Some(Box::new(move |facility, _, _| {
            if matches!(facility, Some(Facility::Card | Facility::Server)) {
                wake.send_modify(|v| *v = v.wrapping_add(1));
            }
        })))
    });
    let (tx, rx) = oneshot::channel();
    let mut tx = Some(tx);
    let op = p.borrow_mut().with_ready(|c| {
        c.subscribe(InterestMaskSet::CARD | InterestMaskSet::SERVER, move |ok| {
            if let Some(tx) = tx.take() {
                let _ = tx.send(ok);
            }
        })
    })?;
    let guard = pending(&p, op);
    if !receive(rx).await? {
        return Err(());
    }
    drop(guard);
    let mut last = cards(&p).await?;
    state(out, "audio", last.clone()).await?;
    status(out, "audio", true).await?;
    loop {
        changes.changed().await.map_err(|_| ())?;
        if p.borrow_mut().with(|c| c.get_state()) != State::Ready {
            return Err(());
        }
        tokio::time::sleep(Duration::from_millis(150)).await;
        changes.borrow_and_update();
        let current = cards(&p).await?;
        if current != last {
            state(out, "audio", current.clone()).await?;
            last = current;
        }
    }
}
pub async fn run(out: Output) {
    let mut backoff = crate::backoff::Backoff::default();
    loop {
        let start = tokio::time::Instant::now();
        let _ = std::panic::AssertUnwindSafe(connected(&out))
            .catch_unwind()
            .await;
        if status(&out, "audio", false).await.is_err() {
            return;
        }
        tokio::time::sleep(backoff.failed(start.elapsed())).await;
    }
}

pub async fn action(params: Value) -> Result<Value, crate::runtime::Error> {
    match params.get("action").and_then(Value::as_str) {
        Some("test") => test_output(&params).await?,
        None | Some("profile") => set_profile(&params).await?,
        _ => return Err("Unsupported audio action."),
    }
    Ok(json!({}))
}

/// Revalidate a fresh server snapshot before profile mutation.
async fn set_profile(params: &Value) -> Result<(), crate::runtime::Error> {
    let name = params["name"].as_str().ok_or("Invalid audio device.")?;
    let profile = params["profile"].as_str().ok_or("Invalid audio profile.")?;
    let snapshot = crate::runtime::command("pactl", &["-f", "json", "list", "cards"], 5).await?;
    let cards: Value = serde_json::from_str(&snapshot).map_err(|_| "Invalid audio response.")?;
    if !valid_profile(&cards, name, profile) {
        return Err("Device or profile is no longer available. Refresh and try again.");
    }
    crate::runtime::command("pactl", &["set-card-profile", name, profile], 5).await?;
    Ok(())
}

async fn test_output(params: &Value) -> Result<(), crate::runtime::Error> {
    let serial = params["serial"]
        .as_str()
        .and_then(|value| value.parse::<std::num::NonZeroU64>().ok())
        .ok_or("This output is unavailable. Reconnect it and try again.")?;

    // Synthesize a 640 Hz tone at 12.5% peak amplitude with 20 ms fades.
    const RATE: u32 = 48_000;
    const FRAMES: u32 = RATE * 3 / 5;
    const FADE: u32 = RATE / 50;
    let mut samples = Vec::with_capacity((FRAMES * 2) as usize);
    for frame in 0..FRAMES {
        let envelope = frame.min(FRAMES - 1 - frame).min(FADE) as f64 / FADE as f64;
        let phase = f64::from(frame) * std::f64::consts::TAU * 640.0 / f64::from(RATE);
        let sample = (phase.sin() * envelope * 4096.0) as i16;
        samples.extend_from_slice(&sample.to_le_bytes());
    }
    let file_error = "Could not prepare the test sound.";
    let mut audio = tempfile::tempfile().map_err(|_| file_error)?;
    audio.write_all(&samples).map_err(|_| file_error)?;
    audio.rewind().map_err(|_| file_error)?;
    let mut player = tokio::process::Command::new("pw-play")
        .args([
            "--target",
            &serial.to_string(),
            "--raw",
            "--rate",
            &RATE.to_string(),
            "--channels=1",
            "--format=s16",
            "--properties={ media.name = \"Vela output test\", node.dont-fallback = true, node.dont-reconnect = true, node.dont-move = true, state.restore-props = false, state.restore-target = false }",
            "-",
        ])
        .stdin(audio)
        .stdout(std::process::Stdio::null())
        .stderr(std::process::Stdio::null())
        .kill_on_drop(true)
        .spawn()
        .map_err(|_| "The sound test tool is unavailable.")?;
    let success = tokio::time::timeout(Duration::from_secs(4), player.wait())
        .await
        .is_ok_and(|result| result.is_ok_and(|status| status.success()));
    if !success {
        return Err("Could not play the test sound. Check this output and try again.");
    }
    Ok(())
}
fn valid_profile(cards: &Value, name: &str, profile: &str) -> bool {
    cards.as_array().is_some_and(|cards| {
        cards.iter().any(|card| {
            card["name"] == name
                && card["profiles"].as_object().is_some_and(|profiles| {
                    profiles.get(profile).is_some_and(|p| {
                        profile == "off"
                            || card["active_profile"] == profile
                            || (p["available"] != false && p["available"] != "no")
                    })
                })
        })
    })
}
#[cfg(test)]
mod action_tests {
    use super::*;
    #[test]
    fn skips_operations_on_disconnected_context() {
        let mut mainloop = Mainloop::new().unwrap();
        let context = Context::new(&mainloop, "Vela test").unwrap();
        mainloop.start().unwrap();
        let mut pulse = Pulse {
            context: Some(context),
            mainloop,
        };
        assert!(
            pulse
                .with_ready(|_| panic!("issued a disconnected operation"))
                .is_err()
        );
    }

    #[test]
    fn fresh_profile_validation() {
        let cards = json!([{"name":"card","active_profile":"old","profiles":{
            "off":{"available":"no"},"old":{"available":false},
            "stereo":{"available":"yes"},"mono":{"available":"unknown"},
            "unplugged":{"available":"no"},"unplugged-bool":{"available":false}}}]);
        for profile in ["off", "old", "stereo", "mono"] {
            assert!(valid_profile(&cards, "card", profile));
        }
        for profile in ["missing", "unplugged", "unplugged-bool"] {
            assert!(!valid_profile(&cards, "card", profile));
        }
        assert!(!valid_profile(&cards, "gone", "off"));
    }
}
