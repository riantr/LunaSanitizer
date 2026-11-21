///|
/// Resume the checks of the sanitizer.
///
/// This is the MoonBit counterpart of the `__rtsan_enable` function of
/// upstream compiler-rt.
pub fn __rtsan_enable() -> Unit {
  @nativemem.enable()
}

///|
/// Suspend the checks of the sanitizer.
///
/// Every call to `__rtsan_disable` has to be followed by a call to
/// `__rtsan_enable`; the behaviour of the program is undefined otherwise.
pub fn __rtsan_disable() -> Unit {
  @nativemem.disable()
}

///|
/// Enter the real-time context of the calling thread.
///
/// This is the MoonBit counterpart of the `[[clang::nonblocking]]` attribute
/// of upstream compiler-rt.
pub fn __rtsan_enter_realtime() -> Unit {
  @nativemem.enter_realtime()
}

///|
/// Leave the real-time context of the calling thread.
pub fn __rtsan_exit_realtime() -> Unit {
  @nativemem.exit_realtime()
}

///|
/// True when the calling thread is inside a real-time context.
pub fn __rtsan_in_realtime() -> Bool {
  @nativemem.in_realtime()
}

///|
/// The number of real-time contexts the calling thread is inside of.
pub fn __rtsan_realtime_depth() -> Int32 {
  @nativemem.realtime_depth()
}
