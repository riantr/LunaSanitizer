///|
/// One report the sanitizer produced.
///
/// The report only refers to threads by identifier; the names and the stack
/// traces are looked up when the report is rendered, which keeps the report
/// free of allocations.
pub(all) struct Report {
  kind : BugKind
  pid : Int64
  /// The thread that performed the access that triggered the report.
  mut current_tid : ThreadId
  mut current_access : AccessType
  mut current_size : Int32
  mut current_loc : SourceLoc
  /// The thread that performed the conflicting earlier access.
  mut previous_tid : ThreadId
  mut previous_access : AccessType
  mut previous_size : Int32
  mut previous_loc : SourceLoc
  /// The thread whose stack is shown first.
  mut stack_a_tid : ThreadId
  /// The thread whose stack is shown second.
  mut stack_b_tid : ThreadId
  /// The two mutexes of a lock order inversion.
  mut mutex_a : Int64
  mut mutex_b : Int64
  mut addr : Int64
  mut size : Int32
  mut summary : String
}

///|
/// An empty report.
pub fn Report::new(kind : BugKind, pid : Int64) -> Report {
  {
    kind,
    pid,
    current_tid: 0L,
    current_access: Read,
    current_size: 0,
    current_loc: empty_report_loc(),
    previous_tid: 0L,
    previous_access: Read,
    previous_size: 0,
    previous_loc: empty_report_loc(),
    stack_a_tid: 0L,
    stack_b_tid: 0L,
    mutex_a: 0L,
    mutex_b: 0L,
    addr: 0L,
    size: 0,
    summary: "",
  }
}

///|
/// A source location that carries no information.
#callsite(autofill(loc))
fn empty_report_loc(loc~ : SourceLoc) -> SourceLoc {
  loc
}

///|
/// The `WARNING: ThreadSanitizer: ...` headline of the report.
pub fn Report::headline(self : Report) -> String {
  "WARNING: ThreadSanitizer: \{self.kind.name()} (pid=\{self.pid})"
}

///|
/// The `SUMMARY: ThreadSanitizer: ...` line of the report.
pub fn Report::summary_line(self : Report) -> String {
  if self.summary == "" {
    "SUMMARY: ThreadSanitizer: \{self.kind.name()} (pid=\{self.pid})"
  } else {
    "SUMMARY: ThreadSanitizer: \{self.kind.name()} (pid=\{self.pid}) \{self.summary}"
  }
}

///|
/// Render one stack frame the way compiler-rt does.
fn render_frame(frame : StackFrame, index : Int32) -> String {
  "    #\{index} \{frame.loc}"
}

///|
/// Render a stack trace.
fn render_stack(stack : Array[StackFrame]) -> String {
  let sb = StringBuilder()
  let mut i = 0
  while i < stack.length() {
    sb.write_string(render_frame(stack[i], i))
    sb.write_string("\n")
    i = i + 1
  }
  sb.to_string()
}

///|
/// Render one memory access the way compiler-rt does.
fn render_access(
  name : String,
  access : AccessType,
  size : Int32,
  addr : Int64,
  loc : SourceLoc,
  previous : Bool,
) -> String {
  let prefix = if previous { "Previous " } else { "" }
  let verb = access.name()
  let mut out = "  \{prefix}\{verb} of size \{size} at \{hex_padded(addr)} by thread \{name}:\n"
  out = out + "    #0 \{loc.to_string()}\n"
  out
}

///|
/// Render the whole report.
pub fn render_report(
  report : Report,
  name_a : String,
  name_b : String,
  stack_a : Array[StackFrame],
  stack_b : Array[StackFrame],
  second_stack : Bool,
  location : String,
) -> String {
  let sb = StringBuilder()
  sb.write_string(report.headline())
  sb.write_string("\n")
  match report.kind {
    DataRace => {
      sb.write_string(
        render_access(
          name_a,
          report.current_access,
          report.current_size,
          report.addr,
          report.current_loc,
          false,
        ),
      )
      sb.write_string(
        render_access(
          name_b,
          report.previous_access,
          report.previous_size,
          report.addr,
          report.previous_loc,
          true,
        ),
      )
      sb.write_string(render_stack(stack_a))
      if second_stack {
        sb.write_string(render_stack(stack_b))
      }
      if location != "" {
        sb.write_string(location)
      }
    }
    PotentialDeadlock => {
      sb.write_string(
        "  Mutex M\{report.mutex_a} (0x\{report.mutex_a.to_string(radix=16)}) locked by thread \{name_a} here:\n",
      )
      sb.write_string(render_stack(stack_a))
      if second_stack {
        sb.write_string(
          "  Mutex M\{report.mutex_b} (0x\{report.mutex_b.to_string(radix=16)}) locked by thread \{name_b} here:\n",
        )
        sb.write_string(render_stack(stack_b))
      }
    }
    DestroyLockedMutex => {
      sb.write_string(
        "  Mutex M\{report.mutex_a} (0x\{report.mutex_a.to_string(radix=16)}) is still locked by thread \{name_a}:\n",
      )
      sb.write_string(render_stack(stack_a))
    }
    UnlockUnlockedMutex =>
      sb.write_string(
        "  Mutex M\{report.mutex_a} (0x\{report.mutex_a.to_string(radix=16)}) is not locked:\n",
      )
    ThreadLeak => {
      sb.write_string(
        "  Thread \{name_a} (tid=\{report.current_tid}) is still running:\n",
      )
      sb.write_string(render_stack(stack_a))
    }
  }
  sb.write_string(report.summary_line())
  sb.write_string("\n")
  sb.to_string()
}
