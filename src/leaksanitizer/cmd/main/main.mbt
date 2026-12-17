///|
/// The built-in demo: one allocation that is never released, one that is
/// released in time, and one watched MoonBit value that is dropped before
/// the exit.
fn run_demo() -> Unit {
  // A native allocation that is never released: the leak detector reports it
  // when the process exits.
  let leaked = @leaksanitizer.malloc(64)
  println("leaked block at: " + @leaksanitizer.address_of(leaked).to_string())

  // A native allocation that is released in time: the detector stays quiet.
  let temporary = @leaksanitizer.malloc(32)
  @leaksanitizer.free(temporary)

  // A watched MoonBit value that is dropped before the exit: no leak.
  {
    let watched = @leaksanitizer.track([1, 2, 3])
    println(
      "watched value has " + watched.value().length().to_string() + " items",
    )
  }

  println("live allocations: " + @leaksanitizer.live_count().to_string())
}

///|
fn usage() -> Unit {
  let lines = [
    "leaksanitizer - leak detection runtime and native leak-check runner", "", "Usage:",
    "  moon run src/leaksanitizer/cmd/main --target native -- [<target>] [options]",
    "", "  <target>  a registry coordinate (author/module[@version]) or a path",
    "            to a MoonBit module. Without a target the built-in demo runs.",
    "", "Options:", "  --leaks          kept for symmetry (a target always reports the",
    "                   leak surface and counts engine leak reports)", "  --only <substr>  run only packages equal to or ending in <substr>",
    "  --out <dir>      also write the report to <dir> as", "                   LunaSanitizer-<version>_<mode>_<target>.txt",
    "  -h, --help       show this message", "", "With a target, every package of the target module is run under the native",
    "AddressSanitizer of MSVC (CL=/fsanitize=address), package by package, after",
    "a negative control that must report heap-buffer-overflow. The MSVC", "AddressSanitizer on Windows has no LeakSanitizer (detect_leaks=1 is rejected",
    "at startup), so the report does not claim a dynamic leak check: it gives", "the AddressSanitizer result, the static allocation/release surface of the",
    "target, and counts an ERROR: LeakSanitizer report (exit 23) printed by the",
    "leaksanitizer engine when the target's tests use that API. A package", "without tests is reported as no-tests and makes the run incomplete, never",
    "clean.", "", "Exit codes: 0 clean, 1 findings or failed tests, 2 target is not a",
    "runnable module, 3 incomplete (no tests or a package did not finish),", "4 the run could not be established, 5 the result file could not be written.",
  ]
  for line in lines {
    println(line)
  }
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
/// The value of `--name <value>` or `--name=<value>`, skipping argv[0].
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
/// The first argument that is neither a flag nor the value of `--only` or
/// `--out`.
fn target_argument(args : Array[String]) -> String {
  let mut index = 1
  while index < args.length() {
    let argument = args[index]
    if argument == "--only" || argument == "--out" {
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
async fn run_native_target(
  target : String,
  only : String,
  out : String,
) -> Int32 {
  let source = match @memcheck.resolve(target) {
    Some(directory) => directory
    None => {
      println("ERROR\tcannot locate source for target: \{target}")
      return 2
    }
  }
  let run = @memcheck.run_native_asan(target, source, true, only)
  let evidence = @memcheck.native_evidence_lines(run.source, true)
  let text = @memcheck.native_run_text(run, evidence)
  let mode = @memcheck.result_mode(run.mode, only)
  let result_code = @memcheck.emit_result(text, out, mode, target)
  if result_code != 0 {
    return result_code
  }
  run.exit_code
}

///|
async fn main {
  let args = @env.args()
  if has_flag(args, "--help") || has_flag(args, "-h") {
    usage()
    return
  }
  let target = target_argument(args)
  let out = out_argument(args)
  if target == "" {
    if out != "" {
      println("ERROR\t--out requires a target")
      @env.exit(2)
    }
    run_demo()
    return
  }
  let only = match flag_value(args, "--only") {
    Some(value) => value
    None => ""
  }
  @env.exit(run_native_target(target, only, out))
}
