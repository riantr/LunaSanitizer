///|
/// A demonstration of the fatal mode of the sanitizer.
///
/// The options are read from `RTSAN_OPTIONS`, so the program stops at the
/// first violation and leaves with the exit code of the sanitizer:
///
/// ```bash
/// RTSAN_OPTIONS="halt_on_error=true:exitcode=42" moon run cmd/exitcheck --target native
/// ```
fn main raise {
  @rtsan.initialize()
  @rtsan.set_error_summary_callback(fn(summary : String) {
    println("summary callback: \{summary}")
  })
  @rtsan.set_death_callback(fn() { println("death callback") })
  @rtsan.enter_realtime()
  let buffer = @rtsan.allocate(16)
  @rtsan.free(buffer)
  @rtsan.exit_realtime()
  println("the program survived")
}
