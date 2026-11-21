// The tag shadow.
//
// The hardware keeps one four bit tag per sixteen byte granule of application
// memory, and it packs two of those tags into one byte of shadow memory. This
// implementation does the same: one shadow byte describes two granules, so the
// shadow is one eighth of the size of the memory it describes.
//
// An unmaterialised shadow page reads as zero, which is the "no tag" state: a
// granule with tag zero only matches a pointer that carries tag zero.

///|
/// Size of one tagging granule, in bytes. The hardware uses sixteen.
pub const GRANULE_SIZE : Int64 = 16L

///|
/// Shadow memory scale: one shadow byte describes two granules, that is
/// thirty-two bytes of application memory.
pub const SHADOW_SCALE : Int32 = 5

///|
/// Number of application bytes described by one shadow byte.
pub const SHADOW_GRANULARITY : Int64 = 32L

///|
/// Shadow offset for the simulated 64-bit address space.
///
/// Shadow addresses are `application_address / 32 + offset`. The offset is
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
/// Round `addr` down to the start of its granule.
pub fn granule_start(addr : Int64) -> Int64 {
  addr & -GRANULE_SIZE
}

///|
/// Offset of `addr` inside its granule, in `0..15`.
pub fn granule_offset(addr : Int64) -> Int64 {
  addr & (GRANULE_SIZE - 1L)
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
/// can be addressed without reserving terabytes of storage.
pub struct TagShadow {
  pages : Map[Int64, FixedArray[Byte]]
}

///|
pub fn TagShadow::new() -> TagShadow {
  { pages: Map([]), }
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
/// The shadow byte that holds the tag of the granule containing `addr`.
fn TagShadow::byte_at(self : TagShadow, shadow_addr : Int64) -> Int32 {
  match self.pages.get(shadow_addr >> 12) {
    Some(p) => p[(shadow_addr & 0xfffL).to_int()].to_int()
    None => 0
  }
}

///|
/// The index of the nibble that holds the tag of the granule containing `addr`.
///
/// The low nibble of a shadow byte describes the first of the two granules it
/// covers, the high nibble the second one.
fn tag_nibble(addr : Int64) -> Int32 {
  ((addr >> 4) & 1L).to_int()
}

///|
/// The tag stored for the granule containing `addr`.
pub fn TagShadow::get(self : TagShadow, addr : Int64) -> Int32 {
  let shadow_addr = mem_to_shadow(addr)
  let byte = self.byte_at(shadow_addr)
  let shift = tag_nibble(addr) * 4
  (byte >> shift) & 0xf
}

///|
/// Store `tag` for the granule containing `addr`.
pub fn TagShadow::set(self : TagShadow, addr : Int64, tag : Int32) -> Unit {
  let shadow_addr = mem_to_shadow(addr)
  let p = self.page(shadow_addr)
  let index = (shadow_addr & 0xfffL).to_int()
  let shift = tag_nibble(addr) * 4
  let old = p[index].to_int()
  let cleared = old & (0xff - (0xf << shift))
  let value = cleared | ((tag & 0xf) << shift)
  p[index] = value.to_byte()
}

///|
/// Store `tag` for every granule fully covered by `[beg, beg + size)`.
///
/// `beg` must be granule aligned and `size` a multiple of the granule size,
/// mirroring the hardware's requirement that a tagged region covers whole
/// granules.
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
    addr = addr + GRANULE_SIZE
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
