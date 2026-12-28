use nvim_oxi::{
    self as oxi,
    api::{
        self,
        opts::CreateCommandOpts,
        types::{CommandArgs, WindowBorder, WindowConfig, WindowRelativeTo},
    },
};

fn open_info_window() -> oxi::Result<()> {
    let buf = api::get_current_buf();
    let win = api::get_current_win();
    let tp = api::get_current_tabpage();

    let name = buf.get_name()?;
    let line_count = buf.line_count()?;
    let windows = tp.list_wins()?;

    let mut buf = api::create_buf(false, true)?;
    buf.set_lines(
        ..,
        false,
        [
            "AnxiousVim native module",
            "",
            "Language: Rust",
            "Backend: nvim-oxi",
            "",
            &format!("Buffer name: {}", name.display()),
            &format!("Buffer line count: {}", line_count),
            &format!("Window id: {}", win.handle()),
            &format!("Windows in a TabPage: {}", windows.len()),
            "",
            "Run :close to close this window.",
        ],
    )?;

    let config = WindowConfig::builder()
        .relative(WindowRelativeTo::Editor)
        .width(40)
        .height(10)
        .row(3)
        .col(5)
        .border(WindowBorder::Rounded)
        .build();

    api::open_win(&buf, true, &config)?;

    api::command("setlocal bufhidden=wipe")?;
    api::command("setlocal nonumber norelativenumber")?;

    Ok(())
}

pub fn setup() -> oxi::Result<()> {
    let opts = CreateCommandOpts::builder()
        .desc("Open the Rust information window")
        .build();

    api::create_user_command("RustInfo", |_: CommandArgs| open_info_window(), &opts)?;
    Ok(())
}
