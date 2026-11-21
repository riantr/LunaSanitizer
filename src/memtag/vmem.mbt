// The virtual memory the sanitizer operates on.
//
// MoonBit has no pointer tagging and no raw pointer arithmetic, so the
// sanitizer keeps its own address space, exactly like the sibling
// AddressSanitizer package does. Two backends exist:
//
// - `Portable` simulates the address space inside MoonBit-managed pages, so
//   the whole runtime works on wasm, wasm-gc and js.
// - `Native` sources the sanitized heap from the C allocator through the
//   `internal/nativemem` bridge, so memory obtained through C interop carries
//   real process addresses.
//
// The two modes differ only in where the bytes live; every address-level
// operation above this layer is identical.

///|
/// Where the sanitized address space lives.
#derive(Eq, Debug)
pub(all) enum MemoryMode {
  Portable
  Native
}

///|
/// Size of one application memory page.
const VM_PAGE_SIZE : Int32 = 4096

///|
/// The sanitized application address space.
pub struct VirtualMemory {
  mode : MemoryMode
  /// Page contents, only used in `Portable` mode.
  storage : Map[Int64, FixedArray[Byte]]
  /// Page-granular reservation set, authoritative in `Native` mode.
  mapped : Map[Int64, Unit]
  mut mapped_bytes : Int64
  mut peak_bytes : Int64
}

///|
pub fn VirtualMemory::new(mode : MemoryMode) -> VirtualMemory {
  { mode, storage: Map([]), mapped: Map([]), mapped_bytes: 0L, peak_bytes: 0L, }
}

///|
/// The backing mode of this address space.
pub fn VirtualMemory::mode(self : VirtualMemory) -> MemoryMode {
  self.mode
}

///|
pub impl Show for MemoryMode with fn to_string(self : MemoryMode) -> String {
  match self {
    Portable => "Portable"
    Native => "Native"
  }
}

///|
/// Materialise every page touched by `[addr, addr + size)`.
pub fn VirtualMemory::map_region(
  self : VirtualMemory,
  addr : Int64,
  size : Int64,
) -> Unit {
  if size <= 0L {
    return
  }
  let first = addr >> 12
  let last = (addr + size - 1L) >> 12
  let mut key = first
  while key <= last {
    if !self.mapped.contains(key) {
      self.mapped.set(key, ())
      self.mapped_bytes = self.mapped_bytes + VM_PAGE_SIZE.to_int64()
      if self.mapped_bytes > self.peak_bytes {
        self.peak_bytes = self.mapped_bytes
      }
      if self.mode == Portable {
        self.storage.set(key, FixedArray::make(VM_PAGE_SIZE, b'\x00'))
      }
    }
    key = key + 1L
  }
}

///|
/// Release every page fully contained in `[addr, addr + size)`.
pub fn VirtualMemory::unmap_region(
  self : VirtualMemory,
  addr : Int64,
  size : Int64,
) -> Unit {
  if size <= 0L {
    return
  }
  let page = VM_PAGE_SIZE.to_int64()
  let first = round_up_to(addr, page) >> 12
  let last = (round_down_to(addr + size, page) >> 12) - 1L
  let mut key = first
  while key <= last {
    if self.mapped.contains(key) {
      self.mapped.remove(key)
      self.storage.remove(key)
      self.mapped_bytes = self.mapped_bytes - page
    }
    key = key + 1L
  }
}

///|
/// True when the page holding `addr` is part of the address space.
pub fn VirtualMemory::is_mapped(self : VirtualMemory, addr : Int64) -> Bool {
  self.mapped.contains(addr >> 12)
}

///|
/// True when every byte of `[addr, addr + size)` is mapped.
pub fn VirtualMemory::is_mapped_range(
  self : VirtualMemory,
  addr : Int64,
  size : Int64,
) -> Bool {
  if size <= 0L {
    return self.is_mapped(addr)
  }
  let first = addr >> 12
  let last = (addr + size - 1L) >> 12
  let mut key = first
  while key <= last {
    if !self.mapped.contains(key) {
      return false
    }
    key = key + 1L
  }
  true
}

///|
/// Bytes currently mapped.
pub fn VirtualMemory::mapped_bytes(self : VirtualMemory) -> Int64 {
  self.mapped_bytes
}

///|
/// High-water mark of mapped bytes.
pub fn VirtualMemory::peak_bytes(self : VirtualMemory) -> Int64 {
  self.peak_bytes
}

///|
fn VirtualMemory::page_of(
  self : VirtualMemory,
  addr : Int64,
) -> FixedArray[Byte] {
  let key = addr >> 12
  match self.storage.get(key) {
    Some(p) => p
    None => {
      let p : FixedArray[Byte] = FixedArray::make(VM_PAGE_SIZE, b'\x00')
      self.storage.set(key, p)
      p
    }
  }
}

///|
/// Read a single byte. The caller is responsible for the tag check.
pub fn VirtualMemory::read8(self : VirtualMemory, addr : Int64) -> Int32 {
  if self.mode == Native {
    return @nativemem.read(addr, 1).to_int()
  }
  let p = self.page_of(addr)
  p[(addr & 0xfffL).to_int()].to_int()
}

///|
/// Write a single byte. The caller is responsible for the tag check.
pub fn VirtualMemory::write8(
  self : VirtualMemory,
  addr : Int64,
  value : Int32,
) -> Unit {
  if self.mode == Native {
    @nativemem.write(addr, 1, value.to_int64())
    return
  }
  let p = self.page_of(addr)
  p[(addr & 0xfffL).to_int()] = value.to_byte()
}

///|
/// Read `width` bytes (1, 2, 4 or 8) as a little-endian integer.
pub fn VirtualMemory::read(
  self : VirtualMemory,
  addr : Int64,
  width : Int32,
) -> Int64 {
  if self.mode == Native {
    return @nativemem.read(addr, width)
  }
  let mut result = 0L
  let mut i = 0
  while i < width {
    let b = self.read8(addr + i.to_int64()).to_int64()
    result = result | (b << (i * 8))
    i = i + 1
  }
  result
}

///|
/// Write `width` bytes (1, 2, 4 or 8) from a little-endian integer.
pub fn VirtualMemory::write(
  self : VirtualMemory,
  addr : Int64,
  width : Int32,
  value : Int64,
) -> Unit {
  if self.mode == Native {
    @nativemem.write(addr, width, value)
    return
  }
  let mut i = 0
  while i < width {
    self.write8(addr + i.to_int64(), ((value >> (i * 8)) & 0xffL).to_int())
    i = i + 1
  }
}

///|
/// Copy `n` bytes out of the address space into a fresh buffer.
pub fn VirtualMemory::read_bytes(
  self : VirtualMemory,
  addr : Int64,
  n : Int64,
) -> FixedArray[Byte] {
  let out : FixedArray[Byte] = FixedArray::make(n.to_int(), b'\x00')
  let mut i = 0
  while i < out.length() {
    out[i] = self.read8(addr + i.to_int64()).to_byte()
    i = i + 1
  }
  out
}

///|
/// Copy a buffer into the address space.
pub fn VirtualMemory::write_bytes(
  self : VirtualMemory,
  addr : Int64,
  data : FixedArray[Byte],
) -> Unit {
  let mut i = 0
  while i < data.length() {
    self.write8(addr + i.to_int64(), data[i].to_int())
    i = i + 1
  }
}

///|
/// Fill `n` bytes with `value`.
pub fn VirtualMemory::fill(
  self : VirtualMemory,
  addr : Int64,
  n : Int64,
  value : Int32,
) -> Unit {
  if n <= 0L {
    return
  }
  if self.mode == Native {
    @nativemem.fill(addr, value, n)
    return
  }
  let byte = value.to_byte()
  let mut cursor = addr
  let end = addr + n
  while cursor < end {
    let p = self.page_of(cursor)
    let off = (cursor & 0xfffL).to_int()
    let chunk = if end - cursor < (VM_PAGE_SIZE - off).to_int64() {
      (end - cursor).to_int()
    } else {
      VM_PAGE_SIZE - off
    }
    p.fill(byte, start=off, end=off + chunk)
    cursor = cursor + chunk.to_int64()
  }
}

///|
/// Copy `n` bytes within the address space; regions must not overlap.
pub fn VirtualMemory::copy(
  self : VirtualMemory,
  dst : Int64,
  src : Int64,
  n : Int64,
) -> Unit {
  if n <= 0L {
    return
  }
  if self.mode == Native {
    @nativemem.copy(dst, src, n)
    return
  }
  let mut i = 0L
  while i < n {
    self.write8(dst + i, self.read8(src + i))
    i = i + 1L
  }
}

///|
/// Copy `n` bytes within the address space, overlap safe.
pub fn VirtualMemory::move_bytes(
  self : VirtualMemory,
  dst : Int64,
  src : Int64,
  n : Int64,
) -> Unit {
  if n <= 0L {
    return
  }
  if self.mode == Native {
    @nativemem.move_bytes(dst, src, n)
    return
  }
  if dst <= src {
    self.copy(dst, src, n)
    return
  }
  let mut i = n - 1L
  while i >= 0L {
    self.write8(dst + i, self.read8(src + i))
    i = i - 1L
  }
}

///|
/// Read a NUL-terminated string, stopping at `limit` bytes.
/// Returns the bytes before the terminator and whether one was found.
pub fn VirtualMemory::read_cstring(
  self : VirtualMemory,
  addr : Int64,
  limit : Int64,
) -> (FixedArray[Byte], Bool) {
  let out : Array[Byte] = []
  let mut i = 0L
  while i < limit {
    let b = self.read8(addr + i)
    if b == 0 {
      return (FixedArray::from_array(out[:]), true)
    }
    out.push(b.to_byte())
    i = i + 1L
  }
  (FixedArray::from_array(out[:]), false)
}
