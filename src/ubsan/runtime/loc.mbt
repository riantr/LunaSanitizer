///|
/// A UBSan source location, rendered as `file:line:column`.
///
/// MoonBit's compiler-provided `SourceLoc` is converted into this shape so that
/// reports match the `test.cc:3:5: runtime error: ...` format emitted by
/// compiler-rt's UBSan runtime.
#derive(Eq)
pub(all) struct Loc {
  file : String
  line : Int32
  column : Int32
  module_name : String
}

///|
pub impl Show for Loc with fn to_string(self : Loc) -> String {
  "\{self.file}:\{self.line}:\{self.column}"
}

///|
pub extend Loc with Show::{to_string, output}

///|
pub extend Loc with Eq::{equal, not_equal}

///|
pub fn Loc::make(file : String, line : Int32, column : Int32) -> Loc {
  Loc::{ file, line, column, module_name: "", }
}

///|
pub fn Loc::unknown() -> Loc {
  Loc::make("<unknown>", 0, 0)
}

///|
/// Convert a compiler-provided call-site location into a UBSan `Loc`.
pub fn Loc::from_source(loc : SourceLoc) -> Loc {
  match Loc::parse_repr(loc.to_string()) {
    Some(l) => l
    None => Loc::unknown()
  }
}

///|
/// Parse MoonBit's `file:sl:sc-el:ec@module` representation.
///
/// Peeling from the right keeps filenames that themselves contain `:` or `-`
/// (Windows drive letters, hyphenated directories) intact.
pub fn Loc::parse_repr(repr : String) -> Loc? {
  let mut body = repr
  let mut module_name = ""
  match rsplit_once(body, "@") {
    Some((b, m)) => {
      body = b
      module_name = m
    }
    None => ()
  }
  let nums : Array[Int32] = []
  for sep in [":", "-", ":", ":"] {
    match rsplit_once(body, sep) {
      None => return None
      Some((b, text)) => {
        match parse_decimal(text) {
          None => return None
          Some(v) => nums.push(v)
        }
        body = b
      }
    }
  }
  Some(Loc::{ file: body, line: nums[3], column: nums[2], module_name, })
}

///|
/// Parse a plain `file:line:column` string, as used by suppression files and
/// the command line driver.
pub fn Loc::parse(text : String) -> Loc? {
  match rsplit_once(text, ":") {
    None => None
    Some((rest, col_text)) =>
      match rsplit_once(rest, ":") {
        None => None
        Some((file, line_text)) =>
          match (parse_decimal(line_text), parse_decimal(col_text)) {
            (Some(line), Some(column)) => Some(Loc::make(file, line, column))
            _ => None
          }
      }
  }
}

///|
/// Apply `-fsanitize-undefined-strip-path-components=N`.
///
/// Positive `n` drops the first `n` path components; negative `n` keeps only
/// the last `n`. Zero leaves the path untouched.
pub fn Loc::strip_path_components(self : Loc, n : Int32) -> Loc {
  if n == 0 {
    return self
  }
  let parts = split_path(self.file)
  let kept : Array[String] = if n > 0 {
    if n >= parts.length() {
      []
    } else {
      parts[n:].to_owned()
    }
  } else {
    let keep = -n
    if keep >= parts.length() {
      parts
    } else {
      parts[parts.length() - keep:].to_owned()
    }
  }
  Loc::{ ..self, file: join_path(kept), }
}

///|
fn split_path(path : String) -> Array[String] {
  let out : Array[String] = []
  let mut cur = ""
  for ch in path {
    if ch == '/' || ch == '\\' {
      if cur.length() > 0 {
        out.push(cur)
      }
      cur = ""
    } else {
      cur = cur + ch.to_string()
    }
  }
  if cur.length() > 0 {
    out.push(cur)
  }
  out
}

///|
fn join_path(parts : Array[String]) -> String {
  let mut out = ""
  for i, p in parts {
    if i > 0 {
      out = out + "/"
    }
    out = out + p
  }
  out
}

///|
fn rsplit_once(s : String, sep : String) -> (String, String)? {
  match s.rev_find(sep) {
    None => None
    Some(i) => Some((s[:i].to_owned(), s[i + sep.length():].to_owned()))
  }
}

///|
fn parse_decimal(text : String) -> Int32? {
  if text.is_empty() {
    return None
  }
  let mut value = 0
  for ch in text {
    if ch < '0' || ch > '9' {
      return None
    }
    value = value * 10 + (ch.to_int() - '0'.to_int())
  }
  Some(value)
}
