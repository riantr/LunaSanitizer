///|
/// How a piece of memory came into existence.
#derive(Eq, Debug)
pub(all) enum AllocKind {
  Heap
  Stack
  Global
}

///|
#derive(Eq, Debug)
pub(all) enum AllocState {
  Live
  Freed
}

///|
/// Bookkeeping for one allocation, including its redzones.
///
/// `base..base+size` is the user-visible range; `reserved_base..reserved_end`
/// additionally covers the poisoned redzones on both sides.
#derive(Eq, Debug)
pub(all) struct AllocMeta {
  id : Int32
  base : Addr
  size : Int32
  reserved_base : Addr
  reserved_end : Addr
  kind : AllocKind
  name : String
  mut state : AllocState
  alloc_stack : Array[Frame]
  mut free_stack : Array[Frame]
  mut origin : Int32
}

///|
pub fn AllocMeta::contains(self : AllocMeta, addr : Addr) -> Bool {
  addr >= self.base && addr < self.base + self.size
}

///|
pub fn AllocMeta::in_redzone(self : AllocMeta, addr : Addr) -> Bool {
  addr >= self.reserved_base && addr < self.reserved_end && !self.contains(addr)
}
