mod autocmds;
mod buffers;
mod keymaps;
mod lua;
mod options;
mod ui;

use nvim_oxi::{
    self as oxi,
    api::{self, opts::CreateCommandOpts, types::CommandArgs},
};
use std::{cell::Cell, rc::Rc};

fn register_commands() -> oxi::Result<()> {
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

    Ok(())
}

#[nvim_oxi::plugin]
fn anxiousvim_native() -> oxi::Result<()> {
    options::setup()?;

    register_commands()?;
    buffers::setup()?;
    ui::setup()?;
    keymaps::setup()?;
    autocmds::setup()?;

    api::set_var("anxiousvim_native_loaded", true)?;

    Ok(())
}
