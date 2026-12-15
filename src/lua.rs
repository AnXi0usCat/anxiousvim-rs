
use nvim_oxi::{self as oxi, mlua};

pub fn print_config_path() -> oxi::Result<()> {
    let lua = mlua::lua();

    let globals = lua.globals();

    let vim: mlua::Table = globals.get("vim")?;
    let functions: mlua::Table = vim.get("fn")?;

    let stdpath: mlua::Function =
        functions.get("stdpath")?;

    let path: String = stdpath.call("config")?;

    oxi::print!("Configuration path: {}", path);

    Ok(())
}

