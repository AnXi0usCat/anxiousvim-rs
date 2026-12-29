# AnxiousVim-RS

A Neovim configuration that is being migrated incrementally from Lua to
Rust, built on [nvim-oxi](https://github.com/noib3/nvim-oxi). The core
configuration — options, keymaps, autocmds, commands, UI, buffers, file
support — lives in Rust and is compiled into a native module
(`anxiousvim_native`) that `init.lua` loads at startup. The plugin stack
(LSP, completion, treesitter, telescope, …) is configured from Rust as
well; third-party plugins are managed by lazy.nvim and pinned, commit
by commit, in `lazy-lock.json`.

See [NATIVE.md](NATIVE.md) for how the native module works (cdylib,
nvim-oxi entry point, the load-bearing dependency pins) and
[tests/README.md](tests/README.md) for the integration-test harness.

## Requirements

- **Neovim 0.11.x** (tested: v0.11.6). `init.lua` refuses to load on
  other version families — the native module is compiled against
  nvim-oxi's `neovim-0-11` feature and other families can hard-crash
  the editor.
- **Rust toolchain** (rustc >= 1.85, edition 2024) to build the native
  module.
- **git** — plugin bootstrapping clones from GitHub.
- Linux or macOS (aarch64 or x86_64). The native module is a
  platform-native shared library; it must be built on the OS where it
  will run.

## Using the configuration

1. Clone this repository as your Neovim config (e.g.
   `~/.config/nvim`, or any directory selected via `NVIM_APPNAME`).
2. Build and install the native module:

   ```sh
   scripts/build.sh          # release build -> lua/anxiousvim_native.so
   ```

3. Start Neovim. On first start the configuration bootstraps
   lazy.nvim, which installs the plugins pinned in `lazy-lock.json`.
   If anything is still missing afterwards the configuration says so
   and asks for a restart; once everything is in place the plugin
   subsystem configures itself (colorscheme, telescope, file explorer,
   terminal, LSP, completion, treesitter) and sets
   `vim.g.anxiousvim_plugins_configured = true`.

Leader is `<Space>`. A few examples: `<leader>w` save, `<leader>q`
quit, `<leader>c` delete buffer, `<C-h/j/k/l>` window navigation,
`<leader>pv` file explorer, `<leader>u` undo tree.

### Core-only mode

Setting `ANXIOUSVIM_CORE_ONLY=1` in the environment skips the plugin
subsystem entirely (no third-party plugins, no network). The native
module and the core configuration still load, and a warning is shown.
The test runners use this mode to test the core in isolation.

## Repository layout

```
init.lua                  entry point: version guard + require of the native module
lua/anxiousvim_native.so  the built native module (generated, not committed)
crates/anxiousvim-rs/     the plugin package (Rust): core config + plugin setup
crates/native-tests/      native integration tests (nvim_oxi #[test] harness)
after/                    Lua-side ftplugin/queries/startup hooks
tests/                    Lua test suites + harness docs
scripts/                  build, test, CI-local, plugin-lock and tooling scripts
NATIVE.md                 the native module in detail
Cargo.toml/.lock          virtual workspace manifest + committed lockfile
lazy-lock.json            pinned plugin commits (the plugin lockfile)
.github/workflows/ci.yaml GitHub Actions CI
```

## Plugins and the lockfile

`lazy-lock.json` is the single source of truth for which plugin
commits are used. The list of plugins itself lives in the Rust source
(`PLUGINS` in `crates/anxiousvim-rs/src/plugins/manager.rs`), and CI
verifies that the two agree: it exports the name→repository catalog
from the Rust list and cross-checks it against the lockfile, then
checks out every plugin at its exact pinned commit and verifies the
checkouts are clean. If you add, remove, or update a plugin you must
update **both** the Rust list and `lazy-lock.json` (the honest way to
regenerate the lock is to let lazy.nvim rewrite it in a real editor
session), then commit both.

## Tests

All test runners are headless, isolated (throwaway XDG directories,
disposable config copies, stripped environments), and executable from
any working directory. They require Neovim 0.11.x on `PATH` (or
`NVIM=/path/to/nvim`) and `timeout`/`gtimeout` (macOS:
`brew install coreutils`), and a built `lua/anxiousvim_native.so`
(run `scripts/build.sh` first).

- **`scripts/test.sh` — core suites.** Runs with
  `ANXIOUSVIM_CORE_ONLY=1`: startup smoke test, configuration test
  (options, keymaps, autocmds, commands), the Rust ftplugin test, and
  a native-module test — plus a *failure probe* that deliberately
  fails an assertion to prove the harness detects failures instead of
  reporting a clean pass. A suite only counts as passed when the
  process exits correctly **and** its log carries the expected
  `HARNESS_DONE` completion marker.

- **`scripts/test-native-rust.sh` — native Rust tests.** Runs
  `cargo test` for the `native-tests` crate: six `#[nvim_oxi::test]`
  tests executed *inside* a headless Neovim (variable round-trips,
  buffer round-trips, shared Lua state, Rust-calls-Lua, callback state
  retention, and a production test that loads the real configuration
  core-only and exercises `:RustCount`). The runner asserts the exact
  test count, so adding tests means updating the expected number.

- **`scripts/test-plugins.sh` — plugin integration.** Exercises the
  full plugin stack (all 20 locked plugins) in a disposable copy of
  the repository, then runs five *failure-detection probes*: an
  assertion failure, a process crash (SIGABRT), a startup error, an
  unreachable git host (missing dependencies), and an invalid
  lockfile — each must be detected and reported, never silently
  passed. Plugin checkouts are verified against `lazy-lock.json`
  before and after.

- **`scripts/provision-tools.sh` + `scripts/test-language.sh` —
  language tooling.** One-time provisioning of rustup/Rust (with
  rust-analyzer, clippy, rustfmt), Node.js, Pyright, and prebuilt
  treesitter parsers; then the language suites (rust-analyzer and
  pyright behaviour, completion engine, treesitter, LSP) plus probes
  for missing servers and server-init failures. This step is slow and
  downloads toolchains, so CI runs it only on manual dispatches to
  `main`; run it locally when you touch LSP/completion/treesitter
  code.

- **`scripts/ci-local.sh` — everything above, locally.** See below.

## CI and local CI

`.github/workflows/ci.yaml` runs on every pull request, on pushes to
`main`, and on manual dispatch. It builds and tests on two runners
(ubuntu-24.04-arm, macos-latest), using a hash-verified pinned Neovim
v0.11.6 rather than the runner image's, and enforces: rustfmt and
clippy cleanliness, `--locked` builds from the committed
`Cargo.lock`, the version-guard probe, the core/native/plugin/language
suites, the plugin-catalog↔lockfile cross-check described above, and
a final check that the run itself did not modify any lockfile.

`scripts/ci-local.sh` mirrors that pipeline on your machine, in the
same order, without stopping at the first failure:

```sh
scripts/ci-local.sh                  # core + native + locked-plugin checks
scripts/ci-local.sh --with-language  # also provision + run the language suites
scripts/ci-local.sh --skip-plugins   # fast iteration: skip the plugin step
scripts/ci-local.sh --install-nvim   # fetch the pinned v0.11.6 nvim CI uses
```

By default it creates a fresh, throwaway plugin cache per run (like
CI); set `ANXIOUSVIM_PLUGIN_CACHE` to an absolute path to keep and
reuse one — an existing cache is re-verified, never re-fetched or
repaired.

## Common tasks

- **Changed Rust code:** `scripts/build.sh`, then the relevant suite.
  `cargo fmt --all` before committing (CI checks formatting).
- **Changed dependencies or features:** run a plain `cargo build`
  once to regenerate `Cargo.lock`, and commit it — CI builds with
  `--locked` and fails on a stale lockfile.
- **Added/updated a plugin:** update `PLUGINS` in
  `crates/anxiousvim-rs/src/plugins/manager.rs` *and* regenerate
  `lazy-lock.json`, commit both, then run
  `scripts/ci-local.sh` (the locked-plugin step catches mismatches).
- **Bumped the Neovim version:** update the version guard in
  `init.lua`, `scripts/probe-guard.lua` (the faked versions and the
  expected error string), `scripts/install-neovim.sh` +
  `scripts/neovim-*.sha256` (regenerate digests with
  `scripts/install-neovim.sh --propose` and review), and the
  nvim-oxi feature pin in `crates/anxiousvim-rs/Cargo.toml` if the
  new family needs one.