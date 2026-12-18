use nvim_oxi::{
    self as oxi,
    api::{
        self,
        opts::{CreateAugroupOpts, CreateAutocmdOpts},
        types::AutocmdCallbackArgs,
    },
};

pub fn setup() -> oxi::Result<()> {
    let group_opts = CreateAugroupOpts::builder().clear(true).build();
    api::create_augroup("AnxiousVimCore", &group_opts)?;

    register_start_event()?;
    register_save_event()?;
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
