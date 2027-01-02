// Gives the program the compiler's version, for its report.
fn main() {
    let rustc = std::env::var("RUSTC").unwrap_or_else(|_| "rustc".into());
    let version = std::process::Command::new(rustc).arg("--version").output().expect("rustc --version");
    let text = String::from_utf8_lossy(&version.stdout);
    let number = text.split_whitespace().nth(1).unwrap_or("unknown");
    println!("cargo:rustc-env=PROBE_RUSTC_VERSION={number}");
}
