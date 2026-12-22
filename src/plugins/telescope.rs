use nvim_oxi::{
    self as oxi,
    api::{self, opts::SetKeymapOpts, types::Mode},
    mlua::{self, Function, Lua, Table, Value},
};

use crate::{keymaps, lua as bridge};

pub fn setup(lua: &Lua) -> oxi::Result<()> {
    configure(lua)?;
    setup_keymaps()?;

    Ok(())
}

fn configure(lua: &Lua) -> oxi::Result<()> {
    let actions = bridge::require(lua, "telescope.actions")?;
    let next: Value = actions.get("move_selection_next")?;
    let previous: Value = actions.get("move_selection_previous")?;
    let close: Value = actions.get("close")?;

    let insert = lua.create_table()?;
    insert.set("<C-j>", next.clone())?;
    insert.set("<C-k>", previous.clone())?;
    insert.set("<C-n>", next.clone())?;
    insert.set("<C-p>", previous.clone())?;
    insert.set("<Esc>", close.clone())?;

    let normal = lua.create_table()?;
    normal.set("j", next)?;
    normal.set("k", previous)?;
    normal.set("q", close)?;

    let mappings = lua.create_table()?;
    mappings.set("i", insert)?;
    mappings.set("n", normal)?;

    let defaults = lua.create_table()?;
    defaults.set("mappings", mappings)?;

    let opts = lua.create_table()?;
    opts.set("defaults", defaults)?;

    bridge::setup_plugin(lua, "telescope", opts)?;

    Ok(())
}

fn setup_keymaps() -> oxi::Result<()> {
    let mappings = [
        ("<leader>ff", "<cmd>Telescope find_files<CR>", "Find files"),
        (
            "<leader>fg",
            "<cmd>Telescope live_grep<CR>",
            "Search file contents",
        ),
        ("<leader>fb", "<cmd>Telescope buffers<CR>", "Find buffers"),
        (
            "<leader>fh",
            "<cmd>Telescope help_tags<CR>",
            "Search documentation",
        ),
        ("<leader>gs", "<cmd>Telescope git_status<CR>", "Git status"),
        (
            "<leader>gc",
            "<cmd>Telescope git_commits<CR>",
            "Git commits",
        ),
        (
            "<leader>gd",
            "<cmd>Telescope git_bcommits<CR>",
            "Git buffer commits",
        ),
        (
            "<leader>gb",
            "<cmd>Telescope git_branches<CR>",
            "Git branches",
        ),
        ("<C-p>", "<cmd>Telescope git_files<CR>", "Git tracked files"),
    ];

    for (lhs, rhs, description) in mappings {
        keymaps::normal(lhs, rhs, description)?;
    }

    register_grep_string()?;

    Ok(())
}

fn register_grep_string() -> oxi::Result<()> {
    let opts = SetKeymapOpts::builder()
        .noremap(true)
        .silent(true)
        .desc("Grep for a custom string")
        .callback(|()| {
            let lua = oxi::mlua::lua();

            let Ok(query) = prompt(&lua, "Grep > ") else {
                oxi::print!("<leader>fs: failed to read the search string");
                return;
            };

            // `<Esc>` and an empty answer both cancel the search.
            if query.is_empty() {
                return;
            }

            if let Err(err) = grep_string(&lua, &query) {
                oxi::print!("<leader>fs: {err}");
            }
        })
        .build();

    api::set_keymap(Mode::Normal, "<leader>fs", "", &opts)?;

    Ok(())
}

fn prompt(lua: &Lua, text: &str) -> mlua::Result<String> {
    let vim: Table = lua.globals().get("vim")?;
    let fns: Table = vim.get("fn")?;
    let input: Function = fns.get("input")?;

    match input.call::<Value>(text)? {
        Value::String(query) => Ok(query.to_string_lossy()),
        // Cancelling the prompt yields a non-string value.
        _ => Ok(String::new()),
    }
}

fn grep_string(lua: &Lua, query: &str) -> mlua::Result<()> {
    let builtin = bridge::require(lua, "telescope.builtin")?;
    let grep_string: Function = builtin.get("grep_string")?;

    let opts = lua.create_table()?;
    opts.set("search", query)?;

    grep_string.call::<()>(opts)
}
