use crate::lua as bridge;
use nvim_oxi::{
    self as oxi, api,
    mlua::{Lua, Table},
};

pub fn setup(lua: &Lua) -> oxi::Result<()> {
    configure_colorscheme(lua)?;
    configure_bufferline(lua)?;

    Ok(())
}

fn configure_colorscheme(lua: &Lua) -> oxi::Result<()> {
    let styles = lua.create_table()?;
    styles.set("bold", true)?;
    styles.set("italic", true)?;
    styles.set("transparency", true)?;

    let opts = lua.create_table()?;
    opts.set("variant", "main")?;
    opts.set("styles", styles)?;

    bridge::setup_plugin(lua, "rose-pine", opts)?;
    api::command("colorscheme rose-pine")?;

    Ok(())
}

fn configure_bufferline(lua: &Lua) -> oxi::Result<()> {
    let offset = lua.create_table()?;
    let options = lua.create_table()?;

    offset.set("filetype", "neo-tree")?;
    offset.set("text", "Explorer")?;
    offset.set("highlight", "Directory")?;
    offset.set("text_align", "left")?;

    options.set("mode", "buffers")?;
    options.set("separator_style", "thin")?;
    options.set("always_show_bufferline", true)?;
    options.set("diagnostics", false)?;

    let offsets = lua.create_sequence_from([offset])?;
    options.set("offsets", offsets)?;

    let opts = lua.create_table()?;
    opts.set("options", options)?;

    bridge::setup_plugin(lua, "bufferline", opts)?;
    Ok(())
}
