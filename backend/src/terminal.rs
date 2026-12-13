//! Launch the standard terminal resolver inside an already-owned UWSM app unit.
use std::{collections::HashMap, os::unix::process::CommandExt, process::Command, time::Duration};

pub async fn run() -> Result<(), ()> {
    let selected = crate::runtime::command("xdg-terminal-exec", &["--print-id"], 5).await;
    let message = match selected {
        Ok(id) if !id.trim().is_empty() => {
            // exec preserves argv, working directory, launch tokens and the app cgroup.
            let _ = Command::new("xdg-terminal-exec")
                .arg("--")
                .args(std::env::args_os().skip(2))
                .exec();
            "Could not start xdg-terminal-exec. Check that it is installed and executable."
        }
        _ => {
            "No terminal available. Install xdg-terminal-exec and a supported terminal; choose its desktop entry in ~/.config/xdg-terminals.list."
        }
    };
    eprintln!("{message}");
    let _ = tokio::time::timeout(Duration::from_secs(3), async {
        let connection = zbus::Connection::session().await?;
        connection
            .call_method(
                Some("org.freedesktop.Notifications"),
                "/org/freedesktop/Notifications",
                Some("org.freedesktop.Notifications"),
                "Notify",
                &(
                    "Vela",
                    0u32,
                    "utilities-terminal",
                    "Terminal unavailable",
                    message,
                    Vec::<String>::new(),
                    HashMap::<String, zbus::zvariant::Value<'_>>::new(),
                    -1i32,
                ),
            )
            .await
    })
    .await;
    Err(())
}
