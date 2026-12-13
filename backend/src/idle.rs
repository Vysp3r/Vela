//! Verify the running Hypridle process and its systemd unit before connecting or restarting it.
use crate::{
    runtime::{self, Error},
    session_settings as settings, user_systemd as systemd,
};
use serde::Serialize;
use serde_json::{Value, json};
use std::{
    collections::{HashMap, HashSet},
    fs,
    os::unix::fs::MetadataExt,
    path::{Path, PathBuf},
    time::Duration,
};
use zbus::{
    Proxy,
    zvariant::{Array, OwnedObjectPath, OwnedValue},
};

const PROC: &str = "/proc";
const CGROUPS: &str = "/sys/fs/cgroup";
const SERVICE: &str = "org.freedesktop.systemd1.Service";
const OWNERSHIP: Error = "Idle ownership changed. Your settings are saved.";
const EXTERNAL: Error =
    "This idle service is managed externally. Your settings are saved but not applied.";
const CONFIG: Error = "Custom idle configuration needs manual review before connecting Vela.";
const CHANGED: Error = "The saved policy changed. Review the settings again.";

#[derive(Serialize)]
pub struct Activation {
    pub state: &'static str,
    pub message: &'static str,
}
fn status(state: &'static str, message: &'static str) -> Activation {
    Activation { state, message }
}

#[derive(Debug)]
struct Owner {
    pid: u32,
    args: Vec<String>,
    config: Option<String>,
}
fn strings(path: &Path, limit: usize) -> Option<Vec<String>> {
    let bytes = runtime::read_optional(path, limit).ok()??;
    let text = String::from_utf8(bytes).ok()?;
    Some(
        text.trim_end_matches('\0')
            .split('\0')
            .map(str::to_owned)
            .collect(),
    )
}
fn owners(proc: &Path) -> Result<Vec<Owner>, Error> {
    let mut result = Vec::new();
    let uid = rustix::process::getuid().as_raw();
    let entries = fs::read_dir(proc).map_err(|_| "Could not check the running idle settings.")?;
    for entry in entries.flatten() {
        let Ok(pid) = entry.file_name().to_string_lossy().parse::<u32>() else {
            continue;
        };
        let path = entry.path();
        if !path.metadata().is_ok_and(|meta| meta.uid() == uid)
            || !runtime::read(&path.join("comm")).is_ok_and(|bytes| bytes == b"hypridle\n")
        {
            continue;
        }
        // A matching process with unreadable arguments is unmanaged, never absent.
        let args = strings(&path.join("cmdline"), 8192).ok_or(OWNERSHIP)?;
        let mut config = None;
        for (index, arg) in args.iter().enumerate() {
            if matches!(arg.as_str(), "--config" | "-c") {
                config = Some(args.get(index + 1).ok_or(OWNERSHIP)?.clone());
            } else if let Some(value) = arg.strip_prefix("--config=") {
                config = Some(value.to_owned());
            }
        }
        result.push(Owner { pid, args, config });
    }
    Ok(result)
}

fn executable(owner: &Owner, proc: &Path) -> Result<PathBuf, Error> {
    let path = proc.join(owner.pid.to_string()).join("exe");
    let exe = fs::read_link(path).map_err(|_| OWNERSHIP)?;
    (exe.file_name().and_then(|name| name.to_str()) == Some("hypridle"))
        .then_some(exe)
        .ok_or(OWNERSHIP)
}
fn identity(owner: &Owner, proc: &Path, revision: &str) -> Result<Value, Error> {
    executable(owner, proc)?;
    let stat =
        fs::read_to_string(proc.join(owner.pid.to_string()).join("stat")).map_err(|_| OWNERSHIP)?;
    let start = stat
        .rsplit_once(')')
        .and_then(|(_, fields)| fields.split_whitespace().nth(19))
        .ok_or(OWNERSHIP)?;
    let boot = fs::read_to_string(proc.join("sys/kernel/random/boot_id")).map_err(|_| OWNERSHIP)?;
    Ok(json!({"pid":owner.pid,"start":start,"boot":boot.trim(),"revision":revision}))
}
fn receipt() -> PathBuf {
    runtime::xdg_home("XDG_STATE_HOME", ".local/state").join("vela/idle-activation.json")
}
fn owned_config(owner: &Owner, path: &Path) -> bool {
    owner.config.as_deref() == path.to_str()
}
pub fn observe(path: &Path, revision: &str) -> Activation {
    let proc = Path::new(PROC);
    let current = match owners(proc) {
        Ok(current) => current,
        Err(message) => return status("unavailable", message),
    };
    let owner = match current.as_slice() {
        [] => {
            return status(
                "inactive",
                "Saved timings are not active. No idle service is running.",
            );
        }
        [owner] => owner,
        _ => {
            return status(
                "multiple",
                "Saved timings are not applied while multiple idle services are running.",
            );
        }
    };
    if !owned_config(owner, path) {
        return status(
            "external",
            "Your desktop uses other idle settings. Changes saved here are not active.",
        );
    }
    let saved = runtime::read_optional(&receipt(), 4096)
        .ok()
        .flatten()
        .and_then(|bytes| serde_json::from_slice::<Value>(&bytes).ok());
    if saved.is_some() && saved == identity(owner, proc, revision).ok() {
        return status("active", "Lock and sleep timings are active.");
    }
    status(
        "pending",
        "Saved timings have not been applied to the running idle service.",
    )
}

type Properties = HashMap<String, OwnedValue>;
type ExecStart = (String, Vec<String>, bool, u64, u64, u64, u64, u32, i32, i32);
fn text<'a>(props: &'a Properties, key: &str) -> &'a str {
    props
        .get(key)
        .and_then(|value| <&str>::try_from(value).ok())
        .unwrap_or_default()
}
fn pid(props: &Properties) -> u32 {
    props
        .get("MainPID")
        .and_then(|value| u32::try_from(value).ok())
        .unwrap_or_default()
}
fn start(props: &Properties) -> Result<(String, Vec<String>), Error> {
    let Some(value) = props
        .get("ExecStart")
        .and_then(|value| value.try_clone().ok())
    else {
        return Err(EXTERNAL);
    };
    let Ok(rows) = Vec::<ExecStart>::try_from(value) else {
        return Err(EXTERNAL);
    };
    if let [(exe, args, ..)] = rows.as_slice() {
        Ok((exe.clone(), args.clone()))
    } else {
        Err(EXTERNAL)
    }
}

async fn properties(bus: &zbus::Connection, path: &OwnedObjectPath) -> Result<Properties, Error> {
    let proxy = Proxy::new(bus, systemd::SERVICE, path.as_str(), systemd::PROPERTIES)
        .await
        .map_err(|_| EXTERNAL)?;
    let (unit, service): (Result<Properties, _>, Result<Properties, _>) = tokio::join!(
        systemd::call(&proxy, "GetAll", &(systemd::UNIT,)),
        systemd::call(&proxy, "GetAll", &(SERVICE,)),
    );
    let mut props = unit?;
    props.extend(service?);
    Ok(props)
}

fn isolated_group(group: &str, owner: u32, root: &Path) -> bool {
    let relative = Path::new(group.trim_start_matches('/'));
    if relative.as_os_str().is_empty()
        || relative
            .components()
            .any(|part| !matches!(part, std::path::Component::Normal(_)))
    {
        return false;
    }
    let Ok(directory) = root.join(relative).canonicalize() else {
        return false;
    };
    if !root
        .canonicalize()
        .is_ok_and(|root| directory.starts_with(root))
    {
        return false;
    }
    let mut paths = vec![directory];
    let mut scanned = 0;
    let mut found = false;
    while let Some(directory) = paths.pop() {
        scanned += 1;
        if scanned > 256 {
            return false;
        }
        let Ok(entries) = directory.read_dir() else {
            return false;
        };
        let Ok(members) = fs::read_to_string(directory.join("cgroup.procs")) else {
            return false;
        };
        for member in members.split_whitespace() {
            if member.parse::<u32>() != Ok(owner) {
                return false;
            }
            found = true;
        }
        for entry in entries {
            let Ok(entry) = entry else {
                return false;
            };
            if entry.file_type().is_ok_and(|kind| kind.is_dir()) {
                paths.push(entry.path());
            }
        }
    }
    found
}

fn verify(
    owner: &Owner,
    proc: &Path,
    cgroups: &Path,
    props: &Properties,
    compare_arguments: bool,
) -> Result<(), Error> {
    let (path, argv) = start(props)?;
    let hooks = [
        "ExecCondition",
        "ExecStartPre",
        "ExecStartPost",
        "ExecStop",
        "ExecStopPost",
        "OnFailure",
        "OnSuccess",
        "ConsistsOf",
        "BoundBy",
        "PropagatesStopTo",
    ];
    if !matches!(text(props, "Id"), "hypridle.service" | "vela-idle.service")
        || !matches!(text(props, "Type"), "simple" | "exec")
        || text(props, "ActiveState") != "active"
        || pid(props) != owner.pid
        || (compare_arguments && argv != owner.args)
        || Path::new(&path) != executable(owner, proc)?
        || hooks.iter().any(|name| {
            props.get(*name).is_some_and(|value| {
                <&Array>::try_from(value).map_or(true, |items| !items.is_empty())
            })
        })
        || ["FailureAction", "SuccessAction", "JobTimeoutAction"]
            .iter()
            .any(|name| props.contains_key(*name) && text(props, name) != "none")
    {
        return Err(EXTERNAL);
    }
    if !isolated_group(text(props, "ControlGroup"), owner.pid, cgroups) {
        return Err(
            "The idle service shares its lifetime with other processes. Your settings are saved but not applied.",
        );
    }
    Ok(())
}

async fn restarted_owner(
    bus: &zbus::Connection,
    unit: &OwnedObjectPath,
    previous: u32,
    path: &Path,
    proc: &Path,
) -> Result<Owner, Error> {
    tokio::time::timeout(Duration::from_secs(4), async {
        loop {
            let current = owners(proc)?;
            let props = properties(bus, unit).await?;
            if let [owner] = current.as_slice()
                && owner.pid != previous
                && pid(&props) == owner.pid
                && text(&props, "ActiveState") == "active"
                && owned_config(owner, path)
            {
                verify(owner, proc, Path::new(CGROUPS), &props, true)?;
                return current.into_iter().next().ok_or(OWNERSHIP);
            }
            tokio::time::sleep(Duration::from_millis(50)).await;
        }
    })
    .await
    .map_err(|_| "The new idle service could not be verified. Your settings are saved.")?
}

fn check_revision(path: &Path, revision: &str) -> Result<(), Error> {
    if settings::revision(settings::read_owned(path)?.as_ref()) == revision {
        Ok(())
    } else {
        Err(CHANGED)
    }
}
fn record(owner: &Owner, proc: &Path, revision: &str, preserve: bool) -> Result<Activation, Error> {
    let identity = identity(owner, proc, revision)?;
    let receipt = receipt();
    if receipt.is_symlink()
        || runtime::atomic_file(
            &receipt,
            &serde_json::to_vec(&identity).map_err(|_| OWNERSHIP)?,
        )
        .is_err()
    {
        return Ok(status(
            "active-unrecorded",
            "Timings were applied, but their status could not be recorded.",
        ));
    }
    Ok(status(
        "active",
        if preserve {
            "Lock and sleep timings are active. Other idle rules were preserved."
        } else {
            "Lock and sleep timings are active."
        },
    ))
}

pub async fn activate(path: &Path, revision: &str) -> Activation {
    switch(path, revision, false)
        .await
        .unwrap_or_else(|message| status("not-applied", message))
}
pub async fn connect(path: &Path, revision: &str) -> Activation {
    switch(path, revision, true)
        .await
        .unwrap_or_else(|message| status("not-applied", message))
}

async fn switch(path: &Path, revision: &str, connect: bool) -> Result<Activation, Error> {
    let proc = Path::new(PROC);
    let current = owners(proc)?;
    let [owner] = current.as_slice() else {
        return Err(OWNERSHIP);
    };
    if connect && (owner.config.is_some() || owner.args.len() != 1) {
        return Ok(status(
            "manual-review",
            "Hypridle uses a custom startup configuration. Review it before applying timings from Vela.",
        ));
    }
    if !connect && !owned_config(owner, path) {
        return Err(OWNERSHIP);
    }
    let original_identity = identity(owner, proc, revision)?;
    let bus = systemd::connection().await?;
    let manager = systemd::manager(&bus).await?;
    let unit: OwnedObjectPath = systemd::call(&manager, "GetUnitByPID", &(owner.pid,)).await?;
    let props = properties(&bus, &unit).await?;
    verify(owner, proc, Path::new(CGROUPS), &props, true)?;
    check_revision(path, revision)?;
    let unit_name = text(&props, "Id");
    let new_revision = if connect {
        let plan = ConnectionPlan::prepare(path, owner, proc, &props)?;
        if identity(owner, proc, revision)? != original_identity
            || pid(&properties(&bus, &unit).await?) != owner.pid
        {
            return Err(OWNERSHIP);
        }
        let new_revision = plan.publish(path, revision)?;
        systemd::call::<_, ()>(&manager, "Reload", &()).await?;
        let updated = properties(&bus, &unit).await?;
        verify(owner, proc, Path::new(CGROUPS), &updated, false)?;
        let expected = [
            "/usr/bin/hypridle",
            "--config",
            path.to_str().ok_or(CONFIG)?,
        ];
        if start(&updated)?.1 != expected {
            return Err("The idle service did not load the Vela configuration override.");
        }
        new_revision
    } else {
        revision.to_owned()
    };
    if identity(owner, proc, revision)? != original_identity
        || pid(&properties(&bus, &unit).await?) != owner.pid
    {
        return Err(OWNERSHIP);
    }
    check_revision(path, &new_revision)?;
    systemd::job(&manager, "RestartUnit", &(unit_name, "fail")).await?;
    let updated = restarted_owner(&bus, &unit, owner.pid, path, proc).await?;
    check_revision(path, &new_revision)?;
    record(&updated, proc, &new_revision, connect)
}

struct ConnectionPlan {
    original_path: PathBuf,
    original: String,
    extra_path: PathBuf,
    extra: String,
    dropin: PathBuf,
    override_text: String,
}
impl ConnectionPlan {
    fn prepare(path: &Path, owner: &Owner, proc: &Path, props: &Properties) -> Result<Self, Error> {
        if text(props, "Id") != "hypridle.service"
            || text(props, "FragmentPath") != "/usr/lib/systemd/user/hypridle.service"
        {
            return Err("Custom idle service units need manual review before connecting Vela.");
        }
        let config = path.parent().and_then(Path::parent).ok_or(CONFIG)?;
        let environment = strings(
            &proc.join(owner.pid.to_string()).join("environ"),
            128 * 1024,
        )
        .ok_or(CONFIG)?;
        let value = |key| {
            environment
                .iter()
                .filter_map(|entry| entry.split_once('='))
                .find_map(|(name, value)| (name == key && !value.is_empty()).then_some(value))
        };
        let process_config = value("XDG_CONFIG_HOME").map_or_else(
            || PathBuf::from(value("HOME").unwrap_or_default()).join(".config"),
            PathBuf::from,
        );
        if process_config != config {
            return Err(
                "The idle service uses a different configuration directory. Manual review is required.",
            );
        }
        let candidates: Vec<PathBuf> = [
            "hypr/hypridle.conf",
            "hypridle/hypridle.conf",
            "hypridle.conf",
        ]
        .iter()
        .map(|name| config.join(name))
        .filter(|path| path.exists() || path.is_symlink())
        .collect();
        let [original_path] = candidates.as_slice() else {
            return Err(
                "The default idle configuration is missing or ambiguous. Manual review is required.",
            );
        };
        let original = settings::read_text(original_path)?.ok_or(CONFIG)?;
        let extra = preserved_rules(&original)?;
        let extra_path = path.with_file_name("idle-extra.conf");
        if settings::read_text(&extra_path)?.is_some_and(|text| text != extra) {
            return Err("Existing additional idle rules differ. They will not be overwritten.");
        }
        let dropin = config.join("systemd/user/hypridle.service.d/50-vela-policy.conf");
        let escaped = path
            .to_str()
            .ok_or(CONFIG)?
            .replace('\\', "\\\\")
            .replace('"', "\\\"")
            .replace('%', "%%")
            .replace('$', "$$");
        if escaped.contains(['\n', '\r', '\0']) {
            return Err(CONFIG);
        }
        let override_text = format!(
            "# Vela owned idle service policy v1\n[Service]\nExecStart=\nExecStart=/usr/bin/hypridle --config \"{escaped}\"\n"
        );
        if ["systemd", "systemd/user", "systemd/user/hypridle.service.d"]
            .iter()
            .any(|parent| config.join(parent).is_symlink())
            || settings::read_text(&dropin)?.is_some_and(|text| text != override_text)
        {
            return Err("An existing Vela idle service override needs manual review.");
        }
        Ok(Self {
            original_path: original_path.clone(),
            original,
            extra_path,
            extra,
            dropin,
            override_text,
        })
    }

    fn publish(&self, path: &Path, revision: &str) -> Result<String, Error> {
        if settings::read_text(&self.original_path)?.as_deref() != Some(&self.original) {
            return Err(OWNERSHIP);
        }
        let previous = settings::read_owned(path)?;
        if settings::revision(previous.as_ref()) != revision {
            return Err(CHANGED);
        }
        let backup = path.with_extension("previous");
        settings::read_owned(&backup)?;
        let mut policy = previous
            .as_ref()
            .map(|(_, policy)| policy.clone())
            .unwrap_or_default();
        if policy
            .extra_config
            .as_deref()
            .is_some_and(|extra| Some(extra) != self.extra_path.to_str())
        {
            return Err("Additional idle rules are already configured. Manual review is required.");
        }
        if !self.extra.is_empty() {
            policy.extra_config = Some(self.extra_path.to_str().ok_or(CONFIG)?.to_owned());
            settings::save(&self.extra_path, self.extra.as_bytes())?;
        }
        let text = policy.render();
        if let Some((old, _)) = previous
            && old != text
        {
            settings::save(&backup, old.as_bytes())?;
        }
        settings::save(path, text.as_bytes())?;
        settings::save(&self.dropin, self.override_text.as_bytes())?;
        Ok(runtime::sha256(text.as_bytes()))
    }
}

fn without_comment(line: &str) -> &str {
    line.split('#').next().unwrap_or_default().trim()
}
fn preserved_rules(text: &str) -> Result<String, Error> {
    let mut lines = text.split_inclusive('\n');
    let mut general = false;
    let mut extras = Vec::new();
    while let Some(open) = lines.next() {
        let header = without_comment(open);
        if header.is_empty() {
            continue;
        }
        let kind = header.strip_suffix('{').map(str::trim).ok_or(CONFIG)?;
        if !matches!(kind, "general" | "listener") {
            return Err(CONFIG);
        }
        let mut fields = HashMap::new();
        let mut raw = open.to_owned();
        loop {
            let line = lines.next().ok_or(CONFIG)?;
            raw.push_str(line);
            if without_comment(line) == "}" {
                break;
            }
            let line = line.trim();
            if line.is_empty() || line.starts_with('#') {
                continue;
            }
            let (key, value) = line.split_once('=').ok_or(CONFIG)?;
            if key.trim().is_empty() || fields.insert(key.trim(), value.trim()).is_some() {
                return Err(CONFIG);
            }
        }
        if kind == "general" {
            let known = [
                ("lock_cmd", "pidof hyprlock || hyprlock"),
                ("before_sleep_cmd", "loginctl lock-session"),
                ("inhibit_sleep", "3"),
                ("ignore_dbus_inhibit", "false"),
                ("ignore_systemd_inhibit", "false"),
            ];
            if general
                || !fields
                    .iter()
                    .all(|(key, value)| known.contains(&(*key, *value)))
            {
                return Err(CONFIG);
            }
            general = true;
            continue;
        }
        let timeout = fields
            .get("timeout")
            .and_then(|value| value.parse::<u64>().ok());
        let command = fields
            .get("on-timeout")
            .filter(|cmd| !cmd.is_empty())
            .ok_or(CONFIG)?;
        let allowed = HashSet::from([
            "timeout",
            "on-timeout",
            "on-resume",
            "ignore_inhibit",
            "condition_cmd",
            "condition_retry",
        ]);
        if timeout.is_none_or(|timeout| timeout == 0)
            || fields.keys().any(|key| !allowed.contains(key))
        {
            return Err(CONFIG);
        }
        if matches!(*command, "loginctl lock-session" | "systemctl suspend") {
            if fields.len() != 2 {
                return Err(CONFIG);
            }
        } else {
            if ["hyprlock", "lock-session", "suspend", "hibernate"]
                .iter()
                .any(|word| has_word(command, word))
            {
                return Err(CONFIG);
            }
            extras.push(format!("{}\n", raw.trim()));
        }
    }
    if !general {
        return Err(CONFIG);
    }
    Ok(extras.join("\n"))
}
fn has_word(text: &str, word: &str) -> bool {
    let word_char = |byte: u8| byte.is_ascii_alphanumeric() || byte == b'_';
    text.match_indices(word).any(|(start, _)| {
        let bytes = text.as_bytes();
        (start == 0 || !word_char(bytes[start - 1]))
            && bytes
                .get(start + word.len())
                .is_none_or(|byte| !word_char(*byte))
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn verifies_only_the_expected_service_and_isolated_process() {
        use zbus::zvariant::Value as Variant;

        let fixture = tempfile::tempdir().unwrap();
        let proc = fixture.path().join("proc");
        let cgroups = fixture.path().join("cgroups");
        fs::create_dir_all(proc.join("42")).unwrap();
        fs::create_dir_all(cgroups.join("idle")).unwrap();
        std::os::unix::fs::symlink("/usr/bin/hypridle", proc.join("42/exe")).unwrap();
        fs::write(cgroups.join("idle/cgroup.procs"), "42\n").unwrap();
        let owner = Owner {
            pid: 42,
            args: vec!["/usr/bin/hypridle".into()],
            config: None,
        };
        let start: Vec<ExecStart> = vec![(
            "/usr/bin/hypridle".into(),
            owner.args.clone(),
            false,
            0,
            0,
            0,
            0,
            42,
            0,
            0,
        )];
        let mut props: Properties = [
            ("Id", "hypridle.service"),
            ("Type", "exec"),
            ("ActiveState", "active"),
            ("ControlGroup", "/idle"),
            ("FailureAction", "none"),
        ]
        .into_iter()
        .map(|(key, value)| {
            (
                key.into(),
                OwnedValue::try_from(Variant::from(value)).unwrap(),
            )
        })
        .collect();
        props.insert(
            "ExecStart".into(),
            OwnedValue::try_from(Variant::new(start)).unwrap(),
        );
        props.insert("MainPID".into(), 42_u32.into());
        assert!(verify(&owner, &proc, &cgroups, &props, true).is_ok());

        let child_group = cgroups.join("idle/child");
        fs::create_dir(&child_group).unwrap();
        fs::write(child_group.join("cgroup.procs"), "99\n").unwrap();
        assert!(verify(&owner, &proc, &cgroups, &props, true).is_err());
        fs::write(child_group.join("cgroup.procs"), "").unwrap();
        props.insert(
            "OnFailure".into(),
            OwnedValue::try_from(Variant::new(vec!["other.service"])).unwrap(),
        );
        assert!(verify(&owner, &proc, &cgroups, &props, true).is_err());
    }

    #[test]
    fn preserves_display_rules_and_refuses_custom_sleep_hooks() {
        let general = "general {\n    inhibit_sleep = 3\n}\n";
        let display = "listener {\n   timeout = 600\n   on-timeout = hyprctl eval 'hl.dsp({mode=0})'\n   on-resume = hyprctl dispatch dpms on\n}\n";
        let lock = "listener {\n    timeout = 300\n    on-timeout = loginctl lock-session\n}\n";
        assert_eq!(
            preserved_rules(&format!("{general}{lock}{display}")).unwrap(),
            display
        );
        assert!(preserved_rules(&format!("{general}{lock}source = /tmp/idle.conf")).is_err());
        assert!(
            preserved_rules(&format!(
                "{general}{}",
                lock.replace("loginctl lock-session", "loginctl hibernate")
            ))
            .is_err()
        );
    }
}
