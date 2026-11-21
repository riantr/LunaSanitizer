///|
/// The process wide sanitizer runtime.
///
/// It is kept in a `Ref` so that every thread observes the same runtime.
let global_runtime : @ref.Ref[Runtime] = @ref.Ref(Runtime::new())

///|
/// The identifier of the calling thread.
pub fn current_tid() -> ThreadId {
  @nativemem.tid()
}

///|
/// Record an access under the engine lock.
///
/// The runtime is copied inside this function so that the copy is released
/// before the engine lock is given back; MoonBit counts references without
/// atomics, so a copy that outlives the lock would let two threads corrupt
/// the same reference count.
fn do_access(
  tid : ThreadId,
  addr : Int64,
  size : Int32,
  kind : AccessType,
  loc : SourceLoc,
) -> Unit {
  let rt = global_runtime.val
  rt.access(tid, addr, size, kind, loc)
}

///|
/// Initialise the sanitizer from the `TSAN_OPTIONS` environment variable.
pub fn initialize() -> Unit raise OptionsError {
  initialize_with(Options::from_env())
}

///|
/// Initialise the sanitizer with an explicit option set.
pub fn initialize_with(options : Options) -> Unit {
  lock_engine()
  let rt = global_runtime.val
  rt.reinit(options)
  let _ = rt.register_thread(current_tid(), "main")
  unlock_engine()
}

///|
/// Report the threads that never finished and return the number of data races
/// the sanitizer observed.
pub fn finish() -> Int32 {
  lock_engine()
  let rt = global_runtime.val
  rt.check_thread_leaks()
  let races = rt.race_count()
  unlock_engine()
  races
}

///|
/// Print the reports that were produced since the last call.
///
/// Printing allocates, so it has to happen on the thread that drives the
/// program and never on a worker thread.
pub fn flush_reports() -> Int32 {
  lock_engine()
  let rt = global_runtime.val
  let printed = rt.flush_reports()
  unlock_engine()
  printed
}

///|
/// The number of reports the sanitizer produced.
pub fn report_count() -> Int32 {
  lock_engine()
  let rt = global_runtime.val
  let count = rt.report_count.val
  unlock_engine()
  count
}

///|
/// The kinds of the reports the sanitizer produced.
///
/// Every entry is one of the numbers `bug_kind_as_int` returns.
pub fn report_kinds() -> Array[Int32] {
  lock_engine()
  let rt = global_runtime.val
  let out = []
  for report in rt.all_reports() {
    out.push(bug_kind_as_int(report.kind))
  }
  unlock_engine()
  out
}

///|
/// The number of data races the sanitizer observed so far.
pub fn race_count() -> Int32 {
  lock_engine()
  let rt = global_runtime.val
  let races = rt.race_count()
  unlock_engine()
  races
}

///|
/// Allocate `size` bytes of instrumented native memory.
pub fn allocate(size : Int64) -> Int64 {
  lock_engine()
  let rt = global_runtime.val
  let addr = rt.allocate(size)
  unlock_engine()
  addr
}

///|
/// Release memory obtained from `allocate`.
pub fn free(addr : Int64) -> Unit {
  lock_engine()
  let rt = global_runtime.val
  rt.deallocate(addr)
  unlock_engine()
}

///|
/// Read one byte of instrumented memory.
#callsite(autofill(loc))
pub fn read1(addr : Int64, loc~ : SourceLoc) -> Int64 {
  let tid = @nativemem.tid()
  lock_engine()
  do_access(tid, addr, 1, Read, loc)
  unlock_engine()
  @nativemem.read(addr, 1)
}

///|
/// Read two bytes of instrumented memory.
#callsite(autofill(loc))
pub fn read2(addr : Int64, loc~ : SourceLoc) -> Int64 {
  let tid = @nativemem.tid()
  lock_engine()
  do_access(tid, addr, 2, Read, loc)
  unlock_engine()
  @nativemem.read(addr, 2)
}

///|
/// Read four bytes of instrumented memory.
#callsite(autofill(loc))
pub fn read4(addr : Int64, loc~ : SourceLoc) -> Int64 {
  let tid = @nativemem.tid()
  lock_engine()
  do_access(tid, addr, 4, Read, loc)
  unlock_engine()
  @nativemem.read(addr, 4)
}

///|
/// Read eight bytes of instrumented memory.
#callsite(autofill(loc))
pub fn read8(addr : Int64, loc~ : SourceLoc) -> Int64 {
  let tid = @nativemem.tid()
  lock_engine()
  do_access(tid, addr, 8, Read, loc)
  unlock_engine()
  @nativemem.read(addr, 8)
}

///|
/// Write one byte of instrumented memory.
#callsite(autofill(loc))
pub fn write1(addr : Int64, value : Int64, loc~ : SourceLoc) -> Unit {
  let tid = @nativemem.tid()
  lock_engine()
  do_access(tid, addr, 1, Write, loc)
  unlock_engine()
  @nativemem.write(addr, 1, value)
}

///|
/// Write two bytes of instrumented memory.
#callsite(autofill(loc))
pub fn write2(addr : Int64, value : Int64, loc~ : SourceLoc) -> Unit {
  let tid = @nativemem.tid()
  lock_engine()
  do_access(tid, addr, 2, Write, loc)
  unlock_engine()
  @nativemem.write(addr, 2, value)
}

///|
/// Write four bytes of instrumented memory.
#callsite(autofill(loc))
pub fn write4(addr : Int64, value : Int64, loc~ : SourceLoc) -> Unit {
  let tid = @nativemem.tid()
  lock_engine()
  do_access(tid, addr, 4, Write, loc)
  unlock_engine()
  @nativemem.write(addr, 4, value)
}

///|
/// Write eight bytes of instrumented memory.
#callsite(autofill(loc))
pub fn write8(addr : Int64, value : Int64, loc~ : SourceLoc) -> Unit {
  let tid = @nativemem.tid()
  lock_engine()
  do_access(tid, addr, 8, Write, loc)
  unlock_engine()
  @nativemem.write(addr, 8, value)
}

///|
/// Sequentially consistent atomic load of one byte.
#callsite(autofill(loc))
pub fn atomic_load1(addr : Int64, loc~ : SourceLoc) -> Int64 {
  let tid = @nativemem.tid()
  lock_engine()
  do_access(tid, addr, 1, AtomicRead, loc)
  unlock_engine()
  @nativemem.atomic_load8(addr)
}

///|
/// Sequentially consistent atomic load of two bytes.
#callsite(autofill(loc))
pub fn atomic_load2(addr : Int64, loc~ : SourceLoc) -> Int64 {
  let tid = @nativemem.tid()
  lock_engine()
  do_access(tid, addr, 2, AtomicRead, loc)
  unlock_engine()
  @nativemem.atomic_load16(addr)
}

///|
/// Sequentially consistent atomic load of four bytes.
#callsite(autofill(loc))
pub fn atomic_load4(addr : Int64, loc~ : SourceLoc) -> Int64 {
  let tid = @nativemem.tid()
  lock_engine()
  do_access(tid, addr, 4, AtomicRead, loc)
  unlock_engine()
  @nativemem.atomic_load32(addr)
}

///|
/// Sequentially consistent atomic load of eight bytes.
#callsite(autofill(loc))
pub fn atomic_load8(addr : Int64, loc~ : SourceLoc) -> Int64 {
  let tid = @nativemem.tid()
  lock_engine()
  do_access(tid, addr, 8, AtomicRead, loc)
  unlock_engine()
  @nativemem.atomic_load64(addr)
}

///|
/// Sequentially consistent atomic store of one byte.
#callsite(autofill(loc))
pub fn atomic_store1(addr : Int64, value : Int64, loc~ : SourceLoc) -> Unit {
  let tid = @nativemem.tid()
  lock_engine()
  do_access(tid, addr, 1, AtomicWrite, loc)
  unlock_engine()
  let _ = @nativemem.atomic_exchange8(addr, value)
}

///|
/// Sequentially consistent atomic store of two bytes.
#callsite(autofill(loc))
pub fn atomic_store2(addr : Int64, value : Int64, loc~ : SourceLoc) -> Unit {
  let tid = @nativemem.tid()
  lock_engine()
  do_access(tid, addr, 2, AtomicWrite, loc)
  unlock_engine()
  let _ = @nativemem.atomic_exchange16(addr, value)
}

///|
/// Sequentially consistent atomic store of four bytes.
#callsite(autofill(loc))
pub fn atomic_store4(addr : Int64, value : Int64, loc~ : SourceLoc) -> Unit {
  let tid = @nativemem.tid()
  lock_engine()
  do_access(tid, addr, 4, AtomicWrite, loc)
  unlock_engine()
  let _ = @nativemem.atomic_exchange32(addr, value)
}

///|
/// Sequentially consistent atomic store of eight bytes.
#callsite(autofill(loc))
pub fn atomic_store8(addr : Int64, value : Int64, loc~ : SourceLoc) -> Unit {
  let tid = @nativemem.tid()
  lock_engine()
  do_access(tid, addr, 8, AtomicWrite, loc)
  unlock_engine()
  let _ = @nativemem.atomic_exchange64(addr, value)
}

///|
/// Sequentially consistent atomic compare and swap of four bytes.
#callsite(autofill(loc))
pub fn atomic_cas4(
  addr : Int64,
  expected : Int64,
  desired : Int64,
  loc~ : SourceLoc,
) -> Int64 {
  let tid = @nativemem.tid()
  lock_engine()
  do_access(tid, addr, 4, AtomicWrite, loc)
  unlock_engine()
  @nativemem.atomic_cas32(addr, expected, desired)
}

///|
/// Sequentially consistent atomic compare and swap of eight bytes.
#callsite(autofill(loc))
pub fn atomic_cas8(
  addr : Int64,
  expected : Int64,
  desired : Int64,
  loc~ : SourceLoc,
) -> Int64 {
  let tid = @nativemem.tid()
  lock_engine()
  do_access(tid, addr, 8, AtomicWrite, loc)
  unlock_engine()
  @nativemem.atomic_cas64(addr, expected, desired)
}

///|
/// Sequentially consistent atomic fetch and add of four bytes.
#callsite(autofill(loc))
pub fn atomic_fetch_add4(
  addr : Int64,
  value : Int64,
  loc~ : SourceLoc,
) -> Int64 {
  let tid = @nativemem.tid()
  lock_engine()
  do_access(tid, addr, 4, AtomicWrite, loc)
  unlock_engine()
  @nativemem.atomic_fetch_add32(addr, value)
}

///|
/// Sequentially consistent atomic fetch and add of eight bytes.
#callsite(autofill(loc))
pub fn atomic_fetch_add8(
  addr : Int64,
  value : Int64,
  loc~ : SourceLoc,
) -> Int64 {
  let tid = @nativemem.tid()
  lock_engine()
  do_access(tid, addr, 8, AtomicWrite, loc)
  unlock_engine()
  @nativemem.atomic_fetch_add64(addr, value)
}

///|
/// Announce that the calling thread publishes everything it did so far.
///
/// Another thread that later calls `acquire` on the same address takes over
/// that publication, which creates a happens-before edge between the two.
#callsite(autofill(loc))
pub fn release(addr : Int64, loc~ : SourceLoc) -> Unit {
  let tid = @nativemem.tid()
  lock_engine()
  let rt = global_runtime.val
  rt.release(tid, addr, loc)
  unlock_engine()
}

///|
/// Announce that the calling thread takes over everything that was published
/// for `addr`.
#callsite(autofill(loc))
pub fn acquire(addr : Int64, loc~ : SourceLoc) -> Unit {
  let tid = @nativemem.tid()
  lock_engine()
  let rt = global_runtime.val
  rt.acquire(tid, addr, loc)
  unlock_engine()
}

///|
/// Publish everything a thread did so far for `addr`.
///
/// The publication is remembered under the address, so that a later
/// `acquire` on the same address can take it over.
pub fn release_as(tid : ThreadId, addr : Int64) -> Unit {
  lock_engine()
  let rt = global_runtime.val
  rt.release(tid, addr, empty_loc())
  unlock_engine()
}

///|
/// Take over everything that was published for `addr`.
pub fn acquire_as(tid : ThreadId, addr : Int64) -> Unit {
  lock_engine()
  let rt = global_runtime.val
  rt.acquire(tid, addr, empty_loc())
  unlock_engine()
}

///|
/// Create a mutex and return its identifier.
pub fn mutex_create() -> Int64 {
  lock_engine()
  let rt = global_runtime.val
  let id = rt.mutex_create()
  unlock_engine()
  id
}

///|
/// Lock a mutex.
///
/// The real mutex is taken before the engine lock, because a thread that
/// waits for a mutex must not hold the lock of the sanitizer.
#callsite(autofill(loc))
pub fn mutex_lock(id : Int64, loc~ : SourceLoc) -> Unit {
  let tid = @nativemem.tid()
  let _ = @nativemem.mutex_lock(@nativemem.mutex_native(id))
  lock_engine()
  let rt = global_runtime.val
  rt.mutex_lock(tid, id, loc)
  unlock_engine()
}

///|
/// Unlock a mutex.
pub fn mutex_unlock(id : Int64) -> Unit {
  let tid = @nativemem.tid()
  lock_engine()
  let rt = global_runtime.val
  rt.mutex_unlock(tid, id)
  unlock_engine()
  let _ = @nativemem.mutex_unlock(@nativemem.mutex_native(id))
}

///|
/// Destroy a mutex.
pub fn mutex_destroy(id : Int64) -> Unit {
  let tid = @nativemem.tid()
  lock_engine()
  let rt = global_runtime.val
  rt.mutex_destroy(tid, id)
  unlock_engine()
}

///|
/// Tell the sanitizer that a thread finished.
///
/// Tools that drive the engine themselves use it to keep the thread leak
/// report free of threads that ended long ago.
pub fn thread_finished(tid : ThreadId) -> Unit {
  lock_engine()
  let rt = global_runtime.val
  rt.thread_destroy(tid)
  unlock_engine()
}

///|
/// Lock a mutex on behalf of an arbitrary thread.
///
/// The mutex is not really taken; the sanitizer only records the lock, which
/// is what tools with their own scheduler need.
#callsite(autofill(loc))
pub fn mutex_lock_as(tid : ThreadId, id : Int64, loc~ : SourceLoc) -> Unit {
  lock_engine()
  let rt = global_runtime.val
  rt.mutex_lock(tid, id, loc)
  unlock_engine()
}

///|
/// Unlock a mutex on behalf of an arbitrary thread.
pub fn mutex_unlock_as(tid : ThreadId, id : Int64) -> Unit {
  lock_engine()
  let rt = global_runtime.val
  rt.mutex_unlock(tid, id)
  unlock_engine()
}

///|
/// Push a logical stack frame onto the calling thread.
#callsite(autofill(loc))
pub fn func_entry(loc~ : SourceLoc) -> Unit {
  let tid = @nativemem.tid()
  lock_engine()
  let rt = global_runtime.val
  rt.func_entry(tid, loc)
  unlock_engine()
}

///|
/// Pop the innermost logical stack frame of the calling thread.
pub fn func_exit() -> Unit {
  let tid = @nativemem.tid()
  lock_engine()
  let rt = global_runtime.val
  rt.func_exit(tid)
  unlock_engine()
}

///|
/// Record an access on behalf of an arbitrary thread.
///
/// Tools that bring their own scheduler can drive the engine directly; the
/// tests use it to describe an interleaving without real threads.
#callsite(autofill(loc))
pub fn access_as(
  tid : ThreadId,
  addr : Int64,
  size : Int32,
  kind : AccessType,
  loc~ : SourceLoc,
) -> Unit {
  lock_engine()
  do_access(tid, addr, size, kind, loc)
  unlock_engine()
}
