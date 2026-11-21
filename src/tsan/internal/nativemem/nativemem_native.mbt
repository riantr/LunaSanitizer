///|
/// True when the process can reach real threads and real memory through C
/// interop.
pub fn available() -> Bool {
  true
}

///|
extern "c" fn raw_tid() -> Int64 = "mbtsan_tid"

///|
extern "c" fn raw_thread_start(slot : Int64) -> Int64 = "mbtsan_thread_start"

///|
extern "c" fn raw_thread_join(handle : Int64) -> Int32 = "mbtsan_thread_join"

///|
extern "c" fn raw_thread_callback_register(
  cb : FuncRef[(Int64) -> Int64],
) -> Unit = "mbtsan_thread_callback_register"

///|
extern "c" fn raw_mutex_create() -> Int64 = "mbtsan_mutex_create"

///|
extern "c" fn raw_mutex_lock(id : Int64) -> Int32 = "mbtsan_mutex_lock"

///|
extern "c" fn raw_mutex_unlock(id : Int64) -> Int32 = "mbtsan_mutex_unlock"

///|
extern "c" fn raw_mutex_destroy(id : Int64) -> Int32 = "mbtsan_mutex_destroy"

///|
extern "c" fn raw_atomic_load8(addr : Int64) -> Int64 = "mbtsan_atomic_load8"

///|
extern "c" fn raw_atomic_load16(addr : Int64) -> Int64 = "mbtsan_atomic_load16"

///|
extern "c" fn raw_atomic_load32(addr : Int64) -> Int64 = "mbtsan_atomic_load32"

///|
extern "c" fn raw_atomic_load64(addr : Int64) -> Int64 = "mbtsan_atomic_load64"

///|
extern "c" fn raw_atomic_exchange8(addr : Int64, v : Int64) -> Int64 = "mbtsan_atomic_exchange8"

///|
extern "c" fn raw_atomic_exchange16(addr : Int64, v : Int64) -> Int64 = "mbtsan_atomic_exchange16"

///|
extern "c" fn raw_atomic_exchange32(addr : Int64, v : Int64) -> Int64 = "mbtsan_atomic_exchange32"

///|
extern "c" fn raw_atomic_exchange64(addr : Int64, v : Int64) -> Int64 = "mbtsan_atomic_exchange64"

///|
extern "c" fn raw_atomic_cas32(
  addr : Int64,
  expected : Int64,
  desired : Int64,
) -> Int64 = "mbtsan_atomic_cas32"

///|
extern "c" fn raw_atomic_cas64(
  addr : Int64,
  expected : Int64,
  desired : Int64,
) -> Int64 = "mbtsan_atomic_cas64"

///|
extern "c" fn raw_atomic_fetch_add32(addr : Int64, v : Int64) -> Int64 = "mbtsan_atomic_fetch_add32"

///|
extern "c" fn raw_atomic_fetch_add64(addr : Int64, v : Int64) -> Int64 = "mbtsan_atomic_fetch_add64"

///|
extern "c" fn raw_read(addr : Int64, width : Int64) -> Int64 = "mbtsan_read"

///|
extern "c" fn raw_write(addr : Int64, width : Int64, value : Int64) -> Int32 = "mbtsan_write"

///|
extern "c" fn raw_malloc(n : Int64) -> Int64 = "mbtsan_malloc"

///|
extern "c" fn raw_free(p : Int64) -> Unit = "mbtsan_free"

///|
extern "c" fn raw_sleep_ms(ms : Int64) -> Unit = "mbtsan_sleep_ms"

///|
extern "c" fn raw_now_ms() -> Int64 = "mbtsan_now_ms"

///|
extern "c" fn raw_getpid() -> Int64 = "mbtsan_getpid"

///|
extern "c" fn raw_file_append(
  path : Int64,
  path_len : Int64,
  text : Int64,
  text_len : Int64,
) -> Int64 = "mbtsan_file_append"

///|
/// Platform thread identifier of the calling thread.
pub fn tid() -> Int64 {
  raw_tid()
}

///|
/// Register the callback every native worker thread runs. It receives the
/// task slot the MoonBit side allocated for that thread.
pub fn thread_callback_register(cb : FuncRef[(Int64) -> Int64]) -> Unit {
  raw_thread_callback_register(cb)
}

///|
/// Start a real OS thread that runs the registered callback with `slot`.
/// Returns a handle for `thread_join`, or -1 on failure.
pub fn thread_start(slot : Int64) -> Int64 {
  raw_thread_start(slot)
}

///|
/// Wait for a native thread to finish.
pub fn thread_join(handle : Int64) -> Int32 {
  raw_thread_join(handle)
}

///|
/// Create a real mutex; returns its id, or -1 on failure.
pub fn mutex_create() -> Int64 {
  raw_mutex_create()
}

///|
/// Lock a real mutex.
pub fn mutex_lock(id : Int64) -> Unit {
  let _ = raw_mutex_lock(id)
}

///|
/// Unlock a real mutex.
pub fn mutex_unlock(id : Int64) -> Unit {
  let _ = raw_mutex_unlock(id)
}

///|
extern "c" fn raw_mutex_bind(logical : Int64, native : Int64) -> Int32 = "mbtsan_mutex_bind"

///|
extern "c" fn raw_mutex_native(logical : Int64) -> Int64 = "mbtsan_mutex_native"

///|
/// Remember which native mutex belongs to a sanitizer mutex.
pub fn mutex_bind(logical : Int64, native : Int64) -> Int32 {
  raw_mutex_bind(logical, native)
}

///|
/// The native mutex that belongs to a sanitizer mutex.
pub fn mutex_native(logical : Int64) -> Int64 {
  raw_mutex_native(logical)
}

///|
/// Destroy a real mutex.
pub fn mutex_destroy(id : Int64) -> Unit {
  let _ = raw_mutex_destroy(id)
}

///|
/// Sequentially consistent 8 bit atomic load.
pub fn atomic_load8(addr : Int64) -> Int64 {
  raw_atomic_load8(addr)
}

///|
/// Sequentially consistent 16 bit atomic load.
pub fn atomic_load16(addr : Int64) -> Int64 {
  raw_atomic_load16(addr)
}

///|
/// Sequentially consistent 32 bit atomic load.
pub fn atomic_load32(addr : Int64) -> Int64 {
  raw_atomic_load32(addr)
}

///|
/// Sequentially consistent 64 bit atomic load.
pub fn atomic_load64(addr : Int64) -> Int64 {
  raw_atomic_load64(addr)
}

///|
/// Sequentially consistent 8 bit atomic exchange.
pub fn atomic_exchange8(addr : Int64, v : Int64) -> Int64 {
  raw_atomic_exchange8(addr, v)
}

///|
/// Sequentially consistent 16 bit atomic exchange.
pub fn atomic_exchange16(addr : Int64, v : Int64) -> Int64 {
  raw_atomic_exchange16(addr, v)
}

///|
/// Sequentially consistent 32 bit atomic exchange.
pub fn atomic_exchange32(addr : Int64, v : Int64) -> Int64 {
  raw_atomic_exchange32(addr, v)
}

///|
/// Sequentially consistent 64 bit atomic exchange.
pub fn atomic_exchange64(addr : Int64, v : Int64) -> Int64 {
  raw_atomic_exchange64(addr, v)
}

///|
/// Sequentially consistent 32 bit compare and swap; returns the old value.
pub fn atomic_cas32(addr : Int64, expected : Int64, desired : Int64) -> Int64 {
  raw_atomic_cas32(addr, expected, desired)
}

///|
/// Sequentially consistent 64 bit compare and swap; returns the old value.
pub fn atomic_cas64(addr : Int64, expected : Int64, desired : Int64) -> Int64 {
  raw_atomic_cas64(addr, expected, desired)
}

///|
/// Sequentially consistent 32 bit fetch and add.
pub fn atomic_fetch_add32(addr : Int64, v : Int64) -> Int64 {
  raw_atomic_fetch_add32(addr, v)
}

///|
/// Sequentially consistent 64 bit fetch and add.
pub fn atomic_fetch_add64(addr : Int64, v : Int64) -> Int64 {
  raw_atomic_fetch_add64(addr, v)
}

///|
/// Read `width` bytes (1, 2, 4 or 8) from a native address.
pub fn read(addr : Int64, width : Int32) -> Int64 {
  raw_read(addr, width.to_int64())
}

///|
/// Write `width` bytes (1, 2, 4 or 8) to a native address.
pub fn write(addr : Int64, width : Int32, value : Int64) -> Unit {
  let _ = raw_write(addr, width.to_int64(), value)
}

///|
/// Allocate `n` bytes of native memory; 0 on failure.
pub fn malloc(n : Int64) -> Int64 {
  raw_malloc(n)
}

///|
/// Release a native allocation.
pub fn free(p : Int64) -> Unit {
  raw_free(p)
}

///|
/// Block the calling thread for `ms` milliseconds.
pub fn sleep_ms(ms : Int64) -> Unit {
  raw_sleep_ms(ms)
}

///|
/// Monotonic millisecond clock.
pub fn now_ms() -> Int64 {
  raw_now_ms()
}

///|
/// Real operating system process id.
pub fn getpid() -> Int64 {
  raw_getpid()
}

///|
/// Append raw bytes to the file named by `path`.
pub fn file_append(
  path : Int64,
  path_len : Int64,
  text : Int64,
  text_len : Int64,
) -> Int64 {
  raw_file_append(path, path_len, text, text_len)
}
