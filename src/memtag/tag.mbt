// Pointer tagging.
//
// MemTagSanitizer follows the model of the Arm Memory Tagging Extension: every
// allocation carries a four bit tag, the tag is stored in the shadow memory of
// the object, and every pointer that refers to the object carries the same tag.
// A load or a store is only allowed when the two agree.
//
// AArch64 keeps the tag in the top nibble of the pointer's top byte, so the
// address part of a tagged pointer is bits 55..0. This implementation puts the
// tag in bits 55..52 instead, because MoonBit's `Int64` is signed: keeping the
// tag below bit 56 leaves every tagged pointer positive and makes the bit
// manipulation free of sign-extension surprises. Application addresses live
// below `2^48`, so the address part of a tagged pointer is never disturbed by
// the tag.
//
// The tag space is the four bit space of the hardware, with the value zero
// reserved: it marks memory that carries no tag at all, so an untagged pointer
// can never reach tagged memory and a tagged pointer can never reach untagged
// memory.

///|
/// Bit position of the tag nibble inside a tagged pointer.
pub const TAG_SHIFT : Int32 = 52

///|
/// Number of tag bits used by default. The hardware uses four.
pub const DEFAULT_TAG_BITS : Int32 = 4

///|
/// Mask that keeps only the address part of a tagged pointer.
///
/// The tag lives in bits 55..52, so the address may use bits 51..0.
pub const ADDR_MASK : Int64 = 0x000f_ffff_ffff_ffffL

///|
/// Mask of the tag nibble inside a tagged pointer.
pub const TAG_MASK : Int64 = 0xfL

///|
/// The largest tag the sanitizer hands out. Tag zero is reserved.
pub const MAX_TAG : Int32 = 15

///|
/// The tag carried by a pointer, in `0..15`.
///
/// The shift is arithmetic on `Int64`, but a tagged pointer is always positive,
/// so the masked result is the tag nibble either way.
pub fn tag_of(p : Int64) -> Int32 {
  ((p >> TAG_SHIFT) & TAG_MASK).to_int()
}

///|
/// The address part of a tagged pointer.
pub fn untag(p : Int64) -> Int64 {
  p & ADDR_MASK
}

///|
/// Return `p` with the given tag. The previous tag is lost.
pub fn tag_ptr(p : Int64, tag : Int32) -> Int64 {
  untag(p) | ((tag.to_int64() & TAG_MASK) << TAG_SHIFT)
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
/// with the alloca number. The hardware uses the same construction, so two
/// locals of one frame never share a tag.
pub fn retag(base : Int32, index : Int32) -> Int32 {
  let tag = base ^ index
  if tag == 0 {
    1
  } else {
    tag & MAX_TAG
  }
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
