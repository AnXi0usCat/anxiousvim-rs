
local function run()
    assert(
        vim.g.anxiousvim_native_loaded == true,
        "Native module did not initialise"
    )

    assert(
        vim.fn.exists(":HelloRust") == 2,
        "HelloRust command is missing"
    )

    assert(
        vim.fn.exists(":RustCount") == 2,
        "RustCount command is missing"
    )

    assert(
        vim.fn.exists(":BufferGoat") == 2,
        "RustBufferInfo command is missing"
    )

    local old_window = vim.api.nvim_get_current_win()

    vim.cmd("RustInfo")

    local new_window = vim.api.nvim_get_current_win()
    local buf = vim.api.nvim_get_current_buf()

    assert(new_window ~= old_window)

    local config =
        vim.api.nvim_win_get_config(new_window)

    assert(config.relative == "editor")

    local lines =
        vim.api.nvim_buf_get_lines(buf, 0, -1, false)

    assert(lines[1] == "AnxiousVim native module")

    vim.cmd("close")

    assert(
        not vim.api.nvim_buf_is_valid(buf),
        "Temporary buffer was not cleaned up"
    )
end

local ok, err = xpcall(run, debug.traceback)

if not ok then
    io.stderr:write(tostring(err) .. "\n")
    vim.cmd("cquit 1")
else
    print("NATIVE_TESTS_PASSED")
end

