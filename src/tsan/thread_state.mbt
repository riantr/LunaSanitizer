///|
/// The state the sanitizer keeps for one thread.
///
/// The vector clock of a thread is versioned: a new version is created every
/// time the thread publishes or takes over a clock, and every remembered
/// access points at the version that was current when it happened. That keeps
/// the access path free of allocations while still allowing an exact
/// happens-before comparison later on.
///
/// Every buffer a thread owns is preallocated, so the sanitizer never
/// allocates while a worker thread is running. The mutable fields live behind
/// `Ref`s because MoonBit structs have value semantics: copies of a
/// `ThreadState` have to observe the same thread.
pub(all) struct ThreadState {
  index : @ref.Ref[Int32]
  tid : @ref.Ref[ThreadId]
  name : @ref.Ref[String]
  /// The clock versions this thread produced.
  history : FixedArray[VectorClock]
  /// The number of versions that were filled in.
  history_len : @ref.Ref[Int32]
  /// The version that is currently current.
  version : @ref.Ref[Int32]
  /// The mutexes the thread holds, in acquisition order.
  held : @ref.Ref[FixedArray[Int64]]
  held_len : @ref.Ref[Int32]
  /// The logical stack of the thread.
  stack : @ref.Ref[FixedArray[StackFrame]]
  stack_len : @ref.Ref[Int32]
  alive : @ref.Ref[Bool]
  reports : @ref.Ref[Int32]
}

///|
/// A fresh thread state with `versions` clock versions, room for `held`
/// mutexes and a logical stack of `depth` frames.
pub fn ThreadState::new(
  index : Int32,
  tid : ThreadId,
  name : String,
  clock_size : Int32,
  versions : Int32,
  held : Int32,
  depth : Int32,
) -> ThreadState {
  // Every version needs its own clock: `FixedArray::make` would let all of
  // them share a single one.
  let history = FixedArray::make(versions, VectorClock::new(clock_size))
  let mut v = 1
  while v < versions {
    history[v] = VectorClock::new(clock_size)
    v = v + 1
  }
  history[0].set(index, 1L)
  {
    index: @ref.Ref(index),
    tid: @ref.Ref(tid),
    name: @ref.Ref(name),
    history,
    history_len: @ref.Ref(1),
    version: @ref.Ref(0),
    held: @ref.Ref(FixedArray::make(held, 0L)),
    held_len: @ref.Ref(0),
    stack: @ref.Ref(FixedArray::make(depth, { loc: "", })),
    stack_len: @ref.Ref(0),
    alive: @ref.Ref(true),
    reports: @ref.Ref(0),
  }
}

///|
/// Reset the thread so that it can be used again.
pub fn ThreadState::reset(
  self : ThreadState,
  index : Int32,
  tid : ThreadId,
  name : String,
) -> Unit {
  self.index.val = index
  self.tid.val = tid
  self.name.val = name
  self.alive.val = true
  self.version.val = 0
  self.history_len.val = 1
  self.history[0].clear()
  self.history[0].set(index, 1L)
  self.held_len.val = 0
  self.stack_len.val = 0
}

///|
/// Publish everything this thread did so far.
///
/// This is the release half of a synchronisation event. When the thread
/// produced more clock versions than the runtime reserved, the clock stops
/// advancing; the sanitizer then reports fewer races rather than wrong ones.
pub fn ThreadState::release(self : ThreadState) -> Unit {
  let version = self.version.val
  if version + 1 >= self.history.length() {
    return
  }
  self.history[version].copy_into(self.history[version + 1])
  self.history[version + 1].advance(self.index.val)
  self.version.val = version + 1
  self.history_len.val = version + 2
}

///|
/// Take over everything another clock published.
///
/// This is the acquire half of a synchronisation event.
pub fn ThreadState::acquire(self : ThreadState, other : VectorClock) -> Unit {
  let version = self.version.val
  if version + 1 >= self.history.length() {
    return
  }
  self.history[version].copy_into(self.history[version + 1])
  self.history[version + 1].merge(other)
  self.version.val = version + 1
  self.history_len.val = version + 2
}

///|
/// The clock as it was at `version`.
pub fn ThreadState::clock_at(
  self : ThreadState,
  version : Int32,
) -> VectorClock? {
  if version < 0 || version >= self.history_len.val {
    return None
  }
  Some(self.history[version])
}

///|
/// The clock the thread currently holds.
pub fn ThreadState::current_clock(self : ThreadState) -> VectorClock {
  self.history[self.version.val]
}

///|
/// A reference to the clock the thread currently holds.
pub fn ThreadState::clock_ref(self : ThreadState) -> ClockRef {
  { tid: self.tid.val, version: self.version.val, }
}

///|
/// The number of clock versions the thread produced.
pub fn ThreadState::version_count(self : ThreadState) -> Int32 {
  self.history_len.val
}

///|
/// Push a logical stack frame.
pub fn ThreadState::push_frame(self : ThreadState, loc : SourceLoc) -> Unit {
  let len = self.stack_len.val
  if len >= self.stack.val.length() {
    return
  }
  self.stack.val[len] = { loc: loc.to_string(), }
  self.stack_len.val = len + 1
}

///|
/// Pop the innermost logical stack frame.
pub fn ThreadState::pop_frame(self : ThreadState) -> Unit {
  if self.stack_len.val > 0 {
    self.stack_len.val = self.stack_len.val - 1
  }
}

///|
/// The logical stack of the thread, innermost frame first.
///
/// The frames are copied into a fresh array, which allocates; the sanitizer
/// therefore only calls this on the thread that renders the reports.
pub fn ThreadState::stack_trace(self : ThreadState) -> Array[StackFrame] {
  let out = []
  let mut i = self.stack_len.val - 1
  while i >= 0 {
    out.push(self.stack.val[i])
    i = i - 1
  }
  out
}

///|
/// Remember that a mutex is held by this thread.
pub fn ThreadState::push_mutex(self : ThreadState, id : Int64) -> Unit {
  let len = self.held_len.val
  if len >= self.held.val.length() {
    return
  }
  self.held.val[len] = id
  self.held_len.val = len + 1
}

///|
/// Forget a mutex the thread no longer holds.
pub fn ThreadState::pop_mutex(self : ThreadState, id : Int64) -> Unit {
  let mut i = 0
  while i < self.held_len.val {
    if self.held.val[i] == id {
      let mut j = i
      while j + 1 < self.held_len.val {
        self.held.val[j] = self.held.val[j + 1]
        j = j + 1
      }
      self.held_len.val = self.held_len.val - 1
      return
    }
    i = i + 1
  }
}

///|
/// True when the thread currently holds the mutex.
pub fn ThreadState::holds_mutex(self : ThreadState, id : Int64) -> Bool {
  let mut i = 0
  while i < self.held_len.val {
    if self.held.val[i] == id {
      return true
    }
    i = i + 1
  }
  false
}

///|
/// The mutexes the thread holds, in acquisition order.
pub fn ThreadState::held_mutexes(self : ThreadState) -> Array[Int64] {
  let out = []
  let mut i = 0
  while i < self.held_len.val {
    out.push(self.held.val[i])
    i = i + 1
  }
  out
}
