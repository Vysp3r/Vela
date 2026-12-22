#![forbid(unsafe_code)]
//! Optional child of the shell. Only anonymous pipes carry commands and events.
mod imap;
mod keyring;
#[cfg(test)]
mod tests;

use serde::Deserialize;
use serde_json::{Value, json};
use std::{
    collections::{HashMap, HashSet},
    time::Duration,
};
use tokio::{
    io::{AsyncBufReadExt, AsyncReadExt, AsyncWriteExt, BufReader},
    sync::mpsc,
    task::JoinSet,
    time::timeout,
};

type Result<T> = std::result::Result<T, &'static str>;
type Output = mpsc::Sender<Value>;

#[derive(Clone, Deserialize, PartialEq)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
struct Account {
    id: String,
    name: String,
    address: String,
    username: String,
    host: String,
    port: u16,
    start_tls: bool,
    folders: Vec<String>,
    webmail: String,
}
impl Account {
    fn valid(&self) -> bool {
        !self.id.is_empty()
            && self
                .id
                .bytes()
                .all(|c| c.is_ascii_alphanumeric() || c == b'-')
            && self
                .host
                .bytes()
                .all(|c| c.is_ascii_alphanumeric() || b".-:".contains(&c))
            && self.port > 0
            && (1..=8).contains(&self.folders.len())
            && self.folders.iter().collect::<HashSet<_>>().len() == self.folders.len()
            && [
                &self.id,
                &self.name,
                &self.address,
                &self.username,
                &self.host,
            ]
            .into_iter()
            .chain(&self.folders)
            .all(|v| !v.trim().is_empty() && v.len() <= 512 && !v.contains(char::is_control))
            && (self.webmail.is_empty() || self.webmail.starts_with("https://"))
    }
}
#[derive(Deserialize)]
#[serde(tag = "op", rename_all = "camelCase")]
enum Command {
    Configure {
        accounts: Vec<Account>,
        poll: u64,
        idle: bool,
        limit: usize,
        generation: u64,
    },
    Refresh,
    Reconnect,
    Read {
        id: String,
        folder: String,
        validity: u32,
        uid: u32,
    },
    Test {
        account: Account,
        password: String,
    },
    Save {
        account: Account,
        password: String,
    },
    Remove {
        account: Account,
    },
}
#[derive(Clone, Copy)]
enum Action {
    Refresh,
    Reconnect,
    Read(u32, u32),
}

async fn edit(command: Command) -> Result<()> {
    let (account, password, test) = match command {
        Command::Remove { account } if account.valid() => return keyring::remove(&account).await,
        Command::Test { account, password } => (account, password, true),
        Command::Save { account, password } => (account, password, false),
        _ => return Err("invalid"),
    };
    if !account.valid() || password.contains(['\r', '\n', '\0']) {
        return Err("invalid");
    }
    if !test && !password.is_empty() {
        return keyring::save(&account, &password).await;
    }
    let password = if password.is_empty() {
        keyring::load(&account).await?
    } else {
        password
    };
    if test {
        let mut session = imap::connect(&account, &password).await?;
        for folder in &account.folders {
            session
                .examine(imap::wire_folder(folder))
                .await
                .map_err(|_| "folder")?;
        }
    }
    Ok(())
}

#[derive(Default)]
struct Workers {
    tasks: JoinSet<()>,
    actions: HashMap<(String, String), mpsc::Sender<Action>>,
}
impl Workers {
    fn configure(&mut self, command: Command, out: &Output) -> Result<()> {
        let Command::Configure {
            accounts,
            poll,
            idle,
            limit,
            generation,
        } = command
        else {
            return Err("invalid");
        };
        if accounts.len() > 12
            || accounts.iter().map(|a| &a.id).collect::<HashSet<_>>().len() != accounts.len()
            || accounts.iter().any(|a| !a.valid())
            || !(30..=3600).contains(&poll)
            || !(1..=20).contains(&limit)
        {
            return Err("invalid");
        }
        *self = Self::default(); // dropping the JoinSet cancels even in-flight connects and IDLE
        for account in accounts {
            let gate = std::sync::Arc::new(tokio::sync::Mutex::new(false));
            for folder in &account.folders {
                let (sender, rx) = mpsc::channel(8);
                self.actions
                    .insert((account.id.clone(), folder.clone()), sender);
                let worker = imap::Worker {
                    account: account.clone(),
                    folder: folder.clone(),
                    poll,
                    idle,
                    limit,
                    generation,
                    gate: gate.clone(),
                    out: out.clone(),
                    rx,
                };
                self.tasks.spawn(worker.run());
            }
        }
        Ok(())
    }
    fn action(&self, command: Command) -> Result<()> {
        let action = match command {
            Command::Read {
                id,
                folder,
                validity,
                uid,
            } => {
                return self
                    .actions
                    .get(&(id, folder))
                    .ok_or("invalid")?
                    .try_send(Action::Read(validity, uid))
                    .map_err(|_| "busy");
            }
            Command::Refresh => Action::Refresh,
            Command::Reconnect => Action::Reconnect,
            _ => return Err("invalid"),
        };
        for sender in self.actions.values() {
            let _ = sender.try_send(action);
        }
        Ok(())
    }
}
async fn run(out: Output) -> std::io::Result<()> {
    let mut workers = Workers::default();
    let mut input = BufReader::new(tokio::io::stdin());
    let mut edits = JoinSet::new();
    loop {
        let mut data = Vec::new();
        (&mut input)
            .take(131073)
            .read_until(b'\n', &mut data)
            .await?;
        if data.last() != Some(&b'\n') {
            return Ok(());
        }
        let result = match serde_json::from_slice::<Command>(&data) {
            Ok(c @ Command::Configure { .. }) => workers.configure(c, &out),
            Ok(c @ (Command::Save { .. } | Command::Test { .. } | Command::Remove { .. })) => {
                while edits.try_join_next().is_some() {}
                if edits.is_empty() {
                    let tx = out.clone();
                    edits.spawn(async move {
                        let result = timeout(Duration::from_secs(22), edit(c))
                            .await
                            .unwrap_or(Err("timeout"));
                        let _ = tx.send(json!({"reply":true,"error":result.err()})).await;
                    });
                    Ok(())
                } else {
                    Err("busy")
                }
            }
            Ok(c) => workers.action(c),
            Err(_) => Err("invalid"),
        };
        if let Err(code) = result {
            let _ = out.send(json!({"error":code})).await;
        }
    }
}

#[tokio::main(flavor = "current_thread")]
async fn main() {
    std::panic::set_hook(Box::new(|_| eprintln!("Email worker failure")));
    let (out, mut events) = mpsc::channel::<Value>(32);
    let writer = async move {
        let mut pipe = tokio::io::stdout();
        while let Some(event) = events.recv().await {
            let mut bytes = event.to_string().into_bytes();
            bytes.push(b'\n');
            pipe.write_all(&bytes).await?;
            pipe.flush().await?;
        }
        Ok::<_, std::io::Error>(())
    };
    tokio::select! {_=run(out)=>{},_=writer=>{}}
}
