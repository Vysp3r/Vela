//! Shared bounded operations for optional runtime modules. No request payload is logged.
use crate::protocol::{LIMIT, Output, Request, emit};
use serde_json::{Value, json};
use std::{
    path::{Path, PathBuf},
    process::Stdio,
    time::Duration,
};
use tokio::{io::AsyncReadExt, process::Command, sync::mpsc};
pub type Error = &'static str;
pub type Pending = std::rc::Rc<std::cell::RefCell<std::collections::BTreeSet<u64>>>;
pub struct Completion {
    pub id: u64,
    pub pending: Pending,
    pub out: Output,
}
impl Drop for Completion {
    fn drop(&mut self) {
        if self.pending.borrow_mut().remove(&self.id) {
            let value = json!({"v":1,"type":"response","id":self.id,"ok":false,"code":"cancelled"});
            if let Err(mpsc::error::TrySendError::Full(value)) = self.out.try_send(value) {
                // Drop cannot await. Retain only this bounded reply (no request or
                // resource owner) until the standard output deadline expires.
                let out = self.out.clone();
                tokio::task::spawn_local(async move {
                    let _ = emit(&out, value).await;
                });
            }
        }
    }
}
impl Completion {
    pub async fn reply(&self, result: Result<Value, Error>) {
        if self.pending.borrow_mut().remove(&self.id) {
            reply(&self.out, self.id, result).await;
        }
    }
}
pub struct Work {
    pub request: Request,
    pub deadline: tokio::time::Instant,
    pub completion: Completion,
}
pub async fn reply(out: &Output, id: u64, result: Result<Value, Error>) {
    let value = match result {
        Ok(data) => {
            let mut frame = json!({"v":1,"type":"response","id":id,"ok":true});
            frame["data"] = data;
            frame
        }
        Err(error) => {
            json!({"v":1,"type":"response","id":id,"ok":false,"code":"operation_failed","message":error})
        }
    };
    let _ = emit(out, value).await;
}
pub async fn command(program: &str, args: &[&str], seconds: u64) -> Result<String, Error> {
    command_with_status(program, args, seconds)
        .await
        .map_err(|error| match error {
            CommandError::Other(message) => message,
            CommandError::Exit(_) => "Tool failed.",
            CommandError::TimedOut => "Tool timed out.",
        })
}

pub enum CommandError {
    Other(Error),
    Exit(Option<i32>),
    TimedOut,
}
impl From<Error> for CommandError {
    fn from(message: Error) -> Self {
        Self::Other(message)
    }
}
pub async fn command_with_status(
    program: &str,
    args: &[&str],
    seconds: u64,
) -> Result<String, CommandError> {
    let mut child = Command::new(program)
        .args(args)
        .env("LC_ALL", "C")
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .kill_on_drop(true)
        .spawn()
        .map_err(|_| "Required tool unavailable.")?;
    let mut stdout = child
        .stdout
        .take()
        .ok_or("Tool response unavailable.")?
        .take((LIMIT + 1) as u64);
    let operation = async {
        let mut bytes = Vec::new();
        stdout
            .read_to_end(&mut bytes)
            .await
            .map_err(|_| "Tool read failed.")?;
        if bytes.len() > LIMIT {
            return Err("Tool response too large.".into());
        }
        let status = child.wait().await.map_err(|_| "Tool failed.")?;
        if !status.success() {
            return Err(CommandError::Exit(status.code()));
        }
        String::from_utf8(bytes).map_err(|_| "Invalid tool response.".into())
    };
    tokio::time::timeout(Duration::from_secs(seconds), operation)
        .await
        .map_err(|_| CommandError::TimedOut)?
}
pub fn xdg_home(variable: &str, default: &str) -> PathBuf {
    std::env::var_os(variable)
        .map(PathBuf::from)
        .filter(|path| path.is_absolute())
        .unwrap_or_else(|| {
            PathBuf::from(std::env::var_os("HOME").unwrap_or_default()).join(default)
        })
}

pub fn config_home() -> PathBuf {
    xdg_home("XDG_CONFIG_HOME", ".config")
}
pub fn runtime_dir() -> PathBuf {
    std::env::var_os("XDG_RUNTIME_DIR")
        .map(PathBuf::from)
        .unwrap_or_else(|| {
            PathBuf::from(format!("/run/user/{}", rustix::process::getuid().as_raw()))
        })
}
pub fn read(path: &Path) -> Result<Vec<u8>, Error> {
    use std::io::Read;
    use std::os::unix::fs::OpenOptionsExt;
    let mut bytes = Vec::new();
    let file = std::fs::OpenOptions::new()
        .read(true)
        .custom_flags(rustix::fs::OFlags::NONBLOCK.bits() as i32)
        .open(path)
        .map_err(|_| "File unavailable.")?;
    if !file.metadata().map_err(|_| "File unavailable.")?.is_file() {
        return Err("Not a regular file.");
    }
    file.take((LIMIT + 1) as u64)
        .read_to_end(&mut bytes)
        .map_err(|_| "File read failed.")?;
    if bytes.len() > LIMIT {
        return Err("File too large.");
    }
    Ok(bytes)
}
pub fn sha256(bytes: &[u8]) -> String {
    use sha2::{Digest, Sha256};
    use std::fmt::Write as _;
    let digest = Sha256::digest(bytes);
    let mut encoded = String::with_capacity(digest.len() * 2);
    for byte in digest {
        write!(encoded, "{byte:02x}").expect("write to String");
    }
    encoded
}

pub fn read_optional(path: &Path, limit: usize) -> std::io::Result<Option<Vec<u8>>> {
    use std::io::Read;
    use std::os::unix::fs::OpenOptionsExt;
    let file = match std::fs::OpenOptions::new()
        .read(true)
        .custom_flags((rustix::fs::OFlags::NOFOLLOW | rustix::fs::OFlags::NONBLOCK).bits() as i32)
        .open(path)
    {
        Ok(file) => file,
        Err(error) if error.kind() == std::io::ErrorKind::NotFound => return Ok(None),
        Err(error) => return Err(error),
    };
    if !file.metadata()?.is_file() {
        return Err(std::io::Error::other("Not a regular file"));
    }
    let mut bytes = Vec::new();
    file.take((limit + 1) as u64).read_to_end(&mut bytes)?;
    if bytes.len() > limit {
        return Err(std::io::Error::other("File too large"));
    }
    Ok(Some(bytes))
}

pub fn atomic_file(path: &Path, bytes: &[u8]) -> std::io::Result<()> {
    atomic_file_mode(path, bytes, 0o600)
}

pub fn atomic_file_mode(path: &Path, bytes: &[u8], mode: u32) -> std::io::Result<()> {
    use std::io::Write;
    use std::os::unix::fs::PermissionsExt;
    let parent = path
        .parent()
        .ok_or_else(|| std::io::Error::other("Missing file parent"))?;
    ensure_parent(parent)?;
    let mut temporary = tempfile::NamedTempFile::new_in(parent)?;
    temporary.write_all(bytes)?;
    temporary
        .as_file()
        .set_permissions(std::fs::Permissions::from_mode(mode))?;
    temporary.as_file().sync_all()?;
    temporary.persist(path).map_err(|error| error.error)?;
    std::fs::File::open(parent)?.sync_all()
}

fn ensure_parent(parent: &Path) -> std::io::Result<()> {
    use std::os::unix::fs::DirBuilderExt;
    std::fs::DirBuilder::new()
        .recursive(true)
        .mode(0o700)
        .create(parent)
}

pub fn open_lock(path: &Path) -> std::io::Result<std::fs::File> {
    use std::os::unix::fs::OpenOptionsExt;
    let parent = path
        .parent()
        .ok_or_else(|| std::io::Error::other("Missing lock parent"))?;
    ensure_parent(parent)?;
    let file = std::fs::OpenOptions::new()
        .read(true)
        .write(true)
        .create(true)
        .truncate(false)
        .mode(0o600)
        .custom_flags((rustix::fs::OFlags::NOFOLLOW | rustix::fs::OFlags::NONBLOCK).bits() as i32)
        .open(path)?;
    if !file.metadata()?.is_file() {
        return Err(std::io::Error::other("Unsupported lock file"));
    }
    Ok(file)
}

pub fn file_lock(path: &Path) -> std::io::Result<std::fs::File> {
    let file = open_lock(path)?;
    rustix::fs::flock(&file, rustix::fs::FlockOperation::LockExclusive)?;
    Ok(file)
}

pub async fn lock_async(file: &std::fs::File, seconds: u64) -> std::io::Result<()> {
    tokio::time::timeout(std::time::Duration::from_secs(seconds), async {
        loop {
            match rustix::fs::flock(file, rustix::fs::FlockOperation::NonBlockingLockExclusive) {
                Ok(()) => return Ok(()),
                Err(rustix::io::Errno::AGAIN) => {
                    tokio::time::sleep(std::time::Duration::from_millis(100)).await
                }
                Err(error) => return Err(error.into()),
            }
        }
    })
    .await
    .map_err(std::io::Error::other)?
}

pub fn installed(name: &str) -> bool {
    use std::os::unix::fs::PermissionsExt;
    let executable = |path: &Path| {
        path.metadata()
            .is_ok_and(|m| m.is_file() && m.permissions().mode() & 0o111 != 0)
    };
    let path = Path::new(name);
    if path.is_absolute() {
        executable(path)
    } else {
        std::env::split_paths(&std::env::var_os("PATH").unwrap_or_default())
            .any(|p| executable(&p.join(path)))
    }
}
pub async fn run(name: &'static str, _out: Output, mut requests: mpsc::Receiver<Work>) {
    let mut icon_lookup = crate::desktop_style::IconLookup::default();
    while let Some(work) = requests.recv().await {
        let operation = async {
            match name {
                "desktop_style" => {
                    crate::desktop_style::request(work.request.params, &mut icon_lookup).await
                }
                "appearance" => crate::appearance::set(work.request.params).await,
                "network_actions" => crate::network_actions::action(work.request.params).await,
                "audio_actions" => crate::audio::action(work.request.params).await,
                "brightness" => crate::brightness::request(work.request.params).await,
                "display_reads" if work.request.method == "display.preview" => {
                    crate::display::workspace_previews(work.request.params["revision"].as_str())
                        .await
                }
                "display_reads" => crate::display_read::snapshot().await,
                "tray_actions" => crate::tray::context_menu(work.request.params).await,
                _ => Err("Unknown operation."),
            }
        };
        let result = if tokio::time::Instant::now() >= work.deadline {
            Err("Request expired before execution.")
        } else {
            tokio::time::timeout_at(work.deadline, operation)
                .await
                .unwrap_or(Err("Operation timed out; refresh before retrying."))
        };
        work.completion.reply(result).await;
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn bounded_files_and_fifo_refusal() {
        let dir = tempfile::tempdir().unwrap();
        let file = dir.path().join("data");
        std::fs::write(&file, vec![0; LIMIT + 1]).unwrap();
        assert!(read(&file).is_err());
        let fifo = dir.path().join("fifo");
        assert!(
            std::process::Command::new("mkfifo")
                .arg(&fifo)
                .status()
                .unwrap()
                .success()
        );
        assert_eq!(read(&fifo).unwrap_err(), "Not a regular file.");
    }
    #[tokio::test]
    async fn cancellation_survives_output_backpressure() {
        tokio::task::LocalSet::new()
            .run_until(async {
                let (out, mut rx) = mpsc::channel(1);
                out.send(json!({"queued":true})).await.unwrap();
                let pending: Pending = Default::default();
                pending.borrow_mut().insert(42);
                drop(Completion {
                    id: 42,
                    pending: pending.clone(),
                    out,
                });
                assert!(pending.borrow().is_empty());
                assert_eq!(rx.recv().await.unwrap()["queued"], true);
                let reply = tokio::time::timeout(Duration::from_secs(1), rx.recv())
                    .await
                    .unwrap()
                    .unwrap();
                assert_eq!(reply["id"], 42);
                assert_eq!(reply["code"], "cancelled");
            })
            .await;
    }
}
