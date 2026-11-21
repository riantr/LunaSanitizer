///|
/// The white box tests of the sanitizer engine.
///
/// The tests drive the engine directly, so that the state of the sanitizer
/// can be inspected without a running program.

///|
/// An engine that records every error but never stops the program.
fn fresh_engine() -> Runtime {
  let options = Options::default()
  options.halt_on_error = false
  let runtime = Runtime::new(options)
  let _ = runtime.register_thread(@nativemem.tid(), "main")
  runtime
}

///|
test "engine: a violation is recorded" {
  let runtime = fresh_engine()
  runtime.violation(UnsafeLibraryCall, "malloc", "")
  assert_eq(runtime.violation_count(), 1)
  assert_eq(runtime.report_count(), 1)
  assert_eq(runtime.unique_violation_count(), 1)
}

///|
test "engine: the same violation is only reported once" {
  let runtime = fresh_engine()
  runtime.violation(UnsafeLibraryCall, "malloc", "")
  runtime.violation(UnsafeLibraryCall, "malloc", "")
  assert_eq(runtime.violation_count(), 2)
  assert_eq(runtime.report_count(), 1)
}

///|
test "engine: different violations are reported separately" {
  let runtime = fresh_engine()
  runtime.violation(UnsafeLibraryCall, "malloc", "")
  runtime.violation(UnsafeLibraryCall, "free", "")
  runtime.violation(BlockingCall, "wait_for_permission", "")
  assert_eq(runtime.report_count(), 3)
}

///|
test "engine: a suppressed call is counted but not reported" {
  let runtime = fresh_engine()
  runtime.suppressions.val = parse_suppressions(
    "function-name-matches:malloc\n",
  )
  runtime.violation(UnsafeLibraryCall, "malloc", "")
  assert_eq(runtime.violation_count(), 1)
  assert_eq(runtime.report_count(), 0)
}

///|
test "engine: the kinds of the reports are reported" {
  let runtime = fresh_engine()
  runtime.violation(UnsafeLibraryCall, "malloc", "")
  runtime.violation(BlockingCall, "wait_for_permission", "")
  let kinds = runtime.report_kinds()
  assert_eq(kinds.length(), 2)
  assert_eq(kinds[0], violation_kind_as_int(UnsafeLibraryCall))
  assert_eq(kinds[1], violation_kind_as_int(BlockingCall))
}

///|
test "report: the report is rendered the way compiler-rt does" {
  let report = Report::new(UnsafeLibraryCall, 1234L, 4)
  report.call_name = "malloc"
  let text = render_report(report, false, "never")
  assert_true(
    text.contains("==1234==ERROR: RealtimeSanitizer: unsafe-library-call"),
  )
  assert_true(
    text.contains(
      "Intercepted call to real-time unsafe function `malloc` in real-time context!",
    ),
  )
  assert_true(text.contains("SUMMARY: RealtimeSanitizer: unsafe-library-call"))
}

///|
test "report: a blocking call is rendered the way compiler-rt does" {
  let report = Report::new(BlockingCall, 1234L, 4)
  report.call_name = "wait_for_permission"
  let text = render_report(report, false, "never")
  assert_true(text.contains("==1234==ERROR: RealtimeSanitizer: blocking-call"))
  assert_true(
    text.contains(
      "Call to blocking function `wait_for_permission()` in real-time context!",
    ),
  )
}

///|
test "report: the frames of the report are rendered" {
  let report = Report::new(UnsafeLibraryCall, 1234L, 4)
  report.call_name = "malloc"
  report.frame_count = 2
  report.frames[0] = { loc: "src/audio.mbt:10:1-10:9", }
  report.frames[1] = { loc: "src/main.mbt:3:1-3:9", }
  let text = render_report(report, false, "never")
  assert_true(text.contains("    #0 src/audio.mbt:10:1-10:9"))
  assert_true(text.contains("    #1 src/main.mbt:3:1-3:9"))
}

///|
test "glob: a pattern matches a whole text" {
  assert_true(glob_match("malloc", "malloc"))
  assert_true(glob_match("mall*", "malloc"))
  assert_true(glob_match("*alloc", "malloc"))
  assert_true(glob_match("*loc", "malloc"))
  assert_true(glob_match("m?lloc", "malloc"))
  assert_false(glob_match("mall*", "free"))
}

///|
test "glob: a pattern matches a part of a text" {
  assert_true(glob_contains("render*", "src/render.mbt:3:1-3:9"))
  assert_true(glob_contains("*.mbt", "src/render.mbt:3:1-3:9"))
  assert_false(glob_contains("audio*", "src/render.mbt:3:1-3:9"))
}
