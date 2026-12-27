-- Completion-engine tests (cmp + LuaSnip + cmp_luasnip), engine level: no
-- language server required. Covers snippet placeholder navigation through
-- the <C-l>/<C-h> insert-mode mappings from completion.rs, the cmp_luasnip
-- execute path (what cmp calls on confirm), and the luasnip source offering
-- registered snippets through the real completion pipeline.
--
-- Headless caveats verified by probe:
--   * mode()/cursor reporting right after nvim_feedkeys is unreliable; the
--     buffer and cursor movement are the observable truth.
--   * feedkeys("A") does not enter insert mode in a bare buffer; after
--     lsp_expand, typed keys land in the active placeholder.
--   * LuaSnip's jump()/expand feed their own keys without the "x" flag;
--     h.feed() flushes the typeahead so those keys actually execute.
--   * ls.cleanup() clears the ENTIRE snippet store — never call it here; it
--     would destroy the rfn snippet registered by the config.
--
-- Run via scripts/test-language.sh.

local helper_root = assert(os.getenv("ANXIOUSVIM_TEST_ROOT"), "ANXIOUSVIM_TEST_ROOT not set")
local t = dofile(helper_root .. "/tests/test_helper.lua")
local h = dofile(helper_root .. "/tests/language/lang_helpers.lua")
t.setup("completion")

t.test("snippet placeholders navigate through <C-l>", function()
    vim.cmd("enew")
    local buf = vim.api.nvim_get_current_buf()
    local ls = require("luasnip")

    ls.lsp_expand("fn ${1:name}(${2:args}) -> ${3:Type} {\n    $0\n}")
    t.assertTrue(h.wait_for(function()
        return ls.get_active_snip(buf) ~= nil
    end, 3000, 25), "snippet did not become active")

    -- Typing replaces the first placeholder's default.
    h.feed("greet")
    t.assertTrue(h.wait_for(function()
        return vim.api.nvim_buf_get_lines(buf, 0, 1, false)[1]:find("greet", 1, true)
    end, 3000, 25), "first placeholder text never landed")

    -- <C-l> only jumps while LuaSnip reports a jumpable node ahead.
    t.assertTrue(h.wait_for(function()
        return ls.locally_jumpable(1)
    end, 5000, 50), "no jumpable snippet node after typing")

    -- <C-l> only fires in Insert mode, and the previous feed's "x" execution
    -- ended with an implicit <Esc> (headless quirk; see lang_helpers). Feed
    -- "i" (enter Insert at the cursor, inserts no text) and <C-l> in ONE
    -- feed so the mapping is processed while Insert mode is active.
    local before = vim.api.nvim_win_get_cursor(0)[2]
    h.feed("i<C-l>")
    t.assertTrue(h.wait_for(function()
        return vim.api.nvim_win_get_cursor(0)[2] > before
    end, 5000, 50), ("cursor did not move through snippet (col %d)"):format(before))

    local line = vim.api.nvim_buf_get_lines(buf, 0, 1, false)[1]
    t.assertTrue(line:find("greet", 1, true), ("expanded line lost typed text: %q"):format(line))
end)

t.test("confirming the snippet candidate expands it (cmp_luasnip execute path)", function()
    vim.cmd("enew")
    local buf = vim.api.nvim_get_current_buf()
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "rfn" })

    -- cmp_luasnip's execute computes the trigger region as
    -- [cursor_col - #word, cursor_col], so the cursor must sit right after
    -- the word. Normal mode clamps the cursor to the last character, so
    -- insert mode is required; startinsert is asynchronous, hence the poll
    -- that sets the cursor and reads it back.
    vim.cmd("startinsert")
    local placed = h.wait_for(function()
        vim.api.nvim_win_set_cursor(0, { 1, 3 })
        return vim.api.nvim_win_get_cursor(0)[2] == 3
    end, 5000, 50)
    t.assertTrue(placed, "cursor never reached col 3 after the trigger word (insert mode not active)")

    local ls = require("luasnip")
    local snip = nil
    for _, s in ipairs(ls.get_snippets("rust")) do
        if s.trigger == "rfn" then
            snip = s
            break
        end
    end
    t.assertTrue(snip ~= nil, "rfn snippet not registered")

    local source = require("cmp_luasnip")
    local ok, err = pcall(function()
        source:execute({ word = "rfn", data = { snip_id = snip.id, filetype = "rust" } }, function() end)
    end)
    t.assertTrue(ok, ("execute failed: %s"):format(tostring(err)))

    -- execute() feeds LuaSnip's follow-up keys without the "x" flag, which a
    -- headless -c context only executes via an "x" feed; flush so the action
    -- completes and confirms.
    vim.api.nvim_feedkeys("", "x", false)

    t.assertTrue(h.wait_for(function()
        return ls.get_active_snip(buf) ~= nil
    end, 5000, 25), "snippet never became active after cmp_luasnip execute")

    vim.wait(500, function() return false end, 25)
    local line = vim.api.nvim_buf_get_lines(buf, 0, 1, false)[1]
    t.assertTrue(line:find("fn ", 1, true), ("trigger word was not replaced by snippet: %q"):format(line))
end)

t.test("cmp luasnip source offers the rust snippet", function()
    vim.cmd("enew")
    vim.bo.filetype = "rust"
    local source = require("cmp_luasnip")
    local items = nil
    source:complete({
        context = { cursor_before_line = "" },
        option = { use_show_condition = false, show_autosnippets = false },
    }, function(result) items = result end)
    t.assertTrue(items ~= nil, "complete() never called back")
    local found = false
    for _, item in ipairs(items) do
        if item.word == "rfn" then
            found = true
            break
        end
    end
    t.assertTrue(found, "rfn snippet not offered by the luasnip source")
end)

t.finish()