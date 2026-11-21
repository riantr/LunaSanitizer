///|
/// True when the process can reach real native memory through C interop.
///
/// Targets without a native backend have no real addresses to tag, so the
/// sanitizer degrades to a no-op instead of pretending to guard memory it
/// cannot reach.
pub fn available() -> Bool {
  false
}

///|
/// Allocate `n` bytes of unsanitized native memory; 0 on failure.
pub fn malloc(_n : Int64) -> Int64 {
  0L
}

///|
/// Allocate zeroed native memory for `n * size` bytes; 0 on failure.
pub fn calloc(_n : Int64, _size : Int64) -> Int64 {
  0L
}

///|
/// Resize a native allocation; 0 on failure.
pub fn realloc(_p : Int64, _n : Int64) -> Int64 {
  0L
}

///|
/// Release a native allocation.
pub fn free(_p : Int64) -> Unit {
  ()
}

///|
/// Allocate `n` bytes aligned to `alignment`.
pub fn aligned_alloc(_alignment : Int64, _n : Int64) -> Int64 {
  0L
}

///|
/// Release an allocation made by `aligned_alloc`.
pub fn aligned_free(_p : Int64) -> Unit {
  ()
}

///|
/// Usable size of a native allocation, as reported by the platform allocator.
pub fn usable_size(_p : Int64) -> Int64 {
  0L
}

///|
/// Read `width` (1, 2, 4 or 8) bytes from a native address, little endian.
pub fn read(_p : Int64, _width : Int32) -> Int64 {
  0L
}

///|
/// Write `width` (1, 2, 4 or 8) bytes to a native address, little endian.
pub fn write(_p : Int64, _width : Int32, _value : Int64) -> Unit {
  ()
}

///|
/// Copy `n` bytes between native addresses (regions must not overlap).
pub fn copy(_dst : Int64, _src : Int64, _n : Int64) -> Unit {
  ()
}

///|
/// Copy `n` bytes between native addresses, overlap safe.
pub fn mem_move(_dst : Int64, _src : Int64, _n : Int64) -> Unit {
  ()
}

///|
/// Fill `n` native bytes with `value`.
pub fn fill(_dst : Int64, _value : Int32, _n : Int64) -> Unit {
  ()
}

///|
/// A fresh pseudo-random 64-bit value, used to pick allocation tags.
pub fn random() -> Int64 {
  0L
}

///|
/// Current stack pointer of the calling thread.
pub fn sp() -> Int64 {
  0L
}

///|
/// Current frame pointer approximation of the calling thread.
pub fn fp() -> Int64 {
  0L
}

///|
/// Platform thread identifier of the calling thread.
pub fn tid() -> Int64 {
  0L
}

///|
/// Native page size in bytes.
pub fn page_size() -> Int64 {
  4096L
}

///|
/// Lowest address of the calling thread's stack (0 when unavailable).
pub fn stack_lo() -> Int64 {
  0L
}

///|
/// Highest address of the calling thread's stack (0 when unavailable).
pub fn stack_hi() -> Int64 {
  0L
}

///|
/// True when the page containing `p` is readable, without faulting.
pub fn probe(_p : Int64) -> Bool {
  false
}

///|
/// True when the CPU implements the arm64 Memory Tagging Extension.
pub fn have_mte() -> Bool {
  false
}

///|
/// Ask the kernel to accept tagged user pointers; true when MTE is usable.
pub fn mte_enable() -> Bool {
  false
}

///|
/// Store `tag` into the allocation tag of the granule at `p` (MTE only).
pub fn set_tag(_p : Int64, _tag : Int32) -> Unit {
  ()
}

///|
/// Read the allocation tag of the granule at `p`; -1 without MTE.
pub fn get_tag(_p : Int64) -> Int64 {
  -1L
}

///|
/// Real operating-system process id.
pub fn getpid() -> Int64 {
  1L
}

///|
/// Append raw bytes to the file named by `path`; -1 on failure.
pub fn file_append(_path : String, _text : Bytes) -> Int64 {
  -1L
}

///|
/// A lifetime guard for a tagged buffer.
///
/// Targets without a native backend have no external objects to guard, so the
/// guard carries nothing.
pub struct Guard {
  dummy : Int32
}

///|
/// Create a guard object that records `base` and reports it for release once
/// the garbage collector reclaims the object.
pub fn make_guard(_base : Int64) -> Guard {
  { dummy: 0, }
}

///|
/// Move the addresses of the guards the collector reclaimed into `buf` and
/// return how many were written.
pub fn drain_released(_buf : Int64, _cap : Int64) -> Int64 {
  0L
}

///|
/// Run a collection cycle, so that unreachable objects are reclaimed.
///
/// Targets without a native backend have no external objects to reclaim.
pub fn flush_cycles() -> Unit {
  ()
}
