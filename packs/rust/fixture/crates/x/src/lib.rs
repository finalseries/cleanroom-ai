//! Fixture crate for the cleanroom-ai Rust pack. It exists so the dependency
//! gate has a workspace to check.

/// Formats an integer with `itoa`.
pub fn format(n: u64) -> String {
    let mut buf = itoa::Buffer::new();
    buf.format(n).to_owned()
}

/// Parses a count. The spec does not say what an empty input means.
pub fn parse_count(input: &str) -> u64 {
    if input.is_empty() {
        todo!("GAP-01")
    }
    input.parse().unwrap_or(0)
}
