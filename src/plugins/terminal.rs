use nvim_oxi::{
    self as oxi,
    mlua::Lua,
};

use crate::lua as bridge;

pub fn setup(lua: &Lua) -> oxi::Result<()> {
    let float_opts = lua.create_table()?;

    float_opts.set("border", "rounded")?;

    let opts = lua.create_table()?;

    opts.set("direction", "float")?;
    opts.set("open_mapping", r"<C-\>")?;
    opts.set("start_in_insert", true)?;
    opts.set("persist_size", true)?;
    opts.set("persist_mode", true)?;
    opts.set("float_opts", float_opts)?;

    bridge::setup_plugin(lua, "toggleterm", opts)?;

    Ok(())
}
