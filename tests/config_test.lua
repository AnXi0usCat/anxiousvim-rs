-- Integration tests for the core configuration
-- (init.lua + lua/anxiousvim/options.lua, keymaps.lua, autocmds.lua,
-- plugin/commands.lua, after/plugin/startup.lua).
--
-- This instance is started headless with the repository loaded as the
-- Neovim config app; see scripts/test.sh for the isolation setup.

local helper_root = vim.env.ANXIOUSVIM_TEST_ROOT
if not helper_root then
    error("ANXIOUSVIM_TEST_ROOT is not set; run this suite via scripts/test.sh")
end
local t = dofile(helper_root .. "/tests/test_helper.lua")

t.setup("config")

t.test("configuration loads successfully", function()
    -- init.lua sets these; if init.lua or any require() had failed,
    -- they would be missing.
    t.assertEquals(vim.g.mapleader, " ", "vim.g.mapleader")
    t.assertEquals(vim.g.maplocalleader, " ", "vim.g.maplocalleader")
end)

t.test("repository lua modules are discoverable on the runtime path", function()
    t.assertTrue(package.loaded["anxiousvim.options"] ~= nil, "anxiousvim.options was not loaded")
    t.assertTrue(package.loaded["anxiousvim.keymaps"] ~= nil, "anxiousvim.keymaps was not loaded")
    t.assertTrue(package.loaded["anxiousvim.autocmds"] ~= nil, "anxiousvim.autocmds was not loaded")
end)

t.test("absolute and relative line numbers are enabled", function()
    t.assertEquals(vim.opt.number:get(), true, "vim.opt.number")
    t.assertEquals(vim.opt.relativenumber:get(), true, "vim.opt.relativenumber")
end)

t.test("default indentation width is four spaces", function()
    t.assertEquals(vim.opt.shiftwidth:get(), 4, "shiftwidth")
    t.assertEquals(vim.opt.tabstop:get(), 4, "tabstop")
    t.assertEquals(vim.opt.softtabstop:get(), 4, "softtabstop")
    t.assertEquals(vim.opt.expandtab:get(), true, "expandtab")
end)

t.test("the expected save mapping exists", function()
    local map = vim.fn.maparg("<Leader>w", "n", false, true)
    t.assertTrue(not vim.tbl_isempty(map), "<Leader>w is not mapped")
    t.assertTrue(
        map.rhs:find("write", 1, true) ~= nil,
        "mapping does not write the buffer: " .. vim.inspect(map.rhs)
    )
    t.assertEquals(map.desc, "Save current buffer", "mapping description")
end)

t.test("the EditorInfo command exists", function()
    t.assertEquals(vim.fn.exists(":EditorInfo"), 2, ":EditorInfo")
end)

t.test("the AnxiousVimCore autocommand group exists", function()
    local autocmds = vim.api.nvim_get_autocmds({ group = "AnxiousVimCore" })
    t.assertTrue(#autocmds >= 2, "expected at least 2 autocmds in group, got " .. #autocmds)
    local events = {}
    for _, autocmd in ipairs(autocmds) do
        events[autocmd.event] = true
    end
    t.assertTrue(events.BufWritePost, "BufWritePost autocmd is missing")
    t.assertTrue(events.VimEnter, "VimEnter autocmd is missing")
end)

t.test("the late startup script sets its expected global variable", function()
    t.assertEquals(vim.g.anxiousvim_after_loaded, true, "vim.g.anxiousvim_after_loaded")
end)

t.test("inherited environment cannot inject configuration", function()
    -- scripts/test.sh unsets VIMINIT/EXINIT and repoints the XDG
    -- *_DIRS at empty temp dirs; verify nothing leaked through.
    t.assertEquals(vim.env.VIMINIT, nil, "VIMINIT should be unset")
    t.assertEquals(vim.env.EXINIT, nil, "EXINIT should be unset")
    t.assertTrue(
        vim.env.XDG_CONFIG_DIRS:find("empty-xdg-config", 1, true) ~= nil,
        "XDG_CONFIG_DIRS was not repointed: " .. vim.inspect(vim.env.XDG_CONFIG_DIRS)
    )
    t.assertTrue(
        vim.env.XDG_DATA_DIRS:find("empty-xdg-data", 1, true) ~= nil,
        "XDG_DATA_DIRS was not repointed: " .. vim.inspect(vim.env.XDG_DATA_DIRS)
    )
    -- If an inherited VIMINIT had run, it would have set this variable.
    t.assertEquals(vim.g.viminit_leak, nil, "a VIMINIT-injected global was found")
end)

t.finish()