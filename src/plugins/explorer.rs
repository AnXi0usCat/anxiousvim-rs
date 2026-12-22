use nvim_oxi::{
    self as oxi,
    mlua::Lua,
};

use crate::{
    keymaps,
    lua as bridge,
};

pub fn setup(lua: &Lua) -> oxi::Result<()> {
    configure(lua)?;
    register_keymaps()?;

    Ok(())
}

fn configure(lua: &Lua) -> oxi::Result<()> {
    let window = lua.create_table()?;

    window.set("position", "left")?;
    window.set("width", 32)?;

    let follow = lua.create_table()?;

    follow.set("enabled", true)?;

    let filtered = lua.create_table()?;

    filtered.set("hide_dotfiles", false)?;
    filtered.set("hide_gitignored", true)?;

    let filesystem = lua.create_table()?;

    filesystem.set("follow_current_file", follow)?;
    filesystem.set("filtered_items", filtered)?;

    filesystem.set(
        "hijack_netrw_behavior",
        "disabled",
    )?;

    let opts = lua.create_table()?;

    opts.set("window", window)?;
    opts.set("filesystem", filesystem)?;
    opts.set("close_if_last_window", true)?;
    opts.set("enable_git_status", true)?;

    bridge::setup_plugin(lua, "neo-tree", opts)?;

    Ok(())
}

fn register_keymaps() -> oxi::Result<()> {
    keymaps::normal(
        "<leader>e",
        "<cmd>Neotree toggle<CR>",
        "Toggle file explorer",
    )?;

    keymaps::normal(
        "<leader>o",
        "<cmd>Neotree focus<CR>",
        "Focus file explorer",
    )?;

    Ok(())
}
