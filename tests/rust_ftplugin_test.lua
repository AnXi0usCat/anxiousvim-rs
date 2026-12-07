-- Integration test for after/ftplugin/rust.lua and the BufWritePost
-- autocmd registered by lua/anxiousvim/autocmds.lua.
--
-- Methodology:
--
-- 1. Neovim's built-in runtime ftplugin (ftplugin/rust.vim, shipped with
--    both v0.10.x and v0.11.x) applies a "recommended Rust style"
--    (shiftwidth=4, softtabstop=4, expandtab=true) unless
--    g:rust_recommended_style is set to 0. Those values coincide with
--    ours, so we disable the built-in style before opening any Rust
--    file; otherwise the test could not attribute the settings to our
--    ftplugin.
--
-- 2. Deliberately conflicting defaults are established *before* opening
--    the file: the global indent options are set to 8 spaces with
--    noexpandtab, and the target buffer (created with :enew) gets local
--    values of 2 spaces with expandtab off. The file is then opened with
--    :edit into that same buffer, so the local values survive until the
--    FileType event fires and our after/ftplugin/rust.lua runs.
--
--    With the built-in style disabled, conflicting globals and a
--    conflicting pre-existing local buffer state, the only possible
--    source of shiftwidth=4/tabstop=4/softtabstop=4/expandtab=true is
--    after/ftplugin/rust.lua. (If our ftplugin were ineffective, the
--    buffer would keep the 2-space local values.)
--
-- 3. The Rust file is opened with :edit from within this script instead
--    of being passed as Neovim's first argument, because the initial
--    buffer keeps local copies of the startup option defaults and would
--    not reflect global changes reliably. The file path is provided via
--    ANXIOUSVIM_TEST_RS_FILE (see scripts/test.sh, which creates the
--    sample inside the temp dir).

local helper_root = vim.env.ANXIOUSVIM_TEST_ROOT
if not helper_root then
    error("ANXIOUSVIM_TEST_ROOT is not set; run this suite via scripts/test.sh")
end
local t = dofile(helper_root .. "/tests/test_helper.lua")

t.setup("rust-ftplugin")

local rs_file = vim.env.ANXIOUSVIM_TEST_RS_FILE
if not rs_file then
    error("ANXIOUSVIM_TEST_RS_FILE is not set; run this suite via scripts/test.sh")
end

-- Disable the built-in runtime ftplugin's recommended Rust style.
vim.g.rust_recommended_style = 0

-- Conflicting global defaults: 8 spaces, no expandtab.
vim.cmd("setglobal shiftwidth=8 tabstop=8 softtabstop=8 noexpandtab")

-- Target buffer with conflicting local defaults: 2 spaces, no expandtab.
vim.cmd("enew")
vim.bo.shiftwidth = 2
vim.bo.tabstop = 2
vim.bo.softtabstop = 2
vim.bo.expandtab = false

-- Open the Rust file into that buffer; FileType fires here and our
-- after/ftplugin/rust.lua applies its buffer-local settings.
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

t.test("our ftplugin overrides the conflicting global and local defaults", function()
    -- Globals are 8/noexpandtab, the built-in recommended style is
    -- disabled, and the buffer started with local 2-space values, so
    -- these assertions can only pass if after/ftplugin/rust.lua ran.
    t.assertEquals(vim.bo.shiftwidth, 4, "buffer-local shiftwidth")
    t.assertEquals(vim.bo.tabstop, 4, "buffer-local tabstop")
    t.assertEquals(vim.bo.softtabstop, 4, "buffer-local softtabstop")
    t.assertEquals(vim.bo.expandtab, true, "buffer-local expandtab")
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