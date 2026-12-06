//! Minimal Luau test runner for Project Grand Line.
//!
//! Usage: cargo run --release -- <repo-root> [spec files...]
//!
//! Provides a fake `script` hierarchy that mirrors the Rojo tree for
//! `src/shared` (mounted as ReplicatedStorage.Shared), a `require` that loads
//! those files, and tiny stubs for the few engine globals pure modules use.

use mlua::{Function, Lua, Result, Table, Value};
use std::path::{Path, PathBuf};

const PRELUDE: &str = include_str!("prelude.luau");

fn main() -> Result<()> {
    let args: Vec<String> = std::env::args().collect();
    let root = PathBuf::from(args.get(1).cloned().unwrap_or_else(|| ".".into()));
    let mut specs: Vec<PathBuf> = args.iter().skip(2).map(PathBuf::from).collect();
    if specs.is_empty() {
        let dir = root.join("tests");
        for entry in std::fs::read_dir(&dir).expect("tests/ directory") {
            let path = entry.expect("dir entry").path();
            if path.to_string_lossy().ends_with(".spec.luau") {
                specs.push(path);
            }
        }
        specs.sort();
    }

    let mut failed = 0usize;
    let mut passed = 0usize;
    for spec in &specs {
        let lua = Lua::new();
        install(&lua, &root)?;
        let source = std::fs::read_to_string(spec).expect("read spec");
        let chunk = lua.load(&source).set_name(spec.to_string_lossy());
        match chunk.exec() {
            Ok(()) => {}
            Err(e) => {
                println!("ERROR loading {}: {e}", spec.display());
                failed += 1;
                continue;
            }
        }
        let results: Table = lua.globals().get("__results")?;
        let p: usize = results.get("passed")?;
        let f: usize = results.get("failed")?;
        passed += p;
        failed += f;
    }
    println!("\n{passed} passed, {failed} failed");
    if failed > 0 {
        std::process::exit(1);
    }
    Ok(())
}

fn install(lua: &Lua, root: &Path) -> Result<()> {
    let globals = lua.globals();
    let shared = root.join("src").join("shared");
    globals.set("__SHARED_ROOT", shared.to_string_lossy().to_string())?;
    let server = root.join("src").join("server");
    globals.set("__SERVER_ROOT", server.to_string_lossy().to_string())?;
    let read: Function = lua.create_function(|_, path: String| {
        std::fs::read_to_string(&path).map_err(mlua::Error::external)
    })?;
    globals.set("__readFile", read)?;
    let exists: Function = lua.create_function(|_, path: String| Ok(Path::new(&path).exists()))?;
    globals.set("__exists", exists)?;
    let load: Function = lua.create_function(|lua, (source, name): (String, String)| {
        let f = lua.load(&source).set_name(name).into_function()?;
        Ok(Value::Function(f))
    })?;
    globals.set("__compile", load)?;
    lua.load(PRELUDE).set_name("prelude").exec()
}
