use nvim_oxi::{
    self as oxi, api,
    mlua::{Lua, Value},
};

use crate::{ lua as bridge, keymaps};

pub fn setup(lua: &Lua) -> oxi::Result<()> {
    configure(lua)?;
    setup_keymaps(lua)?;

    Ok(())
}

fn configure(lua: &Lua) -> oxi::Result<()> {
    let actions = bridge::require(lua, "telescope.actions")?;
    let next: Value = actions.get("move_selection_next")?;
    let previous: Value = actions.get("move_selection_previous")?;
    let close: Value = actions.get("close")?;

    let insert = lua.create_table()?;
    insert.set("<C-j>", next.clone())?;
    insert.set("<C-k>", previous.clone())?;
    insert.set("<C-n>", next.clone())?;
    insert.set("<C-p>", previous.clone())?;
    insert.set("<Esc>", close.clone())?;

    let normal = lua.create_table()?;
    normal.set("j", next)?;
    normal.set("k", previous)?;
    normal.set("q", close)?;

    let mappings = lua.create_table()?;
    mappings.set("i", insert)?;
    mappings.set("n", normal)?;

    let defaults = lua.create_table()?;
    defaults.set("mappings", mappings)?;

    let opts = lua.create_table()?;
    opts.set("defaults", defaults)?;

    bridge::setup_plugin(lua, "telescope", opts)?;

    Ok(())
}


fn setup_keymaps(lua: &Lua) -> oxi::Result<()> {
    Ok(())
}
