-- Integration test for after/ftplugin/rust.lua and the BufWritePost
-- autocmd registered by lua/anxiousvim/autocmds.lua.
--
-- Methodology note: the Rust file is opened with :edit from within this
-- script instead of being passed as Neovim's first argument. Buffers
-- created after startup initialise their options from the global values
-- and keep explicit buffer-local values independently, which lets us
-- prove the ftplugin values are buffer-local: we override the globals
-- with :setglobal (global scope only) and the buffer must keep the
-- ftplugin settings. (The initial buffer behaves differently: it keeps
-- local copies of the startup defaults, so it cannot be used to
-- distinguish "local value" from "inherited global".)
--
-- The file path is provided via ANXIOUSVIM_TEST_RS_FILE (see
-- scripts/test.sh, which creates the sample inside the temp dir).

local t = require("tests.test_helper")

t.setup("rust-ftplugin")

local rs_file = vim.env.ANXIOUSVIM_TEST_RS_FILE
if not rs_file then
    error("ANXIOUSVIM_TEST_RS_FILE is not set; run this suite via scripts/test.sh")
end

vim.cmd("edit " .. vim.fn.fnameescape(rs_file))

t.test("the opened buffer is detected as filetype rust", function()
    t.assertEquals(vim.bo.filetype, "rust", "filetype")
end)

t.test("after/ftplugin/rust.lua was sourced", function()
    local scriptnames = vim.fn.execute("scriptnames")
    t.assertTrue(
        scriptnames:find("after/ftplugin/rust%.lua") ~= nil,
        "after/ftplugin/rust.lua does not appear in :scriptnames"
    )
end)

t.test("the rust buffer receives four-space indentation settings", function()
    -- Override the globals (global scope only). The buffer-local values
    -- set by after/ftplugin/rust.lua must survive.
    vim.cmd("setglobal shiftwidth=8 tabstop=8 softtabstop=8 noexpandtab")

    t.assertEquals(vim.bo.shiftwidth, 4, "buffer-local shiftwidth")
    t.assertEquals(vim.bo.tabstop, 4, "buffer-local tabstop")
    t.assertEquals(vim.bo.softtabstop, 4, "buffer-local softtabstop")
    t.assertEquals(vim.bo.expandtab, true, "buffer-local expandtab")

    -- Restore the globals so the following test runs in a consistent state.
    vim.cmd("setglobal shiftwidth=4 tabstop=4 softtabstop=4 expandtab")
end)

t.test("saving triggers the AnxiousVimCore BufWritePost autocmd", function()
    vim.cmd("write")
    local messages = vim.fn.execute("messages")
    t.assertTrue(
        messages:find("Saved:", 1, true) ~= nil,
        "no 'Saved:' message after :write, messages were: " .. messages
    )
end)

t.finish()