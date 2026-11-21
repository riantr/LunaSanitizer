///|
/// One line of a UBSan suppression file: `check-name:pattern`.
#derive(Eq)
pub(all) struct Suppression {
  check : String
  pattern : String
}

///|
pub extend Suppression with Eq::{equal, not_equal}

///|
/// Runtime configuration, mirroring the flags accepted by `UBSAN_OPTIONS`.
pub(all) struct Options {
  mut halt_on_error : Bool
  mut print_stacktrace : Bool
  mut print_summary : Bool
  mut report_error_type : Bool
  mut silence_unsigned_overflow : Bool
  /// Accepted for flag compatibility: frames already carry function names and
  /// source locations, and MoonBit exposes no external symbolizer to invoke.
  mut symbolize : Bool
  mut dedup : Bool
  mut log_path : String?
  mut suppressions_path : String?
  mut strip_path_components : Int32
  mut suppressions : Array[Suppression]
  /// Checks compiled with `-fno-sanitize-recover=`: report once, then exit.
  mut no_recover : CheckSet
  /// Checks compiled with `-fsanitize-trap=`: trap without a verbose report.
  mut trap : CheckSet
  /// `-fsanitize-undefined-ignore-overflow-pattern=` idioms. Stored for flag
  /// compatibility only: clang recognises these by matching the surrounding
  /// `if (a + b < a)` IR, which a runtime never sees. Use suppressions instead.
  mut ignore_overflow_patterns : Array[String]
  mut unknown_flags : Array[String]
}

///|
pub fn Options::default() -> Options {
  Options::{
    halt_on_error: false,
    print_stacktrace: false,
    print_summary: true,
    report_error_type: false,
    silence_unsigned_overflow: false,
    symbolize: true,
    dedup: true,
    log_path: None,
    suppressions_path: None,
    strip_path_components: 0,
    suppressions: [],
    no_recover: CheckSet::empty(),
    trap: CheckSet::empty(),
    ignore_overflow_patterns: [],
    unknown_flags: [],
  }
}

///|
/// Parse a `UBSAN_OPTIONS` string: colon separated `key=value` pairs.
///
/// Unrecognised keys are collected rather than rejected, matching
/// compiler-rt's "unknown flag" warning behaviour.
pub fn Options::parse(spec : String) -> Options {
  let opts = Options::default()
  for token in spec.split(":") {
    let text = token.trim().to_owned()
    if text.is_empty() {
      continue
    }
    let (key, value) = match text.split_once("=") {
      Some((k, v)) => (k.trim().to_owned(), v.trim().to_owned())
      None => (text, "")
    }
    match key {
      "halt_on_error" => opts.halt_on_error = parse_bool(value)
      "print_stacktrace" => opts.print_stacktrace = parse_bool(value)
      "print_summary" => opts.print_summary = parse_bool(value)
      "report_error_type" => opts.report_error_type = parse_bool(value)
      "silence_unsigned_overflow" =>
        opts.silence_unsigned_overflow = parse_bool(value)
      "symbolize" => opts.symbolize = parse_bool(value)
      "dedup" => opts.dedup = parse_bool(value)
      "log_path" =>
        opts.log_path = if value.is_empty() { None } else { Some(value) }
      "suppressions" =>
        opts.suppressions_path = if value.is_empty() {
          None
        } else {
          Some(value)
        }
      "strip_path_components" =>
        opts.strip_path_components = match parse_int(value) {
          Some(n) => n
          None => 0
        }
      "ignore_overflow_pattern" => {
        let patterns : Array[String] = []
        for item in value.split(",") {
          let trimmed = item.trim().to_owned()
          if !trimmed.is_empty() {
            patterns.push(trimmed)
          }
        }
        opts.ignore_overflow_patterns = patterns
      }
      _ => opts.unknown_flags.push(key)
    }
  }
  opts
}

///|
fn parse_bool(text : String) -> Bool {
  match text.to_lower() {
    "1" | "true" | "yes" | "on" => true
    _ => false
  }
}

///|
fn parse_int(text : String) -> Int32? {
  let (negative, digits) = if text.has_prefix("-") {
    (true, text[1:].to_owned())
  } else {
    (false, text)
  }
  if digits.is_empty() {
    return None
  }
  let mut value = 0
  for ch in digits {
    if ch < '0' || ch > '9' {
      return None
    }
    value = value * 10 + (ch.to_int() - '0'.to_int())
  }
  Some(if negative { -value } else { value })
}

///|
/// Parse the contents of a suppression file. Blank lines and `#` comments are
/// ignored; each remaining line is `check-name:pattern`.
pub fn Options::add_suppressions(self : Options, text : String) -> Unit {
  for line in text.split("\n") {
    let trimmed = line.trim().to_owned()
    if trimmed.is_empty() || trimmed.has_prefix("#") {
      continue
    }
    match trimmed.split_once(":") {
      Some((check, pattern)) =>
        self.suppressions.push(Suppression::{
          check: check.trim().to_owned(),
          pattern: pattern.trim().to_owned(),
        })
      None => self.unknown_flags.push(trimmed)
    }
  }
}

///|
/// Does any suppression match this check at this location / function?
pub fn Options::is_suppressed(
  self : Options,
  kind : CheckKind,
  loc : Loc,
  function : String,
) -> Bool {
  for sup in self.suppressions {
    if sup.check != kind.name() {
      continue
    }
    if glob_match(sup.pattern, loc.file) || glob_match(sup.pattern, function) {
      return true
    }
  }
  false
}

///|
/// Substring match, or `*`-wildcard match when the pattern contains a `*`.
pub fn glob_match(pattern : String, text : String) -> Bool {
  if !pattern.contains_char('*') {
    return text.contains(pattern)
  }
  let parts : Array[String] = []
  for part in pattern.split("*") {
    parts.push(part.to_owned())
  }
  let mut pos = 0
  for i, part in parts {
    if part.is_empty() {
      continue
    }
    if i == 0 {
      if !text.has_prefix(part) {
        return false
      }
      pos = part.length()
    } else if i == parts.length() - 1 {
      if !text[pos:].to_owned().has_suffix(part) {
        return false
      }
      pos = text.length()
    } else {
      match text[pos:].to_owned().find(part) {
        None => return false
        Some(idx) => pos = pos + idx + part.length()
      }
    }
  }
  true
}
