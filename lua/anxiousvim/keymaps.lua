
local map = vim.keymap.set

-- Save and close
map("n", "<leader>w", "<cmd>write<CR>", {
    desc = "Save current buffer",
})

map("n", "<leader>q", "<cmd>quit<CR>", {
    desc = "Close current window",
})

map("n", "<leader>c", "<cmd>bdelete<CR>", {
    desc = "Delete current buffer",
})

-- Window navigation
map("n", "<C-h>", "<C-w>h")
map("n", "<C-j>", "<C-w>j")
map("n", "<C-k>", "<C-w>k")
map("n", "<C-l>", "<C-w>l")

-- Buffer navigation
map("n", "<S-l>", "<cmd>bnext<CR>")
map("n", "<S-h>", "<cmd>bprevious<CR>")

-- Custom callback
map("n", "<leader>i", function()
    local buf = vim.api.nvim_get_current_buf()
    local win = vim.api.nvim_get_current_win()

    print("Buffer: " .. buf .. ", Window: " .. win)
end, {
    desc = "Display editor object identifiers",
})

