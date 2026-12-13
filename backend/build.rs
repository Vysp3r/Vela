use std::{env, fs, path::Path, process::Command};

fn collect(path: &Path, files: &mut Vec<std::path::PathBuf>) {
    for entry in fs::read_dir(path).expect("read source directory") {
        let path = entry.expect("source entry").path();
        if path.is_dir() {
            collect(&path, files);
        } else {
            files.push(path);
        }
    }
}

fn main() {
    let mut files = vec!["Cargo.toml".into(), "Cargo.lock".into(), "build.rs".into()];
    collect(Path::new("src"), &mut files);
    collect(Path::new("vendor"), &mut files);
    files.sort();
    // sha256sum is provided by the build's coreutils dependency. Hash names and
    // contents, not mtimes, checkout path or Git state; exported sources work too.
    let mut input = Vec::new();
    for path in files {
        println!("cargo:rerun-if-changed={}", path.display());
        input.extend_from_slice(path.to_str().expect("UTF-8 source path").as_bytes());
        input.push(0);
        let bytes = fs::read(path).expect("read build input");
        input.extend_from_slice(&(bytes.len() as u64).to_le_bytes());
        input.extend(bytes);
    }
    let path = std::path::PathBuf::from(env::var_os("OUT_DIR").unwrap()).join("source-identity");
    fs::write(&path, input).expect("write source identity input");
    let output = Command::new("sha256sum")
        .arg(path)
        .output()
        .expect("sha256sum required");
    assert!(output.status.success(), "source hashing failed");
    let hash = String::from_utf8(output.stdout).unwrap();
    println!("cargo:rustc-env=VELA_SOURCE_SHA256={}", &hash[..64]);
    let rustc = Command::new(env::var_os("RUSTC").unwrap())
        .arg("--version")
        .output()
        .unwrap();
    assert!(rustc.status.success());
    println!(
        "cargo:rustc-env=VELA_BUILD_COMPILER={}",
        String::from_utf8(rustc.stdout).unwrap().trim()
    );
    println!(
        "cargo:rustc-env=VELA_BUILD_PROFILE={}",
        env::var("PROFILE").unwrap()
    );
}
