fn main() {
    let mut int = itoa::Buffer::new();
    println!("wr-bye {}", int.format(7u32));
}
