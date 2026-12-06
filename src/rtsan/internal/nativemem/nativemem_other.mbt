///|
/// True when the process can reach real threads and real memory through C
/// interop.
///
/// The web targets have neither, so the sanitizer runs without real threads
/// and without the interception of the C runtime.
pub fn available() -> Bool {
  false
}

///|
/// The state of the only thread of the program.
///
/// The first slot holds the number of real-time contexts, the second the
/// number of suspended checks and the third whether the reporting of the
/// process is suspended.
let state : FixedArray[Int32] = FixedArray::make(3, 0)

///|
/// Platform thread identifier of the calling thread.
pub fn tid() -> Int64 {
  1L
}

///|
/// Register the callback every native worker thread runs.
pub fn thread_callback_register(_cb : FuncRef[(Int64) -> Int64]) -> Unit {
  ()
}

///|
/// Start a real OS thread; the web targets have none.
pub fn thread_start(_slot : Int64) -> Int64 {
  -1L
}

///|
/// Wait for a native thread to finish.
pub fn thread_join(_handle : Int64) -> Int32 {
  -1
}

///|
/// Create a real mutex; the web targets have none.
pub fn mutex_create() -> Int64 {
  -1L
}

///|
/// Lock a real mutex.
pub fn mutex_lock(_id : Int64) -> Unit {
  ()
}

///|
/// Unlock a real mutex.
pub fn mutex_unlock(_id : Int64) -> Unit {
  ()
}

///|
/// Destroy a real mutex.
pub fn mutex_destroy(_id : Int64) -> Unit {
  ()
}

///|
/// Remember which native mutex belongs to a sanitizer mutex.
pub fn mutex_bind(_logical : Int64, _native : Int64) -> Int32 {
  -1
}

///|
/// The native mutex that belongs to a sanitizer mutex.
pub fn mutex_native(_logical : Int64) -> Int64 {
  -1L
}

///|
/// Sequentially consistent 8 bit atomic load.
pub fn atomic_load8(_addr : Int64) -> Int64 {
  0L
}

///|
/// Sequentially consistent 16 bit atomic load.
pub fn atomic_load16(_addr : Int64) -> Int64 {
  0L
}

///|
/// Sequentially consistent 32 bit atomic load.
pub fn atomic_load32(_addr : Int64) -> Int64 {
  0L
}

///|
/// Sequentially consistent 64 bit atomic load.
pub fn atomic_load64(_addr : Int64) -> Int64 {
  0L
}

///|
/// Sequentially consistent 8 bit atomic exchange.
pub fn atomic_exchange8(_addr : Int64, _v : Int64) -> Int64 {
  0L
}

///|
/// Sequentially consistent 16 bit atomic exchange.
pub fn atomic_exchange16(_addr : Int64, _v : Int64) -> Int64 {
  0L
}

///|
/// Sequentially consistent 32 bit atomic exchange.
pub fn atomic_exchange32(_addr : Int64, _v : Int64) -> Int64 {
  0L
}

///|
/// Sequentially consistent 64 bit atomic exchange.
pub fn atomic_exchange64(_addr : Int64, _v : Int64) -> Int64 {
  0L
}

///|
/// Sequentially consistent 32 bit compare and swap; returns the old value.
pub fn atomic_cas32(
  _addr : Int64,
  _expected : Int64,
  _desired : Int64,
) -> Int64 {
  0L
}

///|
/// Sequentially consistent 64 bit compare and swap; returns the old value.
pub fn atomic_cas64(
  _addr : Int64,
  _expected : Int64,
  _desired : Int64,
) -> Int64 {
  0L
}

///|
/// Sequentially consistent 32 bit fetch and add.
pub fn atomic_fetch_add32(_addr : Int64, _v : Int64) -> Int64 {
  0L
}

///|
/// Sequentially consistent 64 bit fetch and add.
pub fn atomic_fetch_add64(_addr : Int64, _v : Int64) -> Int64 {
  0L
}

///|
/// Read `width` bytes (1, 2, 4 or 8) from a native address.
pub fn read(_addr : Int64, _width : Int32) -> Int64 {
  0L
}

///|
/// Write `width` bytes (1, 2, 4 or 8) to a native address.
pub fn write(_addr : Int64, _width : Int32, _value : Int64) -> Unit {
  ()
}

///|
/// Allocate `n` bytes of native memory; the web targets have none.
pub fn malloc(_n : Int64) -> Int64 {
  0L
}

///|
/// Release a native allocation.
pub fn free(_p : Int64) -> Unit {
  ()
}

///|
/// Block the calling thread for `ms` milliseconds.
pub fn sleep_ms(_ms : Int64) -> Unit {
  ()
}

///|
/// Monotonic millisecond clock.
pub fn now_ms() -> Int64 {
  0L
}

///|
/// Real operating system process id.
pub fn getpid() -> Int64 {
  1L
}

///|
/// Append raw bytes to the file named by `path`.
pub fn file_append(
  _path : Int64,
  _path_len : Int64,
  _text : Int64,
  _text_len : Int64,
) -> Int64 {
  -1L
}

///|
/// Read the file named by `path` into the buffer.
pub fn file_read(
  _path : Int64,
  _path_len : Int64,
  _out : Int64,
  _max : Int64,
) -> Int64 {
  -1L
}

///|
/// Leave the process with the given exit code.
pub fn exit_process(_code : Int32) -> Unit {
  ()
}

///|
/// Abort the process.
pub fn abort_process() -> Unit {
  ()
}

///|
/// Register the callback the bridge calls when an intercepted operation
/// happens inside a real-time context.
///
/// The web targets have no C runtime to intercept, so the callback is never
/// called.
pub fn hook_register(_cb : FuncRef[(Int64) -> Int64]) -> Unit {
  ()
}

///|
/// Remove the callback of the bridge.
pub fn hook_unregister() -> Unit {
  ()
}

///|
/// Mark the calling thread as being inside a real-time context.
pub fn enter_realtime() -> Unit {
  state[0] = state[0] + 1
}

///|
/// Leave the real-time context of the calling thread.
pub fn exit_realtime() -> Unit {
  if state[0] > 0 {
    state[0] = state[0] - 1
  }
}

///|
/// The number of real-time contexts the calling thread is inside of.
pub fn realtime_depth() -> Int32 {
  state[0]
}

///|
/// True when the calling thread is inside a real-time context.
pub fn in_realtime() -> Bool {
  state[0] > 0
}

///|
/// The number of calls the bridge has intercepted since the program started.
///
/// | There is no C runtime to intercept on the targets that have none, so the
/// | count stays at zero there.
pub fn intercept_count() -> Int64 {
  0L
}

///|
/// Suspend the checks of the calling thread.
pub fn disable() -> Unit {
  state[1] = state[1] + 1
}

///|
/// Resume the checks of the calling thread.
pub fn enable() -> Unit {
  if state[1] > 0 {
    state[1] = state[1] - 1
  }
}

///|
/// The number of suspended checks of the calling thread.
pub fn disable_depth() -> Int32 {
  state[1]
}

///|
/// True when the checks of the calling thread are suspended.
pub fn checks_suspended() -> Bool {
  state[1] > 0
}

///|
/// Suspend the reporting of the whole process.
pub fn set_suppressed(value : Bool) -> Unit {
  state[2] = if value { 1 } else { 0 }
}

///|
/// Choose the unwinder the bridge uses for the native stack traces.
pub fn set_fast_unwind(_value : Bool) -> Unit {
  ()
}

///|
/// Write raw bytes to the system log.
pub fn syslog_raw(_text : Int64, _text_len : Int64) -> Unit {
  ()
}

///|
/// Capture the return addresses of the calling thread.
pub fn capture_stack(_max : Int32) -> Array[Int64] {
  []
}

///|
/// Describe the symbol at `addr`.
pub fn symbolize(addr : Int64) -> String {
  "0x" + addr.to_string(radix=16)
}
