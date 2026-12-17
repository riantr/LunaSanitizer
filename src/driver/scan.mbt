///|
using @taint {type Policy}

///|
/// | Run the family's static analysis over a directory and print the report.
///
/// | The output lines are the ones a QA harness greps for: `TOOL`, `TARGET`,
/// | `SCANNED`, `PARSED`, `PARSE_ERRORS`, `FINDINGS`, `ORIGINS` and `SUMMARY`
/// | (plus `RESULT_FILE` when `--out` wrote a copy). They are stable on
/// | purpose -- a peer check that reads this module's output must not have to
/// | parse prose.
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
  scan_with_out(target, directory, policy, as_json, "")
}

///|
/// | Like `scan`, and when `out` is not empty also write the report to
/// | `out/LunaSanitizer-<version>_taint-scan_<target>.txt`.
///
/// | Returns 5 when `out` was requested but the result file could not be
/// | written; the report is still printed to stdout.
pub fn scan_with_out(
  target : String,
  directory : String,
  policy : Policy,
  as_json : Bool,
  out : String,
) -> Int32 {
  let lines : Array[String] = [
    @memcheck.tool_banner(),
    "TARGET\t\{target}",
    "SOURCE\t\{@project.normalize_root(directory)}",
  ]
  let project = @project.load(directory)
  for error in project.errors {
    lines.push("PARSE_ERROR\t\{error}")
  }
  lines.push("SCANNED\t\{project.total()} file(s)")
  lines.push("PARSED\t\{project.parsed()} file(s)")
  lines.push("PARSE_ERRORS\t\{project.errors.length()}")
  let findings = @analysis.analyze(project.units, policy)
  let incomplete = project.incomplete()
  if as_json {
    lines.push(@report.format_json(findings))
  } else if findings.is_empty() {
    if incomplete == 0 {
      lines.push("no taint flow reaches a sink")
    } else {
      lines.push(
        "no taint flow reaches a sink in the \{project.parsed()} file(s) that could be read in full",
      )
    }
  } else {
    lines.push(@report.format_findings(findings))
  }
  lines.push("FINDINGS\t\{findings.length()}")
  lines.push("ORIGINS\t\{@report.count_origins(findings)}")
  let verdict = if findings.is_empty() {
    if incomplete == 0 {
      lines.push("SUMMARY\tclean: no taint flow reaches a sink")
      0
    } else {
      lines.push(
        "SUMMARY\tincomplete: \{incomplete} file(s) could not be read in full; no taint flow reaches a sink in the rest",
      )
      3
    }
  } else {
    if incomplete == 0 {
      lines.push("SUMMARY\t\{findings.length()} finding(s)")
    } else {
      lines.push(
        "SUMMARY\t\{findings.length()} finding(s); \{incomplete} file(s) could not be read in full",
      )
    }
    1
  }
  let text = lines.join("\n")
  let result_code = @memcheck.emit_result(text, out, "taint-scan", target)
  if result_code != 0 {
    return result_code
  }
  verdict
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
