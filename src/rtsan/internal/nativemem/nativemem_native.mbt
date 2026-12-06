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
extern "c" fn raw_mutex_bind(logical : Int64, native : Int64) -> Int32 = "mbtsan_mutex_bind"

///|
extern "c" fn raw_mutex_native(logical : Int64) -> Int64 = "mbtsan_mutex_native"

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
extern "c" fn raw_hook_register(cb : FuncRef[(Int64) -> Int64]) -> Unit = "mbtsan_hook_register"

///|
extern "c" fn raw_hook_unregister() -> Unit = "mbtsan_hook_unregister"

///|
extern "c" fn raw_enter_realtime() -> Unit = "mbtsan_enter_realtime"

///|
extern "c" fn raw_exit_realtime() -> Unit = "mbtsan_exit_realtime"

///|
extern "c" fn raw_realtime_depth() -> Int32 = "mbtsan_realtime_depth"

///|
extern "c" fn raw_in_realtime() -> Int32 = "mbtsan_in_realtime"

///|
extern "c" fn raw_intercept_count() -> Int64 = "mbtsan_intercept_count"

///|
extern "c" fn raw_disable() -> Unit = "mbtsan_disable"

///|
extern "c" fn raw_enable() -> Unit = "mbtsan_enable"

///|
extern "c" fn raw_disable_depth() -> Int32 = "mbtsan_disable_depth"

///|
extern "c" fn raw_set_suppressed(value : Int32) -> Unit = "mbtsan_set_suppressed"

///|
extern "c" fn raw_set_fast_unwind(value : Int32) -> Unit = "mbtsan_set_fast_unwind"

///|
extern "c" fn raw_syslog(text : Int64, text_len : Int64) -> Unit = "mbtsan_syslog"

///|
extern "c" fn raw_capture_stack(out : Int64, max : Int32) -> Int32 = "mbtsan_capture_stack"

///|
extern "c" fn raw_symbolize(addr : Int64, out : Int64, len : Int32) -> Int32 = "mbtsan_symbolize"

///|
extern "c" fn raw_file_read(
  path : Int64,
  path_len : Int64,
  out : Int64,
  max : Int64,
) -> Int64 = "mbtsan_file_read"

///|
extern "c" fn raw_exit(code : Int64) -> Unit = "mbtsan_exit"

///|
extern "c" fn raw_abort() -> Unit = "mbtsan_abort"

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
/// Destroy a real mutex.
pub fn mutex_destroy(id : Int64) -> Unit {
  let _ = raw_mutex_destroy(id)
}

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
///
/// The allocation goes through the allocator of the process, which the bridge
/// replaced; the sanitizer therefore sees every allocation of the program.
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

///|
/// Read the file named by `path` into the buffer.
///
/// Returns the number of bytes that were read, or -1 on failure.
pub fn file_read(
  path : Int64,
  path_len : Int64,
  out : Int64,
  max : Int64,
) -> Int64 {
  raw_file_read(path, path_len, out, max)
}

///|
/// Leave the process with the given exit code.
pub fn exit_process(code : Int32) -> Unit {
  raw_exit(code.to_int64())
}

///|
/// Abort the process.
pub fn abort_process() -> Unit {
  raw_abort()
}

///|
/// Register the callback the bridge calls when an intercepted operation
/// happens inside a real-time context.
///
/// The callback receives the identifier of the intercepted call and returns
/// zero. It is called with the reporting of the bridge suspended, so the
/// callback may allocate without being reported itself.
pub fn hook_register(cb : FuncRef[(Int64) -> Int64]) -> Unit {
  raw_hook_register(cb)
}

///|
/// Remove the callback of the bridge.
pub fn hook_unregister() -> Unit {
  raw_hook_unregister()
}

///|
/// Mark the calling thread as being inside a real-time context.
pub fn enter_realtime() -> Unit {
  raw_enter_realtime()
}

///|
/// Leave the real-time context of the calling thread.
pub fn exit_realtime() -> Unit {
  raw_exit_realtime()
}

///|
/// The number of real-time contexts the calling thread is inside of.
pub fn realtime_depth() -> Int32 {
  raw_realtime_depth()
}

///|
/// True when the calling thread is inside a real-time context.
pub fn in_realtime() -> Bool {
  raw_in_realtime() != 0
}

///|
/// The number of calls the bridge has intercepted since the program started.
///
/// | The counter counts every intercepted call, whatever the real-time
/// | context was. It is what tells "the program never reached the
/// | interceptor" apart from "the interceptor saw the call, but the calling
/// | thread was not inside a real-time context".
pub fn intercept_count() -> Int64 {
  raw_intercept_count()
}

///|
/// Suspend the checks of the calling thread.
pub fn disable() -> Unit {
  raw_disable()
}

///|
/// Resume the checks of the calling thread.
pub fn enable() -> Unit {
  raw_enable()
}

///|
/// The number of suspended checks of the calling thread.
pub fn disable_depth() -> Int32 {
  raw_disable_depth()
}

///|
/// True when the checks of the calling thread are suspended.
pub fn checks_suspended() -> Bool {
  raw_disable_depth() > 0
}

///|
/// Suspend the reporting of the whole process.
///
/// The sanitizer uses this while it renders a report, because rendering
/// allocates memory.
pub fn set_suppressed(value : Bool) -> Unit {
  raw_set_suppressed(if value { 1 } else { 0 })
}

///|
/// Choose the unwinder the bridge uses for the native stack traces.
///
/// The fast unwinder walks the stack through the frame pointers; it needs
/// the program to be compiled without frame pointer omission.
pub fn set_fast_unwind(value : Bool) -> Unit {
  raw_set_fast_unwind(if value { 1 } else { 0 })
}

///|
/// Write raw bytes to the system log.
pub fn syslog_raw(text : Int64, text_len : Int64) -> Unit {
  raw_syslog(text, text_len)
}

///|
/// Capture the return addresses of the calling thread.
///
/// The addresses are returned from the innermost frame outwards.
pub fn capture_stack(max : Int32) -> Array[Int64] {
  let out = []
  if max <= 0 {
    return out
  }
  let count = if max < 64 { max } else { 64 }
  let buffer = raw_malloc(count.to_int64() * 8L)
  if buffer == 0L {
    return out
  }
  let captured = raw_capture_stack(buffer, count)
  let mut i = 0
  while i < captured {
    out.push(raw_read(buffer + i.to_int64() * 8L, 8))
    i = i + 1
  }
  raw_free(buffer)
  out
}

///|
/// Describe the symbol at `addr`.
///
/// The result is the name of the function when the debug information of the
/// program is available, and the hexadecimal address otherwise.
pub fn symbolize(addr : Int64) -> String {
  let buffer = raw_malloc(1024L)
  if buffer == 0L {
    return "0x" + addr.to_string(radix=16)
  }
  let written = raw_symbolize(addr, buffer, 1024)
  raw_free(buffer)
  if written <= 0 {
    return "0x" + addr.to_string(radix=16)
  }
  decode_bytes(buffer, written)
}

///|
/// Read `len` bytes of a native buffer as a string.
fn decode_bytes(buffer : Int64, len : Int32) -> String {
  let sb = StringBuilder()
  let mut i = 0
  while i < len {
    let byte = raw_read(buffer + i.to_int64(), 1).to_byte()
    if byte == b'\x00' {
      break
    }
    sb.write_char(byte.to_char())
    i = i + 1
  }
  sb.to_string()
}
