fn helper(value: i32) -> i32 {
    value * 2
}

fn main() {
    let doubled = helper(21);
    println!("{}", doubled);
}