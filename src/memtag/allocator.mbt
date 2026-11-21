// The tagged allocator.
//
// MemTagSanitizer has no redzones and no quarantine in the classic sense.
// Instead of poisoning memory, it gives every allocation a random four bit
// tag and stores that tag in the shadow; a pointer carries the tag in its high
// bits, and an access is only allowed when the two agree.
//
// Three consequences follow directly from the design of the hardware:
//
//   - freeing an object re-tags its memory with a *different* tag, so any
//     stale pointer into freed memory now mismatches and the use-after-free is
//     caught;
//   - a write that runs from one object into the next lands on a granule with
//     a different tag, so it is caught as well;
//   - a write that stays inside the *last* granule of an object cannot be
//     caught by the tag check, because the whole granule carries one tag. The
//     sanitizer therefore fills the tail of the last granule with a random
//     "tail magic" pattern and verifies it when the object is freed, which
//     turns a silent intra-granule overflow into an
//     `allocation-tail-overwritten` report.
//
// Unlike the pointer tagging sanitizer of the sibling package there are no
// "short granules": the hardware tags whole granules only, so a partially
// covered granule simply carries the tag of its allocation.

///|
/// Metadata the sanitizer keeps for one heap allocation.
#derive(Debug)
pub(all) struct Chunk {
  /// First byte of the user-visible region.
  user_beg : Int64
  /// Byte count the caller asked for.
  size : Int64
  /// `size` rounded up to the granule size.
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
      hi = hi - 1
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
/// The hardware requires every tagged object to start on a granule boundary,
/// so that an object never shares a granule with another one.
fn Runtime::take_region(
  self : Runtime,
  size : Int64,
  alignment : Int64,
) -> Int64 {
  let align = if alignment > GRANULE_SIZE { alignment } else { GRANULE_SIZE }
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
/// exactly like a pointer produced by the hardware.
pub fn Runtime::allocate(
  self : Runtime,
  size : Int64,
  alignment~ : Int64 = GRANULE_SIZE,
) -> Int64 raise MemtagError {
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
  let tagged_size = round_up_to(size, GRANULE_SIZE)
  let beg = self.take_region(tagged_size, alignment)
  if beg == 0L {
    self.report_error(OutOfMemory, 0L, 0, Unknown, extra=[
      "allocator is out of memory trying to allocate 0x\{tagged_size.to_string(radix=16)} bytes",
    ])
    return 0L
  }
  self.mem.map_region(beg, tagged_size)
  if self.options.max_malloc_fill_size > 0 {
    let fill_len = if tagged_size < self.options.max_malloc_fill_size.to_int64() {
      tagged_size
    } else {
      self.options.max_malloc_fill_size.to_int64()
    }
    self.mem.fill(beg, fill_len, self.options.malloc_fill_byte)
  }
  // The tail magic covers the bytes between the requested size and the end of
  // the last granule.
  let tail_len = tagged_size - size
  if tail_len > 0L {
    let magic = self.tail_magic
    let mut i = 0L
    while i < tail_len {
      self.mem.write8(beg + size + i, magic[i.to_int()].to_int())
      i = i + 1L
    }
  }
  // Tag the memory the way the hardware does: every granule of the object
  // carries the tag of the allocation.
  let stack = self.capture_stack()
  let tagging = self.options.tag_in_malloc &&
    self.allocator_tagging_enabled &&
    self.malloc_bisect(stack, size)
  let tag = if tagging { self.next_alloc_tag() } else { 0 }
  self.shadow.set_range(beg, tagged_size, tag)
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
/// Allocate `size` zeroed bytes and return the tagged pointer.
pub fn Runtime::calloc(self : Runtime, size : Int64) -> Int64 raise MemtagError {
  let ptr = self.allocate(size)
  if ptr != 0L {
    self.mem.fill(untag(ptr), round_up_to(size, GRANULE_SIZE), 0)
  }
  ptr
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
) -> Unit raise MemtagError {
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
  // The pointer's tag must match the tag the memory carries.
  let mem_tag = self.shadow.get(beg)
  if mem_tag != ptr_tag {
    self.report_error(InvalidFree, beg, 0, Write, extra=[
      "free of a pointer whose tag 0x\{hex1(ptr_tag)} does not match the memory tag 0x\{hex1(mem_tag)}",
    ])
    return
  }
  // Verify the tail magic, which detects writes that stayed inside the last
  // granule of the object.
  self.check_tail_magic(chunk)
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
  // Re-tag the freed memory so that stale pointers into it are detected. The
  // new tag differs from the old one, so a stale pointer mismatches on its
  // next use.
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
  self.quarantine_push(chunk)
}

///|
/// Resize an allocation, as `realloc` does.
///
/// The new allocation carries a fresh tag, so that a stale pointer into the
/// old object cannot reach the new one.
pub fn Runtime::realloc(
  self : Runtime,
  tagged_ptr : Int64,
  size : Int64,
) -> Int64 raise MemtagError {
  ensure_init()
  if tagged_ptr == 0L {
    return self.allocate(size)
  }
  if size == 0L {
    self.free(tagged_ptr)
    return 0L
  }
  let old = match self.chunk_at(untag(tagged_ptr)) {
    Some(c) => c
    None => {
      self.report_invalid_free(untag(tagged_ptr), "realloc")
      return 0L
    }
  }
  let fresh = self.allocate(size)
  if fresh == 0L {
    return 0L
  }
  let n = if old.size < size { old.size } else { size }
  self.mem.copy(untag(fresh), untag(tagged_ptr), n)
  self.free(tagged_ptr)
  fresh
}

///|
/// Verify the tail magic of a chunk.
///
/// The bytes between the end of the object and the end of its last granule
/// hold a random pattern, so a write that landed there is detected when the
/// object is freed.
fn Runtime::check_tail_magic(
  self : Runtime,
  chunk : Chunk,
) -> Unit raise MemtagError {
  if !self.options.check_tail_magic {
    return
  }
  let tail_size = chunk.tagged_size - chunk.size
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
}

///|
/// Draw a tag for freed memory.
///
/// The new tag must differ from the tag the memory carried before, otherwise a
/// stale pointer would still match.
fn Runtime::next_free_tag(self : Runtime, ptr_tag : Int32) -> Int32 {
  let info = self.register_current_thread()
  let bits = self.options.effective_tag_bits()
  let mut tag = 0
  while tag == 0 || tag == ptr_tag {
    tag = if self.options.random_tags {
      info.tags.next(bits)
    } else {
      info.tags.next_counter(bits)
    }
  }
  tag
}

///|
/// Keep a freed chunk around so that a use-after-free can be reported.
///
/// When the quarantine grows past `quarantine_size` the oldest chunk is
/// released: its shadow is cleared and its metadata is dropped.
fn Runtime::quarantine_push(self : Runtime, chunk : Chunk) -> Unit {
  self.quarantine.push(chunk.user_beg)
  self.quarantine_bytes = self.quarantine_bytes + chunk.size
  let limit = self.options.quarantine_size
  if limit <= 0L {
    return
  }
  while self.quarantine_bytes > limit && self.quarantine.length() > 0 {
    let oldest = self.quarantine[0]
    let _ = self.quarantine.remove(0)
    match self.chunks.get(oldest) {
      Some(c) => {
        self.quarantine_bytes = self.quarantine_bytes - c.size
        self.shadow.clear_range(c.user_beg, c.tagged_size)
        self.chunks.remove(oldest)
        self.user_index.remove(oldest)
        self.chunks_dirty = true
      }
      None => ()
    }
  }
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
) -> Unit raise MemtagError {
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
