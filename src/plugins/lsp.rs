use nvim_oxi::{
    self as oxi,
    mlua::{Function, Lua, ObjectLike, Table},
};

use crate::lua as bridge;

pub fn setup(lua: &Lua) -> oxi::Result<()> {
    let vim = bridge::vim(lua)?;
    let lsp: Table = vim.get("lsp")?;

    let config: Table = lsp.get("config")?;
    let enable: Function = lsp.get("enable")?;

    configure_capabilities(lua, &config)?;

    configure_rust_analyzer(lua, &config)?;
    configure_pyright(lua, &config)?;
    configure_diagnostics(lua)?;
    register_attach_handler(lua)?;

    enable.call::<()>("rust_analyzer")?;
    enable.call::<()>("pyright")?;

    Ok(())
}

fn configure_rust_analyzer(lua: &Lua, config: &Table) -> oxi::Result<()> {
    let cargo = lua.create_table()?;

    cargo.set("features", "all")?;

    let check = lua.create_table()?;

    check.set("command", "clippy")?;

    let analyzer = lua.create_table()?;

    analyzer.set("cargo", cargo)?;
    analyzer.set("check", check)?;
    analyzer.set("checkOnSave", true)?;

    let settings = lua.create_table()?;

    settings.set("rust-analyzer", analyzer)?;

    let opts = lua.create_table()?;

    opts.set("settings", settings)?;

    config.call::<()>(("rust_analyzer", opts))?;

    Ok(())
}

fn configure_pyright(lua: &Lua, config: &Table) -> oxi::Result<()> {
    let analysis = lua.create_table()?;
    analysis.set("autoSearchPaths", true)?;
    analysis.set("useLibraryCodeForTypes", true)?;
    analysis.set("diagnosticMode", "workspace")?;
    analysis.set("typeCheckingMode", "basic")?;

    let python = lua.create_table()?;
    python.set("analysis", analysis)?;

    let settings = lua.create_table()?;
    settings.set("python", python)?;

    let opts = lua.create_table()?;
    opts.set("settings", settings)?;

    config.call::<()>(("pyright", opts))?;

    Ok(())
}

fn configure_diagnostics(lua: &Lua) -> oxi::Result<()> {
    let vim = bridge::vim(lua)?;

    let diagnostic: Table = vim.get("diagnostic")?;
    let config: Function = diagnostic.get("config")?;

    let virtual_text = lua.create_table()?;

    virtual_text.set("spacing", 2)?;
    virtual_text.set("prefix", "●")?;

    let float = lua.create_table()?;

    float.set("border", "rounded")?;
    float.set("source", "if_many")?;

    let opts = lua.create_table()?;

    opts.set("virtual_text", virtual_text)?;
    opts.set("virtual_lines", false)?;
    opts.set("signs", true)?;
    opts.set("underline", true)?;
    opts.set("severity_sort", true)?;
    opts.set("update_in_insert", false)?;
    opts.set("float", float)?;

    config.call::<()>(opts)?;

    Ok(())
}

fn buffer_map(
    lua: &Lua,
    bufnr: i32,
    mode: &str,
    lhs: &str,
    action: Function,
    desc: &str,
) -> mlua::Result<()> {
    let vim = bridge::vim(lua)?;

    let keymap: Table = vim.get("keymap")?;
    let set: Function = keymap.get("set")?;

    let opts = lua.create_table()?;

    opts.set("buffer", bufnr)?;
    opts.set("silent", true)?;
    opts.set("desc", desc)?;

    set.call::<()>((mode, lhs, action, opts))?;
    Ok(())
}

fn register_attach_handler(lua: &Lua) -> oxi::Result<()> {
    let vim = bridge::vim(lua)?;
    let api: Table = vim.get("api")?;

    let lsp: Table = vim.get("lsp")?;
    let get_client_by_id: Function = lsp.get("get_client_by_id")?;

    let create_group: Function = api.get("nvim_create_augroup")?;

    let group_opts = lua.create_table()?;
    group_opts.set("clear", true)?;

    let group_id: i32 = create_group.call(("AnxiousVimLsp", group_opts))?;

    let create_autocmd: Function = api.get("nvim_create_autocmd")?;

    let callback = lua.create_function(move |lua, event: Table| {
        let bufnr: i32 = event.get("buf")?;

        let data: Table = event.get("data")?;
        let client_id: i32 = data.get("client_id")?;

        let client: Option<Table> = get_client_by_id.call(client_id)?;

        let Some(client) = client else {
            return Ok(());
        };

        register_lsp_mappings(lua, bufnr, &client)?;
        register_format_on_save(lua, bufnr, &client)?;

        Ok(())
    })?;

    let opts = lua.create_table()?;

    opts.set("group", group_id)?;
    opts.set("desc", "Register buffer-local LSP mappings")?;
    opts.set("callback", callback)?;

    let _: i32 = create_autocmd.call(("LspAttach", opts))?;

    Ok(())
}

fn register_lsp_mappings(lua: &Lua, bufnr: i32, client: &Table) -> nvim_oxi::mlua::Result<()> {
    let vim = bridge::vim(lua)?;

    let lsp: Table = vim.get("lsp")?;
    let buf: Table = lsp.get("buf")?;

    let mappings = [
        (
            "gd",
            "definition",
            "textDocument/definition",
            "Go to definition",
        ),
        (
            "gD",
            "declaration",
            "textDocument/declaration",
            "Go to declaration",
        ),
        (
            "gi",
            "implementation",
            "textDocument/implementation",
            "Go to implementation",
        ),
        (
            "gr",
            "references",
            "textDocument/references",
            "Find references",
        ),
        ("K", "hover", "textDocument/hover", "Show documentation"),
        (
            "<leader>rn",
            "rename",
            "textDocument/rename",
            "Rename symbol",
        ),
        (
            "<leader>ca",
            "code_action",
            "textDocument/codeAction",
            "Code action",
        ),
        (
            "<leader>sh",
            "signature_help",
            "textDocument/signatureHelp",
            "Signature help",
        ),
        (
            "<leader>f",
            "format",
            "textDocument/formatting",
            "Format buffer",
        ),
    ];

    for (lhs, function, method, desc) in mappings {
        if !client.call_method::<bool>("supports_method", method)? {
            continue;
        }

        let action: Function = buf.get(function)?;

        buffer_map(lua, bufnr, "n", lhs, action, desc)?;
    }

    let diagnostic: Table = vim.get("diagnostic")?;

    let open_float: Function = diagnostic.get("open_float")?;

    buffer_map(
        lua,
        bufnr,
        "n",
        "<leader>d",
        open_float,
        "Show diagnostic details",
    )?;

    let format = lua.create_function(move |lua, ()| {
        let vim = bridge::vim(lua)?;

        let lsp: Table = vim.get("lsp")?;
        let buf: Table = lsp.get("buf")?;

        let format: Function = buf.get("format")?;

        let opts = lua.create_table()?;

        opts.set("bufnr", bufnr)?;
        opts.set("async", false)?;
        opts.set("timeout_ms", 3000)?;

        format.call::<()>(opts)?;

        Ok(())
    })?;

    buffer_map(
        lua,
        bufnr,
        "n",
        "<leader>fm",
        format,
        "Format current buffer",
    )?;

    Ok(())
}

const FORMAT_ON_SAVE_DESC: &str = "AnxiousVim format Rust buffers on save";

fn register_format_on_save(lua: &Lua, bufnr: i32, client: &Table) -> nvim_oxi::mlua::Result<()> {
    if !client.call_method::<bool>("supports_method", "textDocument/formatting")? {
        return Ok(());
    }

    let vim = bridge::vim(lua)?;
    let api: Table = vim.get("api")?;

    let get_autocmds: Function = api.get("nvim_get_autocmds")?;

    let query = lua.create_table()?;
    query.set("event", "BufWritePre")?;
    query.set("buffer", bufnr)?;

    let existing: Table = get_autocmds.call(query)?;

    for autocmd in existing.pairs::<i64, Table>() {
        let (_, autocmd) = autocmd?;

        let desc: Option<String> = autocmd.get("desc")?;

        if desc.as_deref() == Some(FORMAT_ON_SAVE_DESC) {
            return Ok(());
        }
    }

    let callback = lua.create_function(|lua, event: Table| {
        let bufnr: i32 = event.get("buf")?;

        let vim = bridge::vim(lua)?;
        let api: Table = vim.get("api")?;

        let get_option_value: Function = api.get("nvim_get_option_value")?;

        let option_opts = lua.create_table()?;
        option_opts.set("buf", bufnr)?;

        let filetype: String = get_option_value.call(("filetype", option_opts))?;

        if filetype != "rust" {
            return Ok(());
        }

        let lsp: Table = vim.get("lsp")?;
        let buf: Table = lsp.get("buf")?;

        let format: Function = buf.get("format")?;

        let opts = lua.create_table()?;

        opts.set("bufnr", bufnr)?;
        opts.set("async", false)?;
        opts.set("timeout_ms", 3000)?;

        format.call::<()>(opts)?;

        Ok(())
    })?;

    let create_autocmd: Function = api.get("nvim_create_autocmd")?;

    let opts = lua.create_table()?;

    opts.set("buffer", bufnr)?;
    opts.set("desc", FORMAT_ON_SAVE_DESC)?;
    opts.set("callback", callback)?;

    let _: i32 = create_autocmd.call(("BufWritePre", opts))?;

    Ok(())
}

fn configure_capabilities(lua: &Lua, config: &Table) -> oxi::Result<()> {
    let vim = bridge::vim(lua)?;
    let lsp: Table = vim.get("lsp")?;
    let protocol: Table = lsp.get("protocol")?;

    let make_capabilities: Function = protocol.get("make_client_capabilities")?;

    let base: Table = make_capabilities.call(())?;

    let cmp_lsp = bridge::require(lua, "cmp_nvim_lsp")?;

    let default_capabilities: Function = cmp_lsp.get("default_capabilities")?;

    let enhanced: Table = default_capabilities.call(())?;

    let merge: Function = vim.get("tbl_deep_extend")?;

    let capabilities: Table = merge.call(("force", base, enhanced))?;

    let opts = lua.create_table()?;

    opts.set("capabilities", capabilities)?;

    config.call::<()>(("*", opts))?;

    Ok(())
}
