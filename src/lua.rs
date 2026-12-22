use nvim_oxi::{
    mlua::{self, Function, Lua, Table},
};

pub fn require(lua: &Lua, name: &str) -> mlua::Result<Table> {
    let require: Function = lua.globals().get("require")?;

    require.call(name)
}

pub fn vim(lua: &Lua) -> mlua::Result<Table> {
    lua.globals().get("vim")
}

pub fn setup_plugin(lua: &Lua, name: &str, config: Table) -> mlua::Result<()> {
    let plugin = require(lua, name)?;
    let setup: Function = plugin.get("setup")?;

    // Most plugins' setup() functions return nothing (nil), so only the
    // call itself matters; never demand a return value from the plugin.
    setup.call::<()>(config)?;
    Ok(())
}
