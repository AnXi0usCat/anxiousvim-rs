mod autocmds;
mod buffers;
mod commands;
mod filetypes;
mod keymaps;
mod lua;
mod options;
mod plugins;
mod ui;

use nvim_oxi::{
    self as oxi,
    api::{self},
};

#[nvim_oxi::plugin]
fn anxiousvim_native() -> oxi::Result<()> {
    // Never propagate an Err through the plugin entrypoint. nvim-oxi turns a
    // returned Err into `lua_error` across the `extern "C"` module boundary,
    // and that non-local transfer aborts the whole editor ("panic in a
    // function that cannot unwind" on Linux, segfault on macOS) instead of
    // reporting the error. Surface failures through the nvim error buffer
    // (visible via :messages) and always let Neovim start.
    match setup() {
        Ok(()) => Ok(()),
        Err(err) => {
            api::err_writeln(&format!("anxiousvim-rs: {err}"));
            Ok(())
        }
    }
}

fn setup() -> oxi::Result<()> {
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

        // Plugin subsystem.
    let core_only = matches!(
        std::env::var("ANXIOUSVIM_CORE_ONLY").as_deref(),
        Ok("1")
    );

    if !core_only {
        plugins::setup()?;
    }

    // Mark successful initialisation.
    api::set_var("anxiousvim_native_loaded", true)?;

    Ok(())
}
