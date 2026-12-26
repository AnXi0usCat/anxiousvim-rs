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

fn mapping_config(
    lua: &Lua,
    cmp: &Table,
) -> nvim_oxi::mlua::Result<Table> {
    let mapping: Table = cmp.get("mapping")?;
    let mappings = lua.create_table()?;

    let next: Function =
        mapping.get("select_next_item")?;

    let previous: Function =
        mapping.get("select_prev_item")?;

    let complete: Function =
        mapping.get("complete")?;

    let abort: Function =
        mapping.get("abort")?;

    let confirm: Function =
        mapping.get("confirm")?;

    let scroll: Function =
        mapping.get("scroll_docs")?;

    mappings.set(
        "<C-n>",
        next.call::<Function>(())?,
    )?;

    mappings.set(
        "<C-p>",
        previous.call::<Function>(())?,
    )?;

    mappings.set(
        "<C-Space>",
        complete.call::<Function>(())?,
    )?;

    mappings.set(
        "<C-e>",
        abort.call::<Function>(())?,
    )?;

    mappings.set(
        "<C-b>",
        scroll.call::<Function>(-4)?,
    )?;

    mappings.set(
        "<C-f>",
        scroll.call::<Function>(4)?,
    )?;

    let confirm_opts = lua.create_table()?;

    confirm_opts.set("select", false)?;

    mappings.set(
        "<CR>",
        confirm.call::<Function>(confirm_opts)?,
    )?;

    let preset: Table = mapping.get("preset")?;

    let insert: Function = preset.get("insert")?;

    insert.call(mappings)
}

fn snippet_config(lua: &Lua) -> oxi::Result<Table> {
    let snippet = lua.create_table()?;

    let expand = lua.create_function(|lua, args: Table| {
        let body: String = args.get("body")?;

        let luasnip = bridge::require(lua, "luasnip")?;
        let lsp_expand: Function = luasnip.get("lsp_expand")?;
        
        lsp_expand.call::<()>(body)?;

        Ok(())
    })?;

    snippet.set("expand", expand)?;

    Ok(snippet)
}
