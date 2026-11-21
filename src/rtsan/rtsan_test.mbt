///|
/// The black box tests of the sanitizer.
///
/// The tests drive the public interface of the package; the white box tests
/// live in `rtsan_wbtest.mbt`.

///|
/// A fresh sanitizer that reports every error but never stops the program.
fn fresh() -> Unit {
  let options = @rtsan.Options::default()
  options.halt_on_error = false
  options.verify_interceptors = false
  @rtsan.initialize_with(options)
}

///|
/// Run a body that may raise and swallow the error.
fn run_raising(body : () -> Unit raise) -> Unit {
  body() catch {
    _ => ()
  }
}

///|
test "options: the defaults follow upstream compiler-rt" {
  let options = @rtsan.Options::default()
  assert_eq(options.halt_on_error, true)
  assert_eq(options.suppress_equal_stacks, true)
  assert_eq(options.print_stats_on_exit, false)
  assert_eq(options.color, "auto")
  assert_eq(options.fast_unwind_on_fatal, false)
  assert_eq(options.abort_on_error, false)
  assert_eq(options.symbolize, true)
  assert_eq(options.verify_interceptors, true)
  assert_eq(options.verbosity, 0)
  assert_eq(options.exitcode, 1)
}

///|
test "options: a full option string is parsed" {
  let options = @rtsan.parse_options(
    "halt_on_error=0:suppress_equal_stacks=false:print_stats_on_exit=1:color=never:exitcode=70:verbosity=2",
  )
  assert_eq(options.halt_on_error, false)
  assert_eq(options.suppress_equal_stacks, false)
  assert_eq(options.print_stats_on_exit, true)
  assert_eq(options.color, "never")
  assert_eq(options.exitcode, 70)
  assert_eq(options.verbosity, 2)
}

///|
test "options: an unknown flag is ignored and counted" {
  let options = @rtsan.parse_options("no_such_option=1:halt_on_error=0")
  assert_eq(options.unknown_flags, 1)
  assert_eq(options.halt_on_error, false)
}

///|
test "options: a malformed value is rejected" {
  let failed = try {
    let _ = @rtsan.parse_options("halt_on_error=maybe")
    false
  } catch {
    _ => true
  }
  assert_true(failed)
}

///|
test "suppressions: the rules of a file are parsed" {
  let rules = @rtsan.parse_suppressions(
    "# a comment\nfunction-name-matches:malloc\ncall-stack-contains:render*\n",
  )
  assert_eq(rules.size(), 2)
  assert_true(rules.matches_function("malloc"))
  assert_false(rules.matches_function("free"))
}

///|
test "suppressions: a rule suppresses the calls it names" {
  let rules = @rtsan.parse_suppressions("function-name-matches:*alloc\n")
  assert_true(rules.matches_function("malloc"))
  assert_true(rules.matches_function("calloc"))
  assert_false(rules.matches_function("free"))
}

///|
test "suppressions: a rule suppresses the stacks it names" {
  let rules = @rtsan.parse_suppressions("call-stack-contains:render*\n")
  let frames : FixedArray[@rtsan.StackFrame] = FixedArray::make(1, {
    loc: "src/render.mbt:3:1-3:9",
  })
  assert_true(rules.matches_stack(frames, 1))
  let other : FixedArray[@rtsan.StackFrame] = FixedArray::make(1, {
    loc: "src/audio.mbt:3:1-3:9",
  })
  assert_false(rules.matches_stack(other, 1))
}

///|
test "the real-time context of the calling thread is tracked" {
  fresh()
  assert_false(@rtsan.in_realtime())
  @rtsan.enter_realtime()
  assert_true(@rtsan.in_realtime())
  @rtsan.enter_realtime()
  assert_true(@rtsan.in_realtime())
  @rtsan.exit_realtime()
  assert_true(@rtsan.in_realtime())
  @rtsan.exit_realtime()
  assert_false(@rtsan.in_realtime())
}

///|
test "a blocking call inside a real-time context is reported" {
  fresh()
  run_raising(() => {
    @rtsan.nonblocking(() => {
      @rtsan.blocking_call("wait_for_permission", () => ())
    })
  })
  assert_eq(@rtsan.report_count(), 1)
  let kinds = @rtsan.report_kinds()
  assert_eq(kinds.length(), 1)
  assert_eq(kinds[0], @rtsan.violation_kind_as_int(@rtsan.BlockingCall))
}

///|
test "a blocking call outside a real-time context is not reported" {
  fresh()
  run_raising(() => @rtsan.blocking_call("wait_for_permission", () => ()))
  assert_eq(@rtsan.report_count(), 0)
}

///|
test "a scoped disabler hides the operations of its body" {
  fresh()
  run_raising(() => {
    @rtsan.nonblocking(() => {
      @rtsan.scoped_disabler(() => {
        @rtsan.blocking_call("wait_for_permission", () => ())
      })
    })
  })
  assert_eq(@rtsan.report_count(), 0)
}

///|
test "taking a mutex inside a real-time context is reported" {
  fresh()
  let mutex = @rtsan.mutex_create()
  run_raising(() => {
    @rtsan.nonblocking(() => {
      @rtsan.mutex_lock(mutex)
      @rtsan.mutex_unlock(mutex)
    })
  })
  assert_eq(@rtsan.report_count(), 2)
  @rtsan.mutex_destroy(mutex)
}

///|
test "the same violation is only reported once" {
  fresh()
  run_raising(() => {
    @rtsan.nonblocking(() => {
      @rtsan.blocking_call("wait_for_permission", () => ())
      @rtsan.blocking_call("wait_for_permission", () => ())
    })
  })
  assert_eq(@rtsan.report_count(), 1)
  assert_eq(@rtsan.violation_count(), 2)
}

///|
test "the compiler-rt interface controls the checks" {
  fresh()
  @rtsan.__rtsan_enter_realtime()
  assert_true(@rtsan.__rtsan_in_realtime())
  @rtsan.__rtsan_disable()
  run_raising(() => @rtsan.blocking_call("wait_for_permission", () => ()))
  assert_eq(@rtsan.report_count(), 0)
  @rtsan.__rtsan_enable()
  @rtsan.__rtsan_exit_realtime()
  assert_false(@rtsan.__rtsan_in_realtime())
}
