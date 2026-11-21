// The tagged allocator.
//
// HWAddressSanitizer has no redzones and no quarantine. Instead of poisoning
// memory, it gives every allocation a random tag and stores that tag in the
// shadow; a pointer carries the tag in its high bits, and an access is only
// allowed when the two agree.
//
// Three consequences follow directly from upstream's design:
//
//   - freeing an object re-tags its memory with a *different* tag, so any
//     stale pointer into freed memory now mismatches and the use-after-free is
//     caught. Upstream calls this `tag_in_free`.
//   - an overflow into a neighbouring allocation lands on a granule with a
//     different tag, so it is caught as well, provided the neighbouring object
//     has a different tag.
//   - a write that stays inside the *last* granule of an object cannot be
//     caught by the tag check, because the whole granule carries one tag.
//     Upstream therefore fills the tail of the last granule with a random
//     "tail magic" pattern and verifies it when the object is freed, which
//     turns a silent intra-granule overflow into an
//     `allocation-tail-overwritten` report.

///|
/// Metadata the sanitizer keeps for one heap allocation.
#derive(Debug)
pub(all) struct Chunk {
  /// First byte of the user-visible region.
  user_beg : Int64
  /// Byte count the caller asked for.
  size : Int64
  /// `size` rounded up to the tagging granularity.
  tagged_size : Int64
  /// The tag every pointer into this chunk carries.
  tag : Int32
  /// True while the chunk is live.
  mut allocated : Bool
  alloc_stack : StackTrace
  mut free_stack : StackTrace?
  alloc_tid : Int32
  mut free_tid : Int32
}

///|
/// True when `addr` falls inside the user-visible region of the chunk.
pub fn Chunk::contains_user(self : Chunk, addr : Int64) -> Bool {
  addr >= self.user_beg && addr < self.user_beg + self.size
}

///|
/// True when `addr` falls anywhere inside the chunk, padding included.
pub fn Chunk::contains(self : Chunk, addr : Int64) -> Bool {
  addr >= self.user_beg && addr < self.user_beg + self.tagged_size
}

///|
/// Rebuild the sorted chunk index used for interior-pointer lookup.
fn Runtime::reindex_chunks(self : Runtime) -> Unit {
  if !self.chunks_dirty {
    return
  }
  let keys : Array[Int64] = [ for k in self.chunks.keys() => k ]
  keys.sort()
  self.sorted_begs = keys
  self.chunks_dirty = false
}

///|
/// Find the chunk whose user region contains `addr`.
pub fn Runtime::find_chunk(self : Runtime, addr : Int64) -> Chunk? {
  match self.user_index.get(addr) {
    Some(beg) => return self.chunks.get(beg)
    None => ()
  }
  self.reindex_chunks()
  let keys = self.sorted_begs
  let mut lo = 0
  let mut hi = keys.length() - 1
  let mut best = -1
  while lo <= hi {
    let mid = (lo + hi) / 2
    if keys[mid] <= addr {
      best = mid
      lo = lo + 1
    } else {
      hi = mid - 1
    }
  }
  if best < 0 {
    return None
  }
  match self.chunks.get(keys[best]) {
    Some(chunk) => if chunk.contains(addr) { Some(chunk) } else { None }
    None => None
  }
}

///|
/// Look up a chunk by the exact pointer handed to the caller.
pub fn Runtime::chunk_at(self : Runtime, user_beg : Int64) -> Chunk? {
  match self.user_index.get(user_beg) {
    Some(beg) => self.chunks.get(beg)
    None => None
  }
}

///|
/// Take a region of `size` bytes for a new allocation.
///
/// HWAddressSanitizer aligns every object to the tagging granularity, so that
/// an object never shares a granule with another one.
fn Runtime::take_region(
  self : Runtime,
  size : Int64,
  alignment : Int64,
) -> Int64 {
  let align = if alignment > SHADOW_GRANULARITY {
    alignment
  } else {
    SHADOW_GRANULARITY
  }
  if self.mem.mode() is Native {
    // On native targets the sanitized heap *is* process memory: take the region
    // from the C allocator so that tagged addresses are genuine pointers.
    return @nativemem.aligned_alloc(align, size)
  }
  let beg = round_up_to(self.next_alloc, align)
  self.next_alloc = beg + size
  beg
}

///|
/// Allocate `size` bytes and return the *tagged* pointer.
///
/// The returned pointer carries the tag of the allocation in its high bits,
/// exactly like a pointer produced by hardware address tagging.
pub fn Runtime::allocate(
  self : Runtime,
  size : Int64,
  alignment~ : Int64 = SHADOW_GRANULARITY,
) -> Int64 raise HwasanError {
  ensure_init()
  if size < 0L {
    self.report_error(OutOfMemory, 0L, 0, Unknown, extra=[
      "requested allocation size is negative: \{size}",
    ])
    return 0L
  }
  let mut size = size
  if size == 0L {
    size = 1L
  }
  if size > MAX_ALLOWED_MALLOC_SIZE {
    self.report_error(OutOfMemory, 0L, 0, Unknown, extra=[
      "requested allocation size 0x\{size.to_string(radix=16)} exceeds maximum supported size",
    ])
    return 0L
  }
  let tagged_size = round_up_to(size, SHADOW_GRANULARITY)
  let beg = self.take_region(tagged_size, alignment)
  if beg == 0L {
    self.report_error(OutOfMemory, 0L, 0, Unknown, extra=[
      "allocator is out of memory trying to allocate 0x\{tagged_size.to_string(radix=16)} bytes",
    ])
    return 0L
  }
  self.mem.map_region(beg, tagged_size)
  // Upstream fills the whole rounded-up region first and writes the tail magic
  // over its end afterwards, so the magic always survives the fill.
  if self.options.max_malloc_fill_size > 0 {
    let fill_len = if tagged_size < self.options.max_malloc_fill_size.to_int64() {
      tagged_size
    } else {
      self.options.max_malloc_fill_size.to_int64()
    }
    self.mem.fill(beg, fill_len, self.options.malloc_fill_byte)
  }
  // The tail magic covers the bytes between the requested size and the end of
  // the last granule, except for the very last byte, which carries the short
  // granule's tag.
  let tail_len = tagged_size - size
  if tail_len > 0L {
    let magic = self.tail_magic
    let mut i = 0L
    while i < tail_len - 1L {
      self.mem.write8(beg + size + i, magic[i.to_int()].to_int())
      i = i + 1L
    }
    self.mem.write8(beg + tagged_size - 1L, 0)
  }
  // Tag the memory the way upstream does: the granules an object fully covers
  // hold its tag, and the trailing partial granule holds the size of its valid
  // prefix while its tag lives in the last byte of the granule.
  let full = round_down_to(size, SHADOW_GRANULARITY)
  let rest = size - full
  let stack = self.capture_stack()
  let tagging = self.options.tag_in_malloc &&
    self.allocator_tagging_enabled &&
    self.malloc_bisect(stack, size)
  let tag = if tagging { self.next_tag() } else { 0 }
  if tagging {
    if full > 0L {
      self.shadow.set_range(beg, full, tag)
    }
    if rest > 0L {
      self.shadow.set(beg + full, short_granule_size(rest))
      self.mem.write8(beg + full + SHADOW_GRANULARITY - 1L, tag)
    }
  } else {
    // Tagging cannot be skipped completely: upstream tags the region with
    // zeros so that an untagged pointer still matches.
    self.shadow.set_range(beg, tagged_size, 0)
  }
  let chunk : Chunk = {
    user_beg: beg,
    size,
    tagged_size,
    tag,
    allocated: true,
    alloc_stack: stack,
    free_stack: None,
    alloc_tid: self.current_tid(),
    free_tid: 0,
  }
  self.chunks.set(beg, chunk)
  self.user_index.set(beg, beg)
  self.chunks_dirty = true
  self.stats.n_malloc = self.stats.n_malloc + 1L
  self.stats.live_bytes = self.stats.live_bytes + size
  self.stats.total_allocated_bytes = self.stats.total_allocated_bytes + size
  if self.stats.live_bytes > self.stats.peak_live_bytes {
    self.stats.peak_live_bytes = self.stats.live_bytes
  }
  self.record_allocation(chunk)
  // The caller receives a pointer that already carries the tag.
  tag_ptr(beg, tag)
}

///|
/// Free a tagged pointer.
///
/// The pointer's tag must match the tag the memory currently carries;
/// otherwise the pointer does not own the memory and the free is invalid. The
/// tail magic is verified first, so that a write past the end of the object
/// but inside its last granule is reported. The memory is then re-tagged with a
/// fresh tag, so that stale pointers into it are detected on their next use.
pub fn Runtime::free(
  self : Runtime,
  tagged_ptr : Int64,
) -> Unit raise HwasanError {
  ensure_init()
  if tagged_ptr == 0L {
    return
  }
  let beg = untag(tagged_ptr)
  let ptr_tag = tag_of(tagged_ptr)
  let chunk = match self.chunk_at(beg) {
    Some(c) => c
    None => {
      self.report_invalid_free(beg, "free")
      return
    }
  }
  if !chunk.allocated {
    self.report_error(InvalidFree, beg, 0, Write, extra=[
      "double free of a chunk that was already freed by thread T\{chunk.free_tid}",
    ])
    return
  }
  // The pointer's tag must match the tag the memory carries. Upstream applies
  // the same possibly-short rule here, so that freeing a small object whose
  // shadow holds the size of its valid prefix still works.
  let mem_tag = self.shadow.get(beg)
  let short_tag = self.mem.read8(granule_start(beg) + SHADOW_GRANULARITY - 1L)
  if !possibly_short_tag_matches(
      mem_tag,
      ptr_tag,
      granule_offset(beg),
      1L,
      short_tag,
    ) {
    self.report_error(InvalidFree, beg, 0, Write, extra=[
      "free of a pointer whose tag 0x\{hex2(ptr_tag)} does not match the memory tag 0x\{hex2(mem_tag)}",
    ])
    return
  }
  // Verify the tail magic, which detects writes that stayed inside the last
  // granule of the object.
  self.check_tail_magic(chunk, ptr_tag)
  self.stats.n_free = self.stats.n_free + 1L
  self.stats.live_bytes = self.stats.live_bytes - chunk.size
  if self.options.max_free_fill_size > 0 {
    let fill_len = if chunk.size < self.options.max_free_fill_size.to_int64() {
      chunk.size
    } else {
      self.options.max_free_fill_size.to_int64()
    }
    self.mem.fill(chunk.user_beg, fill_len, self.options.free_fill_byte)
  }
  // Re-tag the freed memory so that stale pointers into it are detected.
  // Upstream writes the new tag over the whole region, so a stale pointer
  // carrying the old tag mismatches on its next use.
  if self.options.tag_in_free &&
    self.allocator_tagging_enabled &&
    self.malloc_bisect(self.capture_stack(), 0L) {
    let free_tag = self.next_free_tag(ptr_tag)
    self.shadow.set_range(chunk.user_beg, chunk.tagged_size, free_tag)
  }
  chunk.allocated = false
  chunk.free_stack = Some(self.capture_stack())
  chunk.free_tid = self.current_tid()
  self.record_free(beg)
}

///|
/// Verify the tail magic of a chunk.
///
/// Upstream calls this `free_checks_tail_magic`: the bytes between the end of
/// the object and the end of its last granule hold a random pattern, so a
/// write that landed there is detected when the object is freed.
fn Runtime::check_tail_magic(
  self : Runtime,
  chunk : Chunk,
  ptr_tag : Int32,
) -> Unit raise HwasanError {
  if !self.options.free_checks_tail_magic {
    return
  }
  let tail_size = chunk.tagged_size - chunk.size - 1L
  if tail_size <= 0L {
    return
  }
  let magic = self.tail_magic
  let tail_beg = chunk.user_beg + chunk.size
  let mut i = 0L
  while i < tail_size {
    let actual = self.mem.read8(tail_beg + i)
    let expected = magic[i.to_int()].to_int()
    if actual != expected {
      self.report_error(AllocationTailOverwritten, chunk.user_beg, 0, Write, extra=[
        "the tail of the allocation was overwritten at offset \{i} past the end of the object",
        "expected byte 0x\{hex2(expected)}, found 0x\{hex2(actual)}",
      ])
      return
    }
    i = i + 1L
  }
  // The last byte of the granule holds the short granule's tag and must
  // match the tag the pointer carries.
  let short_tag = self.mem.read8(chunk.user_beg + chunk.tagged_size - 1L)
  if short_tag != ptr_tag {
    self.report_error(AllocationTailOverwritten, chunk.user_beg, 0, Write, extra=[
      "the last byte of the allocation's last granule was overwritten",
      "expected tag 0x\{hex2(ptr_tag)}, found 0x\{hex2(short_tag)}",
    ])
  }
}

///|
/// Draw a tag for freed memory.
///
/// Upstream always uses the full tag byte here and avoids short-granule-sized
/// tags, because a freed granule is not a short granule and its shadow byte
/// must not be mistaken for one.
fn Runtime::next_free_tag(self : Runtime, ptr_tag : Int32) -> Int32 {
  let info = self.register_current_thread()
  let mut tag = 0
  while tag < SHADOW_GRANULARITY.to_int() || tag == ptr_tag {
    tag = if self.options.random_tags {
      info.tags.next(8)
    } else {
      info.tags.next_counter(8)
    }
  }
  tag
}

///|
/// Decide whether an allocation belongs to the bisection range.
///
/// Upstream lets a developer narrow the set of tagged allocations down to the
/// ones that can actually cause the bug: an allocation is only tagged when the
/// hash of its size and stack trace falls into the range. With the default
/// range of `[0, 0]` every allocation is tagged.
pub fn Runtime::malloc_bisect(
  self : Runtime,
  stack : StackTrace,
  orig_size : Int64,
) -> Bool {
  let left = self.options.malloc_bisect_left
  let right = self.options.malloc_bisect_right
  if left == 0L && right == 0L {
    return true
  }
  let h = malloc_hash(stack, orig_size)
  if h < left || h > right {
    return false
  }
  if self.options.malloc_bisect_dump {
    self.output.push("[alloc] \{h} \{orig_size}")
  }
  true
}

///|
/// Report a free of a pointer the allocator does not own.
fn Runtime::report_invalid_free(
  self : Runtime,
  addr : Int64,
  operation : String,
) -> Unit raise HwasanError {
  let extra = match self.find_chunk(addr) {
    Some(chunk) =>
      [
        "\{operation} on an interior pointer: address is \{addr - chunk.user_beg} bytes inside a \{chunk.size}-byte region [\{hex(chunk.user_beg)}, \{hex(chunk.user_beg + chunk.size)})",
      ]
    None =>
      [
        "\{operation} on address \{hex(addr)} which was not produced by the sanitizer's allocator",
      ]
  }
  self.report_error(InvalidFree, addr, 0, Write, extra~)
}

///|
/// Largest allocation the sanitizer serves.
pub const MAX_ALLOWED_MALLOC_SIZE : Int64 = 1099511627776L

///|
/// Record an allocation in the calling thread's history.
fn Runtime::record_allocation(self : Runtime, chunk : Chunk) -> Unit {
  let info = self.register_current_thread()
  let record : HeapRecord = {
    tagged_addr: tag_ptr(chunk.user_beg, chunk.tag),
    size: chunk.size,
    tag: chunk.tag,
    alloc_stack: chunk.alloc_stack,
    free_stack: None,
    alloc_tid: chunk.alloc_tid,
    free_tid: 0,
  }
  info.history.push(record)
  let limit = self.options.heap_history_size
  if limit > 0 {
    while info.history.length() > limit {
      let _ = info.history.remove(0)
      ()
    }
  }
}

///|
/// Mark the newest matching allocation record as freed.
fn Runtime::record_free(self : Runtime, addr : Int64) -> Unit {
  let info = self.register_current_thread()
  let mut i = info.history.length() - 1
  while i >= 0 {
    let record = info.history[i]
    if untag(record.tagged_addr) == addr && record.free_stack is None {
      info.history[i].free_stack = Some(self.capture_stack())
      info.history[i].free_tid = self.current_tid()
      break
    }
    i = i - 1
  }
}

///|
/// Find the history record describing `addr`, if any.
pub fn Runtime::find_heap_record(self : Runtime, addr : Int64) -> HeapRecord? {
  for (_, info) in self.threads {
    for record in info.history {
      if untag(record.tagged_addr) == addr {
        return Some(record)
      }
    }
  }
  None
}

///|
/// Number of live (not yet freed) chunks.
pub fn Runtime::live_chunk_count(self : Runtime) -> Int32 {
  let mut n = 0
  for (_, chunk) in self.chunks {
    if chunk.allocated {
      n = n + 1
    }
  }
  n
}
