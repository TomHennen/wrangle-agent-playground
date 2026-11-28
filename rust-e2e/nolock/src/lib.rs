include!(concat!(env!("OUT_DIR"), "/generated.rs"));

/// Formats the build-script constant with the one dependency.
pub fn generated() -> String {
    itoa::Buffer::new().format(GENERATED).to_string()
}

#[cfg(test)]
mod tests {
    #[test]
    fn build_script_ran() {
        assert_eq!(super::generated(), "42");
    }
}
