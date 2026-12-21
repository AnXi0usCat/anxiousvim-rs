use core::iter::Iterator;
use std::{fs, path::PathBuf, process::Command};

use nvim_oxi::{
    self as oxi,
    mlua::{self, Function, Lua, Table},
};

use crate::lua as bridge;

struct PluginSpec {
    repo: &'static str,
    name: Option<&'static str>,
    tag: Option<&'static str>,
    branch: Option<&'static str>,
    dependencies: &'static [&'static str],
}

impl PluginSpec {
    fn to_lua(&self, lua: &Lua) -> mlua::Result<Table> {
        let spec = lua.create_table()?;

        spec.set(1, self.repo)?;
        spec.set("lazy", false)?;

        if let Some(name) = self.name {
            spec.set("name", name)?;
        }

        if let Some(tag) = self.tag {
            spec.set("tag", tag)?;
        }

        if let Some(branch) = self.branch {
            spec.set("branch", branch)?;
        }

        if !self.dependencies.is_empty() {
            let dependencies = lua.create_sequence_from(self.dependencies.iter().copied())?;

            spec.set("dependencies", dependencies)?;
        }

        Ok(spec)
    }
}

fn build_specs(lua: &Lua) -> mlua::Result<Table> {
    let specs = lua.create_table()?;

    for (idx, val) in PLUGINS.iter().enumerate() {
        specs.set(idx + 1, val.to_lua(lua)?)?;
    }

    Ok(specs)
}

fn configure_manager(lua: &Lua) -> oxi::Result<()> {
    let lazy = bridge::require(lua, "lazy")?;

    let setup: Function = lazy.get("setup")?;

    let opts = lua.create_table()?;

    opts.set("spec", build_specs(lua)?)?;

    // Disable automatic update checks.
    let checker = lua.create_table()?;
    checker.set("enabled", false)?;

    opts.set("checker", checker)?;

    // We do not need LuaRocks.
    let rocks = lua.create_table()?;
    rocks.set("enabled", false)?;

    opts.set("rocks", rocks)?;

    // Do not load project-local plugin specifications.
    opts.set("local_spec", false)?;

    // Our Rust configuration requires a rebuild,
    // rather than automatic configuration reloading.
    let change_detection = lua.create_table()?;
    change_detection.set("enabled", false)?;

    opts.set("change_detection", change_detection)?;

    setup.call::<()>(opts)?;

    Ok(())
}

fn bootstrap(lua: &Lua) -> oxi::Result<()> {
    let vim = bridge::vim(lua)?;

    let functions: Table = vim.get("fn")?;

    let stdpath: Function = functions.get("stdpath")?;

    let data_dir: String = stdpath.call("data")?;

    let lazy_path = PathBuf::from(data_dir).join("lazy").join("lazy.nvim");

    let entrypoint = lazy_path.join("lua").join("lazy").join("init.lua");

    if !entrypoint.is_file() {
        install(&lazy_path)?;
    }

    // Add lazy.nvim to Neovim's runtime search path.
    let opt: Table = vim.get("opt")?;

    let runtimepath: Table = opt.get("rtp")?;

    let prepend: Function = runtimepath.get("prepend")?;

    let path = lazy_path.to_string_lossy().into_owned();

    prepend.call::<()>((runtimepath, path))?;

    Ok(())
}

pub fn setup(lua: &Lua) -> oxi::Result<()> {
    bootstrap(&lua)?;

    configure_manager(&lua)?;

    Ok(())
}

fn install(path: &std::path::Path) -> oxi::Result<()> {
    if path.exists() {
        return Err(nvim_oxi::mlua::Error::RuntimeError(format!(
            "Incomplete lazy.nvim installation: {}",
            path.display()
        ))
        .into());
    }

    if let Some(path) = path.parent() {
        fs::create_dir_all(path).map_err(nvim_oxi::mlua::Error::external)?;
    }

    let output = Command::new("git")
        .args([
            "clone",
            "--filter=blob:none",
            "--branch=stable",
            "https://github.com/folke/lazy.nvim.git",
        ])
        .arg(path)
        .output()
        .map_err(nvim_oxi::mlua::Error::external)?;

    if !output.status.success() {
        return Err(nvim_oxi::mlua::Error::RuntimeError(format!(
            "Failed to install lazy.nvim: {}",
            String::from_utf8_lossy(&output.stderr)
        ))
        .into());
    }

    Ok(())
}

const PLUGINS: &[PluginSpec] = &[
    PluginSpec {
        repo: "rose-pine/neovim",
        name: Some("rose-pine"),
        tag: Some("v3.0.1"),
        branch: None,
        dependencies: &[],
    },
    PluginSpec {
        repo: "nvim-telescope/telescope.nvim",
        name: None,
        tag: Some("v0.2.0"),
        branch: None,
        dependencies: &["nvim-lua/plenary.nvim"],
    },
    PluginSpec {
        repo: "nvim-neo-tree/neo-tree.nvim",
        name: None,
        tag: None,
        branch: Some("v3.x"),
        dependencies: &[
            "nvim-lua/plenary.nvim",
            "nvim-tree/nvim-web-devicons",
            "MunifTanjim/nui.nvim",
        ],
    },
    PluginSpec {
        repo: "akinsho/bufferline.nvim",
        name: None,
        tag: Some("v4.9.1"),
        branch: None,
        dependencies: &["nvim-tree/nvim-web-devicons"],
    },
    PluginSpec {
        repo: "akinsho/toggleterm.nvim",
        name: None,
        tag: Some("v2.13.1"),
        branch: None,
        dependencies: &[],
    },
    PluginSpec {
        repo: "mbbill/undotree",
        name: None,
        tag: None,
        branch: None,
        dependencies: &[],
    },
];
