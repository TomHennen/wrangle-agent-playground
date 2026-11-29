fn main() {
    let mut int = itoa::Buffer::new();
    println!("{}", int.format(7u32));
}
