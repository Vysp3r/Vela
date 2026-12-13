//! Event-driven local-clock and resume observation for Night Light.
use crate::{
    protocol::{Output, state, status},
    runtime::Error,
};
use futures_util::StreamExt;
use rustix::time::{
    ClockId, Itimerspec, TimerfdClockId, TimerfdFlags, TimerfdTimerFlags, Timespec, clock_gettime,
    timerfd_create, timerfd_settime,
};
use serde_json::json;
use std::{os::fd::OwnedFd, time::Duration};
use tokio::io::unix::AsyncFd;
pub fn now(clock: ClockId) -> i64 {
    clock_gettime(clock).tv_sec
}
pub fn timer(clock: TimerfdClockId, end: i64, cancel: bool) -> Result<AsyncFd<OwnedFd>, Error> {
    let fd = timerfd_create(clock, TimerfdFlags::CLOEXEC | TimerfdFlags::NONBLOCK)
        .map_err(|_| "Clock unavailable.")?;
    arm(&fd, end, cancel)?;
    AsyncFd::new(fd).map_err(|_| "Clock unavailable.")
}
fn arm(fd: &OwnedFd, end: i64, cancel: bool) -> Result<(), Error> {
    let flags = TimerfdTimerFlags::ABSTIME
        | if cancel {
            TimerfdTimerFlags::CANCEL_ON_SET
        } else {
            TimerfdTimerFlags::empty()
        };
    timerfd_settime(
        fd,
        flags,
        &Itimerspec {
            it_interval: Timespec {
                tv_sec: 0,
                tv_nsec: 0,
            },
            it_value: Timespec {
                tv_sec: end,
                tv_nsec: 0,
            },
        },
    )
    .map_err(|_| "Clock unavailable.")?;
    Ok(())
}
pub async fn tick(fd: &AsyncFd<OwnedFd>) -> Result<(), Error> {
    loop {
        let mut ready = fd.readable().await.map_err(|_| "Clock unavailable.")?;
        match ready.try_io(|fd| {
            rustix::io::read(fd.get_ref(), &mut [0u8; 8]).map_err(std::io::Error::from)
        }) {
            Ok(Ok(_)) => return Ok(()),
            Ok(Err(e)) if e.raw_os_error() == Some(rustix::io::Errno::CANCELED.raw_os_error()) => {
                return Ok(());
            }
            Ok(Err(_)) => return Err("Clock unavailable."),
            Err(_) => (),
        }
    }
}
pub async fn observe(out: &Output) -> Result<(), ()> {
    use rustix::fs::inotify::{
        CreateFlags, WatchFlags, add_watch as inotify_add_watch, init as inotify_init,
    };
    let connection = zbus::Connection::system().await.map_err(|_| ())?;
    let mut signals = zbus::MessageStream::from(&connection);
    for rule in [
        "type='signal',sender='org.freedesktop.login1',interface='org.freedesktop.login1.Manager',member='PrepareForSleep'",
        "type='signal',sender='org.freedesktop.timedate1',interface='org.freedesktop.DBus.Properties',path='/org/freedesktop/timedate1'",
    ] {
        tokio::time::timeout(
            Duration::from_secs(3),
            connection.call_method(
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
    let timer = timer(
        TimerfdClockId::Realtime,
        now(ClockId::Realtime) + 365 * 86400,
        true,
    )
    .map_err(|_| ())?;
    // Watch the parent: atomic replacement of localtime/timezone must not lose the watch.
    let notify = inotify_init(CreateFlags::CLOEXEC | CreateFlags::NONBLOCK).map_err(|_| ())?;
    inotify_add_watch(
        &notify,
        "/etc",
        WatchFlags::CREATE
            | WatchFlags::MOVED_TO
            | WatchFlags::DELETE
            | WatchFlags::CLOSE_WRITE
            | WatchFlags::ATTRIB,
    )
    .map_err(|_| ())?;
    for path in ["/etc/localtime", "/etc/timezone"] {
        let _ = inotify_add_watch(
            &notify,
            path,
            WatchFlags::CLOSE_WRITE
                | WatchFlags::ATTRIB
                | WatchFlags::MOVE_SELF
                | WatchFlags::DELETE_SELF,
        );
    }
    let notify = AsyncFd::new(notify).map_err(|_| ())?;
    status(out, "session", true).await?;
    state(out, "session", json!({"reconcile":true})).await?;
    loop {
        let changed = tokio::select! {
            result=tick(&timer)=>{result.map_err(|_| ())?;arm(timer.get_ref(),now(ClockId::Realtime)+365*86400,true).map_err(|_| ())?;true},
            ready=notify.readable()=>{
                let mut ready=ready.map_err(|_| ())?;
                let mut bytes=[0u8;8192];
                match ready.try_io(|fd|rustix::io::read(fd.get_ref(),&mut bytes).map_err(std::io::Error::from)) {
                    Ok(Ok(n))=>n==16 || bytes[..n].windows(9).any(|v|v==b"localtime") || bytes[..n].windows(8).any(|v|v==b"timezone"),
                    Ok(Err(_))=>return Err(()),Err(_)=>false,
                }
            },
            item=signals.next()=>{
                let message=item.ok_or(())?.map_err(|_| ())?;
                let h=message.header();
                let interface=h.interface().map(|i|i.as_str()).unwrap_or("");
                let member=h.member().map(|i|i.as_str()).unwrap_or("");
                (interface=="org.freedesktop.login1.Manager" && member=="PrepareForSleep") || (interface=="org.freedesktop.DBus.Properties" && h.path().is_some_and(|p|p.as_str()=="/org/freedesktop/timedate1"))
            },
        };
        if changed {
            for path in ["/etc/localtime", "/etc/timezone"] {
                let _ = inotify_add_watch(
                    notify.get_ref(),
                    path,
                    WatchFlags::CLOSE_WRITE
                        | WatchFlags::ATTRIB
                        | WatchFlags::MOVE_SELF
                        | WatchFlags::DELETE_SELF,
                );
            }
            state(out, "session", json!({"reconcile":true})).await?;
        }
    }
}
#[cfg(test)]
mod tests {
    use super::*;

    #[tokio::test]
    async fn boottime_expired() {
        let t = timer(TimerfdClockId::Boottime, now(ClockId::Boottime) - 1, false).unwrap();
        tokio::time::timeout(Duration::from_secs(1), tick(&t))
            .await
            .unwrap()
            .unwrap();
    }
}
