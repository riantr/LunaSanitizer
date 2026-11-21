// The public `__hwasan_*` interface.
//
// Names and signatures mirror compiler-rt's `hwasan_interface.h` and
// `hwasan_interface_internal.h`, so the correspondence with upstream is
// one-to-one. Each entry point delegates to the process-wide runtime.

///|
/// `__hwasan_init`.
pub fn __hwasan_init() -> Unit raise OptionsError {
  runtime().init()
}

///|
/// `__hwasan_default_options`: the options string upstream would use when the
/// program does not set `HWASAN_OPTIONS`.
pub fn __hwasan_default_options() -> String {
  ""
}

///|
/// `__hwasan_enable_allocator_tagging`.
pub fn __hwasan_enable_allocator_tagging() -> Unit {
  runtime().enable_allocator_tagging()
}

///|
/// `__hwasan_disable_allocator_tagging`.
pub fn __hwasan_disable_allocator_tagging() -> Unit {
  runtime().disable_allocator_tagging()
}

///|
/// `__hwasan_tag_memory`: mark a region with the given tag.
///
/// Both the address and the size have to be 16-byte aligned, exactly as
/// upstream requires.
pub fn __hwasan_tag_memory(p : Int64, tag : Int32, size : Int64) -> Unit {
  let rt = runtime()
  let addr = untag(p)
  rt.shadow.set_range(addr, size, tag)
}

///|
/// `__hwasan_untag_memory`: clear the tag of a region.
pub fn __hwasan_untag_memory(p : Int64, size : Int64) -> Unit {
  let rt = runtime()
  let addr = untag(p)
  rt.shadow.clear_range(addr, size)
}

///|
/// `__hwasan_tag_pointer`: return the pointer with a new tag. The previous tag
/// is lost.
pub fn __hwasan_tag_pointer(p : Int64, tag : Int32) -> Int64 {
  tag_ptr(p, tag)
}

///|
/// `__hwasan_get_tag_from_pointer`.
pub fn __hwasan_get_tag_from_pointer(p : Int64) -> Int32 {
  tag_of(p)
}

///|
/// `__hwasan_generate_tag`: a fresh tag from the calling thread's generator.
pub fn __hwasan_generate_tag() -> Int32 {
  runtime().next_tag()
}

///|
/// `__hwasan_check_mem_access`: the check every instrumented access performs.
///
/// The pointer carries its tag, so a stale or foreign pointer is detected
/// here.
pub fn __hwasan_check_mem_access(
  p : Int64,
  size : Int64,
  is_write : Bool,
) -> Unit raise HwasanError {
  runtime().check_mem_access(p, size, is_write)
}

///|
/// `__hwasan_load1`: check, then read one byte.
pub fn __hwasan_load1(p : Int64) -> Int32 raise HwasanError {
  let rt = runtime()
  rt.check_mem_access(p, 1L, false)
  rt.memory().read8(untag(p))
}

///|
/// `__hwasan_load2`: check, then read two bytes.
pub fn __hwasan_load2(p : Int64) -> Int32 raise HwasanError {
  let rt = runtime()
  rt.check_mem_access(p, 2L, false)
  rt.memory().read(untag(p), 2).to_int()
}

///|
/// `__hwasan_load4`: check, then read four bytes.
pub fn __hwasan_load4(p : Int64) -> Int32 raise HwasanError {
  let rt = runtime()
  rt.check_mem_access(p, 4L, false)
  rt.memory().read(untag(p), 4).to_int()
}

///|
/// `__hwasan_load8`: check, then read eight bytes.
pub fn __hwasan_load8(p : Int64) -> Int64 raise HwasanError {
  let rt = runtime()
  rt.check_mem_access(p, 8L, false)
  rt.memory().read(untag(p), 8)
}

///|
/// `__hwasan_load16`: check, then read sixteen bytes.
pub fn __hwasan_load16(p : Int64) -> Int64 raise HwasanError {
  let rt = runtime()
  rt.check_mem_access(p, 16L, false)
  rt.memory().read(untag(p), 8)
}

///|
/// `__hwasan_store1`: check, then write one byte.
pub fn __hwasan_store1(p : Int64, value : Int32) -> Unit raise HwasanError {
  let rt = runtime()
  rt.check_mem_access(p, 1L, true)
  rt.memory().write8(untag(p), value)
}

///|
/// `__hwasan_store2`: check, then write two bytes.
pub fn __hwasan_store2(p : Int64, value : Int32) -> Unit raise HwasanError {
  let rt = runtime()
  rt.check_mem_access(p, 2L, true)
  rt.memory().write(untag(p), 2, value.to_int64())
}

///|
/// `__hwasan_store4`: check, then write four bytes.
pub fn __hwasan_store4(p : Int64, value : Int32) -> Unit raise HwasanError {
  let rt = runtime()
  rt.check_mem_access(p, 4L, true)
  rt.memory().write(untag(p), 4, value.to_int64())
}

///|
/// `__hwasan_store8`: check, then write eight bytes.
pub fn __hwasan_store8(p : Int64, value : Int64) -> Unit raise HwasanError {
  let rt = runtime()
  rt.check_mem_access(p, 8L, true)
  rt.memory().write(untag(p), 8, value)
}

///|
/// `__hwasan_store16`: check, then write sixteen bytes.
pub fn __hwasan_store16(p : Int64, value : Int64) -> Unit raise HwasanError {
  let rt = runtime()
  rt.check_mem_access(p, 16L, true)
  rt.memory().write(untag(p), 8, value)
}

///|
/// `__hwasan_memcpy`: copy with a tag check on both ends.
pub fn __hwasan_memcpy(
  dst : Int64,
  src : Int64,
  size : Int64,
) -> Int64 raise HwasanError {
  let rt = runtime()
  rt.check_mem_access(dst, size, true)
  rt.check_mem_access(src, size, false)
  rt.memory().copy(untag(dst), untag(src), size)
  dst
}

///|
/// `__hwasan_memset`: fill with a tag check.
pub fn __hwasan_memset(
  p : Int64,
  value : Int32,
  size : Int64,
) -> Int64 raise HwasanError {
  let rt = runtime()
  rt.check_mem_access(p, size, true)
  rt.memory().fill(untag(p), size, value)
  p
}

///|
/// `__hwasan_memmove`: copy with a tag check on both ends.
pub fn __hwasan_memmove(
  dst : Int64,
  src : Int64,
  size : Int64,
) -> Int64 raise HwasanError {
  let rt = runtime()
  rt.check_mem_access(dst, size, true)
  rt.check_mem_access(src, size, false)
  rt.memory().move(untag(dst), untag(src), size)
  dst
}

///|
/// `__hwasan_print_shadow`: a human-readable dump of the memory tags around
/// an address.
pub fn __hwasan_print_shadow(x : Int64, size : Int64) -> String {
  let rt = runtime()
  let sb = StringBuilder()
  sb.write_string("Memory tags around \{hex(untag(x))} (size \{size}):\n")
  let addr = untag(x)
  let first = granule_start(addr)
  let last = granule_start(addr + (if size > 0L { size - 1L } else { 0L }))
  let mut g = first
  while g <= last {
    let tag = rt.shadow().get(g)
    sb.write_string("  \{hex(g)}: tag 0x\{hex2(tag)}\n")
    g = g + SHADOW_GRANULARITY
  }
  sb.to_string()
}

///|
/// `__hwasan_test_shadow`: the offset of the first byte in the memory range
/// that can not be accessed through the pointer in x, or `-1` if the whole
/// range is good.
pub fn __hwasan_test_shadow(x : Int64, size : Int64) -> Int64 {
  let (offset, _) = runtime().shadow_mismatch(x, size)
  offset
}

///|
/// `__hwasan_thread_enter`: register the calling thread.
pub fn __hwasan_thread_enter() -> Unit {
  ignore(runtime().register_current_thread())
}

///|
/// `__hwasan_thread_exit`: unregister the calling thread.
pub fn __hwasan_thread_exit() -> Unit {
  runtime().unregister_thread(runtime().current_tid())
}

///|
/// `__hwasan_handle_longjmp`: clear the tags of the stack region a non-local
/// jump leaves behind.
pub fn __hwasan_handle_longjmp(sp_dst : Int64) -> Unit {
  let rt = runtime()
  let sp = rt.current_sp()
  let dst = untag(sp_dst)
  if dst < sp || dst - sp > 64L << 20 {
    return
  }
  rt.shadow.clear_range(dst & -SHADOW_GRANULARITY, dst - sp)
}

///|
/// `__hwasan_set_error_report_callback`.
pub fn __hwasan_set_error_report_callback(cb : (ErrorReport) -> Unit) -> Unit {
  runtime().set_error_report_callback(cb)
}

///|
/// `__hwasan_print_memory_usage`: a one-line summary of the allocator state.
pub fn __hwasan_print_memory_usage() -> String {
  let rt = runtime()
  let stats = rt.stats()
  "HWAddressSanitizer: \{stats.n_malloc} malloc(s), \{stats.n_free} free(s), \{stats.live_bytes} byte(s) live"
}

///|
/// Checked read of `width` bytes through a tagged pointer.
pub fn Runtime::load(
  self : Runtime,
  tagged_ptr : Int64,
  width : Int32,
) -> Int64 raise HwasanError {
  self.check_mem_access(tagged_ptr, width.to_int64(), false)
  self.mem.read(untag(tagged_ptr), width)
}

///|
/// Checked write of `width` bytes through a tagged pointer.
pub fn Runtime::store(
  self : Runtime,
  tagged_ptr : Int64,
  width : Int32,
  value : Int64,
) -> Unit raise HwasanError {
  self.check_mem_access(tagged_ptr, width.to_int64(), true)
  self.mem.write(untag(tagged_ptr), width, value)
}

///|
/// Checked read of one byte through a tagged pointer.
pub fn Runtime::load8(
  self : Runtime,
  tagged_ptr : Int64,
) -> Int64 raise HwasanError {
  self.load(tagged_ptr, 8)
}

///|
/// Checked write of one byte through a tagged pointer.
pub fn Runtime::store8(
  self : Runtime,
  tagged_ptr : Int64,
  value : Int64,
) -> Unit raise HwasanError {
  self.store(tagged_ptr, 8, value)
}

///|
/// Checked read of four bytes through a tagged pointer.
pub fn Runtime::load4(
  self : Runtime,
  tagged_ptr : Int64,
) -> Int32 raise HwasanError {
  self.load(tagged_ptr, 4).to_int()
}

///|
/// Checked write of four bytes through a tagged pointer.
pub fn Runtime::store4(
  self : Runtime,
  tagged_ptr : Int64,
  value : Int32,
) -> Unit raise HwasanError {
  self.store(tagged_ptr, 4, value.to_int64())
}
