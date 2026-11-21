///|
/// True when the process can reach real native memory through C interop.
pub fn available() -> Bool {
  true
}

///|
extern "c" fn raw_malloc(n : Int64) -> Int64 = "mkhw_raw_malloc"

///|
extern "c" fn raw_calloc(n : Int64, size : Int64) -> Int64 = "mkhw_raw_calloc"

///|
extern "c" fn raw_realloc(p : Int64, n : Int64) -> Int64 = "mkhw_raw_realloc"

///|
extern "c" fn raw_free(p : Int64) -> Unit = "mkhw_raw_free"

///|
extern "c" fn raw_aligned_alloc(alignment : Int64, n : Int64) -> Int64 = "mkhw_raw_aligned_alloc"

///|
extern "c" fn raw_aligned_free(p : Int64) -> Unit = "mkhw_raw_aligned_free"

///|
extern "c" fn raw_usable_size(p : Int64) -> Int64 = "mkhw_raw_usable_size"

///|
extern "c" fn raw_read(p : Int64, width : Int64) -> Int64 = "mkhw_raw_read"

///|
extern "c" fn raw_write(p : Int64, width : Int64, value : Int64) -> Unit = "mkhw_raw_write"

///|
extern "c" fn raw_copy(dst : Int64, src : Int64, n : Int64) -> Unit = "mkhw_raw_copy"

///|
extern "c" fn raw_move(dst : Int64, src : Int64, n : Int64) -> Unit = "mkhw_raw_move"

///|
extern "c" fn raw_fill(dst : Int64, value : Int64, n : Int64) -> Unit = "mkhw_raw_fill"

///|
extern "c" fn raw_random() -> Int64 = "mkhw_raw_random"

///|
extern "c" fn raw_sp() -> Int64 = "mkhw_raw_sp"

///|
extern "c" fn raw_fp() -> Int64 = "mkhw_raw_fp"

///|
extern "c" fn raw_tid() -> Int64 = "mkhw_raw_tid"

///|
extern "c" fn raw_page_size() -> Int64 = "mkhw_raw_page_size"

///|
extern "c" fn raw_stack_lo() -> Int64 = "mkhw_raw_stack_lo"

///|
extern "c" fn raw_stack_hi() -> Int64 = "mkhw_raw_stack_hi"

///|
extern "c" fn raw_probe(p : Int64) -> Int64 = "mkhw_raw_probe"

///|
extern "c" fn raw_have_mte() -> Int64 = "mkhw_raw_have_mte"

///|
extern "c" fn raw_mte_enable() -> Int64 = "mkhw_raw_mte_enable"

///|
extern "c" fn raw_set_tag(p : Int64, tag : Int64) -> Unit = "mkhw_raw_set_tag"

///|
extern "c" fn raw_get_tag(p : Int64) -> Int64 = "mkhw_raw_get_tag"

///|
extern "c" fn raw_getpid() -> Int64 = "mkhw_raw_getpid"

///|
#borrow(path, text)
extern "c" fn raw_file_append(
  path : Bytes,
  text : Bytes,
  text_len : Int64,
) -> Int64 = "mkhw_raw_file_append"

///|
/// A lifetime guard for a tagged buffer.
///
/// The value is a managed reference to the external object the runtime
/// created, so the garbage collector keeps the buffer alive for as long as
/// the guard is reachable.
pub type Guard

///|
extern "c" fn raw_make_guard(base : Int64) -> Guard = "mkhw_make_guard"

///|
extern "c" fn raw_drain_released(buf : Int64, cap : Int64) -> Int64 = "mkhw_drain_released"

///|
extern "c" fn raw_flush_cycles() -> Unit = "mkhw_flush_cycles"

///|
/// Create a guard object that records `base` and reports it for release once
/// the garbage collector reclaims the object.
pub fn make_guard(base : Int64) -> Guard {
  raw_make_guard(base)
}

///|
/// Move the addresses of the guards the collector reclaimed into `buf` and
/// return how many were written.
pub fn drain_released(buf : Int64, cap : Int64) -> Int64 {
  raw_drain_released(buf, cap)
}

///|
/// Run a collection cycle, so that unreachable objects are reclaimed.
pub fn flush_cycles() -> Unit {
  raw_flush_cycles()
}

///|
/// Real operating-system process id.
pub fn getpid() -> Int64 {
  raw_getpid()
}

///|
/// Append raw bytes to the file named by `path`; -1 on failure.
pub fn file_append(path : String, text : Bytes) -> Int64 {
  raw_file_append(
    @utf8.encode(path.to_string_view()),
    text,
    text.length().to_int64(),
  )
}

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
pub fn mem_move(dst : Int64, src : Int64, n : Int64) -> Unit {
  raw_move(dst, src, n)
}

///|
/// Fill `n` native bytes with `value`.
pub fn fill(dst : Int64, value : Int32, n : Int64) -> Unit {
  raw_fill(dst, value.to_int64(), n)
}

///|
/// A fresh pseudo-random 64-bit value, used to pick allocation tags.
pub fn random() -> Int64 {
  raw_random()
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
/// True when the CPU implements the arm64 Memory Tagging Extension.
pub fn have_mte() -> Bool {
  raw_have_mte() != 0L
}

///|
/// Ask the kernel to accept tagged user pointers; true when MTE is usable.
pub fn mte_enable() -> Bool {
  raw_mte_enable() != 0L
}

///|
/// Store `tag` into the allocation tag of the granule at `p` (MTE only).
pub fn set_tag(p : Int64, tag : Int32) -> Unit {
  raw_set_tag(p, tag.to_int64())
}

///|
/// Read the allocation tag of the granule at `p`; -1 without MTE.
pub fn get_tag(p : Int64) -> Int64 {
  raw_get_tag(p)
}
