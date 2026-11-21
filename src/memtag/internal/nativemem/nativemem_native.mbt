///|
/// True when the process can reach real native memory through C interop.
pub fn available() -> Bool {
  true
}

///|
extern "c" fn raw_malloc(n : Int64) -> Int64 = "mbmemtag_raw_malloc"

///|
extern "c" fn raw_calloc(n : Int64, size : Int64) -> Int64 = "mbmemtag_raw_calloc"

///|
extern "c" fn raw_realloc(p : Int64, n : Int64) -> Int64 = "mbmemtag_raw_realloc"

///|
extern "c" fn raw_free(p : Int64) -> Unit = "mbmemtag_raw_free"

///|
extern "c" fn raw_aligned_alloc(alignment : Int64, n : Int64) -> Int64 = "mbmemtag_raw_aligned_alloc"

///|
extern "c" fn raw_aligned_free(p : Int64) -> Unit = "mbmemtag_raw_aligned_free"

///|
extern "c" fn raw_usable_size(p : Int64) -> Int64 = "mbmemtag_raw_usable_size"

///|
extern "c" fn raw_read(p : Int64, width : Int64) -> Int64 = "mbmemtag_raw_read"

///|
extern "c" fn raw_write(p : Int64, width : Int64, value : Int64) -> Unit = "mbmemtag_raw_write"

///|
extern "c" fn raw_copy(dst : Int64, src : Int64, n : Int64) -> Unit = "mbmemtag_raw_copy"

///|
extern "c" fn raw_move_bytes(dst : Int64, src : Int64, n : Int64) -> Unit = "mbmemtag_raw_move"

///|
extern "c" fn raw_fill(dst : Int64, value : Int64, n : Int64) -> Unit = "mbmemtag_raw_fill"

///|
extern "c" fn raw_sp() -> Int64 = "mbmemtag_raw_sp"

///|
extern "c" fn raw_fp() -> Int64 = "mbmemtag_raw_fp"

///|
extern "c" fn raw_tid() -> Int64 = "mbmemtag_raw_tid"

///|
extern "c" fn raw_page_size() -> Int64 = "mbmemtag_raw_page_size"

///|
extern "c" fn raw_stack_lo() -> Int64 = "mbmemtag_raw_stack_lo"

///|
extern "c" fn raw_stack_hi() -> Int64 = "mbmemtag_raw_stack_hi"

///|
extern "c" fn raw_probe(p : Int64) -> Int64 = "mbmemtag_raw_probe"

///|
extern "c" fn raw_reserve(addr : Int64, size : Int64) -> Int64 = "mbmemtag_raw_reserve"

///|
extern "c" fn raw_release(addr : Int64, size : Int64) -> Int32 = "mbmemtag_raw_release"

///|
/// Allocate `n` bytes of unsanitized native memory; 0 on failure.
pub fn malloc(n : Int64) -> Int64 {
  raw_malloc(n)
}

///|
/// Allocate zeroed native memory for `n * size` bytes; 0 on failure.
pub fn calloc(n : Int64, size : Int64) -> Int64 {
  raw_calloc(n, size)
}

///|
/// Resize a native allocation; 0 on failure.
pub fn realloc(p : Int64, n : Int64) -> Int64 {
  raw_realloc(p, n)
}

///|
/// Release a native allocation.
pub fn free(p : Int64) -> Unit {
  raw_free(p)
}

///|
/// Allocate `n` bytes aligned to `alignment`.
pub fn aligned_alloc(alignment : Int64, n : Int64) -> Int64 {
  raw_aligned_alloc(alignment, n)
}

///|
/// Release an allocation made by `aligned_alloc`.
pub fn aligned_free(p : Int64) -> Unit {
  raw_aligned_free(p)
}

///|
/// Usable size of a native allocation, as reported by the platform allocator.
pub fn usable_size(p : Int64) -> Int64 {
  raw_usable_size(p)
}

///|
/// Read `width` (1, 2, 4 or 8) bytes from a native address, little endian.
pub fn read(p : Int64, width : Int32) -> Int64 {
  raw_read(p, width.to_int64())
}

///|
/// Write `width` (1, 2, 4 or 8) bytes to a native address, little endian.
pub fn write(p : Int64, width : Int32, value : Int64) -> Unit {
  raw_write(p, width.to_int64(), value)
}

///|
/// Copy `n` bytes between native addresses (regions must not overlap).
pub fn copy(dst : Int64, src : Int64, n : Int64) -> Unit {
  raw_copy(dst, src, n)
}

///|
/// Copy `n` bytes between native addresses, overlap safe.
pub fn move_bytes(dst : Int64, src : Int64, n : Int64) -> Unit {
  raw_move_bytes(dst, src, n)
}

///|
/// Fill `n` native bytes with `value`.
pub fn fill(dst : Int64, value : Int32, n : Int64) -> Unit {
  raw_fill(dst, value.to_int64(), n)
}

///|
/// Current stack pointer of the calling thread.
pub fn sp() -> Int64 {
  raw_sp()
}

///|
/// Current frame pointer approximation of the calling thread.
pub fn fp() -> Int64 {
  raw_fp()
}

///|
/// Platform thread identifier of the calling thread.
pub fn tid() -> Int64 {
  raw_tid()
}

///|
/// Native page size in bytes.
pub fn page_size() -> Int64 {
  raw_page_size()
}

///|
/// Lowest address of the calling thread's stack (0 when unavailable).
pub fn stack_lo() -> Int64 {
  raw_stack_lo()
}

///|
/// Highest address of the calling thread's stack (0 when unavailable).
pub fn stack_hi() -> Int64 {
  raw_stack_hi()
}

///|
/// True when the page containing `p` is readable, without faulting.
pub fn probe(p : Int64) -> Bool {
  raw_probe(p) != 0L
}

///|
/// Reserve address space with no access permissions.
pub fn reserve(addr : Int64, size : Int64) -> Int64 {
  raw_reserve(addr, size)
}

///|
/// Release a reservation made by `reserve`.
pub fn release(addr : Int64, size : Int64) -> Bool {
  raw_release(addr, size) != 0
}

///|
extern "c" fn raw_file_append(
  path : Int64,
  path_len : Int64,
  text : Int64,
  text_len : Int64,
) -> Int64 = "mbmemtag_raw_file_append"

///|
extern "c" fn raw_getpid() -> Int64 = "mbmemtag_raw_getpid"

///|
extern "c" fn raw_sleep(seconds : Int64) -> Unit = "mbmemtag_raw_sleep"

///|
extern "c" fn raw_cmdline(buf : Int64, cap : Int64) -> Int64 = "mbmemtag_raw_cmdline"

///|
/// Append raw bytes to a file. Returns bytes written, or -1 on failure.
pub fn file_append(
  path : Int64,
  path_len : Int64,
  text : Int64,
  text_len : Int64,
) -> Int64 {
  raw_file_append(path, path_len, text, text_len)
}

///|
/// Real operating-system process id.
pub fn getpid() -> Int64 {
  raw_getpid()
}

///|
/// Block for `seconds`, used by `sleep_before_dying`.
pub fn sleep(seconds : Int64) -> Unit {
  raw_sleep(seconds)
}

///|
/// Write the process command line into a raw buffer; returns bytes written.
pub fn cmdline(buf : Int64, cap : Int64) -> Int64 {
  raw_cmdline(buf, cap)
}

///|
extern "c" fn raw_set_native_tagging(on : Int64) -> Unit = "mbmemtag_set_native_tagging"

///|
extern "c" fn raw_native_tag_of(addr : Int64) -> Int32 = "mbmemtag_native_tag_of"

///|
extern "c" fn raw_native_tagging_enabled() -> Int32 = "mbmemtag_native_tagging_enabled"

///|
extern "c" fn raw_native_tagged_allocations() -> Int64 = "mbmemtag_native_tagged_allocations"

///|
/// Switch the tagging of the native allocator on or off.
pub fn set_native_tagging(on : Int32) -> Unit {
  raw_set_native_tagging(on.to_int64())
}

///|
/// The tag of the granule holding `addr`, or 0 when the address does not
/// belong to a tagged native allocation.
pub fn native_tag_of(addr : Int64) -> Int32 {
  raw_native_tag_of(addr)
}

///|
/// True when the native allocator tags the memory it hands out.
pub fn native_tagging_enabled() -> Bool {
  raw_native_tagging_enabled() != 0
}

///|
/// The number of allocations the native allocator has tagged.
pub fn native_tagged_allocations() -> Int64 {
  raw_native_tagged_allocations()
}
