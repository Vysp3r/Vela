//! End-to-end test of the tray host against a real (headless) X server: create
//! a client icon window, dock it, and assert it is embedded, captured, and
//! removed.
//!
//! Requires a running X server (`$DISPLAY`). When none is reachable the test
//! prints a skip notice and passes, so it stays green in headless CI without
//! Xvfb. To run it locally against a throwaway server:
//!
//! ```sh
//! xvfb-run -a cargo test -p xembsni-tray-host
//! ```

use std::sync::mpsc;
use std::thread;
use std::time::{Duration, Instant};

use x11rb::connection::Connection;
use x11rb::protocol::xproto::{
    AtomEnum, ClientMessageEvent, ConnectionExt as _, CreateWindowAux, EventMask, PropMode,
    WindowClass,
};
use x11rb::rust_connection::RustConnection;
use x11rb::wrapper::ConnectionExt as _;
use xembsni_tray_host::{IconEvent, IconImage, TrayHost};

const SYSTEM_TRAY_REQUEST_DOCK: u32 = 0;
const ICON_SIZE: u16 = 24;
const RED: u32 = 0x00ff_0000;

fn x_server_available() -> bool {
    if std::env::var("VELA_TRAY_ISOLATED").as_deref() != Ok("1") {
        return false;
    }
    match x11rb::connect(None) {
        Ok(_) => true,
        Err(err) => {
            eprintln!("skipping: no X server available ({err})");
            false
        }
    }
}

/// Create a client icon window (unmapped, solid red background) and dock it,
/// discovering the tray owner via the `_NET_SYSTEM_TRAY_S<n>` selection exactly
/// as a real client would. Returns the client connection (kept alive so the
/// window survives) and the icon window id.
fn dock_icon(
    setup: impl FnOnce(&RustConnection, u32, u32) -> anyhow::Result<()>,
) -> anyhow::Result<(RustConnection, u32)> {
    let (conn, screen_num) = x11rb::connect(None)?;
    let root = conn.setup().roots[screen_num].root;
    let visual = conn.setup().roots[screen_num].root_visual;

    let icon = conn.generate_id()?;
    conn.create_window(
        x11rb::COPY_DEPTH_FROM_PARENT,
        icon,
        root,
        0,
        0,
        ICON_SIZE,
        ICON_SIZE,
        0,
        WindowClass::INPUT_OUTPUT,
        visual,
        &CreateWindowAux::new().background_pixel(RED),
    )?;
    conn.change_property8(
        PropMode::REPLACE,
        icon,
        AtomEnum::WM_CLASS,
        AtomEnum::STRING,
        b"testicon\0TestIcon\0",
    )?;

    setup(&conn, root, icon)?;
    let selection = conn
        .intern_atom(false, format!("_NET_SYSTEM_TRAY_S{screen_num}").as_bytes())?
        .reply()?
        .atom;
    let opcode = conn
        .intern_atom(false, b"_NET_SYSTEM_TRAY_OPCODE")?
        .reply()?
        .atom;
    let owner = conn.get_selection_owner(selection)?.reply()?.owner;
    assert_ne!(owner, x11rb::NONE, "tray host did not own the selection");

    let msg = ClientMessageEvent::new(
        32,
        owner,
        opcode,
        [x11rb::CURRENT_TIME, SYSTEM_TRAY_REQUEST_DOCK, icon, 0, 0],
    );
    conn.send_event(false, owner, EventMask::NO_EVENT, msg)?;
    conn.flush()?;
    Ok((conn, icon))
}

fn has_red_pixel(image: &IconImage) -> bool {
    image
        .argb32
        .chunks_exact(4)
        .any(|px| px == [0xff, 0xff, 0x00, 0x00])
}

#[test]
fn icon_is_embedded_captured_and_removed() -> anyhow::Result<()> {
    if !x_server_available() {
        return Ok(());
    }

    let host = TrayHost::acquire()?;
    let waker = host.waker()?;
    let (tx, rx) = mpsc::channel();
    let loop_thread = thread::spawn(move || host.run(|event| tx.send(event).unwrap()));

    thread::sleep(Duration::from_millis(100));
    let (client, icon) = dock_icon(|_, _, _| Ok(()))?;

    // Expect an Added event for our window, then a captured red image (either
    // on Added or a subsequent Updated once the server paints the background).
    let mut added = false;
    let mut captured_red = false;
    let deadline = Instant::now() + Duration::from_secs(5);
    while Instant::now() < deadline && !(added && captured_red) {
        match rx.recv_timeout(Duration::from_millis(500)) {
            Ok(IconEvent::Added { meta, image }) => {
                assert_eq!(meta.id, icon);
                assert_eq!(meta.app_id, "testicon");
                added = true;
                if image.as_ref().is_some_and(has_red_pixel) {
                    captured_red = true;
                }
            }
            Ok(IconEvent::Updated { id, image }) if id == icon => {
                captured_red |= has_red_pixel(&image);
            }
            Ok(_) => {}
            Err(mpsc::RecvTimeoutError::Timeout) => {}
            Err(e) => panic!("event channel closed: {e}"),
        }
    }
    assert!(added, "never received an Added event");
    assert!(captured_red, "never captured the icon's red pixels");

    // A compositor may move the parent onscreen; its shape must still hide it.
    use x11rb::protocol::shape::{ConnectionExt as _, SK};
    let parent = client.query_tree(icon)?.reply()?.parent;
    for kind in [SK::BOUNDING, SK::INPUT] {
        assert!(
            client
                .shape_get_rectangles(parent, kind)?
                .reply()?
                .rectangles
                .is_empty()
        );
    }

    // Destroying the client window should surface a Removed event.
    client.destroy_window(icon)?;
    client.flush()?;
    let mut removed = false;
    let deadline = Instant::now() + Duration::from_secs(5);
    while Instant::now() < deadline && !removed {
        match rx.recv_timeout(Duration::from_millis(500)) {
            Ok(IconEvent::Removed { id }) if id == icon => removed = true,
            Ok(_) => {}
            Err(mpsc::RecvTimeoutError::Timeout) => {}
            Err(e) => panic!("event channel closed: {e}"),
        }
    }
    assert!(removed, "never received a Removed event");

    waker.wake()?;
    loop_thread.join().expect("event loop thread panicked")?;
    Ok(())
}

#[test]
fn only_restore_the_wine_tray_we_hid() -> anyhow::Result<()> {
    use x11rb::protocol::xproto::MapState;
    if !x_server_available() {
        return Ok(());
    }
    let host = TrayHost::acquire()?;
    let waker = host.waker()?;
    let (tx, rx) = mpsc::channel();
    let worker = thread::spawn(move || {
        host.run(|event| {
            if let IconEvent::Added { .. } = event {
                tx.send(()).unwrap();
            }
        })
    });
    let mut windows = [0; 3];
    let (client, _icon) = dock_icon(|conn, root, icon| {
        let pid = conn.intern_atom(false, b"_NET_WM_PID")?.reply()?.atom;
        let identify = |window| -> anyhow::Result<()> {
            conn.change_property8(
                PropMode::REPLACE,
                window,
                AtomEnum::WM_CLASS,
                AtomEnum::STRING,
                b"explorer.exe\0Explorer\0",
            )?;
            conn.change_property32(
                PropMode::REPLACE,
                window,
                pid,
                AtomEnum::CARDINAL,
                &[std::process::id()],
            )?;
            Ok(())
        };
        identify(icon)?;
        for (i, window) in windows.iter_mut().enumerate() {
            *window = conn.generate_id()?;
            conn.create_window(
                0,
                *window,
                root,
                0,
                0,
                80,
                40,
                0,
                WindowClass::INPUT_OUTPUT,
                0,
                &CreateWindowAux::new(),
            )?;
            identify(*window)?;
            if i != 1 {
                conn.change_property8(
                    PropMode::REPLACE,
                    *window,
                    AtomEnum::WM_NAME,
                    AtomEnum::STRING,
                    b"Wine System Tray",
                )?;
            }
            if i != 2 {
                conn.map_window(*window)?;
            }
        }
        Ok(())
    })?;
    rx.recv_timeout(Duration::from_secs(5))?;
    let states = || -> anyhow::Result<Vec<_>> {
        windows
            .iter()
            .map(|&w| Ok(client.get_window_attributes(w)?.reply()?.map_state))
            .collect()
    };
    let during = states()?;
    waker.wake()?;
    worker.join().unwrap()?;
    let after = states()?;
    use MapState as M;
    assert_eq!(
        (during, after),
        (
            vec![M::UNMAPPED, M::VIEWABLE, M::UNMAPPED],
            vec![M::VIEWABLE, M::VIEWABLE, M::UNMAPPED],
        )
    );
    Ok(())
}

#[test]
fn shutdown_never_maps_the_icon_as_a_toplevel() -> anyhow::Result<()> {
    if !x_server_available() {
        return Ok(());
    }
    use x11rb::protocol::Event;
    use x11rb::protocol::xproto::{ChangeWindowAttributesAux, MapState};

    let host = TrayHost::acquire()?;
    let waker = host.waker()?;
    let (tx, rx) = mpsc::channel();
    let worker = thread::spawn(move || {
        host.run(|event| {
            if let IconEvent::Added { .. } = event {
                tx.send(()).unwrap();
            }
        })
    });
    let (client, icon) = dock_icon(|conn, _, icon| {
        conn.change_window_attributes(
            icon,
            &ChangeWindowAttributesAux::new().event_mask(EventMask::STRUCTURE_NOTIFY),
        )?;
        Ok(())
    })?;
    rx.recv_timeout(Duration::from_secs(5))?;
    let tree = client.query_tree(icon)?.reply()?;
    assert_ne!(tree.parent, tree.root);
    assert_eq!(
        client.get_window_attributes(icon)?.reply()?.map_state,
        MapState::VIEWABLE
    );
    waker.wake()?;
    worker.join().unwrap()?;
    assert_eq!(client.query_tree(icon)?.reply()?.parent, tree.root);
    assert_eq!(
        client.get_window_attributes(icon)?.reply()?.map_state,
        MapState::UNMAPPED
    );
    let xembed = client.intern_atom(false, b"_XEMBED")?.reply()?.atom;
    let mut notified = false;
    let mut detached = false;
    while let Some(event) = client.poll_for_event()? {
        match event {
            Event::ClientMessage(msg) if msg.type_ == xembed => {
                assert_eq!(msg.data.as_data32(), [0, 0, 0, tree.parent, 0]);
                notified = true;
            }
            Event::ReparentNotify(ev) if ev.parent == tree.root => detached = true,
            Event::MapNotify(_) if detached => panic!("icon exposed to the window manager"),
            _ => {}
        }
    }
    assert!(notified && detached);
    Ok(())
}
