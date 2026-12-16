///|
/// | The options the driver was invoked with.
pub(all) struct Options {
  mut target : String
  mut config : String?
  mut as_json : Bool
  mut list : Bool
  mut help : Bool
  /// | Run the target's own tests under the native AddressSanitizer instead
  /// | of the taint scan.
  mut memcheck : Bool
  /// | With `memcheck`: add the leak-surface evidence (the native leak check
  /// | is unavailable on Windows: MSVC ASan rejects `detect_leaks=1`).
  mut leaks : Bool
  /// | With `memcheck`: run only packages equal to or ending in this string.
  mut only : String
}

///|
/// | The usage message of the driver.
pub fn usage() -> String {
  let lines = [
    "riantr/LunaSanitizer -- the MoonBit sanitizer family", "", "Usage:", "  moonx riantr/LunaSanitizer@latest <target> [options]",
    "  moon run . --target native -- <target> --memcheck [options]", "", "  <target>  a registry coordinate (author/module[@version]) or a path",
    "", "Options:", "  --config <file>  read the taint policy from a JSON file",
    "  --json           print the findings as JSON", "  --memcheck       run the target's own tests under the native",
    "                   AddressSanitizer instead of the taint scan (dynamic", "                   memory-safety evidence)",
    "  --leaks          with --memcheck: add the leak-surface evidence and", "                   count ERROR: LeakSanitizer reports (no dynamic leak",
    "                   check on Windows: MSVC ASan rejects detect_leaks=1)", "  --only <substr>  with --memcheck: run only packages equal to or ending",
    "                   in <substr>", "  --list           list the sanitizers in this module and exit",
    "  -h, --help       show this message", "", "Examples:", "  moonx riantr/LunaSanitizer@latest riantr/moonbit_doubleML@latest",
    "  moonx riantr/LunaSanitizer@latest ./my-project --json", "  moon run . --target native -- --memcheck ./my-project",
    "  moon run . --target native -- --memcheck ./my-project --leaks --only src/util",
  ]
  let builder = StringBuilder()
  let mut first = true
  for line in lines {
    if !first {
      builder.write_string("\n")
    }
    first = false
    builder.write_string(line)
  }
  builder.to_string()
}

///|
/// | Parse the command line arguments.
///
/// | `args` is the whole argv, program name included, exactly as
/// | `moonbitlang/core/env.args()` returns it.
pub fn parse_options(args : Array[String]) -> Options {
  let options = {
    target: "",
    config: None,
    as_json: false,
    list: false,
    help: false,
    memcheck: false,
    leaks: false,
    only: "",
  }
  let mut index = 1
  while index < args.length() {
    let argument = args[index]
    if argument == "--json" {
      options.as_json = true
    } else if argument == "--list" {
      options.list = true
    } else if argument == "--help" || argument == "-h" {
      options.help = true
    } else if argument == "--memcheck" {
      options.memcheck = true
    } else if argument == "--leaks" {
      options.leaks = true
    } else if argument == "--config" {
      index = index + 1
      if index < args.length() {
        options.config = Some(args[index])
      }
    } else if argument == "--only" {
      index = index + 1
      if index < args.length() {
        options.only = args[index]
      }
    } else if argument.has_prefix("--only=") {
      options.only = argument[7:].to_owned()
    } else if !argument.has_prefix("-") && options.target == "" {
      options.target = argument
    }
    index = index + 1
  }
  options
}

///|
/// | Run the driver and return the exit code.
///
/// | 0 means the target is clean (or the driver only printed help), 1 means
/// | the scan found something (or the native run had a report or a failed
/// | test), 2 means the target could not be located and 3 means the scan was
/// | clean but could not read every file (or the native run was incomplete).
/// | The `--memcheck` mode also returns 4 when the run could not be
/// | established (no MSVC AddressSanitizer toolchain or the negative control
/// | did not trigger).
pub async fn run(args : Array[String]) -> Int32 {
  let options = parse_options(args)
  if options.help {
    println(usage())
    return 0
  }
  if options.list {
    print_family()
    return 0
  }
  if options.target == "" {
    println(usage())
    print_family()
    return 0
  }
  let target = options.target
  let directory = match @memcheck.resolve(target) {
    Some(found) => found
    None => {
      println("ERROR\tcannot locate source for target: \{target}")
      return 2
    }
  }
  if options.memcheck {
    let run = @memcheck.run_native_asan(
      target,
      directory,
      options.leaks,
      options.only,
    )
    let evidence = @memcheck.native_evidence_lines(run.source, options.leaks)
    @memcheck.print_native_run(run, evidence)
    return run.exit_code
  }
  let policy = load_policy(options.config)
  scan(target, directory, policy, options.as_json)
}
