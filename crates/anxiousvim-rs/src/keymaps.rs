use nvim_oxi::{
    self as oxi,
    api::{self, opts::SetKeymapOpts, types::Mode},
};

pub fn map(mode: Mode, lhs: &str, rhs: &str, desc: &str) -> oxi::Result<()> {
    let opts = SetKeymapOpts::builder()
        .noremap(true)
        .silent(true)
        .desc(desc)
        .build();

    api::set_keymap(mode, lhs, rhs, &opts)?;

    Ok(())
}

pub fn normal(lhs: &str, rhs: &str, desc: &str) -> oxi::Result<()> {
    map(Mode::Normal, lhs, rhs, desc)?;

    Ok(())
}

pub fn setup() -> oxi::Result<()> {
    // Buffer operations
    normal("<leader>w", "<cmd>write<CR>", "Save current buffer")?;
    normal("<leader>q", "<cmd>quit<CR>", "Close current window")?;
    normal("<leader>c", "<cmd>bdelete<CR>", "Delete current buffer")?;
    normal(
        "<leader>C",
        "<cmd>bdelete!<CR>",
        "Force delete current buffer",
    )?;

    // Window navigation
    normal("<C-h>", "<C-w>h", "Window left")?;
    normal("<C-j>", "<C-w>j", "Window below")?;
    normal("<C-k>", "<C-w>k", "Window above")?;
    normal("<C-l>", "<C-w>l", "Window right")?;

    // Window resizing
    normal("<C-S-Up>", "<cmd>resize +2<CR>", "Increase window height")?;

    normal("<C-S-Down>", "<cmd>resize -2<CR>", "Decrease window height")?;

    normal(
        "<C-S-Left>",
        "<cmd>vertical resize -2<CR>",
        "Decrease window width",
    )?;

    normal(
        "<C-S-Right>",
        "<cmd>vertical resize +2<CR>",
        "Increase window width",
    )?;

    // Buffer navigation
    normal("<S-l>", "<cmd>bnext<CR>", "Next buffer")?;

    normal("<S-h>", "<cmd>bprevious<CR>", "Previous buffer")?;

    // Built-in file explorer
    normal("<leader>pv", "<cmd>Ex<CR>", "Open file explorer")?;

    // Preserve the yank register when pasting
    map(
        Mode::Visual,
        "<leader>p",
        "\"_dP",
        "Paste without replacing register",
    )?;

    // Chapter 2 experiments
    normal(
        "<leader>rh",
        "<cmd>HelloRust<CR>",
        "Display a greeting from Rust",
    )?;

    // Register a native callback
    let opts = SetKeymapOpts::builder()
        .noremap(true)
        .silent(true)
        .desc("Inspect current editor handles")
        .callback(|()| {
            let buf = api::get_current_buf();
            let win = api::get_current_win();

            oxi::print!("Buffer: {}, Window: {}", buf.handle(), win.handle());
        })
        .build();

    api::set_keymap(Mode::Normal, "<leader>ri", "", &opts)?;

    api::set_keymap(Mode::Normal, "<leader>i", "", &opts)?;

    Ok(())
}
