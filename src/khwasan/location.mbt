///|
/// Turn a compiler-provided source location into a report frame.
///
/// The compiler fills a `loc~ : SourceLoc` parameter with the location of the
/// call site, so a report can name the MoonBit line that made the offending
/// access or that produced the allocation.
pub fn frame_from_loc(loc : SourceLoc, function : String) -> Frame {
  let text = loc.to_string()
  lexmatch text[:] with longest {
    (re"^.+" as file) +
    re":" +
    (re"[[:digit:]]+" as line) +
    re":" +
    (re"[[:digit:]]+" as column) +
    re"-" +
    re"[[:digit:]]+" +
    re":" +
    re"[[:digit:]]+" +
    re"@" +
    (re"[^:]*$" as origin) =>
      {
        pc: 0L,
        function,
        file: file.to_owned(),
        line: parse_int64(line.to_owned()).to_int(),
        column: parse_int64(column.to_owned()).to_int(),
        origin: origin.to_owned(),
      }
    _ => { pc: 0L, function, file: text, line: 0, column: 0, origin: "", }
  }
}

///|
/// Capture the logical frame stack and add the source location of the caller
/// as its innermost frame.
pub fn Runtime::capture_stack_with_loc(
  self : Runtime,
  loc : SourceLoc,
  function : String,
) -> StackTrace {
  let out = self.capture_stack()
  out.push(frame_from_loc(loc, function))
  out
}
