# The native Rust module (`anxiousvim_native`)

AnxiousVim-RS is being migrated incrementally from Lua to Rust using
[nvim-oxi](https://github.com/noib3/nvim-oxi). The Rust part is a Neovim
plugin module, compiled to a platform-native shared library and loaded by
`lua/anxiousvim/options.lua` via `require("anxiousvim_native")`.

Target versions (pinned):

| Component  | Version                                                  |
| ---------- | -------------------------------------------------------- |
| Neovim     | 0.11.x family (tested: 0.11.6)                           |
| nvim-oxi   | `=0.6.0` with the `neovim-0-11` feature                  |
| Rust       | edition 2024 (rustc >= 1.85)                             |

## What `cdylib` means here

The package manifest (`crates/anxiousvim-rs/Cargo.toml`) declares:

```toml
[lib]
name = "anxiousvim_native"
crate-type = ["cdylib"]
```

`cdylib` tells cargo to produce a **C-compatible dynamic library** (an ELF
`.so` on Linux, a Mach-O `.dylib` on macOS) whose exported symbols follow the
plain C ABI. That is the only crate type a dynamic loader (`dlopen`/`dylib`)
can consume: Neovim's `require("anxiousvim_native")` ends up calling
`dlopen(".../lua/anxiousvim_native.so")` and looking for the module's C
entry point. Rust `rlib`/`dylib` crate types embed Rust-specific metadata and
mangled internals and cannot be `dlopen`ed by a foreign host.

## The exported Lua module entry point

The `#[nvim_oxi::plugin]` attribute on `fn anxiousvim_native()` in
`crates/anxiousvim-rs/src/lib.rs` generates the C entry point:

```c
int luaopen_anxiousvim_native(lua_State *L);
```

When Neovim's `require("anxiousvim_native")` loads the library, it calls
`luaopen_anxiousvim_native`, which initialises nvim-oxi's Lua-state
handling and then runs the annotated function — in this project that means
(the paths below are relative to `crates/anxiousvim-rs/`)
`src/options.rs` (editor options), `src/lib.rs` (`:HelloRust`, `:RustCount`),
`src/buffers.rs` (`:BufferGoat`), `src/ui.rs` (`:RustInfo`) and
`src/keymaps.rs` (`<Leader>rh`, `<Leader>ri`), plus the
`vim.g.anxiousvim_native_loaded = true` marker.

The entry point name is derived from the crate/lib name
(`anxiousvim_native`), so the installed file must be discoverable by exactly
that name.

## The macOS linker arguments

`.cargo/config.toml`:

```toml
[target.aarch64-apple-darwin]
rustflags = [
    "-C", "link-arg=-undefined",
    "-C", "link-arg=dynamic_lookup",
]
```

(`x86_64-apple-darwin` gets the same treatment.)

The plugin calls `lua_*` and `nvim_*` functions that live **inside the
running Neovim executable**, not in any library on the link line. With the
default macOS link behaviour, the linker would refuse to produce a dylib with
undefined symbols. `-undefined dynamic_lookup` defers those symbols to
run time: `dyld` resolves them when Neovim `dlopen`s the module, binding each
`lua_*`/`nvim_*` call to the symbol exported by the Neovim binary that is
actually running. Without these flags the macOS build simply fails to link.

Linux needs no equivalent: undefined symbols in a shared object are allowed
by default and are resolved from the executable's exports at load time.

## Why the installed macOS file is named `.so`

On macOS cargo produces `libanxiousvim_native.dylib` (Mach-O format), but
`scripts/build.sh` installs it as `lua/anxiousvim_native.so`. The extension
is what Neovim's module loader looks for: `require("anxiousvim_native")`
searches `package.cpath` patterns (`lua/?.so`), i.e. the file name must be
`anxiousvim_native.so`. The dynamic loader does not care about extensions —
it reads the file's magic number — so a Mach-O image inside a `.so`-named
file loads fine. The `.so` name is therefore a deliberate convention shared
by both platforms, not a statement about the file format.

## Building

```sh
scripts/build.sh            # release build (default)
scripts/build.sh debug      # debug build
```

The script is runnable from any directory, uses the committed `Cargo.lock`
with `--locked` for reproducibility, pins cargo's target directory to
`$ROOT/target`, verifies the artifact exists, checks its format when
`file(1)` is available, and installs it **atomically** (staged copy +
`mv`) into `lua/anxiousvim_native.so` so a failed run can never leave a
partially written module behind.

If you change dependencies or features in any workspace manifest, regenerate
the lock file once with a plain `cargo build` and commit both files,
otherwise `--locked` will refuse to build.

The repository root holds a **virtual Cargo workspace** — a manifest with no
package of its own. The plugin package lives in `crates/anxiousvim-rs/`, the
native integration-test crate in `crates/native-tests/` (see Testing below).
A plain `cargo build` at the root builds both members;
`cargo build -p anxiousvim-rs` builds only the plugin. The workspace shares
the single `Cargo.lock` at the repository root, and `scripts/build.sh`
selects the plugin package with `-p`, so installing the module never builds
the test crate.

Generated binaries (`*.so`, `*.dylib`, `target/`) are git-ignored and must
not be committed.

## Neovim version compatibility — a build is not a proof

The plugin is compiled against nvim-oxi's `neovim-0-11` feature, which
selects the API/ABI expectations of Neovim 0.11. **A successful `cargo build`
only proves the code compiles; it says nothing about the Neovim binary that
will load it.** Loading the module in a Neovim from another version family can
crash the editor instead of failing cleanly. Observed in this repository:

- Neovim 0.11.6 (Linux, aarch64): all native commands, mappings and the
  floating window work.
- Neovim 0.10.4 (Linux, aarch64): the editor **aborts** (SIGABRT, non-unwinding
  Rust panic inside the plugin's command-callback trampoline) as soon as a
  Rust command is invoked.

For that reason `scripts/test.sh` validates that the Neovim it is about to
test belongs to the 0.11.x family and refuses to run otherwise (override:
`ANXIOUSVIM_SKIP_NVIM_VERSION_CHECK=1`; executable override: `NVIM=/path/to/nvim`).

## ELF libraries cannot be loaded into macOS Neovim

A module built on Linux is an **ELF** object; macOS loads **Mach-O** objects.
The two formats have different headers, relocation models and symbol tables,
and their dynamic loaders (`ld.so` vs `dyld`) are not interchangeable:
`dlopen` on macOS rejects an ELF file outright ("invalid load command" /
incompatible-architecture style errors), exactly as the Linux loader rejects a
Mach-O file. There is no compatibility shim. Consequences:

- Build the module **on the OS where it runs** (or cross-compile a matching
  target and copy the artifact to that OS).
- Committing or syncing a Linux-built `lua/anxiousvim_native.so` to a macOS
  machine can never work; each machine must run `scripts/build.sh` locally.
- When a native module fails to load on macOS, check the file format first
  (`file lua/anxiousvim_native.so` must say Mach-O, not ELF).

## The `mlua` feature hazard (why it is not enabled)

nvim-oxi has an optional `mlua` feature. Do **not** enable it while running a
Neovim that bundles its own LuaJIT (the official release tarballs do): the
`mlua` dependency links the plugin against the *system* LuaJIT (e.g. Homebrew's
`/opt/homebrew/opt/luajit/...` on macOS), and because macOS uses two-level
namespace binding the plugin's `lua_*` calls would go to that system copy
while Neovim's `lua_State` was created by its own bundled LuaJIT. Two LuaJIT
runtimes sharing one `lua_State` (different GC heaps) corrupt memory and
segfault — this was the original crash investigated in this project.

Rule: the plugin's LuaJIT and Neovim's LuaJIT must be the *same instance*.
With the `mlua` feature off, the plugin has no LuaJIT dependency of its own
and binds to whatever LuaJIT the running Neovim provides — correct for any
Neovim build. If `mlua` is ever needed, re-enable the feature **together with**
switching to a Neovim that dynamically links the same system LuaJIT (e.g.
Homebrew's `neovim` formula) and verify with
`otool -L <nvim> | grep luajit` matching `otool -L lua/anxiousvim_native.so`.

## Testing

```sh
scripts/build.sh          # build + install the module first
scripts/test.sh           # full suite, including tests/native_test.lua
NVIM=/path/to/nvim scripts/test.sh   # choose the Neovim executable
```

See `tests/README.md` for the runner's isolation model and result checking.

The workspace member `crates/native-tests/` (package `anxiousvim_native_tests`) is
the scaffold for moving these tests to Rust: test functions annotated with
`#[nvim_oxi::test]` are compiled into a cdylib that
`cargo test -p anxiousvim_native_tests` loads into a headless Neovim (the
crate's `build.rs` runs `nvim_oxi::tests::build()`, which compiles the test
library into `target/nvim_oxi_tests/`). The crate is deliberately empty for
now — tests migrate from the Lua suites incrementally. Until its first test
function exists, its `nvim-oxi` dependency produces a harmless
`unused_dependencies` build warning.

## Platforms and versions actually tested

| Platform              | Neovim | Rust (edition 2024) | Result                          |
| --------------------- | ------ | ------------------- | ------------------------------- |
| Linux aarch64 (Debian 13 sandbox) | 0.11.6 | rustc 1.100.1 | Full suite passes (11 native tests) |
| Linux aarch64 (Debian 13 sandbox) | 0.10.4 | rustc 1.100.1 | **Rejected by the version check**; with the check waived, the editor aborts on Rust command invocation |
| macOS aarch64         | —      | —                   | **Not tested.** Development happens in a Linux sandbox; the macOS build configuration (`.cargo/config.toml`, dylib naming) exists but no macOS Neovim run was performed from this environment. Do not assume macOS behaviour from Linux results. |