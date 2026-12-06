///|
test "the options are parsed from the command line" {
  let options = @cli.parse_options(["path/to/project", "--json"])
  assert_eq(options.path, "path/to/project")
  assert_true(options.as_json)
  assert_false(options.help)
  assert_eq(options.config, None)
}

///|
test "the config file is read from the command line" {
  let options = @cli.parse_options(["--config", "policy.json", "."])
  assert_eq(options.config, Some("policy.json"))
  assert_eq(options.path, ".")
}

///|
test "the help flag is recognised" {
  assert_true(@cli.parse_options(["--help"]).help)
  assert_true(@cli.parse_options(["-h"]).help)
}

///|
test "the default path is the current directory" {
  assert_eq(@cli.parse_options([]).path, ".")
}

///|
test "the usage message mentions the options" {
  let usage = @cli.usage()
  assert_true(usage.contains("--config"))
  assert_true(usage.contains("--json"))
  assert_true(usage.contains("Usage"))
}

///|
test "a benign project raises no finding" {
  let project = @project.load("test/fixtures/safe")
  assert_eq(project.errors.length(), 0)
  let findings = @analysis.analyze(
    project.units,
    @taint.Policy::default_policy(),
  )
  assert_eq(findings.length(), 0)
}

///|
test "a vulnerable project raises the expected findings" {
  let project = @project.load("test/fixtures/vulnerable")
  assert_eq(project.errors.length(), 0)
  let findings = @analysis.analyze(
    project.units,
    @taint.Policy::default_policy(),
  )
  assert_eq(findings.length(), 4)
  let sinks : Array[String] = []
  for finding in findings {
    sinks.push(finding.sink)
  }
  assert_true(sinks.contains("exec"))
  assert_true(sinks.contains("run_command"))
}

///|
test "a custom policy narrows the findings" {
  let project = @project.load("test/fixtures/vulnerable")
  let policy = @taint.Policy::empty()
  policy.sources.push({ pattern: "read_line", label: "stdin", })
  policy.sinks.push({
    pattern: "exec",
    label: "command",
    severity: @taint.Critical,
    args: [0],
  })
  policy.sanitizers.push({ pattern: "escape_html", clears: [], })
  let findings = @analysis.analyze(project.units, policy)
  // Only the two calls of `exec` that receive tainted data are reported.
  assert_eq(findings.length(), 2)
  for finding in findings {
    assert_eq(finding.sink, "exec")
  }
}

///|
/// | The file system and process functions that the default policy names
/// | are the ones the standard library really has.
test "the file system and process sinks of the standard library are reported" {
  let project = @project.load("test/fixtures/fs_sinks")
  assert_eq(project.errors.length(), 0)
  assert_eq(project.incomplete(), 0)
  let findings = @analysis.analyze(
    project.units,
    @taint.Policy::default_policy(),
  )
  assert_eq(findings.length(), 3)
  let sinks : Array[String] = []
  for finding in findings {
    sinks.push(finding.sink)
    assert_eq(finding.taints.length(), 1)
    assert_eq(finding.taints[0].label, "cli")
  }
  assert_true(sinks.contains("write_text"))
  assert_true(sinks.contains("fs.remove"))
  assert_true(sinks.contains("process.run"))
  // The command execution is the critical one, the file paths are high.
  for finding in findings {
    if finding.sink == "process.run" {
      assert_eq(finding.severity, @taint.Critical)
    }
    if finding.sink == "write_text" || finding.sink == "fs.remove" {
      assert_eq(finding.severity, @taint.High)
    }
  }
}

///|
/// | The command line is untrusted input. `moonbitlang/core/env` exposes it
/// | as `args()`, so the default policy has to name that function: a rule for
/// | a name the standard library does not have reports nothing at all.
test "the command line is treated as an untrusted source" {
  let project = @project.load("test/fixtures/cli_args")
  assert_eq(project.errors.length(), 0)
  assert_eq(project.incomplete(), 0)
  let findings = @analysis.analyze(
    project.units,
    @taint.Policy::default_policy(),
  )
  assert_eq(findings.length(), 1)
  assert_eq(findings[0].sink, "read_file*")
  assert_eq(findings[0].severity, @taint.High)
  assert_eq(findings[0].taints.length(), 1)
  assert_eq(findings[0].taints[0].label, "cli")
}

///|
/// | A flow that crosses a package boundary, travels through a record field
/// | and comes back out of a tuple destructuring is reported.
///
/// | The shape is the one a scan of a real project produced: the untrusted
/// | input entered a record in one package, the record was handed to a second
/// | package, and the field came back out of a tuple before it reached the
/// | file system in a third. The small fixtures above only ever flowed
/// | through local variables of a single package, so nothing covered it.
test "a flow that crosses packages and travels through a record is reported" {
  let project = @project.load("test/fixtures/flow")
  assert_eq(project.errors.length(), 0)
  assert_eq(project.incomplete(), 0)
  let findings = @analysis.analyze(
    project.units,
    @taint.Policy::default_policy(),
  )
  // One read of the pack, and the write of the baseline: the path is tainted
  // twice over, once through the root and once through the baseline text.
  assert_eq(findings.length(), 3)
  let sinks : Array[String] = []
  for finding in findings {
    sinks.push(finding.sink)
    assert_eq(finding.severity, @taint.High)
    assert_eq(finding.taints.length(), 1)
    assert_eq(finding.taints[0].label, "stdin")
    assert_true(
      finding.taints[0].origin.start.fname.has_suffix("server/app.mbt"),
    )
  }
  assert_true(sinks.contains("read_file*"))
  assert_true(sinks.contains("write_*file*"))
}
