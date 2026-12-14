///|
using @taint {type Policy}

///|
/// | The options of the command line interface.
pub(all) struct Options {
  mut path : String
  mut config : String?
  mut as_json : Bool
  mut help : Bool
}

///|
/// | Parses the command line arguments.
pub fn parse_options(args : Array[String]) -> Options {
  let options = { path: ".", config: None, as_json: false, help: false, }
  let mut index = 0
  while index < args.length() {
    let argument = args[index]
    if argument == "--json" {
      options.as_json = true
    } else if argument == "--help" || argument == "-h" {
      options.help = true
    } else if argument == "--config" {
      index = index + 1
      if index < args.length() {
        options.config = Some(args[index])
      }
    } else if !argument.has_prefix("--") {
      options.path = argument
    }
    index = index + 1
  }
  options
}

///|
/// | The usage message of the tool.
pub fn usage() -> String {
  let builder = StringBuilder()
  builder.write_string("DataFlowSanitizer - taint analysis for MoonBit\n\n")
  builder.write_string("Usage: dfs analyze [path] [options]\n\n")
  builder.write_string("Options:\n")
  builder.write_string(
    "  --config <file>  read the taint policy from a JSON file\n",
  )
  builder.write_string("  --json           print the findings as JSON\n")
  builder.write_string("  -h, --help       print this message\n")
  builder.to_string()
}

///|
/// | Loads the policy, falling back to the default one.
fn load_policy(config : String?) -> Policy {
  match config {
    None => Policy::default_policy()
    Some(path) => {
      let content = match
        (Some(@fs.read_file_to_string(path)) catch { _ => None }) {
        Some(c) => c
        None => {
          println("cannot read the policy file \{path}")
          @sys.exit(2)
          ""
        }
      }
      match
        (Some(Policy::from_json(content)) catch {
          error => {
            println("invalid policy \{path}: \{describe_error(error)}")
            @sys.exit(2)
            None
          }
        }) {
        Some(policy) => policy
        None => Policy::default_policy()
      }
    }
  }
}

///|
/// | A human readable description of a configuration error.
fn describe_error(error : Error) -> String {
  match error {
    @taint.ConfigError::InvalidJson(message) => message
    @taint.ConfigError::InvalidShape(message) => message
    _ => "unknown error"
  }
}

///|
/// | The arguments of the program, without the name of the program.
pub fn program_arguments() -> Array[String] {
  let all = @env.args()
  if all.is_empty() {
    all
  } else {
    all[1:].to_owned()
  }
}

///|
/// | Runs the tool and returns the exit code.
///
/// | 0 means the target is clean, 1 means the scan found something and 3
/// | means the scan found nothing but could not read every file -- a project
/// | whose files failed to parse has not been shown to be free of taint
/// | flows, so it must not be reported as clean.
pub fn run() -> Int32 {
  let options = parse_options(program_arguments())
  if options.help {
    println(usage())
    return 0
  }
  let policy = load_policy(options.config)
  let project = @project.load(options.path)
  for error in project.errors {
    println("PARSE_ERROR\t\{error}")
  }
  println("SCANNED\t\{project.total()} file(s)")
  println("PARSED\t\{project.parsed()} file(s)")
  println("PARSE_ERRORS\t\{project.errors.length()}")
  let findings = @analysis.analyze(project.units, policy)
  let incomplete = project.incomplete()
  if options.as_json {
    println(@report.format_json(findings))
  } else if findings.is_empty() {
    if incomplete == 0 {
      println("no taint flow reaches a sink")
    } else {
      println(
        "no taint flow reaches a sink in the \{project.parsed()} file(s) that could be read in full",
      )
    }
  } else {
    println(@report.format_findings(findings))
  }
  println("FINDINGS\t\{findings.length()}")
  println("ORIGINS\t\{@report.count_origins(findings)}")
  if findings.is_empty() {
    if incomplete == 0 {
      println("SUMMARY\tclean: no taint flow reaches a sink")
      0
    } else {
      println(
        "SUMMARY\tincomplete: \{incomplete} file(s) could not be read in full; no taint flow reaches a sink in the rest",
      )
      3
    }
  } else {
    if incomplete == 0 {
      println("SUMMARY\t\{findings.length()} finding(s)")
    } else {
      println(
        "SUMMARY\t\{findings.length()} finding(s); \{incomplete} file(s) could not be read in full",
      )
    }
    1
  }
}
