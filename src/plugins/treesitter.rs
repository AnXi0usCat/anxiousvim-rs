use nvim_oxi::{
    self as oxi,
    api,
    mlua::Lua,
};

use crate::lua as bridge;

pub fn setup(lua: &Lua) -> oxi::Result<()> {
    let opts = lua.create_table()?;

    // Parser installation is an explicit provisioning step.
    opts.set("ensure_installed", lua.create_table()?)?;
    opts.set("auto_install", false)?;

    let highlight = lua.create_table()?;

    highlight.set("enable", true)?;

    highlight.set(
        "additional_vim_regex_highlighting",
        false,
    )?;

    let indent = lua.create_table()?;

    // Preserve our existing filetype indentation behaviour.
    indent.set("enable", false)?;

    opts.set("highlight", highlight)?;
    opts.set("indent", indent)?;

    bridge::setup_plugin(
        lua,
        "nvim-treesitter.configs",
        opts,
    )?;

    let anxiousvim_hl = api::opts::SetHighlightOpts::builder()
        .foreground("#ff5f87")
        .bold(true)
        .build();

    api::set_hl(0, "@function.anxiousvim", &anxiousvim_hl)?;

    Ok(())
}
