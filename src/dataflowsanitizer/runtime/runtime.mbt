///|
/// | The taint labels used by the default policy of the static analyser.
pub const SOURCE_STDIN : String = "stdin"

///|
/// | Taint label of data coming from the command line.
pub const SOURCE_CLI : String = "cli"

///|
/// | Taint label of data coming from the environment.
pub const SOURCE_ENV : String = "env"

///|
/// | Taint label of data coming from the network.
pub const SOURCE_HTTP : String = "http"

///|
/// | The registry of the tainted string contents. MoonBit has no runtime hook
/// on the copies of a value, so the runtime tracker keys the taint on the
/// content of the value: it is a best effort tracker, meant to be used on
/// values that are not duplicated.
let tainted_values : Map[String, Array[String]] = Map([])

///|
/// | A value that carries its taint explicitly.
pub(all) struct Tainted[T] {
  value : T
  labels : Array[String]
}

///|
/// | Wraps a value together with taint labels.
pub fn[T] Tainted::new(value : T, labels : Array[String]) -> Tainted[T] {
  { value, labels, }
}

///|
/// | Wraps a value that comes from a source of untrusted data.
pub fn[T] Tainted::source(value : T, label : String) -> Tainted[T] {
  { value, labels: [label], }
}

///|
/// | The value without its taint.
pub fn[T] Tainted::value(self : Tainted[T]) -> T {
  self.value
}

///|
/// | The taint labels of the value.
pub fn[T] Tainted::labels(self : Tainted[T]) -> Array[String] {
  self.labels.copy()
}

///|
/// | Whether the value carries taint.
pub fn[T] Tainted::is_tainted(self : Tainted[T]) -> Bool {
  !self.labels.is_empty()
}

///|
/// | The union of the taint of two values.
pub fn[T] Tainted::union(a : Tainted[T], b : Tainted[T]) -> Tainted[T] {
  let labels = a.labels.copy()
  for label in b.labels {
    if !labels.contains(label) {
      labels.push(label)
    }
  }
  { value: a.value, labels, }
}

///|
/// | Removes the given taint labels from a value.
pub fn[T] Tainted::sanitize(
  self : Tainted[T],
  labels : Array[String],
) -> Tainted[T] {
  let kept : Array[String] = []
  for label in self.labels {
    if !labels.contains(label) {
      kept.push(label)
    }
  }
  { value: self.value, labels: kept, }
}

///|
/// | Applies a function to a value, keeping its taint.
pub fn[T, U] Tainted::map(self : Tainted[T], f : (T) -> U) -> Tainted[U] {
  { value: f(self.value), labels: self.labels.copy(), }
}

///|
/// | Marks a string as tainted.
pub fn mark(value : String, label : String) -> String {
  let existing = match tainted_values.get(value) {
    Some(labels) => labels
    None => []
  }
  let labels = existing.copy()
  if !labels.contains(label) {
    labels.push(label)
  }
  tainted_values.set(value, labels)
  value
}

///|
/// | The taint labels of a string.
pub fn taint_of(value : String) -> Array[String] {
  match tainted_values.get(value) {
    Some(labels) => labels.copy()
    None => []
  }
}

///|
/// | Whether a string carries taint.
pub fn is_tainted(value : String) -> Bool {
  match tainted_values.get(value) {
    Some(labels) => !labels.is_empty()
    None => false
  }
}

///|
/// | Removes the taint of a string.
pub fn clear(value : String) -> Unit {
  tainted_values.remove(value)
}

///|
/// | Copies the taint of one value onto another one.
pub fn propagate(from : String, to : String) -> String {
  for label in taint_of(from) {
    ignore(mark(to, label))
  }
  to
}

///|
/// | Removes the given taint labels from a string.
pub fn sanitize(value : String, labels : Array[String]) -> String {
  let kept : Array[String] = []
  for label in taint_of(value) {
    if !labels.contains(label) {
      kept.push(label)
    }
  }
  tainted_values.set(value, kept)
  value
}

///|
/// | A report of a tainted value that reached a sink.
pub(all) struct Violation {
  sink : String
  value : String
  labels : Array[String]
}

///|
/// | The violations recorded so far.
let violations : Array[Violation] = []

///|
/// | Checks a value that reaches a dangerous sink. The violation is recorded
/// and the function tells whether the value was tainted.
pub fn check_sink(sink : String, value : String) -> Bool {
  let labels = taint_of(value)
  if labels.is_empty() {
    return false
  }
  violations.push({ sink, value, labels: labels.copy(), })
  true
}

///|
/// | The violations recorded by `check_sink`.
pub fn recorded_violations() -> Array[Violation] {
  violations.copy()
}

///|
/// | Forgets the recorded violations.
pub fn clear_violations() -> Unit {
  violations.clear()
}

///|
/// | A human readable description of a violation.
pub fn Violation::to_string(self : Violation) -> String {
  let builder = StringBuilder()
  builder.write_string("tainted value reaches the sink '")
  builder.write_string(self.sink)
  builder.write_string("' (")
  builder.write_string(self.labels.join(", "))
  builder.write_string(")")
  builder.to_string()
}
