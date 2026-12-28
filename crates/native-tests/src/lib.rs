use nvim_oxi::{api, mlua};

#[nvim_oxi::test]
fn variable_round_trip() {
    api::set_var("anx_test_answer", 42).unwrap();
    let value: i32 = api::get_var("anx_test_answer").unwrap();
    assert_eq!(value, 42);
    api::del_var("anx_test_answer").unwrap();
    assert!(api::get_var::<i32>("anx_test_answer").is_err());
}

#[nvim_oxi::test]
fn buffer_round_trip() {
    let mut buf = api::get_current_buf();
    buf.set_lines(.., true, ["alpha", "beta"]).unwrap();
    let lines: Vec<_> = buf
        .get_lines(.., true)
        .unwrap()
        .map(|s| s.to_string())
        .collect();
    assert_eq!(lines, ["alpha", "beta"]);
    api::command("setlocal nomodified").unwrap();
}

#[nvim_oxi::test]
fn shared_lua_state() {
    let lua = mlua::lua();
    api::set_var("anx_test_shared", 40).unwrap();
    lua.load("vim.g.anx_test_shared = vim.g.anx_test_shared + 2")
        .exec()
        .unwrap();
    let value: i32 = api::get_var("anx_test_shared").unwrap();
    assert_eq!(value, 42);
}

#[nvim_oxi::test]
fn lua_calls_rust() {
    let lua = mlua::lua();
    let f = lua.create_function(|_, n: i32| Ok(n + 1)).unwrap();
    lua.globals().set("anx_inc", f).unwrap();
    assert_eq!(lua.load("return anx_inc(41)").eval::<i32>().unwrap(), 42);
}

#[nvim_oxi::test]
fn callback_retains_state() {
    let lua = mlua::lua();
    let mut count = 0_i32;
    let f = lua
        .create_function_mut(move |_, ()| {
            count += 1;
            Ok(count)
        })
        .unwrap();
    lua.globals().set("anx_next", f).unwrap();
    lua.load("assert(anx_next() == 1); collectgarbage(); assert(anx_next() == 2)")
        .exec()
        .unwrap();
}

#[nvim_oxi::test]
fn production_counter() {
    mlua::lua()
        .load(
            r#"
            local root = assert(vim.env.ANXIOUSVIM_TEST_ROOT)
            assert(vim.env.ANXIOUSVIM_CORE_ONLY == "1")
            vim.opt.runtimepath:prepend(root)
            assert(not package.loaded.anxiousvim_native)
            dofile(root .. "/init.lua")
            assert(vim.g.anxiousvim_native_loaded == true)
            assert(vim.g.anxiousvim_plugins_configured ~= true)
            assert(vim.fn.exists(":RustCount") == 2)
            for i = 1, 2 do
                vim.cmd("messages clear")
                vim.cmd("RustCount")
                local out = vim.fn.execute("messages")
                assert(out:match("Counter: " .. i .. "%s*$"), out)
            end
            "#,
        )
        .exec()
        .unwrap();
}

