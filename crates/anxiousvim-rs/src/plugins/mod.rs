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
pub(crate) use manager::publish_catalog;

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

    // Plugins without a setup() function.
    keymaps::normal(
        "<leader>u",
        "<cmd>UndotreeToggle<CR>",
        "Toggle undo history",
    )?;

    // Phase 3: External development tools.
    mason::setup(&lua)?;

    // Phase 4: Syntax and completion.
    treesitter::setup(&lua)?;
    completion::setup(&lua)?;

    // Phase 5: Enable semantic language support.
    lsp::setup(&lua)?;

    api::set_var("anxiousvim_plugins_configured", true)?;

    Ok(())
}
