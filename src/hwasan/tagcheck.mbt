// The tag check.
//
// This is the heart of HWAddressSanitizer: an access is allowed when the tag
// carried by the pointer matches the tag stored in the shadow for the granule
// that is being touched.
//
// Upstream encodes two different things in one shadow byte:
//
//   - for a granule that is fully covered by one allocation, the byte holds
//     the *tag* of that allocation;
//   - for the last, partially covered granule of an allocation, the byte holds
//     the number of *valid bytes* in that granule, and the tag itself is kept
//     in the last byte of the granule in application memory.
//
// Because a tag can also be a small number, the two readings overlap, and
// upstream resolves the ambiguity by accepting a match under either reading.
// `possibly_short_tag_matches` below follows that rule exactly.

///|
/// Decide whether an access of `size` bytes at `offset_in_granule` inside a
/// granule is allowed.
///
/// `mem_tag` is the shadow byte of the granule, `ptr_tag` the tag carried by
/// the pointer, and `short_granule_tag` the byte stored in the last byte of
/// the granule in application memory.
pub fn possibly_short_tag_matches(
  mem_tag : Int32,
  ptr_tag : Int32,
  offset_in_granule : Int64,
  size : Int64,
  short_granule_tag : Int32,
) -> Bool {
  // The plain reading: the shadow holds the tag of the allocation.
  if ptr_tag == mem_tag {
    return true
  }
  // A shadow value of 16 or more is always a plain tag, so the two readings
  // cannot both apply and the access is rejected.
  if mem_tag >= SHADOW_GRANULARITY.to_int() {
    return false
  }
  // The short-granule reading: the shadow holds how many bytes of the
  // granule belong to the allocation. The access must stay inside them.
  if offset_in_granule + size > mem_tag.to_int64() {
    return false
  }
  // And the tag of that allocation is the byte stored in the last byte of the
  // granule in application memory.
  short_granule_tag == ptr_tag
}

///|
/// The shadow value describing a granule that is fully covered by an
/// allocation with the given tag.
pub fn full_granule_tag(tag : Int32) -> Int32 {
  tag
}

///|
/// The shadow value describing the trailing, partially covered granule of an
/// allocation of `size` bytes.
///
/// Upstream stores the *size* of the short granule in the shadow and the tag
/// in the last byte of the granule in application memory, so that a small
/// allocation does not need a whole granule of shadow to describe its tag.
pub fn short_granule_size(size : Int64) -> Int32 {
  size.to_int()
}
