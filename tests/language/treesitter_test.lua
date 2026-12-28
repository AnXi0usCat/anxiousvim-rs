-- Tree-sitter tests (Task 5): parser availability, real syntax trees,
-- structural nodes, highlight-query loading (including our custom
-- @function.anxiousvim capture), and native-artifact verification against
-- the host OS/architecture. An installed plugin directory or command is not
-- treated as evidence anywhere in this suite.
--
-- Run via scripts/test-language.sh.

local helper_root = assert(os.getenv("ANXIOUSVIM_TEST_ROOT"), "ANXIOUSVIM_TEST_ROOT not set")
local t = dofile(helper_root .. "/tests/test_helper.lua")
local h = dofile(helper_root .. "/tests/language/lang_helpers.lua")
t.setup("treesitter")

local rust_project = assert(os.getenv("LANG_RUST_PROJECT"), "LANG_RUST_PROJECT not set")
local python_project = assert(os.getenv("LANG_PYTHON_PROJECT"), "LANG_PYTHON_PROJECT not set")

local function parser_path(lang)
    local files = vim.api.nvim_get_runtime_file("parser/" .. lang .. ".so", false)
    return files[1]
end

t.test("rust and python parsers are discoverable and load", function()
    for _, lang in ipairs({ "rust", "python" }) do
        local path = parser_path(lang)
        t.assertTrue(path ~= nil, lang .. " parser not found on runtime path")

        local ok, err = pcall(vim.treesitter.language.add, lang)
        t.assertTrue(ok, lang .. " parser failed to load: " .. tostring(err))
    end
end)

local function collect_child_texts(root, buf, parent_type, child_type)
    local texts = {}
    for node in root:iter_children() do
        if node:type() == parent_type then
            for child in node:iter_children() do
                if child:type() == child_type then
                    texts[#texts + 1] = vim.treesitter.get_node_text(child, buf)
                end
            end
        end
    end
    table.sort(texts)
    return texts
end

t.test("rust buffer produces a syntax tree with expected structure", function()
    vim.cmd("edit " .. rust_project .. "/src/main.rs")
    local buf = vim.api.nvim_get_current_buf()

    local ok, parser = pcall(vim.treesitter.get_parser, buf, "rust")
    t.assertTrue(ok and parser ~= nil, "rust parser unavailable: " .. tostring(parser))

    local trees = parser:parse()
    t.assertTrue(#trees > 0, "rust parse produced no trees")

    local root = trees[1]:root()
    t.assertEquals(root:type(), "source_file", "rust root node type")

    local names = collect_child_texts(root, buf, "function_item", "identifier")
    t.assertEquals(table.concat(names, ","), "helper,main", "rust function names")
end)

t.test("python buffer produces a syntax tree with expected structure", function()
    vim.cmd("edit " .. python_project .. "/main.py")
    local buf = vim.api.nvim_get_current_buf()

    local ok, parser = pcall(vim.treesitter.get_parser, buf, "python")
    t.assertTrue(ok and parser ~= nil, "python parser unavailable: " .. tostring(parser))

    local trees = parser:parse()
    t.assertTrue(#trees > 0, "python parse produced no trees")

    local root = trees[1]:root()
    t.assertEquals(root:type(), "module", "python root node type")

    local names = collect_child_texts(root, buf, "function_definition", "identifier")
    local found = false
    for _, name in ipairs(names) do
        if name == "greet" then
            found = true
        end
    end
    t.assertTrue(found, "expected a `greet` function_definition, got: " .. vim.inspect(names))
end)

t.test("highlight queries load for rust and python", function()
    for _, lang in ipairs({ "rust", "python" }) do
        local ok, query = pcall(vim.treesitter.query.get, lang, "highlights")
        t.assertTrue(ok and query ~= nil, lang .. " highlights query failed to load: " .. tostring(query))
    end
end)

t.test("custom @function.anxiousvim capture hits rust function items", function()
    vim.cmd("edit " .. rust_project .. "/src/main.rs")
    local buf = vim.api.nvim_get_current_buf()

    local parser = vim.treesitter.get_parser(buf, "rust")
    local tree = parser:parse()[1]
    local query = vim.treesitter.query.get("rust", "highlights")
    t.assertTrue(query ~= nil, "rust highlights query missing")

    local hits = {}
    for id, node in query:iter_captures(tree:root(), buf, 0, -1) do
        if query.captures[id] == "function.anxiousvim" then
            hits[#hits + 1] = vim.treesitter.get_node_text(node, buf)
        end
    end
    table.sort(hits)
    t.assertEquals(table.concat(hits, ","), "helper,main", "captured function names")
end)

t.test("native parser artifacts match the host OS and architecture", function()
    local uname = vim.uv.os_uname()
    local is_linux = uname.sysname == "Linux"
    local is_darwin = uname.sysname == "Darwin"
    t.assertTrue(is_linux or is_darwin, "unsupported host OS: " .. uname.sysname)

    local machine = uname.machine
    local want_arm = machine == "aarch64" or machine == "arm64"
    local want_x64 = machine == "x86_64" or machine == "amd64"
    t.assertTrue(want_arm or want_x64, "unsupported host architecture: " .. machine)

    for _, lang in ipairs({ "rust", "python" }) do
        local path = parser_path(lang)
        t.assertTrue(path ~= nil, lang .. " parser artifact missing")

        local file = assert(io.open(path, "rb"))
        local head = file:read(24) or ""
        file:close()
        t.assertTrue(#head >= 24, lang .. " parser artifact too small to identify")

        if is_linux then
            t.assertEquals(head:sub(1, 4), "\127ELF", lang .. " parser is not ELF on Linux")
            t.assertEquals(head:byte(5), 2, lang .. " parser is not 64-bit")

            -- e_machine at offset 18, little-endian: aarch64 = 0xB7, x86_64 = 0x3E.
            local e_machine = head:byte(19) + head:byte(20) * 256
            local expected = want_arm and 0xB7 or 0x3E
            t.assertEquals(e_machine, expected, lang .. " parser e_machine (host: " .. machine .. ")")
        else
            -- Mach-O 64-bit little-endian: magic bytes CF FA ED FE, cputype at
            -- offset 4: arm64 = 0x0100000C, x86_64 = 0x01000007.
            t.assertEquals(head:sub(1, 4), "\207\250\237\230", lang .. " parser is not Mach-O 64-bit LE")

            local b1, b2, b3, b4 = head:byte(5, 8)
            local cputype = b1 + b2 * 256 + b3 * 65536 + b4 * 16777216
            local expected = want_arm and 0x0100000C or 0x01000007
            t.assertEquals(cputype, expected, lang .. " parser cputype (host: " .. machine .. ")")
        end
    end
end)

t.finish()