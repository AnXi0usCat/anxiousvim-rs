use nvim_oxi::{
    self as oxi,
    api::{self, opts::OptionOpts},
};

pub fn setup() -> oxi::Result<()> {
    let opts = OptionOpts::default();
    
    // Window appearance
    api::set_option_value("number", true, &opts)?;
    api::set_option_value("relativenumber", true, &opts)?;
    api::set_option_value("cursorline", true, &opts)?;
    api::set_option_value("wrap", false, &opts)?;

    // Indentation defaults
    api::set_option_value("tabstop", 4_i32, &opts)?;
    api::set_option_value("softtabstop", 4_i32, &opts)?;
    api::set_option_value("shiftwidth", 4_i32, &opts)?;
    api::set_option_value("expandtab", true, &opts)?;
    api::set_option_value("smartindent", true, &opts)?;

    // Search
    api::set_option_value("ignorecase", true, &opts)?;
    api::set_option_value("smartcase", true, &opts)?;

    // Interface
    api::set_option_value("termguicolors", true, &opts)?;
    api::set_option_value("signcolumn", "yes", &opts)?;
    api::set_option_value("scrolloff", 8_i32, &opts)?;

    // Persistent undo
    api::set_option_value("undofile", true, &opts)?;

    // Timing
    api::set_option_value("updatetime", 250_i32, &opts)?;
    api::set_option_value("timeoutlen", 400_i32, &opts)?;
    Ok(())
}
