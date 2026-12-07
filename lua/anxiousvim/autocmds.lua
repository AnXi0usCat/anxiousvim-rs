
local group = vim.api.nvim_create_augroup(
    "AnxiousVimCore",
    { clear = true }
)

vim.api.nvim_create_autocmd("BufWritePost", {
    group = group,

    callback = function(event)
        local filename =
            vim.api.nvim_buf_get_name(event.buf)

        print("Saved: " .. filename)
    end,
})

vim.api.nvim_create_autocmd("VimEnter", {
    group = group,

    callback = function()
        print("AnxiousVim experimental configuration loaded")
    end,
})

