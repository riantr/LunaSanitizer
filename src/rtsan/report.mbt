///|
/// One report the sanitizer produced.
///
/// The report owns a copy of the stack of the thread that violated the real
/// time contract, so that the thread that renders the report later does not
/// have to look at the state of another thread.
pub(all) struct Report {
  kind : ViolationKind
  pid : Int64
  /// The name of the intercepted call, or of the blocking function.
  mut call_name : String
  /// Where the violation happened, when the sanitizer knows it.
  mut loc : String
  /// The thread that violated the real time contract.
  mut tid : Int64
  /// The logical stack of the thread.
  mut frames : FixedArray[StackFrame]
  mut frame_count : Int32
  /// The native stack of the thread, when it was captured.
  mut native_frames : FixedArray[Int64]
  mut native_count : Int32
}

///|
/// An empty report.
pub fn Report::new(kind : ViolationKind, pid : Int64, depth : Int32) -> Report {
  {
    kind,
    pid,
    call_name: "",
    loc: "",
    tid: 0L,
    frames: FixedArray::make(depth, { loc: "", }),
    frame_count: 0,
    native_frames: FixedArray::make(depth, 0L),
    native_count: 0,
  }
}

///|
/// The `==PID==ERROR: RealtimeSanitizer: ...` headline of the report.
pub fn Report::headline(self : Report) -> String {
  "==" +
  self.pid.to_string() +
  "==ERROR: RealtimeSanitizer: " +
  self.kind.name()
}

///|
/// The `SUMMARY: RealtimeSanitizer: ...` line of the report.
pub fn Report::summary_line(self : Report) -> String {
  let mut out = "SUMMARY: RealtimeSanitizer: " + self.kind.name()
  if self.loc != "" {
    out = out + " " + self.loc
  }
  out
}

///|
/// The message that explains the violation.
pub fn Report::message(self : Report) -> String {
  match self.kind {
    UnsafeLibraryCall =>
      "Intercepted call to real-time unsafe function `" +
      self.call_name +
      "` in real-time context!"
    BlockingCall =>
      "Call to blocking function `" +
      self.call_name +
      "()` in real-time context!"
  }
}

///|
/// The escape sequence that ends a colored text.
pub const COLOR_RESET : String = "\u{1b}[0m"

///|
/// The escape sequence that starts a red text.
pub const COLOR_RED : String = "\u{1b}[1;31m"

///|
/// Render the whole report.
pub fn render_report(
  report : Report,
  symbolize : Bool,
  color : String,
) -> String {
  let sb = StringBuilder()
  let colored = color == "always"
  if colored {
    sb.write_string(COLOR_RED)
  }
  sb.write_string(report.headline())
  if colored {
    sb.write_string(COLOR_RESET)
  }
  sb.write_string("\n")
  sb.write_string(report.message())
  sb.write_string("\n")
  let mut i = 0
  while i < report.frame_count {
    sb.write_string("    #")
    sb.write_string(i.to_string())
    sb.write_string(" ")
    sb.write_string(report.frames[i].loc)
    sb.write_string("\n")
    i = i + 1
  }
  if report.frame_count == 0 {
    i = 0
    while i < report.native_count {
      sb.write_string("    #")
      sb.write_string(i.to_string())
      sb.write_string(" ")
      if symbolize {
        sb.write_string(@nativemem.symbolize(report.native_frames[i]))
      } else {
        sb.write_string(hex_padded(report.native_frames[i]))
      }
      sb.write_string("\n")
      i = i + 1
    }
  }
  if colored {
    sb.write_string(COLOR_RED)
  }
  sb.write_string(report.summary_line())
  if colored {
    sb.write_string(COLOR_RESET)
  }
  sb.write_string("\n")
  sb.to_string()
}
