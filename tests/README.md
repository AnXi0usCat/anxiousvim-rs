# Integration tests

Headless Neovim integration tests for this configuration. There is no
external test framework: the tests are plain Lua files using a tiny
assertion helper, driven by a shell script.

## Running the tests

```sh
scripts/build.sh   # build + install lua/anxiousvim_native.so first
scripts/test.sh    # core suites (plugin subsystem disabled)
scripts/test-plugins.sh   # plugin integration suite (see below)
scripts/provision-tools.sh   # one-time: language toolchain for the
                             # language suites (see below)
scripts/test-language.sh     # language tooling suites (see below)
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

`scripts/test-language.sh` applies the same acceptance rule to every
suite and probe, with one addition: a probe that *deliberately* expects
a failure must distinguish "rejected for the right reason" (marker +
specific evidence in the log) from "rejected for any reason", and a
timeout or missing executable can never count as a pass.

## Language tooling tests

`scripts/test-language.sh` runs the real language-server behaviour
suites. Unlike the core and plugin suites these tests start **actual
language servers** and require real editor behaviour: diagnostics
appearing in a buffer, hover and completion responses, snippet expansion
through the completion engine, and Tree-sitter syntax trees.

### Provisioning the toolchain

The runner never downloads anything. Provision the tools once with

```sh
scripts/provision-tools.sh
```

which installs into `ANXIOUSVIM_TOOLS_DIR` (default
`~/.local/share/anxiousvim-tools`) and records every version in
`$ANXIOUSVIM_TOOLS_DIR/manifest.txt` (the runner prints the manifest at
startup, so every run records what it tested against):

- **rustup** + the stable Rust toolchain, providing `rust-analyzer`,
  `clippy` and `rustfmt` (components of the same toolchain release).
- **Node.js** from the official tarball distribution. `nodejs.org` may be
  unreachable behind a proxy; set `ANXIOUSVIM_NODE_TARBALL_URL` to a
  reachable mirror. Pyright is then installed from the
  `registry.npmjs.org` tarball — the same package `Mason` installs.
- **Tree-sitter parsers** for Rust and Python, compiled once with the
  `nvim-treesitter` revision pinned in `lazy-lock.json` (source taken from
  `ANXIOUSVIM_PLUGIN_CACHE` if set, else cloned from GitHub).

The runner validates the toolchain up front and exits immediately if
anything is missing; it copies the prebuilt parser artifacts into each
disposable environment.

### Isolation

Mirrors `scripts/test-plugins.sh`: disposable *copy* of the repository as
the config app, throwaway XDG tree via `env -i`, dedicated `NVIM_APPNAME`,
plugins seeded from `ANXIOUSVIM_PLUGIN_CACHE` (or cloned fresh) and every
checkout verified against `lazy-lock.json` before any test runs. Fixtures
are copied to a scratch directory because language servers write build
artifacts (`rust-analyzer` creates a `target/` directory in the project).

### Suites

| Suite | What it proves (behaviourally, not by inspecting config strings) |
| --- | --- |
| `tests/language/rust_lsp_test.lua` | rust-analyzer really starts against a Cargo project (9 tests): filetype detection, initialized client, fixture workspace root, expected capabilities, buffer-local LSP mappings from the attach handler, hover signature, definition jump, completion items, and diagnostics appearing on invalid code and clearing when fixed. Retries through rust-analyzer's indexing phase (it answers `null` before the analysis is ready). |
| `tests/language/python_lsp_test.lua` | pyright really starts against the Python fixture (9 tests): same shape of checks — attach, workspace root (the fixture's `pyproject.toml` marker), capabilities, buffer-local mappings, hover, definition, completion, and diagnostics appearing/clearing. |
| `tests/language/completion_test.lua` | nvim-cmp + LuaSnip + cmp_luasnip engine level: the `luasnip` source offers the registered Rust snippet (`rfn`), confirming the candidate through the real `execute` path expands it into the buffer, and the `<C-l>`/`<C-h>` mappings move between placeholders. |
| `tests/language/treesitter_test.lua` | Parsers are discoverable on the runtime path and produce real syntax trees with expected node structure on both fixtures, highlight queries load (including our custom `@function.anxiousvim` capture), and the native artifacts match the host OS/architecture. |
| `tests/lsp_test.lua` | The repository's existing suite (rust-analyzer attach, hover/completion capabilities, buffer-local `gd` mapping, ERROR diagnostics on the broken fixture), now also driven by the language runner. |

### How the pieces fit together

- **Mason** (`src/plugins/mason.rs`) is configured but deliberately inert
  for tests: `PATH = "append"`, `automatic_enable = false`, empty
  `ensure_installed`. It is a *package manager* for server executables;
  nothing in the test path installs through it (the sandbox blocks the
  Mason registry, and no test may depend on network installs). The test
  toolchain comes from `provision-tools.sh` instead, which uses the same
  artifacts Mason would install.
- **nvim-lspconfig** provides per-server defaults; `src/plugins/lsp.rs`
  layers our settings on top via `vim.lsp.config` and activates the
  servers with `vim.lsp.enable("rust_analyzer")` /
  `vim.lsp.enable("pyright")` (Neovim 0.11 built-ins — no
  `require("lspconfig")` calls).
- **nvim-cmp** (`src/plugins/completion.rs`) wires capabilities into the
  LSP clients and sources `nvim_lsp`, `luasnip`, `path`, `buffer`; snippet
  expansion goes through `luasnip.lsp_expand`, and `<C-l>`/`<C-h>` jump
  between placeholders (`locally_jumpable`/`jump`) in insert and snippet
  modes.
- **nvim-treesitter** owns parser discovery; the runner places the
  prebuilt `rust.so`/`python.so` where the plugin expects them.

### Inspecting LSP logs

`vim.lsp.log.get_filename()` resolves under `XDG_STATE_HOME` (e.g.
`$XDG_STATE_HOME/nvim/lsp.log` in a test environment; the default on a
normal install is `~/.local/state/nvim/lsp.log`). Server stderr, JSON-RPC
traffic and initialization errors land there; the runner keeps the logs of
every instance in its work directory (`ANXIOUSVIM_KEEP_WORK=1` preserves
it).

### Failure-detection probes

Each probe runs the *real* suite in its own disposable environment with
one thing sabotaged, and the runner requires rejection for the right
reason — an exit code without the expected evidence does not count:

1. **missing-server-executable** — rust-analyzer absent from `PATH`; the
   suite must fail on the missing server, not pass vacuously.
2. **server-init-failure** — a shim that is spawned but dies before
   answering `initialize`; must be rejected (and the shim marker proves
   the server really was launched).
3. **missing-parser** — parser artifacts removed; the treesitter suite
   must reject them.
4. **wrong-workspace-root** — a stray `pyproject.toml` one level up makes
   pyright pick the wrong root; the suite's root assertion must fail.
5. **incorrect-config** — a bogus server command; must be rejected.
6. **timeout-not-a-pass** — a rust-analyzer shim that never answers keeps
   the suite running, the runner kills it (exit 124, no completion
   marker) and the acceptance logic must refuse to call that a pass.
7. **assertion-failure** — the harness's own failure path, exit code
   exactly 1 with a reported `FAIL:` line.

### Headless input semantics (why the helpers look unusual)

The completion suite drives real key input headlessly. Three Neovim
behaviours shape `tests/language/lang_helpers.lua`:

- `feedkeys(..., "x")` executes typeahead as if `<Esc>` were typed when
  it finishes in Insert mode, so an insert-mode mapping only fires if its
  keys are fed **in the same call as the mode key** (e.g. `"i<C-l>"`).
- The `"!"` flag suppresses that implicit `<Esc>`, but combined with
  `"x"` it blocks forever waiting for input in a headless `-c` context —
  do not use it here.
- LuaSnip and cmp append their own follow-up keys with `nvim_feedkeys`
  **without** the `"x"` flag, and `vim.wait` does not execute those;
  only an `"x"` feedkeys does. Every `h.feed()` therefore ends with an
  empty `"x"` flush.

All of these were verified by probe on Linux (Neovim 0.11.6); the suites
themselves assert on observable state (buffer text, cursor column,
`maparg` entries), never on `mode()` immediately after a synchronous
feed, which is unreliable headlessly.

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
| `scripts/provision-tools.sh` | One-time toolchain provisioning for the language suites (rustup + Rust toolchain, Node.js, Pyright, prebuilt Tree-sitter parsers); writes `$ANXIOUSVIM_TOOLS_DIR/manifest.txt` with the installed versions. Downloads nothing during test runs. |
| `scripts/test-language.sh` | Language test runner (see above): validates the provisioned toolchain and plugin revisions, runs the five suites each in its own disposable headless instance, then seven sabotage probes; exit non-zero unless every suite *and* probe is provably successful. `NVIM_TEST_TIMEOUT` overrides the per-instance timeout (default 600s). |
| `tests/language/lang_helpers.lua` | Shared helpers for the language suites: `wait_for` predicate polling, `feed` (typeahead with the headless flush semantics documented above), LSP attach/wait utilities and server-response retry helpers (rust-analyzer answers `null` while indexing). |
| `tests/language/rust_lsp_test.lua` | rust-analyzer behaviour suite (9 tests): see the Suites table above. |
| `tests/language/python_lsp_test.lua` | pyright behaviour suite (9 tests): see the Suites table above. |
| `tests/language/completion_test.lua` | nvim-cmp/LuaSnip engine-level suite (3 tests): see the Suites table above. |
| `tests/language/treesitter_test.lua` | Tree-sitter suite (6 tests): see the Suites table above. |
| `tests/language/probe_assert.lua` | Negative control for the language runner: one intentional assertion failure; the runner requires exit code 1, `failed=1` in the completion marker and the `FAIL:` line. |
| `tests/language/fixtures/` | Scratch-copied test projects: `rust-project` (Cargo crate with a `helper` function; hover/definition/completion in `rust_lsp_test.lua`), `rust-broken` (deliberate type error; diagnostics assertions in `rust_lsp_test.lua`, and the buffer `tests/lsp_test.lua` is opened against by the runner), `python-project` (module + `pyproject.toml` root marker). |