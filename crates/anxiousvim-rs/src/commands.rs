use nvim_oxi::{
    self as oxi,
    api::{
        self,
        opts::{CreateCommandOpts, OptionOpts},
        types::CommandArgs,
    },
};
use std::{cell::Cell, rc::Rc};

fn register_editor_info() -> oxi::Result<()> {
    let opts = CreateCommandOpts::builder()
        .desc("Inspect current editor state")
        .build();

    api::create_user_command(
        "EditorInfo",
        |_: CommandArgs| -> oxi::Result<()> {
            let buf = api::get_current_buf();
            let win = api::get_current_win();
            let tab = api::get_current_tabpage();

            let filetype: String = api::get_option_value("filetype", &OptionOpts::default())?;

            oxi::print!(
                "Buffer: {}, Window: {}, Tabpage: {}, Filetype: {}",
                buf.handle(),
                win.handle(),
                tab.handle(),
                filetype,
            );

            Ok(())
        },
        &opts,
    )?;
    Ok(())
}

pub fn setup() -> oxi::Result<()> {
    let opts = CreateCommandOpts::builder()
        .desc("Print a greeting from Rust")
        .build();

    api::create_user_command(
        "HelloRust",
        |_: CommandArgs| {
            oxi::print!("Hello from Rust!");
        },
        &opts,
    )?;

    let counter = Rc::new(Cell::new(0_i32));
    let reset_counter = Rc::clone(&counter);

    let opts = CreateCommandOpts::builder()
        .desc("Increment a persistent Rust counter")
        .build();

    api::create_user_command(
        "RustCount",
        move |_: CommandArgs| {
            let value = counter.get() + 1;
            counter.set(value);

            oxi::print!("Counter: {}", value);
        },
        &opts,
    )?;

    let opts = CreateCommandOpts::builder()
        .desc("Reset the persistent Rust counter to zero")
        .build();

    api::create_user_command(
        "RustCountReset",
        move |_: CommandArgs| {
            reset_counter.set(0);
        },
        &opts,
    )?;

    register_editor_info()?;

    Ok(())
}
