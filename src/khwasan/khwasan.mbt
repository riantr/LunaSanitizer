// KernelHWAddressSanitizer for MoonBit.
//
// The sanitizer follows the design of Linux's `KHWASan` (`CONFIG_KASAN_HW_TAGS`)
// and of compiler-rt's `HardwareAddressSanitizer`: instead of a shadow byte
// per eight bytes of application memory, every allocation receives a random
// tag and every pointer carries that tag. An access is legal only when the
// tag of the pointer matches the tag of the memory it names.
//
// On arm64 CPUs with the Memory Tagging Extension the tags live in the
// memory controller and the hardware performs the check. Everywhere else the
// same values live in a side table, so the semantics are identical.
//
// The MoonBit runtime offers no allocation callback and no compiler-level
// instrumentation, so the sanitizer works in two layers:
///
///   - a tagged allocator with redzones, a quarantine and poisoned regions,
///     used through `khwasan_malloc` and friends;
///   - an explicit checked access layer (`checked_read`, `checked_write`,
///     `TaggedBuffer`) that validates every access before it happens.

///|
/// True when the sanitizer can reach real native memory on this target.
pub fn native_memory_available() -> Bool {
  @nativemem.available()
}

///|
/// Initialise the sanitizer, honouring `KHWASAN_OPTIONS` from the environment.
pub fn __khwasan_init() -> Unit raise OptionsError {
  runtime().init()
}

///|
/// Initialise the sanitizer with an explicit option string.
pub fn __khwasan_init_with(options : String) -> Unit raise OptionsError {
  runtime().init_with(options)
}

///|
/// Allocate `size` bytes and return a tagged pointer to them.
///
/// The bytes behind the pointer are surrounded by redzones whose tag differs
/// from the tag of the allocation, so an overflow of any size is detected.
#callsite(autofill(loc))
pub fn khwasan_malloc(
  size : Int64,
  loc~ : SourceLoc,
) -> TaggedPtr raise KhwasanError {
  let rt = runtime()
  rt.reconcile_released()
  rt.allocate(size, loc~)
}

///|
/// Allocate `n * size` zeroed bytes and return a tagged pointer to them.
#callsite(autofill(loc))
pub fn khwasan_calloc(
  n : Int64,
  size : Int64,
  loc~ : SourceLoc,
) -> TaggedPtr raise KhwasanError {
  if n < 0L || size < 0L {
    let rt = runtime()
    rt.report_error(NegativeSizeParam, 0L, 0, Unknown, extra=[
      "calloc arguments must be non-negative (n=\{n}, size=\{size})",
    ])
    return 0L
  }
  let rt = runtime()
  rt.reconcile_released()
  rt.allocate(n * size, zeroed=true, loc~)
}

///|
/// Resize an allocation, preserving the bytes that fit in both sizes.
///
/// The old block moves into the quarantine, so a pointer that still refers to
/// it reports a tag mismatch.
#callsite(autofill(loc))
pub fn khwasan_realloc(
  ptr : TaggedPtr,
  new_size : Int64,
  loc~ : SourceLoc,
) -> TaggedPtr raise KhwasanError {
  let rt = runtime()
  rt.reconcile_released()
  rt.count_realloc()
  if ptr_address(ptr) == 0L {
    return rt.allocate(new_size, loc~)
  }
  let addr = ptr_address(ptr)
  let chunk = match rt.chunk_at(addr) {
    Some(c) => c
    None => {
      rt.report_error(InvalidFree, addr, 0, Write, extra=[
        "realloc on an address that the allocator never handed out",
      ])
      return 0L
    }
  }
  if chunk.state != Allocated {
    rt.report_error(UseAfterFree, addr, 0, Write, extra=[
      "realloc on a chunk that has already been released",
    ])
    return 0L
  }
  if new_size == 0L {
    rt.deallocate(ptr)
    return 0L
  }
  let fresh = rt.allocate(new_size, alignment=chunk.alignment, loc~)
  if fresh == 0L {
    return 0L
  }
  let copy_len = if chunk.user_size < new_size {
    chunk.user_size
  } else {
    new_size
  }
  @nativemem.copy(ptr_address(fresh), addr, copy_len)
  rt.deallocate(ptr, loc~)
  fresh
}

///|
/// Release an allocation.
///
/// The block is not handed back to the allocator straight away: it moves into
/// the quarantine with a fresh tag, so every pointer still in circulation
/// mismatches the memory it names.
#callsite(autofill(loc))
pub fn khwasan_free(
  ptr : TaggedPtr,
  loc~ : SourceLoc,
) -> Unit raise KhwasanError {
  let rt = runtime()
  rt.deallocate(ptr, loc~)
}

///|
/// Build a tagged pointer from an address and a tag.
pub fn __khwasan_make_tagged_ptr(addr : Int64, tag : Int32) -> TaggedPtr {
  tagged_ptr(addr, tag)
}

///|
/// The address part of a tagged pointer.
pub fn __khwasan_ptr_address(ptr : TaggedPtr) -> Int64 {
  ptr_address(ptr)
}

///|
/// The tag carried by a tagged pointer.
pub fn __khwasan_ptr_tag(ptr : TaggedPtr) -> Int32 {
  ptr_tag(ptr)
}

///|
/// The tag the memory at `ptr` carries, -1 when the address is not tracked.
pub fn __khwasan_get_tag(ptr : TaggedPtr) -> Int32 {
  let rt = runtime()
  rt.tag_map().get_tag(ptr_address(ptr))
}

///|
/// True when the bytes at `ptr` are poisoned.
pub fn __khwasan_address_is_poisoned(ptr : TaggedPtr) -> Bool {
  runtime().is_poisoned(ptr)
}

///|
/// The address of the first poisoned byte in `[ptr, ptr + size)`, -1 when the
/// whole range is addressable.
pub fn __khwasan_region_is_poisoned(ptr : TaggedPtr, size : Int64) -> Int64 {
  let rt = runtime()
  let addr = ptr_address(ptr)
  let mut cursor = addr
  let end = addr + size
  while cursor < end {
    if rt.is_poisoned(tagged_ptr(cursor, ptr_tag(ptr))) {
      return cursor
    }
    cursor = cursor + rt.options().granule_size
  }
  -1L
}

///|
/// Poison `[ptr, ptr + size)` so that later accesses to it are reported.
pub fn __khwasan_poison(ptr : TaggedPtr, size : Int64) -> Unit {
  runtime().poison(ptr, size)
}

///|
/// Open `[ptr, ptr + size)` again.
pub fn __khwasan_unpoison(ptr : TaggedPtr, size : Int64) -> Unit {
  runtime().unpoison(ptr, size)
}

///|
/// Describe the region an address belongs to.
pub fn __khwasan_describe_address(addr : Int64) -> String {
  let rt = runtime()
  match rt.find_chunk(addr) {
    Some(c) =>
      "Address \{hex(addr)} is located \{addr - c.user_beg} bytes inside of \{c.user_size}-byte region [\{hex(c.user_beg)}, \{hex(c.user_beg + c.user_size)})"
    None =>
      "Address \{hex(addr)} is not part of any allocation known to the sanitizer"
  }
}

///|
/// Render the tag map around an address.
pub fn __khwasan_print_tag_map(addr : Int64) -> String {
  runtime().print_tag_map(addr)
}

///|
/// Report every allocation that is still live.
pub fn __khwasan_check_leaks() -> Unit {
  runtime().check_leaks()
}

///|
/// The allocator counters.
pub fn __khwasan_get_stats() -> Stats {
  runtime().stats()
}

///|
/// Number of live allocations.
pub fn __khwasan_live_allocations() -> Int32 {
  runtime().live_chunk_count()
}

///|
/// Number of chunks held in quarantine.
pub fn __khwasan_quarantine_count() -> Int32 {
  runtime().quarantine_count()
}

///|
/// Name of the tag source in use: "software" or "mte".
pub fn __khwasan_backend_name() -> String {
  runtime().backend_name()
}

///|
/// Narrow the region the pointer at `ptr` may reach.
pub fn __khwasan_annotate_container(
  ptr : TaggedPtr,
  size : Int64,
  container_size : Int64,
) -> Unit raise KhwasanError {
  runtime().annotate_container(ptr, size, container_size)
}

///|
/// Drop the container annotation of the allocation `ptr` belongs to.
pub fn __khwasan_clear_container(ptr : TaggedPtr) -> Unit {
  runtime().clear_container(ptr)
}

///|
/// True when an access of `size` bytes at `ptr` leaves its container.
pub fn __khwasan_is_container_overflow(ptr : TaggedPtr, size : Int64) -> Bool {
  runtime().is_container_overflow(ptr, size)
}

///|
/// Number of buffers the collector has reclaimed but the sanitizer has not
/// picked up yet.
pub fn __khwasan_pending_releases() -> Int64 {
  let buf = @nativemem.malloc(1024L)
  if buf == 0L {
    return 0L
  }
  let n = @nativemem.drain_released(buf, 128L)
  @nativemem.free(buf)
  n
}

///|
/// Run a collection cycle, so that unreachable buffers are reclaimed and the
/// sanitizer learns about the release.
pub fn __khwasan_collect_garbage() -> Unit {
  @nativemem.flush_cycles()
}

///|
/// The help text of the supported options.
pub fn __khwasan_help() -> String {
  Options::default().help_text()
}
