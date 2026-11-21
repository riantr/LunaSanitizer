///|
/// Raised when `TSAN_OPTIONS` contains an unknown flag or a malformed value.
pub suberror OptionsError

///|
/// The knobs the sanitizer understands.
///
/// The names and the defaults follow upstream compiler-rt's `TSAN_OPTIONS` so
/// that existing configurations keep working.
pub(all) struct Options {
  mut history_size : Int32
  mut exitcode : Int32
  mut halt_on_error : Bool
  mut abort_on_error : Bool
  mut report_bugs : Bool
  mut report_thread_leaks : Bool
  mut detect_deadlocks : Bool
  mut second_deadlock_stack : Bool
  mut second_race_stack : Bool
  mut verbosity : Int32
  mut log_path : String
  mut suppressions : String
  mut print_suppressions : Bool
  mut force_seq_cst_atomics : Bool
  mut report_atomic_races : Bool
  mut max_threads : Int32
}

///|
/// The default option set.
pub fn Options::default() -> Options {
  {
    history_size: 4,
    exitcode: 66,
    halt_on_error: false,
    abort_on_error: false,
    report_bugs: true,
    report_thread_leaks: true,
    detect_deadlocks: true,
    second_deadlock_stack: true,
    second_race_stack: true,
    verbosity: 0,
    log_path: "",
    suppressions: "",
    print_suppressions: false,
    force_seq_cst_atomics: true,
    report_atomic_races: true,
    max_threads: 64,
  }
}

///|
/// Parse a `key=value:key=value` option string.
///
/// The string is walked character by character because a `StringView` cannot
/// be turned back into a `String` in MoonBit.
pub fn parse_options(text : String) -> Options raise OptionsError {
  let opts = @ref.Ref(Options::default())
  let mut part = ""
  for ch in text.iter() {
    if ch.compare(':') == 0 {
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
    raise OptionsError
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
    "history_size" => opts.val.history_size = as_int(value)
    "exitcode" => opts.val.exitcode = as_int(value)
    "halt_on_error" => opts.val.halt_on_error = as_bool(value)
    "abort_on_error" => opts.val.abort_on_error = as_bool(value)
    "report_bugs" => opts.val.report_bugs = as_bool(value)
    "report_thread_leaks" => opts.val.report_thread_leaks = as_bool(value)
    "detect_deadlocks" => opts.val.detect_deadlocks = as_bool(value)
    "second_deadlock_stack" => opts.val.second_deadlock_stack = as_bool(value)
    "second_race_stack" => opts.val.second_race_stack = as_bool(value)
    "verbosity" => opts.val.verbosity = as_int(value)
    "log_path" => opts.val.log_path = value
    "suppressions" => opts.val.suppressions = value
    "print_suppressions" => opts.val.print_suppressions = as_bool(value)
    "force_seq_cst_atomics" => opts.val.force_seq_cst_atomics = as_bool(value)
    "report_atomic_races" => opts.val.report_atomic_races = as_bool(value)
    "max_threads" => opts.val.max_threads = as_int(value)
    _ => raise OptionsError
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
/// Read the options from the environment, falling back to the defaults.
pub fn Options::from_env() -> Options raise OptionsError {
  match @env.get_env_var("TSAN_OPTIONS") {
    Some(text) => parse_options(text)
    None => Options::default()
  }
}

///|
/// A readable rendering of the option set.
pub fn Options::to_string(self : Options) -> String {
  let mut out = "history_size=\{self.history_size}"
  out = out + " exitcode=\{self.exitcode}"
  out = out + " halt_on_error=\{self.halt_on_error}"
  out = out + " abort_on_error=\{self.abort_on_error}"
  out = out + " report_bugs=\{self.report_bugs}"
  out = out + " report_thread_leaks=\{self.report_thread_leaks}"
  out = out + " detect_deadlocks=\{self.detect_deadlocks}"
  out = out + " second_deadlock_stack=\{self.second_deadlock_stack}"
  out = out + " verbosity=\{self.verbosity}"
  out = out + " force_seq_cst_atomics=\{self.force_seq_cst_atomics}"
  out = out + " report_atomic_races=\{self.report_atomic_races}"
  out = out + " max_threads=\{self.max_threads}"
  if self.log_path != "" {
    out = out + " log_path=\{self.log_path}"
  }
  if self.suppressions != "" {
    out = out + " suppressions=\{self.suppressions}"
  }
  out
}
