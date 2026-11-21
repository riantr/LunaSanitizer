///|
/// A source position used in stack traces and diagnostics.
#derive(Eq, Debug)
pub(all) struct Loc {
  file : String
  line : Int32
  col : Int32
}

///|
pub fn Loc::unknown() -> Loc {
  { file: "<unknown>", line: 0, col: 0, }
}

///|
pub fn Loc::at(file : String, line : Int32, col : Int32) -> Loc {
  { file, line, col, }
}

///|
/// Render as `file:line:col`, the format used by MSan reports.
pub fn Loc::format(self : Loc) -> String {
  if self.line == 0 {
    self.file
  } else {
    "\{self.file}:\{self.line}:\{self.col}"
  }
}

///|
/// One entry of a captured call stack.
#derive(Eq, Debug)
pub(all) struct Frame {
  func : String
  loc : Loc
}

///|
pub fn Frame::format(self : Frame) -> String {
  "\{self.func} \{self.loc.format()}"
}
