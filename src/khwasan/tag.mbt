///|
/// A pointer that carries the tag of the allocation it refers to.
///
/// The tag lives in the top byte of the word, exactly like the tagged pointer
/// ABI of arm64 TBI (8 tag bits) and MTE (4 tag bits in bits 59:56). Keeping
/// the tag inside the pointer is what makes a stale pointer detectable: the
/// pointer still carries the tag of the block it was derived from, while the
/// memory it names now carries a different one.
pub type TaggedPtr = Int64

///|
/// Size in bytes of a tag granule: the unit a memory tag applies to.
///
/// 8 bytes matches the shadow granularity of compiler-rt's Hardware
/// AddressSanitizer; 16 bytes matches the arm64 MTE granule.
pub const DEFAULT_GRANULE_SIZE : Int64 = 8L

///|
/// Number of bits a tag occupies by default (4, as in arm64 MTE).
pub const DEFAULT_TAG_BITS : Int32 = 4

///|
/// The tag byte sits above the 56-bit address.
pub const TAG_SHIFT : Int32 = 56

///|
/// Mask covering the address part of a tagged pointer.
pub const ADDRESS_MASK : Int64 = 0x00FFFFFFFFFFFFFFL

///|
/// Mask covering the tag part of a tagged pointer.
pub const TAG_MASK : Int64 = 0xFF00000000000000L

///|
/// Build a tagged pointer from an address and a tag.
pub fn tagged_ptr(addr : Int64, tag : Int32) -> TaggedPtr {
  (addr & ADDRESS_MASK) | ((tag.to_int64() & 0xFF) << TAG_SHIFT)
}

///|
/// The address part of a tagged pointer, without the tag.
pub fn ptr_address(p : TaggedPtr) -> Int64 {
  p & ADDRESS_MASK
}

///|
/// The tag carried by a tagged pointer, 0 when it carries none.
pub fn ptr_tag(p : TaggedPtr) -> Int32 {
  ((p >> TAG_SHIFT) & 0xFF).to_int()
}

///|
/// Move a tagged pointer by `delta` bytes, preserving its tag.
pub fn ptr_offset(p : TaggedPtr, delta : Int64) -> TaggedPtr {
  (p & TAG_MASK) | ((p & ADDRESS_MASK) + delta)
}

///|
/// Replace the tag carried by a tagged pointer.
pub fn ptr_with_tag(p : TaggedPtr, tag : Int32) -> TaggedPtr {
  (p & ADDRESS_MASK) | ((tag.to_int64() & 0xFF) << TAG_SHIFT)
}

///|
/// Total number of tags a tag width allows, including the reserved one.
pub fn tag_space(bits : Int32) -> Int32 {
  1 << bits
}

///|
/// The tag reserved for the sanitizer runtime itself.
///
/// arm64 MTE reserves the top tag of the nibble for the kernel, so that
/// kernel pointers can never be confused with user pointers. The sanitizer
/// keeps the same rule: the reserved tag is never handed out to user
/// allocations.
pub fn reserved_tag(bits : Int32) -> Int32 {
  tag_space(bits) - 1
}

///|
/// Number of tags that may be handed out to user allocations.
pub fn usable_tag_count(bits : Int32) -> Int32 {
  tag_space(bits) - 1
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

///|
/// Render an address the way KASAN does in reports.
pub fn hex(addr : Int64) -> String {
  "0x\{addr.to_string(radix=16)}"
}

///|
/// Render a tag as a two-digit hexadecimal value.
pub fn hex_tag(tag : Int32) -> String {
  let s = tag.to_string(radix=16)
  if s.length() < 2 {
    "0" + s
  } else {
    s
  }
}
