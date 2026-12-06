///|
/// The tests of the native backend.
///
/// They need the interception of the C runtime, which only the native build
/// has.

///|
/// A fresh sanitizer that reports every error but never stops the program.
#cfg(target="native")
fn fresh_native() -> Unit {
  let options = @rtsan.Options::default()
  options.halt_on_error = false
  options.verify_interceptors = false
  @rtsan.initialize_with(options)
}

///|
#cfg(target="native")
test "native: an allocation inside a real-time context is reported" {
  fresh_native()
  @rtsan.enter_realtime()
  let buffer = @rtsan.allocate(64)
  @rtsan.free(buffer)
  @rtsan.exit_realtime()
  assert_eq(@rtsan.report_count(), 2)
  let kinds = @rtsan.report_kinds()
  assert_eq(kinds.length(), 2)
  assert_eq(kinds[0], @rtsan.violation_kind_as_int(@rtsan.UnsafeLibraryCall))
}

///|
#cfg(target="native")
test "native: an allocation outside a real-time context is not reported" {
  fresh_native()
  let buffer = @rtsan.allocate(64)
  @rtsan.free(buffer)
  assert_eq(@rtsan.report_count(), 0)
}

///|
#cfg(target="native")
test "native: a scoped disabler hides an allocation" {
  fresh_native()
  @rtsan.enter_realtime()
  @rtsan.scoped_disabler(() => {
    let buffer = @rtsan.allocate(64)
    @rtsan.free(buffer)
  })
  @rtsan.exit_realtime()
  assert_eq(@rtsan.report_count(), 0)
}

///|
#cfg(target="native")
test "native: the garbage collector of MoonBit is intercepted too" {
  fresh_native()
  let before = @rtsan.intercepted_count()
  @rtsan.enter_realtime()
  let mut values = []
  let mut i = 0
  while i < 8 {
    values = values + [i]
    i = i + 1
  }
  @rtsan.exit_realtime()
  let after = @rtsan.intercepted_count()
  println(
    "RTSAN_DIAG\tintercepted \{before} -> \{after}\treports=\{@rtsan.report_count()}",
  )
  assert_true(@rtsan.report_count() > 0)
}

///|
#cfg(target="native")
test "native: a real thread that breaks the contract is reported" {
  fresh_native()
  let worker = @rtsan.spawn("audio-callback", () => {
    @rtsan.enter_realtime()
    let buffer = @rtsan.allocate(32)
    @rtsan.free(buffer)
    @rtsan.exit_realtime()
  })
  @rtsan.join(worker)
  assert_true(@rtsan.report_count() > 0)
}

///|
#cfg(target="native")
test "native: the interceptors are in place" {
  fresh_native()
  assert_true(@rtsan.interception_available())
}
