use nvim_oxi::{
    self as oxi,
    api::{self, opts::CreateCommandOpts, types::CommandArgs},
};

pub fn setup() -> oxi::Result<()> {
    let opts = CreateCommandOpts::builder()
        .desc("Print buffer details")
        .build();

    api::create_user_command(
        "BufferGoat",
        |_: CommandArgs| -> oxi::Result<()> {
            let buf = api::get_current_buf();
            let name = buf.get_name()?;
            let line_count = buf.line_count()?;

            oxi::print!(
                "Buffer {} | {} | {} lines",
                buf.handle(),
                name.display(),
                line_count
            );
            Ok(())
        },
        &opts,
    )?;

    Ok(())
}
