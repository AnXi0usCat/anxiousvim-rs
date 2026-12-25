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
    configure_diagnostics(lua)?;

    enable.call::<()>("rust_analyzer")?;
    enable.call::<()>("pyright")?;

    Ok(())
}

fn configure_rust_analyzer(lua: &Lua, config: &Table) -> oxi::Result<()> {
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

fn configure_diagnostics(lua: &Lua) -> oxi::Result<()> {
    let vim = bridge::vim(lua)?;

    let diagnostic: Table = vim.get("diagnostic")?;
    let config: Function = diagnostic.get("config")?;

    let virtual_text = lua.create_table()?;

    virtual_text.set("spacing", 2)?;
    virtual_text.set("prefix", "●")?;

    let float = lua.create_table()?;

    float.set("border", "rounded")?;
    float.set("source", "if_many")?;

    let opts = lua.create_table()?;

    opts.set("virtual_text", virtual_text)?;
    opts.set("virtual_lines", false)?;
    opts.set("signs", true)?;
    opts.set("underline", true)?;
    opts.set("severity_sort", true)?;
    opts.set("update_in_insert", false)?;
    opts.set("float", float)?;

    config.call::<()>(opts)?;

    Ok(())
}

fn buffer_map(
    lua: &Lua,
    bufnr: i32,
    mode: &str,
    lhs: &str,
    action: Function,
    desc: &str,
) -> mlua::Result<()> {
    let vim = bridge::vim(lua)?;

    let keymap: Table = vim.get("keymap")?;
    let set: Function = keymap.get("set")?;

    let opts = lua.create_table()?;

    opts.set("buffer", bufnr)?;
    opts.set("silent", true)?;
    opts.set("desc", desc)?;

    set.call::<()>((mode, lhs, action, opts))?;
    Ok(())
}
