///|
using @taint {type Policy}

///|
/// | Run the family's static analysis over a directory and print the report.
///
/// | The output lines are the ones a QA harness greps for: `TARGET`,
/// | `SCANNED`, `PARSED`, `PARSE_ERRORS`, `FINDINGS`, `ORIGINS` and `SUMMARY`.
/// | They are stable on purpose -- a peer check that reads this module's output
/// | must not have to parse prose.
///
/// | `ORIGINS` is the number of (finding, origin) pairs. A finding that gains
/// | an origin does not change the number of findings, so the count of
/// | findings alone cannot tell the flows that moved from the flows that did
/// | not.
///
/// | `SCANNED` is the number of files found, `PARSED` the number of them that
/// | were read in full. A scan that could not read every file says so in
/// | `SUMMARY` instead of calling itself clean: a project whose files failed
/// | to parse has NOT been shown to be free of taint flows.
///
/// | Returns the exit code: 0 when the target is clean, 1 when the scan found
/// | something, 3 when the scan was clean but could not read every file.
pub fn scan(
  target : String,
  directory : String,
  policy : Policy,
  as_json : Bool,
) -> Int32 {
  println("TARGET\t\{target}")
  println("SOURCE\t\{@project.normalize_root(directory)}")
  let project = @project.load(directory)
  for error in project.errors {
    println("PARSE_ERROR\t\{error}")
  }
  println("SCANNED\t\{project.total()} file(s)")
  println("PARSED\t\{project.parsed()} file(s)")
  println("PARSE_ERRORS\t\{project.errors.length()}")
  let findings = @analysis.analyze(project.units, policy)
  let incomplete = project.incomplete()
  if as_json {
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
    } else {
      println(
        "SUMMARY\tincomplete: \{incomplete} file(s) could not be read in full; no taint flow reaches a sink in the rest",
      )
    }
    if incomplete == 0 {
      0
    } else {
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
