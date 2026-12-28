-- Run with nvim -u NONE -i NONE -n --headless -l scripts/probe-guard.lua
local real_version = vim.version
local called = false
package.loaded.anxiousvim_native = nil
package.preload.anxiousvim_native = function()
  called = true
  vim.g.anxiousvim_native_loaded = true
  return true
end
for _, minor in ipairs({10, 12}) do
  vim.version = function() return {major=0, minor=minor, patch=0} end
  local ok, err = pcall(dofile, "init.lua")
  assert(not ok and tostring(err):find("requires Neovim 0.11.x", 1, true), tostring(err))
  assert(not called, "unsupported version reached require")
end
vim.version = function() return {major=0, minor=11, patch=6} end
dofile("init.lua")
assert(called, "supported version never reached require")
vim.version = real_version
print("GUARD_OK")
