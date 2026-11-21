///|
/// The state the sanitizer keeps for one mutex.
///
/// The sanitizer owns a fixed number of mutex slots, so creating a mutex
/// never allocates.
pub(all) struct MutexState {
  id : Int64
  /// The thread that published the current clock, -1 when there is none.
  clock_tid : @ref.Ref[Int64]
  /// The version of that thread's clock.
  clock_version : @ref.Ref[Int32]
  /// The thread that owns the mutex, -1 when it is free.
  owner : @ref.Ref[Int64]
  /// How often the owner acquired the mutex recursively.
  recursion : @ref.Ref[Int32]
  /// True once the mutex was destroyed.
  destroyed : @ref.Ref[Bool]
  /// The thread that locked the mutex last.
  lock_tid : @ref.Ref[Int64]
  /// Where the mutex was locked last.
  lock_loc : @ref.Ref[SourceLoc]
  /// The identifier of the real mutex backing this one.
  native : Int64
}

///|
/// A fresh, unlocked mutex state.
pub fn MutexState::new(id : Int64, native : Int64) -> MutexState {
  {
    id,
    clock_tid: @ref.Ref(-1L),
    clock_version: @ref.Ref(0),
    owner: @ref.Ref(-1L),
    recursion: @ref.Ref(0),
    destroyed: @ref.Ref(false),
    lock_tid: @ref.Ref(-1L),
    lock_loc: @ref.Ref(empty_mutex_loc()),
    native,
  }
}

///|
/// A source location that carries no information.
#callsite(autofill(loc))
fn empty_mutex_loc(loc~ : SourceLoc) -> SourceLoc {
  loc
}

///|
/// True when some thread owns the mutex.
pub fn MutexState::is_locked(self : MutexState) -> Bool {
  self.owner.val >= 0L
}

///|
/// The clock the last unlocker published.
pub fn MutexState::clock_ref(self : MutexState) -> ClockRef? {
  if self.clock_tid.val < 0L {
    return None
  }
  Some({ tid: self.clock_tid.val, version: self.clock_version.val, })
}

///|
/// The table of mutexes the sanitizer owns.
pub(all) struct MutexTable {
  slots : FixedArray[MutexState]
  count : @ref.Ref[Int32]
}

///|
/// A table with room for `capacity` mutexes.
pub fn MutexTable::new(capacity : Int32) -> MutexTable {
  let size = if capacity < 1 { 1 } else { capacity }
  // Every slot needs its own state: `FixedArray::make` would let all of
  // them share a single one.
  let slots = FixedArray::make(size, MutexState::new(0L, -1L))
  let mut i = 1
  while i < size {
    slots[i] = MutexState::new(0L, -1L)
    i = i + 1
  }
  { slots, count: @ref.Ref(0), }
}

///|
/// Create a mutex and return its identifier, or zero when the table is full.
pub fn MutexTable::create(self : MutexTable) -> Int64 {
  let count = self.count.val
  if count >= self.slots.length() {
    return 0L
  }
  let id = count.to_int64() + 1L
  let native = @nativemem.mutex_create()
  self.slots[count] = MutexState::new(id, native)
  self.count.val = count + 1
  id
}

///|
/// The state of a mutex.
pub fn MutexTable::get(self : MutexTable, id : Int64) -> MutexState? {
  if id <= 0L || id > self.count.val.to_int64() {
    return None
  }
  Some(self.slots[(id - 1L).to_int()])
}

///|
/// Forget every mutex the table holds.
pub fn MutexTable::reset(self : MutexTable) -> Unit {
  self.count.val = 0
  let mut i = 0
  while i < self.slots.length() {
    self.slots[i] = MutexState::new(0L, -1L)
    i = i + 1
  }
}

///|
/// The number of mutexes the table holds.
pub fn MutexTable::size(self : MutexTable) -> Int32 {
  self.count.val
}

///|
/// The lock order graph of the sanitizer.
///
/// An edge `a -> b` means that some thread acquired `b` while it already held
/// `a`. A cycle in that graph is a potential deadlock.
///
/// The edges live in a preallocated array, so recording an edge never
/// allocates.
pub(all) struct LockOrder {
  from : FixedArray[Int64]
  to : FixedArray[Int64]
  count : @ref.Ref[Int32]
}

///|
/// A graph with room for `capacity` edges.
pub fn LockOrder::new(capacity : Int32) -> LockOrder {
  let size = if capacity < 1 { 1 } else { capacity }
  {
    from: FixedArray::make(size, 0L),
    to: FixedArray::make(size, 0L),
    count: @ref.Ref(0),
  }
}

///|
/// Record that `b` was locked while `a` was held.
pub fn LockOrder::add_edge(self : LockOrder, a : Int64, b : Int64) -> Unit {
  let count = self.count.val
  let mut i = 0
  while i < count {
    if self.from[i] == a && self.to[i] == b {
      return
    }
    i = i + 1
  }
  if count >= self.from.length() {
    return
  }
  self.from[count] = a
  self.to[count] = b
  self.count.val = count + 1
}

///|
/// The mutexes that were observed to be locked after `a`.
pub fn LockOrder::successors(self : LockOrder, a : Int64) -> Array[Int64] {
  let out = []
  let mut i = 0
  while i < self.count.val {
    if self.from[i] == a {
      out.push(self.to[i])
    }
    i = i + 1
  }
  out
}

///|
/// True when `to` is reachable from `from` along the lock order edges.
pub fn LockOrder::has_path(self : LockOrder, from : Int64, to : Int64) -> Bool {
  let seen = [from]
  let queue = [from]
  while queue.length() > 0 {
    let cur = queue[0]
    let _ = queue.remove(0)
    for next in self.successors(cur) {
      if next == to {
        return true
      }
      if !seen.contains(next) {
        seen.push(next)
        queue.push(next)
      }
    }
  }
  false
}

///|
/// Forget every edge the graph holds.
pub fn LockOrder::reset(self : LockOrder) -> Unit {
  self.count.val = 0
}

///|
/// The number of edges the graph holds.
pub fn LockOrder::size(self : LockOrder) -> Int32 {
  self.count.val
}
