///|
fn usage() -> Unit {
  let lines = [
    "ubsan - UndefinedBehaviorSanitizer core in pure MoonBit", "", "Usage: moon run cmd/ubsan --target wasm -- [options]",
    "", "Options:", "  --checks=<spec>   comma-separated checks/groups (default: undefined)",
    "                    e.g. all, integer, null,alignment, implicit-conversion",
    "  --only=<substr>   run only demos whose name contains <substr>", "  --halt            set halt_on_error=1 (stop at the first report)",
    "  --list-checks     print every fine-grained check and exit", "  --help            show this message",
    "", "Environment:", "  UBSAN_OPTIONS     halt_on_error, print_stacktrace, print_summary,",
    "                    report_error_type, silence_unsigned_overflow,", "                    symbolize, dedup, log_path, suppressions,",
    "                    strip_path_components, ignore_overflow_pattern", "", "Examples:",
    "  UBSAN_OPTIONS=print_stacktrace=1:report_error_type=1 \\", "    moon run cmd/ubsan --target wasm",
    "  moon run cmd/ubsan --target wasm -- --checks=all", "  UBSAN_OPTIONS=log_path=ubsan.log \\",
    "    moon run cmd/ubsan --target wasm -- --checks=all",
  ]
  for line in lines {
    println(line)
  }
}

///|
fn list_checks() -> Unit {
  println("Fine-grained checks (-fsanitize= spellings):")
  for kind in @u.CheckKind::all() {
    println("  \{kind.name()}")
  }
  println("")
  println("Groups: undefined, integer, implicit-integer-conversion,")
  println("        implicit-conversion, implicit-integer-truncation,")
  println("        implicit-integer-arithmetic-value-change, nullability,")
  println("        shift, bounds, default-ub, all")
}

///|
fn flag_value(args : Array[String], name : String) -> String? {
  let prefix = name + "="
  for arg in args {
    if arg.has_prefix(prefix) {
      return Some(arg[prefix.length():].to_owned())
    }
  }
  None
}

///|
fn has_flag(args : Array[String], name : String) -> Bool {
  for arg in args {
    if arg == name {
      return true
    }
  }
  false
}

///|
fn run_demos(rt : @u.Runtime, space : @u.AddressSpace, only : String?) -> Unit {
  for demo in all_demos() {
    match only {
      Some(filter) => if !demo.name.contains(filter) { continue }
      None => ()
    }
    if rt.is_halted() {
      break
    }
    (demo.run)(rt, space)
  }
}

///|
fn print_totals(rt : @u.Runtime) -> Unit {
  println("")
  println("Reports by check:")
  let mut total = 0
  for kind in @u.CheckKind::all() {
    let n = rt.count_of(kind)
    if n > 0 {
      println("  \{kind.name()}: \{n}")
      total = total + n
    }
  }
  println("  total: \{total}")
  if rt.options.unknown_flags.length() > 0 {
    let mut joined = ""
    for flag in rt.options.unknown_flags {
      if joined.length() > 0 {
        joined = joined + ", "
      }
      joined = joined + flag
    }
    println("Unrecognized UBSAN_OPTIONS flags: " + joined)
  }
}

///|
async fn main {
  let args = @env.args()
  if has_flag(args, "--help") || has_flag(args, "-h") {
    usage()
    return
  }
  if has_flag(args, "--list-checks") {
    list_checks()
    return
  }
  let env_rt = @u.Runtime::from_env()
  let options = env_rt.options
  let checks = match flag_value(args, "--checks") {
    Some(spec) => @u.CheckSet::parse(spec)
    None => env_rt.checks
  }
  if has_flag(args, "--halt") {
    options.halt_on_error = true
  }
  let rt = @u.Runtime::new(options, checks)
  match rt.options.suppressions_path {
    Some(path) => {
      let text = @fs.read_text(path)
      rt.options.add_suppressions(text)
    }
    None => ()
  }
  let space = @u.AddressSpace::new()
  let only = flag_value(args, "--only")
  match rt.options.log_path {
    Some(path) => {
      rt.set_sink(@u.Sink::Memory([]))
      run_demos(rt, space, only)
      let mut text = ""
      for line in rt.captured_lines() {
        text = text + line + "\n"
      }
      @fs.write_text(path, text)
      eprintln("UBSan: \{rt.error_count()} report(s) written to \{path}")
    }
    None => {
      run_demos(rt, space, only)
      if rt.options.print_summary {
        print_totals(rt)
      }
    }
  }
}
