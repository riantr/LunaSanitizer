///|
fn usage() -> Unit {
  let lines = [
    "ubsan - UndefinedBehaviorSanitizer core in pure MoonBit", "", "Usage:", "  moon run src/ubsan/cmd/ubsan --target wasm -- [<target>] [options]",
    "", "  <target>  a registry coordinate (author/module[@version]) or a path",
    "            to a MoonBit module. Without a target the built-in demos run.",
    "            With a target the source is audited for the constructs a", "            C-style undefined-behaviour check would inspect (/ % << >>).",
    "            This is static evidence only: MoonBit has no UBSan", "            instrumentation pass and MSVC has no UBSan runtime. The",
    "            dynamic memory-safety evidence is", "            `moon run . --target native -- --memcheck <target>`.",
    "", "Options (demo mode):", "  --checks=<spec>   comma-separated checks/groups (default: undefined)",
    "                    e.g. all, integer, null,alignment, implicit-conversion",
    "  --only=<substr>   run only demos whose name contains <substr>", "  --halt            set halt_on_error=1 (stop at the first report)",
    "  --list-checks     print every fine-grained check and exit", "  --help            show this message",
    "", "Options (target mode):", "  --out <dir>       also write the report to <dir> as",
    "                    LunaSanitizer-<version>_static-audit_<target>.txt", "",
    "Environment:", "  UBSAN_OPTIONS     halt_on_error, print_stacktrace, print_summary,",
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
  let mut index = 1
  while index < args.length() {
    let arg = args[index]
    if arg == name && index + 1 < args.length() {
      return Some(args[index + 1])
    }
    if arg.has_prefix(prefix) {
      return Some(arg[prefix.length():].to_owned())
    }
    index = index + 1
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
/// The first argument that is not a flag, skipping argv[0] and the values
/// of the options that take one (`--checks`, `--only`, `--out`).
fn target_argument(args : Array[String]) -> String {
  let mut index = 1
  while index < args.length() {
    let argument = args[index]
    if argument == "--only" || argument == "--checks" || argument == "--out" {
      index = index + 2
      continue
    }
    if !argument.has_prefix("-") {
      return argument
    }
    index = index + 1
  }
  ""
}

///|
/// The `--out` directory, or "" when the option was not given. A bare
/// `--out` with no value is a hard error, not a silent print-only run.
fn out_argument(args : Array[String]) -> String {
  match flag_value(args, "--out") {
    Some(value) =>
      if value == "" || value.has_prefix("--") {
        println("ERROR\t--out requires a directory")
        @env.exit(2)
        ""
      } else {
        value
      }
    None =>
      if has_flag(args, "--out") {
        println("ERROR\t--out requires a directory")
        @env.exit(2)
        ""
      } else {
        ""
      }
  }
}

///|
/// Audit a target module for the arithmetic constructs a C-style
/// undefined-behaviour check would inspect. Static evidence only: no
/// instrumentation is applied and no runtime report is produced.
///
/// | When `out` is not empty the report is also written to
/// | `out/LunaSanitizer-<version>_static-audit_<target>.txt`; 5 means that
/// | file could not be written.
async fn run_target_audit(target : String, out : String) -> Int32 {
  let source = match @memcheck.resolve(target) {
    Some(directory) => directory
    None => {
      println("ERROR\tcannot locate source for target: \{target}")
      return 2
    }
  }
  let packages = @memcheck.find_packages(source)
  if packages.is_empty() {
    println(
      "ERROR\tno MoonBit package (moon.pkg) found in \{@memcheck.normalize_root(source)}",
    )
    return 2
  }
  let report = @memcheck.audit_project(source)
  let lines : Array[String] = [
    @memcheck.tool_banner(),
    "TARGET\t\{target}",
    "SOURCE\t\{report.source}",
    "MODE\tstatic-audit",
    "EVIDENCE\tstatic evidence only: MoonBit has no undefined-behaviour instrumentation pass and MSVC has no UBSan runtime, so this lists the division, modulo and shift constructs a C-style UBSan check would inspect; it reports candidates, not runtime reports",
    "FILES\t\{report.files} (parsed=\{report.parsed}, incomplete=\{report.incomplete()})",
  ]
  let kinds = @memcheck.check_kinds()
  let found = @memcheck.candidates_of(report.candidates, kinds)
  for line in @memcheck.candidate_lines(report.candidates, kinds) {
    lines.push(line)
  }
  lines.push("CANDIDATES\t\{found.length()}")
  let verdict = if found.length() > 0 {
    if report.incomplete() > 0 {
      lines.push(
        "SUMMARY\t\{found.length()} candidate(s); \{report.incomplete()} file(s) could not be audited in full",
      )
    } else {
      lines.push("SUMMARY\t\{found.length()} candidate(s)")
    }
    1
  } else if report.incomplete() > 0 {
    lines.push(
      "SUMMARY\tincomplete: no candidate in \{report.parsed} file(s); \{report.incomplete()} file(s) could not be audited in full",
    )
    3
  } else {
    lines.push(
      "SUMMARY\tclean: no division, modulo or shift candidate in \{report.parsed} file(s)",
    )
    0
  }
  let text = lines.join("\n")
  let result_code = @memcheck.emit_result(text, out, "static-audit", target)
  if result_code != 0 {
    return result_code
  }
  verdict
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
  let target = target_argument(args)
  let out = out_argument(args)
  if target != "" {
    @env.exit(run_target_audit(target, out))
  }
  if out != "" {
    println("ERROR\t--out requires a target")
    @env.exit(2)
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
