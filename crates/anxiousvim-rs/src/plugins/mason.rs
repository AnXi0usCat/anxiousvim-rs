use nvim_oxi::{self as oxi, mlua::Lua};

use crate::lua as bridge;

pub fn setup(lua: &Lua) -> oxi::Result<()> {
    configure_mason(lua)?;
    configure_integration(lua)?;

    Ok(())
}

fn configure_mason(lua: &Lua) -> oxi::Result<()> {
    let opts = lua.create_table()?;
    opts.set("PATH", "append")?;

    bridge::setup_plugin(lua, "mason", opts)?;
    Ok(())
}

fn configure_integration(lua: &Lua) -> oxi::Result<()> {
    let opts = lua.create_table()?;

    opts.set("automatic_enable", false)?;
    opts.set("ensure_installed", lua.create_table()?)?;

    bridge::setup_plugin(lua, "mason-lspconfig", opts)?;

    Ok(())
}
