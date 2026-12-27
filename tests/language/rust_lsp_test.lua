-- Real rust-analyzer behaviour tests: filetype, workspace root, server
-- initialisation, advertised capabilities, buffer-local mappings, hover,
-- definition, server completion candidates, and live diagnostics for
-- invalid source that clear when the source is corrected.
--
-- Run via scripts/test-language.sh. Requires the rust-project fixture and a
-- provisioned rust-analyzer (scripts/provision-tools.sh).

local helper_root = assert(os.getenv("ANXIOUSVIM_TEST_ROOT"), "ANXIOUSVIM_TEST_ROOT not set")
local t = dofile(helper_root .. "/tests/test_helper.lua")
local h = dofile(helper_root .. "/tests/language/lang_helpers.lua")
t.setup("rust-lsp")

local project = assert(os.getenv("LANG_RUST_PROJECT"), "LANG_RUST_PROJECT not set")
local main_rs = project .. "/src/main.rs"
local attach_timeout = tonumber(os.getenv("LANG_LSP_ATTACH_TIMEOUT") or "30000")
local diag_timeout = tonumber(os.getenv("LANG_LSP_DIAG_TIMEOUT") or "60000")

local original = vim.fn.readfile(main_rs)

vim.cmd("edit " .. main_rs)
local buf = vim.api.nvim_get_current_buf()

t.test("rust buffer detects the rust filetype", function()
    t.assertEquals(vim.bo[buf].filetype, "rust", "filetype")
end)

local client = nil
t.test("rust-analyzer attaches and initializes", function()
    client = h.wait_for_client(buf, "rust_analyzer", attach_timeout)
    t.assertTrue(client ~= nil, "rust-analyzer failed to attach within " .. attach_timeout .. "ms")
    t.assertTrue(client.initialized, "client never reported initialized")
end)

if client then
    t.test("workspace root is the fixture project", function()
        local root = vim.uv.fs_realpath(client.root_dir) or client.root_dir
        local expected = vim.uv.fs_realpath(project) or project
        t.assertEquals(root, expected, "root_dir")
    end)

    t.test("server advertises the capabilities we rely on", function()
        for _, method in ipairs({
            "textDocument/definition",
            "textDocument/hover",
            "textDocument/completion",
            "textDocument/formatting",
        }) do
            t.assertTrue(client:supports_method(method), "missing capability: " .. method)
        end
    end)

    t.test("LSP mappings are buffer-local", function()
        local gd = vim.fn.maparg("gd", "n", false, true)
        t.assertEquals(gd.buffer, 1, "gd should be buffer-local")
        t.assertEquals(gd.desc, "Go to definition", "gd desc")

        local k = vim.fn.maparg("K", "n", false, true)
        t.assertEquals(k.buffer, 1, "K should be buffer-local")

        -- A non-LSP buffer must NOT carry the LSP mappings.
        vim.cmd("enew")
        local other = vim.api.nvim_get_current_buf()
        local leaked = vim.fn.maparg("gd", "n", false, true)
        t.assertTrue(leaked.buffer ~= 1, "gd leaked into another buffer")
        vim.cmd("buffer " .. buf)
        t.assertEquals(vim.api.nvim_get_current_buf(), buf, "returned to the fixture buffer")
    end)

    -- `helper` in `    let doubled = helper(21);` starts at 0-based col 18.
    local CALL_LINE = 5
    local CALL_COL = 18

    t.test("hover returns the function signature", function()
        local text = h.hover_text(client, buf, CALL_LINE, CALL_COL)
        t.assertTrue(text:find("helper", 1, true) ~= nil, "hover should mention helper, got: " .. text)
        t.assertTrue(text:find("i32", 1, true) ~= nil, "hover should mention i32, got: " .. text)
    end)

    t.test("definition resolves to the helper declaration", function()
        local loc = h.definition_at(client, buf, CALL_LINE, CALL_COL)
        t.assertTrue(loc ~= nil, "no definition response")
        t.assertTrue(loc.uri:find("main%.rs$") ~= nil, "unexpected definition uri: " .. tostring(loc.uri))
        t.assertEquals(loc.line, 0, "definition should land on the `fn helper` line")
    end)

    t.test("completion suggests the in-scope function", function()
        vim.api.nvim_buf_set_lines(buf, CALL_LINE, CALL_LINE + 1, false, { "    let _ = hel;" })
        local labels = h.completion_labels(client, buf, CALL_LINE, 15)
        vim.api.nvim_buf_set_lines(buf, CALL_LINE, CALL_LINE + 1, false, { original[CALL_LINE + 1] })

        local found = false
        for _, label in ipairs(labels) do
            if label:sub(1, 6) == "helper" then
                found = true
            end
        end
        t.assertTrue(found, "expected a 'helper' completion candidate, got: " .. vim.inspect(labels))
    end)

    t.test("diagnostics appear for invalid code and clear when fixed", function()
        vim.api.nvim_buf_set_lines(buf, CALL_LINE, CALL_LINE + 1, false, {
            '    let doubled = helper("nope");',
        })

        local appeared = h.wait_for(function()
            return #h.errors_at(buf, CALL_LINE) > 0
        end, diag_timeout)
        t.assertTrue(appeared, "expected an error diagnostic after the invalid edit")

        vim.api.nvim_buf_set_lines(buf, CALL_LINE, CALL_LINE + 1, false, { original[CALL_LINE + 1] })

        local cleared = h.wait_for(function()
            return #h.errors_at(buf) == 0
        end, diag_timeout)
        t.assertTrue(cleared, "expected diagnostics to clear after restoring valid code")
    end)
end

t.finish()