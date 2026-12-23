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
    let core_only = matches!(std::env::var("ANXIOUSVIM_CORE_ONLY").as_deref(), Ok("1"));

    if core_only {
        // ANXIOUSVIM_CORE_ONLY exists for the core test suite (which sets it
        // inside its own process). If it leaks into an interactive shell, the
        // plugin subsystem is skipped silently, so warn loudly instead.
        // Use a highlighted echo (not err_writeln): the warning is visible in
        // the message area and recorded in :messages, but must not masquerade
        // as an error -- scripts/test.sh runs with this variable set and its
        // startup-smoke suite rejects any "Error detected" during startup.
        let _ = api::echo(
            [(
                "anxiousvim-rs: ANXIOUSVIM_CORE_ONLY=1 is set; plugin subsystem \
                 skipped (no LSP, completion, snippets, treesitter, :Mason). \
                 Unset the variable for full functionality.",
                Some("WarningMsg"),
            )],
            true,
            &api::opts::EchoOpts::builder().build(),
        );
    } else {
        plugins::setup()?;
    }

    // Mark successful initialisation.
    api::set_var("anxiousvim_native_loaded", true)?;

    Ok(())
}
