///|
priv struct Config {
  mut mode : String
  mut name : String
  mut source : String
  mut track_origins : Bool
  mut halt_on_error : Bool
  mut detect_leaks : Bool
  mut max_reports : Int32
  mut show_source : Bool
  mut help : Bool
  mut error : String
}

///|
fn Config::new() -> Config {
  {
    mode: "all",
    name: "",
    source: "",
    track_origins: true,
    halt_on_error: true,
    detect_leaks: true,
    max_reports: 16,
    show_source: false,
    help: false,
    error: "",
  }
}

///|
fn Config::options(self : Config) -> @base.Options {
  let opts = @base.Options::default()
  opts.track_origins = self.track_origins
  opts.halt_on_error = self.halt_on_error
  opts.detect_leaks = self.detect_leaks
  opts.max_reports = self.max_reports
  opts
}

///|
const USAGE : String =
  #|msan - a MemorySanitizer-style detector written in pure MoonBit
  #|
  #|Usage:
  #|  msan                        run every bundled example
  #|  msan --list                 list the bundled examples
  #|  msan --demo NAME            run one example and show its report
  #|  msan --source "C code"      compile and run inline C source
  #|
  #|Options:
  #|  --show-source               print the program source before the report
  #|  --no-track-origins          disable origin tracking
  #|  --no-halt-on-error          keep running after the first report
  #|  --no-leaks                  disable leak detection at exit
  #|  --max-reports N             stop after N reports (default 16)
  #|  -h, --help                  show this message
  #|
  #|The C subset supports int/char/long/unsigned/size_t, pointers, arrays,
  #|if/while/do/for, functions, casts, sizeof and the usual operators.
  #|Preprocessor lines are skipped; there is no file I/O, so pass code inline.

///|
fn parse_nat(text : String) -> Int32? {
  let cs = text.to_array()
  if cs.length() == 0 {
    return None
  }
  let mut v = 0
  for c in cs {
    if c < '0' || c > '9' {
      return None
    }
    v = v * 10 + (c.to_int() - 48)
  }
  Some(v)
}

///|
fn parse_args(args : Array[String]) -> Config {
  let cfg = Config::new()
  let mut i = 0
  while i < args.length() {
    let a = args[i]
    match a {
      "--list" | "-l" => cfg.mode = "list"
      "--all" | "-a" => cfg.mode = "all"
      "--demo" | "-d" => {
        cfg.mode = "demo"
        i += 1
        match args.get(i) {
          Some(n) => cfg.name = n
          None => cfg.error = "--demo needs an example name"
        }
      }
      "--source" | "-s" => {
        cfg.mode = "source"
        i += 1
        match args.get(i) {
          Some(s) => cfg.source = s
          None => cfg.error = "--source needs a C program"
        }
      }
      "--show-source" => cfg.show_source = true
      "--no-track-origins" => cfg.track_origins = false
      "--no-halt-on-error" => cfg.halt_on_error = false
      "--no-leaks" => cfg.detect_leaks = false
      "--max-reports" => {
        i += 1
        match args.get(i) {
          Some(n) =>
            match parse_nat(n) {
              Some(v) => cfg.max_reports = v
              None => cfg.error = "--max-reports needs an integer"
            }
          None => cfg.error = "--max-reports needs an integer"
        }
      }
      "--help" | "-h" => cfg.help = true
      _ =>
        // argv[0] and anything else we do not recognise.
        if a != "" && i > 0 {
          cfg.error = "unknown argument '\{a}'"
        }
    }
    i += 1
  }
  cfg
}

///|
/// Print a block verbatim; `println` is the only output primitive available.
fn print_block(text : String) -> Unit {
  if text == "" {
    return
  }
  // Drop exactly one trailing newline so `println` does not add a blank line.
  if text.has_suffix("\n") {
    println(text[:text.length() - 1])
  } else {
    println(text)
  }
}

///|
fn print_source(source : String) -> Unit {
  println("--- source ---")
  let mut line = 1
  for l in source.split("\n") {
    println("\{line}| \{l}")
    line += 1
  }
  println("--------------")
}

///|
fn show(
  title : String,
  source : String,
  file : String,
  cfg : Config,
) -> @driver.Outcome {
  println("")
  println("=== \{title} ===")
  if cfg.show_source {
    print_source(source)
  }
  let outcome = @driver.run(source, file~, options=cfg.options())
  if !outcome.ok {
    println("compile error: \{outcome.compile_error}")
    return outcome
  }
  if outcome.output != "" {
    println("--- program output ---")
    print_block(outcome.output)
  }
  if outcome.report != "" {
    println("--- sanitizer report ---")
    print_block(outcome.report)
  } else {
    println("clean: no diagnostics")
  }
  if outcome.abort_reason != "" {
    println("execution stopped: \{outcome.abort_reason}")
  }
  println(
    "status=\{outcome.status} reports=\{outcome.count} steps=\{outcome.steps} return=\{outcome.value}",
  )
  outcome
}

///|
fn run_all(cfg : Config) -> Unit {
  let examples = @examples.all()
  let summary : Array[String] = []
  let mut defects = 0
  for e in examples {
    let o = show("\{e.name}: \{e.title}", e.source, "\{e.name}.c", cfg)
    println("expected: \{e.expect}")
    let verdict = if o.status == 0 { "clean" } else { "defect" }
    if o.status != 0 {
      defects += 1
    }
    summary.push("  \{e.name}: \{verdict} (\{o.count} report(s))")
  }
  println("")
  println("=== summary ===")
  for line in summary {
    println(line)
  }
  println(
    "\{examples.length()} examples: \{defects} with defects, \{examples.length() - defects} clean",
  )
}

///|
fn main {
  let cfg = parse_args(@env.args())
  if cfg.help {
    println(USAGE)
    return
  }
  if cfg.error != "" {
    println(cfg.error)
    println("")
    println(USAGE)
    @env.exit(2)
  }
  match cfg.mode {
    "list" => {
      println("bundled examples:")
      for e in @examples.all() {
        println("  \{e.name}")
        println("      \{e.title}")
        println("      expect: \{e.expect}")
      }
    }
    "demo" =>
      match @examples.find(cfg.name) {
        Some(e) => {
          let o = show("\{e.name}: \{e.title}", e.source, "\{e.name}.c", cfg)
          println("expected: \{e.expect}")
          @env.exit(o.status)
        }
        None => {
          println("no example named '\{cfg.name}'")
          println("available: \{@examples.names().join(", ")}")
          @env.exit(2)
        }
      }
    "source" =>
      @env.exit(show("inline source", cfg.source, "inline.c", cfg).status)
    _ => run_all(cfg)
  }
}
