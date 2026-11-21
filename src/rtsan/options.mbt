///|
/// Raised when `RTSAN_OPTIONS` contains a malformed value.
pub suberror OptionsError

///|
/// The knobs the sanitizer understands.
///
/// The names and the defaults follow upstream compiler-rt's `RTSAN_OPTIONS`
/// so that existing configurations keep working.
pub(all) struct Options {
  /// Exit after the first reported error.
  mut halt_on_error : Bool
  /// Report every unique error only once.
  mut suppress_equal_stacks : Bool
  /// Print the number of errors when the program finishes.
  mut print_stats_on_exit : Bool
  /// Colorize the reports: `always`, `never` or `auto`.
  mut color : String
  /// Use the fast frame pointer based unwinder on a fatal error.
  mut fast_unwind_on_fatal : Bool
  /// Abort instead of exiting after a report.
  mut abort_on_error : Bool
  /// Turn the addresses of a native stack trace into names.
  mut symbolize : Bool
  /// The file the suppressions are read from.
  mut suppressions : String
  /// Check at startup that the interceptors are in place.
  mut verify_interceptors : Bool
  /// How much the sanitizer talks about itself.
  mut verbosity : Int32
  /// The exit code the program uses when a violation was found.
  mut exitcode : Int32
  /// The file the reports are written to; empty means standard output.
  mut log_path : String
  /// Print the suppressions that were used.
  mut print_suppressions : Bool
  /// Write the reports to the system log.
  mut log_to_syslog : Bool
  /// The number of flags the sanitizer did not understand.
  mut unknown_flags : Int32
}

///|
/// The default option set.
///
/// The defaults are the ones upstream compiler-rt uses for RealtimeSanitizer.
pub fn Options::default() -> Options {
  {
    halt_on_error: true,
    suppress_equal_stacks: true,
    print_stats_on_exit: false,
    color: "auto",
    fast_unwind_on_fatal: false,
    abort_on_error: false,
    symbolize: true,
    suppressions: "",
    verify_interceptors: true,
    verbosity: 0,
    exitcode: 1,
    log_path: "",
    print_suppressions: false,
    log_to_syslog: false,
    unknown_flags: 0,
  }
}

///|
/// Parse a `key=value:key=value` option string.
///
/// Unknown flags are ignored, exactly like upstream does; they are counted
/// so that the sanitizer can warn about them. A known flag with a malformed
/// value raises `OptionsError`.
pub fn parse_options(text : String) -> Options raise OptionsError {
  let opts = @ref.Ref(Options::default())
  let mut part = ""
  let mut quoted = false
  for ch in text.iter() {
    if ch.compare('"') == 0 {
      // A value may be quoted; the quotes keep a path with a colon in it
      // from being split into two options.
      quoted = !quoted
    } else if ch.compare(':') == 0 && !quoted {
      apply_part(opts, part)
      part = ""
    } else {
      part = part + ch.to_string()
    }
  }
  apply_part(opts, part)
  opts.val
}

///|
/// Apply one `key=value` pair.
fn apply_part(
  opts : @ref.Ref[Options],
  part : String,
) -> Unit raise OptionsError {
  if part.is_empty() {
    return
  }
  let mut key = ""
  let mut value = ""
  let mut seen = false
  for ch in part.iter() {
    if ch.compare('=') == 0 && !seen {
      seen = true
    } else if seen {
      value = value + ch.to_string()
    } else {
      key = key + ch.to_string()
    }
  }
  if !seen {
    opts.val.unknown_flags = opts.val.unknown_flags + 1
    return
  }
  apply_option(opts, trim_str(key), trim_str(value))
}

///|
/// Apply a single `key=value` pair to an option set.
pub fn apply_option(
  opts : @ref.Ref[Options],
  key : String,
  value : String,
) -> Unit raise OptionsError {
  match key {
    "halt_on_error" => opts.val.halt_on_error = as_bool(value)
    "suppress_equal_stacks" => opts.val.suppress_equal_stacks = as_bool(value)
    "print_stats_on_exit" => opts.val.print_stats_on_exit = as_bool(value)
    "color" => opts.val.color = as_color(value)
    "fast_unwind_on_fatal" => opts.val.fast_unwind_on_fatal = as_bool(value)
    "abort_on_error" => opts.val.abort_on_error = as_bool(value)
    "symbolize" => opts.val.symbolize = as_bool(value)
    "suppressions" => opts.val.suppressions = value
    "verify_interceptors" => opts.val.verify_interceptors = as_bool(value)
    "verbosity" => opts.val.verbosity = as_int(value)
    "exitcode" => opts.val.exitcode = as_int(value)
    "log_path" => opts.val.log_path = value
    "print_suppressions" => opts.val.print_suppressions = as_bool(value)
    "log_to_syslog" => opts.val.log_to_syslog = as_bool(value)
    _ => opts.val.unknown_flags = opts.val.unknown_flags + 1
  }
}

///|
/// Read an integer option value.
fn as_int(value : String) -> Int32 raise OptionsError {
  let text = trim_str(value)
  let mut digits = ""
  let mut negative = false
  for ch in text.iter() {
    if ch.is_ascii_digit() {
      digits = digits + ch.to_string()
    } else if ch.compare('-') == 0 && digits.is_empty() && !negative {
      negative = true
    } else {
      raise OptionsError
    }
  }
  if digits.is_empty() {
    raise OptionsError
  }
  let mut acc = 0L
  for ch in digits.iter() {
    acc = acc * 10L + (ch.to_int() - 48).to_int64()
  }
  if negative {
    acc = -acc
  }
  if acc > 2147483647L || acc < -2147483648L {
    raise OptionsError
  }
  acc.to_int()
}

///|
/// Remove the white space around a string.
fn trim_str(s : String) -> String {
  let chars = []
  for ch in s.iter() {
    chars.push(ch)
  }
  let mut i = 0
  while i < chars.length() && chars[i].is_whitespace() {
    i = i + 1
  }
  let mut j = chars.length() - 1
  while j >= i && chars[j].is_whitespace() {
    j = j - 1
  }
  let out = []
  while i <= j {
    out.push(chars[i])
    i = i + 1
  }
  String::from_array(out[:])
}

///|
/// Read a boolean option value. Upstream accepts `1`/`0` as well as
/// `true`/`false`.
fn as_bool(value : String) -> Bool raise OptionsError {
  match value {
    "1" | "true" | "TRUE" | "True" => true
    "0" | "false" | "FALSE" | "False" => false
    _ => raise OptionsError
  }
}

///|
/// Read the color option; upstream accepts `always`, `never` and `auto`.
fn as_color(value : String) -> String raise OptionsError {
  match value {
    "always" | "never" | "auto" => value
    _ => raise OptionsError
  }
}

///|
/// Read the options from the environment, falling back to the defaults.
pub fn Options::from_env() -> Options raise OptionsError {
  match @env.get_env_var("RTSAN_OPTIONS") {
    Some(text) => parse_options(text)
    None => Options::default()
  }
}

///|
/// A readable rendering of the option set.
pub fn Options::to_string(self : Options) -> String {
  let mut out = "halt_on_error=\{self.halt_on_error}"
  out = out + " suppress_equal_stacks=\{self.suppress_equal_stacks}"
  out = out + " print_stats_on_exit=\{self.print_stats_on_exit}"
  out = out + " color=\{self.color}"
  out = out + " fast_unwind_on_fatal=\{self.fast_unwind_on_fatal}"
  out = out + " abort_on_error=\{self.abort_on_error}"
  out = out + " symbolize=\{self.symbolize}"
  out = out + " verify_interceptors=\{self.verify_interceptors}"
  out = out + " verbosity=\{self.verbosity}"
  out = out + " exitcode=\{self.exitcode}"
  out = out + " print_suppressions=\{self.print_suppressions}"
  out = out + " log_to_syslog=\{self.log_to_syslog}"
  if self.log_path != "" {
    out = out + " log_path=\{self.log_path}"
  }
  if self.suppressions != "" {
    out = out + " suppressions=\{self.suppressions}"
  }
  out
}
