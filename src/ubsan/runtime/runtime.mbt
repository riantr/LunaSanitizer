///|
/// Where reports are written. `Memory` captures lines for tests and for
/// `log_path` handling; `Custom` lets an embedder route reports to a file.
pub(all) enum Sink {
  Stderr
  Memory(Array[String])
  Custom((String) -> Unit)
}

///|
fn Sink::emit(self : Sink, line : String) -> Unit {
  match self {
    Stderr => eprintln(line)
    Memory(lines) => lines.push(line)
    Custom(f) => f(line)
  }
}

///|
fn default_exit(code : Int32) -> Unit {
  @env.exit(code)
}

///|
/// The sanitizer runtime: enabled checks, options, dedup state, counters and
/// the instrumentation frame stack. One instance stands in for compiler-rt's
/// process-global UBSan state.
pub(all) struct Runtime {
  options : Options
  checks : CheckSet
  mut sink : Sink
  mut reported : Map[String, Int32]
  mut counts : Map[String, Int32]
  mut frames : Array[Frame]
  mut error_count : Int32
  mut halted : Bool
  mut on_halt : (Int32) -> Unit
}

///|
pub fn Runtime::new(options : Options, checks : CheckSet) -> Runtime {
  Runtime::{
    options,
    checks,
    sink: Stderr,
    reported: Map([]),
    counts: Map([]),
    frames: [],
    error_count: 0,
    halted: false,
    on_halt: default_exit,
  }
}

///|
/// Build a runtime from the `UBSAN_OPTIONS` environment variable, with the
/// `undefined` check group enabled.
pub fn Runtime::from_env() -> Runtime {
  let spec = match @env.get_env_var("UBSAN_OPTIONS") {
    Some(s) => s
    None => ""
  }
  Runtime::new(Options::parse(spec), CheckSet::undefined())
}

///|
/// The process-wide default runtime used when a check is not given an explicit
/// `rt~` argument.
pub let global : Runtime = Runtime::from_env()

///|
pub fn Runtime::set_sink(self : Runtime, sink : Sink) -> Unit {
  self.sink = sink
}

///|
/// Replace the termination action. Tests use this to observe `halt_on_error`
/// without killing the test process.
pub fn Runtime::set_on_halt(self : Runtime, f : (Int32) -> Unit) -> Unit {
  self.on_halt = f
}

///|
pub fn Runtime::push_frame(self : Runtime, frame : Frame) -> Unit {
  self.frames.push(frame)
}

///|
pub fn Runtime::pop_frame(self : Runtime) -> Unit {
  if self.frames.length() > 0 {
    let _ = self.frames.pop()
  }
}

///|
pub fn Runtime::current_function(self : Runtime) -> String {
  if self.frames.length() == 0 {
    ""
  } else {
    self.frames[self.frames.length() - 1].function
  }
}

///|
/// Emit a report for `check` at `loc`, honouring enabled checks, suppressions,
/// dedup, silencing and halt-on-error.
pub fn Runtime::report(self : Runtime, check : Check, loc : Loc) -> Unit {
  if self.halted {
    return
  }
  let kind = check.kind()
  if !self.checks.contains(kind) {
    return
  }
  let loc = loc.strip_path_components(self.options.strip_path_components)
  if self.options.trap.contains(kind) {
    self.halted = true
    (self.on_halt)(1)
    return
  }
  if kind == UnsignedIntegerOverflow && self.options.silence_unsigned_overflow {
    return
  }
  let function = self.current_function()
  if self.options.is_suppressed(kind, loc, function) {
    return
  }
  let key = kind.name() + "@" + loc.to_string()
  if self.options.dedup {
    match self.reported.get(key) {
      Some(n) => {
        self.reported[key] = n + 1
        return
      }
      None => ()
    }
  }
  self.emit_report(check, kind, loc, function)
  self.reported[key] = 1
  self.error_count = self.error_count + 1
  let prev = match self.counts.get(kind.name()) {
    Some(n) => n
    None => 0
  }
  self.counts[kind.name()] = prev + 1
  if self.options.halt_on_error || self.options.no_recover.contains(kind) {
    self.halted = true
    (self.on_halt)(1)
  }
}

///|
fn Runtime::emit_report(
  self : Runtime,
  check : Check,
  kind : CheckKind,
  loc : Loc,
  function : String,
) -> Unit {
  let header = if self.options.report_error_type {
    "\{loc}: runtime error: [\{kind.name()}] \{check.message()}"
  } else {
    "\{loc}: runtime error: \{check.message()}"
  }
  self.sink.emit(header)
  for note in check.notes() {
    self.sink.emit("\{loc}: note: \{note}")
  }
  if self.options.print_stacktrace {
    if self.frames.length() == 0 {
      self.sink.emit("    #0 in <unknown> \{loc}")
    } else {
      let mut index = 0
      let mut i = self.frames.length() - 1
      while i >= 0 {
        let frame = self.frames[i]
        self.sink.emit("    #\{index} in \{frame.function} \{frame.loc}")
        index = index + 1
        i = i - 1
      }
    }
  }
  if self.options.print_summary {
    self.sink.emit(
      "SUMMARY: UndefinedBehaviorSanitizer: \{kind.name()} \{loc} in \{function}",
    )
  }
}

///|
pub fn Runtime::error_count(self : Runtime) -> Int32 {
  self.error_count
}

///|
/// Whether a fine-grained check is enabled, so callers can skip work that would
/// only produce a filtered-out report.
pub fn Runtime::enabled(self : Runtime, kind : CheckKind) -> Bool {
  self.checks.contains(kind)
}

///|
pub fn Runtime::is_halted(self : Runtime) -> Bool {
  self.halted
}

///|
pub fn Runtime::count_of(self : Runtime, kind : CheckKind) -> Int32 {
  match self.counts.get(kind.name()) {
    Some(n) => n
    None => 0
  }
}

///|
/// How many times a deduplicated location was hit, including the first report.
pub fn Runtime::hits_at(self : Runtime, kind : CheckKind, loc : Loc) -> Int32 {
  let key = kind.name() +
    "@" +
    loc.strip_path_components(self.options.strip_path_components).to_string()
  match self.reported.get(key) {
    Some(n) => n
    None => 0
  }
}

///|
pub fn Runtime::reset(self : Runtime) -> Unit {
  self.reported = Map([])
  self.counts = Map([])
  self.frames = []
  self.error_count = 0
  self.halted = false
}

///|
/// Render the captured output of a `Memory` sink, for tests and `log_path`.
pub fn Runtime::captured_lines(self : Runtime) -> Array[String] {
  match self.sink {
    Memory(lines) => lines
    _ => []
  }
}
