use crate::{Result, fixtures::prepare, validation::execute};
use clap::{Args, Subcommand, ValueEnum};
use rustix::param::clock_ticks_per_second;
use rustix::process::{Pid, Signal, kill_process_group};
use serde::Serialize;
use serde_json::{Value, json};
use std::collections::{BTreeMap, BTreeSet};
use std::fs::{self, File};
use std::os::unix::process::CommandExt;
use std::path::{Path, PathBuf};
use std::process::{Child, Command};
use std::time::{Duration, Instant};

#[derive(Subcommand)]
pub enum Action {
    BenchmarkWallpaper(Wallpaper),
    BenchmarkPerformance {
        #[arg(long)]
        output: PathBuf,
        #[arg(long, default_value_t = 5.0)]
        seconds: f64,
        #[arg(long)]
        budgets: Option<PathBuf>,
    },
    BenchmarkUi {
        source: PathBuf,
    },
    ProfileProcessTree {
        pid: u32,
        #[arg(long, default_value_t = 5.0)]
        seconds: f64,
    },
}

#[derive(Args)]
pub struct Wallpaper {
    #[arg(long)]
    source: Option<PathBuf>,
    #[arg(long, default_value_t = 5.0)]
    seconds: f64,
    #[arg(long)]
    output: PathBuf,
    #[arg(long, value_enum, default_value = "drift")]
    style: Style,
}

#[derive(Clone, Copy, ValueEnum)]
enum Style {
    Drift,
    Starry,
}

impl Style {
    fn name(self) -> &'static str {
        match self {
            Self::Drift => "drift",
            Self::Starry => "starry",
        }
    }
}

pub fn run(root: &Path, action: Action) -> Result<()> {
    match action {
        Action::BenchmarkWallpaper(args) => {
            let source = args
                .source
                .unwrap_or_else(|| root.join("ParticleWallpaper.qml"));
            let rows = wallpaper(root, &source, args.style, duration(args.seconds, 1.0)?)?;
            save(
                &args.output,
                json!({"renderer":"Qt software/private Cage","requested_resolution":"1920x1080 per surface",
                "seconds":args.seconds,"results":rows}),
            )
        }
        Action::BenchmarkPerformance {
            output,
            seconds,
            budgets,
        } => performance(root, &output, duration(seconds, 1.0)?, budgets.as_deref()),
        Action::BenchmarkUi { source } => {
            let started = Instant::now();
            let result = Command::new("sh")
                .arg("tests/run-ui.sh")
                .current_dir(source.canonicalize()?)
                .env("VELA_UI_FIXTURE", root.join("tests/performance-ui.qml"))
                .output()?;
            let mut usage = std::mem::MaybeUninit::<libc::rusage>::uninit();
            // getrusage writes the complete structure on success.
            let usage = unsafe {
                if libc::getrusage(libc::RUSAGE_CHILDREN, usage.as_mut_ptr()) != 0 {
                    return Err(std::io::Error::last_os_error().into());
                }
                usage.assume_init()
            };
            let seconds = |value: libc::timeval| value.tv_sec as f64 + value.tv_usec as f64 / 1e6;
            println!(
                "{}",
                json!({
                    "elapsed":started.elapsed().as_secs_f64(),
                    "cpu":seconds(usage.ru_utime) + seconds(usage.ru_stime),
                    "maxrss_kib":usage.ru_maxrss,
                    "code":result.status.code(),
                })
            );
            let stdout = String::from_utf8_lossy(&result.stdout);
            for line in stdout.lines().filter(|line| line.contains("PERF_")) {
                println!("{line}");
            }
            if !result.status.success() {
                return Err(
                    format!("{stdout}\n{}", String::from_utf8_lossy(&result.stderr)).into(),
                );
            }
            Ok(())
        }
        Action::ProfileProcessTree { pid, seconds } => {
            let duration = duration(seconds, f64::MIN_POSITIVE)?;
            let before = sample(pid, false)?;
            let start = Instant::now();
            std::thread::sleep(duration);
            let after = sample(pid, false)?;
            if before.processes == 0 {
                return Err(
                    "The requested process was not visible at the start of sampling".into(),
                );
            }
            let cpu = after.ticks as f64 - before.ticks as f64;
            println!(
                "{}",
                serde_json::to_string_pretty(&json!({"before":before,"after":after,
                "seconds":start.elapsed().as_secs_f64(),"cpu_seconds":cpu / clock_ticks_per_second() as f64}))?
            );
            Ok(())
        }
    }
}

fn duration(seconds: f64, minimum: f64) -> Result<Duration> {
    if !(minimum..=60.0).contains(&seconds) {
        return Err("Invalid sample duration; expected up to 60 seconds".into());
    }
    Ok(Duration::from_secs_f64(seconds))
}

#[derive(Default, Serialize)]
struct Sample {
    processes: usize,
    pss_kib: u64,
    unreadable_pss: usize,
    ticks: u64,
}

fn sample(pid: u32, only_quickshell: bool) -> Result<Sample> {
    let mut processes = BTreeMap::new();
    for entry in fs::read_dir("/proc")? {
        let entry = entry?;
        let Ok(pid) = entry.file_name().to_string_lossy().parse::<u32>() else {
            continue;
        };
        let Ok(stat) = fs::read_to_string(entry.path().join("stat")) else {
            continue;
        };
        let Some((name, after)) = stat.rsplit_once(") ") else {
            continue;
        };
        let fields: Vec<_> = after.split_whitespace().collect();
        let Some(parent) = fields.get(1).and_then(|s| s.parse::<u32>().ok()) else {
            continue;
        };
        let Some(ticks) = fields.get(11..if only_quickshell { 13 } else { 15 }) else {
            continue;
        };
        let ticks: u64 = ticks
            .iter()
            .filter_map(|field| field.parse::<u64>().ok())
            .sum();
        processes.insert(
            pid,
            (
                parent,
                ticks,
                name.ends_with("(quickshell") || name.ends_with("(qs"),
            ),
        );
    }
    let mut members = BTreeSet::from([pid]);
    loop {
        let count = members.len();
        let discovered: Vec<_> = processes
            .iter()
            .filter(|(_, (parent, _, _))| members.contains(parent))
            .map(|(pid, _)| *pid)
            .collect();
        members.extend(discovered);
        if members.len() == count {
            break;
        }
    }
    let mut sample = Sample::default();
    for pid in members {
        let Some((_, ticks, quickshell)) = processes.get(&pid) else {
            continue;
        };
        if only_quickshell && !quickshell {
            continue;
        }
        sample.processes += 1;
        sample.ticks += ticks;
        let pss = fs::read_to_string(format!("/proc/{pid}/smaps_rollup"))
            .ok()
            .and_then(|contents| {
                contents.lines().find_map(|line| {
                    line.strip_prefix("Pss:")?
                        .split_whitespace()
                        .next()?
                        .parse::<u64>()
                        .ok()
                })
            });
        if let Some(pss) = pss {
            sample.pss_kib += pss;
        } else {
            sample.unreadable_pss += 1;
        }
    }
    Ok(sample)
}

struct Group(Child);

impl Drop for Group {
    fn drop(&mut self) {
        let pid = Pid::from_child(&self.0);
        let _ = kill_process_group(pid, Signal::TERM);
        let _ = crate::fixtures::wait(3, || self.0.try_wait().is_ok_and(|status| status.is_some()));
        let _ = kill_process_group(pid, Signal::KILL);
        let _ = self.0.wait();
    }
}

fn wallpaper(root: &Path, source: &Path, style: Style, duration: Duration) -> Result<Vec<Value>> {
    let template = fs::read_to_string(root.join("tests/wallpaper-benchmark.qml"))?;
    let mut results = Vec::new();
    for (outputs, density, animated) in [
        (1, "sparse", true),
        (1, "normal", true),
        (1, "dense", true),
        (2, "sparse", true),
        (2, "normal", true),
        (2, "dense", true),
        (2, "dense", false),
        (1, "image", false),
        (2, "image", false),
    ] {
        let temporary = tempfile::Builder::new()
            .prefix("vela-particle-bench-")
            .tempdir()?;
        let base = temporary.path();
        let runtime = base.join("runtime");
        fs::create_dir(&runtime)?;
        fs::copy(source, base.join("ParticleWallpaper.qml"))?;
        fs::copy(
            root.join("osd/WallpaperImage.qml"),
            base.join("WallpaperImage.qml"),
        )?;
        if density == "image" {
            prepare::image(&base.join("image.png"), 3840, 2160, &[0x33, 0x66, 0x99])?;
        }
        let shell = base.join("shell.qml");
        fs::write(
            &shell,
            template
                .replace(
                    "BENCH_MODEL",
                    &json!((0..outputs).collect::<Vec<_>>()).to_string(),
                )
                .replace(
                    "BENCH_IMAGE ?",
                    if density == "image" {
                        "true ?"
                    } else {
                        "false ?"
                    },
                )
                .replace("BENCH_ANIMATED", &animated.to_string())
                .replace("BENCH_DENSITY", density)
                .replace("BENCH_STYLE", style.name()),
        )?;
        let log = base.join("wallpaper.log");
        let log_file = File::create(&log)?;
        let mut child = Group(
            Command::new("dbus-run-session")
                .arg(format!(
                    "--config-file={}",
                    root.join("tests/private-session.conf").display()
                ))
                .args(["--", "cage", "-s", "--", "qs", "-p"])
                .arg(shell)
                .process_group(0)
                .env("QT_QPA_PLATFORM", "wayland")
                .env("QT_QUICK_BACKEND", "software")
                .env("WLR_BACKENDS", "headless")
                .env("WLR_RENDERER", "pixman")
                .env("WLR_LIBINPUT_NO_DEVICES", "1")
                .env("HOME", base)
                .env("XDG_RUNTIME_DIR", &runtime)
                .env("XDG_CONFIG_HOME", base)
                .env("DBUS_SYSTEM_BUS_ADDRESS", "unix:path=/tmp/vela-no-bus")
                .env_remove("DISPLAY")
                .env_remove("WAYLAND_DISPLAY")
                .env_remove("HYPRLAND_INSTANCE_SIGNATURE")
                .stdout(log_file.try_clone()?)
                .stderr(log_file)
                .spawn()?,
        );
        std::thread::sleep(Duration::from_secs(1));
        let pid = child.0.id();
        let before = sample(pid, true)?;
        let started = Instant::now();
        std::thread::sleep(duration);
        let after = sample(pid, true)?;
        let log = fs::read_to_string(log)?;
        if child.0.try_wait()?.is_some() {
            return Err(log.into());
        }
        let mut intervals: Vec<u64> = log
            .lines()
            .rev()
            .find_map(|line| serde_json::from_str(line.split_once("BENCH_INTERVALS ")?.1).ok())
            .unwrap_or_default();
        intervals.sort_unstable();
        let cadence = if intervals.is_empty() {
            None
        } else {
            intervals.get((intervals.len() - 1) * 95 / 100).copied()
        };
        let surfaces: Vec<_> = log
            .lines()
            .filter_map(|line| line.split_once("BENCH_SURFACE ").map(|(_, value)| value))
            .collect();
        if surfaces.len() != outputs
            || after.pss_kib == 0
            || (animated && cadence.is_none())
            || (density == "image" && log.matches("BENCH_IMAGE_READY").count() < outputs)
        {
            return Err(format!("Incomplete wallpaper sample:\n{log}").into());
        }
        let cpu = (after.ticks as f64 - before.ticks as f64)
            / clock_ticks_per_second() as f64
            / started.elapsed().as_secs_f64();
        let row = json!({"kind":if density == "image" {"image"} else {"particles"},"style":style.name(),
            "surface_sizes":surfaces,"update_p95_ms":cadence,"outputs":outputs,"density":density,"animated":animated,
            "cpu_percent":(cpu * 10000.0).round()/100.0,"pss_kib":after.pss_kib});
        println!("{row}");
        results.push(row);
    }
    Ok(results)
}

fn save(path: &Path, value: Value) -> Result<()> {
    fs::write(path, serde_json::to_string_pretty(&value)? + "\n")?;
    Ok(())
}

fn performance(
    root: &Path,
    output: &Path,
    duration: Duration,
    budgets: Option<&Path>,
) -> Result<()> {
    let default = root.join("tests/performance-budgets.json");
    let budgets: Value = serde_json::from_slice(&fs::read(budgets.unwrap_or(&default))?)?;
    let logs = tempfile::Builder::new()
        .prefix("vela-performance-")
        .tempdir()?
        .keep();
    println!("Logs: {}", logs.display());
    let mut failures = Vec::new();
    let mut rows = Vec::new();
    for style in [Style::Drift, Style::Starry] {
        match wallpaper(root, &root.join("ParticleWallpaper.qml"), style, duration) {
            Ok(samples) => {
                for sample in samples {
                    let animated = sample["animated"] == true;
                    for (metric, budget) in [
                        (
                            "cpu_percent",
                            if animated {
                                "wallpaper_cpu_percent"
                            } else {
                                "wallpaper_paused_cpu_percent"
                            },
                        ),
                        ("pss_kib", "wallpaper_pss_kib"),
                        ("update_p95_ms", "wallpaper_update_p95_ms"),
                    ] {
                        if metric == "update_p95_ms" && !animated {
                            continue;
                        }
                        if sample[metric].as_f64().is_none_or(|value| {
                            budgets[budget].as_f64().is_none_or(|limit| value > limit)
                        }) {
                            failures.push(format!("{metric} over budget or missing: {sample}"));
                        }
                    }
                    rows.push(sample);
                }
            }
            Err(error) => failures.push(format!("{} wallpaper: {error}", style.name())),
        }
    }
    let metric = regex::Regex::new(r"(?:POLISH_METRIC|MEMORY_METRIC)\s+(\w+)\s+(-?\d+)")?;
    let mut metrics: BTreeMap<String, Vec<i64>> = BTreeMap::new();
    for name in ["polish-ui", "memory"] {
        let log = logs.join(format!("{name}.log"));
        let mut command = Command::new("sh");
        command
            .arg(format!("tests/run-{name}.sh"))
            .current_dir(root)
            .env("VELA_TEST_TOOLS", std::env::current_exe()?);
        if execute(&mut command, &log, 200)? != 0 {
            failures.push(format!("{name} fixture failed"));
        }
        for record in metric.captures_iter(&fs::read_to_string(log)?) {
            metrics
                .entry(record[1].to_owned())
                .or_default()
                .push(record[2].parse()?);
        }
    }
    for (metric, budget) in [
        ("cold_render_ms", "rendered_open_ms"),
        ("warm_render_ms", "rendered_open_ms"),
        ("search_first_query_2000_apps_p95_ms", "search_p95_ms"),
        ("search_warm_query_2000_apps_p95_ms", "search_p95_ms"),
        ("closed_pss_growth_kib", "closed_memory_growth_kib"),
        ("closed_private_growth_kib", "closed_memory_growth_kib"),
    ] {
        if metrics
            .get(metric)
            .and_then(|value| value.iter().max())
            .is_none_or(|value| budgets[budget].as_i64().is_none_or(|limit| *value > limit))
        {
            failures.push(format!("{metric} missing or over budget"));
        }
    }
    save(
        output,
        json!({"scope":budgets["scope"],"logs":logs,"wallpaper":rows,"metrics":metrics,"failures":failures}),
    )?;
    if !failures.is_empty() {
        return Err(format!("Performance checks failed: {}", failures.join("; ")).into());
    }
    Ok(())
}
