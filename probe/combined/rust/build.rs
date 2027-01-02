// Builds the repository's VERSION into the program, for --version, and the compiler's version, for the supervision
// probe's report.
fn main() {
    let version_file = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../../VERSION");
    println!("cargo:rerun-if-changed={}", version_file.display());
    let version = std::fs::read_to_string(&version_file).expect("the repository's VERSION reads");
    println!("cargo:rustc-env=MONTAFLOW_VERSION={}", version.trim());

    let rustc = std::env::var("RUSTC").unwrap_or_else(|_| "rustc".into());
    let output = std::process::Command::new(rustc).arg("--version").output().expect("rustc --version");
    let text = String::from_utf8_lossy(&output.stdout);
    let number = text.split_whitespace().nth(1).unwrap_or("unknown");
    println!("cargo:rustc-env=PROBE_RUSTC_VERSION={number}");
}
