fn main() {
    // The shared settings module references these two other-target feature flags.
    println!("cargo:rustc-check-cfg=cfg(feature, values(\"phone\", \"music\"))");
    tauri_build::build()
}
