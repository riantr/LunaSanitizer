///|
/// The instrumented address space: payload bytes, shadow bytes and an origin
/// map kept in parallel, plus the allocation table.
///
/// Shadow is byte-granular like MSan's 1:1 mapping, and bit-precise inside each
/// byte. Origins are tracked per 4-byte granule, matching MSan's origin map.
pub struct Space {
  data : FixedArray[Byte]
  shadow : FixedArray[Byte]
  origin_map : FixedArray[Int32]
  origins : Array[@base.Origin]
  allocs : Array[@base.AllocMeta]
  options : @base.Options
  mut heap_top : @base.Addr
  mut stack_top : @base.Addr
  mut global_top : @base.Addr
  quarantine : Array[Int32]
  mut quarantine_bytes : Int32
  free_list : Array[(Int32, Int32)]
  stale : Array[@base.AllocMeta]
  mut next_id : Int32
  mut bytes_allocated : Int32
  mut alloc_count : Int32
}

///|
pub const ORIGIN_GRANULE : Int32 = 4

///|
/// How many retired blocks stay recognizable for use-after-free reports.
pub const STALE_LIMIT : Int32 = 64

///|
pub fn Space::new(options~ : @base.Options = @base.Options::default()) -> Space {
  {
    data: FixedArray::make(@base.SPACE_SIZE, 0),
    shadow: FixedArray::make(@base.SPACE_SIZE, 0),
    origin_map: FixedArray::make(
      @base.SPACE_SIZE / ORIGIN_GRANULE,
      @base.NO_ORIGIN,
    ),
    origins: [],
    allocs: [],
    options,
    heap_top: @base.HEAP_BASE,
    stack_top: @base.STACK_BASE,
    global_top: @base.GLOBALS_BASE,
    quarantine: [],
    quarantine_bytes: 0,
    free_list: [],
    stale: [],
    next_id: 0,
    bytes_allocated: 0,
    alloc_count: 0,
  }
}

///|
pub fn Space::options(self : Space) -> @base.Options {
  self.options
}

///|
pub fn Space::alloc_count(self : Space) -> Int32 {
  self.alloc_count
}

///|
pub fn Space::bytes_allocated(self : Space) -> Int32 {
  self.bytes_allocated
}

///|
fn align_up(n : Int32) -> Int32 {
  (n + @base.ALIGN - 1) / @base.ALIGN * @base.ALIGN
}

///|
pub fn in_bounds(addr : @base.Addr, size : Int32) -> Bool {
  addr >= 0 &&
  size >= 0 &&
  addr <= @base.SPACE_SIZE &&
  size <= @base.SPACE_SIZE - addr
}

///|
/// Raw shadow byte, or `0xFF` for addresses outside the space.
pub fn Space::shadow_byte(self : Space, addr : @base.Addr) -> Byte {
  if addr < 0 || addr >= @base.SPACE_SIZE {
    0xFF
  } else {
    self.shadow[addr]
  }
}

///|
pub fn Space::data_byte(self : Space, addr : @base.Addr) -> Byte {
  if addr < 0 || addr >= @base.SPACE_SIZE {
    0
  } else {
    self.data[addr]
  }
}

///|
/// Read `nbytes` (1, 2, 4 or 8) little-endian, propagating shadow bit for bit.
/// The caller is responsible for having validated the range.
pub fn Space::load(
  self : Space,
  addr : @base.Addr,
  nbytes : Int32,
) -> @shadow.Val {
  let mut bits = 0UL
  let mut sh = 0UL
  for i in 0..<nbytes {
    let b = self.data_byte(addr + i).to_uint64()
    let s = self.shadow_byte(addr + i).to_uint64()
    bits = bits | (b << (i * 8))
    sh = sh | (s << (i * 8))
  }
  @shadow.Val::raw(bits, sh, nbytes * 8)
}

///|
/// Write `val` little-endian, storing its shadow alongside the payload.
pub fn Space::store(self : Space, addr : @base.Addr, val : @shadow.Val) -> Unit {
  let nbytes = val.width / 8
  for i in 0..<nbytes {
    let shift = i * 8
    if addr + i >= 0 && addr + i < @base.SPACE_SIZE {
      self.data[addr + i] = ((val.bits >> shift) & 0xFF).to_byte()
      self.shadow[addr + i] = ((val.shadow >> shift) & 0xFF).to_byte()
    }
  }
}

///|
/// Overwrite shadow without touching payload bytes.
pub fn Space::poison(
  self : Space,
  addr : @base.Addr,
  size : Int32,
  value : Byte,
) -> Unit {
  for i in 0..<size {
    let a = addr + i
    if a >= 0 && a < @base.SPACE_SIZE {
      self.shadow[a] = value
    }
  }
}

///|
/// Fill payload bytes with a known value and mark them initialized.
pub fn Space::fill(
  self : Space,
  addr : @base.Addr,
  size : Int32,
  value : Byte,
) -> Unit {
  for i in 0..<size {
    let a = addr + i
    if a >= 0 && a < @base.SPACE_SIZE {
      self.data[a] = value
      self.shadow[a] = 0
    }
  }
}
