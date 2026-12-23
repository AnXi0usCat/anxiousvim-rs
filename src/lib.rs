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
        // plugin subsystem is skipped silently, so warn the user instead.
        //
        // The warning must not use err_writeln: scripts/test.sh runs with
        // this variable set and its startup-smoke suite rejects any
        // "Error detected" during startup.
        //
        // Delivery depends on the mode, so the warning appears exactly once
        // in each:
        //   - Headless: echo immediately. There is no message line to be
        //    overwritten; the echo goes straight to stdout/stderr. A VimEnter
        //    autocmd is not reliable here: -c commands run before VimEnter,
        //    so `-c 'qa!'` would exit before the warning ever prints.
        //   - Interactive: defer to VimEnter (registered after the
        //    "configuration loaded" autocmd from autocmds::setup, so it fires
        //    second and is the last message on screen at startup). An inline
        //    echo here would be overwritten by that later message.
        const WARNING: &str = "anxiousvim-rs: ANXIOUSVIM_CORE_ONLY=1 is set; plugin subsystem \
             skipped (no LSP, completion, snippets, treesitter, :Mason). \
             Unset the variable for full functionality.";
        let warn = || {
            api::echo(
                [(WARNING, Some("WarningMsg"))],
                true,
                &api::opts::EchoOpts::builder().build(),
            )
        };
        if std::env::args().any(|arg| arg == "--headless") {
            let _ = warn();
        } else {
            let opts = api::opts::CreateAutocmdOpts::builder()
                .group("AnxiousVimCore")
                .desc("Warn that ANXIOUSVIM_CORE_ONLY skips the plugin subsystem")
                .callback(move |_: api::types::AutocmdCallbackArgs| -> oxi::Result<bool> {
                    warn()?;
                    Ok(false)
                })
                .build();
            api::create_autocmd(["VimEnter"], &opts)?;
        }
    } else {
        plugins::setup()?;
    }

    // Mark successful initialisation.
    api::set_var("anxiousvim_native_loaded", true)?;

    Ok(())
}
