///|
using @json {type Json}

///|
/// | Errors raised while loading a policy from JSON.
pub(all) suberror ConfigError {
  InvalidJson(String)
  InvalidShape(String)
}

///|
/// | Parses a severity name.
pub fn severity_of(name : String) -> Severity? {
  match name.to_lower() {
    "info" => Some(Info)
    "low" => Some(Low)
    "medium" => Some(Medium)
    "high" => Some(High)
    "critical" => Some(Critical)
    _ => None
  }
}

///|
fn json_string(obj : Map[String, Json], key : String) -> String? {
  match obj.get(key) {
    Some(@json.String(s)) => Some(s)
    _ => None
  }
}

///|
fn json_bool(obj : Map[String, Json], key : String, fallback : Bool) -> Bool {
  match obj.get(key) {
    Some(@json.True) => true
    Some(@json.False) => false
    _ => fallback
  }
}

///|
fn json_string_array(obj : Map[String, Json], key : String) -> Array[String] {
  match obj.get(key) {
    Some(@json.Array(items)) => {
      let out : Array[String] = []
      for item in items {
        match item {
          @json.String(s) => out.push(s)
          _ => ()
        }
      }
      out
    }
    _ => []
  }
}

///|
fn json_int_array(obj : Map[String, Json], key : String) -> Array[Int32] {
  match obj.get(key) {
    Some(@json.Array(items)) => {
      let out : Array[Int32] = []
      for item in items {
        match item {
          @json.Number(n, repr=_) => out.push(n.to_int())
          _ => ()
        }
      }
      out
    }
    _ => []
  }
}

///|
fn parse_source(obj : Map[String, Json]) -> SourceSpec? {
  match json_string(obj, "pattern") {
    Some(pattern) =>
      match json_string(obj, "label") {
        Some(label) => Some({ pattern, label, })
        None => None
      }
    None => None
  }
}

///|
fn parse_sink(obj : Map[String, Json]) -> SinkSpec? {
  match json_string(obj, "pattern") {
    Some(pattern) => {
      let label = match json_string(obj, "label") {
        Some(l) => l
        None => "generic"
      }
      let severity = match json_string(obj, "severity") {
        Some(s) =>
          match severity_of(s) {
            Some(sev) => sev
            None => Medium
          }
        None => Medium
      }
      Some({ pattern, label, severity, args: json_int_array(obj, "args"), })
    }
    None => None
  }
}

///|
fn parse_sanitizer(obj : Map[String, Json]) -> SanitizerSpec? {
  match json_string(obj, "pattern") {
    Some(pattern) =>
      Some({ pattern, clears: json_string_array(obj, "clears"), })
    None => None
  }
}

///|
/// | Builds a policy from a JSON document.
///
/// The document looks like:
/// ```json
/// {
///   "extend_default": true,
///   "sources": [ { "pattern": "http.body", "label": "http" } ],
///   "sinks": [ { "pattern": "db.query", "label": "sql", "severity": "critical" } ],
///   "sanitizers": [ { "pattern": "escape_html", "clears": ["http"] } ],
///   "mutators": [ "push" ],
///   "propagate_args_to_result": true
/// }
/// ```
pub fn Policy::from_json(content : String) -> Policy raise ConfigError {
  let parsed = match
    (Some(@json.parse(content.to_string_view())) catch { _ => None }) {
    Some(j) => j
    None => raise ConfigError::InvalidJson("the policy is not valid JSON")
  }
  let obj = match parsed {
    @json.Object(o) => o
    _ => raise ConfigError::InvalidShape("the policy must be a JSON object")
  }
  let base = if json_bool(obj, "extend_default", true) {
    Policy::default_policy()
  } else {
    Policy::empty()
  }
  let sources = base.sources.copy()
  let sinks = base.sinks.copy()
  let sanitizers = base.sanitizers.copy()
  // The methods that store a value in their receiver are a property of the
  // analysis itself, not a rule that is added to the other ones, so a
  // configuration file that names them replaces the default list. An empty
  // list therefore turns the rule off.
  let mut mutators = base.mutators.copy()
  match obj.get("mutators") {
    Some(@json.Array(items)) => {
      mutators = []
      for item in items {
        match item {
          @json.String(name) => mutators.push(name)
          _ =>
            raise ConfigError::InvalidShape(
              "\"mutators\" must be an array of names",
            )
        }
      }
    }
    Some(_) => raise ConfigError::InvalidShape("\"mutators\" must be an array")
    None => ()
  }
  match obj.get("sources") {
    Some(@json.Array(items)) =>
      for item in items {
        match item {
          @json.Object(o) =>
            match parse_source(o) {
              Some(spec) => sources.push(spec)
              None =>
                raise ConfigError::InvalidShape(
                  "a source needs a \"pattern\" and a \"label\"",
                )
            }
          _ => raise ConfigError::InvalidShape("source entries must be objects")
        }
      }
    Some(_) => raise ConfigError::InvalidShape("\"sources\" must be an array")
    None => ()
  }
  match obj.get("sinks") {
    Some(@json.Array(items)) =>
      for item in items {
        match item {
          @json.Object(o) =>
            match parse_sink(o) {
              Some(spec) => sinks.push(spec)
              None =>
                raise ConfigError::InvalidShape("a sink needs a \"pattern\"")
            }
          _ => raise ConfigError::InvalidShape("sink entries must be objects")
        }
      }
    Some(_) => raise ConfigError::InvalidShape("\"sinks\" must be an array")
    None => ()
  }
  match obj.get("sanitizers") {
    Some(@json.Array(items)) =>
      for item in items {
        match item {
          @json.Object(o) =>
            match parse_sanitizer(o) {
              Some(spec) => sanitizers.push(spec)
              None =>
                raise ConfigError::InvalidShape(
                  "a sanitizer needs a \"pattern\"",
                )
            }
          _ =>
            raise ConfigError::InvalidShape("sanitizer entries must be objects")
        }
      }
    Some(_) =>
      raise ConfigError::InvalidShape("\"sanitizers\" must be an array")
    None => ()
  }
  {
    sources,
    sinks,
    sanitizers,
    propagate_args_to_result: json_bool(
      obj,
      "propagate_args_to_result",
      base.propagate_args_to_result,
    ),
    mutators,
  }
}
