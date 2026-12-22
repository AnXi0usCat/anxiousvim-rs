-- Integration tests for the plugin subsystem.
--
-- Run via scripts/test-plugins.sh, which starts this suite in a fully
-- isolated environment: a disposable copy of the configuration and a
-- throwaway XDG tree, with plugins restored from lazy-lock.json (no
-- silent upgrades). Everything asserted here is real behaviour, observed
-- through the editor:
--   - the plugin phase completed (initialisation markers),
--   - every locked plugin is checked out at its locked revision,
--   - rose-pine is the active colorscheme,
--   - telescope actually discovers files (picker renders the entries),
--   - the neo-tree explorer renders a directory listing,
--   - bufferline is initialised (its highlight group exists),
--   - toggleterm creates a real terminal buffer,
--   - undotree opens its UI buffer,
--   - the native Rust commands still work alongside the plugins,
--   - the plugin key mappings are registered with their descriptions.
--
-- The async plugins (telescope, neo-tree) are driven through their public
-- APIs and observed with vim.wait() polling, the same way a user would.

local helper_root = vim.env.ANXIOUSVIM_TEST_ROOT
if not helper_root then
    error("ANXIOUSVIM_TEST_ROOT is not set; run this suite via scripts/test-plugins.sh")
end
local t = dofile(helper_root .. "/tests/test_helper.lua")

t.setup("plugins")

-- Run fn with the message history cleared, then return the messages it
-- produced as a single whitespace-normalised string (same approach as
-- native_test.lua; the Rust commands print through the message area).
local function capture_messages(fn)
    vim.cmd("messages clear")
    fn()
    local raw = vim.fn.execute("messages")
    return (raw:gsub("%s+", " ")):gsub("^%s+", "")
end

-- Collect one line per buffer containing any of the given plain-text
-- needles; returns a name -> needle presence map plus the buffer handles.
local function scan_buffers()
    local hits, bufs = {}, {}
    for _, b in ipairs(vim.api.nvim_list_bufs()) do
        if vim.api.nvim_buf_is_valid(b) then
            local ok, lines = pcall(vim.api.nvim_buf_get_lines, b, 0, -1, false)
            if ok then
                for _, l in ipairs(lines) do
                    for _, needle in ipairs({ "alpha.txt", "beta.rs", "gamma.md", ".hidden.txt" }) do
                        if l:find(needle, 1, true) then
                            hits[needle] = true
                            bufs[needle] = b
                        end
                    end
                end
            end
        end
    end
    return hits, bufs
end

t.test("the plugin phase completed", function()
    t.assertEquals(
        vim.g.anxiousvim_native_loaded, true,
        "vim.g.anxiousvim_native_loaded"
    )
    t.assertEquals(
        vim.g.anxiousvim_plugins_configured, true,
        "vim.g.anxiousvim_plugins_configured"
    )
end)

t.test("every locked plugin is checked out at its locked revision", function()
    -- The lockfile lives next to init.lua in the (disposable) config copy.
    local lock_path = vim.fn.stdpath("config") .. "/lazy-lock.json"
    local file = io.open(lock_path, "r")
    t.assertTrue(file ~= nil, "lazy-lock.json not found at " .. lock_path)
    if not file then
        return
    end
    local content = file:read("*a")
    file:close()

    local lock = vim.json.decode(content)
    t.assertTrue(type(lock) == "table", "lazy-lock.json did not decode to a table")

    -- Sanity: the lockfile must cover the manager's plugin set.
    local required = {
        "lazy.nvim", "rose-pine", "telescope.nvim", "neo-tree.nvim",
        "bufferline.nvim", "toggleterm.nvim", "undotree",
        "plenary.nvim", "nvim-web-devicons", "nui.nvim",
    }
    for _, name in ipairs(required) do
        t.assertTrue(lock[name] ~= nil, "lazy-lock.json is missing entry: " .. name)
    end

    local lazy_dir = vim.fn.stdpath("data") .. "/lazy"

    for name, entry in pairs(lock) do
        local dir = lazy_dir .. "/" .. name
        local stat = vim.uv.fs_stat(dir)
        t.assertTrue(stat ~= nil and stat.type == "directory",
            ("plugin directory missing: %s"):format(dir))

        -- The checkout must sit exactly on the locked commit: no silent
        -- upgrades, no drift. git is invoked as a list to avoid shell
        -- quoting issues with paths.
        local head = vim.fn.system({ "git", "-C", dir, "rev-parse", "HEAD" })
        t.assertEquals(head:gsub("%s+$", ""), entry.commit,
            ("revision mismatch for %s"):format(name))
    end
end)

t.test("rose-pine is the active colorscheme", function()
    t.assertEquals(vim.g.colors_name, "rose-pine", "vim.g.colors_name")
end)

t.test("telescope discovers files in a directory", function()
    local tmp = vim.fn.tempname()
    vim.fn.mkdir(tmp, "p")
    for _, name in ipairs({ "alpha.txt", "beta.rs", "gamma.md" }) do
        vim.fn.writefile({ "x" }, tmp .. "/" .. name)
    end
    -- Hidden file: telescope must not list it by default (hidden = false).
    vim.fn.writefile({ "y" }, tmp .. "/.hidden.txt")

    -- Drive the real picker; entries arrive asynchronously through a
    -- one-shot job, so poll the buffers until the results render.
    require("telescope.builtin").find_files({ cwd = tmp })

    local hits = {}
    local rendered = vim.wait(20000, function()
        hits = scan_buffers()
        return hits["alpha.txt"] and hits["beta.rs"] and hits["gamma.md"]
    end, 200)

    t.assertTrue(rendered,
        "telescope picker never rendered the discovered files (got: "
            .. vim.inspect(hits) .. ")")
    t.assertTrue(hits["alpha.txt"] ~= nil, "alpha.txt missing from results")
    t.assertTrue(hits["beta.rs"] ~= nil, "beta.rs missing from results")
    t.assertTrue(hits["gamma.md"] ~= nil, "gamma.md missing from results")

    -- Hidden-file exclusion only holds for the ripgrep backend; the find
    -- fallback lists dotfiles by design, so the assertion is backend-aware.
    if vim.fn.executable("rg") == 1 then
        t.assertEquals(hits[".hidden.txt"], nil,
            ".hidden.txt must not be listed (hidden = false)")
    end

    -- Close the picker windows so later tests start from a clean state.
    for _, w in ipairs(vim.api.nvim_list_wins()) do
        pcall(vim.api.nvim_win_close, w, true)
    end
end)

t.test("the neo-tree explorer renders a directory listing", function()
    local tmp = vim.fn.tempname()
    vim.fn.mkdir(tmp, "p")
    vim.fn.writefile({ "x" }, tmp .. "/inside.txt")

    require("neo-tree.command").execute({ action = "show", dir = tmp, toggle = false })

    local found = vim.wait(15000, function()
        for _, b in ipairs(vim.api.nvim_list_bufs()) do
            if vim.api.nvim_buf_is_valid(b) and vim.bo[b].filetype == "neo-tree" then
                local lines = vim.api.nvim_buf_get_lines(b, 0, -1, false)
                for _, l in ipairs(lines) do
                    if l:find("inside.txt", 1, true) then
                        return true
                    end
                end
            end
        end
        return false
    end, 200)

    t.assertTrue(found, "neo-tree never rendered inside.txt in its explorer buffer")
end)

t.test("bufferline is initialised", function()
    -- bufferline v4 defines its highlight groups during setup; if setup
    -- never ran (or failed), these groups do not exist.
    t.assertEquals(vim.fn.hlexists("BufferLineFill"), 1, "BufferLineFill highlight")
    t.assertEquals(vim.fn.hlexists("BufferLineTab"), 1, "BufferLineTab highlight")
end)

t.test("toggleterm creates a real terminal buffer", function()
    local term = require("toggleterm.terminal").Terminal:new({
        id = 1337,
        direction = "float",
    })
    term:open()

    local found = vim.wait(10000, function()
        for _, b in ipairs(vim.api.nvim_list_bufs()) do
            if vim.api.nvim_buf_is_valid(b) and vim.bo[b].buftype == "terminal" then
                return true
            end
        end
        return false
    end, 100)

    t.assertTrue(found, "no terminal buffer exists after Terminal:open()")

    pcall(function() term:close() end)
end)

t.test("undotree opens its UI buffer", function()
    vim.cmd("UndotreeToggle")

    local found = false
    for _, b in ipairs(vim.api.nvim_list_bufs()) do
        if vim.api.nvim_buf_is_valid(b) and vim.bo[b].filetype == "undotree" then
            found = true
        end
    end

    t.assertTrue(found, "no buffer with filetype 'undotree' after UndotreeToggle")

    -- Close it again to leave a clean state.
    vim.cmd("UndotreeToggle")
end)

t.test("native Rust commands still work alongside the plugins", function()
    local greeting = capture_messages(function() vim.cmd("HelloRust") end)
    t.assertTrue(greeting:find("Hello from Rust!", 1, true),
        "HelloRust output missing (got: " .. greeting .. ")")

    local first = capture_messages(function() vim.cmd("RustCount") end)
    t.assertTrue(first:find("Counter: 1", 1, true),
        "first RustCount output wrong (got: " .. first .. ")")

    local second = capture_messages(function() vim.cmd("RustCount") end)
    t.assertTrue(second:find("Counter: 2", 1, true),
        "second RustCount output wrong (got: " .. second .. ")")
end)

t.test("plugin key mappings are registered with descriptions", function()
    -- <leader> is " " (set by the native config); maparg expands the
    -- <Leader>/<C-...> notations for us.
    local expectations = {
        { "<Leader>fs", "Grep for a custom string" },
        { "<Leader>ff", "Find files" },
        { "<Leader>e", "Toggle file explorer" },
        { "<Leader>u", "Toggle undo history" },
        { "<C-p>", "Git tracked files" },
    }

    for _, pair in ipairs(expectations) do
        local lhs, desc = pair[1], pair[2]
        local map = vim.fn.maparg(lhs, "n", false, true)
        t.assertTrue(type(map) == "table", ("no normal-mode mapping for %s"):format(lhs))
        if type(map) == "table" then
            t.assertEquals(map.desc, desc, ("description of %s"):format(lhs))
        end
    end
end)

t.finish()