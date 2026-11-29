fn main() {
    let mut int = itoa::Buffer::new();
    let mut float = ryu::Buffer::new();
    println!("wr-hello {} {}", int.format(42u32), float.format(1.5f64));
}

#[cfg(test)]
mod tests {
    #[test]
    fn rng_in_range() {
        assert!(fastrand::u8(0..10) < 10);
    }
}
