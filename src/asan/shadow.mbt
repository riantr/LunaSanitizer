///|
/// Shadow memory scale: one shadow byte describes 8 bytes of application memory.
pub const SHADOW_SCALE : Int32 = 3

///|
/// Number of application bytes described by a single shadow byte.
pub const SHADOW_GRANULARITY : Int64 = 8L

///|
/// Shadow offset used by ASan on 64-bit targets (kDefaultShadowOffset64).
pub const DEFAULT_SHADOW_OFFSET : Int64 = 0x7fff8000L

///|
/// Application memory ranges for the 64-bit ASan memory layout.
pub const LOW_MEM_BEG : Int64 = 0x000000000000L

///|
pub const LOW_MEM_END : Int64 = 0x00007fff7fffL

///|
pub const LOW_SHADOW_BEG : Int64 = 0x00007fff8000L

///|
pub const LOW_SHADOW_END : Int64 = 0x00008fff6fffL

///|
pub const SHADOW_GAP_BEG : Int64 = 0x00008fff7000L

///|
pub const SHADOW_GAP_END : Int64 = 0x02008fff6fffL

///|
pub const HIGH_SHADOW_BEG : Int64 = 0x02008fff7000L

///|
pub const HIGH_SHADOW_END : Int64 = 0x10007fff7fffL

///|
pub const HIGH_MEM_BEG : Int64 = 0x10007fff8000L

///|
pub const HIGH_MEM_END : Int64 = 0x7fffffffffffL

///|
/// Primary allocator space used by ASan's 64-bit allocator.
pub const ALLOCATOR_SPACE : Int64 = 0x600000000000L

///|
pub const ALLOCATOR_SIZE : Int64 = 0x40000000000L

///|
/// Shadow value meaning "all 8 bytes of the granule are addressable".
pub const SHADOW_ADDRESSABLE : Int32 = 0x00

///|
/// Poison magics, identical to compiler-rt's `asan_internal.h` constants.
pub const HEAP_LEFT_REDZONE_MAGIC : Int32 = 0xfa

///|
pub const HEAP_RIGHT_REDZONE_MAGIC : Int32 = 0xfb

///|
pub const STACK_LEFT_REDZONE_MAGIC : Int32 = 0xf1

///|
pub const STACK_MID_REDZONE_MAGIC : Int32 = 0xf2

///|
pub const STACK_RIGHT_REDZONE_MAGIC : Int32 = 0xf3

///|
pub const STACK_PARTIAL_REDZONE_MAGIC : Int32 = 0xf4

///|
pub const STACK_AFTER_RETURN_MAGIC : Int32 = 0xf5

///|
pub const INITIALIZATION_ORDER_MAGIC : Int32 = 0xf6

///|
pub const USER_POISONED_MAGIC : Int32 = 0xf7

///|
pub const STACK_AFTER_SCOPE_MAGIC : Int32 = 0xf8

///|
pub const GLOBAL_REDZONE_MAGIC : Int32 = 0xf9

///|
pub const HEAP_FREE_MAGIC : Int32 = 0xfd

///|
pub const INTERNAL_HEAP_MAGIC : Int32 = 0xfe

///|
pub const ARRAY_COOKIE_MAGIC : Int32 = 0xac

///|
pub const CONTAINER_OVERFLOW_MAGIC : Int32 = 0xfc

///|
pub const INTRA_OBJECT_REDZONE_MAGIC : Int32 = 0xbb

///|
pub const ALLOCA_LEFT_MAGIC : Int32 = 0xca

///|
pub const ALLOCA_RIGHT_MAGIC : Int32 = 0xcb

///|
/// Size in bytes of one lazily allocated shadow page.
const SHADOW_PAGE_SIZE : Int32 = 4096

///|
/// Translate an application address into its shadow address.
pub fn mem_to_shadow(addr : Int64) -> Int64 {
  (addr >> SHADOW_SCALE) + DEFAULT_SHADOW_OFFSET
}

///|
/// Translate a shadow address back into the first application byte it describes.
pub fn shadow_to_mem(shadow : Int64) -> Int64 {
  (shadow - DEFAULT_SHADOW_OFFSET) << SHADOW_SCALE
}

///|
/// True when `addr` falls inside the protected shadow gap.
pub fn is_shadow_gap(addr : Int64) -> Bool {
  addr >= SHADOW_GAP_BEG && addr <= SHADOW_GAP_END
}

///|
/// True when `addr` is application memory (low or high) rather than shadow.
pub fn is_app_memory(addr : Int64) -> Bool {
  (addr >= LOW_MEM_BEG && addr <= LOW_MEM_END) ||
  (addr >= HIGH_MEM_BEG && addr <= HIGH_MEM_END)
}

///|
/// Human readable meaning of a shadow byte, used in report legends.
pub fn describe_shadow_value(value : Int32) -> String {
  match value {
    0 => "addressable"
    1..<8 => "partially addressable (\{value} of 8 bytes)"
    _ =>
      match value {
        0xfa => "heap left redzone"
        0xfb => "heap right redzone"
        0xf1 => "stack left redzone"
        0xf2 => "stack mid redzone"
        0xf3 => "stack right redzone"
        0xf4 => "stack partial redzone"
        0xf5 => "stack after return"
        0xf6 => "initialization order"
        0xf7 => "user poisoned"
        0xf8 => "stack after scope"
        0xf9 => "global redzone"
        0xfd => "freed heap region"
        0xfe => "internal heap region"
        0xac => "array cookie"
        0xfc => "container overflow"
        0xbb => "intra object redzone"
        0xca => "alloca left redzone"
        0xcb => "alloca right redzone"
        _ => "unknown poison (\{value})"
      }
  }
}

///|
/// Map a poison magic back to the violation it implies.
pub fn bug_kind_of_shadow(value : Int32) -> BugKind {
  match value {
    0xfa => HeapBufferUnderflow
    0xfb => HeapBufferOverflow
    0xfd => HeapUseAfterFree
    0xf1 => StackBufferUnderflow
    0xf2 => StackBufferOverflow
    0xf3 => StackBufferOverflow
    0xf4 => StackBufferOverflow
    0xf5 => StackUseAfterReturn
    0xf6 => InitializationOrderFiasco
    0xf7 => UseAfterPoison
    0xf8 => StackUseAfterScope
    0xf9 => GlobalBufferOverflow
    0xfc => ContainerOverflow
    0xbb => IntraObjectOverflow
    0xca => DynamicStackBufferOverflow
    0xcb => DynamicStackBufferOverflow
    0xac => HeapBufferUnderflow
    _ => UnknownCrash
  }
}

///|
/// Sparse shadow memory.
///
/// Pages are materialised on first touch, so the full 64-bit shadow address
/// space can be addressed without reserving terabytes of storage. Unmaterialised
/// pages read as zero, exactly like freshly mapped shadow in compiler-rt.
pub struct Shadow {
  pages : Map[Int64, FixedArray[Byte]]
  /// When false, partial granules are poisoned wholesale (ASan's
  /// `poison_partial=0` mode).
  mut poison_partial : Bool
}

///|
pub fn Shadow::new() -> Shadow {
  { pages: Map::new(), poison_partial: true, }
}

///|
fn Shadow::page(self : Shadow, shadow_addr : Int64) -> FixedArray[Byte] {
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
/// Read the shadow byte describing `addr`.
pub fn Shadow::get(self : Shadow, addr : Int64) -> Int32 {
  let saddr = mem_to_shadow(addr)
  let key = saddr >> 12
  match self.pages.get(key) {
    Some(p) => p[(saddr & 0xfffL).to_int()].to_int()
    None => 0
  }
}

///|
/// Write the shadow byte describing `addr`.
pub fn Shadow::set(self : Shadow, addr : Int64, value : Int32) -> Unit {
  let saddr = mem_to_shadow(addr)
  let p = self.page(saddr)
  p[(saddr & 0xfffL).to_int()] = value.to_byte()
}

///|
/// Read a shadow byte by its shadow address (not an application address).
pub fn Shadow::get_by_shadow_addr(self : Shadow, saddr : Int64) -> Int32 {
  let key = saddr >> 12
  match self.pages.get(key) {
    Some(p) => p[(saddr & 0xfffL).to_int()].to_int()
    None => 0
  }
}

///|
/// Number of materialised shadow pages, for statistics.
pub fn Shadow::page_count(self : Shadow) -> Int32 {
  self.pages.length()
}

///|
/// Drop all shadow state.
pub fn Shadow::clear(self : Shadow) -> Unit {
  self.pages.clear()
}

///|
/// Fill `size` shadow bytes starting at the granule of `addr` with `value`.
/// `addr` and `size` must be granule aligned.
fn Shadow::fast_poison(
  self : Shadow,
  addr : Int64,
  size : Int64,
  value : Int32,
) -> Unit {
  if size <= 0L {
    return
  }
  let byte = value.to_byte()
  let mut saddr = mem_to_shadow(addr)
  let send = saddr + (size >> SHADOW_SCALE)
  while saddr < send {
    let p = self.page(saddr)
    let off = (saddr & 0xfffL).to_int()
    let chunk = if send - saddr < (SHADOW_PAGE_SIZE - off).to_int64() {
      (send - saddr).to_int()
    } else {
      SHADOW_PAGE_SIZE - off
    }
    p.fill(byte, start=off, end=off + chunk)
    saddr = saddr + chunk.to_int64()
  }
}

///|
/// Mark `[beg, beg + size)` inaccessible using `value` as the poison magic.
///
/// Unaligned edges follow ASan's partial-granule rules: the granule holding
/// `beg` keeps its addressable prefix, and a trailing partial granule is
/// poisoned conservatively so no poisoned byte can ever be reported as valid.
pub fn Shadow::poison_region(
  self : Shadow,
  beg : Int64,
  size : Int64,
  value : Int32,
) -> Unit {
  if size <= 0L {
    return
  }
  let end = beg + size
  let mut cursor = beg
  if (cursor & 7L) != 0L {
    let granule = cursor & -8L
    let old = self.get(granule)
    let prefix = (cursor & 7L).to_int()
    if self.poison_partial {
      if old < 0x80 {
        // A shadow of 0 means all 8 bytes are addressable, so the addressable
        // prefix is 8, not 0; otherwise poisoning a granule tail is a no-op.
        let addressable = if old == 0 { 8 } else { old }
        self.set(
          granule,
          if addressable < prefix {
            addressable
          } else {
            prefix
          },
        )
      }
    } else if old < 0x80 {
      self.set(granule, value)
    }
    cursor = granule + 8L
  }
  let aligned_end = end & -8L
  if cursor < aligned_end {
    self.fast_poison(cursor, aligned_end - cursor, value)
    cursor = aligned_end
  }
  if cursor < end {
    let old = self.get(cursor)
    let keep = (end & 7L).to_int()
    if self.poison_partial {
      // Only the tail of this granule stays addressable; the prefix encoding
      // cannot express that, so poison the whole granule rather than risk a
      // false negative.
      if old < 0x80 {
        self.set(cursor, if old <= keep { value } else { old })
      }
    } else if old < 0x80 {
      self.set(cursor, value)
    }
  }
}

///|
/// Mark `[beg, beg + size)` accessible again.
pub fn Shadow::unpoison_region(
  self : Shadow,
  beg : Int64,
  size : Int64,
) -> Unit {
  if size <= 0L {
    return
  }
  let end = beg + size
  let mut cursor = beg
  if (cursor & 7L) != 0L {
    let granule = cursor & -8L
    let old = self.get(granule)
    let prefix = (cursor & 7L).to_int()
    if old >= 0x80 || old <= prefix {
      self.set(granule, 0)
    }
    cursor = granule + 8L
  }
  let aligned_end = end & -8L
  if cursor < aligned_end {
    self.fast_poison(cursor, aligned_end - cursor, 0)
    cursor = aligned_end
  }
  if cursor < end {
    let old = self.get(cursor)
    let keep = (end & 7L).to_int()
    if old >= 0x80 {
      self.set(cursor, keep)
    } else if old < keep {
      self.set(cursor, keep)
    }
  }
}

///|
/// True when the single byte at `addr` is poisoned.
pub fn Shadow::address_is_poisoned(self : Shadow, addr : Int64) -> Bool {
  let s = self.get(addr)
  s >= 0x80 || (s > 0 && (addr & 7L).to_int() >= s)
}

///|
/// Return the first poisoned address in `[beg, beg + size)`, or None.
/// Mirrors `__asan_region_is_poisoned`.
pub fn Shadow::region_is_poisoned(
  self : Shadow,
  beg : Int64,
  size : Int64,
) -> Int64? {
  if size <= 0L {
    return None
  }
  let end = beg + size
  let mut addr = beg
  while addr < end {
    let granule = addr & -8L
    let s = self.get(granule)
    if s == 0 {
      addr = granule + 8L
      continue
    }
    if s >= 0x80 {
      return Some(addr)
    }
    let first_bad = granule + s.to_int64()
    if addr >= first_bad {
      return Some(addr)
    }
    if first_bad < end {
      return Some(first_bad)
    }
    return None
  }
  None
}

///|
/// Render the shadow bytes around `addr` the way ASan reports do.
pub fn Shadow::dump_lines(self : Shadow, addr : Int64) -> Array[String] {
  let lines : Array[String] = []
  let saddr = mem_to_shadow(addr)
  let row_base = (saddr & -16L) - 32L
  let mut row = row_base
  while row <= row_base + 64L {
    let sb = StringBuilder()
    let marker = if row <= saddr && saddr < row + 16L { "=>" } else { "  " }
    sb.write_string("\{marker}0x\{row.to_string(radix=16)}: ")
    let mut i = 0
    while i < 16 {
      let here = row + i.to_int64()
      let v = self.get_by_shadow_addr(here)
      let cell = if here == saddr {
        "[\{hex2(v)}]"
      } else if i == 0 {
        hex2(v)
      } else {
        " \{hex2(v)}"
      }
      sb.write_string(cell)
      i = i + 1
    }
    lines.push(sb.to_string())
    row = row + 16L
  }
  lines
}

///|
fn hex2(v : Int32) -> String {
  let digits = "0123456789abcdef"
  let hi = (v >> 4) & 0xf
  let lo = v & 0xf
  digits[hi:hi + 1].to_string() + digits[lo:lo + 1].to_string()
}
