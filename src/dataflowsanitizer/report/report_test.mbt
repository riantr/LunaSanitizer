///|
/// | Builds a location for the tests.
fn location_of(file : String, line : Int32) -> @basic.Location {
  let position : @basic.Position = { fname: file, lnum: line, bol: 0, cnum: 0, }
  { start: position, end: position, }
}

///|
/// | Builds a finding for the tests.
fn finding_of() -> @analysis.Finding {
  {
    sink: "exec",
    sink_label: "command",
    severity: @taint.Critical,
    loc: location_of("app.mbt", 12),
    argument: 0,
    taints: [{ label: "stdin", origin: location_of("app.mbt", 3), }],
    steps: [location_of("app.mbt", 7)],
    function: "run",
  }
}

///|
test "a location is formatted as file:line:column" {
  assert_eq(@report.format_location(location_of("app.mbt", 12)), "app.mbt:12:1")
}

///|
test "a finding mentions the sink, the severity and the origin" {
  let text = @report.format_finding(finding_of())
  assert_true(text.contains("app.mbt:12:1"))
  assert_true(text.contains("critical"))
  assert_true(text.contains("exec"))
  assert_true(text.contains("command"))
  assert_true(text.contains("stdin"))
  assert_true(text.contains("app.mbt:3:1"))
  assert_true(text.contains("run"))
}

///|
test "the findings are formatted as JSON" {
  let json = @report.format_json([finding_of()])
  assert_true(json.contains("\"sink\": \"exec\""))
  assert_true(json.contains("\"severity\": \"critical\""))
  assert_true(json.contains("\"label\": \"stdin\""))
  assert_true(json.contains("\"file\": \"app.mbt\""))
}

///|
test "an empty list of findings is formatted as an empty JSON array" {
  assert_eq(@report.format_json([]).trim(), "[]")
}
