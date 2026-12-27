-- Real Pyright behaviour tests: filetype, workspace root, server
-- initialisation, advertised capabilities, buffer-local mappings, hover,
-- definition, server completion candidates, and live diagnostics for
-- invalid source that clear when the source is corrected.
--
-- Run via scripts/test-language.sh. Requires the python-project fixture and
-- a provisioned pyright + node (scripts/provision-tools.sh).

local helper_root = assert(os.getenv("ANXIOUSVIM_TEST_ROOT"), "ANXIOUSVIM_TEST_ROOT not set")
local t = dofile(helper_root .. "/tests/test_helper.lua")
local h = dofile(helper_root .. "/tests/language/lang_helpers.lua")
t.setup("python-lsp")

local project = assert(os.getenv("LANG_PYTHON_PROJECT"), "LANG_PYTHON_PROJECT not set")
local main_py = project .. "/main.py"
local attach_timeout = tonumber(os.getenv("LANG_LSP_ATTACH_TIMEOUT") or "30000")
local diag_timeout = tonumber(os.getenv("LANG_LSP_DIAG_TIMEOUT") or "60000")

local original = vim.fn.readfile(main_py)

vim.cmd("edit " .. main_py)
local buf = vim.api.nvim_get_current_buf()

t.test("python buffer detects the python filetype", function()
    t.assertEquals(vim.bo[buf].filetype, "python", "filetype")
end)

local client = nil
t.test("pyright attaches and initializes", function()
    client = h.wait_for_client(buf, "pyright", attach_timeout)
    t.assertTrue(client ~= nil, "pyright failed to attach within " .. attach_timeout .. "ms")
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
        }) do
            t.assertTrue(client:supports_method(method), "missing capability: " .. method)
        end
    end)

    t.test("LSP mappings are buffer-local", function()
        local gd = vim.fn.maparg("gd", "n", false, true)
        t.assertEquals(gd.buffer, 1, "gd should be buffer-local")
        t.assertEquals(gd.desc, "Go to definition", "gd desc")
    end)

    -- `greet` in `message = greet("world")` starts at 0-based col 10.
    local CALL_LINE = 4
    local CALL_COL = 10

    t.test("hover returns the function signature", function()
        local text = h.hover_text(client, buf, CALL_LINE, CALL_COL)
        t.assertTrue(text:find("greet", 1, true) ~= nil, "hover should mention greet, got: " .. text)
        t.assertTrue(text:find("str", 1, true) ~= nil, "hover should mention str, got: " .. text)
    end)

    t.test("definition resolves to the greet declaration", function()
        local loc = h.definition_at(client, buf, CALL_LINE, CALL_COL)
        t.assertTrue(loc ~= nil, "no definition response")
        t.assertTrue(loc.uri:find("main%.py$") ~= nil, "unexpected definition uri: " .. tostring(loc.uri))
        t.assertEquals(loc.line, 0, "definition should land on the `def greet` line")
    end)

    t.test("completion suggests os.path members", function()
        vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "import os", "os." })
        local labels = h.completion_labels(client, buf, 1, 3)
        vim.api.nvim_buf_set_lines(buf, 0, -1, false, original)

        local found = false
        for _, label in ipairs(labels) do
            if label == "path" then
                found = true
            end
        end
        t.assertTrue(found, "expected an 'os.path' completion candidate, got: " .. vim.inspect(labels))
    end)

    t.test("diagnostics appear for invalid code and clear when fixed", function()
        vim.api.nvim_buf_set_lines(buf, CALL_LINE, CALL_LINE + 1, false, {
            'message: int = greet("world")',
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