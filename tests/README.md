# Integration tests

Headless Neovim integration tests for this configuration. There is no
external test framework: the tests are plain Lua files using a tiny
assertion helper, driven by a shell script.

## Running the tests

```sh
scripts/build.sh   # build + install lua/anxiousvim_native.so first
scripts/test.sh    # core suites (plugin subsystem disabled)
scripts/test-plugins.sh   # plugin integration suite (see below)
```

The runners are executable from any working directory. `scripts/test.sh`
exports `ANXIOUSVIM_CORE_ONLY=1`, so the core suites never clone or load
third-party plugins; plugin behaviour is covered by
`scripts/test-plugins.sh` in its own isolated environment.

Requirements:

- `nvim` on `PATH` (or set `NVIM=/path/to/nvim`). The runner validates the
  Neovim **version family**: it must be `0.11.x`, because the native module
  is compiled against nvim-oxi's `neovim-0-11` feature and other version
  families can hard-crash the editor (observed: 0.10.4 aborts inside a Rust
  command callback). Set `ANXIOUSVIM_SKIP_NVIM_VERSION_CHECK=1` to run
  anyway (not recommended). Verified with Neovim v0.11.6 on Linux; the
  version check rejects v0.10.4.
- The native module built and installed (`lua/anxiousvim_native.so`, see
  `NATIVE.md`). A missing module is reported as a warning up front, but the
  test suites are what actually detect it.
- A `timeout` command:
  - **Linux:** `timeout` (GNU coreutils, usually preinstalled).
  - **macOS:** neither `timeout` nor `gtimeout` ships with the OS.
    Install coreutils with `brew install coreutils`, which provides
    `gtimeout`; the runner picks it up automatically.
- `mktemp` (standard on Linux and macOS).

The runner validates all dependencies (nvim, timeout/gtimeout, temp
directory creation, symlink creation) before running any test and exits
immediately with an error if the isolated environment cannot be built.
It prints the Neovim version it uses, the output of every suite, and
exits non-zero if anything fails.

Optional: `NVIM_TEST_TIMEOUT` overrides the per-instance timeout in
seconds (default 60).

## Result checking

A suite only counts as successful when **both**:

1. the Neovim process exits with the expected code — `0` for passing
   suites, and *exactly* `1` (the harness's assertion-failure code) for
   the negative control; and
2. the log contains the harness completion marker
   `HARNESS_DONE <suite> passed=<n> failed=<m>` with the expected
   counts, printed by `tests/test_helper.lua` when `finish()` is reached.

This rejects infrastructure failures that happen to exit non-zero or
zero: timeouts (exit 124), missing executables (127), Lua crashes, and
early exits all lack a valid completion marker and are reported as
failures. The negative control additionally requires the log to contain
its intentional `FAIL: intentional failure` line, so it verifies the
assertion failure actually occurred.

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

Additionally, `XDG_CONFIG_DIRS` and `XDG_DATA_DIRS` are repointed at
empty temporary directories and `VIMINIT`/`EXINIT` are unset, so
inherited environment cannot inject extra configuration.

### Limits of the symlinked-repository isolation

- The repository is used **in place** through the symlink: the tests are
  designed to only read it, but nothing enforces read-only access, and a
  buggy test could in principle write into the working tree (this is also
  what makes mutation testing easy).
- Neovim's own system runtime files (`$VIMRUNTIME`, e.g. the built-in
  `ftplugin/rust.vim`) are still loaded — they are part of the editor
  installation, not user configuration. The Rust test explicitly disables
  the built-in recommended Rust style so it cannot interfere (see below).
- The isolation covers per-user Neovim state only; it does not sandbox
  the process itself.

## Files

| File | Purpose |
| --- | --- |
| `tests/test_helper.lua` | Minimal assertion harness. Failed assertions are collected; `finish()` prints a `HARNESS_DONE` completion marker and `cquit 1` makes the Neovim process exit non-zero. |
| `tests/config_test.lua` | Core config: loads successfully, `number`/`relativenumber`, four-space indentation defaults, `<Leader>w` save mapping, `:EditorInfo`, the `AnxiousVimCore` autocommand group, the `anxiousvim_after_loaded` global set by `after/plugin/startup.lua`, and that inherited `VIMINIT`/`EXINIT`/`XDG_*_DIRS` cannot inject configuration. |
| `tests/rust_ftplugin_test.lua` | Rust buffer: filetype detection, `after/ftplugin/rust.lua` sourced, and four-space indentation that provably comes from *our* ftplugin — the built-in recommended Rust style is disabled (`g:rust_recommended_style = 0`), conflicting global (8-space, `noexpandtab`) and pre-existing local (2-space) defaults are established before the file is opened with `:edit`, and the `BufWritePost` autocmd printing `Saved:` is verified. See the methodology note at the top of the file. |
| `tests/failure_probe.lua` | Negative control with one intentional assertion failure. The runner requires exit code exactly 1, the `HARNESS_DONE ... failed=1` marker, and the `FAIL: intentional failure` line — proving assertion failures propagate to the process exit code while timeouts/crashes do not slip through. |
| `tests/native_test.lua` | Native Rust module (`anxiousvim_native`): load + `vim.g.anxiousvim_native_loaded` marker, the Chapter 1 option values the module must reproduce, registration and behaviour of `:HelloRust`/`:RustCount`/`:BufferGoat`/`:RustInfo` (including Rust-side counter state across invocations and the floating-window lifecycle with scratch-buffer cleanup), execution of the native `<Leader>rh`/`<Leader>ri` mappings via typeahead, and coexistence with the Lua-based configuration. Behavioural assertions only (message history, `maparg`, window config), no inspection of implementation strings. See `NATIVE.md` for the module itself. |
| `tests/plugin_test.lua` | Plugin subsystem (run by `scripts/test-plugins.sh`): both initialisation markers, every locked plugin checked out at its exact `lazy-lock.json` revision (no silent upgrades), rose-pine active as colorscheme, Telescope actually discovering files (picker entries polled into existence, hidden files excluded on the ripgrep backend), the neo-tree explorer rendering a directory, bufferline's highlight groups, a real terminal buffer from toggleterm, the undotree UI buffer, native Rust commands still working after the plugin phase, and the plugin key mappings with their descriptions. |
| `scripts/test.sh` | Core test runner (see above). Exports `ANXIOUSVIM_CORE_ONLY=1`. |
| `scripts/test-plugins.sh` | Plugin integration runner: disposable *copy* of the repository as the config app (the real repo is never written to), throwaway XDG tree via `env -i`, plugins restored from `lazy-lock.json`, and five failure-detection probes (assertion failure, process crash, startup error, missing dependencies, invalid lockfile), each verified in its own disposable environment. The real `HOME` is passed through so version-manager launchers (bob on macOS) can find their Neovim — nothing writes to it, and git only reads a pinned per-environment global config (`GIT_CONFIG_GLOBAL`, system config disabled). Seed fast/offline runs with `ANXIOUSVIM_PLUGIN_CACHE=/path/to/data-dir-containing-lazy`; without it every run clones all plugins from GitHub. Keep the workspace for debugging with `ANXIOUSVIM_KEEP_WORK=1`. |