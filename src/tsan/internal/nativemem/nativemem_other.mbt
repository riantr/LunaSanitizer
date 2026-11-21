///|
/// True when the process can reach real threads and real memory through C
/// interop. Web targets have neither, so the sanitizer degrades to its
/// portable engine.
pub fn available() -> Bool {
  false
}

///|
/// Platform thread identifier of the calling thread.
pub fn tid() -> Int64 {
  0L
}

///|
/// Register the callback every native worker thread runs.
pub fn thread_callback_register(cb : FuncRef[(Int64) -> Int64]) -> Unit {
  let _ = cb
}

///|
/// Start a real OS thread; web targets cannot, so this always fails.
pub fn thread_start(slot : Int64) -> Int64 {
  let _ = slot
  -1L
}

///|
/// Wait for a native thread to finish.
pub fn thread_join(handle : Int64) -> Int32 {
  let _ = handle
  -1
}

///|
/// Create a real mutex; web targets have no threads to synchronise.
pub fn mutex_create() -> Int64 {
  -1L
}

///|
/// Lock a real mutex.
pub fn mutex_lock(id : Int64) -> Unit {
  let _ = id
}

///|
/// Unlock a real mutex.
pub fn mutex_unlock(id : Int64) -> Unit {
  let _ = id
}

///|
/// Remember which native mutex belongs to a sanitizer mutex.
pub fn mutex_bind(logical : Int64, native : Int64) -> Int32 {
  let _ = logical
  let _ = native
  -1
}

///|
/// The native mutex that belongs to a sanitizer mutex.
pub fn mutex_native(logical : Int64) -> Int64 {
  let _ = logical
  -1L
}

///|
/// Destroy a real mutex.
pub fn mutex_destroy(id : Int64) -> Unit {
  let _ = id
}

///|
/// Sequentially consistent 8 bit atomic load.
pub fn atomic_load8(addr : Int64) -> Int64 {
  let _ = addr
  0L
}

///|
/// Sequentially consistent 16 bit atomic load.
pub fn atomic_load16(addr : Int64) -> Int64 {
  let _ = addr
  0L
}

///|
/// Sequentially consistent 32 bit atomic load.
pub fn atomic_load32(addr : Int64) -> Int64 {
  let _ = addr
  0L
}

///|
/// Sequentially consistent 64 bit atomic load.
pub fn atomic_load64(addr : Int64) -> Int64 {
  let _ = addr
  0L
}

///|
/// Sequentially consistent 8 bit atomic exchange.
pub fn atomic_exchange8(addr : Int64, v : Int64) -> Int64 {
  let _ = addr
  let _ = v
  0L
}

///|
/// Sequentially consistent 16 bit atomic exchange.
pub fn atomic_exchange16(addr : Int64, v : Int64) -> Int64 {
  let _ = addr
  let _ = v
  0L
}

///|
/// Sequentially consistent 32 bit atomic exchange.
pub fn atomic_exchange32(addr : Int64, v : Int64) -> Int64 {
  let _ = addr
  let _ = v
  0L
}

///|
/// Sequentially consistent 64 bit atomic exchange.
pub fn atomic_exchange64(addr : Int64, v : Int64) -> Int64 {
  let _ = addr
  let _ = v
  0L
}

///|
/// Sequentially consistent 32 bit compare and swap.
pub fn atomic_cas32(addr : Int64, expected : Int64, desired : Int64) -> Int64 {
  let _ = addr
  let _ = expected
  let _ = desired
  0L
}

///|
/// Sequentially consistent 64 bit compare and swap.
pub fn atomic_cas64(addr : Int64, expected : Int64, desired : Int64) -> Int64 {
  let _ = addr
  let _ = expected
  let _ = desired
  0L
}

///|
/// Sequentially consistent 32 bit fetch and add.
pub fn atomic_fetch_add32(addr : Int64, v : Int64) -> Int64 {
  let _ = addr
  let _ = v
  0L
}

///|
/// Sequentially consistent 64 bit fetch and add.
pub fn atomic_fetch_add64(addr : Int64, v : Int64) -> Int64 {
  let _ = addr
  let _ = v
  0L
}

///|
/// Read `width` bytes from a native address.
pub fn read(addr : Int64, width : Int32) -> Int64 {
  let _ = addr
  let _ = width
  0L
}

///|
/// Write `width` bytes to a native address.
pub fn write(addr : Int64, width : Int32, value : Int64) -> Unit {
  let _ = addr
  let _ = width
  let _ = value
}

///|
/// The simulated heap of the web targets.
///
/// The web targets have no native heap, so the sanitizer hands out addresses
/// of a simulated address space. The bytes behind them do not exist, but the
/// addresses are stable and unique, which is what the shadow memory needs.
let simulated_heap : Array[Int64] = [0x10000L]

///|
/// Allocate `size` bytes of simulated memory.
pub fn malloc(n : Int64) -> Int64 {
  if n <= 0L {
    return 0L
  }
  let size = (n + 15L) / 16L * 16L
  let addr = simulated_heap[0]
  simulated_heap[0] = addr + size
  addr
}

///|
/// Release a native allocation.
pub fn free(p : Int64) -> Unit {
  let _ = p
}

///|
/// Block the calling thread for `ms` milliseconds.
pub fn sleep_ms(ms : Int64) -> Unit {
  let _ = ms
}

///|
/// Monotonic millisecond clock.
pub fn now_ms() -> Int64 {
  0L
}

///|
/// Real operating system process id.
pub fn getpid() -> Int64 {
  0L
}

///|
/// Append raw bytes to a file.
pub fn file_append(
  path : Int64,
  path_len : Int64,
  text : Int64,
  text_len : Int64,
) -> Int64 {
  let _ = path
  let _ = path_len
  let _ = text
  let _ = text_len
  -1L
}
