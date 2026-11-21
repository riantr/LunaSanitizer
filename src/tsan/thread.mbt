///|
/// Raised when a thread cannot be started, for example because the backend
/// has no real threads.
pub suberror ThreadError

///|
/// A handle to a thread the sanitizer started.
pub(all) struct Thread {
  name : String
  /// The handle the platform thread layer returned.
  handle : Int64
  /// The slot the thread body is registered under.
  slot : Int64
}

///|
/// A thread body waiting to be run by a native worker.
pub(all) struct TaskEntry {
  name : String
  body : () -> Unit raise
  /// The identifier the thread gave itself.
  tid : @ref.Ref[ThreadId]
}

///|
/// The registry of thread bodies.
let tasks : @ref.Ref[@hashmap.HashMap[Int64, TaskEntry]] = @ref.Ref(
  @hashmap.HashMap::HashMap([]),
)

///|
/// The next free registry slot.
let next_slot : @ref.Ref[Int64] = @ref.Ref(0L)

///|
/// The lock that guards the registry of thread bodies.
let tasks_lock : @ref.Ref[Int64] = @ref.Ref(-1L)

///|
/// Take the registry lock.
fn lock_tasks() -> Unit {
  let _ = @nativemem.mutex_lock(tasks_lock.val)
}

///|
/// Release the registry lock.
fn unlock_tasks() -> Unit {
  let _ = @nativemem.mutex_unlock(tasks_lock.val)
}

///|
/// True when the platform can run real threads.
pub fn threads_available() -> Bool {
  @nativemem.available()
}

///|
/// The entry point every native worker thread runs.
///
/// The platform hands over the slot the thread body is registered under; the
/// body itself is looked up in the registry.
fn native_entry(slot : Int64) -> Int64 {
  let tid = @nativemem.tid()
  lock_tasks()
  let entry = tasks.val.get(slot)
  match entry {
    Some(e) => {
      e.tid.val = tid
      lock_engine()
      let rt = global_runtime.val
      let _ = rt.register_thread(tid, e.name)
      unlock_engine()
    }
    None => ()
  }
  unlock_tasks()
  match entry {
    Some(e) => {
      (e.body)() catch {
        err => println("thread \{e.name} failed: \{err}")
      }
      lock_engine()
      let rt = global_runtime.val
      rt.thread_destroy(tid)
      unlock_engine()
    }
    None => ()
  }
  0L
}

///|
/// Start a real thread that runs `body`.
///
/// The body is instrumented exactly like the code of the main thread: every
/// access it performs through this package is checked against the happens
/// before relation the sanitizer maintains.
pub fn spawn(
  name : String,
  body : () -> Unit raise,
) -> Thread raise ThreadError {
  if !@nativemem.available() {
    raise ThreadError
  }
  if tasks_lock.val < 0L {
    tasks_lock.val = @nativemem.mutex_create()
  }
  let slot = next_slot.val
  next_slot.val = slot + 1L
  lock_tasks()
  tasks.val.set(slot, { name, body, tid: @ref.Ref(0L), })
  unlock_tasks()
  @nativemem.thread_callback_register(fn(s : Int64) -> Int64 { native_entry(s) })
  let handle = @nativemem.thread_start(slot)
  if handle < 0L {
    lock_tasks()
    tasks.val.remove(slot)
    unlock_tasks()
    raise ThreadError
  }
  { name, handle, slot, }
}

///|
/// Wait for a thread to finish and take over its clock.
pub fn join(t : Thread) -> Unit {
  let _ = @nativemem.thread_join(t.handle)
  // The reports are printed by the thread that drives the program, because
  // printing allocates and the garbage collector of MoonBit must not run on a
  // worker thread.
  let _ = flush_reports()
  lock_tasks()
  let entry = tasks.val.get(t.slot)
  match entry {
    Some(e) => {
      tasks.val.remove(t.slot)
      unlock_tasks()
      lock_engine()
      let rt = global_runtime.val
      rt.thread_join(current_tid(), e.tid.val)
      unlock_engine()
    }
    None => unlock_tasks()
  }
}

///|
/// Block the calling thread for `ms` milliseconds.
pub fn sleep_ms(ms : Int64) -> Unit {
  @nativemem.sleep_ms(ms)
}

///|
/// Give the other threads a chance to run.
pub fn yield_now() -> Unit {
  @nativemem.sleep_ms(1L)
}
