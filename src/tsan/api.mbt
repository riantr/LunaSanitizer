///|
/// The compiler-rt shaped entry points.
///
/// These mirror `sanitizer/tsan_interface.h` so that instrumented code, or
/// code generated for another language, can drive the sanitizer without
/// knowing about this package's own API.
///
/// The mutex entry points are annotations: the program performs the real
/// lock, the sanitizer only observes it.
///

///|
/// Initialise the sanitizer.
pub fn __tsan_init() -> Unit {
  initialize() catch {
    _ => initialize_with(Options::default())
  }
}

///|
/// Flush the sanitizer's internal state.
pub fn __tsan_flush_memory() -> Unit {
  ()
}

///|
/// Announce a plain read of `size` bytes at `addr`.
#callsite(autofill(loc))
pub fn __tsan_read(addr : Int64, size : Int32, loc~ : SourceLoc) -> Unit {
  lock_engine()
  do_access(current_tid(), addr, size, Read, loc)
  unlock_engine()
}

///|
/// Announce a plain write of `size` bytes at `addr`.
#callsite(autofill(loc))
pub fn __tsan_write(addr : Int64, size : Int32, loc~ : SourceLoc) -> Unit {
  lock_engine()
  do_access(current_tid(), addr, size, Write, loc)
  unlock_engine()
}

///|
/// Announce a read of a range of memory.
#callsite(autofill(loc))
pub fn __tsan_read_range(addr : Int64, size : Int32, loc~ : SourceLoc) -> Unit {
  lock_engine()
  do_access(current_tid(), addr, size, Read, loc)
  unlock_engine()
}

///|
/// Announce a write of a range of memory.
#callsite(autofill(loc))
pub fn __tsan_write_range(addr : Int64, size : Int32, loc~ : SourceLoc) -> Unit {
  lock_engine()
  do_access(current_tid(), addr, size, Write, loc)
  unlock_engine()
}

///|
/// Announce a read of memory the sanitizer does not instrument.
#callsite(autofill(loc))
pub fn __tsan_external_read(
  addr : Int64,
  size : Int32,
  loc~ : SourceLoc,
) -> Unit {
  lock_engine()
  do_access(current_tid(), addr, size, Read, loc)
  unlock_engine()
}

///|
/// Announce a write of memory the sanitizer does not instrument.
#callsite(autofill(loc))
pub fn __tsan_external_write(
  addr : Int64,
  size : Int32,
  loc~ : SourceLoc,
) -> Unit {
  lock_engine()
  do_access(current_tid(), addr, size, Write, loc)
  unlock_engine()
}

///|
/// Announce an atomic load of one byte.
#callsite(autofill(loc))
pub fn __tsan_atomic8_load(addr : Int64, loc~ : SourceLoc) -> Unit {
  lock_engine()
  do_access(current_tid(), addr, 1, AtomicRead, loc)
  unlock_engine()
}

///|
/// Announce an atomic load of two bytes.
#callsite(autofill(loc))
pub fn __tsan_atomic16_load(addr : Int64, loc~ : SourceLoc) -> Unit {
  lock_engine()
  do_access(current_tid(), addr, 2, AtomicRead, loc)
  unlock_engine()
}

///|
/// Announce an atomic load of four bytes.
#callsite(autofill(loc))
pub fn __tsan_atomic32_load(addr : Int64, loc~ : SourceLoc) -> Unit {
  lock_engine()
  do_access(current_tid(), addr, 4, AtomicRead, loc)
  unlock_engine()
}

///|
/// Announce an atomic load of eight bytes.
#callsite(autofill(loc))
pub fn __tsan_atomic64_load(addr : Int64, loc~ : SourceLoc) -> Unit {
  lock_engine()
  do_access(current_tid(), addr, 8, AtomicRead, loc)
  unlock_engine()
}

///|
/// Announce an atomic store of one byte.
#callsite(autofill(loc))
pub fn __tsan_atomic8_store(addr : Int64, loc~ : SourceLoc) -> Unit {
  lock_engine()
  do_access(current_tid(), addr, 1, AtomicWrite, loc)
  unlock_engine()
}

///|
/// Announce an atomic store of two bytes.
#callsite(autofill(loc))
pub fn __tsan_atomic16_store(addr : Int64, loc~ : SourceLoc) -> Unit {
  lock_engine()
  do_access(current_tid(), addr, 2, AtomicWrite, loc)
  unlock_engine()
}

///|
/// Announce an atomic store of four bytes.
#callsite(autofill(loc))
pub fn __tsan_atomic32_store(addr : Int64, loc~ : SourceLoc) -> Unit {
  lock_engine()
  do_access(current_tid(), addr, 4, AtomicWrite, loc)
  unlock_engine()
}

///|
/// Announce an atomic store of eight bytes.
#callsite(autofill(loc))
pub fn __tsan_atomic64_store(addr : Int64, loc~ : SourceLoc) -> Unit {
  lock_engine()
  do_access(current_tid(), addr, 8, AtomicWrite, loc)
  unlock_engine()
}

///|
/// Announce an atomic compare and swap of four bytes.
#callsite(autofill(loc))
pub fn __tsan_atomic32_compare_exchange_val(
  addr : Int64,
  loc~ : SourceLoc,
) -> Unit {
  lock_engine()
  do_access(current_tid(), addr, 4, AtomicWrite, loc)
  unlock_engine()
}

///|
/// Announce an atomic compare and swap of eight bytes.
#callsite(autofill(loc))
pub fn __tsan_atomic64_compare_exchange_val(
  addr : Int64,
  loc~ : SourceLoc,
) -> Unit {
  lock_engine()
  do_access(current_tid(), addr, 8, AtomicWrite, loc)
  unlock_engine()
}

///|
/// Announce an atomic fetch and add of four bytes.
#callsite(autofill(loc))
pub fn __tsan_atomic32_fetch_add(addr : Int64, loc~ : SourceLoc) -> Unit {
  lock_engine()
  do_access(current_tid(), addr, 4, AtomicWrite, loc)
  unlock_engine()
}

///|
/// Announce an atomic fetch and add of eight bytes.
#callsite(autofill(loc))
pub fn __tsan_atomic64_fetch_add(addr : Int64, loc~ : SourceLoc) -> Unit {
  lock_engine()
  do_access(current_tid(), addr, 8, AtomicWrite, loc)
  unlock_engine()
}

///|
/// Publish everything the calling thread did so far.
#callsite(autofill(loc))
pub fn __tsan_release(addr : Int64, loc~ : SourceLoc) -> Unit {
  let tid = current_tid()
  lock_engine()
  let rt = global_runtime.val
  rt.release(tid, addr, loc)
  unlock_engine()
}

///|
/// Take over everything that was published for `addr`.
#callsite(autofill(loc))
pub fn __tsan_acquire(addr : Int64, loc~ : SourceLoc) -> Unit {
  let tid = current_tid()
  lock_engine()
  let rt = global_runtime.val
  rt.acquire(tid, addr, loc)
  unlock_engine()
}

///|
/// Announce the entry of a function.
#callsite(autofill(loc))
pub fn __tsan_func_entry(loc~ : SourceLoc) -> Unit {
  let tid = current_tid()
  lock_engine()
  let rt = global_runtime.val
  rt.func_entry(tid, loc)
  unlock_engine()
}

///|
/// Announce the exit of a function.
pub fn __tsan_func_exit() -> Unit {
  let tid = current_tid()
  lock_engine()
  let rt = global_runtime.val
  rt.func_exit(tid)
  unlock_engine()
}

///|
/// Announce the creation of a mutex.
pub fn __tsan_mutex_create(addr : Int64, flags : Int32) -> Unit {
  let _ = flags
  let _ = global_runtime.val.mutex_for_address(addr)
}

///|
/// Announce the destruction of a mutex.
pub fn __tsan_mutex_destroy(addr : Int64, flags : Int32) -> Unit {
  let tid = current_tid()
  let _ = flags
  lock_engine()
  let rt = global_runtime.val
  let id = rt.mutex_for_address(addr)
  unlock_engine()
  lock_engine()
  let rt = global_runtime.val
  rt.mutex_destroy(tid, id)
  unlock_engine()
}

///|
/// Announce that the calling thread is about to lock a mutex.
#callsite(autofill(loc))
pub fn __tsan_mutex_pre_lock(
  addr : Int64,
  flags : Int32,
  loc~ : SourceLoc,
) -> Unit {
  let tid = current_tid()
  let _ = flags
  lock_engine()
  let rt = global_runtime.val
  let id = rt.mutex_for_address(addr)
  unlock_engine()
  lock_engine()
  let rt = global_runtime.val
  rt.annotate_lock_pre(tid, id, loc)
  unlock_engine()
}

///|
/// Announce that the calling thread locked a mutex.
pub fn __tsan_mutex_post_lock(
  addr : Int64,
  flags : Int32,
  recursion : Int32,
) -> Unit {
  let tid = current_tid()
  let _ = flags
  let _ = recursion
  lock_engine()
  let rt = global_runtime.val
  let id = rt.mutex_for_address(addr)
  unlock_engine()
  lock_engine()
  let rt = global_runtime.val
  rt.annotate_lock_post(tid, id)
  unlock_engine()
}

///|
/// Announce that the calling thread is about to unlock a mutex.
///
/// Returns zero when the mutex was locked by the calling thread.
pub fn __tsan_mutex_pre_unlock(addr : Int64, flags : Int32) -> Int32 {
  let tid = current_tid()
  let _ = flags
  lock_engine()
  let rt = global_runtime.val
  let id = rt.mutex_for_address(addr)
  unlock_engine()
  lock_engine()
  let rt = global_runtime.val
  let result = rt.annotate_unlock_pre(tid, id)
  unlock_engine()
  result
}

///|
/// Announce that the calling thread unlocked a mutex.
pub fn __tsan_mutex_post_unlock(addr : Int64, flags : Int32) -> Unit {
  let tid = current_tid()
  let _ = flags
  lock_engine()
  let rt = global_runtime.val
  let id = rt.mutex_for_address(addr)
  unlock_engine()
  lock_engine()
  let rt = global_runtime.val
  rt.annotate_unlock_post(tid, id)
  unlock_engine()
}

///|
/// Announce the creation of a reader writer lock.
pub fn __tsan_rwlock_create(addr : Int64, flags : Int32) -> Unit {
  __tsan_mutex_create(addr, flags)
}

///|
/// Announce the destruction of a reader writer lock.
pub fn __tsan_rwlock_destroy(addr : Int64, flags : Int32) -> Unit {
  __tsan_mutex_destroy(addr, flags)
}

///|
/// Announce a read lock.
#callsite(autofill(loc))
pub fn __tsan_rwlock_rdlock(
  addr : Int64,
  flags : Int32,
  loc~ : SourceLoc,
) -> Unit {
  __tsan_mutex_pre_lock(addr, flags, loc~)
}

///|
/// Announce that a read lock was taken.
pub fn __tsan_rwlock_rdlock_post(addr : Int64, flags : Int32) -> Unit {
  __tsan_mutex_post_lock(addr, flags, 0)
}

///|
/// Announce a write lock.
#callsite(autofill(loc))
pub fn __tsan_rwlock_wrlock(
  addr : Int64,
  flags : Int32,
  loc~ : SourceLoc,
) -> Unit {
  __tsan_mutex_pre_lock(addr, flags, loc~)
}

///|
/// Announce that a write lock was taken.
pub fn __tsan_rwlock_wrlock_post(addr : Int64, flags : Int32) -> Unit {
  __tsan_mutex_post_lock(addr, flags, 0)
}

///|
/// Announce the release of a read lock.
pub fn __tsan_rwlock_rdunlock(addr : Int64, flags : Int32) -> Unit {
  let _ = __tsan_mutex_pre_unlock(addr, flags)
  __tsan_mutex_post_unlock(addr, flags)
}

///|
/// Announce the release of a write lock.
pub fn __tsan_rwlock_wrunlock(addr : Int64, flags : Int32) -> Unit {
  let _ = __tsan_mutex_pre_unlock(addr, flags)
  __tsan_mutex_post_unlock(addr, flags)
}

///|
/// Announce the creation of a thread.
pub fn __tsan_thread_create(thr : Int64, tid : Int64) -> Unit {
  let _ = thr
  lock_engine()
  let rt = global_runtime.val
  let _ = rt.register_thread(tid, "T" + tid.to_string())
  unlock_engine()
}

///|
/// Announce the end of a thread.
pub fn __tsan_thread_destroy(thr : Int64) -> Unit {
  let tid = current_tid()
  let _ = thr
  lock_engine()
  let rt = global_runtime.val
  rt.thread_destroy(tid)
  unlock_engine()
}

///|
/// Announce that a thread joined another one.
pub fn __tsan_thread_join(thr : Int64, target : Int64) -> Unit {
  let tid = current_tid()
  let _ = thr
  lock_engine()
  let rt = global_runtime.val
  rt.thread_join(tid, target)
  unlock_engine()
}
