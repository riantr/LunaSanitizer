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
