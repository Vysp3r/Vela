use super::{Client, Process, Result, Value, backend, capture, json, private, timeout, wait};
use std::fs::{self, File};
use std::path::Path;
use std::process::Command;

pub fn run(root: &Path, targeted: bool) -> Result<()> {
    let temporary = tempfile::Builder::new().prefix("vela-audio-").tempdir()?;
    let base = temporary.path();
    let bus = targeted.then(|| super::bus::Bus::new(root)).transpose()?;
    let log = base.join("server.log");
    let diagnostics = File::create(&log)?;
    let config = base.join("pipewire.conf");
    fs::copy("/usr/share/pipewire/pipewire.conf", &config)?;
    if targeted {
        fs::write(base.join("wireplumber.conf"), fs::read_to_string("/usr/share/wireplumber/wireplumber.conf")?
            .replace("wireplumber.profiles = {", "wireplumber.profiles = {\n vela-test = { inherits = [ policy, mixin.systemwide-session, mixin.stateless ] }"))?;
    }
    let configure = |command: &mut Command| {
        private(command, base)
            .env("PIPEWIRE_RUNTIME_DIR", base)
            .env("PIPEWIRE_REMOTE", "pipewire-0")
            .env(
                "PULSE_SERVER",
                format!("unix:{}/pulse/native", base.display()),
            )
            .env("WIREPLUMBER_CONFIG_DIR", base)
            .env("GIO_USE_VFS", "local");
        if let Some(bus) = &bus {
            command.env("DBUS_SESSION_BUS_ADDRESS", &bus.address);
        }
    };
    let spawn = |mut command: Command| -> Result<Process> {
        configure(&mut command);
        Ok(Process(
            command
                .stdout(diagnostics.try_clone()?)
                .stderr(diagnostics.try_clone()?)
                .spawn()?,
        ))
    };
    let pactl = |args: &[&str]| -> Result<String> {
        let mut command = timeout("5s", "pactl");
        configure(&mut command);
        capture(command.args(args))
    };
    let list = |kind: &str| -> Result<Vec<Value>> {
        Ok(serde_json::from_str(&pactl(&[
            "-f", "json", "list", kind,
        ])?)?)
    };
    let run = || -> Result<()> {
        let _server = spawn({
            let mut command = Command::new("pipewire");
            command.arg("-c").arg(&config);
            command
        })?;
        let _pulse = spawn(Command::new("pipewire-pulse"))?;
        wait(8, || pactl(&["info"]).is_ok())?;
        if !targeted {
            list("cards")?;
            let mut command = Command::new(backend(root)?);
            configure(&mut command);
            let mut client = Client::start(&mut command)?;
            client.subscribe("audio_actions")?;
            assert_eq!(
                client.call("audio.action", json!({"action":"test","serial":"9999999"}))?["ok"],
                false
            );
            client.close()?;
            println!("AUDIO_PASS: private card discovery and rejected missing-device action");
            return Ok(());
        }
        let mut wireplumber = Command::new("wireplumber");
        wireplumber.args(["-p", "vela-test"]);
        let _wireplumber = spawn(wireplumber)?;
        for name in ["left", "right"] {
            pactl(&[
                "load-module",
                "module-null-sink",
                &format!("sink_name={name}"),
            ])?;
        }
        wait(6, || list("sinks").is_ok_and(|sinks| sinks.len() >= 2))?;
        // Null sinks can be visible before WirePlumber publishes default-node metadata.
        wait(6, || pactl(&["set-default-sink", "left"]).is_ok())?;
        let mut command = Command::new(backend(root)?);
        configure(&mut command);
        let mut client = Client::start(command.stderr(diagnostics.try_clone()?))?;
        client.subscribe("audio")?;
        client.receive(|frame| frame["type"] == "ready" && frame["subsystem"] == "audio")?;
        let mut player = Command::new("pacat");
        player
            .args([
                "--playback",
                "--raw",
                "--device=left",
                "--client-name=vela-private-test",
            ])
            .stdin(File::open("/dev/zero")?);
        let _player = spawn(player)?;
        wait(6, || {
            list("sink-inputs").is_ok_and(|inputs| {
                inputs
                    .first()
                    .is_some_and(|stream| stream["sink"] != u32::MAX)
            })
        })?;
        let stream = list("sink-inputs")?.remove(0);
        let serial = &stream["properties"]["object.serial"];
        let sink = &stream["sink"];
        let key = format!(
            "output:{}",
            serial
                .as_str()
                .map(str::to_owned)
                .unwrap_or_else(|| serial.to_string())
        );
        let reply = client.call("audio.routes", json!({"routes":{},"streams":{key:"right"}}))?;
        assert_eq!(reply["code"], "unknown_method");
        assert_eq!(&list("sink-inputs")?[0]["sink"], sink);
        client.subscribe("audio_actions")?;
        let sinks = list("sinks")?;
        let right = sinks
            .iter()
            .find(|sink| sink["name"] == "right")
            .ok_or("Missing private output")?;
        let serial = &right["properties"]["object.serial"];
        let serial = serial
            .as_str()
            .map(str::to_owned)
            .unwrap_or_else(|| serial.to_string());
        let record = |name: &str| -> Result<Process> {
            let mut command = Command::new("pacat");
            configure(&mut command);
            command.args([
                "--record",
                "--raw",
                "--format=s16le",
                "--rate=48000",
                "--latency-msec=30",
                "--channels=1",
                &format!("--device={name}.monitor"),
            ]);
            Ok(Process(
                command
                    .stdout(File::create(base.join(format!("{name}.pcm")))?)
                    .stderr(diagnostics.try_clone()?)
                    .spawn()?,
            ))
        };
        let left = record("left")?;
        let right = record("right")?;
        wait(6, || {
            list("source-outputs").is_ok_and(|outputs| {
                outputs.len() == 2 && outputs.iter().all(|output| output["source"] != u32::MAX)
            })
        })?;
        let play = || json!({"action":"test","serial":serial});
        assert_eq!(client.call("audio.action", play())?["ok"], true);
        assert_eq!(
            client.call("audio.action", json!({"action":"test","serial":"9999999"}))?["ok"],
            false
        );
        drop(right);
        drop(left);
        let peak = |name| -> Result<u16> {
            Ok(fs::read(base.join(format!("{name}.pcm")))?
                .as_chunks::<2>()
                .0
                .iter()
                .map(|bytes| i16::from_le_bytes(*bytes).unsigned_abs())
                .max()
                .unwrap_or_default())
        };
        let left = peak("left")?;
        let right = peak("right")?;
        assert!(
            left < 128 && (129..4200).contains(&right),
            "Default peak {left}, selected peak {right}"
        );
        assert_eq!(pactl(&["get-default-sink"])?.trim(), "left");
        let tone = client.send("audio.action", play())?;
        let playing = || {
            list("sink-inputs").ok().map(|inputs| {
                inputs
                    .iter()
                    .any(|stream| stream["properties"]["media.name"] == "Vela output test")
            })
        };
        wait(4, || playing() == Some(true))?;
        assert_eq!(
            client.call("cancel", json!({"subsystem":"audio_actions"}))?["ok"],
            true
        );
        assert_eq!(client.reply(tone)?["code"], "cancelled");
        wait(4, || playing() == Some(false))?;
        assert_eq!(
            client.call("cancel", json!({"subsystem":"audio"}))?["ok"],
            true
        );
        client.close()?;
        println!(
            "RUST_AUDIO_PASS: private audio observation, selected output, leakage, cancellation and EOF"
        );
        Ok(())
    };
    let result = run();
    if result.is_err() {
        eprintln!("{}", fs::read_to_string(log).unwrap_or_default());
    }
    result
}
