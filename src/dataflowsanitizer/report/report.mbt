///|
/// | The types used by the reporters.
using @basic {type Location}

///|
using @analysis {type Finding}

///|
using @taint {type TaintMark}

///|
/// | A location as it appears in the JSON report.
#derive(@json.ToJson)
pub(all) struct JsonLocation {
  file : String
  line : Int32
  column : Int32
}

///|
/// | A taint mark as it appears in the JSON report.
#derive(@json.ToJson)
pub(all) struct JsonMark {
  label : String
  origin : JsonLocation
}

///|
/// | A finding as it appears in the JSON report.
#derive(@json.ToJson)
pub(all) struct JsonFinding {
  severity : String
  sink : String
  sink_label : String
  function : String
  argument : Int32
  location : JsonLocation
  taints : Array[JsonMark]
  steps : Array[JsonLocation]
}

///|
/// | Formats a location the way compilers do: `file:line:column`.
pub fn format_location(loc : Location) -> String {
  "\{loc.start.fname}:\{loc.start.lnum}:\{loc.start.column()}"
}

///|
/// | Formats a finding as a human readable report.
pub fn format_finding(finding : Finding) -> String {
  let builder = StringBuilder()
  builder.write_string(format_location(finding.loc))
  builder.write_string(": ")
  builder.write_string(finding.severity.to_string())
  builder.write_string(": tainted data reaches the sink ")
  builder.write_string("'")
  builder.write_string(finding.sink)
  builder.write_string("'")
  builder.write_string(" (")
  builder.write_string(finding.sink_label)
  builder.write_string(")")
  if finding.argument >= 0 {
    builder.write_string(" [argument ")
    builder.write_string(finding.argument.to_string())
    builder.write_string("]")
  }
  builder.write_string("\n")
  builder.write_string("    in function ")
  builder.write_string(finding.function)
  builder.write_string("\n")
  for mark in finding.taints {
    builder.write_string("    taint '")
    builder.write_string(mark.label)
    builder.write_string("' originates at ")
    builder.write_string(format_location(mark.origin))
    builder.write_string("\n")
  }
  let mut shown = 0
  for step in finding.steps {
    if shown >= 8 {
      builder.write_string("    ...\n")
      break
    }
    builder.write_string("    flows through ")
    builder.write_string(format_location(step))
    builder.write_string("\n")
    shown = shown + 1
  }
  builder.to_string()
}

///|
/// | Formats every finding as a human readable report.
pub fn format_findings(findings : Array[Finding]) -> String {
  let builder = StringBuilder()
  for finding in findings {
    builder.write_string(format_finding(finding))
  }
  builder.to_string()
}

///|
/// | The number of origins a report carries: one for every (finding, origin)
/// | pair.
///
/// | A finding that gains an origin keeps its place and keeps the number of
/// | findings where it was, so a count of findings cannot see the change. This
/// | is the number that can, and it is printed next to `FINDINGS`.
pub fn count_origins(findings : Array[Finding]) -> Int32 {
  let mut total = 0
  for finding in findings {
    total = total + finding.taints.length()
  }
  total
}

///|
/// | Formats the findings as a JSON document.
pub fn format_json(findings : Array[Finding]) -> String {
  let items : Array[JsonFinding] = []
  for finding in findings {
    items.push(to_json_finding(finding))
  }
  @json.ToJson::to_json(items).stringify(indent=2)
}

///|
fn to_json_location(loc : Location) -> JsonLocation {
  {
    file: loc.start.fname,
    line: loc.start.lnum.to_int(),
    column: loc.start.column().to_int(),
  }
}

///|
fn to_json_mark(mark : TaintMark) -> JsonMark {
  { label: mark.label, origin: to_json_location(mark.origin), }
}

///|
fn to_json_finding(finding : Finding) -> JsonFinding {
  let taints : Array[JsonMark] = []
  for mark in finding.taints {
    taints.push(to_json_mark(mark))
  }
  let steps : Array[JsonLocation] = []
  for step in finding.steps {
    steps.push(to_json_location(step))
  }
  {
    severity: finding.severity.to_string(),
    sink: finding.sink,
    sink_label: finding.sink_label,
    function: finding.function,
    argument: finding.argument,
    location: to_json_location(finding.loc),
    taints,
    steps,
  }
}
