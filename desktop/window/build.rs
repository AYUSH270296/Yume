// The icon and version of the Windows program, made by scripts/build-windows.sh.
fn main() {
    println!("cargo:rerun-if-env-changed=YUME_RESOURCE");
    if let Ok(r) = std::env::var("YUME_RESOURCE") { if std::env::var("CARGO_CFG_WINDOWS").is_ok() { println!("cargo:rustc-link-arg-bins={r}"); println!("cargo:rerun-if-changed={r}"); } }
}
