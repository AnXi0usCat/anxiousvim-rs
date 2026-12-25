use nvim_oxi::{
    self as oxi,
    api::{
        self,
        opts::{CreateAugroupOpts, CreateAutocmdOpts},
        types::AutocmdCallbackArgs,
    },
    mlua::{Function, Table},
};

use crate::lua::{self};

pub fn setup() -> oxi::Result<()> {
    let group_opts = CreateAugroupOpts::builder().clear(true).build();
    api::create_augroup("AnxiousVimCore", &group_opts)?;

    register_start_event()?;
    register_save_event()?;
    regsiter_highlight_on_yank_event()?;
    Ok(())
}

fn register_save_event() -> oxi::Result<()> {
    let opts = CreateAutocmdOpts::builder()
        .group("AnxiousVimCore")
        .desc("Report saved buffer")
        .callback(|event: AutocmdCallbackArgs| -> oxi::Result<bool> {
            let file_name = event.buffer.get_name()?;
            oxi::print!("Saved: {}", file_name.display());
            Ok(false)
        })
        .build();

    api::create_autocmd(["BufWritePost"], &opts)?;
    Ok(())
}

fn register_start_event() -> oxi::Result<()> {
    let opts = CreateAutocmdOpts::builder()
        .group("AnxiousVimCore")
        .desc("Report successful editor startup")
        .callback(|_: AutocmdCallbackArgs| {
            oxi::print!("AnxiousVim experimental configuration loaded");
            false
        })
        .build();

    api::create_autocmd(["VimEnter"], &opts)?;
    Ok(())
}

fn regsiter_highlight_on_yank_event() -> oxi::Result<()> {
    let opts = CreateAutocmdOpts::builder()
        .desc("Highlight text on yank command")
        .callback(|_: AutocmdCallbackArgs| -> oxi::Result<bool> {
            let lua = oxi::mlua::lua();
            let vim = lua::vim(&lua)?;
            let hl: Table = vim.get("hl")?;
            let on_yank: Function = hl.get("on_yank")?;

            let yank_opts = lua.create_table()?;
            yank_opts.set("higroup", "IncSearch")?;
            yank_opts.set("timeout", 200)?;

            on_yank.call::<()>(yank_opts)?;

            Ok(false)
        })
        .build();

    api::create_autocmd(["TextYankPost"], &opts)?;
    Ok(())
}

