//! Native integration tests for the `anxiousvim_native` module.
//!
//! Tests are written with `#[nvim_oxi::test]` (the `test` feature of
//! nvim-oxi): each annotated function is compiled into this cdylib and,
//! when `cargo test` runs, `nvim_oxi` spawns a headless Neovim, loads
//! this library into it and executes the test inside the editor.
//!
//! The crate is deliberately empty for now: this commit only sets up the
//! Cargo workspace and the test crate's build scaffolding. Tests are
//! migrated from the Lua suites in `tests/` incrementally.
