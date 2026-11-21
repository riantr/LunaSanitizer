///|
/// On wasm, wasm-gc and js targets there is no raw process memory to reach, so
/// the sanitizer runs entirely on its portable virtual address space. Every
/// entry point below is inert; callers must gate on `available()`.
pub fn available() -> Bool {
  false
}

///|
pub fn malloc(_n : Int64) -> Int64 {
  0L
}

///|
pub fn calloc(_n : Int64, _size : Int64) -> Int64 {
  0L
}

///|
pub fn realloc(_p : Int64, _n : Int64) -> Int64 {
  0L
}

///|
pub fn free(_p : Int64) -> Unit {
  ()
}

///|
pub fn aligned_alloc(_alignment : Int64, _n : Int64) -> Int64 {
  0L
}

///|
pub fn aligned_free(_p : Int64) -> Unit {
  ()
}

///|
pub fn usable_size(_p : Int64) -> Int64 {
  0L
}

///|
pub fn read(_p : Int64, _width : Int32) -> Int64 {
  0L
}

///|
pub fn write(_p : Int64, _width : Int32, _value : Int64) -> Unit {
  ()
}

///|
pub fn copy(_dst : Int64, _src : Int64, _n : Int64) -> Unit {
  ()
}

///|
pub fn move_bytes(_dst : Int64, _src : Int64, _n : Int64) -> Unit {
  ()
}

///|
pub fn fill(_dst : Int64, _value : Int32, _n : Int64) -> Unit {
  ()
}

///|
pub fn sp() -> Int64 {
  0L
}

///|
pub fn fp() -> Int64 {
  0L
}

///|
pub fn tid() -> Int64 {
  1L
}

///|
pub fn page_size() -> Int64 {
  4096L
}

///|
pub fn stack_lo() -> Int64 {
  0L
}

///|
pub fn stack_hi() -> Int64 {
  0L
}

///|
pub fn probe(_p : Int64) -> Bool {
  false
}

///|
pub fn reserve(_addr : Int64, _size : Int64) -> Int64 {
  0L
}

///|
pub fn release(_addr : Int64, _size : Int64) -> Bool {
  false
}

///|
pub fn file_append(
  _path : Int64,
  _path_len : Int64,
  _text : Int64,
  _text_len : Int64,
) -> Int64 {
  -1L
}

///|
pub fn getpid() -> Int64 {
  1L
}

///|
pub fn sleep(_seconds : Int64) -> Unit {
  ()
}

///|
pub fn cmdline(_buf : Int64, _cap : Int64) -> Int64 {
  0L
}

///|
/// Switch the tagging of the native allocator on or off.
pub fn set_native_tagging(_on : Int32) -> Unit {
  ()
}

///|
/// The tag of the granule holding `addr`, or 0 when the address does not
/// belong to a tagged native allocation.
pub fn native_tag_of(_addr : Int64) -> Int32 {
  0
}

///|
/// True when the native allocator tags the memory it hands out.
pub fn native_tagging_enabled() -> Bool {
  false
}

///|
/// The number of allocations the native allocator has tagged.
pub fn native_tagged_allocations() -> Int64 {
  0L
}
