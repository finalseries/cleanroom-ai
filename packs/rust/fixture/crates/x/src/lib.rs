//! Fixture crate for the cleanroom-ai Rust pack. It exists so the dependency
//! gate has a workspace to check.

/// Formats an integer with `itoa`.
pub fn format(n: u64) -> String {
    let mut buf = itoa::Buffer::new();
    buf.format(n).to_owned()
}

/// Returns the number of decimal digits in `n`.
pub fn digits(n: u64) -> usize {
    format(n).len()
}
