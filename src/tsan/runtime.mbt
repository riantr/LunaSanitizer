///|
/// The sanitizer runtime.
///
/// One runtime exists per process. It owns the shadow memory, the thread
/// table, the mutex table and the lock order graph. Every buffer is
/// preallocated when the runtime is created, so instrumented code never
/// allocates and the garbage collector of MoonBit stays out of the picture
/// while worker threads run.
///
/// The mutable counters live behind `Ref`s because MoonBit structs have value
/// semantics; copies of a `Runtime` therefore observe the same state.
pub(all) struct Runtime {
  options : @ref.Ref[Options]
  /// The preallocated thread states.
  threads : FixedArray[ThreadState]
  thread_count : @ref.Ref[Int32]
  /// Maps a platform thread id onto a slot of `threads`.
  tids : Int64Map
  shadow : ShadowMemory
  mutexes : MutexTable
  /// Maps a user visible mutex address onto a mutex of the sanitizer.
  mutex_ids : Int64Map
  lock_order : LockOrder
  /// The reports the sanitizer produced.
  reports : FixedArray[Report]
  report_count : @ref.Ref[Int32]
  /// The number of reports that were already printed.
  rendered : @ref.Ref[Int32]
  /// The clock a thread published for an address.
  annotations : Int64Map
  /// The version of that clock.
  annotation_versions : Int64Map
  /// The size of the allocations the sanitizer knows about.
  allocations : Int64Map
  /// The races that were already reported, keyed by granule.
  reported : Int64Map
  races : @ref.Ref[Int32]
  pid : Int64
}

///|
/// The lock that guards every shared object of the sanitizer.
///
/// MoonBit counts references without atomics, so two threads that touch the
/// same object at the same time corrupt its reference count. Every access to
/// the state of the sanitizer therefore happens under this lock, and the
/// copies of the state are dropped before the lock is released again.
let engine_lock : @ref.Ref[Int64] = @ref.Ref(-1L)

///|
/// Take the engine lock.
pub fn lock_engine() -> Unit {
  let _ = @nativemem.mutex_lock(engine_lock.val)
}

///|
/// Release the engine lock.
pub fn unlock_engine() -> Unit {
  let _ = @nativemem.mutex_unlock(engine_lock.val)
}

///|
/// The default number of thread slots.
pub const DEFAULT_MAX_THREADS : Int32 = 32

///|
/// The default number of clock versions per thread.
pub const DEFAULT_CLOCK_VERSIONS : Int32 = 32

///|
/// The default number of shadow cells.
pub const DEFAULT_SHADOW_CELLS : Int32 = 32768

///|
/// The default number of mutex slots.
pub const DEFAULT_MAX_MUTEXES : Int32 = 256

///|
/// The default number of reports the sanitizer keeps.
pub const DEFAULT_MAX_REPORTS : Int32 = 1024

///|
/// The default number of edges in the lock order graph.
pub const DEFAULT_MAX_LOCK_EDGES : Int32 = 4096

///|
/// The default number of allocations the sanitizer tracks.
pub const DEFAULT_MAX_ALLOCATIONS : Int32 = 4096

///|
/// A fresh runtime with every table preallocated.
pub fn Runtime::new() -> Runtime {
  let options = Options::default()
  Runtime::create(options)
}

///|
/// A runtime that uses the given options.
pub fn Runtime::create(options : Options) -> Runtime {
  let max_threads = if options.max_threads < 1 {
    DEFAULT_MAX_THREADS
  } else {
    options.max_threads
  }
  // Every thread needs its own state: `FixedArray::make` would let all of
  // them share a single one.
  let threads = FixedArray::make(
    max_threads,
    ThreadState::new(
      0,
      0L,
      "",
      max_threads,
      DEFAULT_CLOCK_VERSIONS,
      DEFAULT_MAX_MUTEXES,
      32,
    ),
  )
  let mut t = 1
  while t < max_threads {
    threads[t] = ThreadState::new(
      t,
      0L,
      "",
      max_threads,
      DEFAULT_CLOCK_VERSIONS,
      DEFAULT_MAX_MUTEXES,
      32,
    )
    t = t + 1
  }
  {
    options: @ref.Ref(options),
    threads,
    thread_count: @ref.Ref(0),
    tids: Int64Map::new(max_threads * 4),
    shadow: ShadowMemory::new(DEFAULT_SHADOW_CELLS, options.history_size),
    mutexes: MutexTable::new(DEFAULT_MAX_MUTEXES),
    mutex_ids: Int64Map::new(DEFAULT_MAX_MUTEXES * 2),
    lock_order: LockOrder::new(DEFAULT_MAX_LOCK_EDGES),
    reports: make_reports(DEFAULT_MAX_REPORTS),
    report_count: @ref.Ref(0),
    rendered: @ref.Ref(0),
    annotations: Int64Map::new(DEFAULT_MAX_ALLOCATIONS),
    annotation_versions: Int64Map::new(DEFAULT_MAX_ALLOCATIONS),
    allocations: Int64Map::new(DEFAULT_MAX_ALLOCATIONS),
    reported: Int64Map::new(DEFAULT_MAX_ALLOCATIONS),
    races: @ref.Ref(0),
    pid: @nativemem.getpid(),
  }
}

///|
/// A table of empty reports.
///
/// Every report needs its own record: `FixedArray::make` would let all of
/// them share a single one.
fn make_reports(count : Int32) -> FixedArray[Report] {
  let reports = FixedArray::make(count, Report::new(DataRace, 0L))
  let mut i = 1
  while i < count {
    reports[i] = Report::new(DataRace, 0L)
    i = i + 1
  }
  reports
}

///|
/// Reinitialise the runtime with new options.
///
/// The tables are rebuilt, which allocates; the sanitizer therefore only
/// accepts this before the first worker thread starts.
pub fn Runtime::reinit(self : Runtime, options : Options) -> Unit {
  self.options.val = options
  self.thread_count.val = 0
  self.report_count.val = 0
  self.rendered.val = 0
  self.races.val = 0
  self.shadow.reset()
  self.mutexes.reset()
  self.lock_order.reset()
  self.tids.clear()
  self.annotations.clear()
  self.annotation_versions.clear()
  self.allocations.clear()
  self.reported.clear()
  let mut i = 0
  while i < self.threads.length() {
    self.threads[i].reset(i, 0L, "")
    i = i + 1
  }
  engine_lock.val = @nativemem.mutex_create()
}

///|
/// The options the runtime runs with.
pub fn Runtime::options(self : Runtime) -> Options {
  self.options.val
}

///|
/// The slot of a thread, if it is known.
pub fn Runtime::thread_slot(self : Runtime, tid : ThreadId) -> Int32? {
  match self.tids.get(tid) {
    Some(slot) => Some(slot.to_int())
    None => None
  }
}

///|
/// Register a thread and give it a vector clock slot.
///
/// Returns the slot of the thread, or -1 when the runtime already tracks as
/// many threads as its vector clocks can describe.
pub fn Runtime::register_thread(
  self : Runtime,
  tid : ThreadId,
  name : String,
) -> Int32 {
  match self.thread_slot(tid) {
    Some(slot) => slot
    None => {
      let index = self.thread_count.val
      if index >= self.threads.length() {
        return -1
      }
      let state = self.threads[index]
      state.reset(index, tid, name)
      self.thread_count.val = index + 1
      let _ = self.tids.put(tid, index.to_int64())
      index
    }
  }
}

///|
/// The state of a registered thread.
pub fn Runtime::thread(self : Runtime, slot : Int32) -> ThreadState {
  self.threads[slot]
}

///|
/// The number of registered threads.
pub fn Runtime::thread_count(self : Runtime) -> Int32 {
  self.thread_count.val
}

///|
/// The vector clock a `ClockRef` points at.
pub fn Runtime::clock_of(self : Runtime, r : ClockRef) -> VectorClock? {
  match self.thread_slot(r.tid) {
    Some(slot) => self.threads[slot].clock_at(r.version)
    None => None
  }
}

///|
/// True when two access kinds conflict.
///
/// Read and read never conflict, and two atomic accesses never conflict
/// because the hardware already ordered them.
pub fn Runtime::is_conflict(
  self : Runtime,
  a : AccessType,
  b : AccessType,
) -> Bool {
  if a.is_atomic() && b.is_atomic() {
    return false
  }
  if (a.is_atomic() || b.is_atomic()) && !self.options.val.report_atomic_races {
    return false
  }
  a.is_write() || b.is_write()
}

///|
/// Record a memory access and report a race when the access conflicts with an
/// earlier one that is not ordered against it.
pub fn Runtime::access(
  self : Runtime,
  tid : ThreadId,
  addr : Int64,
  size : Int32,
  access : AccessType,
  loc : SourceLoc,
) -> Unit {
  let slot = match self.thread_slot(tid) {
    Some(s) => s
    None => {
      let s = self.register_thread(tid, "thread")
      if s < 0 {
        return
      }
      s
    }
  }
  let ts = self.threads[slot]
  // An atomic read takes over whatever the previous access published before
  // it is compared, so that a properly ordered pair is not a race.
  if access == AtomicRead {
    match self.shadow.last_access(addr) {
      Some(prev) =>
        match
          self.clock_of({ tid: prev.clock_tid, version: prev.clock_version, }) {
          Some(c) => ts.acquire(c)
          None => ()
        }
      None => ()
    }
  }
  let first = granule_of(addr)
  let last = granule_of(addr + size.to_int64() - 1L)
  let mut g = first
  while g <= last {
    match self.shadow.last_access_granule(g) {
      Some(prev) =>
        if self.is_conflict(access_from_int(prev.access), access) {
          match
            self.clock_of({ tid: prev.clock_tid, version: prev.clock_version, }) {
            Some(prev_clock) =>
              if prev_clock.concurrent_with(ts.current_clock()) {
                self.report_race(slot, prev, addr, size, access, loc)
              }
            None => ()
          }
        }
      None => ()
    }
    g = g + 1
  }
  if access == AtomicWrite {
    ts.release()
  }
  let mut r = first
  while r <= last {
    self.shadow.record_granule(
      r,
      { tid: ts.tid.val, version: ts.version.val, },
      access,
      size,
      loc,
    )
    r = r + 1
  }
}

///|
/// Build a data race report.
///
/// The report is only stored; it is printed later, because printing allocates
/// and the sanitizer must not allocate while a worker thread runs.
fn Runtime::report_race(
  self : Runtime,
  slot : Int32,
  prev : ShadowRecord,
  addr : Int64,
  size : Int32,
  access : AccessType,
  loc : SourceLoc,
) -> Unit {
  self.races.val = self.races.val + 1
  if !self.options.val.report_bugs {
    return
  }
  let ts = self.threads[slot]
  if self.already_reported(addr, ts.tid.val, prev.clock_tid) {
    return
  }
  let count = self.report_count.val
  if count >= self.reports.length() {
    return
  }
  let report = Report::new(DataRace, self.pid)
  report.current_tid = ts.tid.val
  report.current_access = access
  report.current_size = size
  report.current_loc = loc
  report.previous_tid = prev.clock_tid
  report.previous_access = access_from_int(prev.access)
  report.previous_size = prev.size
  report.previous_loc = prev.loc
  report.stack_a_tid = ts.tid.val
  report.stack_b_tid = prev.clock_tid
  report.addr = addr
  report.size = size
  self.reports[count] = report
  self.report_count.val = count + 1
}

///|
/// True when this pair of threads already raced on this address.
///
/// Upstream compiler-rt reports every race once; repeating it for every
/// access would drown the real findings.
fn Runtime::already_reported(
  self : Runtime,
  addr : Int64,
  a : ThreadId,
  b : ThreadId,
) -> Bool {
  let first = if a <= b { a } else { b }
  let second = if a <= b { b } else { a }
  let key = granule_of(addr)
  match self.reported.get(key) {
    Some(v) => v == first && self.reported.get2(key) == Some(second)
    None => {
      let _ = self.reported.put2(key, first, second)
      false
    }
  }
}

///|
/// A source location that carries no information.
#callsite(autofill(loc))
fn empty_loc(loc~ : SourceLoc) -> SourceLoc {
  loc
}

///|
/// The number of data races the runtime observed.
pub fn Runtime::race_count(self : Runtime) -> Int32 {
  self.races.val
}

///|
/// The reports the runtime produced.
pub fn Runtime::all_reports(self : Runtime) -> Array[Report] {
  let out = []
  let mut i = 0
  while i < self.report_count.val {
    out.push(self.reports[i])
    i = i + 1
  }
  out
}

///|
/// The name of a thread.
pub fn Runtime::thread_name(self : Runtime, tid : ThreadId) -> String {
  match self.thread_slot(tid) {
    Some(slot) => self.threads[slot].name.val
    None => "T" + tid.to_string()
  }
}

///|
/// The logical stack of a thread.
pub fn Runtime::thread_stack(
  self : Runtime,
  tid : ThreadId,
) -> Array[StackFrame] {
  match self.thread_slot(tid) {
    Some(slot) => self.threads[slot].stack_trace()
    None => []
  }
}

///|
/// Print the reports that were produced since the last call.
///
/// Printing allocates, so it must happen on the thread that drives the
/// program, never on a worker thread.
pub fn Runtime::flush_reports(self : Runtime) -> Int32 {
  let mut printed = 0
  while self.rendered.val < self.report_count.val {
    let report = self.reports[self.rendered.val]
    let name_a = self.thread_name(report.stack_a_tid)
    let name_b = self.thread_name(report.stack_b_tid)
    let stack_a = self.thread_stack(report.stack_a_tid)
    let stack_b = self.thread_stack(report.stack_b_tid)
    let location = self.describe_location(report.addr)
    let text = render_report(
      report,
      name_a,
      name_b,
      stack_a,
      stack_b,
      self.options.val.second_race_stack,
      location,
    )
    print_report(text, self.options.val.log_path)
    self.rendered.val = self.rendered.val + 1
    printed = printed + 1
  }
  printed
}

///|
/// Describe where the racing memory lives.
fn Runtime::describe_location(self : Runtime, addr : Int64) -> String {
  match self.allocations.get(addr) {
    Some(size) =>
      "  Location is heap block of size \{size} at \{hex_padded(addr)}\n"
    None => "  Location is native memory at \{hex_padded(addr)}\n"
  }
}

///|
/// Allocate `size` bytes of instrumented native memory.
///
/// The address is what the sanitizer tracks; the bytes themselves are plain
/// native memory, exactly like the heap the AddressSanitizer runtime uses.
pub fn Runtime::allocate(self : Runtime, size : Int64) -> Int64 {
  let p = @nativemem.malloc(size)
  if p != 0L {
    let _ = self.allocations.put(p, size)
  }
  p
}

///|
/// Release memory obtained from `allocate`.
pub fn Runtime::deallocate(self : Runtime, addr : Int64) -> Unit {
  if addr == 0L {
    return
  }
  self.shadow.forget(addr)
  @nativemem.free(addr)
}

///|
/// The size of the allocation that starts at `addr`, if the sanitizer knows
/// about it.
pub fn Runtime::allocation_size(self : Runtime, addr : Int64) -> Int64? {
  self.allocations.get(addr)
}

///|
/// Create a mutex and return its identifier.
pub fn Runtime::mutex_create(self : Runtime) -> Int64 {
  let id = self.mutexes.create()
  match self.mutexes.get(id) {
    Some(m) => {
      let _ = @nativemem.mutex_bind(id, m.native)
    }
    None => ()
  }
  id
}

///|
/// The state of a mutex.
pub fn Runtime::mutex(self : Runtime, id : Int64) -> MutexState? {
  self.mutexes.get(id)
}

///|
/// Lock a mutex.
///
/// The real mutex is taken first so that the sanitizer never reports a race
/// on the mutex bookkeeping itself; the happens-before edge is established
/// afterwards.
pub fn Runtime::mutex_lock(
  self : Runtime,
  tid : ThreadId,
  id : Int64,
  loc : SourceLoc,
) -> Unit {
  let state = match self.mutexes.get(id) {
    Some(m) => m
    None => return
  }
  let slot = match self.thread_slot(tid) {
    Some(s) => s
    None => {
      let registered = self.register_thread(tid, "thread")
      if registered < 0 {
        return
      }
      registered
    }
  }
  if state.destroyed.val {
    return
  }
  let ts = self.threads[slot]
  self.check_lock_order(slot, id, state)
  match state.clock_ref() {
    Some(c) =>
      match self.clock_of(c) {
        Some(clock) => ts.acquire(clock)
        None => ()
      }
    None => ()
  }
  state.owner.val = tid
  state.recursion.val = state.recursion.val + 1
  state.lock_tid.val = tid
  state.lock_loc.val = loc
  ts.push_mutex(id)
}

///|
/// Unlock a mutex and publish the unlocking thread's clock.
pub fn Runtime::mutex_unlock(
  self : Runtime,
  tid : ThreadId,
  id : Int64,
) -> Unit {
  let state = match self.mutexes.get(id) {
    Some(m) => m
    None => return
  }
  let slot = match self.thread_slot(tid) {
    Some(s) => s
    None => {
      let registered = self.register_thread(tid, "thread")
      if registered < 0 {
        return
      }
      registered
    }
  }
  let ts = self.threads[slot]
  if state.owner.val != tid {
    if self.options.val.report_bugs {
      let report = Report::new(UnlockUnlockedMutex, self.pid)
      report.current_tid = tid
      report.stack_a_tid = tid
      report.mutex_a = id
      self.store_report(report)
    }
    return
  }
  state.recursion.val = state.recursion.val - 1
  if state.recursion.val <= 0 {
    state.recursion.val = 0
    ts.release()
    state.clock_tid.val = ts.tid.val
    state.clock_version.val = ts.version.val
    state.owner.val = -1L
    ts.pop_mutex(id)
  }
}

///|
/// Destroy a mutex.
pub fn Runtime::mutex_destroy(
  self : Runtime,
  tid : ThreadId,
  id : Int64,
) -> Unit {
  let state = match self.mutexes.get(id) {
    Some(m) => m
    None => return
  }
  if state.is_locked() && self.options.val.report_bugs {
    let report = Report::new(DestroyLockedMutex, self.pid)
    report.current_tid = state.owner.val
    report.stack_a_tid = state.owner.val
    report.stack_b_tid = tid
    report.mutex_a = id
    self.store_report(report)
  }
  state.destroyed.val = true
}

///|
/// Look for a lock order inversion when a thread locks `id` while it holds
/// other mutexes.
fn Runtime::check_lock_order(
  self : Runtime,
  slot : Int32,
  id : Int64,
  state : MutexState,
) -> Unit {
  if !self.options.val.detect_deadlocks {
    return
  }
  let ts = self.threads[slot]
  let mut i = 0
  while i < ts.held_len.val {
    let held = ts.held.val[i]
    self.lock_order.add_edge(held, id)
    if self.lock_order.has_path(id, held) {
      self.report_deadlock(slot, id, held, state)
      return
    }
    i = i + 1
  }
}

///|
/// Build a potential deadlock report.
fn Runtime::report_deadlock(
  self : Runtime,
  slot : Int32,
  locked : Int64,
  held : Int64,
  state : MutexState,
) -> Unit {
  let ts = self.threads[slot]
  let report = Report::new(PotentialDeadlock, self.pid)
  report.current_tid = ts.tid.val
  report.previous_tid = state.lock_tid.val
  report.stack_a_tid = ts.tid.val
  report.stack_b_tid = state.lock_tid.val
  report.mutex_a = locked
  report.mutex_b = held
  self.store_report(report)
}

///|
/// Store a report, dropping it when the table is full.
fn Runtime::store_report(self : Runtime, report : Report) -> Unit {
  let count = self.report_count.val
  if count >= self.reports.length() {
    return
  }
  self.reports[count] = report
  self.report_count.val = count + 1
}

///|
/// Publish everything the calling thread did so far for `addr`.
///
/// The publication is remembered under the address, so that a later
/// `acquire` on the same address can take it over.
pub fn Runtime::release(
  self : Runtime,
  tid : ThreadId,
  addr : Int64,
  loc : SourceLoc,
) -> Unit {
  let _ = loc
  let slot = match self.thread_slot(tid) {
    Some(s) => s
    None => {
      let registered = self.register_thread(tid, "thread")
      if registered < 0 {
        return
      }
      registered
    }
  }
  let ts = self.threads[slot]
  ts.release()
  let _ = self.annotations.put(addr, ts.tid.val)
  let _ = self.annotation_versions.put(addr, ts.version.val.to_int64())
}

///|
/// Take over everything that was published for `addr`.
pub fn Runtime::acquire(
  self : Runtime,
  tid : ThreadId,
  addr : Int64,
  loc : SourceLoc,
) -> Unit {
  let _ = loc
  let slot = match self.thread_slot(tid) {
    Some(s) => s
    None => {
      let registered = self.register_thread(tid, "thread")
      if registered < 0 {
        return
      }
      registered
    }
  }
  let ts = self.threads[slot]
  match self.annotations.get(addr) {
    Some(publisher) =>
      match self.annotation_versions.get(addr) {
        Some(version) =>
          match self.clock_of({ tid: publisher, version: version.to_int(), }) {
            Some(clock) => ts.acquire(clock)
            None => ()
          }
        None => ()
      }
    None => ()
  }
}

///|
/// Push a logical stack frame onto a thread.
pub fn Runtime::func_entry(
  self : Runtime,
  tid : ThreadId,
  loc : SourceLoc,
) -> Unit {
  match self.thread_slot(tid) {
    Some(slot) => self.threads[slot].push_frame(loc)
    None => ()
  }
}

///|
/// Pop the innermost logical stack frame of a thread.
pub fn Runtime::func_exit(self : Runtime, tid : ThreadId) -> Unit {
  match self.thread_slot(tid) {
    Some(slot) => self.threads[slot].pop_frame()
    None => ()
  }
}

///|
/// The mutex that belongs to a user visible address.
///
/// The `__tsan_mutex_*` interface addresses mutexes by pointer, so the
/// sanitizer keeps a table that maps those addresses onto its own mutexes.
pub fn Runtime::mutex_for_address(self : Runtime, addr : Int64) -> Int64 {
  let id = match self.mutex_ids.get(addr) {
    Some(existing) => existing
    None => {
      let created = self.mutexes.create()
      let _ = self.mutex_ids.put(addr, created)
      created
    }
  }
  id
}

///|
/// Annotate a lock that the program performs itself.
///
/// The sanitizer records the lock order and checks it for inversions; the
/// happens-before edge is established by `annotate_lock_post`.
pub fn Runtime::annotate_lock_pre(
  self : Runtime,
  tid : ThreadId,
  id : Int64,
  loc : SourceLoc,
) -> Unit {
  let state = match self.mutexes.get(id) {
    Some(m) => m
    None => return
  }
  match self.thread_slot(tid) {
    Some(slot) => {
      let ts = self.threads[slot]
      self.check_lock_order(slot, id, state)
      state.lock_tid.val = tid
      state.lock_loc.val = loc
      ts.push_mutex(id)
    }
    None => ()
  }
}

///|
/// Finish an annotated lock: the thread takes over the published clock.
pub fn Runtime::annotate_lock_post(
  self : Runtime,
  tid : ThreadId,
  id : Int64,
) -> Unit {
  let state = match self.mutexes.get(id) {
    Some(m) => m
    None => return
  }
  match self.thread_slot(tid) {
    Some(slot) => {
      let ts = self.threads[slot]
      match state.clock_ref() {
        Some(c) =>
          match self.clock_of(c) {
            Some(clock) => ts.acquire(clock)
            None => ()
          }
        None => ()
      }
      state.owner.val = tid
      state.recursion.val = state.recursion.val + 1
    }
    None => ()
  }
}

///|
/// Start an annotated unlock: the thread publishes its clock.
///
/// Returns zero when the mutex was locked by the calling thread.
pub fn Runtime::annotate_unlock_pre(
  self : Runtime,
  tid : ThreadId,
  id : Int64,
) -> Int32 {
  let state = match self.mutexes.get(id) {
    Some(m) => m
    None => return 1
  }
  let result = match self.thread_slot(tid) {
    Some(slot) => {
      let ts = self.threads[slot]
      if state.owner.val != tid {
        1
      } else {
        state.recursion.val = state.recursion.val - 1
        if state.recursion.val <= 0 {
          state.recursion.val = 0
          ts.release()
          state.clock_tid.val = ts.tid.val
          state.clock_version.val = ts.version.val
          ts.pop_mutex(id)
        }
        0
      }
    }
    None => 1
  }
  result
}

///|
/// Finish an annotated unlock.
pub fn Runtime::annotate_unlock_post(
  self : Runtime,
  tid : ThreadId,
  id : Int64,
) -> Unit {
  let _ = tid
  let state = match self.mutexes.get(id) {
    Some(m) => m
    None => return
  }
  state.owner.val = -1L
}

///|
/// A thread finished; publish its clock and stop counting it as alive.
pub fn Runtime::thread_destroy(self : Runtime, tid : ThreadId) -> Unit {
  match self.thread_slot(tid) {
    Some(slot) => {
      let ts = self.threads[slot]
      if ts.alive.val {
        ts.release()
        ts.alive.val = false
      }
    }
    None => ()
  }
}

///|
/// Join a thread: the joining thread takes over the joined thread's clock.
pub fn Runtime::thread_join(
  self : Runtime,
  joiner : ThreadId,
  target : ThreadId,
) -> Unit {
  match self.thread_slot(target) {
    Some(target_slot) =>
      match self.thread_slot(joiner) {
        Some(joiner_slot) => {
          let ts = self.threads[target_slot]
          let j = self.threads[joiner_slot]
          j.acquire(ts.current_clock())
        }
        None => ()
      }
    None => ()
  }
}

///|
/// Report every thread that was still alive when the sanitizer finished.
pub fn Runtime::check_thread_leaks(self : Runtime) -> Unit {
  if !self.options.val.report_thread_leaks {
    return
  }
  let me = @nativemem.tid()
  let mut i = 0
  while i < self.thread_count.val {
    let ts = self.threads[i]
    if ts.alive.val && ts.tid.val != me {
      let report = Report::new(ThreadLeak, self.pid)
      report.current_tid = ts.tid.val
      report.stack_a_tid = ts.tid.val
      self.store_report(report)
    }
    i = i + 1
  }
}
