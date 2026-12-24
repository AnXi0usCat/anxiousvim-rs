use nvim_oxi::{
    self as oxi,
    mlua::{Function, Lua, ObjectLike, Table},
};

use crate::lua as bridge;

pub fn setup(lua: &Lua) -> oxi::Result<()> {
    let vim = bridge::vim(lua)?;
    let lsp: Table = vim.get("lsp")?;

    let config: Table = lsp.get("config")?;
    let enable: Function = lsp.get("enable")?;

    configure_rust_analyzer(lua, &config)?;
    configure_pyright(lua, &config)?;

    enable.call::<()>("rust_analyzer")?;
    enable.call::<()>("pyright")?;

    Ok(())
}

fn configure_rust_analyzer(
    lua: &Lua,
    config: &Table,
) -> oxi::Result<()> {
    let cargo = lua.create_table()?;

    cargo.set("features", "all")?;

    let check = lua.create_table()?;

    check.set("command", "clippy")?;

    let analyzer = lua.create_table()?;

    analyzer.set("cargo", cargo)?;
    analyzer.set("check", check)?;
    analyzer.set("checkOnSave", true)?;

    let settings = lua.create_table()?;

    settings.set("rust-analyzer", analyzer)?;

    let opts = lua.create_table()?;

    opts.set("settings", settings)?;

    config.call::<()>(("rust_analyzer", opts))?;

    Ok(())
}

fn configure_pyright(lua: &Lua, config: &Table) -> oxi::Result<()> {
    let analysis = lua.create_table()?;
    analysis.set("autoSearchPaths", true)?;
    analysis.set("useLibraryCodeForTypes", true)?;
    analysis.set("diagnosticMode", "worlspace")?;
    analysis.set("typeCheckingMode", "basic")?;

    let python = lua.create_table()?;
    python.set("analysis", analysis)?;

    let settings = lua.create_table()?;
    settings.set("python", python)?;

    let opts = lua.create_table()?;
    opts.set("settings", settings)?;

    config.call::<()>(("pyright", opts))?;

    Ok(())
}
