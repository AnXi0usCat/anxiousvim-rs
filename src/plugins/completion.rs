use nvim_oxi::{
    self as oxi,
    mlua::{Function, Lua, ObjectLike, Table},
};

use crate::lua as bridge;


fn source_config(lua: &Lua) -> oxi::mlua::Result<Table> {
    let sources = lua.create_table()?;

    let names = [
        "nvim_lsp",
        "luasnip",
        "path",
        "buffer",
    ];

    for (idx, name) in names.iter().enumerate() {
        let source = lua.create_table()?;
        source.set("name", *name)?;

        if *name == "buffer" {
            source.set("keyword_length", 3)?;
        }

        sources.set(idx + 1, source)?;

    }

    Ok(sources)
}
