-- Integration tests for the native Rust module (anxiousvim_native).
--
-- The module is built by scripts/build.sh and loaded from
-- lua/anxiousvim/options.lua via require("anxiousvim_native"). This suite
-- verifies, behaviourally:
--   - the module loads and sets its initialisation marker,
--   - the editor options it sets retain their Chapter 1 values,
--   - the Rust commands (HelloRust, RustCount, RustCountReset, BufferGoat,
--     RustInfo) exist and behave as intended (including persistent
--     Rust-side state),
--   - the native key mappings (<Leader>rh, <Leader>ri) exist and, when
--     fed as typeahead, execute their intended operations,
--   - closing the RustInfo float cleans up its scratch buffer,
--   - the Lua-based configuration still works alongside the module.
--
-- Run via scripts/test.sh (isolated XDG environment required).

local helper_root = vim.env.ANXIOUSVIM_TEST_ROOT
if not helper_root then
    error("ANXIOUSVIM_TEST_ROOT is not set; run this suite via scripts/test.sh")
end
local t = dofile(helper_root .. "/tests/test_helper.lua")

t.setup("native")

-- Run fn with the message history cleared, then return the messages it
-- produced as a single whitespace-normalised string. The native module
-- prints through the Neovim message area, so this is how its output is
-- observed.
local function capture_messages(fn)
    vim.cmd("messages clear")
    fn()
    local raw = vim.fn.execute("messages")
    return (raw:gsub("%s+", " ")):gsub("^%s+", "")
end

-- Execute keys as if typed in normal mode, with mappings processed
-- synchronously (works in headless mode; verified experimentally).
local function feed_normal(keys)
    vim.api.nvim_feedkeys(keys, "xt", false)
end

t.test("the native module loads and sets its initialisation marker", function()
    t.assertEquals(
        vim.g.anxiousvim_native_loaded, true,
        "vim.g.anxiousvim_native_loaded"
    )
    t.assertTrue(
        package.loaded["anxiousvim_native"] ~= nil,
        "anxiousvim_native was not require()d"
    )
end)

t.test("editor options retain their Chapter 1 values", function()
    -- Values established by the Chapter 1 Lua configuration; the native
    -- module (src/options.rs) must reproduce all of them.
    local expectations = {
        -- window appearance
        { "number", true },
        { "relativenumber", true },
        { "cursorline", true },
        { "wrap", false },
        -- indentation defaults
        { "tabstop", 4 },
        { "softtabstop", 4 },
        { "shiftwidth", 4 },
        { "expandtab", true },
        { "smartindent", true },
        -- search
        { "ignorecase", true },
        { "smartcase", true },
        -- interface
        { "termguicolors", true },
        { "signcolumn", "yes" },
        { "scrolloff", 8 },
        -- persistent undo
        { "undofile", true },
        -- timing
        { "updatetime", 250 },
        { "timeoutlen", 400 },
    }
    for _, case in ipairs(expectations) do
        local name, expected = case[1], case[2]
        t.assertEquals(vim.opt[name]:get(), expected, "vim.opt." .. name)
    end
end)

t.test("the Rust commands are registered", function()
    t.assertEquals(vim.fn.exists(":HelloRust"), 2, ":HelloRust")
    t.assertEquals(vim.fn.exists(":RustCount"), 2, ":RustCount")
    t.assertEquals(vim.fn.exists(":BufferGoat"), 2, ":BufferGoat")
    t.assertEquals(vim.fn.exists(":RustInfo"), 2, ":RustInfo")
end)

t.test("HelloRust prints its greeting", function()
    local messages = capture_messages(function() vim.cmd("HelloRust") end)
    t.assertTrue(
        messages:find("Hello from Rust!", 1, true) ~= nil,
        "expected greeting in messages, got: " .. messages
    )
end)

t.test("RustCount retains its state across invocations", function()
    -- The counter lives in Rust-side state (an Rc captured by the command
    -- closure). Two invocations in the same editor session must report 1
    -- and then 2; a stateless or re-created closure would print 1 twice.
    local first = capture_messages(function() vim.cmd("RustCount") end)
    t.assertTrue(
        first:find("Counter: 1", 1, true) ~= nil,
        "expected 'Counter: 1', got: " .. first
    )
    local second = capture_messages(function() vim.cmd("RustCount") end)
    t.assertTrue(
        second:find("Counter: 2", 1, true) ~= nil,
        "state was not retained: expected 'Counter: 2', got: " .. second
    )
end)

t.test("RustCountReset resets the counter and is safe to call repeatedly", function()
    t.assertEquals(vim.fn.exists(":RustCountReset"), 2, ":RustCountReset")

    -- The previous test left the counter at 2. Resetting must make the
    -- next RustCount report 1 again; the reset command itself stays
    -- silent.
    local reset = capture_messages(function() vim.cmd("RustCountReset") end)
    t.assertTrue(
        reset:find("Counter:", 1, true) == nil,
        "RustCountReset should not print a counter, got: " .. reset
    )

    local after_reset = capture_messages(function() vim.cmd("RustCount") end)
    t.assertTrue(
        after_reset:find("Counter: 1", 1, true) ~= nil,
        "expected 'Counter: 1' after reset, got: " .. after_reset
    )

    -- Repeated resets must remain safe: the shared Rc<Cell> simply goes
    -- back to zero, however often that happens.
    vim.cmd("RustCountReset")
    vim.cmd("RustCountReset")
    local after_repeats = capture_messages(function() vim.cmd("RustCount") end)
    t.assertTrue(
        after_repeats:find("Counter: 1", 1, true) ~= nil,
        "expected 'Counter: 1' after repeated resets, got: " .. after_repeats
    )
end)

t.test("the native <Leader>rh mapping exists and executes HelloRust", function()
    local map = vim.fn.maparg("<Leader>rh", "n", false, true)
    t.assertTrue(not vim.tbl_isempty(map), "<Leader>rh is not mapped")
    t.assertTrue(
        type(map.rhs) == "string" and map.rhs:find("HelloRust", 1, true) ~= nil,
        "<Leader>rh does not invoke :HelloRust: " .. vim.inspect(map.rhs)
    )

    feed_normal(" rh")
    local messages = vim.fn.execute("messages")
    t.assertTrue(
        messages:find("Hello from Rust!", 1, true) ~= nil,
        "feeding <Leader>rh did not produce the greeting: " .. messages
    )
end)

t.test("the native <Leader>ri mapping exists and inspects editor handles", function()
    local map = vim.fn.maparg("<Leader>ri", "n", false, true)
    t.assertTrue(not vim.tbl_isempty(map), "<Leader>ri is not mapped")
    t.assertEquals(
        type(map.callback), "function",
        "<Leader>ri should be backed by a native callback"
    )

    vim.cmd("messages clear")
    feed_normal(" ri")
    local messages = vim.fn.execute("messages")
    t.assertTrue(
        messages:match("Buffer: %d+, Window: %d+") ~= nil,
        "<Leader>ri did not print buffer/window handles: " .. messages
    )
end)

t.test("BufferGoat reports the details of a temporary file", function()
    local path = vim.fn.tempname() .. ".txt"
    local file = io.open(path, "w")
    t.assertTrue(file ~= nil, "could not create temporary file " .. path)
    if not file then return end
    file:close()

    vim.cmd("edit " .. vim.fn.fnameescape(path))
    vim.api.nvim_buf_set_lines(0, 0, -1, false, { "alpha", "beta", "gamma" })

    local bufnr = vim.api.nvim_get_current_buf()
    local messages = capture_messages(function() vim.cmd("BufferGoat") end)

    t.assertTrue(
        messages:find("Buffer " .. bufnr .. " | ", 1, true) ~= nil,
        "expected buffer handle in output, got: " .. messages
    )
    t.assertTrue(
        messages:find(path .. " | 3 lines", 1, true) ~= nil,
        "expected path and line count in output, got: " .. messages
    )

    vim.cmd("bwipeout! " .. bufnr)
end)

t.test("RustInfo opens a floating window with the expected content", function()
    local old_window = vim.api.nvim_get_current_win()

    vim.cmd("RustInfo")

    local new_window = vim.api.nvim_get_current_win()
    t.assertTrue(
        new_window ~= old_window,
        "RustInfo did not open a new window"
    )

    local config = vim.api.nvim_win_get_config(new_window)
    t.assertEquals(config.relative, "editor", "window is not editor-relative")

    local buf = vim.api.nvim_get_current_buf()
    local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
    local content = table.concat(lines, "\n")
    for _, expected in ipairs({
        "AnxiousVim native module",
        "Backend: nvim-oxi",
        "Run :close to close this window.",
    }) do
        t.assertTrue(
            content:find(expected, 1, true) ~= nil,
            ("window content is missing %q; got:\n%s"):format(expected, content)
        )
    end

    -- Clean up for the following tests (the dedicated cleanup test below
    -- re-opens the window).
    vim.cmd("close")
end)

t.test("closing the RustInfo window wipes its scratch buffer", function()
    vim.cmd("RustInfo")
    local buf = vim.api.nvim_get_current_buf()
    t.assertTrue(
        vim.api.nvim_buf_is_valid(buf),
        "scratch buffer should exist while the window is open"
    )
    t.assertEquals(vim.bo[buf].bufhidden, "wipe", "scratch buffer is not wipe-on-close")

    vim.cmd("close")
    t.assertTrue(
        not vim.api.nvim_buf_is_valid(buf),
        "scratch buffer was not cleaned up after :close"
    )
end)

t.test("the Lua-based configuration remains operational", function()
    -- The native module must coexist with the Chapter 1 Lua config.
    t.assertEquals(vim.g.mapleader, " ", "vim.g.mapleader")
    t.assertTrue(
        package.loaded["anxiousvim_native"] ~= nil,
        "Native module was not loaded"
    )

    local map = vim.fn.maparg("<Leader>w", "n", false, true)
    t.assertTrue(not vim.tbl_isempty(map), "<Leader>w (Lua) is not mapped")

    t.assertEquals(vim.fn.exists(":EditorInfo"), 2, ":EditorInfo (Lua)")

    local autocmds = vim.api.nvim_get_autocmds({ group = "AnxiousVimCore" })
    t.assertTrue(#autocmds >= 1, "AnxiousVimCore group is missing autocmds")

    t.assertEquals(vim.g.anxiousvim_after_loaded, true, "after/plugin/startup.lua")
end)

t.test("core mode skips plugin setup", function()
    t.assertEquals(vim.env.ANXIOUSVIM_CORE_ONLY, "1", "runner mode")
    t.assertEquals(vim.g.anxiousvim_native_loaded, true, "core completed")
    t.assertTrue(vim.g.anxiousvim_plugins_configured ~= true, "plugins ran")
    t.assertTrue(package.loaded["lazy"] == nil, "lazy loaded in core mode")
end)

t.finish()
