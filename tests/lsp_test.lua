local function run()
    local bufnr = vim.api.nvim_get_current_buf()

    assert(
        vim.bo.filetype == "rust",
        "Expected a Rust test buffer"
    )

    local client

    local attached = vim.wait(30000, function()
        local clients = vim.lsp.get_clients({
            bufnr = bufnr,
            name = "rust_analyzer",
        })

        client = clients[1]

        return client ~= nil and client.initialized
    end, 100)

    assert(
        attached,
        "Rust Analyzer failed to attach within 30 seconds"
    )

    assert(
        client:supports_method("textDocument/hover"),
        "Rust Analyzer does not support hover"
    )

    assert(
        client:supports_method("textDocument/completion"),
        "Rust Analyzer does not support completion"
    )

    local mapping = vim.fn.maparg(
        "gd",
        "n",
        false,
        true
    )

    assert(
        mapping.buffer == 1,
        "Expected a buffer-local definition mapping"
    )

    local found_error = vim.wait(90000, function()
        local diagnostics = vim.diagnostic.get(
            bufnr,
            {
                severity = vim.diagnostic.severity.ERROR,
            }
        )

        for _, diagnostic in ipairs(diagnostics) do
            if diagnostic.lnum == 1 then
                return true
            end
        end

        return false
    end, 200)

    assert(
        found_error,
        "Expected a type error on line two"
    )

    local parser = vim.treesitter.get_parser(
        bufnr,
        "rust"
    )

    local trees = parser:parse()

    assert(
        #trees > 0,
        "Rust syntax tree was not produced"
    )

    assert(
        trees[1]:root():type() == "source_file",
        "Unexpected Rust syntax tree root"
    )
end

local ok, err = xpcall(run, debug.traceback)

if not ok then
    io.stderr:write(tostring(err) .. "\n")
    vim.cmd("cquit 1")
else
    print("LSP_TESTS_PASSED")
end
