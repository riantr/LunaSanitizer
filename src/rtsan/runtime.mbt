///|
/// The sanitizer runtime.
///
/// One runtime exists per process. It owns the thread table, the reports and
/// the counters. Every buffer is preallocated when the runtime is created, so
/// that the sanitizer never allocates while it reports a violation.
pub(all) struct Runtime {
  options : @ref.Ref[Options]
  /// The rules of the suppression file.
  suppressions : @ref.Ref[Suppressions]
  /// The state of the threads the sanitizer knows.
  threads : FixedArray[ThreadState]
  /// The number of threads that were registered.
  thread_count : @ref.Ref[Int32]
  /// Maps a platform thread id onto a slot of `threads`.
  tids : Int64Map
  /// The reports the sanitizer produced.
  reports : FixedArray[Report]
  /// The number of reports that were stored.
  report_count : @ref.Ref[Int32]
  /// The number of reports that were already printed.
  rendered : @ref.Ref[Int32]
  /// The number of violations the sanitizer observed, including the ones that
  /// were suppressed.
  violations : @ref.Ref[Int32]
  /// The number of violations that were reported.
  unique_violations : @ref.Ref[Int32]
  /// The number of times the native bridge called the sanitizer.
  hook_calls : @ref.Ref[Int32]
  /// True while the sanitizer checks whether its interceptors work.
  probing : @ref.Ref[Bool]
  pid : Int64
}

///|
/// The default number of thread slots.
pub const DEFAULT_MAX_THREADS : Int32 = 32

///|
/// The default number of frames of a logical stack.
pub const DEFAULT_STACK_DEPTH : Int32 = 32

///|
/// The default number of reports the sanitizer keeps.
pub const DEFAULT_MAX_REPORTS : Int32 = 64

///|
/// A fresh runtime with every table preallocated.
pub fn Runtime::new(options : Options) -> Runtime {
  let max_threads = DEFAULT_MAX_THREADS
  // Every thread needs its own state: `FixedArray::make` would let all of
  // them share a single one.
  let threads = FixedArray::make(
    max_threads,
    ThreadState::new(0L, "", DEFAULT_STACK_DEPTH),
  )
  let mut t = 1
  while t < max_threads {
    threads[t] = ThreadState::new(t.to_int64(), "", DEFAULT_STACK_DEPTH)
    t = t + 1
  }
  let reports = FixedArray::make(
    DEFAULT_MAX_REPORTS,
    Report::new(UnsafeLibraryCall, 0L, DEFAULT_STACK_DEPTH),
  )
  let mut r = 1
  while r < DEFAULT_MAX_REPORTS {
    reports[r] = Report::new(UnsafeLibraryCall, 0L, DEFAULT_STACK_DEPTH)
    r = r + 1
  }
  {
    options: @ref.Ref(options),
    suppressions: @ref.Ref(Suppressions::empty()),
    threads,
    thread_count: @ref.Ref(0),
    tids: Int64Map::new(max_threads * 4),
    reports,
    report_count: @ref.Ref(0),
    rendered: @ref.Ref(0),
    violations: @ref.Ref(0),
    unique_violations: @ref.Ref(0),
    hook_calls: @ref.Ref(0),
    probing: @ref.Ref(false),
    pid: @nativemem.getpid(),
  }
}

///|
/// Reinitialise the runtime with new options.
///
/// The tables are rebuilt, which allocates; the sanitizer therefore only
/// accepts this before the first worker thread starts.
pub fn Runtime::reinit(self : Runtime, options : Options) -> Unit {
  self.options.val = options
  self.suppressions.val = Suppressions::empty()
  self.thread_count.val = 0
  self.report_count.val = 0
  self.rendered.val = 0
  self.violations.val = 0
  self.unique_violations.val = 0
  self.hook_calls.val = 0
  self.probing.val = false
  self.tids.clear()
  let mut i = 0
  while i < self.threads.length() {
    self.threads[i].reset(i.to_int64(), "")
    i = i + 1
  }
}

///|
/// The options the runtime runs with.
pub fn Runtime::options(self : Runtime) -> Options {
  self.options.val
}

///|
/// The slot of a thread, if it is known.
pub fn Runtime::thread_slot(self : Runtime, tid : ThreadId) -> Int32? {
  match self.tids.get(tid) {
    Some(slot) => Some(slot.to_int())
    None => None
  }
}

///|
/// Register a thread and give it a slot.
///
/// Returns the slot of the thread, or -1 when the runtime already tracks as
/// many threads as it can describe.
pub fn Runtime::register_thread(
  self : Runtime,
  tid : ThreadId,
  name : String,
) -> Int32 {
  match self.thread_slot(tid) {
    Some(slot) => slot
    None => {
      let index = self.thread_count.val
      if index >= self.threads.length() {
        return -1
      }
      self.threads[index].reset(tid, name)
      self.thread_count.val = index + 1
      let _ = self.tids.put(tid, index.to_int64())
      index
    }
  }
}

///|
/// The state of a registered thread.
pub fn Runtime::thread(self : Runtime, slot : Int32) -> ThreadState {
  self.threads[slot]
}

///|
/// The number of registered threads.
pub fn Runtime::thread_count(self : Runtime) -> Int32 {
  self.thread_count.val
}

///|
/// Push a logical stack frame onto a thread.
pub fn Runtime::push_frame(
  self : Runtime,
  tid : ThreadId,
  loc : String,
) -> Unit {
  let slot = match self.thread_slot(tid) {
    Some(s) => s
    None => {
      let registered = self.register_thread(tid, "thread")
      if registered < 0 {
        return
      }
      registered
    }
  }
  self.threads[slot].push_frame(loc)
}

///|
/// Pop the innermost logical stack frame of a thread.
pub fn Runtime::pop_frame(self : Runtime, tid : ThreadId) -> Unit {
  match self.thread_slot(tid) {
    Some(slot) => self.threads[slot].pop_frame()
    None => ()
  }
}

///|
/// The logical stack of a thread, innermost frame first.
pub fn Runtime::thread_stack(
  self : Runtime,
  tid : ThreadId,
) -> Array[StackFrame] {
  match self.thread_slot(tid) {
    Some(slot) => self.threads[slot].stack_trace()
    None => []
  }
}

///|
/// Record a violation of the real time contract.
///
/// The report is only stored; it is printed later, because printing
/// allocates and the sanitizer must not allocate while a worker thread runs.
///
/// The checks of the calling thread are suspended while the report is built:
/// the sanitizer allocates while it records a violation, and that allocation
/// must not be reported as a violation of its own.
pub fn Runtime::violation(
  self : Runtime,
  kind : ViolationKind,
  name : String,
  loc : String,
) -> Unit {
  @nativemem.disable()
  self.record_violation(kind, name, loc)
  @nativemem.enable()
}

///|
/// Build the report of a violation.
fn Runtime::record_violation(
  self : Runtime,
  kind : ViolationKind,
  name : String,
  loc : String,
) -> Unit {
  if self.probing.val {
    return
  }
  self.violations.val = self.violations.val + 1
  if self.suppressions.val.matches_function(name) {
    return
  }
  let tid = @nativemem.tid()
  let slot = match self.thread_slot(tid) {
    Some(s) => s
    None => {
      let registered = self.register_thread(tid, "thread")
      if registered < 0 {
        return
      }
      registered
    }
  }
  let count = self.report_count.val
  if count >= self.reports.length() {
    return
  }
  let report = Report::new(kind, self.pid, DEFAULT_STACK_DEPTH)
  report.call_name = name
  report.loc = loc
  report.tid = tid
  let frames = self.threads[slot].copy_frames(report.frames)
  report.frame_count = frames
  if loc == "" && frames > 0 {
    report.loc = report.frames[0].loc
  }
  if frames == 0 {
    report.native_count = capture_native_stack(report.native_frames)
  }
  if self.suppressions.val.matches_stack(report.frames, report.frame_count) {
    return
  }
  if self.options.val.suppress_equal_stacks && count > 0 {
    if self.same_as_previous(report) {
      return
    }
  }
  self.reports[count] = report
  self.report_count.val = count + 1
  self.unique_violations.val = self.unique_violations.val + 1
}

///|
/// True when the report is the same as the one that was reported last.
///
/// Upstream compiler-rt reports every unique error once; repeating it for
/// every access would drown the real findings.
pub fn Runtime::same_as_previous(self : Runtime, report : Report) -> Bool {
  let count = self.report_count.val
  if count == 0 {
    return false
  }
  let previous = self.reports[count - 1]
  if previous.kind != report.kind {
    return false
  }
  if previous.call_name != report.call_name {
    return false
  }
  if previous.frame_count != report.frame_count {
    return false
  }
  let mut i = 0
  while i < report.frame_count {
    if previous.frames[i].loc != report.frames[i].loc {
      return false
    }
    i = i + 1
  }
  true
}

///|
/// Capture the native stack of the calling thread.
fn capture_native_stack(target : FixedArray[Int64]) -> Int32 {
  let frames = @nativemem.capture_stack(target.length().to_int())
  let mut i = 0
  while i < frames.length() && i < target.length() {
    target[i] = frames[i]
    i = i + 1
  }
  frames.length().to_int()
}

///|
/// The number of violations the sanitizer observed.
pub fn Runtime::violation_count(self : Runtime) -> Int32 {
  self.violations.val
}

///|
/// The number of violations that were reported.
pub fn Runtime::unique_violation_count(self : Runtime) -> Int32 {
  self.unique_violations.val
}

///|
/// The number of reports the sanitizer stored.
pub fn Runtime::report_count(self : Runtime) -> Int32 {
  self.report_count.val
}

///|
/// The kinds of the reports the sanitizer produced.
pub fn Runtime::report_kinds(self : Runtime) -> Array[Int32] {
  let out = []
  let mut i = 0
  while i < self.report_count.val {
    out.push(violation_kind_as_int(self.reports[i].kind))
    i = i + 1
  }
  out
}

///|
/// The report at `index`.
pub fn Runtime::report(self : Runtime, index : Int32) -> Report {
  self.reports[index]
}

///|
/// Render the report at `index`.
pub fn Runtime::render(self : Runtime, index : Int32) -> String {
  render_report(
    self.reports[index],
    self.options.val.symbolize,
    self.options.val.color,
  )
}
