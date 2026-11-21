///|
/// Shadow memory scale: one shadow byte describes 16 bytes of application
/// memory.
///
/// HWAddressSanitizer uses a much coarser granularity than AddressSanitizer:
/// one shadow byte per 16-byte *tagging granule* rather than per 8 bytes. The
/// shadow byte holds the *tag* of the granule, not a poison value.
pub const SHADOW_SCALE : Int32 = 4

///|
/// Number of application bytes described by one shadow byte.
pub const SHADOW_GRANULARITY : Int64 = 16L

///|
/// Shadow offset for the simulated 64-bit address space.
///
/// Shadow addresses are `application_address / 16 + offset`. The offset is
/// chosen so that no shadow address ever lands inside an application region:
/// the shadow of the low region sits just above it, the shadow of the high
/// region sits in the gap between the low region and the heap.
pub const DEFAULT_SHADOW_OFFSET : Int64 = 0x0000_8000_0000L

///|
/// Low application memory: the region user allocations live in.
pub const LOW_MEM_BEG : Int64 = 0x0000_0000_0000L

///|
pub const LOW_MEM_END : Int64 = 0x0000_7fff_ffffL

///|
/// High application memory: stack frames and globals live here.
pub const HIGH_MEM_BEG : Int64 = 0x0000_2000_0000_0000L

///|
pub const HIGH_MEM_END : Int64 = 0x0000_2007_ffff_ffffL

///|
/// The heap region the allocator hands out from.
pub const ALLOCATOR_SPACE : Int64 = 0x0000_3000_0000_0000L

///|
pub const ALLOCATOR_SIZE : Int64 = 0x0000_1000_0000_0000L

///|
/// Translate an application address into its shadow address.
pub fn mem_to_shadow(addr : Int64) -> Int64 {
  (addr >> SHADOW_SCALE) + DEFAULT_SHADOW_OFFSET
}

///|
/// Translate a shadow address back into the application address it describes.
pub fn shadow_to_mem(shadow : Int64) -> Int64 {
  (shadow - DEFAULT_SHADOW_OFFSET) << SHADOW_SCALE
}

///|
/// Round `addr` down to the start of its tagging granule.
pub fn granule_start(addr : Int64) -> Int64 {
  addr & -SHADOW_GRANULARITY
}

///|
/// Offset of `addr` inside its tagging granule, in `0..15`.
pub fn granule_offset(addr : Int64) -> Int64 {
  addr & (SHADOW_GRANULARITY - 1L)
}

///|
/// True when `addr` falls inside the shadow region, which is never valid
/// application memory.
pub fn is_shadow_addr(addr : Int64) -> Bool {
  let shadow = mem_to_shadow(addr)
  shadow >= DEFAULT_SHADOW_OFFSET &&
  shadow <
  DEFAULT_SHADOW_OFFSET + (LOW_MEM_END - LOW_MEM_BEG) / SHADOW_GRANULARITY
}

///|
/// Sparse shadow memory.
///
/// Pages are materialised on first touch, so the whole simulated address space
/// can be addressed without reserving terabytes of storage. Unmaterialised
/// pages read as zero, which is the "no tag" state: a granule with tag zero
/// only matches a pointer that carries tag zero.
pub struct TagShadow {
  pages : Map[Int64, FixedArray[Byte]]
}

///|
pub fn TagShadow::new() -> TagShadow {
  { pages: Map::new(), }
}

///|
/// Size in bytes of one shadow page.
const SHADOW_PAGE_SIZE : Int32 = 4096

///|
fn TagShadow::page(self : TagShadow, shadow_addr : Int64) -> FixedArray[Byte] {
  let key = shadow_addr >> 12
  match self.pages.get(key) {
    Some(p) => p
    None => {
      let p : FixedArray[Byte] = FixedArray::make(SHADOW_PAGE_SIZE, b'\x00')
      self.pages.set(key, p)
      p
    }
  }
}

///|
/// The tag stored for the granule containing `addr`.
pub fn TagShadow::get(self : TagShadow, addr : Int64) -> Int32 {
  let saddr = mem_to_shadow(addr)
  match self.pages.get(saddr >> 12) {
    Some(p) => p[(saddr & 0xfffL).to_int()].to_int()
    None => 0
  }
}

///|
/// Store `tag` for the granule containing `addr`.
pub fn TagShadow::set(self : TagShadow, addr : Int64, tag : Int32) -> Unit {
  let saddr = mem_to_shadow(addr)
  let p = self.page(saddr)
  p[(saddr & 0xfffL).to_int()] = tag.to_byte()
}

///|
/// Store `tag` for every granule fully covered by `[beg, beg + size)`.
///
/// `beg` must be granule aligned and `size` a multiple of the granularity,
/// mirroring upstream's `TagMemoryAligned`.
pub fn TagShadow::set_range(
  self : TagShadow,
  beg : Int64,
  size : Int64,
  tag : Int32,
) -> Unit {
  let mut addr = beg
  let end = beg + size
  while addr < end {
    self.set(addr, tag)
    addr = addr + SHADOW_GRANULARITY
  }
}

///|
/// Clear the tag of every granule fully covered by `[beg, beg + size)`.
pub fn TagShadow::clear_range(
  self : TagShadow,
  beg : Int64,
  size : Int64,
) -> Unit {
  self.set_range(beg, size, 0)
}

///|
/// Number of materialised shadow pages, for statistics.
pub fn TagShadow::page_count(self : TagShadow) -> Int32 {
  self.pages.length()
}
