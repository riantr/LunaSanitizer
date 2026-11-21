// Pointer tagging.
//
// HWAddressSanitizer stores a small tag inside every pointer it hands out and
// keeps the same tag in the shadow memory of the object it points to. A load
// or store is only allowed when the two agree.
//
// compiler-rt keeps the tag in the high bits of the pointer: AArch64 uses the
// top byte (TBI, `kAddressTagShift == 56`), x86-64 with LAM starts at bit 57,
// and the x86-64 aliasing mode puts three tag bits at bit 39.
//
// This implementation follows the same idea but places the tag byte in bits
// 55..48, because MoonBit's `Int64` is signed: keeping the tag below bit 56
// leaves every tagged pointer positive and makes the bit manipulation free of
// sign-extension surprises. Application addresses live below `2^48`, so the
// address part of a tagged pointer is never disturbed by the tag.

///|
/// Bit position of the tag byte inside a tagged pointer.
pub const TAG_SHIFT : Int32 = 48

///|
/// Number of tag bits used by default. compiler-rt uses eight on AArch64.
pub const DEFAULT_TAG_BITS : Int32 = 8

///|
/// Mask that keeps only the address part of a tagged pointer.
pub const ADDR_MASK : Int64 = 0x0000ffff_ffff_ffffL

///|
/// Mask of the tag byte inside a tagged pointer.
pub const TAG_BYTE_MASK : Int64 = 0xffL

///|
/// The tag carried by a pointer, in `0..255`.
///
/// The shift is arithmetic on `Int64`, but a tagged pointer is always positive,
/// so the masked result is the tag byte either way.
pub fn tag_of(p : Int64) -> Int32 {
  ((p >> TAG_SHIFT) & TAG_BYTE_MASK).to_int()
}

///|
/// The address part of a tagged pointer.
pub fn untag(p : Int64) -> Int64 {
  p & ADDR_MASK
}

///|
/// Return `p` with the given tag. The previous tag is lost.
pub fn tag_ptr(p : Int64, tag : Int32) -> Int64 {
  untag(p) | ((tag.to_int64() & TAG_BYTE_MASK) << TAG_SHIFT)
}

///|
/// True when the pointer carries a non-zero tag.
pub fn is_tagged(p : Int64) -> Bool {
  tag_of(p) != 0
}

///|
/// Derive the tag of an alloca from the tag of its frame.
///
/// compiler-rt numbers the allocas of a frame and derives their tags from the
/// frame's base tag with `ReTag`, which upstream implements as an exclusive-or
/// with the alloca number.
pub fn retag(base : Int32, index : Int32) -> Int32 {
  base ^ index
}

///|
/// A per-thread source of random tags.
///
/// compiler-rt uses a 32-bit xorshift generator seeded per thread and draws
/// `num_bits` at a time from a refill buffer. The same generator is used here.
#derive(Debug)
pub struct TagGenerator {
  mut state : Int64
  /// Bits still available in the current draw buffer.
  mut buffer : Int64
  /// The counter used when random tags are disabled.
  mut counter : Int64
}

///|
pub fn TagGenerator::new(seed : Int64) -> TagGenerator {
  { state: seed | 1L, buffer: 0L, counter: 0L, }
}

///|
/// xorshift32 step, the generator upstream uses for its random tags.
fn xorshift(state : Int64) -> Int64 {
  let mut s = state
  s = s ^ ((s << 13) & 0xffffffffL)
  s = s ^ (s >> 17)
  s = s ^ ((s << 5) & 0xffffffffL)
  s & 0xffffffffL
}

///|
/// Draw the next random tag.
///
/// The tag is never zero: zero means "untagged" in the shadow and would make
/// every untagged region reachable through a matching pointer.
pub fn TagGenerator::next(self : TagGenerator, bits : Int32) -> Int32 {
  let mask = (1L << bits) - 1L
  let mut tag = 0L
  while tag == 0L {
    // Upstream refills the buffer only once it is exhausted, so the tail of a
    // refill still contributes to the following tags.
    if self.buffer == 0L {
      self.state = xorshift(self.state)
      self.buffer = self.state
    }
    tag = self.buffer & mask
    self.buffer = self.buffer >> bits
  }
  tag.to_int()
}

///|
/// Draw the next tag from a simple counter instead of a random generator.
///
/// This is upstream's `random_tags=0` mode: the tags are then predictable,
/// which makes tests deterministic at the cost of detection accuracy.
pub fn TagGenerator::next_counter(self : TagGenerator, bits : Int32) -> Int32 {
  let mask = (1L << bits) - 1L
  let mut tag = 0L
  while tag == 0L {
    self.counter = self.counter + 1L
    tag = self.counter & mask
  }
  tag.to_int()
}

///|
/// A stable hash of a string, used to derive the base tag of a translation
/// unit's globals the way compiler-rt hashes the file path.
pub fn hash_string(text : String) -> Int64 {
  // FNV-1a, 64 bit.
  let mut h = 0xcbf29ce484222325L
  for ch in text {
    h = h ^ ch.to_int().to_int64()
    h = (h * 0x100000001b3L) & 0x7fff_ffff_ffff_ffffL
  }
  h
}
