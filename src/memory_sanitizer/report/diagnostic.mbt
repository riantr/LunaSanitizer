///|
/// One reportable defect, captured with everything needed to render it later.
#derive(Debug)
pub(all) struct Diagnostic {
  kind : @base.ErrorKind
  stack : Array[@base.Frame]
  addr : @base.Addr?
  access_size : Int32
  is_write : Bool
  meta : @base.AllocMeta?
  region : @base.Region
  origin : Int32
  note : String
}

///|
pub fn Diagnostic::uninit(
  usage : @base.UninitUse,
  stack : Array[@base.Frame],
  origin~ : Int32 = @base.NO_ORIGIN,
  note~ : String = "",
) -> Diagnostic {
  {
    kind: UseOfUninitializedValue(usage),
    stack,
    addr: None,
    access_size: 0,
    is_write: false,
    meta: None,
    region: Unmapped,
    origin,
    note,
  }
}

///|
pub fn Diagnostic::memory(
  kind : @base.ErrorKind,
  addr : @base.Addr,
  size : Int32,
  is_write : Bool,
  meta : @base.AllocMeta?,
  region : @base.Region,
  stack : Array[@base.Frame],
) -> Diagnostic {
  {
    kind,
    stack,
    addr: Some(addr),
    access_size: size,
    is_write,
    meta,
    region,
    origin: @base.NO_ORIGIN,
    note: "",
  }
}

///|
/// Accumulates diagnostics and decides when the run must stop.
pub struct Sink {
  diagnostics : Array[Diagnostic]
  options : @base.Options
  mut halted : Bool
}

///|
pub fn Sink::new(options~ : @base.Options = @base.Options::default()) -> Sink {
  { diagnostics: [], options, halted: false, }
}

///|
/// Record a diagnostic. Returns true when execution should stop.
pub fn Sink::report(self : Sink, d : Diagnostic) -> Bool {
  if self.halted {
    return true
  }
  self.diagnostics.push(d)
  if self.options.halt_on_error ||
    self.diagnostics.length() >= self.options.max_reports {
    self.halted = true
  }
  self.halted
}

///|
pub fn Sink::is_halted(self : Sink) -> Bool {
  self.halted
}

///|
pub fn Sink::diagnostics(self : Sink) -> Array[Diagnostic] {
  self.diagnostics
}

///|
pub fn Sink::count(self : Sink) -> Int32 {
  self.diagnostics.length()
}

///|
pub fn Sink::has_errors(self : Sink) -> Bool {
  self.diagnostics.length() > 0
}
