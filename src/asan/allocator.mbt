///|
/// Largest allocation served from a size class (128 KiB), as in ASan's primary
/// allocator. Bigger requests go to the secondary, page-granular allocator.
pub const MAX_CLASS_SIZE : Int64 = 131072L

///|
/// Largest request ASan accepts before reporting `invalid-allocation-size`
/// (1 TiB on 64-bit targets).
pub const MAX_ALLOWED_MALLOC_SIZE : Int64 = 1099511627776L

///|
/// Size of the poisoned cookie placed in front of `operator new[]` results.
pub const ARRAY_COOKIE_SIZE : Int64 = 16L

///|
/// Number of size classes, including the zero class.
pub const NUM_SIZE_CLASSES : Int32 = 88

///|
/// Span of the primary allocator region carved out of `ALLOCATOR_SPACE`.
const PRIMARY_REGION_SIZE : Int64 = 0x100000000L

///|
fn log2_ceil(x : Int64) -> Int32 {
  let mut n = 0
  let mut v = 1L
  while v < x {
    v = v << 1
    n = n + 1
  }
  n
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
/// Map a request size onto a size class. Class 0 means "use the secondary
/// allocator"; sizes up to 128 bytes step by 16, larger sizes subdivide each
/// power-of-two octave into eight steps, exactly like sanitizer's
/// `SizeClassMap<3, ...>`.
pub fn size_class_id(size : Int64) -> Int32 {
  if size <= 0L || size > MAX_CLASS_SIZE {
    return 0
  }
  if size <= 128L {
    return ((size + 15L) / 16L).to_int()
  }
  let l = log2_ceil(size)
  let half = 1L << (l - 1)
  let step = 1L << (l - 4)
  let idx = ((size - half + step - 1L) / step).to_int()
  8 + (l - 8) * 8 + idx
}

///|
/// Capacity of a size class, the inverse of `size_class_id`.
pub fn size_class_capacity(id : Int32) -> Int64 {
  if id <= 0 {
    return 0L
  }
  if id <= 8 {
    return id.to_int64() * 16L
  }
  let l = 8 + (id - 9) / 8
  let idx = (id - 9) % 8 + 1
  (1L << (l - 1)) + idx.to_int64() * (1L << (l - 4))
}

///|
/// Redzone size for a request, following ASan's `ComputeRZLog` thresholds and
/// clamped by the `redzone` / `max_redzone` flags.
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
  round_up_to(rz, 16L)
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
/// Find the chunk whose allocation contains `addr`, including redzones.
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
/// `__sanitizer_get_ownership`: true when `addr` is the exact start of a live
/// allocation owned by this allocator.
pub fn Runtime::owns(self : Runtime, addr : Int64) -> Bool {
  match self.chunk_at(addr) {
    Some(chunk) => chunk.state is Allocated
    None => false
  }
}

///|
/// `__sanitizer_get_allocated_size`: caller-visible size of the allocation
/// starting at `addr`, or 0 when `addr` is not an allocation start.
pub fn Runtime::allocated_size(self : Runtime, addr : Int64) -> Int64 {
  match self.chunk_at(addr) {
    Some(chunk) => if chunk.state is Allocated { chunk.user_size } else { 0L }
    None => 0L
  }
}

///|
/// Take a base address for a new allocation of `total` bytes.
fn Runtime::take_region(
  self : Runtime,
  class_id : Int32,
  total : Int64,
  alignment : Int64,
) -> Int64 {
  // Free regions are keyed by their exact span: redzones vary with the request
  // size inside one class, so a class-keyed list could hand back a region that
  // is too small for a slightly larger neighbour.
  if class_id > 0 && alignment <= 16L {
    match self.free_lists.get(total) {
      Some(list) =>
        if list.length() > 0 {
          match list.pop() {
            Some(beg) => return beg
            None => ()
          }
        }
      None => ()
    }
  }
  let align = if alignment > 16L { alignment } else { 16L }
  if self.mem.mode() is Native {
    // On native targets the sanitized heap *is* process memory: take the region
    // from the C allocator so poisoned addresses are genuine pointers that C
    // interop can dereference.
    return @nativemem.aligned_alloc(align, total)
  }
  if class_id > 0 {
    let beg = round_up_to(self.next_primary, align)
    self.next_primary = beg + round_up_to(total, 16L)
    if self.next_primary > ALLOCATOR_SPACE + PRIMARY_REGION_SIZE {
      self.next_primary = ALLOCATOR_SPACE
    }
    beg
  } else {
    let beg = round_up_to(self.next_secondary, align)
    self.next_secondary = beg + round_up_to(total, 4096L)
    beg
  }
}

///|
/// Poison the redzones of a freshly carved chunk and open the user region.
fn Runtime::poison_chunk_redzones(self : Runtime, chunk : Chunk) -> Unit {
  if !self.options.poison_heap {
    // Recycled regions may still carry quarantine poison; open the whole chunk.
    self.shadow.unpoison_region(chunk.alloc_beg, chunk.total_size())
    return
  }
  self.shadow.poison_region(
    chunk.alloc_beg,
    chunk.rz_size,
    HEAP_LEFT_REDZONE_MAGIC,
  )
  let user_end = chunk.user_beg + chunk.user_size
  self.shadow.unpoison_region(chunk.user_beg, chunk.user_size)
  if chunk.has_array_cookie {
    self.shadow.poison_region(
      chunk.user_beg - ARRAY_COOKIE_SIZE,
      ARRAY_COOKIE_SIZE,
      ARRAY_COOKIE_MAGIC,
    )
  }
  if user_end < chunk.alloc_end {
    self.shadow.poison_region(
      user_end,
      chunk.alloc_end - user_end,
      HEAP_RIGHT_REDZONE_MAGIC,
    )
  }
}

///|
/// Core allocation routine shared by malloc, calloc, new and friends.
pub fn Runtime::allocate(
  self : Runtime,
  user_size : Int64,
  kind : AllocKind,
  alignment~ : Int64 = 16L,
  zeroed~ : Bool = false,
  array_cookie~ : Bool = false,
) -> Int64 raise AsanError {
  ensure_init()
  if user_size < 0L {
    self.report_error(InvalidAllocationSize, 0L, 0, Unknown, extra=[
      "requested allocation size is negative: \{user_size}",
    ])
    return 0L
  }
  let cookie = if array_cookie && self.options.poison_array_cookie {
    ARRAY_COOKIE_SIZE
  } else {
    0L
  }
  let payload = user_size + cookie
  if payload > MAX_ALLOWED_MALLOC_SIZE {
    if self.options.allocator_may_return_null {
      return 0L
    }
    self.report_error(InvalidAllocationSize, 0L, 0, Unknown, extra=[
      "requested allocation size 0x\{payload.to_string(radix=16)} exceeds maximum supported size",
    ])
    return 0L
  }
  if alignment <= 0L || (alignment & (alignment - 1L)) != 0L {
    self.report_error(InvalidAlignedAlloc, 0L, 0, Unknown, extra=[
      "alignment \{alignment} is not a power of two",
    ])
    return 0L
  }
  let class_id = size_class_id(payload)
  let rounded = if class_id > 0 {
    size_class_capacity(class_id)
  } else {
    round_up_to(payload, 4096L)
  }
  let rz = self.compute_redzone(user_size)
  let align = if alignment > 16L { alignment } else { 16L }
  // An over-aligned request needs slack so the user region can start past the
  // left redzone on an aligned boundary.
  let pad = if align > 16L { align } else { 0L }
  let total = rz + cookie + rounded + rz + pad
  let beg = self.take_region(class_id, total, alignment)
  if beg == 0L {
    if self.options.allocator_may_return_null {
      return 0L
    }
    self.report_error(OutOfMemory, 0L, 0, Unknown, extra=[
      "allocator is out of memory trying to allocate 0x\{total.to_string(radix=16)} bytes",
    ])
    return 0L
  }
  let user_beg = round_up_to(beg + rz + cookie, align)
  let left_rz = user_beg - beg - cookie
  self.mem.map_region(beg, total)
  let chunk : Chunk = {
    alloc_beg: beg,
    user_beg,
    user_size,
    rounded_size: rounded - cookie,
    alloc_end: beg + total,
    rz_size: left_rz,
    alignment: align,
    alloc_kind: kind,
    state: Allocated,
    alloc_stack: self.capture_stack(),
    free_stack: None,
    tid: self.current_tid(),
    has_array_cookie: cookie > 0L,
    container_beg: None,
    container_end: None,
    realloc_from: None,
  }
  self.chunks.set(beg, chunk)
  self.user_index.set(user_beg, beg)
  self.chunks_dirty = true
  // Fresh memory starts fully poisoned, then the user region is opened.
  if self.options.poison_heap {
    self.shadow.fast_poison(beg, total, HEAP_LEFT_REDZONE_MAGIC)
  }
  self.poison_chunk_redzones(chunk)
  if zeroed {
    self.mem.fill(user_beg, user_size, 0)
  } else if self.options.max_malloc_fill_size > 0 {
    let fill_len = if user_size < self.options.max_malloc_fill_size.to_int64() {
      user_size
    } else {
      self.options.max_malloc_fill_size.to_int64()
    }
    self.mem.fill(user_beg, fill_len, self.options.malloc_fill_byte)
  }
  self.stats.n_malloc = self.stats.n_malloc + 1L
  match kind {
    Calloc => self.stats.n_calloc = self.stats.n_calloc + 1L
    New | NewArray => self.stats.n_new = self.stats.n_new + 1L
    _ => ()
  }
  self.stats.live_bytes = self.stats.live_bytes + user_size
  self.stats.total_allocated_bytes = self.stats.total_allocated_bytes +
    user_size
  if self.stats.live_bytes > self.stats.peak_live_bytes {
    self.stats.peak_live_bytes = self.stats.live_bytes
  }
  user_beg
}

///|
/// Sanitized `malloc`. The returned pointer is surrounded by poisoned redzones.
pub fn Runtime::malloc(self : Runtime, size : Int64) -> Int64 raise AsanError {
  self.allocate(size, Malloc)
}

///|
/// Sanitized `calloc`, reporting `calloc-overflow` when `n * size` wraps.
pub fn Runtime::calloc(
  self : Runtime,
  n : Int64,
  size : Int64,
) -> Int64 raise AsanError {
  ensure_init()
  if n < 0L || size < 0L {
    self.report_error(NegativeSizeParam, 0L, 0, Unknown, extra=[
      "calloc arguments must be non-negative (n=\{n}, size=\{size})",
    ])
    return 0L
  }
  if size != 0L && n > MAX_ALLOWED_MALLOC_SIZE / size {
    if self.options.allocator_may_return_null {
      return 0L
    }
    self.report_error(CallocOverflow, 0L, 0, Unknown, extra=[
      "calloc parameters overflow: \{n} * \{size}",
    ])
    return 0L
  }
  self.allocate(n * size, Calloc, zeroed=true)
}

///|
/// Sanitized `realloc`. Grows by allocating a fresh chunk, copying the live
/// prefix and quarantining the old one, which is what makes a stale pointer
/// into the old block report `heap-use-after-free`.
pub fn Runtime::realloc(
  self : Runtime,
  ptr : Int64,
  new_size : Int64,
) -> Int64 raise AsanError {
  ensure_init()
  self.stats.n_realloc = self.stats.n_realloc + 1L
  if ptr == 0L {
    return self.malloc(new_size)
  }
  if new_size == 0L {
    self.deallocate(ptr, Free)
    return 0L
  }
  let chunk = match self.chunk_at(ptr) {
    Some(c) => c
    None => {
      self.report_invalid_free(ptr, "realloc")
      return 0L
    }
  }
  if chunk.state != Allocated {
    self.report_error(HeapUseAfterFree, ptr, 0, Write, extra=[
      "realloc called on a chunk that is already freed",
    ])
    return 0L
  }
  let fresh = self.allocate(new_size, Realloc, alignment=chunk.alignment)
  if fresh == 0L {
    return 0L
  }
  let copy_len = if chunk.user_size < new_size {
    chunk.user_size
  } else {
    new_size
  }
  self.mem.copy(fresh, ptr, copy_len)
  match self.chunk_at(fresh) {
    Some(c) => c.realloc_from = Some(ptr)
    None => ()
  }
  self.deallocate(ptr, Free)
  fresh
}

///|
/// Sanitized `aligned_alloc` / `memalign` / `posix_memalign`.
pub fn Runtime::aligned_alloc(
  self : Runtime,
  alignment : Int64,
  size : Int64,
) -> Int64 raise AsanError {
  if alignment < 16L {
    self.report_error(InvalidAlignedAlloc, 0L, 0, Unknown, extra=[
      "alignment \{alignment} is too small; ASan requires at least 16",
    ])
    return 0L
  }
  if size % alignment != 0L {
    self.report_error(InvalidAlignedAlloc, 0L, 0, Unknown, extra=[
      "size \{size} is not a multiple of alignment \{alignment}",
    ])
    return 0L
  }
  self.allocate(size, Malloc, alignment~)
}

///|
/// Sanitized `operator new`.
pub fn Runtime::operator_new(
  self : Runtime,
  size : Int64,
) -> Int64 raise AsanError {
  self.allocate(size, New)
}

///|
/// Sanitized `operator new[]`, with a poisoned array cookie in front.
pub fn Runtime::operator_new_array(
  self : Runtime,
  size : Int64,
) -> Int64 raise AsanError {
  self.allocate(size, NewArray, array_cookie=true)
}

///|
/// Sanitized `operator delete`.
pub fn Runtime::operator_delete(
  self : Runtime,
  ptr : Int64,
) -> Unit raise AsanError {
  self.deallocate(ptr, Delete)
}

///|
/// Sanitized `operator delete[]`.
pub fn Runtime::operator_delete_array(
  self : Runtime,
  ptr : Int64,
) -> Unit raise AsanError {
  self.deallocate(ptr, DeleteArray)
}

///|
/// Sanitized `free`.
pub fn Runtime::free(self : Runtime, ptr : Int64) -> Unit raise AsanError {
  self.deallocate(ptr, Free)
}

///|
/// Report a free of an address that was never handed out by the allocator.
fn Runtime::report_invalid_free(
  self : Runtime,
  ptr : Int64,
  operation : String,
) -> Unit raise AsanError {
  let extra = match self.find_chunk(ptr) {
    Some(chunk) =>
      [
        "\{operation} on an interior pointer: address is \{ptr - chunk.user_beg} bytes inside a \{chunk.user_size}-byte region [\{hex(chunk.user_beg)}, \{hex(chunk.user_beg + chunk.user_size)})",
      ]
    None =>
      [
        "\{operation} on address \{hex(ptr)} which was not produced by the sanitizer's allocator",
      ]
  }
  self.report_error(InvalidFree, ptr, 0, Write, extra~)
}

///|
/// True when `alloc` may be released by `dealloc` without a mismatch report.
fn dealloc_matches(alloc : AllocKind, dealloc : DeallocKind) -> Bool {
  match (alloc, dealloc) {
    (Malloc, Free) | (Calloc, Free) | (Realloc, Free) => true
    (New, Delete) => true
    (NewArray, DeleteArray) => true
    (Mmap, Munmap) => true
    (Stack, StackReturn) => true
    (Global, GlobalUnregister) => true
    (External, Free) => true
    _ => false
  }
}

///|
/// Core deallocation routine shared by free, delete and delete[].
pub fn Runtime::deallocate(
  self : Runtime,
  ptr : Int64,
  kind : DeallocKind,
) -> Unit raise AsanError {
  ensure_init()
  if ptr == 0L {
    return
  }
  let chunk = match self.chunk_at(ptr) {
    Some(c) => c
    None => {
      self.report_invalid_free(ptr, dealloc_name(kind))
      return
    }
  }
  match chunk.state {
    Quarantined | Freed => {
      self.report_error(DoubleFree, ptr, 0, Write, extra=[
        "chunk was already freed by \{dealloc_name(kind)}",
      ])
      return
    }
    Allocated => ()
  }
  if self.options.alloc_dealloc_mismatch &&
    !dealloc_matches(chunk.alloc_kind, kind) {
    self.report_error(AllocDeallocMismatch, ptr, 0, Write, extra=[
      "allocated with \{alloc_name(chunk.alloc_kind)} but released with \{dealloc_name(kind)}",
    ])
    return
  }
  self.stats.n_free = self.stats.n_free + 1L
  if kind == Delete || kind == DeleteArray {
    self.stats.n_delete = self.stats.n_delete + 1L
  }
  self.stats.live_bytes = self.stats.live_bytes - chunk.user_size
  self.quarantine_put(chunk)
}

///|
fn dealloc_name(kind : DeallocKind) -> String {
  match kind {
    Free => "free"
    Delete => "operator delete"
    DeleteArray => "operator delete[]"
    Munmap => "munmap"
    StackReturn => "stack return"
    ScopeExit => "scope exit"
    GlobalUnregister => "global unregister"
  }
}

///|
fn alloc_name(kind : AllocKind) -> String {
  match kind {
    Malloc => "malloc"
    Calloc => "calloc"
    Realloc => "realloc"
    New => "operator new"
    NewArray => "operator new[]"
    Mmap => "mmap"
    Stack => "stack allocation"
    Global => "global registration"
    External => "external registration"
  }
}

///|
/// Move a freed chunk into quarantine so that later accesses report
/// `heap-use-after-free` instead of silently reading recycled memory.
fn Runtime::quarantine_put(self : Runtime, chunk : Chunk) -> Unit {
  chunk.state = Quarantined
  chunk.free_stack = Some(self.capture_stack())
  chunk.container_beg = None
  chunk.container_end = None
  if self.options.max_free_fill_size > 0 {
    let fill_len = if chunk.user_size <
      self.options.max_free_fill_size.to_int64() {
      chunk.user_size
    } else {
      self.options.max_free_fill_size.to_int64()
    }
    self.mem.fill(chunk.user_beg, fill_len, self.options.free_fill_byte)
  }
  if self.options.poison_heap {
    self.shadow.poison_region(
      chunk.alloc_beg,
      chunk.alloc_end - chunk.alloc_beg,
      HEAP_FREE_MAGIC,
    )
  }
  self.stats.n_quarantine_puts = self.stats.n_quarantine_puts + 1L
  let tid = self.current_tid()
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
fn Runtime::enforce_quarantine_limit(self : Runtime) -> Unit {
  let limit = self.options.quarantine_bytes()
  while self.quarantine_bytes > limit && self.quarantine.length() > 0 {
    match self.quarantined_oldest() {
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
fn Runtime::quarantined_oldest(self : Runtime) -> Chunk? {
  if self.quarantine.length() == 0 {
    return None
  }
  Some(self.quarantine.remove(0))
}

///|
/// Return a quarantined chunk to the allocator, clearing its poison.
fn Runtime::recycle_chunk(self : Runtime, chunk : Chunk) -> Unit {
  self.quarantine_bytes = self.quarantine_bytes - chunk.total_size()
  self.stats.n_quarantine_drains = self.stats.n_quarantine_drains + 1L
  chunk.state = Freed
  // Drop the exact-pointer lookup so a stale pointer into this region cannot
  // resolve to a future live allocation that reuses the same span.
  self.user_index.remove(chunk.user_beg)
  self.shadow.unpoison_region(
    chunk.alloc_beg,
    chunk.alloc_end - chunk.alloc_beg,
  )
  let cookie = if chunk.has_array_cookie { ARRAY_COOKIE_SIZE } else { 0L }
  let class_id = size_class_id(chunk.rounded_size + cookie)
  if class_id > 0 {
    let span = chunk.alloc_end - chunk.alloc_beg
    let list = self.free_lists.get_or_init(span, () => [])
    list.push(chunk.alloc_beg)
  } else if self.mem.mode() is Native {
    // Large native chunks are page-rounded one-offs: hand them back to the C
    // allocator instead of leaking them, since free lists only cover size
    // classes.
    self.mem.unmap_region(chunk.alloc_beg, chunk.alloc_end - chunk.alloc_beg)
    @nativemem.aligned_free(chunk.alloc_beg)
  }
}

///|
/// Force the whole quarantine to be recycled, as `__sanitizer_purge_allocator`
/// and `malloc_trim` style hooks do.
pub fn Runtime::purge_quarantine(self : Runtime) -> Unit {
  self.drain_all_quarantines()
  while self.quarantine.length() > 0 {
    match self.quarantined_oldest() {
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
  let mut n = self.quarantine.length()
  for (_, cache) in self.thread_quarantine {
    n = n + cache.length()
  }
  n
}

///|
/// Usable size of an allocation, as `malloc_usable_size` reports it: the
/// size-class capacity, not the requested size.
pub fn Runtime::malloc_usable_size(self : Runtime, ptr : Int64) -> Int64 {
  match self.chunk_at(ptr) {
    Some(chunk) =>
      if chunk.state == Allocated {
        chunk.rounded_size
      } else {
        0L
      }
    None => 0L
  }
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
/// Render an address as ASan does in reports.
pub fn hex(addr : Int64) -> String {
  "0x\{addr.to_string(radix=16)}"
}
