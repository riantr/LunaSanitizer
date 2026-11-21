///|
/// Render an address the way sanitizer reports do.
pub fn hex(addr : Int64) -> String {
  "0x\{addr.to_string(radix=16)}"
}

///|
/// Render a byte as two hex digits, the way the tag dumps do.
pub fn hex2(value : Int32) -> String {
  let digits = "0123456789abcdef"
  let hi = (value >> 4) & 0xf
  let lo = value & 0xf
  digits[hi:hi + 1].to_owned() + digits[lo:lo + 1].to_owned()
}

///|
/// Render a four bit tag the way the tag dumps do.
pub fn hex1(value : Int32) -> String {
  let digits = "0123456789abcdef"
  let n = value & 0xf
  digits[n:n + 1].to_owned()
}

///|
/// Round `x` up to a multiple of `align`, which must be a power of two.
pub fn round_up_to(x : Int64, align : Int64) -> Int64 {
  (x + align - 1L) & -align
}

///|
/// Round `x` down to a multiple of `align`, which must be a power of two.
pub fn round_down_to(x : Int64, align : Int64) -> Int64 {
  x & -align
}
