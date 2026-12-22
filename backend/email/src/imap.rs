use super::{Account, Action, Output, Result, keyring};
use async_imap::{
    Client, Session,
    imap_proto::{Response, Status},
    types::UnsolicitedResponse,
};
use base64::{Engine as _, engine::general_purpose::STANDARD_NO_PAD};
use futures_util::TryStreamExt;
use mailparse::MailHeaderMap;
use serde_json::{Value, json};
use std::{
    collections::{HashMap, HashSet},
    sync::Arc,
    time::{Duration, SystemTime},
};
use tokio::{
    net::TcpStream,
    sync::{Mutex, mpsc},
    time::{Instant, sleep, timeout},
};
use tokio_native_tls::{TlsConnector, TlsStream, native_tls};

type Mail = Session<TlsStream<TcpStream>>;
const NETWORK: &str = "network";
const DEADLINE: Duration = Duration::from_secs(25);

pub async fn connect(a: &Account, password: &str) -> Result<Mail> {
    let mut tcp = TcpStream::connect((a.host.as_str(), a.port))
        .await
        .map_err(|_| NETWORK)?;
    if a.start_tls {
        let mut client = Client::new(tcp);
        client
            .read_response()
            .await
            .map_err(|_| NETWORK)?
            .ok_or(NETWORK)?;
        client
            .run_command_and_check_ok("STARTTLS", None)
            .await
            .map_err(|_| "tls")?;
        tcp = client.into_inner();
    }
    let connector = TlsConnector::from(native_tls::TlsConnector::new().map_err(|_| "tls")?);
    let stream = connector.connect(&a.host, tcp).await.map_err(|_| "tls")?;
    let mut client = Client::new(stream);
    if !a.start_tls {
        client
            .read_response()
            .await
            .map_err(|_| NETWORK)?
            .ok_or(NETWORK)?;
    }
    client
        .login(&a.username, password)
        .await
        .map_err(|(e, _)| match e {
            async_imap::error::Error::No(_) | async_imap::error::Error::Bad(_) => "auth",
            _ => NETWORK,
        })
}

// IMAP4rev1 mailbox names use modified UTF-7.
pub fn wire_folder(folder: &str) -> String {
    let mut result = String::new();
    let mut encoded = Vec::new();
    for c in folder.chars().chain(['\0']) {
        if c.is_ascii() {
            if !encoded.is_empty() {
                result.push('&');
                result.push_str(&STANDARD_NO_PAD.encode(&encoded).replace('/', ","));
                result.push('-');
                encoded.clear();
            }
            if c != '\0' {
                result.push(c);
            }
            if c == '&' {
                result.push('-');
            }
        } else {
            for unit in c.encode_utf16(&mut [0; 2]) {
                encoded.extend(unit.to_be_bytes());
            }
        }
    }
    result
}

#[derive(Default)]
pub(super) struct Snapshot {
    validity: u32,
    highest: u32,
    headers: HashMap<u32, Value>,
}
impl Snapshot {
    // A new process or a replaced mailbox always takes a silent baseline. Retain
    // the high-water mark through reconnects, deletions and flag changes.
    pub(super) fn advance(
        &mut self,
        validity: u32,
        next: Option<u32>,
        ids: &HashSet<u32>,
    ) -> usize {
        let fresh = if self.validity == validity {
            ids.iter().filter(|&&uid| uid > self.highest).count()
        } else {
            self.headers.clear();
            self.highest = 0;
            self.validity = validity;
            0
        };
        self.highest = self
            .highest
            .max(next.unwrap_or(1).saturating_sub(1))
            .max(ids.iter().copied().max().unwrap_or(0));
        fresh
    }
    async fn sync(&mut self, s: &mut Mail, worker: &Worker, action: Action) -> Result<Value> {
        let mailbox = s
            .select(wire_folder(&worker.folder))
            .await
            .map_err(|e| match e {
                async_imap::error::Error::No(_) => "folder",
                _ => NETWORK,
            })?;
        let validity = mailbox.uid_validity.filter(|v| *v > 0).ok_or("folder")?;
        if let Action::Read(epoch, uid) = action {
            if epoch != validity || uid == 0 {
                return Err("stale");
            }
            s.run_command_and_check_ok(format!("UID STORE {uid} +FLAGS.SILENT (\\Seen)"))
                .await
                .map_err(|_| "read")?;
        }
        while s.unsolicited_responses.try_recv().is_ok() {}
        let ids = s
            .uid_search("UNSEEN UNDELETED")
            .await
            .map_err(|_| NETWORK)?;
        let mut recent: Vec<_> = ids.iter().copied().collect();
        if recent.len() > worker.limit {
            recent.select_nth_unstable_by(worker.limit, |a, b| b.cmp(a));
            recent.truncate(worker.limit);
        }
        recent.sort_unstable_by(|a, b| b.cmp(a));
        let missing: Vec<_> = recent
            .iter()
            .filter(|uid| self.validity != validity || !self.headers.contains_key(uid))
            .map(u32::to_string)
            .collect();
        let mut fetched = HashMap::new();
        if !missing.is_empty() {
            let mut rows = s
                .uid_fetch(
                    missing.join(","),
                    "(UID INTERNALDATE BODY.PEEK[HEADER.FIELDS (FROM SUBJECT)]<0.8192>)",
                )
                .await
                .map_err(|_| NETWORK)?;
            while let Some(row) = rows.try_next().await.map_err(|_| NETWORK)? {
                let (Some(uid), Some(raw)) = (row.uid, row.header()) else {
                    continue;
                };
                if !recent.contains(&uid) {
                    continue;
                }
                let headers = mailparse::parse_headers(raw)
                    .map(|(headers, _)| headers)
                    .unwrap_or_default();
                let field = |name: &str| {
                    headers
                        .get_first_value(name)
                        .unwrap_or_default()
                        .chars()
                        .filter(|c| !c.is_control())
                        .take(256)
                        .collect::<String>()
                };
                fetched.insert(uid,json!({"uid":uid,"validity":validity,"folder":worker.folder,"id":worker.account.id,
                    "sender":field("From"),"subject":field("Subject"),"time":row.internal_date().map(|d|d.timestamp_millis())}));
            }
        }
        // A concurrent expunge can leave the requested newest header absent.
        // Never substitute an older sender or mark the wrong message as read.
        let newest = recent.first().copied();
        let fresh = self.advance(validity, mailbox.uid_next, &ids);
        self.headers.retain(|uid, _| recent.contains(uid));
        self.headers.extend(fetched);
        let messages: Vec<_> = recent
            .iter()
            .filter_map(|uid| self.headers.get(uid))
            .collect();
        Ok(
            json!({"count":ids.len(),"messages":messages,"fresh":fresh,"newest":newest,"validity":validity}),
        )
    }
}

// Use the library's tagged command API to catch changes even before the
// continuation, distinguish IDLE rejection and enforce an absolute renewal.
async fn idle(s: &mut Mail, rx: &mut mpsc::Receiver<Action>) -> Result<Option<Action>> {
    let tag = timeout(DEADLINE, s.run_command("IDLE"))
        .await
        .map_err(|_| NETWORK)?
        .map_err(|_| NETWORK)?;
    let mut changed = false;
    let mut waiting = true;
    let mut action = Action::Refresh;
    let mut done = false;
    let mut deadline = Instant::now() + DEADLINE;
    loop {
        let event = tokio::select! {
            value=s.read_response()=>Some(value.map_err(|_|NETWORK)?.ok_or(NETWORK)?),
            _=tokio::time::sleep_until(deadline)=>{
                if waiting||done{return Err(NETWORK)}
                None
            },
            next=rx.recv(),if !waiting&&!done=>{action=next.ok_or(NETWORK)?;None},
        };
        if let Some(event) = event {
            match event.parsed() {
                Response::Continue { .. } if waiting => {
                    waiting = false;
                    deadline = Instant::now() + Duration::from_secs(25 * 60);
                }
                Response::Done { tag: t, status, .. } if *t == tag => {
                    return if !done {
                        Ok(None)
                    } else if *status == Status::Ok {
                        Ok(Some(action))
                    } else {
                        Err(NETWORK)
                    };
                }
                Response::Data {
                    status: Status::Bye,
                    ..
                } => return Err(NETWORK),
                Response::Data { .. } => continue,
                _ => changed = true,
            }
            if !changed {
                continue;
            }
        }
        if !waiting && !done {
            timeout(DEADLINE, s.run_command_untagged("DONE"))
                .await
                .map_err(|_| NETWORK)?
                .map_err(|_| NETWORK)?;
            done = true;
            deadline = Instant::now() + DEADLINE;
        }
    }
}

pub(super) struct Worker {
    pub account: Account,
    pub folder: String,
    pub poll: u64,
    pub idle: bool,
    pub limit: usize,
    pub generation: u64,
    pub gate: Arc<Mutex<bool>>,
    pub out: Output,
    pub rx: mpsc::Receiver<Action>,
}

pub(super) fn backoff(failures: u32) -> Duration {
    let base = 2u64.pow(failures.min(8));
    let jitter = SystemTime::now()
        .duration_since(SystemTime::UNIX_EPOCH)
        .unwrap_or_default()
        .subsec_nanos() as u64;
    Duration::from_millis(base * 1000 + jitter % (base * 250))
}
impl Worker {
    async fn login(&self) -> Result<Mail> {
        // Serialize sign-in for a user's folders. A denied login parks all
        // further attempts for this account until an explicit retry or edit.
        let mut denied = self.gate.lock().await;
        if *denied {
            return Err("auth");
        }
        let password = keyring::load(&self.account).await?;
        let result = connect(&self.account, &password).await;
        *denied = matches!(result, Err("auth"));
        result
    }
    async fn publish(&self, mut data: Value) {
        data["generation"] = json!(self.generation);
        data["folder"] = json!(self.folder);
        data["id"] = json!(self.account.id);
        let _ = self.out.send(data).await;
    }
    async fn observe(&mut self, snapshot: &mut Snapshot, mut s: Mail) -> Result<()> {
        let mut push = self.idle
            && timeout(DEADLINE, s.capabilities())
                .await
                .map_err(|_| NETWORK)?
                .map_err(|_| NETWORK)?
                .has_str("IDLE");
        let mut action = Action::Refresh;
        loop {
            if matches!(action, Action::Reconnect) {
                return Ok(());
            }
            let data = timeout(DEADLINE, snapshot.sync(&mut s, self, action))
                .await
                .map_err(|_| "timeout")??;
            self.publish(data).await;
            let mut dirty = false;
            while let Ok(event) = s.unsolicited_responses.try_recv() {
                dirty |= matches!(
                    event,
                    UnsolicitedResponse::Exists(_) | UnsolicitedResponse::Expunge(_)
                ) || matches!(event,UnsolicitedResponse::Other(r) if matches!(r.parsed(),Response::Fetch(..)));
            }
            action = Action::Refresh;
            if dirty {
                sleep(Duration::from_millis(250)).await;
                continue;
            }
            if push {
                if let Some(next) = idle(&mut s, &mut self.rx).await? {
                    action = next;
                    if matches!(action, Action::Refresh) {
                        sleep(Duration::from_millis(200)).await;
                    }
                    continue;
                }
                push = false;
            }
            tokio::select! {
                _=sleep(Duration::from_secs(self.poll))=>{},
                next=self.rx.recv()=>action=next.ok_or(NETWORK)?,
            }
        }
    }
    pub async fn run(mut self) {
        let mut snapshot = Snapshot::default();
        let mut failures = 0;
        loop {
            let start = Instant::now();
            let result = match timeout(DEADLINE, self.login()).await {
                Ok(Ok(session)) => self.observe(&mut snapshot, session).await,
                Ok(Err(error)) => Err(error),
                Err(_) => Err("timeout"),
            };
            let Err(error) = result else { continue };
            self.publish(json!({"error":error})).await;
            if start.elapsed() > Duration::from_secs(60) {
                failures = 0;
            }
            let parked = matches!(error, "auth" | "password");
            tokio::select! {
                _=sleep(backoff(failures)),if !parked=>{failures+=1;},
                next=self.rx.recv()=>match next{
                    None=>return,
                    Some(Action::Refresh)=>*self.gate.lock().await=false,
                    Some(_)=>{},
                },
            }
        }
    }
}
