mod autocmds;
mod buffers;
mod commands;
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
    options::setup()?;
    buffers::setup()?;
    ui::setup()?;
    keymaps::setup()?;
    autocmds::setup()?;
    commands::setup()?;

    api::set_var("anxiousvim_native_loaded", true)?;

    Ok(())
}
