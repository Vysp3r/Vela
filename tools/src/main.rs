mod benchmark;
mod development;
mod fixtures;
mod package;
mod validation;

use clap::{Parser, Subcommand};
use std::ffi::OsString;
use std::io::{self, Write};
use std::path::{Path, PathBuf};
use std::process::{Command, Output, Stdio};
use tempfile::NamedTempFile;

type Result<T> = std::result::Result<T, Box<dyn std::error::Error>>;

#[derive(Parser)]
#[command(about = "Vela development and packaging tools")]
struct Cli {
    #[arg(long, global = true, default_value = ".")]
    root: PathBuf,
    #[command(subcommand)]
    command: Action,
}

#[derive(Subcommand)]
enum Action {
    Install(development::Options),
    Update(development::Options),
    Uninstall(development::Options),
    BuildBackend,
    PackageManifest {
        #[arg(long)]
        update: bool,
    },
    PackageInstall {
        destination: PathBuf,
        #[arg(long, default_value = "vela")]
        component: String,
        #[arg(long)]
        backend_dir: Option<PathBuf>,
    },
    PackageSource {
        output: PathBuf,
    },
    ReleaseVersion {
        #[arg(long)]
        tag: Option<String>,
    },
    #[command(flatten)]
    Validation(validation::Action),
    #[command(flatten)]
    Fixtures(fixtures::Action),
    #[command(flatten)]
    Benchmark(benchmark::Action),
}

fn run() -> Result<()> {
    let cli = Cli::parse();
    let root = cli.root.canonicalize()?;
    match cli.command {
        Action::Install(options) => {
            development::manage(&root, development::Action::Install, options)
        }
        Action::Update(options) => development::manage(&root, development::Action::Update, options),
        Action::Uninstall(options) => {
            development::manage(&root, development::Action::Uninstall, options)
        }
        Action::BuildBackend => development::build(&root),
        Action::PackageManifest { update } => package::manifest(&root, update),
        Action::PackageInstall {
            destination,
            component,
            backend_dir,
        } => package::install(&root, &destination, &component, backend_dir.as_deref()),
        Action::PackageSource { output } => package::source(&root, &output),
        Action::ReleaseVersion { tag } => {
            let recipe = std::fs::read_to_string(root.join("packaging/PKGBUILD"))?;
            let version = package::version(&recipe)?;
            if let Some(tag) = tag {
                if tag != format!("v{version}") {
                    return Err("Tag must match pkgver".into());
                }
            } else {
                println!("{version}");
            }
            Ok(())
        }
        Action::Validation(action) => validation::run(&root, action),
        Action::Fixtures(action) => fixtures::run(&root, action),
        Action::Benchmark(action) => benchmark::run(&root, action),
    }
}

fn main() {
    if let Err(error) = run() {
        eprintln!("vela: {error}");
        std::process::exit(1);
    }
}

fn status(command: &mut Command) -> Result<()> {
    let status = command.status()?;
    if !status.success() {
        return Err(format!("{command:?} exited with {status}").into());
    }
    Ok(())
}

fn output(command: &mut Command) -> Result<Output> {
    let result = command.output()?;
    if !result.status.success() {
        return Err(format!(
            "{command:?} exited with {}\n{}",
            result.status,
            String::from_utf8_lossy(&result.stderr)
        )
        .into());
    }
    Ok(result)
}

fn capture(command: &mut Command) -> Result<String> {
    Ok(String::from_utf8(output(command)?.stdout)?)
}

fn input(command: &mut Command, data: &[u8]) -> Result<Output> {
    let mut child = command
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()?;
    let written = child.stdin.take().expect("piped stdin").write_all(data);
    let result = child.wait_with_output()?;
    if !result.status.success() {
        return Err(format!(
            "{command:?} exited with {}\n{}",
            result.status,
            String::from_utf8_lossy(&result.stderr)
        )
        .into());
    }
    written?;
    Ok(result)
}

fn xdg(kind: &str, fallback: &str) -> Result<PathBuf> {
    if let Some(path) = std::env::var_os(format!("XDG_{kind}_HOME"))
        .map(PathBuf::from)
        .filter(|p| p.is_absolute())
    {
        return Ok(path);
    }
    Ok(PathBuf::from(std::env::var_os("HOME").ok_or("HOME is unset")?).join(fallback))
}

fn atomic(path: &Path, write: impl FnOnce(&mut NamedTempFile) -> Result<()>) -> Result<()> {
    let parent = path
        .parent()
        .filter(|p| !p.as_os_str().is_empty())
        .unwrap_or(Path::new("."));
    std::fs::create_dir_all(parent)?;
    let mut temporary = NamedTempFile::new_in(parent)?;
    write(&mut temporary)?;
    temporary.as_file().sync_all()?;
    temporary.persist(path)?;
    Ok(())
}

fn remove(path: &Path) -> io::Result<()> {
    match std::fs::remove_file(path) {
        Err(error) if error.kind() == io::ErrorKind::NotFound => Ok(()),
        result => result,
    }
}

fn timeout(seconds: &str, command: impl Into<OsString>) -> Command {
    let mut process = Command::new("timeout");
    process
        .args(["--kill-after=2s", seconds])
        .arg(command.into());
    process
}

fn hex(bytes: &[u8]) -> String {
    use std::fmt::Write;
    let mut encoded = String::with_capacity(bytes.len() * 2);
    for byte in bytes {
        write!(encoded, "{byte:02x}").expect("write to String");
    }
    encoded
}

fn digest(path: &Path) -> Result<String> {
    use sha2::{Digest, Sha256};
    use std::io::{BufRead, BufReader};
    let mut hash = Sha256::new();
    let mut file = BufReader::new(std::fs::File::open(path)?);
    loop {
        let chunk = file.fill_buf()?;
        if chunk.is_empty() {
            break;
        }
        hash.update(chunk);
        let count = chunk.len();
        file.consume(count);
    }
    Ok(hex(&hash.finalize()))
}
