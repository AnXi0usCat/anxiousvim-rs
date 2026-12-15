use nvim_oxi::{
    self as oxi,
    api::{self, opts::SetKeymapOpts, types::Mode},
};

pub fn setup() -> oxi::Result<()> {
    let opts = SetKeymapOpts::builder()
        .noremap(true)
        .silent(true)
        .desc("Display a greeting from Rust")
        .build();
    api::set_keymap(Mode::Normal, "<leader>rh", "<cmd>HelloRust<CR>", &opts)?;

    let opts = SetKeymapOpts::builder()
        .noremap(true)
        .silent(true)
        .desc("Inspect current editor handles")
        .callback(|_| {
            let buf = api::get_current_buf();
            let win = api::get_current_win();

            oxi::print!("Buffer: {}, Window: {}", buf.handle(), win.handle());
        })
        .build();

    api::set_keymap(Mode::Normal, "<leader>ri", "", &opts)?;
    Ok(())
}
