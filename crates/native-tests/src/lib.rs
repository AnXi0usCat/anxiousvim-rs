use nvim_oxi::{api};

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
