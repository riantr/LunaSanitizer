// The public `__mt_*` interface.
//
// The names follow the memory tagging runtime of the compiler: every entry
// point is the moral equivalent of what the instrumented code of a compiled
// program would call, so that a program can be ported to the real hardware by
// replacing the calls. Each entry point delegates to the process-wide runtime.

///|
/// `__mt_init`.
pub fn __mt_init() -> Unit raise OptionsError {
  runtime().init()
}

///|
/// `__mt_default_options`: the options string upstream would use when the
/// program does not set `MEMTAG_OPTIONS`.
pub fn __mt_default_options() -> String {
  ""
}

///|
/// `__mt_enable_allocator_tagging`.
pub fn __mt_enable_allocator_tagging() -> Unit {
  runtime().enable_allocator_tagging()
}

///|
/// `__mt_disable_allocator_tagging`.
pub fn __mt_disable_allocator_tagging() -> Unit {
  runtime().disable_allocator_tagging()
}

///|
/// `__mt_tag_memory`: mark a region with the given tag.
///
/// Both the address and the size have to be aligned to the granule size,
/// exactly as the hardware requires.
pub fn __mt_tag_memory(p : Int64, tag : Int32, size : Int64) -> Unit {
  runtime().tag_memory(p, tag, size)
}

///|
/// `__mt_untag_memory`: clear the tag of a region.
pub fn __mt_untag_memory(p : Int64, size : Int64) -> Unit {
  runtime().untag_memory(p, size)
}

///|
/// Mark a region of the shadow with the given tag.
pub fn Runtime::tag_memory(
  self : Runtime,
  p : Int64,
  tag : Int32,
  size : Int64,
) -> Unit {
  self.shadow.set_range(untag(p), size, tag)
}

///|
/// Clear the tag of a region of the shadow.
pub fn Runtime::untag_memory(self : Runtime, p : Int64, size : Int64) -> Unit {
  self.shadow.clear_range(untag(p), size)
}

///|
/// `__mt_tag_pointer`: return the pointer with a new tag. The previous tag is
/// lost.
pub fn __mt_tag_pointer(p : Int64, tag : Int32) -> Int64 {
  tag_ptr(p, tag)
}

///|
/// `__mt_get_tag_from_pointer`.
pub fn __mt_get_tag_from_pointer(p : Int64) -> Int32 {
  tag_of(p)
}

///|
/// `__mt_generate_tag`: a fresh tag from the calling thread's generator.
pub fn __mt_generate_tag() -> Int32 {
  runtime().next_tag()
}

///|
/// `__mt_create_tag`: the name the hardware runtime uses for a fresh random
/// tag.
pub fn __mt_create_tag() -> Int32 {
  runtime().next_tag()
}

///|
/// `__mt_assign_tag`: tag a region with an existing tag.
pub fn __mt_assign_tag(p : Int64, tag : Int32, size : Int64) -> Unit {
  __mt_tag_memory(p, tag, size)
}

///|
/// `__mt_check_mem_access`: the check every instrumented access performs.
///
/// The pointer carries its tag, so a stale or foreign pointer is detected
/// here.
pub fn __mt_check_mem_access(
  p : Int64,
  size : Int64,
  is_write : Bool,
) -> Unit raise MemtagError {
  runtime().check_mem_access(p, size, is_write)
}

///|
/// `__mt_check_load`: check a read without performing it.
pub fn __mt_check_load(p : Int64, size : Int64) -> Unit raise MemtagError {
  runtime().check_mem_access(p, size, false)
}

///|
/// `__mt_check_store`: check a write without performing it.
pub fn __mt_check_store(p : Int64, size : Int64) -> Unit raise MemtagError {
  runtime().check_mem_access(p, size, true)
}

///|
/// `__mt_load1`: check, then read one byte.
pub fn __mt_load1(p : Int64) -> Int32 raise MemtagError {
  let rt = runtime()
  rt.check_mem_access(p, 1L, false)
  rt.memory().read8(untag(p))
}

///|
/// `__mt_load2`: check, then read two bytes.
pub fn __mt_load2(p : Int64) -> Int32 raise MemtagError {
  let rt = runtime()
  rt.check_mem_access(p, 2L, false)
  rt.memory().read(untag(p), 2).to_int()
}

///|
/// `__mt_load4`: check, then read four bytes.
pub fn __mt_load4(p : Int64) -> Int32 raise MemtagError {
  let rt = runtime()
  rt.check_mem_access(p, 4L, false)
  rt.memory().read(untag(p), 4).to_int()
}

///|
/// `__mt_load8`: check, then read eight bytes.
pub fn __mt_load8(p : Int64) -> Int64 raise MemtagError {
  let rt = runtime()
  rt.check_mem_access(p, 8L, false)
  rt.memory().read(untag(p), 8)
}

///|
/// `__mt_load16`: check, then read sixteen bytes.
pub fn __mt_load16(p : Int64) -> Int64 raise MemtagError {
  let rt = runtime()
  rt.check_mem_access(p, 16L, false)
  rt.memory().read(untag(p), 8)
}

///|
/// `__mt_store1`: check, then write one byte.
pub fn __mt_store1(p : Int64, value : Int32) -> Unit raise MemtagError {
  let rt = runtime()
  rt.check_mem_access(p, 1L, true)
  rt.memory().write8(untag(p), value)
}

///|
/// `__mt_store2`: check, then write two bytes.
pub fn __mt_store2(p : Int64, value : Int32) -> Unit raise MemtagError {
  let rt = runtime()
  rt.check_mem_access(p, 2L, true)
  rt.memory().write(untag(p), 2, value.to_int64())
}

///|
/// `__mt_store4`: check, then write four bytes.
pub fn __mt_store4(p : Int64, value : Int32) -> Unit raise MemtagError {
  let rt = runtime()
  rt.check_mem_access(p, 4L, true)
  rt.memory().write(untag(p), 4, value.to_int64())
}

///|
/// `__mt_store8`: check, then write eight bytes.
pub fn __mt_store8(p : Int64, value : Int64) -> Unit raise MemtagError {
  let rt = runtime()
  rt.check_mem_access(p, 8L, true)
  rt.memory().write(untag(p), 8, value)
}

///|
/// `__mt_store16`: check, then write sixteen bytes.
pub fn __mt_store16(p : Int64, value : Int64) -> Unit raise MemtagError {
  let rt = runtime()
  rt.check_mem_access(p, 16L, true)
  rt.memory().write(untag(p), 8, value)
}

///|
/// `__mt_memcpy`: copy with a tag check on both ends.
pub fn __mt_memcpy(
  dst : Int64,
  src : Int64,
  size : Int64,
) -> Int64 raise MemtagError {
  let rt = runtime()
  rt.check_mem_access(dst, size, true)
  rt.check_mem_access(src, size, false)
  rt.memory().copy(untag(dst), untag(src), size)
  dst
}

///|
/// `__mt_memset`: fill with a tag check.
pub fn __mt_memset(
  p : Int64,
  value : Int32,
  size : Int64,
) -> Int64 raise MemtagError {
  let rt = runtime()
  rt.check_mem_access(p, size, true)
  rt.memory().fill(untag(p), size, value)
  p
}

///|
/// `__mt_memmove`: copy with a tag check on both ends.
pub fn __mt_memmove(
  dst : Int64,
  src : Int64,
  size : Int64,
) -> Int64 raise MemtagError {
  let rt = runtime()
  rt.check_mem_access(dst, size, true)
  rt.check_mem_access(src, size, false)
  rt.memory().move_bytes(untag(dst), untag(src), size)
  dst
}

///|
/// `__mt_print_shadow`: a human-readable dump of the memory tags around an
/// address.
pub fn __mt_print_shadow(x : Int64, size : Int64) -> String {
  let rt = runtime()
  let sb = StringBuilder()
  sb.write_string("Memory tags around \{hex(untag(x))} (size \{size}):\n")
  let addr = untag(x)
  let first = granule_start(addr)
  let last = granule_start(addr + (if size > 0L { size - 1L } else { 0L }))
  let mut g = first
  while g <= last {
    let tag = rt.granule_tag(g)
    sb.write_string("  \{hex(g)}: tag 0x\{hex1(tag)}\n")
    g = g + GRANULE_SIZE
  }
  sb.to_string()
}

///|
/// `__mt_test_shadow`: the offset of the first byte in the memory range that
/// can not be accessed through the pointer in `x`, or `-1` if the whole range
/// is good.
pub fn __mt_test_shadow(x : Int64, size : Int64) -> Int64 {
  runtime().test_shadow(x, size)
}

///|
/// The offset of the first byte in the memory range that can not be accessed
/// through the pointer in `x`, or `-1` if the whole range is good.
pub fn Runtime::test_shadow(self : Runtime, x : Int64, size : Int64) -> Int64 {
  let (offset, _) = self.shadow_mismatch(x, size)
  offset
}

///|
/// `__mt_thread_enter`: register the calling thread.
pub fn __mt_thread_enter() -> Unit {
  ignore(runtime().register_current_thread())
}

///|
/// `__mt_thread_exit`: unregister the calling thread.
pub fn __mt_thread_exit() -> Unit {
  runtime().unregister_thread(runtime().current_tid())
}

///|
/// `__mt_handle_longjmp`: clear the tags of the stack region a non-local jump
/// leaves behind.
pub fn __mt_handle_longjmp(sp_dst : Int64) -> Unit {
  let rt = runtime()
  let sp = rt.current_sp()
  let dst = untag(sp_dst)
  if dst < sp || dst - sp > 64L << 20 {
    return
  }
  rt.shadow().clear_range(granule_start(dst), dst - sp)
}

///|
/// `__mt_set_error_report_callback`.
pub fn __mt_set_error_report_callback(cb : (ErrorReport) -> Unit) -> Unit {
  runtime().set_error_report_callback(cb)
}

///|
/// `__mt_set_death_callback`.
pub fn __mt_set_death_callback(cb : () -> Unit) -> Unit {
  runtime().set_death_callback(cb)
}

///|
/// `__mt_print_memory_usage`: a one-line summary of the allocator state.
pub fn __mt_print_memory_usage() -> String {
  let rt = runtime()
  let stats = rt.stats()
  "MemTagSanitizer: \{stats.n_malloc} malloc(s), \{stats.n_free} free(s), \{stats.live_bytes} byte(s) live"
}

///|
/// `__mt_print_stats`: the statistics of the runtime, in compiler-rt's layout.
pub fn __mt_print_stats() -> Unit {
  println(runtime().stats_text())
}

///|
/// The statistics of the runtime, in compiler-rt's layout.
pub fn Runtime::stats_text(self : Runtime) -> String {
  let stats = self.stats
  let sb = StringBuilder()
  sb.write_string("MemTagSanitizer stats:\n")
  sb.write_string("  malloc: \{stats.n_malloc}\n")
  sb.write_string("  free: \{stats.n_free}\n")
  sb.write_string("  live bytes: \{stats.live_bytes}\n")
  sb.write_string("  peak live bytes: \{stats.peak_live_bytes}\n")
  sb.write_string("  total allocated bytes: \{stats.total_allocated_bytes}\n")
  sb.write_string("  tag mismatches: \{stats.n_tag_mismatches}\n")
  sb.write_string("  poisoned granules: \{stats.n_poisoned_granules}\n")
  sb.write_string("  errors: \{stats.n_errors}\n")
  sb.write_string("  live chunks: \{self.live_chunk_count()}\n")
  sb.write_string("  live threads: \{self.live_thread_count()}\n")
  sb.write_string("  shadow pages: \{self.shadow.page_count()}\n")
  sb.write_string("  mapped bytes: \{self.mem.mapped_bytes()}\n")
  sb.to_string()
}

///|
/// `__mt_get_alloc_stack`: copy the allocation trace of a heap address.
/// Returns the number of frames written and the allocating thread id.
pub fn __mt_get_alloc_stack(addr : Int64, limit : Int32) -> (StackTrace, Int32) {
  match runtime().find_chunk(untag(addr)) {
    Some(chunk) => {
      let n = if chunk.alloc_stack.length() < limit {
        chunk.alloc_stack.length()
      } else {
        limit
      }
      let out : StackTrace = []
      let mut i = 0
      while i < n {
        out.push(chunk.alloc_stack[i])
        i = i + 1
      }
      (out, chunk.alloc_tid)
    }
    None => ([], -1)
  }
}

///|
/// `__mt_get_free_stack`: copy the deallocation trace, when the chunk has one.
pub fn __mt_get_free_stack(addr : Int64, limit : Int32) -> (StackTrace, Int32) {
  match runtime().find_chunk(untag(addr)) {
    Some(chunk) =>
      match chunk.free_stack {
        Some(stack) => {
          let n = if stack.length() < limit { stack.length() } else { limit }
          let out : StackTrace = []
          let mut i = 0
          while i < n {
            out.push(stack[i])
            i = i + 1
          }
          (out, chunk.free_tid)
        }
        None => ([], -1)
      }
    None => ([], -1)
  }
}

///|
/// `__mt_register_global`: register a global and return its tag.
pub fn __mt_register_global(
  name : String,
  module_name : String,
  size : Int64,
  file : String,
  line : Int32,
) -> Int32 raise MemtagError {
  let desc = runtime().register_global({ name, module_name, size, file, line, })
  desc.tag
}

///|
/// Checked read of `width` bytes through a tagged pointer.
pub fn Runtime::load(
  self : Runtime,
  tagged_ptr : Int64,
  width : Int32,
) -> Int64 raise MemtagError {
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
) -> Unit raise MemtagError {
  self.check_mem_access(tagged_ptr, width.to_int64(), true)
  self.mem.write(untag(tagged_ptr), width, value)
}

///|
/// Checked read of one byte through a tagged pointer.
pub fn Runtime::load8(
  self : Runtime,
  tagged_ptr : Int64,
) -> Int64 raise MemtagError {
  self.load(tagged_ptr, 8)
}

///|
/// Checked write of one byte through a tagged pointer.
pub fn Runtime::store8(
  self : Runtime,
  tagged_ptr : Int64,
  value : Int64,
) -> Unit raise MemtagError {
  self.store(tagged_ptr, 8, value)
}

///|
/// Checked read of four bytes through a tagged pointer.
pub fn Runtime::load4(
  self : Runtime,
  tagged_ptr : Int64,
) -> Int32 raise MemtagError {
  self.load(tagged_ptr, 4).to_int()
}

///|
/// Checked write of four bytes through a tagged pointer.
pub fn Runtime::store4(
  self : Runtime,
  tagged_ptr : Int64,
  value : Int32,
) -> Unit raise MemtagError {
  self.store(tagged_ptr, 4, value.to_int64())
}
