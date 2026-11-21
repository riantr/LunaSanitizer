///|
/// A byte address inside the simulated address space.
pub type Addr = Int32

///|
/// Which part of the address space an address belongs to.
#derive(Eq, Debug)
pub(all) enum Region {
  Null
  Globals
  Heap
  Stack
  Unmapped
}

///|
/// Total size of the simulated address space (1 MiB). Data, shadow and origin
/// maps are allocated in parallel, so the footprint is three times this.
pub const SPACE_SIZE : Int32 = 0x100000

///|
pub const NULL_GUARD_END : Int32 = 0x100

///|
pub const GLOBALS_BASE : Int32 = 0x100

///|
pub const GLOBALS_END : Int32 = 0x4000

///|
pub const HEAP_BASE : Int32 = 0x4000

///|
pub const HEAP_END : Int32 = 0xC0000

///|
pub const STACK_BASE : Int32 = 0xC0000

///|
pub const STACK_END : Int32 = 0x100000

///|
pub const ALIGN : Int32 = 16

///|
/// Classify an address by the fixed layout of the address space.
pub fn region_of(addr : Addr) -> Region {
  if addr < 0 || addr >= SPACE_SIZE {
    Unmapped
  } else if addr < NULL_GUARD_END {
    Null
  } else if addr < GLOBALS_END {
    Globals
  } else if addr < HEAP_END {
    Heap
  } else {
    Stack
  }
}
