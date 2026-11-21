///|
/// Largest allocation the sanitizer serves before reporting an invalid size.
pub const MAX_ALLOWED_MALLOC_SIZE : Int64 = 1099511627776L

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
/// Find the chunk whose allocation contains `addr`, redzones included.
///
/// This is what lets a report explain an arbitrary interior pointer.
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
      lo = mid + 1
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
/// Pick a fresh allocation tag.
///
/// `avoid` names a tag that must not be handed out, which keeps a recycled
/// address from inheriting the tag of its previous occupant: a stale pointer
/// into that address then always mismatches, instead of escaping detection
/// with probability 1/tag_space.
pub fn Runtime::pick_tag(self : Runtime, avoid : Int32) -> Int32 {
  let space = usable_tag_count(self.options.tag_bits)
  if space <= 1 {
    return 0
  }
  let raw = (@nativemem.random() & 0x7fffffffL).to_int() % space
  let tag = if raw == avoid { (raw + 1) % space } else { raw }
  let mut seen = false
  for used in self.used_tags {
    if used == tag {
      seen = true
    }
  }
  if !seen {
    self.used_tags.push(tag)
    self.stats.n_tags_used = self.used_tags.length().to_int64()
  }
  tag
}

///|
/// Redzone size for a request, following the size classes KASAN uses.
pub fn Runtime::compute_redzone(self : Runtime, user_size : Int64) -> Int64 {
  let rz_log = if user_size <= 48L {
    0
  } else if user_size <= 96L {
    1
  } else if user_size <= 448L {
    2
  } else if user_size <= 3968L {
    3
  } else if user_size <= 16128L {
    4
  } else if user_size <= 32256L {
    5
  } else if user_size <= 64512L {
    6
  } else {
    7
  }
  let mut rz = 16L << rz_log
  if rz < self.options.redzone.to_int64() {
    rz = self.options.redzone.to_int64()
  }
  if rz > self.options.max_redzone.to_int64() {
    rz = self.options.max_redzone.to_int64()
  }
  let granule = self.options.granule_size
  let rz = round_up_to(rz, granule)
  if rz < granule {
    granule
  } else {
    rz
  }
}

///|
/// Core allocation routine.
///
/// The chunk is carved as `[left redzone | user region | right redzone]` out
/// of one native allocation, so that the bytes next to the user region are
/// memory the sanitizer owns and can give a poison tag.
#callsite(autofill(loc))
pub fn Runtime::allocate(
  self : Runtime,
  user_size : Int64,
  alignment~ : Int64 = 16L,
  zeroed~ : Bool = false,
  loc~ : SourceLoc,
) -> TaggedPtr raise KhwasanError {
  ensure_init()
  if user_size < 0L {
    self.report_error(InvalidAllocationSize, 0L, 0, Unknown, extra=[
      "requested allocation size is negative: \{user_size}",
    ])
    return 0L
  }
  if user_size > MAX_ALLOWED_MALLOC_SIZE {
    self.report_error(InvalidAllocationSize, 0L, 0, Unknown, extra=[
      "requested allocation size 0x\{user_size.to_string(radix=16)} exceeds the maximum supported size",
    ])
    return 0L
  }
  let granule = self.options.granule_size
  if alignment <= 0L || (alignment & (alignment - 1L)) != 0L {
    self.report_error(InvalidAllocationSize, 0L, 0, Unknown, extra=[
      "alignment \{alignment} is not a power of two",
    ])
    return 0L
  }
  let align = if alignment < granule { granule } else { alignment }
  let rz = self.compute_redzone(user_size)
  let padded = round_up_to(user_size, granule)
  // The extra `align` bytes let the user region start on an aligned boundary
  // even when the left redzone is not a multiple of the alignment.
  let total = rz + padded + rz + align
  let base = @nativemem.aligned_alloc(granule, total)
  if base == 0L {
    self.report_error(OutOfMemory, 0L, 0, Unknown, extra=[
      "allocator is out of memory trying to allocate \{total} bytes",
    ])
    return 0L
  }
  let user_beg = round_up_to(base + rz, align)
  let left_rz = user_beg - base
  let alloc_end = base + total
  // The tag of the previous occupant of this address, if the address was
  // handed out before and still carries a record.
  let mut prev_tag = -1
  let mut prev_free_stack : StackTrace? = None
  match self.chunks.get(base) {
    Some(old) => {
      prev_tag = old.tag
      prev_free_stack = old.free_stack
    }
    None => ()
  }
  let tag = self.pick_tag(prev_tag)
  let left_poison = self.pick_tag(tag)
  let right_poison = self.pick_tag(tag)
  let chunk : Chunk = {
    alloc_beg: base,
    user_beg,
    user_size,
    alloc_end,
    rz_size: left_rz,
    alignment: align,
    tag,
    left_poison_tag: left_poison,
    right_poison_tag: right_poison,
    state: Allocated,
    alloc_stack: self.capture_stack_with_loc(loc, "khwasan_malloc"),
    free_stack: None,
    tid: current_tid(),
    prev_tag,
    prev_free_stack,
    container_beg: None,
    container_end: None,
  }
  self.chunks.set(base, chunk)
  self.user_index.set(user_beg, base)
  self.chunks_dirty = true
  // The whole chunk starts poisoned; the user region is then opened again.
  self.tags.poison_range(base, total, left_poison)
  self.tags.unpoison_range(user_beg, user_size, tag)
  if zeroed {
    @nativemem.fill(user_beg, 0, user_size)
  }
  self.stats.n_alloc = self.stats.n_alloc + 1L
  self.stats.live_bytes = self.stats.live_bytes + user_size
  self.stats.total_allocated_bytes = self.stats.total_allocated_bytes +
    user_size
  if self.stats.live_bytes > self.stats.peak_live_bytes {
    self.stats.peak_live_bytes = self.stats.live_bytes
  }
  tagged_ptr(user_beg, tag)
}

///|
/// Core deallocation routine.
///
/// The chunk is not handed back to the allocator straight away: it moves into
/// the quarantine with a fresh poison tag, so that every pointer still in
/// circulation mismatches the memory it names.
#callsite(autofill(loc))
pub fn Runtime::deallocate(
  self : Runtime,
  ptr : TaggedPtr,
  loc~ : SourceLoc,
) -> Unit raise KhwasanError {
  ensure_init()
  let addr = ptr_address(ptr)
  if addr == 0L {
    return
  }
  let chunk = match self.chunk_at(addr) {
    Some(c) => c
    None => {
      self.report_invalid_free(addr, ptr_tag(ptr))
      return
    }
  }
  match chunk.state {
    Quarantined | Freed => {
      self.report_error(DoubleFree, addr, 0, Write, extra=[
        "chunk was already freed",
      ])
      return
    }
    Allocated => ()
  }
  if ptr_tag(ptr) != chunk.tag {
    self.report_error(TagMismatch, addr, 0, Write, extra=[
      "chunk was released through a pointer carrying tag 0x\{hex_tag(ptr_tag(ptr))}, but the chunk carries tag 0x\{hex_tag(chunk.tag)}",
    ])
    return
  }
  self.stats.n_free = self.stats.n_free + 1L
  self.stats.live_bytes = self.stats.live_bytes - chunk.user_size
  chunk.free_stack = Some(self.capture_stack_with_loc(loc, "khwasan_free"))
  self.quarantine_put(chunk)
}

///|
/// Report a release of an address the allocator never handed out.
fn Runtime::report_invalid_free(
  self : Runtime,
  addr : Int64,
  tag : Int32,
) -> Unit raise KhwasanError {
  let extra = match self.find_chunk(addr) {
    Some(chunk) =>
      [
        "free on an interior pointer: address is \{addr - chunk.user_beg} bytes inside a \{chunk.user_size}-byte region [\{hex(chunk.user_beg)}, \{hex(chunk.user_beg + chunk.user_size)})",
      ]
    None =>
      [
        "free on address \{hex(addr)} which was not produced by the sanitizer's allocator",
      ]
  }
  ignore(tag)
  self.report_error(InvalidFree, addr, 0, Write, extra~)
}

///|
/// Move a freed chunk into quarantine so that later accesses report
/// use-after-free instead of silently reading recycled memory.
fn Runtime::quarantine_put(self : Runtime, chunk : Chunk) -> Unit {
  chunk.state = Quarantined
  // A fresh tag turns every pointer that still refers to this chunk into a
  // tag mismatch, which is exactly how the hardware detects it.
  let freed_tag = self.pick_tag(chunk.tag)
  self.tags.poison_range(chunk.alloc_beg, chunk.total_size(), freed_tag)
  self.stats.n_quarantine_puts = self.stats.n_quarantine_puts + 1L
  let tid = current_tid()
  let cache = self.thread_quarantine.get_or_init(tid, () => [])
  cache.push(chunk)
  let bytes = self.thread_quarantine_bytes.get_or_default(tid, 0L) +
    chunk.total_size()
  self.thread_quarantine_bytes.set(tid, bytes)
  if bytes >= self.options.thread_local_quarantine_bytes() ||
    self.options.thread_local_quarantine_size_kb == 0 {
    self.drain_thread_quarantine(tid)
  }
}

///|
/// Flush a thread's quarantine cache into the global quarantine.
pub fn Runtime::drain_thread_quarantine(self : Runtime, tid : Int32) -> Unit {
  match self.thread_quarantine.get(tid) {
    Some(cache) => {
      for chunk in cache {
        self.quarantine.push(chunk)
        self.quarantine_bytes = self.quarantine_bytes + chunk.total_size()
      }
      cache.clear()
      self.thread_quarantine_bytes.set(tid, 0L)
    }
    None => ()
  }
  self.enforce_quarantine_limit()
}

///|
/// Flush every thread cache. Used before leak checks and at shutdown.
pub fn Runtime::drain_all_quarantines(self : Runtime) -> Unit {
  let tids : Array[Int32] = [ for k in self.thread_quarantine.keys() => k ]
  for tid in tids {
    self.drain_thread_quarantine(tid)
  }
}

///|
/// Recycle the oldest quarantined chunks until the configured budget is met.
pub fn Runtime::enforce_quarantine_limit(self : Runtime) -> Unit {
  let limit = self.options.quarantine_bytes()
  while self.quarantine_bytes > limit && self.quarantine.length() > 0 {
    match self.quarantine.pop() {
      Some(chunk) => self.recycle_chunk(chunk)
      None => break
    }
  }
  if self.quarantine_bytes > self.stats.max_quarantine_bytes {
    self.stats.max_quarantine_bytes = self.quarantine_bytes
  }
  self.stats.quarantine_bytes = self.quarantine_bytes
}

///|
/// Return a quarantined chunk to the allocator, clearing its poison.
///
/// Once a chunk leaves the quarantine its address may be reused by an
/// unrelated allocation, so a stale pointer can no longer be told apart from
/// a wild one. This is the same trade-off the hardware tag check makes.
pub fn Runtime::recycle_chunk(self : Runtime, chunk : Chunk) -> Unit {
  self.quarantine_bytes = self.quarantine_bytes - chunk.total_size()
  self.stats.n_quarantine_drains = self.stats.n_quarantine_drains + 1L
  chunk.state = Freed
  self.tags.clear_range(chunk.alloc_beg, chunk.total_size())
  // Drop the exact-pointer lookup so a stale pointer into this region cannot
  // resolve to a future live allocation that reuses the same span.
  self.user_index.remove(chunk.user_beg)
  self.chunks.remove(chunk.alloc_beg)
  self.chunks_dirty = true
  @nativemem.aligned_free(chunk.alloc_beg)
}

///|
/// Force the whole quarantine to be recycled.
pub fn Runtime::purge_quarantine(self : Runtime) -> Unit {
  self.drain_all_quarantines()
  while self.quarantine.length() > 0 {
    match self.quarantine.pop() {
      Some(chunk) => self.recycle_chunk(chunk)
      None => break
    }
  }
  self.stats.quarantine_bytes = 0L
  self.quarantine_bytes = 0L
}

///|
/// Number of chunks currently held in quarantine.
pub fn Runtime::quarantine_count(self : Runtime) -> Int32 {
  let mut n = self.quarantine.length().to_int()
  for (_, cache) in self.thread_quarantine {
    n = n + cache.length().to_int()
  }
  n
}

///|
/// Number of live (non-quarantined) chunks.
pub fn Runtime::live_chunk_count(self : Runtime) -> Int32 {
  let mut n = 0
  for (_, chunk) in self.chunks {
    if chunk.state == Allocated {
      n = n + 1
    }
  }
  n
}

///|
/// Usable size of a live allocation.
pub fn Runtime::allocated_size(self : Runtime, addr : Int64) -> Int64 {
  match self.chunk_at(addr) {
    Some(chunk) => if chunk.state == Allocated { chunk.user_size } else { 0L }
    None => 0L
  }
}

///|
/// The tag a chunk carries, -1 when the address is not a live allocation.
pub fn Runtime::tag_of(self : Runtime, addr : Int64) -> Int32 {
  match self.chunk_at(addr) {
    Some(chunk) => if chunk.state == Allocated { chunk.tag } else { -1 }
    None => -1
  }
}
