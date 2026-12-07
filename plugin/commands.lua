
vim.api.nvim_create_user_command(
    "EditorInfo",
    function()
        local info = {
            buffer = vim.api.nvim_get_current_buf(),
            window = vim.api.nvim_get_current_win(),
            tabpage = vim.api.nvim_get_current_tabpage(),
            filetype = vim.bo.filetype,
        }

        print(vim.inspect(info))
    end,
    {
        desc = "Inspect current editor state",
    }
)

