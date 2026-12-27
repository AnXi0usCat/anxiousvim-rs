mod appearance;
mod completion;
mod explorer;
mod lsp;
mod manager;
mod mason;
mod telescope;
mod terminal;
mod treesitter;

use crate::keymaps;

use nvim_oxi::{self as oxi, api, mlua};

pub fn setup() -> oxi::Result<()> {
    let lua = mlua::lua();

    // Phase 1: Install and load all dependencies.
    manager::setup(&lua)?;

    // Phase 2: Configure the loaded plugins.
    appearance::setup(&lua)?;
    telescope::setup(&lua)?;
    explorer::setup(&lua)?;
    terminal::setup(&lua)?;
    mason::setup(&lua)?;
    treesitter::setup(&lua)?;
    completion::setup(&lua)?;
    lsp::setup(&lua)?;

    // Plugins without a setup() function.
    keymaps::normal(
        "<leader>u",
        "<cmd>UndotreeToggle<CR>",
        "Toggle undo history",
    )?;

    api::set_var("anxiousvim_plugins_configured", true)?;

    Ok(())
}
