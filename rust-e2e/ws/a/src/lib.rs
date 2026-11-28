pub fn a() -> usize {
    itoa::Buffer::new().format(1u8).len()
}
