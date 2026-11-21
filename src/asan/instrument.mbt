// The instrumentation layer.
//
// MoonBit has no compiler pass hook, so instrumentation is explicit: every
// access goes through a checked load/store, and every buffer that models
// unsafe memory is a `SanitizedBuffer`. These are the moral equivalents of the
// `__asan_loadN` / `__asan_storeN` calls the compiler would otherwise insert.

///|
/// Checked read of `width` bytes. Reports before the read happens.
pub fn Runtime::checked_read(
  self : Runtime,
  addr : Int64,
  width : Int32,
) -> Int64 raise AsanError {
  self.check_access(addr, width, Read)
  self.mem.read(addr, width)
}

///|
/// Checked write of `width` bytes. Reports before the write happens.
pub fn Runtime::checked_write(
  self : Runtime,
  addr : Int64,
  width : Int32,
  value : Int64,
) -> Unit raise AsanError {
  self.check_access(addr, width, Write)
  self.mem.write(addr, width, value)
}

///|
/// `__asan_load1` .. `__asan_load8`: check, then read.
pub fn Runtime::load1(self : Runtime, addr : Int64) -> Int32 raise AsanError {
  self.checked_read(addr, 1).to_int()
}

///|
pub fn Runtime::load2(self : Runtime, addr : Int64) -> Int32 raise AsanError {
  self.checked_read(addr, 2).to_int()
}

///|
pub fn Runtime::load4(self : Runtime, addr : Int64) -> Int32 raise AsanError {
  self.checked_read(addr, 4).to_int()
}

///|
pub fn Runtime::load8(self : Runtime, addr : Int64) -> Int64 raise AsanError {
  self.checked_read(addr, 8)
}

///|
pub fn Runtime::load16(self : Runtime, addr : Int64) -> Int64 raise AsanError {
  self.check_access(addr, 16, Read)
  self.mem.read(addr, 8)
}

///|
/// `__asan_loadN`: check an arbitrary width, then read it as bytes.
pub fn Runtime::loadN(
  self : Runtime,
  addr : Int64,
  size : Int64,
) -> FixedArray[Byte] raise AsanError {
  self.check_range(addr, size, Read)
  self.mem.read_bytes(addr, size)
}

///|
/// `__asan_store1` .. `__asan_store8`: check, then write.
pub fn Runtime::store1(
  self : Runtime,
  addr : Int64,
  value : Int32,
) -> Unit raise AsanError {
  self.checked_write(addr, 1, value.to_int64())
}

///|
pub fn Runtime::store2(
  self : Runtime,
  addr : Int64,
  value : Int32,
) -> Unit raise AsanError {
  self.checked_write(addr, 2, value.to_int64())
}

///|
pub fn Runtime::store4(
  self : Runtime,
  addr : Int64,
  value : Int32,
) -> Unit raise AsanError {
  self.checked_write(addr, 4, value.to_int64())
}

///|
pub fn Runtime::store8(
  self : Runtime,
  addr : Int64,
  value : Int64,
) -> Unit raise AsanError {
  self.checked_write(addr, 8, value)
}

///|
pub fn Runtime::store16(
  self : Runtime,
  addr : Int64,
  value : Int64,
) -> Unit raise AsanError {
  self.check_access(addr, 16, Write)
  self.mem.write(addr, 8, value)
}

///|
/// `__asan_storeN`: check an arbitrary width, then write bytes.
pub fn Runtime::storeN(
  self : Runtime,
  addr : Int64,
  bytes : FixedArray[Byte],
) -> Unit raise AsanError {
  let size = bytes.length().to_int64()
  self.check_range(addr, size, Write)
  self.mem.write_bytes(addr, bytes)
}

///|
/// `__asan_report_loadN`: the access already failed its shadow check, so report
/// unconditionally. This is what the compiler branches to on a slow path.
pub fn Runtime::report_loadN(
  self : Runtime,
  addr : Int64,
  size : Int32,
) -> Unit raise AsanError {
  let value = self.shadow.get(addr)
  let kind = if value >= 0x80 {
    self.classify_access(addr, value)
  } else {
    UnknownCrash
  }
  self.report_error(kind, addr, size, Read)
}

///|
/// `__asan_report_storeN`.
pub fn Runtime::report_storeN(
  self : Runtime,
  addr : Int64,
  size : Int32,
) -> Unit raise AsanError {
  let value = self.shadow.get(addr)
  let kind = if value >= 0x80 {
    self.classify_access(addr, value)
  } else {
    UnknownCrash
  }
  self.report_error(kind, addr, size, Write)
}

///|
/// `__asan_poison_memory_region`: user poisoning with the user-poisoned magic.
pub fn Runtime::poison_memory_region(
  self : Runtime,
  addr : Int64,
  size : Int64,
) -> Unit {
  self.shadow.poison_region(addr, size, USER_POISONED_MAGIC)
}

///|
/// `__asan_unpoison_memory_region`.
pub fn Runtime::unpoison_memory_region(
  self : Runtime,
  addr : Int64,
  size : Int64,
) -> Unit {
  self.shadow.unpoison_region(addr, size)
}

///|
/// `__sanitizer_poison_intra_object_region`: poison padding between fields of
/// a struct so intra-object overflows are caught.
pub fn Runtime::poison_intra_object_region(
  self : Runtime,
  addr : Int64,
  size : Int64,
) -> Unit {
  self.shadow.poison_region(addr, size, INTRA_OBJECT_REDZONE_MAGIC)
}

///|
/// Remove an intra-object annotation.
pub fn Runtime::unpoison_intra_object_region(
  self : Runtime,
  addr : Int64,
  size : Int64,
) -> Unit {
  self.shadow.unpoison_region(addr, size)
}

///|
/// `__asan_poison_stack_memory` / `__asan_unpoison_stack_memory`.
pub fn Runtime::poison_stack_memory(
  self : Runtime,
  addr : Int64,
  size : Int64,
) -> Unit {
  if self.options.poison_stack {
    self.shadow.poison_region(addr, size, STACK_MID_REDZONE_MAGIC)
  }
}

///|
pub fn Runtime::unpoison_stack_memory(
  self : Runtime,
  addr : Int64,
  size : Int64,
) -> Unit {
  self.shadow.unpoison_region(addr, size)
}

///|
/// Bytes LLVM reserves on each side of a dynamic alloca.
pub const ALLOCA_REDZONE_SIZE : Int64 = 32L

///|
/// `__asan_alloca_poison`: `addr` points at the live alloca buffer and the
/// caller has reserved `ALLOCA_REDZONE_SIZE` bytes before and after it.
pub fn Runtime::alloca_poison(
  self : Runtime,
  addr : Int64,
  size : Int64,
) -> Unit {
  if size < 0L || !self.options.poison_stack {
    return
  }
  self.shadow.poison_region(
    addr - ALLOCA_REDZONE_SIZE,
    ALLOCA_REDZONE_SIZE,
    ALLOCA_LEFT_MAGIC,
  )
  self.shadow.unpoison_region(addr, size)
  self.shadow.poison_region(
    addr + size,
    ALLOCA_REDZONE_SIZE,
    ALLOCA_RIGHT_MAGIC,
  )
}

///|
/// `__asan_allocas_unpoison`: reopen `[bottom, top)` when an alloca scope ends.
pub fn Runtime::allocas_unpoison(
  self : Runtime,
  top : Int64,
  bottom : Int64,
) -> Unit {
  if top > bottom {
    self.shadow.unpoison_region(bottom, top - bottom)
  }
}

///|
/// `__asan_set_shadow_XX`: write a raw magic over a shadow range. Used by the
/// compiler for frame prologues and by tests that construct exact layouts.
pub fn Runtime::set_shadow(
  self : Runtime,
  addr : Int64,
  size : Int64,
  magic : Int32,
) -> Unit {
  self.shadow.poison_region(addr, size, magic)
}

///|
/// `__asan_get_alloc_stack`: copy the allocation trace of a heap address.
/// Returns the number of frames written and the allocating thread id.
pub fn Runtime::get_alloc_stack(
  self : Runtime,
  addr : Int64,
  limit : Int32,
) -> (StackTrace, Int32) {
  match self.find_chunk(addr) {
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
      (out, chunk.tid)
    }
    None => ([], -1)
  }
}

///|
/// `__asan_get_free_stack`: copy the deallocation trace, when the chunk has one.
pub fn Runtime::get_free_stack(
  self : Runtime,
  addr : Int64,
  limit : Int32,
) -> (StackTrace, Int32) {
  match self.find_chunk(addr) {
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
          (out, chunk.tid)
        }
        None => ([], -1)
      }
    None => ([], -1)
  }
}

///|
/// `__asan_print_shadow_memory`: dump the shadow around an address.
pub fn Runtime::print_shadow_memory(self : Runtime, addr : Int64) -> String {
  let lines = self.shadow.dump_lines(addr)
  let sb = StringBuilder::new()
  sb.write_string("Shadow byte dump (address \{hex(addr)}):\n")
  for line in lines {
    sb.write_string(line)
    sb.write_string("\n")
  }
  for line in shadow_legend() {
    sb.write_string(line)
    sb.write_string("\n")
  }
  sb.to_string()
}

///|
/// Run `body` inside an instrumented stack frame, closing the frame even when
/// the body raises. This is what a compiler-inserted prologue/epilogue pair
/// looks like when written by hand.
pub fn[T] Runtime::with_stack_frame(
  self : Runtime,
  locals : Array[(String, Int64)],
  function : String,
  file : String,
  line : Int32,
  body : (StackFrameDesc) -> T raise AsanError,
) -> T raise AsanError {
  let frame = self.stack_allocate(locals, function, file, line)
  let result = body(frame) catch {
    err => {
      self.stack_deallocate(frame.base)
      raise err
    }
  }
  self.stack_deallocate(frame.base)
  result
}

///|
/// A byte buffer whose every access is shadow-checked.
///
/// This is the portable stand-in for a raw C buffer: MoonBit's own arrays are
/// GC-managed and cannot be overrun, so code that wants to exercise (or be
/// protected by) the sanitizer models its unsafe memory here.
#derive(Debug)
pub struct SanitizedBuffer {
  beg : Int64
  size : Int64
  /// True when this buffer owns its allocation and `free` should release it.
  owned : Bool
}

///|
/// Allocate a sanitized buffer of `size` bytes through the ASan allocator.
pub fn SanitizedBuffer::new(size : Int64) -> SanitizedBuffer raise AsanError {
  let beg = runtime().malloc(size)
  { beg, size, owned: true, }
}

///|
/// Wrap an existing region without taking ownership.
pub fn SanitizedBuffer::wrap(beg : Int64, size : Int64) -> SanitizedBuffer {
  { beg, size, owned: false, }
}

///|
/// First address of the buffer.
pub fn SanitizedBuffer::address(self : SanitizedBuffer) -> Int64 {
  self.beg
}

///|
/// Declared length in bytes.
pub fn SanitizedBuffer::length(self : SanitizedBuffer) -> Int64 {
  self.size
}

///|
/// Checked byte read at `index`.
pub fn SanitizedBuffer::get(
  self : SanitizedBuffer,
  index : Int64,
) -> Int32 raise AsanError {
  runtime().load1(self.beg + index)
}

///|
/// Checked byte write at `index`.
pub fn SanitizedBuffer::set(
  self : SanitizedBuffer,
  index : Int64,
  value : Int32,
) -> Unit raise AsanError {
  runtime().store1(self.beg + index, value)
}

///|
/// Checked multi-byte read.
pub fn SanitizedBuffer::read(
  self : SanitizedBuffer,
  index : Int64,
  width : Int32,
) -> Int64 raise AsanError {
  runtime().checked_read(self.beg + index, width)
}

///|
/// Checked multi-byte write.
pub fn SanitizedBuffer::write(
  self : SanitizedBuffer,
  index : Int64,
  width : Int32,
  value : Int64,
) -> Unit raise AsanError {
  runtime().checked_write(self.beg + index, width, value)
}

///|
/// Checked fill of the whole buffer.
pub fn SanitizedBuffer::fill(
  self : SanitizedBuffer,
  value : Int32,
) -> Unit raise AsanError {
  ignore(runtime().memset(self.beg, value, self.size))
}

///|
/// Checked copy from another buffer, rejecting overlap like `memcpy`.
pub fn SanitizedBuffer::copy_from(
  self : SanitizedBuffer,
  src : SanitizedBuffer,
) -> Unit raise AsanError {
  let n = if src.size < self.size { src.size } else { self.size }
  ignore(runtime().memcpy(self.beg, src.beg, n))
}

///|
/// A view into the same memory. Accesses through the view are checked against
/// the shadow, so a view that runs past the allocation still reports.
pub fn SanitizedBuffer::slice(
  self : SanitizedBuffer,
  start : Int64,
  len : Int64,
) -> SanitizedBuffer {
  SanitizedBuffer::wrap(self.beg + start, len)
}

///|
/// Write a MoonBit string into the buffer, NUL terminated, with checks.
pub fn SanitizedBuffer::write_string(
  self : SanitizedBuffer,
  text : String,
) -> Unit raise AsanError {
  let bytes = @utf8.encode(text)
  let n = bytes.length().to_int64()
  let rt = runtime()
  rt.check_range(self.beg, n + 1L, Write)
  let mut i = 0
  while i < bytes.length() {
    match bytes.get(i) {
      Some(b) => rt.store1(self.beg + i.to_int64(), b.to_int())
      None => ()
    }
    i = i + 1
  }
  rt.store1(self.beg + n, 0)
}

///|
/// Read the buffer as a NUL-terminated string, validating the terminator.
pub fn SanitizedBuffer::to_string(
  self : SanitizedBuffer,
) -> String raise AsanError {
  let rt = runtime()
  let n = rt.strlen(self.beg)
  let bytes = rt.loadN(self.beg, n)
  @utf8.decode_lossy(bytes.unsafe_reinterpret_as_bytes()[:])
}

///|
/// Release the allocation. Views and non-owned buffers are left alone.
pub fn SanitizedBuffer::free(self : SanitizedBuffer) -> Unit raise AsanError {
  if self.owned {
    runtime().free(self.beg)
  }
}
