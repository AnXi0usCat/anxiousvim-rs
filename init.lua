local version = vim.version()
if version.major ~= 0 or version.minor ~= 11 then
  error(("anxiousvim-rs requires Neovim 0.11.x, got %d.%d.%d. Run nvim --clean for recovery.")
    :format(version.major, version.minor, version.patch))
end

require("anxiousvim_native")
if vim.g.anxiousvim_native_loaded ~= true then
  error("anxiousvim-rs setup did not finish. Inspect :messages.")
end
