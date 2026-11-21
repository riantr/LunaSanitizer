///|
using @basic {type Location}

///|
/// A single taint fact: the label of the taint plus the source location where
/// the tainted data entered the program.
#derive(Eq, Compare, @debug.Debug)
pub(all) struct TaintMark {
  label : String
  origin : Location
}

///|
/// The taint carried by a value, together with the locations the value was
/// propagated through since the taint originated.
#derive(Eq, Compare, @debug.Debug)
pub(all) struct TaintInfo {
  marks : Array[TaintMark]
  steps : Array[Location]
}

///|
/// Severity of a finding.
#derive(Eq, Compare, @debug.Debug)
pub(all) enum Severity {
  Info
  Low
  Medium
  High
  Critical
}

///|
/// | Textual form of a severity, used by the reporters.
pub fn Severity::to_string(self : Severity) -> String {
  match self {
    Info => "info"
    Low => "low"
    Medium => "medium"
    High => "high"
    Critical => "critical"
  }
}

///|
/// | Ordering used to sort findings, most severe first.
pub fn Severity::rank(self : Severity) -> Int32 {
  match self {
    Info => 0
    Low => 1
    Medium => 2
    High => 3
    Critical => 4
  }
}

///|
/// | An empty taint: the value is known to be clean.
pub fn TaintInfo::empty() -> TaintInfo {
  { marks: [], steps: [], }
}

///|
/// | Whether the value carries no taint at all.
pub fn TaintInfo::is_empty(self : TaintInfo) -> Bool {
  self.marks.is_empty()
}

///|
/// | The distinct taint labels carried by the value.
pub fn TaintInfo::labels(self : TaintInfo) -> Array[String] {
  let out : Array[String] = []
  for m in self.marks {
    if !out.contains(m.label) {
      out.push(m.label)
    }
  }
  out
}

///|
/// | Whether the value carries taint with the given label.
pub fn TaintInfo::has_label(self : TaintInfo, label : String) -> Bool {
  for m in self.marks {
    if m.label == label {
      return true
    }
  }
  false
}

///|
/// | Merges two taint infos. Marks are de-duplicated, propagation steps are
/// concatenated without repetition.
pub fn TaintInfo::union(a : TaintInfo, b : TaintInfo) -> TaintInfo {
  let marks = a.marks.copy()
  for m in b.marks {
    if !marks.contains(m) {
      marks.push(m)
    }
  }
  let steps = a.steps.copy()
  for s in b.steps {
    if !steps.contains(s) {
      steps.push(s)
    }
  }
  { marks, steps, }
}

///|
/// | Drops every mark carrying one of `labels`. Used to model sanitizers.
pub fn TaintInfo::without_labels(
  self : TaintInfo,
  labels : Array[String],
) -> TaintInfo {
  let marks : Array[TaintMark] = []
  for m in self.marks {
    if !labels.contains(m.label) {
      marks.push(m)
    }
  }
  { marks, steps: self.steps.copy(), }
}

///|
/// | Records a propagation step (an assignment or a call the value flowed
/// through) on the taint info.
pub fn TaintInfo::with_step(self : TaintInfo, loc : Location) -> TaintInfo {
  let steps = self.steps.copy()
  if !steps.contains(loc) {
    steps.push(loc)
  }
  { marks: self.marks.copy(), steps, }
}

///|
/// | Creates a taint info holding a single mark.
pub fn TaintInfo::single(label : String, origin : Location) -> TaintInfo {
  { marks: [{ label, origin, }], steps: [], }
}
