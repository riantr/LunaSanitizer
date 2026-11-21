///|
/// Upstream compiler-rt shadow layout: eight application bytes share one
/// shadow cell.
pub const K_SHADOW_GRANULARITY : Int64 = 8L

///|
/// Number of application bytes one shadow cell covers.
pub const K_SHADOW_CELL_SIZE : Int64 = 4L

///|
/// The shadow byte value of addressable memory.
pub const K_SHADOW_ADDRESSABLE : Int32 = 0

///|
/// Upstream `kShadowHeapFree`.
pub const K_SHADOW_HEAP_FREE : Int32 = 1

///|
/// Upstream `kShadowHeapLeftRedzone`.
pub const K_SHADOW_HEAP_LEFT_REDZONE : Int32 = 2

///|
/// Upstream `kShadowHeapRightRedzone`.
pub const K_SHADOW_HEAP_RIGHT_REDZONE : Int32 = 3

///|
/// Upstream `kShadowHeapLeftMagic`.
pub const K_SHADOW_HEAP_LEFT_MAGIC : Int32 = 4

///|
/// Upstream `kShadowHeapRightMagic`.
pub const K_SHADOW_HEAP_RIGHT_MAGIC : Int32 = 5

///|
/// Upstream `kShadowStackLeftMagic`.
pub const K_SHADOW_STACK_LEFT_MAGIC : Int32 = 6

///|
/// Upstream `kShadowStackRightMagic`.
pub const K_SHADOW_STACK_RIGHT_MAGIC : Int32 = 7

///|
/// Upstream `kShadowGlobalMagic`.
pub const K_SHADOW_GLOBAL_MAGIC : Int32 = 8

///|
/// Upstream `kShadowInlineAsmMagic`.
pub const K_SHADOW_INLINE_ASM_MAGIC : Int32 = 9

///|
/// Upstream `kShadowHeapInternalMagic`.
pub const K_SHADOW_HEAP_INTERNAL_MAGIC : Int32 = 10

///|
/// Upstream `kShadowAllocaLeftMagic`.
pub const K_SHADOW_ALLOCA_LEFT_MAGIC : Int32 = 11

///|
/// Upstream `kShadowAllocaRightMagic`.
pub const K_SHADOW_ALLOCA_RIGHT_MAGIC : Int32 = 12

///|
/// Upstream `kShadowInvalidMagic`.
pub const K_SHADOW_INVALID_MAGIC : Int32 = 13

///|
/// Upstream `kShadowMemFillMagic`.
pub const K_SHADOW_MEM_FILL_MAGIC : Int32 = 14

///|
/// Upstream `kShadowFuncEntryMagic`.
pub const K_SHADOW_FUNC_ENTRY_MAGIC : Int32 = 15

///|
/// The index of the eight byte granule that holds `addr`.
pub fn granule_of(addr : Int64) -> Int64 {
  addr >> 3
}

///|
/// The first address of the granule that holds `addr`.
pub fn granule_start(addr : Int64) -> Int64 {
  granule_of(addr) << 3
}

///|
/// The access kind of a shadow record, as a small integer.
pub fn access_as_int(access : AccessType) -> Int32 {
  match access {
    Read => 1
    Write => 2
    AtomicRead => 3
    AtomicWrite => 4
  }
}

///|
/// The access kind a shadow record describes.
pub fn access_from_int(value : Int32) -> AccessType {
  match value {
    1 => Read
    2 => Write
    3 => AtomicRead
    _ => AtomicWrite
  }
}

///|
/// One remembered access to a granule.
///
/// The shadow of the sanitizer is a flat, preallocated table: the hot path
/// only ever writes into it, so instrumented code never allocates and the
/// garbage collector of MoonBit stays out of the picture.
pub(all) struct ShadowRecord {
  /// The address of the granule this record describes.
  mut addr : Int64
  /// The thread that performed the access.
  mut clock_tid : Int64
  /// The version of that thread's clock at the time of the access.
  mut clock_version : Int32
  /// The kind of access, zero when the slot is empty.
  mut access : Int32
  /// The number of bytes the access touched.
  mut size : Int32
  /// Where the access happened.
  mut loc : SourceLoc
}

///|
/// An empty shadow record.
pub fn ShadowRecord::empty() -> ShadowRecord {
  {
    addr: 0L,
    clock_tid: 0L,
    clock_version: 0,
    access: 0,
    size: 0,
    loc: empty_source_loc(),
  }
}

///|
/// A source location that carries no information.
///
/// MoonBit does not let user code build a `SourceLoc`, so the shadow table
/// starts out with a record whose location is the one of this function.
#callsite(autofill(loc))
fn empty_source_loc(loc~ : SourceLoc) -> SourceLoc {
  loc
}

///|
/// The shadow memory of the sanitizer.
///
/// The table is indexed by the granule address folded into the table size.
/// A record whose address does not match the granule it was found in belongs
/// to a different address that happened to fold onto the same slot; such a
/// record is ignored, which can only hide a race, never invent one.
pub(all) struct ShadowMemory {
  records : FixedArray[ShadowRecord]
  /// The number of granule slots.
  cells : Int32
  /// The number of accesses remembered per slot.
  history_size : Int32
}

///|
/// A shadow with `cells` granule slots that remembers `history_size`
/// accesses per slot.
pub fn ShadowMemory::new(cells : Int32, history_size : Int32) -> ShadowMemory {
  let size = if cells < 1 { 1 } else { cells }
  let history = if history_size < 1 { 1 } else { history_size }
  // Every slot needs its own record: `FixedArray::make` would let all of
  // them share a single one.
  let total = size * history
  let records = FixedArray::make(total, ShadowRecord::empty())
  let mut i = 1
  while i < total {
    records[i] = ShadowRecord::empty()
    i = i + 1
  }
  { records, cells: size, history_size: history, }
}

///|
/// Forget every access the shadow remembers.
pub fn ShadowMemory::reset(self : ShadowMemory) -> Unit {
  let mut i = 0
  while i < self.records.length() {
    self.records[i].access = 0
    self.records[i].addr = 0L
    self.records[i].clock_tid = 0L
    self.records[i].clock_version = 0
    self.records[i].size = 0
    i = i + 1
  }
}

///|
/// The number of granule slots.
pub fn ShadowMemory::cell_count(self : ShadowMemory) -> Int32 {
  self.cells
}

///|
/// The index of the first record of the granule that holds `addr`.
pub fn ShadowMemory::slot_of(self : ShadowMemory, addr : Int64) -> Int32 {
  self.slot_of_granule(granule_of(addr))
}

///|
/// The index of the first record of the granule `g`.
pub fn ShadowMemory::slot_of_granule(self : ShadowMemory, g : Int64) -> Int32 {
  let index = (g & (self.cells.to_int64() - 1L)).to_int()
  index * self.history_size
}

///|
/// The record of the granule that holds `addr`, if the slot describes that
/// very granule.
pub fn ShadowMemory::last_access(
  self : ShadowMemory,
  addr : Int64,
) -> ShadowRecord? {
  self.last_access_granule(granule_of(addr))
}

///|
/// The record of the granule `g`, if the slot describes that very granule.
pub fn ShadowMemory::last_access_granule(
  self : ShadowMemory,
  g : Int64,
) -> ShadowRecord? {
  let slot = self.slot_of_granule(g)
  let granule = g << 3
  let mut i = slot + self.history_size - 1
  while i >= slot {
    let record = self.records[i]
    if record.access != 0 && record.addr == granule {
      return Some(record)
    }
    i = i - 1
  }
  None
}

///|
/// Remember an access to the granule that holds `addr`.
pub fn ShadowMemory::record(
  self : ShadowMemory,
  addr : Int64,
  clock : ClockRef,
  access : AccessType,
  size : Int32,
  loc : SourceLoc,
) -> Unit {
  self.record_granule(granule_of(addr), clock, access, size, loc)
}

///|
/// Remember an access to the granule `g`.
///
/// The oldest record of the slot is dropped when the history is full.
pub fn ShadowMemory::record_granule(
  self : ShadowMemory,
  g : Int64,
  clock : ClockRef,
  access : AccessType,
  size : Int32,
  loc : SourceLoc,
) -> Unit {
  let slot = self.slot_of_granule(g)
  let granule = g << 3
  let mut target = slot
  if self.records[slot].access != 0 && self.records[slot].addr == granule {
    target = slot + self.history_size - 1
    let mut i = slot + 1
    while i < slot + self.history_size {
      if self.records[i].access != 0 && self.records[i].addr == granule {
        self.records[i - 1].addr = self.records[i].addr
        self.records[i - 1].clock_tid = self.records[i].clock_tid
        self.records[i - 1].clock_version = self.records[i].clock_version
        self.records[i - 1].access = self.records[i].access
        self.records[i - 1].size = self.records[i].size
        self.records[i - 1].loc = self.records[i].loc
      }
      i = i + 1
    }
  }
  self.records[target].addr = granule
  self.records[target].clock_tid = clock.tid
  self.records[target].clock_version = clock.version
  self.records[target].access = access_as_int(access)
  self.records[target].size = size
  self.records[target].loc = loc
}

///|
/// Forget everything the sanitizer knows about the granule `g`.
pub fn ShadowMemory::forget(self : ShadowMemory, addr : Int64) -> Unit {
  let g = granule_of(addr)
  let slot = self.slot_of_granule(g)
  let granule = g << 3
  let mut i = slot
  while i < slot + self.history_size {
    if self.records[i].addr == granule {
      self.records[i].access = 0
      self.records[i].addr = 0L
    }
    i = i + 1
  }
}
