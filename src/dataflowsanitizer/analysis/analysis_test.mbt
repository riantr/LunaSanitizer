///|
/// | Parses a snippet of MoonBit code into an analysable unit.
fn unit_of(source : String) -> @analysis.CodeUnit {
  let (impls, _) = @parser.parse_string(source, name="test.mbt")
  { pkg: "test", file: "test.mbt", impls, }
}

///|
/// | Analyses a snippet of MoonBit code with the default policy.
fn findings_of(source : String) -> Array[@analysis.Finding] {
  @analysis.analyze([unit_of(source)], @taint.Policy::default_policy())
}

///|
test "a source reaching a sink is reported" {
  let findings = findings_of(
    "fn main { let input = read_line()\n let command = \"echo \" + input\n exec(command) }",
  )
  assert_eq(findings.length(), 1)
  let finding = findings[0]
  assert_eq(finding.sink, "exec")
  assert_eq(finding.sink_label, "command")
  assert_eq(finding.severity, @taint.Critical)
  assert_eq(finding.taints.length(), 1)
  assert_eq(finding.taints[0].label, "stdin")
}

///|
test "a clean value reaching a sink is not reported" {
  let findings = findings_of(
    "fn main { let command = \"echo hello\"\n exec(command) }",
  )
  assert_eq(findings.length(), 0)
}

///|
test "a sanitizer stops the flow" {
  let findings = findings_of(
    "fn main { let input = read_line()\n let safe = escape_html(input)\n exec(safe) }",
  )
  assert_eq(findings.length(), 0)
}

///|
test "a sanitizer that clears one label only stops that label" {
  let policy = @taint.Policy::empty()
  policy.sources.push({ pattern: "read_line", label: "stdin", })
  policy.sinks.push({
    pattern: "exec",
    label: "command",
    severity: @taint.Critical,
    args: [],
  })
  policy.sanitizers.push({ pattern: "escape_html", clears: ["other"], })
  let findings = @analysis.analyze(
    [
      {
        pkg: "test",
        file: "test.mbt",
        impls: {
          let (impls, _) = @parser.parse_string(
            "fn main { let input = read_line()\n let safe = escape_html(input)\n exec(safe) }",
            name="test.mbt",
          )
          impls
        },
      },
    ],
    policy,
  )
  assert_eq(findings.length(), 1)
}

///|
test "the flow crosses function boundaries" {
  let findings = findings_of(
    "fn run(command : String) -> Unit { exec(command) }\nfn main { let input = read_line()\n run(input) }",
  )
  // The sink is reached inside `run`, through the parameter of `run`.
  assert_eq(findings.length(), 1)
  assert_eq(findings[0].function, "run")
  assert_eq(findings[0].taints[0].label, "stdin")
}

///|
test "the flow through a local variable is reported" {
  let findings = findings_of(
    "fn main { let input = read_line()\n let a = input\n let b = a\n exec(b) }",
  )
  assert_eq(findings.length(), 1)
}

///|
test "taint does not flow backwards" {
  let findings = findings_of(
    "fn main { let input = read_line()\n let safe = \"hello\"\n let command = safe\n input = \"other\"\n exec(command) }",
  )
  assert_eq(findings.length(), 0)
}

///|
test "a tainted value in a branch is reported" {
  let findings = findings_of(
    "fn main { let input = read_line()\n if true { let command = input\n exec(command) } }",
  )
  assert_eq(findings.length(), 1)
}

///|
test "a tainted value inside a tuple reaches the sink" {
  let findings = findings_of(
    "fn main { let input = read_line()\n let pair = (input, 1)\n exec(pair.0) }",
  )
  assert_eq(findings.length(), 1)
}

///|
test "a tainted value inside a record field reaches the sink" {
  let findings = findings_of(
    "struct Box { cmd : String }\nfn main { let input = read_line()\n let box = { cmd: input }\n exec(box.cmd) }",
  )
  assert_eq(findings.length(), 1)
}

///|
test "a tainted value inside an array reaches the sink" {
  let findings = findings_of(
    "fn main { let input = read_line()\n let items = [input]\n exec(items[0]) }",
  )
  assert_eq(findings.length(), 1)
}

///|
test "a tainted value reaching a sink through a match reaches the sink" {
  let findings = findings_of(
    "fn main {\n let input = read_line()\n match input {\n \"a\" => exec(\"safe\")\n _ => exec(input)\n }\n}",
  )
  assert_eq(findings.length(), 1)
}

///|
test "a tainted value interpolated into a string reaches the sink" {
  let findings = findings_of(
    "fn main { let input = read_line()\n let command = \"echo \\{input}\"\n exec(command) }",
  )
  assert_eq(findings.length(), 1)
}

///|
test "an unknown function does not create a finding on its own" {
  let findings = findings_of(
    "fn helper(value : String) -> String { value }\nfn main { let input = read_line()\n let copy = helper(input)\n let clean = \"safe\"\n exec(clean) }",
  )
  assert_eq(findings.length(), 0)
}

///|
test "the source location of the taint is kept" {
  let findings = findings_of(
    "fn main {\n let input = read_line()\n exec(input)\n }",
  )
  assert_eq(findings.length(), 1)
  assert_eq(findings[0].taints[0].origin.start.lnum, 2)
  assert_eq(findings[0].loc.start.lnum, 3)
}
