use nvim_oxi::{
    self as oxi,
    api::{
        self,
        opts::{CreateCommandOpts, OptionOpts, OptionScope},
        types::{CommandArgs},
    },
};

fn configure_rust() -> oxi::Result<()> {
    let opts = OptionOpts::builder().scope(OptionScope::Local).build();

    api::set_option_value("shiftwidth", 4_i32, &opts)?;

    api::set_option_value("tabstop", 4_i32, &opts)?;

    api::set_option_value("softtabstop", 4_i32, &opts)?;

    api::set_option_value("expandtab", true, &opts)?;
    Ok(())
}

pub fn setup() -> oxi::Result<()> {
    let opts = CreateCommandOpts::builder()
        .desc("Apply AnxiousVim Rust filetype settings")
        .build();

    api::create_user_command(
        "AnxiousRustFiletype",
        |_: CommandArgs| {
            let _ = configure_rust();
        },
        &opts,
    )?;
    Ok(())
}
