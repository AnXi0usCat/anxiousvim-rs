use nvim_oxi::{
    self as oxi,
    mlua::{self, Function, Lua, Table},
};

pub fn require(lua: &Lua, name: &str) -> mlua::Result<Table> {
    let require: Function = lua.globals().get("require")?;

    require.call(name)
}

pub fn vim(lua: &Lua) -> mlua::Result<Table> {
    lua.globals().get("vim")
}

pub fn setup_plugin(lua: &Lua, name: &str, config: Table) -> mlua::Result<Table> {
    let plugin = require(lua, name)?;
    let setup: Function = plugin.get("setup")?;

    setup.call(config)
}
