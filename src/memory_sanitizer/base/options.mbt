///|
/// Sanitizer knobs, modelled on the `MSAN_OPTIONS` / `-fsanitize-memory-*` flags.
pub(all) struct Options {
  /// Stop the program at the first report (`halt_on_error=1`).
  mut halt_on_error : Bool
  /// Record where uninitialized values were created (`-fsanitize-memory-track-origins`).
  mut track_origins : Bool
  /// Append a shadow-byte dump around the offending address.
  mut report_shadow_bytes : Bool
  /// Run leak detection when the program exits (`detect_leaks`).
  mut detect_leaks : Bool
  /// Bytes of poisoned padding on each side of an allocation.
  mut redzone : Int32
  /// Total bytes of freed blocks kept before recycling (`quarantine_size_mb`).
  mut quarantine_size : Int32
  /// Upper bound on reports emitted in one run.
  mut max_reports : Int32
  /// Maximum call depth before the machine aborts.
  mut max_call_depth : Int32
  /// Maximum instructions executed before the machine aborts.
  mut step_limit : Int32
}

///|
pub fn Options::default() -> Options {
  {
    halt_on_error: true,
    track_origins: true,
    report_shadow_bytes: true,
    detect_leaks: true,
    redzone: 16,
    quarantine_size: 64 * 1024,
    max_reports: 16,
    max_call_depth: 256,
    step_limit: 2_000_000,
  }
}
