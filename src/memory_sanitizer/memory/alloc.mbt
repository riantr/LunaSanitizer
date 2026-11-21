///|
/// Outcome of validating a pointer passed to `free`/`realloc`.
#derive(Eq, Debug)
pub(all) enum FreeCheck {
  Ok(@base.AllocMeta)
  DoubleFree(@base.AllocMeta)
  NotMalloced(@base.Region)
}

///|
/// Allocate uninitialized heap memory. Returns 0 when the arena is exhausted,
/// mirroring `malloc` returning NULL.
pub fn Space::malloc(
  self : Space,
  size : Int32,
  stack : Array[@base.Frame],
) -> @base.Addr {
  match self.reserve(size, Heap, stack) {
    None => 0
    Some(meta) => {
      // Fresh heap memory is fully uninitialized: this is MSan's central fact.
      self.poison(meta.base, meta.size, 0xFF)
      let origin = self.new_origin(HeapAllocation, stack)
      self.set_origin(meta.base, meta.size, origin)
      meta.origin = origin
      meta.base
    }
  }
}

///|
/// Allocate zeroed heap memory. `calloc` clears the shadow, which is why the
/// calloc/malloc distinction is the classic MSan teaching example.
pub fn Space::calloc(
  self : Space,
  count : Int32,
  size : Int32,
  stack : Array[@base.Frame],
) -> @base.Addr {
  match self.reserve(count * size, Heap, stack) {
    None => 0
    Some(meta) => {
      self.fill(meta.base, meta.size, 0)
      meta.base
    }
  }
}

///|
/// A stack slot for one local variable. Locals start out uninitialized.
pub fn Space::stack_slot(
  self : Space,
  size : Int32,
  name : String,
  stack : Array[@base.Frame],
) -> @base.Addr {
  match self.reserve(size, Stack, stack, name~) {
    None => 0
    Some(meta) => {
      self.poison(meta.base, meta.size, 0xFF)
      let origin = self.new_origin(StackAllocation, stack)
      self.set_origin(meta.base, meta.size, origin)
      meta.origin = origin
      meta.base
    }
  }
}

///|
/// A global variable. C guarantees static storage is zero-initialized.
pub fn Space::global_slot(
  self : Space,
  size : Int32,
  name : String,
  stack : Array[@base.Frame],
) -> @base.Addr {
  match self.reserve(size, Global, stack, name~) {
    None => 0
    Some(meta) => {
      self.fill(meta.base, meta.size, 0)
      meta.base
    }
  }
}

///|
fn Space::reserve(
  self : Space,
  size : Int32,
  kind : @base.AllocKind,
  stack : Array[@base.Frame],
  name~ : String = "",
) -> @base.AllocMeta? {
  let rz = self.options.redzone
  let payload = align_up(if size < 0 { 0 } else { size })
  let total = rz + payload + rz
  let (start, limit) = match kind {
    Heap => (self.heap_top, @base.HEAP_END)
    Stack => (self.stack_top, @base.STACK_END)
    Global => (self.global_top, @base.GLOBALS_END)
  }
  let mut reserved = if kind == Heap {
    self.take_from_free_list(total)
  } else {
    None
  }
  if reserved is None {
    if start + total > limit {
      return None
    }
    reserved = Some(start)
    match kind {
      Heap => self.heap_top = start + total
      Stack => self.stack_top = start + total
      Global => self.global_top = start + total
    }
  }
  let rbase = match reserved {
    Some(a) => a
    None => return None
  }
  let base = rbase + rz
  let meta : @base.AllocMeta = {
    id: self.next_id,
    base,
    size,
    reserved_base: rbase,
    reserved_end: rbase + total,
    kind,
    name,
    state: Live,
    alloc_stack: stack.copy(),
    free_stack: [],
    origin: @base.NO_ORIGIN,
  }
  self.next_id += 1
  self.alloc_count += 1
  self.bytes_allocated += size
  self.insert_alloc(meta)
  // Redzones are poisoned so that stepping outside the object is caught even
  // when the neighbouring bytes happen to belong to another live object.
  self.poison(rbase, rz, 0xFF)
  self.poison(base + payload, rz, 0xFF)
  for i in 0..<rz {
    if rbase + i >= 0 && rbase + i < @base.SPACE_SIZE {
      self.data[rbase + i] = 0xBE
    }
  }
  Some(meta)
}

///|
fn Space::insert_alloc(self : Space, meta : @base.AllocMeta) -> Unit {
  let mut i = 0
  while i < self.allocs.length() &&
        self.allocs[i].reserved_base < meta.reserved_base {
    i += 1
  }
  self.allocs.insert(i, meta)
}

///|
/// Index of the allocation whose reserved range covers `addr`.
fn Space::find_index(self : Space, addr : @base.Addr) -> Int32? {
  let mut lo = 0
  let mut hi = self.allocs.length() - 1
  while lo <= hi {
    let mid = (lo + hi) / 2
    let a = self.allocs[mid]
    if addr < a.reserved_base {
      hi = mid - 1
    } else if addr >= a.reserved_end {
      lo = mid + 1
    } else {
      return Some(mid)
    }
  }
  None
}

///|
pub fn Space::find(self : Space, addr : @base.Addr) -> @base.AllocMeta? {
  match self.find_index(addr) {
    Some(i) => Some(self.allocs[i])
    None => None
  }
}

///|
pub fn Space::validate_free(self : Space, ptr : @base.Addr) -> FreeCheck {
  match self.find_index(ptr) {
    Some(i) => {
      let meta = self.allocs[i]
      if meta.state is Freed {
        DoubleFree(meta)
      } else if ptr != meta.base || meta.kind is (Stack | Global) {
        NotMalloced(@base.region_of(ptr))
      } else {
        Ok(meta)
      }
    }
    None => NotMalloced(@base.region_of(ptr))
  }
}

///|
/// Release a heap block. The caller must have validated `ptr` first.
pub fn Space::free(
  self : Space,
  ptr : @base.Addr,
  stack : Array[@base.Frame],
) -> Unit {
  match self.validate_free(ptr) {
    Ok(meta) => {
      meta.state = Freed
      meta.free_stack = stack.copy()
      // Freed memory becomes indeterminate again.
      self.poison(meta.base, meta.size, 0xFF)
      self.quarantine.push(meta.id)
      self.quarantine_bytes += meta.reserved_end - meta.reserved_base
      self.drain_quarantine()
    }
    _ => ()
  }
}

///|
/// Retire a stack slot. The address range is handed back immediately, so the
/// metadata moves to the stale table where a later access can still be
/// recognised as a use-after-scope.
pub fn Space::release_stack(self : Space, ptr : @base.Addr) -> Unit {
  match self.find_index(ptr) {
    Some(i) => {
      let meta = self.allocs[i]
      if meta.kind is Stack && meta.state is Live {
        meta.state = Freed
        self.poison(meta.base, meta.size, 0xFF)
        if meta.reserved_end == self.stack_top {
          self.stack_top = meta.reserved_base
        }
        ignore(self.allocs.remove(i))
        self.remember_stale(meta)
      }
    }
    None => ()
  }
}

///|
fn Space::remember_stale(self : Space, meta : @base.AllocMeta) -> Unit {
  self.stale.push(meta)
  if self.stale.length() > STALE_LIMIT {
    ignore(self.stale.remove(0))
  }
}

///|
fn Space::drain_quarantine(self : Space) -> Unit {
  while self.quarantine_bytes > self.options.quarantine_size &&
        self.quarantine.length() > 0 {
    let id = self.quarantine.remove(0)
    match self.index_of_id(id) {
      Some(i) => {
        let meta = self.allocs.remove(i)
        self.quarantine_bytes -= meta.reserved_end - meta.reserved_base
        self.free_list.push(
          (meta.reserved_base, meta.reserved_end - meta.reserved_base),
        )
        self.remember_stale(meta)
      }
      None => ()
    }
  }
}

///|
fn Space::index_of_id(self : Space, id : Int32) -> Int32? {
  for i in 0..<self.allocs.length() {
    if self.allocs[i].id == id {
      return Some(i)
    }
  }
  None
}

///|
fn Space::take_from_free_list(self : Space, total : Int32) -> @base.Addr? {
  for i in 0..<self.free_list.length() {
    let (start, len) = self.free_list[i]
    if len >= total {
      ignore(self.free_list.remove(i))
      if len > total {
        self.free_list.push((start + total, len - total))
      }
      return Some(start)
    }
  }
  None
}

///|
/// Grow or shrink a heap block, preserving the initialization state of the
/// bytes that survive. The caller must have validated `ptr`.
pub fn Space::realloc(
  self : Space,
  ptr : @base.Addr,
  size : Int32,
  stack : Array[@base.Frame],
) -> @base.Addr {
  if ptr == 0 {
    return self.malloc(size, stack)
  }
  let old = match self.find(ptr) {
    Some(m) => m
    None => return 0
  }
  if size == 0 {
    self.free(ptr, stack)
    return 0
  }
  let fresh = self.malloc(size, stack)
  if fresh == 0 {
    return 0
  }
  let keep = if old.size < size { old.size } else { size }
  for i in 0..<keep {
    self.data[fresh + i] = self.data[old.base + i]
    self.shadow[fresh + i] = self.shadow[old.base + i]
  }
  self.move_origins(fresh, old.base, keep)
  self.free(ptr, stack)
  fresh
}

///|
/// Live heap blocks at exit, i.e. the leak report input.
pub fn Space::leaks(self : Space) -> Array[@base.AllocMeta] {
  let out : Array[@base.AllocMeta] = []
  for m in self.allocs {
    if m.kind is Heap && m.state is Live {
      out.push(m)
    }
  }
  out
}

///|
/// Metadata for an address that no longer belongs to a live object.
pub fn Space::find_stale(self : Space, addr : @base.Addr) -> @base.AllocMeta? {
  for m in self.stale {
    if addr >= m.reserved_base && addr < m.reserved_end {
      return Some(m)
    }
  }
  None
}
