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
        // in-process). If it leaks into an interactive shell, the plugin
        // subsystem is skipped silently, so warn instead. Not err_writeln:
        // test.sh rejects any "Error detected" during startup.
        //
        // Keep delivery mode-dependent: headless echoes now, because a
        // deferred echo would append a line terminator to the harness's
        // final anchored marker ("HARNESS_DONE ... failed=0$") and fail
        // every suite; interactive defers to VimEnter (registered after the
        // "configuration loaded" autocmd, so it fires last and is the final
        // message on screen).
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
                .callback(
                    move |_: api::types::AutocmdCallbackArgs| -> oxi::Result<bool> {
                        warn()?;
                        Ok(false)
                    },
                )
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
