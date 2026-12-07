# Integration tests

Headless Neovim integration tests for this configuration. There is no
external test framework: the tests are plain Lua files using a tiny
assertion helper, driven by a shell script.

## Running the tests

```sh
scripts/test.sh
```

Requirements:

- `nvim` on `PATH` (or set `NVIM=/path/to/nvim`). Verified with Neovim
  v0.11.6 and v0.10.4.
- `timeout`, `mktemp` (standard coreutils/mktemp).

The runner prints the Neovim version it uses, the output of every suite,
and exits non-zero if anything fails.

## Isolation

`scripts/test.sh` creates a throwaway temporary directory and points
`XDG_CONFIG_HOME`, `XDG_DATA_HOME`, `XDG_STATE_HOME` and `XDG_CACHE_HOME`
at it, and sets `NVIM_APPNAME=anxiousvim-test`. The repository is then
symlinked to `$XDG_CONFIG_HOME/anxiousvim-test`, which makes it the
Neovim *config app*:

- `init.lua`, `plugin/` and `after/` load exactly as they would for a
  real user configuration;
- the repository (including `lua/`, so `require("anxiousvim.*")` works)
  is on the runtime path;
- the real user configuration is never read or modified, undo/shada/swap
  files stay inside the temporary directory (`-i NONE -n` disables swap
  entirely), and no third-party plugins are installed.

## Files

| File | Purpose |
| --- | --- |
| `tests/test_helper.lua` | Minimal assertion harness. Failed assertions are collected and `cquit 1` makes the Neovim process exit non-zero. |
| `tests/config_test.lua` | Core config: loads successfully, `number`/`relativenumber`, four-space indentation defaults, `<Leader>w` save mapping, `:EditorInfo`, the `AnxiousVimCore` autocommand group, and the `anxiousvim_after_loaded` global set by `after/plugin/startup.lua`. |
| `tests/rust_ftplugin_test.lua` | Rust buffer: filetype detection, `after/ftplugin/rust.lua` sourced, buffer-local four-space indentation (verified by overriding the globals with `:setglobal`), and the `BufWritePost` autocmd printing `Saved:`. The Rust file is opened with `:edit` from inside the test — see the methodology note at the top of the file for why. |
| `tests/failure_probe.lua` | Negative control that always fails. The runner asserts it exits non-zero, proving failures propagate to the process exit code. |
| `scripts/test.sh` | Test runner (see above). |