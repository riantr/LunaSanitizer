///|
/// Read `width` bytes through a tagged pointer, after validating the access.
///
/// The width must be 1, 2, 4 or 8.
#callsite(autofill(loc))
pub fn Runtime::checked_read(
  self : Runtime,
  ptr : TaggedPtr,
  width : Int32,
  loc~ : SourceLoc,
) -> Int64 raise KhwasanError {
  self.check_access(ptr, width.to_int64(), Read, loc~)
  @nativemem.read(ptr_address(ptr), width)
}

///|
/// Write `width` bytes through a tagged pointer, after validating the access.
#callsite(autofill(loc))
pub fn Runtime::checked_write(
  self : Runtime,
  ptr : TaggedPtr,
  width : Int32,
  value : Int64,
  loc~ : SourceLoc,
) -> Unit raise KhwasanError {
  self.check_access(ptr, width.to_int64(), Write, loc~)
  @nativemem.write(ptr_address(ptr), width, value)
}

///|
/// Read one byte through a tagged pointer.
#callsite(autofill(loc))
pub fn Runtime::load_u8(
  self : Runtime,
  ptr : TaggedPtr,
  loc~ : SourceLoc,
) -> Byte raise KhwasanError {
  self.checked_read(ptr, 1, loc~).to_byte()
}

///|
/// Read two bytes through a tagged pointer, little endian.
#callsite(autofill(loc))
pub fn Runtime::load_u16(
  self : Runtime,
  ptr : TaggedPtr,
  loc~ : SourceLoc,
) -> Int32 raise KhwasanError {
  self.checked_read(ptr, 2, loc~).to_int()
}

///|
/// Read four bytes through a tagged pointer, little endian.
#callsite(autofill(loc))
pub fn Runtime::load_u32(
  self : Runtime,
  ptr : TaggedPtr,
  loc~ : SourceLoc,
) -> UInt32 raise KhwasanError {
  self.checked_read(ptr, 4, loc~).to_uint()
}

///|
/// Read eight bytes through a tagged pointer, little endian.
#callsite(autofill(loc))
pub fn Runtime::load_u64(
  self : Runtime,
  ptr : TaggedPtr,
  loc~ : SourceLoc,
) -> UInt64 raise KhwasanError {
  self.checked_read(ptr, 8, loc~).reinterpret_as_uint64()
}

///|
/// Write one byte through a tagged pointer.
#callsite(autofill(loc))
pub fn Runtime::store_u8(
  self : Runtime,
  ptr : TaggedPtr,
  value : Byte,
  loc~ : SourceLoc,
) -> Unit raise KhwasanError {
  self.checked_write(ptr, 1, value.to_int64(), loc~)
}

///|
/// Write two bytes through a tagged pointer, little endian.
#callsite(autofill(loc))
pub fn Runtime::store_u16(
  self : Runtime,
  ptr : TaggedPtr,
  value : Int32,
  loc~ : SourceLoc,
) -> Unit raise KhwasanError {
  self.checked_write(ptr, 2, value.to_int64(), loc~)
}

///|
/// Write four bytes through a tagged pointer, little endian.
#callsite(autofill(loc))
pub fn Runtime::store_u32(
  self : Runtime,
  ptr : TaggedPtr,
  value : UInt32,
  loc~ : SourceLoc,
) -> Unit raise KhwasanError {
  self.checked_write(ptr, 4, value.to_int64(), loc~)
}

///|
/// Write eight bytes through a tagged pointer, little endian.
#callsite(autofill(loc))
pub fn Runtime::store_u64(
  self : Runtime,
  ptr : TaggedPtr,
  value : UInt64,
  loc~ : SourceLoc,
) -> Unit raise KhwasanError {
  self.checked_write(ptr, 8, value.reinterpret_as_int64(), loc~)
}

///|
/// Copy `n` bytes between two tagged pointers, validating both ranges.
#callsite(autofill(loc))
pub fn Runtime::memcpy(
  self : Runtime,
  dst : TaggedPtr,
  src : TaggedPtr,
  n : Int64,
  loc~ : SourceLoc,
) -> Unit raise KhwasanError {
  self.check_access(src, n, Read, loc~)
  self.check_access(dst, n, Write, loc~)
  @nativemem.copy(ptr_address(dst), ptr_address(src), n)
}

///|
/// Copy `n` bytes between two tagged pointers, overlap safe.
#callsite(autofill(loc))
pub fn Runtime::memmove(
  self : Runtime,
  dst : TaggedPtr,
  src : TaggedPtr,
  n : Int64,
  loc~ : SourceLoc,
) -> Unit raise KhwasanError {
  self.check_access(src, n, Read, loc~)
  self.check_access(dst, n, Write, loc~)
  @nativemem.mem_move(ptr_address(dst), ptr_address(src), n)
}

///|
/// Fill `n` bytes at a tagged pointer with `value`.
#callsite(autofill(loc))
pub fn Runtime::memset(
  self : Runtime,
  dst : TaggedPtr,
  value : Int32,
  n : Int64,
  loc~ : SourceLoc,
) -> Unit raise KhwasanError {
  self.check_access(dst, n, Write, loc~)
  @nativemem.fill(ptr_address(dst), value, n)
}

///|
/// A block of tagged memory.
///
/// The buffer owns its allocation: dropping the last reference to it releases
/// the memory through a finalizer, and the sanitizer notices the release the
/// next time it looks at the heap.
pub struct TaggedBuffer {
  /// The tagged pointer to the first byte of the user region.
  ptr : TaggedPtr
  /// Number of bytes the caller asked for.
  size : Int64
  /// Opaque guard that keeps the allocation alive as long as the buffer does.
  watcher : @nativemem.Guard
}

///|
/// Allocate a tagged buffer of `size` bytes.
#callsite(autofill(loc))
pub fn Runtime::new_buffer(
  self : Runtime,
  size : Int64,
  loc~ : SourceLoc,
) -> TaggedBuffer raise KhwasanError {
  let ptr = self.allocate(size, loc~)
  // The guard records the base of the whole chunk, because that is the key
  // the chunk registry is indexed by.
  let base = match self.chunk_at(ptr_address(ptr)) {
    Some(chunk) => chunk.alloc_beg
    None => ptr_address(ptr)
  }
  let watcher = @nativemem.make_guard(base)
  { ptr, size, watcher, }
}

///|
/// The tagged pointer to the first byte of the buffer.
pub fn TaggedBuffer::address(self : TaggedBuffer) -> TaggedPtr {
  self.ptr
}

///|
/// The untagged address of the buffer.
pub fn TaggedBuffer::raw_address(self : TaggedBuffer) -> Int64 {
  ptr_address(self.ptr)
}

///|
/// The tag the buffer carries.
pub fn TaggedBuffer::tag(self : TaggedBuffer) -> Int32 {
  ptr_tag(self.ptr)
}

///|
/// Number of bytes in the buffer.
pub fn TaggedBuffer::length(self : TaggedBuffer) -> Int64 {
  self.size
}

///|
/// The tagged pointer to the byte at `index`.
pub fn TaggedBuffer::pointer_at(
  self : TaggedBuffer,
  index : Int64,
) -> TaggedPtr {
  ptr_offset(self.ptr, index)
}

///|
/// Read one byte, after checking that it is inside the buffer.
#callsite(autofill(loc))
pub fn TaggedBuffer::get_u8(
  self : TaggedBuffer,
  index : Int64,
  loc~ : SourceLoc,
) -> Byte raise KhwasanError {
  let rt = runtime()
  rt.load_u8(self.pointer_at(index), loc~)
}

///|
/// Read four bytes, after checking that they are inside the buffer.
#callsite(autofill(loc))
pub fn TaggedBuffer::get_u32(
  self : TaggedBuffer,
  index : Int64,
  loc~ : SourceLoc,
) -> UInt32 raise KhwasanError {
  let rt = runtime()
  rt.load_u32(self.pointer_at(index), loc~)
}

///|
/// Read eight bytes, after checking that they are inside the buffer.
#callsite(autofill(loc))
pub fn TaggedBuffer::get_u64(
  self : TaggedBuffer,
  index : Int64,
  loc~ : SourceLoc,
) -> UInt64 raise KhwasanError {
  let rt = runtime()
  rt.load_u64(self.pointer_at(index), loc~)
}

///|
/// Write one byte, after checking that it is inside the buffer.
#callsite(autofill(loc))
pub fn TaggedBuffer::set_u8(
  self : TaggedBuffer,
  index : Int64,
  value : Byte,
  loc~ : SourceLoc,
) -> Unit raise KhwasanError {
  let rt = runtime()
  rt.store_u8(self.pointer_at(index), value, loc~)
}

///|
/// Write four bytes, after checking that they are inside the buffer.
#callsite(autofill(loc))
pub fn TaggedBuffer::set_u32(
  self : TaggedBuffer,
  index : Int64,
  value : UInt32,
  loc~ : SourceLoc,
) -> Unit raise KhwasanError {
  let rt = runtime()
  rt.store_u32(self.pointer_at(index), value, loc~)
}

///|
/// Write eight bytes, after checking that they are inside the buffer.
#callsite(autofill(loc))
pub fn TaggedBuffer::set_u64(
  self : TaggedBuffer,
  index : Int64,
  value : UInt64,
  loc~ : SourceLoc,
) -> Unit raise KhwasanError {
  let rt = runtime()
  rt.store_u64(self.pointer_at(index), value, loc~)
}

///|
/// Fill `n` bytes starting at `index` with `value`.
#callsite(autofill(loc))
pub fn TaggedBuffer::fill(
  self : TaggedBuffer,
  index : Int64,
  value : Int32,
  n : Int64,
  loc~ : SourceLoc,
) -> Unit raise KhwasanError {
  let rt = runtime()
  rt.memset(self.pointer_at(index), value, n, loc~)
}

///|
/// Copy `n` bytes from `src` into the buffer at `index`.
#callsite(autofill(loc))
pub fn TaggedBuffer::copy_from(
  self : TaggedBuffer,
  index : Int64,
  src : TaggedBuffer,
  src_index : Int64,
  n : Int64,
  loc~ : SourceLoc,
) -> Unit raise KhwasanError {
  let rt = runtime()
  rt.memcpy(self.pointer_at(index), src.pointer_at(src_index), n, loc~)
}

///|
/// Release the buffer.
///
/// Releasing a buffer twice, or releasing it through a pointer that does not
/// carry its tag, is reported like any other misuse of the allocator.
#callsite(autofill(loc))
pub fn TaggedBuffer::free(
  self : TaggedBuffer,
  loc~ : SourceLoc,
) -> Unit raise KhwasanError {
  let rt = runtime()
  rt.deallocate(self.ptr, loc~)
}

///|
/// Render the buffer as a string, stopping at the first NUL byte.
#callsite(autofill(loc))
pub fn TaggedBuffer::to_string(
  self : TaggedBuffer,
  loc~ : SourceLoc,
) -> String raise KhwasanError {
  let rt = runtime()
  let mut out = ""
  let mut i = 0L
  while i < self.size {
    let byte = rt.load_u8(self.pointer_at(i), loc~)
    if byte == b'\x00' {
      break
    }
    out = out + byte.to_string()
    i = i + 1L
  }
  out
}
