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
  /// True once the slot holds a body.
  used : Bool
}

///|
/// The number of threads the sanitizer can start at the same time.
pub const MAX_THREADS : Int32 = 64

///|
/// The bodies of the threads.
///
/// The table is never emptied: a body that was removed would free the
/// closure of the thread while the thread still runs, and MoonBit counts the
/// references of a closure without atomics.
let tasks : FixedArray[TaskEntry] = {
  let entries = FixedArray::make(MAX_THREADS, empty_task())
  let mut i = 1
  while i < MAX_THREADS {
    entries[i] = empty_task()
    i = i + 1
  }
  entries
}

///|
/// The identifier the worker gave itself, one slot per thread.
let task_tids : FixedArray[Int64] = {
  let tids = FixedArray::make(MAX_THREADS, 0L)
  let mut i = 1
  while i < MAX_THREADS {
    tids[i] = 0L
    i = i + 1
  }
  tids
}

///|
/// An empty task.
fn empty_task() -> TaskEntry {
  { name: "", body: fn() { () }, used: false, }
}

///|
/// The next free registry slot.
let next_slot : @ref.Ref[Int64] = @ref.Ref(0L)

///|
/// The lock that guards the registry of thread bodies.
let tasks_lock : @ref.Ref[Int64] = @ref.Ref(-1L)

///|
/// Take the registry lock.
fn lock_tasks() -> Unit {
  if tasks_lock.val < 0L {
    tasks_lock.val = @nativemem.mutex_create()
  }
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
  let index = slot.to_int()
  if index < 0 || index >= MAX_THREADS {
    unlock_tasks()
    return 0L
  }
  let entry = tasks[index]
  task_tids[index] = tid
  lock_engine()
  let rt = global_runtime.val
  let _ = rt.register_thread(tid, entry.name)
  unlock_engine()
  unlock_tasks()
  (entry.body)() catch {
    err => println("thread \{entry.name} failed: \{err}")
  }
  lock_engine()
  let rt = global_runtime.val
  rt.pop_frame(tid)
  unlock_engine()
  0L
}

///|
/// Start a real thread that runs `body`.
///
/// The body is checked exactly like the code of the main thread: every
/// operation it performs that is not real-time safe is reported when the
/// thread is inside a real-time context.
pub fn spawn(
  name : String,
  body : () -> Unit raise,
) -> Thread raise ThreadError {
  if !@nativemem.available() {
    raise ThreadError
  }
  lock_tasks()
  let slot = next_slot.val
  if slot >= MAX_THREADS.to_int64() {
    unlock_tasks()
    raise ThreadError
  }
  next_slot.val = slot + 1L
  let index = slot.to_int()
  tasks[index] = { name, body, used: true, }
  @nativemem.thread_callback_register(fn(s : Int64) -> Int64 { native_entry(s) })
  let handle = @nativemem.thread_start(slot)
  unlock_tasks()
  if handle < 0L {
    raise ThreadError
  }
  { name, handle, slot, }
}

///|
/// Wait for a thread to finish.
pub fn join(t : Thread) -> Unit {
  let _ = @nativemem.thread_join(t.handle)
  // The reports are printed by the thread that drives the program, because
  // printing allocates and the garbage collector of MoonBit must not run on a
  // worker thread.
  let _ = flush_reports()
}

///|
/// The identifier of the thread that ran the body of `t`.
pub fn thread_id(t : Thread) -> ThreadId {
  let index = t.slot.to_int()
  if index < 0 || index >= MAX_THREADS {
    return 0L
  }
  task_tids[index]
}

///|
/// Give the other threads a chance to run.
pub fn yield_now() -> Unit {
  @nativemem.sleep_ms(1L)
}
