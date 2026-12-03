//! Fixture crate for the cleanroom-ai Rust pack. It exists so the dependency
//! gate has a workspace to check.

/// Formats an integer with `itoa`, without allocating a buffer of its own.
pub fn format(n: u64) -> String {
    let mut buf = itoa::Buffer::new();
    buf.format(n).to_owned()
}
