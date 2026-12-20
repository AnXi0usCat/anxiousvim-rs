mod autocmds;
mod buffers;
mod commands;
mod filetypes;
mod keymaps;
mod lua;
mod options;
mod ui;

use nvim_oxi::{
    self as oxi,
    api::{self},
};

#[nvim_oxi::plugin]
fn anxiousvim_native() -> oxi::Result<()> {
 // Establish global configuration first.
    api::set_var("mapleader", " ")?;
    api::set_var("maplocalleader", " ")?;

    // Core editor behaviour.
    options::setup()?;

    // Register operations and callbacks.
    commands::setup()?;
    buffers::setup()?;
    ui::setup()?;
    filetypes::setup()?;

    // Register mappings after their commands.
    keymaps::setup()?;

    // Register event handlers.
    autocmds::setup()?;

    // Mark successful initialisation.
    api::set_var(
        "anxiousvim_native_loaded",
        true,
    )?;

    Ok(())
}
