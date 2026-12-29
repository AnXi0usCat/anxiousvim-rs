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

/// Returns the directory name lazy.nvim uses for each plugin: the explicit
/// `name` override, or the repository basename otherwise.
fn plugin_dir_name(spec: &PluginSpec) -> &'static str {
    match spec.name {
        Some(name) => name,
        None => repo_basename(spec.repo),
    }
}

fn repo_basename(repo: &'static str) -> &'static str {
    match repo.rfind('/') {
        Some(idx) => &repo[idx + 1..],
        None => repo,
    }
}

/// Every directory expected under `<data>/lazy` once bootstrap succeeded:
/// the top-level plugins plus all transitive dependencies.
fn expected_plugin_dirs() -> Vec<&'static str> {
    let mut dirs: Vec<&'static str> = Vec::new();

    for spec in PLUGINS {
        let push = |name: &'static str, dirs: &mut Vec<&'static str>| {
            if !dirs.contains(&name) {
                dirs.push(name);
            }
        };

        push(plugin_dir_name(spec), &mut dirs);

        for dep in spec.dependencies {
            push(repo_basename(dep), &mut dirs);
        }
    }

    dirs
}

/// lazy.nvim reports failed downloads through its own notifications rather
/// than an error, so verify afterwards that every declared plugin actually
/// landed on disk. A missing directory means the phase-2 `require`s below
/// would fail with a cryptic module-not-found error instead.
fn verify(lua: &Lua) -> oxi::Result<()> {
    let vim = bridge::vim(lua)?;

    let functions: Table = vim.get("fn")?;

    let stdpath: Function = functions.get("stdpath")?;

    let data_dir: String = stdpath.call("data")?;

    let lazy_dir = PathBuf::from(data_dir).join("lazy");

    let missing: Vec<&str> = expected_plugin_dirs()
        .iter()
        .copied()
        .filter(|name| !lazy_dir.join(name).is_dir())
        .collect();

    if !missing.is_empty() {
        return Err(nvim_oxi::mlua::Error::RuntimeError(format!(
            "plugins missing after bootstrap: {}. Check the network connection and restart Neovim to retry.",
            missing.join(", ")
        ))
        .into());
    }

    Ok(())
}

pub fn setup(lua: &Lua) -> oxi::Result<()> {
    bootstrap(&lua)?;

    configure_manager(&lua)?;

    verify(&lua)?;

    Ok(())
}

fn install(path: &std::path::Path) -> oxi::Result<()> {
    // The parent directory is ours to create; `git clone` creates the target
    // itself, so a failed clone must never leave a pre-created empty one.
    if let Some(parent) = path.parent() {
        fs::create_dir_all(parent).map_err(nvim_oxi::mlua::Error::external)?;
    }

    if path.exists() {
        // A leftover directory without a git checkout is debris from an
        // earlier failed clone (git leaves a partial directory behind when
        // the transfer breaks). Remove it so this retry can proceed; without
        // this, every subsequent start would refuse to repair the state.
        if !path.join(".git").exists() {
            nvim_oxi::api::err_writeln(&format!(
                "anxiousvim-rs: removing incomplete lazy.nvim directory: {}",
                path.display()
            ));

            fs::remove_dir_all(path).map_err(nvim_oxi::mlua::Error::external)?;
        } else {
            return Err(nvim_oxi::mlua::Error::RuntimeError(format!(
                "lazy.nvim checkout at {} is incomplete (lua/lazy/init.lua missing). Repair it with \
                 'git -C {} checkout stable' or remove the directory and restart Neovim.",
                path.display(),
                path.display()
            ))
            .into());
        }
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
        .map_err(|err| {
            nvim_oxi::mlua::Error::external(format!(
                "failed to run 'git clone' for lazy.nvim: {err} (is git installed and on PATH?)"
            ))
        })?;

    if !output.status.success() {
        // Remove the partial clone so the next start retries from scratch.
        let _ = fs::remove_dir_all(path);

        let stderr = String::from_utf8_lossy(&output.stderr).trim().to_string();

        let status = match output.status.code() {
            Some(code) => format!("exit {code}"),
            None => "terminated by signal".to_string(),
        };

        return Err(nvim_oxi::mlua::Error::RuntimeError(format!(
            "failed to clone lazy.nvim ({status}): {stderr}"
        ))
        .into());
    }

    Ok(())
}

pub(crate) fn publish_catalog() -> oxi::Result<()> {
    use std::collections::BTreeMap;
    let mut repos = BTreeMap::new();
    repos.insert("lazy.nvim", "folke/lazy.nvim");
    for spec in PLUGINS {
        let top = std::iter::once((plugin_dir_name(spec), spec.repo));
        let deps = spec.dependencies.iter().map(|&r| (repo_basename(r), r));
        for (name, repo) in top.chain(deps) {
            if let Some(previous) = repos.insert(name, repo) {
                if previous != repo {
                    return Err(mlua::Error::RuntimeError(format!(
                        "conflicting plugin name {name} for {previous} and {repo}"
                    ))
                    .into());
                }
            }
        }
    }
    let lua = mlua::lua();
    let catalog = lua.create_table_from(repos)?;
    lua.globals().set("anxiousvim_catalog", catalog)?;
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
    PluginSpec {
        repo: "neovim/nvim-lspconfig",
        name: None,
        tag: Some("v2.4.0"),
        branch: None,
        dependencies: &[],
    },
    PluginSpec {
        repo: "mason-org/mason.nvim",
        name: None,
        tag: Some("v2.0.1"),
        branch: None,
        dependencies: &[],
    },
    PluginSpec {
        repo: "mason-org/mason-lspconfig.nvim",
        name: None,
        tag: Some("v2.1.0"),
        branch: None,
        dependencies: &["mason-org/mason.nvim", "neovim/nvim-lspconfig"],
    },
    PluginSpec {
        repo: "L3MON4D3/LuaSnip",
        name: None,
        tag: Some("v2.4.0"),
        branch: None,
        dependencies: &[],
    },
    PluginSpec {
        repo: "hrsh7th/nvim-cmp",
        name: None,
        tag: Some("v0.0.2"),
        branch: None,
        dependencies: &[
            "hrsh7th/cmp-nvim-lsp",
            "hrsh7th/cmp-buffer",
            "hrsh7th/cmp-path",
            "saadparwaiz1/cmp_luasnip",
            "L3MON4D3/LuaSnip",
        ],
    },
    PluginSpec {
        repo: "nvim-treesitter/nvim-treesitter",
        name: None,
        tag: None,
        branch: Some("master"),
        dependencies: &[],
    },
];
