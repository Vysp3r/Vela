//! [`TrayControl`]: injects pointer interactions into embedded icon windows.
//!
//! This runs on its own X11 connection so it can be used from async tasks
//! (the SNI side) without touching the blocking host event loop. Interactions
//! are delivered as synthetic `ButtonPress`/`ButtonRelease` events sent
//! directly to the icon window after synchronizing its screen position.

use std::collections::HashMap;
use std::sync::{Arc, Condvar, Mutex};
use std::time::Duration;
use x11rb::properties::{WmSizeHints, WmSizeHintsSpecification};

use tracing::debug;
use x11rb::connection::Connection;
use x11rb::protocol::xproto::{
    ButtonPressEvent, ConfigureNotifyEvent, ConfigureWindowAux, ConnectionExt as _, EventMask,
};
use x11rb::rust_connection::RustConnection;

use crate::{IconId, Result};

/// X11 button numbers.
const BUTTON_LEFT: u8 = 1;
const BUTTON_MIDDLE: u8 = 2;
const BUTTON_RIGHT: u8 = 3;
const BUTTON_SCROLL_UP: u8 = 4;
const BUTTON_SCROLL_DOWN: u8 = 5;
const BUTTON_SCROLL_LEFT: u8 = 6;
const BUTTON_SCROLL_RIGHT: u8 = 7;

#[derive(Default)]
pub(crate) struct Docks {
    icons: Mutex<HashMap<IconId, Dock>>,
    changed: Condvar,
}

struct Dock {
    container: u32,
    position: Option<(i32, i32)>,
}

impl Docks {
    pub fn update(&self, conn: &RustConnection, icon: IconId, container: u32) {
        let position = WmSizeHints::get_normal_hints(conn, icon)
            .ok()
            .and_then(|cookie| cookie.reply().ok().flatten())
            .and_then(|hints| hints.position)
            .and_then(|(source, x, y)| {
                matches!(source, WmSizeHintsSpecification::ProgramSpecified).then_some((x, y))
            });
        self.icons.lock().unwrap().insert(
            icon,
            Dock {
                container,
                position,
            },
        );
        self.changed.notify_all();
    }

    pub fn remove(&self, icon: IconId) {
        self.icons.lock().unwrap().remove(&icon);
        self.changed.notify_all();
    }
}

/// A cheaply-cloneable handle for delivering interactions to embedded icons.
#[derive(Clone)]
pub struct TrayControl {
    conn: Arc<RustConnection>,
    root: u32,
    docks: Arc<Docks>,
}

impl std::fmt::Debug for TrayControl {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("TrayControl").finish_non_exhaustive()
    }
}

impl TrayControl {
    /// Open a fresh connection to the same display for injecting events.
    pub(crate) fn connect(docks: Arc<Docks>) -> Result<Self> {
        let (conn, screen_num) = x11rb::connect(None)?;
        let root = conn.setup().roots[screen_num].root;
        Ok(Self {
            docks,
            conn: Arc::new(conn),
            root,
        })
    }

    /// Primary action (left click). `x`/`y` are the host-provided root
    /// coordinates of the interaction (where a resulting menu should appear).
    pub fn activate(&self, icon: IconId, x: i32, y: i32) -> Result<()> {
        self.click(icon, BUTTON_LEFT, x, y)
    }

    /// Secondary action (middle click).
    pub fn secondary_activate(&self, icon: IconId, x: i32, y: i32) -> Result<()> {
        self.click(icon, BUTTON_MIDDLE, x, y)
    }

    /// Context menu (right click) — most legacy tray icons pop their own menu.
    pub fn context_menu(&self, icon: IconId, x: i32, y: i32) -> Result<()> {
        self.click(icon, BUTTON_RIGHT, x, y)
    }

    /// Scroll by `delta` steps along the given axis (positive = up/right).
    pub fn scroll(&self, icon: IconId, delta: i32, horizontal: bool) -> Result<()> {
        if delta == 0 {
            return Ok(());
        }
        let button = match (horizontal, delta > 0) {
            (false, true) => BUTTON_SCROLL_UP,
            (false, false) => BUTTON_SCROLL_DOWN,
            (true, true) => BUTTON_SCROLL_RIGHT,
            (true, false) => BUTTON_SCROLL_LEFT,
        };
        for _ in 0..delta.unsigned_abs().min(10) {
            self.click(icon, button, 0, 0)?;
        }
        Ok(())
    }

    /// Send a press+release of `button` on the icon window. `root_x`/`root_y`
    /// are the interaction's screen coordinates (from the SNI host) so the app
    /// can place any resulting menu correctly; if zero we use the X pointer.
    fn click(&self, icon: IconId, button: u8, root_x: i32, root_y: i32) -> Result<()> {
        let geo = self.conn.get_geometry(icon)?.reply()?;
        let (ex, ey) = ((geo.width / 2) as i16, (geo.height / 2) as i16);
        let (rx, ry) = if root_x != 0 || root_y != 0 {
            (
                root_x.clamp(0, i16::MAX as i32) as i16,
                root_y.clamp(0, i16::MAX as i32) as i16,
            )
        } else {
            let pointer = self.conn.query_pointer(self.root)?.reply()?;
            (pointer.root_x.max(ex), pointer.root_y.max(ey))
        };

        // Wine hit-tests the root coordinates against its cached Windows
        // rectangle. Sending a click at the visible tray while leaving the
        // embedded icon offscreen delivers X events but no tray callback.
        // Only move our embedding container, never a detached client's window.
        let parent = self.conn.query_tree(icon)?.reply()?.parent;
        if self
            .docks
            .icons
            .lock()
            .unwrap()
            .get(&icon)
            .map(|d| d.container)
            != Some(parent)
        {
            return Ok(());
        }
        self.conn
            .configure_window(
                parent,
                &ConfigureWindowAux::new()
                    .x(i32::from(rx) - i32::from(ex) - i32::from(geo.x))
                    .y(i32::from(ry) - i32::from(ey) - i32::from(geo.y)),
            )?
            .check()?;
        let position = self
            .conn
            .translate_coordinates(icon, self.root, 0, 0)?
            .reply()?;
        let configure = ConfigureNotifyEvent {
            response_type: x11rb::protocol::xproto::CONFIGURE_NOTIFY_EVENT,
            sequence: 0,
            event: icon,
            window: icon,
            above_sibling: x11rb::NONE,
            x: position.dst_x,
            y: position.dst_y,
            width: geo.width,
            height: geo.height,
            border_width: 0,
            override_redirect: false,
        };
        self.conn
            .send_event(false, icon, EventMask::STRUCTURE_NOTIFY, configure)?
            .check()?;
        // Wine posts a Win32 state change after ConfigureNotify. Clients
        // that publish PPosition can signal completion through PropertyNotify.
        // Hints are optional, so never require an acknowledgement.
        let target = (i32::from(position.dst_x), i32::from(position.dst_y));
        let (icons, _) = self
            .docks
            .changed
            .wait_timeout_while(
                self.docks.icons.lock().unwrap(),
                Duration::from_millis(50),
                |icons| {
                    icons.get(&icon).is_some_and(|dock| {
                        dock.container == parent && dock.position.is_some_and(|pos| pos != target)
                    })
                },
            )
            .unwrap();
        if icons.get(&icon).map(|d| d.container) != Some(parent) {
            return Ok(());
        }
        drop(icons);
        if self.conn.query_tree(icon)?.reply()?.parent != parent {
            return Ok(());
        }
        let (rx, ry) = (
            position.dst_x.saturating_add(ex),
            position.dst_y.saturating_add(ey),
        );

        let press = ButtonPressEvent {
            response_type: x11rb::protocol::xproto::BUTTON_PRESS_EVENT,
            detail: button,
            sequence: 0,
            time: x11rb::CURRENT_TIME,
            root: self.root,
            event: icon,
            child: x11rb::NONE,
            root_x: rx,
            root_y: ry,
            event_x: ex,
            event_y: ey,
            state: 0u16.into(),
            same_screen: true,
        };
        let mut release = press;
        release.response_type = x11rb::protocol::xproto::BUTTON_RELEASE_EVENT;
        // Reflect the held button in the release event's modifier state.
        let held: u16 = match button {
            BUTTON_LEFT => 0x100,
            BUTTON_MIDDLE => 0x200,
            BUTTON_RIGHT => 0x400,
            _ => 0,
        };
        release.state = held.into();

        let mask = EventMask::BUTTON_PRESS | EventMask::BUTTON_RELEASE;
        self.conn.send_event(true, icon, mask, press)?;
        self.conn.send_event(true, icon, mask, release)?;
        self.conn.flush()?;
        debug!(icon = format_args!("{icon:#010x}"), button, "sent click");
        Ok(())
    }
}
