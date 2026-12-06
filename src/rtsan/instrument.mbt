///|
/// The process wide sanitizer runtime.
///
/// It is kept in a `Ref` so that every thread observes the same runtime.
let global_runtime : @ref.Ref[Runtime] = @ref.Ref(
  Runtime::new(Options::default()),
)

///|
/// The mutex that guards the engine of the sanitizer.
///
/// The bridge reserves the first mutex of the process for the engine.
pub const ENGINE_MUTEX : Int64 = 0L

///|
/// The callback that is run for every error the sanitizer reports.
let error_summary_callback : @ref.Ref[FuncRef[(String) -> Unit]?] = @ref.Ref(
  None,
)

///|
/// The callback that is run before the sanitizer leaves the program.
let death_callback : @ref.Ref[FuncRef[() -> Unit]?] = @ref.Ref(None)

///|
/// Take the engine lock.
///
/// MoonBit counts references without atomics, so every access to the state of
/// the sanitizer has to happen under this lock.
pub fn lock_engine() -> Unit {
  let _ = @nativemem.mutex_lock(ENGINE_MUTEX)
}

///|
/// Release the engine lock.
pub fn unlock_engine() -> Unit {
  let _ = @nativemem.mutex_unlock(ENGINE_MUTEX)
}

///|
/// True when the sanitizer can intercept the calls of the C runtime.
///
/// The web targets have no C runtime to intercept, so the sanitizer only
/// reports the violations the program announces itself there.
pub fn interception_available() -> Bool {
  @nativemem.available()
}

///|
/// The identifier of the calling thread.
pub fn current_tid() -> ThreadId {
  @nativemem.tid()
}

///|
/// Initialise the sanitizer from the `RTSAN_OPTIONS` environment variable.
pub fn initialize() -> Unit raise OptionsError {
  initialize_with(Options::from_env())
}

///|
/// Initialise the sanitizer with an explicit option set.
///
/// The sanitizer installs its interceptors here; before that the program
/// runs unchecked.
pub fn initialize_with(options : Options) -> Unit {
  lock_engine()
  let rt = global_runtime.val
  rt.reinit(options)
  let _ = rt.register_thread(current_tid(), "main")
  unlock_engine()
  if options.suppressions != "" {
    load_suppressions(options.suppressions)
  }
  @nativemem.hook_register(fn(code : Int64) -> Int64 { hook(code) })
  @nativemem.set_fast_unwind(options.fast_unwind_on_fatal)
  if options.unknown_flags > 0 {
    println("WARNING: found \{options.unknown_flags} unrecognized flag(s)")
  }
  if options.verify_interceptors {
    verify_interceptors()
  }
}

///|
/// Read the suppression file of the program.
pub fn load_suppressions(path : String) -> Unit {
  let rules = parse_suppressions(read_file(path, 65536L))
  lock_engine()
  let rt = global_runtime.val
  rt.suppressions.val = rules
  let verbosity = rt.options.val.verbosity
  let count = rules.size()
  unlock_engine()
  if verbosity > 0 {
    println("read \{count} suppression rule(s) from \{path}")
  }
}

///|
/// The callback the native bridge calls when an intercepted operation
/// happens inside a real-time context.
fn hook(code : Int64) -> Int64 {
  lock_engine()
  let rt = global_runtime.val
  rt.hook_calls.val = rt.hook_calls.val + 1
  unlock_engine()
  record_violation(UnsafeLibraryCall, UnsafeCall::from_code(code).name(), "")
  0L
}

///|
/// Record a violation and leave the program when the sanitizer is told to
/// stop after the first error.
fn record_violation(kind : ViolationKind, name : String, loc : String) -> Unit {
  lock_engine()
  let rt = global_runtime.val
  let before = rt.report_count.val
  rt.violation(kind, name, loc)
  let fatal = rt.options.val.halt_on_error && rt.report_count.val > before
  unlock_engine()
  if fatal {
    report_and_die(before)
  }
}

///|
/// Print the report at `index` and leave the program.
///
/// The checks of the sanitizer stay suspended while the report and the
/// callbacks are printed: the printing allocates, and an allocation inside a
/// real-time context would be reported as a violation of its own.
fn report_and_die(index : Int32) -> Unit {
  @nativemem.disable()
  lock_engine()
  let rt = global_runtime.val
  let text = rt.render(index)
  let summary = rt.report(index).summary_line()
  let options = rt.options()
  unlock_engine()
  print_report(text, options.log_path, options.log_to_syslog)
  if options.print_suppressions {
    print_suppressions()
  }
  report_error_summary(summary)
  run_death_callback()
  @nativemem.enable()
  if options.abort_on_error {
    @nativemem.abort_process()
  }
  @nativemem.exit_process(options.exitcode)
}

///|
/// Hand the summary of an error to the callback of the program.
pub fn report_error_summary(summary : String) -> Unit {
  let callback = error_summary_callback.val
  match callback {
    Some(f) => f(summary)
    None => ()
  }
}

///|
/// Run the callback that the program installed for the moment the sanitizer
/// leaves the program.
pub fn run_death_callback() -> Unit {
  let callback = death_callback.val
  match callback {
    Some(f) => f()
    None => ()
  }
}

///|
/// Install the callback that is run for every error the sanitizer reports.
///
/// This is the MoonBit counterpart of the `__sanitizer_report_error_summary`
/// function of upstream compiler-rt.
pub fn set_error_summary_callback(callback : FuncRef[(String) -> Unit]) -> Unit {
  error_summary_callback.val = Some(callback)
}

///|
/// Install the callback that is run before the sanitizer leaves the program.
///
/// This is the MoonBit counterpart of the `__sanitizer_set_death_callback`
/// function of upstream compiler-rt.
pub fn set_death_callback(callback : FuncRef[() -> Unit]) -> Unit {
  death_callback.val = Some(callback)
}

///|
/// Check that the interceptors of the sanitizer are in place.
///
/// Upstream compiler-rt does the same at startup and reports that the
/// sanitizer was loaded too late when the interceptors do not work.
fn verify_interceptors() -> Unit {
  if !@nativemem.available() {
    return
  }
  lock_engine()
  let rt = global_runtime.val
  let before = rt.hook_calls.val
  rt.probing.val = true
  unlock_engine()
  @nativemem.enter_realtime()
  let probe = @nativemem.malloc(16L)
  @nativemem.free(probe)
  @nativemem.exit_realtime()
  lock_engine()
  let after = rt.hook_calls.val
  rt.probing.val = false
  unlock_engine()
  if after == before {
    let pid = @nativemem.getpid()
    println(
      "==" +
      pid.to_string() +
      "==ERROR: Interceptors are not working. This may be because " +
      "RealtimeSanitizer is loaded too late",
    )
  }
}

///|
/// Mark the calling thread as being inside a real-time context.
///
/// This is the MoonBit counterpart of the `[[clang::nonblocking]]` attribute
/// of upstream compiler-rt: everything the thread does until it leaves the
/// context has to be real-time safe.
pub fn enter_realtime() -> Unit {
  @nativemem.enter_realtime()
}

///|
/// Leave the real-time context of the calling thread.
pub fn exit_realtime() -> Unit {
  @nativemem.exit_realtime()
}

///|
/// True when the calling thread is inside a real-time context.
pub fn in_realtime() -> Bool {
  @nativemem.in_realtime()
}

///|
/// Run `body` inside a real-time context.
///
/// The context is left again when the body returns or raises.
pub fn nonblocking(body : () -> Unit raise) -> Unit raise {
  @nativemem.enter_realtime()
  errdefer @nativemem.exit_realtime()
  body()
  @nativemem.exit_realtime()
}

///|
/// Run `body` and report it as a blocking call when the calling thread is
/// inside a real-time context.
///
/// This is the MoonBit counterpart of the `[[clang::blocking]]` attribute of
/// upstream compiler-rt.
pub fn blocking_call(name : String, body : () -> Unit raise) -> Unit raise {
  if @nativemem.in_realtime() && !@nativemem.checks_suspended() {
    record_violation(BlockingCall, name, "")
  }
  body()
}

///|
/// Run `body` with the checks of the sanitizer suspended.
///
/// This is the MoonBit counterpart of the `ScopedDisabler` of upstream
/// compiler-rt: the operations of the body are not reported, even when they
/// are not real-time safe.
pub fn scoped_disabler(body : () -> Unit raise) -> Unit raise {
  @nativemem.disable()
  errdefer @nativemem.enable()
  body()
  @nativemem.enable()
}

///|
/// Push a logical stack frame onto the calling thread.
///
/// MoonBit has no compiler inserted instrumentation, so the frames of a
/// report are the frames the program announced itself.
#callsite(autofill(loc))
pub fn func_entry(loc~ : SourceLoc) -> Unit {
  @nativemem.disable()
  let text = loc.to_string()
  @nativemem.enable()
  lock_engine()
  let rt = global_runtime.val
  rt.push_frame(current_tid(), text)
  unlock_engine()
}

///|
/// Pop the innermost logical stack frame of the calling thread.
pub fn func_exit() -> Unit {
  lock_engine()
  let rt = global_runtime.val
  rt.pop_frame(current_tid())
  unlock_engine()
}

///|
/// Allocate `size` bytes of native memory.
///
/// The allocation is reported when it happens inside a real-time context.
pub fn allocate(size : Int64) -> Int64 {
  @nativemem.malloc(size)
}

///|
/// Release memory obtained from `allocate`.
pub fn free(addr : Int64) -> Unit {
  @nativemem.free(addr)
}

///|
/// Create a mutex and return its identifier.
pub fn mutex_create() -> Int64 {
  @nativemem.mutex_create()
}

///|
/// Lock a mutex.
///
/// Locking a mutex is not real-time safe, so it is reported when it happens
/// inside a real-time context.
pub fn mutex_lock(id : Int64) -> Unit {
  if @nativemem.in_realtime() && !@nativemem.checks_suspended() {
    record_violation(UnsafeLibraryCall, "pthread_mutex_lock", "")
  }
  @nativemem.mutex_lock(id)
}

///|
/// Unlock a mutex.
///
/// Unlocking a mutex is not real-time safe, so it is reported when it happens
/// inside a real-time context.
pub fn mutex_unlock(id : Int64) -> Unit {
  if @nativemem.in_realtime() && !@nativemem.checks_suspended() {
    record_violation(UnsafeLibraryCall, "pthread_mutex_unlock", "")
  }
  @nativemem.mutex_unlock(id)
}

///|
/// Destroy a mutex.
pub fn mutex_destroy(id : Int64) -> Unit {
  @nativemem.mutex_destroy(id)
}

///|
/// Block the calling thread for `ms` milliseconds.
///
/// Sleeping is not real-time safe, so it is reported when it happens inside a
/// real-time context.
pub fn sleep_ms(ms : Int64) -> Unit {
  @nativemem.sleep_ms(ms)
}

///|
/// The number of violations the sanitizer observed.
pub fn violation_count() -> Int32 {
  lock_engine()
  let rt = global_runtime.val
  let count = rt.violation_count()
  unlock_engine()
  count
}

///|
/// The number of violations the sanitizer reported.
pub fn unique_violation_count() -> Int32 {
  lock_engine()
  let rt = global_runtime.val
  let count = rt.unique_violation_count()
  unlock_engine()
  count
}

///|
/// The number of reports the sanitizer produced.
pub fn report_count() -> Int32 {
  lock_engine()
  let rt = global_runtime.val
  let count = rt.report_count()
  unlock_engine()
  count
}

///|
/// The number of calls the sanitizer intercepted since the program started.
///
/// | Every intercepted call counts, whatever the real-time context was. The
/// | counter is what tells "the program never reached the interceptor" (the
/// | runtime routes its allocations where the interceptor does not see them)
/// | apart from "the interceptor saw the call, but the calling thread was
/// | not inside a real-time context".
pub fn intercepted_count() -> Int64 {
  @nativemem.intercept_count()
}

///|
/// The kinds of the reports the sanitizer produced.
///
/// Every entry is one of the numbers `violation_kind_as_int` returns.
pub fn report_kinds() -> Array[Int32] {
  lock_engine()
  let rt = global_runtime.val
  let out = rt.report_kinds()
  unlock_engine()
  out
}

///|
/// Print the reports that were produced since the last call.
///
/// Printing allocates, so it has to happen on the thread that drives the
/// program and never on a worker thread.
pub fn flush_reports() -> Int32 {
  @nativemem.disable()
  lock_engine()
  let rt = global_runtime.val
  let mut printed = 0
  while rt.rendered.val < rt.report_count.val {
    let index = rt.rendered.val
    let text = rt.render(index)
    let log_path = rt.options.val.log_path
    let to_syslog = rt.options.val.log_to_syslog
    rt.rendered.val = index + 1
    printed = printed + 1
    print_report(text, log_path, to_syslog)
  }
  unlock_engine()
  @nativemem.enable()
  printed
}

///|
/// Print the reports and return the number of violations the sanitizer
/// observed.
pub fn finish() -> Int32 {
  lock_engine()
  let rt = global_runtime.val
  let violations = rt.violation_count()
  let unique = rt.unique_violation_count()
  let options = rt.options()
  unlock_engine()
  let _ = flush_reports()
  @nativemem.disable()
  if options.print_stats_on_exit {
    print_stats(violations, unique)
  }
  if options.print_suppressions {
    print_suppressions()
  }
  @nativemem.enable()
  violations
}

///|
/// Print the suppression rules of the program.
pub fn print_suppressions() -> Unit {
  lock_engine()
  let rt = global_runtime.val
  let rules = rt.suppressions.val.rules
  unlock_engine()
  for rule in rules {
    let kind = match rule.kind {
      FunctionName => "function-name-matches"
      CallStack => "call-stack-contains"
    }
    println(kind + ":" + rule.pattern)
  }
}

///|
/// Print how many errors the sanitizer found.
pub fn print_stats(violations : Int32, unique : Int32) -> Unit {
  let pid = @nativemem.getpid()
  println(
    "==" +
    pid.to_string() +
    "==ERROR: RealtimeSanitizer: " +
    violations.to_string() +
    " errors reported (" +
    unique.to_string() +
    " unique)",
  )
}
