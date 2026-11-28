use std::{env, fs, path::Path};

// The library only compiles if this build script ran.
fn main() {
    let out = env::var("OUT_DIR").expect("OUT_DIR");
    fs::write(
        Path::new(&out).join("generated.rs"),
        "pub const GENERATED: u32 = 42;\n",
    )
    .expect("write generated.rs");
    println!("cargo:rerun-if-changed=build.rs");
}
