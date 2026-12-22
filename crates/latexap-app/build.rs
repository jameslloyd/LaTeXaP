fn main() {
    println!("cargo:rerun-if-changed=../../Resources/AppIcon.ico");

    #[cfg(windows)]
    {
        if std::env::var("CARGO_CFG_TARGET_OS").as_deref() == Ok("windows") {
            let mut res = winresource::WindowsResource::new();
            res.set_icon("../../Resources/AppIcon.ico");
            res.set("ProductName", "LaTeXaP");
            res.set(
                "FileDescription",
                "LaTeXaP — Native Rust LaTeX3 (expl3 + xparse) Studio",
            );
            res.set("LegalCopyright", "MIT License — https://github.com/jameslloyd/LaTeXaP");
            // When cross-compiling from macOS via cargo-xwin without llvm-rc on PATH, don't fail hard if rc is absent
            if let Err(err) = res.compile() {
                println!("cargo:warning=Skipping Windows .rc icon resource embedding: {err}");
            }
        }
    }
}
