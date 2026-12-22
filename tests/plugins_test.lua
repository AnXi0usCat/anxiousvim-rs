local function run()
    assert(
        vim.g.anxiousvim_native_loaded == true,
        "Native configuration failed"
    )

    assert(
        vim.g.anxiousvim_plugins_configured == true,
        "Plugin configuration failed"
    )

    assert(
        vim.g.colors_name == "rose-pine",
        "Rose Pine was not activated"
    )

    local modules = {
        "lazy",
        "rose-pine",
        "telescope",
        "neo-tree",
        "bufferline",
        "toggleterm",
    }

    for _, name in ipairs(modules) do
        assert(
            package.loaded[name] ~= nil,
            name .. " was not loaded"
        )
    end

    local commands = {
        "Telescope",
        "Neotree",
        "ToggleTerm",
        "UndotreeToggle",
    }

    for _, name in ipairs(commands) do
        assert(
            vim.fn.exists(":" .. name) == 2,
            "Missing command: " .. name
        )
    end

    local mappings = {
        "<Space>ff",
        "<Space>fg",
        "<Space>fb",
        "<Space>e",
        "<Space>o",
        "<Space>u",
    }

    for _, lhs in ipairs(mappings) do
        local mapping =
            vim.fn.maparg(lhs, "n", false, true)

        assert(
            next(mapping) ~= nil,
            "Missing mapping: " .. lhs
        )
    end

    -- Verify that native callbacks still work
    -- after Lua plugins have been configured.
    local output = vim.api.nvim_exec2(
        "RustCount",
        { output = true }
    ).output

    assert(
        output:find("Counter: 1", 1, true),
        "Native callback failed"
    )
end

local ok, err = xpcall(run, debug.traceback)

if not ok then
    io.stderr:write(tostring(err) .. "\n")
    vim.cmd("cquit 1")
else
    print("PLUGIN_TESTS_PASSED")
end
