///|
using @taint {type Policy}

///|
/// | Run the family's static analysis over a directory and print the report.
///
/// | The output lines are the ones a QA harness greps for: `TARGET`,
/// | `SCANNED`, `PARSE_ERRORS`, `FINDINGS` and `SUMMARY`. They are stable on
/// | purpose -- a peer check that reads this module's output must not have to
/// | parse prose.
///
/// | Returns the exit code: 0 when the target is clean, 1 when the scan found
/// | something.
pub fn scan(
  target : String,
  directory : String,
  policy : Policy,
  as_json : Bool,
) -> Int32 {
  println("TARGET\t\{target}")
  println("SOURCE\t\{directory}")
  let project = @project.load(directory)
  for error in project.errors {
    println("PARSE_ERROR\t\{error}")
  }
  println("SCANNED\t\{project.units.length()} file(s)")
  println("PARSE_ERRORS\t\{project.errors.length()}")
  let findings = @analysis.analyze(project.units, policy)
  if as_json {
    println(@report.format_json(findings))
  } else if findings.is_empty() {
    println("no taint flow reaches a sink")
  } else {
    println(@report.format_findings(findings))
  }
  println("FINDINGS\t\{findings.length()}")
  if findings.is_empty() {
    println("SUMMARY\tclean: no taint flow reaches a sink")
    0
  } else {
    println("SUMMARY\t\{findings.length()} finding(s)")
    1
  }
}

///|
/// | Read a taint policy from a JSON file, falling back to the default one.
///
/// | A malformed policy is a hard error: silently scanning with the default
/// | policy would report a clean target that was never actually checked
/// | against the policy the caller asked for.
pub fn load_policy(config : String?) -> Policy {
  match config {
    None => Policy::default_policy()
    Some(path) => {
      let content = match
        (Some(@xfs.read_file_to_string(path)) catch { _ => None }) {
        Some(c) => c
        None => {
          println("ERROR\tcannot read the policy file \{path}")
          @env.exit(2)
          ""
        }
      }
      match
        (Some(Policy::from_json(content)) catch {
          error => {
            println("ERROR\tinvalid policy \{path}: \{describe_error(error)}")
            @env.exit(2)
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
