// A memory tagging sanitizer written in MoonBit.
//
// MemTagSanitizer follows the model of the Arm Memory Tagging Extension: every
// allocation carries a four bit tag, the tag is stored in the shadow memory of
// the object, and every pointer that refers to the object carries the same tag.
// A load or a store is only allowed when the tag in the pointer and the tag in
// the shadow agree; when they do not, the access is a use-after-free, a type
// confusion or an out-of-bounds access.
//
// MoonBit has no compiler instrumentation pass and no hardware memory tagging,
// so the runtime is driven through an explicit `__mt_*` API that instrumented
// code calls, exactly like the sibling AddressSanitizer package does with
// `__asan_*`.
//
// The pointer model follows AArch64's top-byte-ignore layout: a tagged pointer
// is an `Int64` whose bits 55..52 hold the tag and whose remaining bits hold
// the address. `untag` recovers the address and `tag_ptr` replaces the tag.
//
// On the native and llvm targets `MemoryMode::Native` sources the sanitized
// heap from the C allocator through the `internal/nativemem` bridge, so tagged
// addresses are genuine process pointers and memory obtained through C interop
// can be checked. The bridge also replaces the allocator of the process, so
// that every allocation of the program carries a tag. On wasm, wasm-gc and js
// the same logic runs over a simulated 64-bit address space.

///|
/// The address of the tagged pointer, without its tag.
pub fn address_of(tagged_ptr : Int64) -> Int64 {
  untag(tagged_ptr)
}

///|
/// True when the process can reach real native memory through C interop.
pub fn native_memory_available() -> Bool {
  @nativemem.available()
}

///|
/// The tag carried by a tagged pointer.
pub fn tag_of_pointer(tagged_ptr : Int64) -> Int32 {
  tag_of(tagged_ptr)
}

///|
/// The tag of the granule containing `addr`, as the shadow stores it.
pub fn memory_tag_of(addr : Int64) -> Int32 {
  runtime().granule_tag(untag(addr))
}

///|
/// True when the address belongs to a live heap chunk of the allocator.
pub fn is_live_allocation(addr : Int64) -> Bool {
  let rt = runtime()
  match rt.find_chunk(untag(addr)) {
    Some(chunk) => chunk.allocated
    None => false
  }
}

///|
/// The tagged pointer of an address that the native allocator handed out.
///
/// The bridge keeps the tag of every native allocation, so a pointer into
/// memory obtained through C interop can be given the tag it must carry.
pub fn native_tagged_pointer(addr : Int64) -> Int64 {
  tag_ptr(addr, @nativemem.native_tag_of(addr))
}

///|
/// A byte buffer whose every access is tag-checked.
///
/// MoonBit's own arrays are garbage collected and cannot be overrun, so this
/// is the portable stand-in for raw memory: a region the sanitizer allocates,
/// tags and hands back as a tagged pointer.
#derive(Debug)
pub struct TaggedBuffer {
  /// The tagged pointer the caller holds.
  ptr : Int64
  size : Int64
}

///|
/// Allocate a tagged buffer of `size` bytes.
pub fn TaggedBuffer::new(size : Int64) -> TaggedBuffer raise MemtagError {
  let ptr = runtime().allocate(size)
  { ptr, size, }
}

///|
/// Wrap an existing tagged region without taking ownership.
pub fn TaggedBuffer::wrap(ptr : Int64, size : Int64) -> TaggedBuffer {
  { ptr, size, }
}

///|
/// The tagged pointer of the buffer.
pub fn TaggedBuffer::pointer(self : TaggedBuffer) -> Int64 {
  self.ptr
}

///|
/// The address of the buffer, without its tag.
pub fn TaggedBuffer::address(self : TaggedBuffer) -> Int64 {
  untag(self.ptr)
}

///|
/// The tag every pointer into the buffer carries.
pub fn TaggedBuffer::tag(self : TaggedBuffer) -> Int32 {
  tag_of(self.ptr)
}

///|
/// Declared length in bytes.
pub fn TaggedBuffer::length(self : TaggedBuffer) -> Int64 {
  self.size
}

///|
/// Checked byte read at `index`.
pub fn TaggedBuffer::get(
  self : TaggedBuffer,
  index : Int64,
) -> Int32 raise MemtagError {
  let rt = runtime()
  rt.check_mem_access(self.ptr + index, 1L, false)
  rt.memory().read8(untag(self.ptr + index))
}

///|
/// Checked byte write at `index`.
pub fn TaggedBuffer::set(
  self : TaggedBuffer,
  index : Int64,
  value : Int32,
) -> Unit raise MemtagError {
  let rt = runtime()
  rt.check_mem_access(self.ptr + index, 1L, true)
  rt.memory().write8(untag(self.ptr + index), value)
}

///|
/// Checked multi-byte read.
pub fn TaggedBuffer::read(
  self : TaggedBuffer,
  index : Int64,
  width : Int32,
) -> Int64 raise MemtagError {
  let rt = runtime()
  rt.check_mem_access(self.ptr + index, width.to_int64(), false)
  rt.memory().read(untag(self.ptr + index), width)
}

///|
/// Checked multi-byte write.
pub fn TaggedBuffer::write(
  self : TaggedBuffer,
  index : Int64,
  width : Int32,
  value : Int64,
) -> Unit raise MemtagError {
  let rt = runtime()
  rt.check_mem_access(self.ptr + index, width.to_int64(), true)
  rt.memory().write(untag(self.ptr + index), width, value)
}

///|
/// Checked fill of the whole buffer.
pub fn TaggedBuffer::fill(
  self : TaggedBuffer,
  value : Int32,
) -> Unit raise MemtagError {
  let rt = runtime()
  rt.check_mem_access(self.ptr, self.size, true)
  rt.memory().fill(untag(self.ptr), self.size, value)
}

///|
/// Checked copy from another buffer.
pub fn TaggedBuffer::copy_from(
  self : TaggedBuffer,
  src : TaggedBuffer,
) -> Unit raise MemtagError {
  let rt = runtime()
  let n = if src.size < self.size { src.size } else { self.size }
  rt.check_mem_access(self.ptr, n, true)
  rt.check_mem_access(src.ptr, n, false)
  rt.memory().copy(untag(self.ptr), untag(src.ptr), n)
}

///|
/// A view into the same memory. Accesses through the view are checked against
/// the shadow, so a view that runs past the allocation still reports.
pub fn TaggedBuffer::slice(
  self : TaggedBuffer,
  start : Int64,
  len : Int64,
) -> TaggedBuffer {
  TaggedBuffer::wrap(self.ptr + start, len)
}

///|
/// Release the allocation.
pub fn TaggedBuffer::free(self : TaggedBuffer) -> Unit raise MemtagError {
  runtime().free(self.ptr)
}

///|
/// Run `body` inside an instrumented stack frame, closing the frame even when
/// the body raises. This is what a compiler-inserted prologue and epilogue
/// pair looks like when written by hand.
pub fn[T] Runtime::with_stack_frame(
  self : Runtime,
  locals : Array[(String, Int64)],
  function : String,
  file : String,
  line : Int32,
  body : (StackFrameDesc) -> T raise MemtagError,
) -> T raise MemtagError {
  let frame = self.stack_allocate(locals, function, file, line)
  errdefer self.stack_deallocate(frame.base)
  let result = body(frame)
  self.stack_deallocate(frame.base)
  result
}
