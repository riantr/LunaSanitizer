///|
/// Raised when the option string cannot be understood.
pub(all) suberror OptionsError {
  OptionsError(String)
}

///|
/// Which tag source the sanitizer uses.
#derive(Eq, Debug)
pub(all) enum TagBackend {
  /// Tags live in a side table.
  Software
  /// Tags live in the arm64 Memory Tagging Extension, when the CPU has it.
  HardwareMte
}

///|
/// Parse a tag backend name.
pub fn TagBackend::parse(text : String) -> TagBackend? {
  match text {
    "software" | "sw" => Some(Software)
    "mte" | "hardware" | "hw" => Some(HardwareMte)
    _ => None
  }
}

///|
/// Configuration of the sanitizer, read from `KHWASAN_OPTIONS` or set
/// programmatically.
#derive(Debug)
pub(all) struct Options {
  /// Number of bits a tag occupies. 4 matches arm64 MTE, 8 matches TBI.
  mut tag_bits : Int32
  /// Bytes covered by one tag granule.
  mut granule_size : Int64
  /// Minimum redzone placed on each side of an allocation.
  mut redzone : Int32
  /// Upper bound for the redzone the size class may grow into.
  mut max_redzone : Int32
  /// Keep freed chunks around so use-after-free stays detectable.
  mut quarantine : Bool
  /// Quarantine budget in megabytes.
  mut quarantine_size_mb : Int32
  /// Per-thread quarantine cache in kilobytes.
  mut thread_local_quarantine_size_kb : Int32
  /// Stop at the first violation.
  mut halt_on_error : Bool
  /// Abort the process instead of raising.
  mut abort_on_error : Bool
  /// Report allocations that are still live when the leak check runs.
  mut detect_leaks : Bool
  /// Number of stack frames kept for an allocation context.
  mut malloc_context_size : Int32
  /// Verbosity of the runtime banner.
  mut verbosity : Int32
  /// Where reports go: "stderr", "stdout" or a file path.
  mut log_path : String
  /// Print the SUMMARY line at the end of a report.
  mut print_summary : Bool
  /// Print the legend above the tag dump.
  mut print_legend : Bool
  /// Which tag source to use.
  mut tag_backend : TagBackend
  /// Let the sanitizer pick the tag source from the platform.
  mut tag_backend_auto : Bool
  /// Exit code used when a violation is fatal.
  mut exitcode : Int32
  /// Bug kinds that must not be reported.
  mut suppressions : Array[String]
}

///|
/// Build the default configuration.
pub fn Options::default() -> Options {
  {
    tag_bits: DEFAULT_TAG_BITS,
    granule_size: DEFAULT_GRANULE_SIZE,
    redzone: 16,
    max_redzone: 2048,
    quarantine: true,
    quarantine_size_mb: 256,
    thread_local_quarantine_size_kb: 1024,
    halt_on_error: true,
    abort_on_error: false,
    detect_leaks: true,
    malloc_context_size: 30,
    verbosity: 0,
    log_path: "stderr",
    print_summary: true,
    print_legend: true,
    tag_backend: Software,
    tag_backend_auto: true,
    exitcode: 1,
    suppressions: [],
  }
}

///|
/// Quarantine budget in bytes.
pub fn Options::quarantine_bytes(self : Options) -> Int64 {
  self.quarantine_size_mb.to_int64() * 1024L * 1024L
}

///|
/// Per-thread quarantine cache size in bytes.
pub fn Options::thread_local_quarantine_bytes(self : Options) -> Int64 {
  self.thread_local_quarantine_size_kb.to_int64() * 1024L
}

///|
/// True when `kind` must not be reported.
pub fn Options::is_suppressed(self : Options, kind : BugKind) -> Bool {
  let name = kind.name()
  for pattern in self.suppressions {
    if pattern == "*" || pattern == name {
      return true
    }
  }
  false
}

///|
/// Apply one `key=value` pair; returns false for unknown keys.
pub fn Options::set(self : Options, key : String, value : String) -> Bool {
  match key {
    "tag_bits" => self.tag_bits = parse_int64(value).to_int()
    "granule_size" => self.granule_size = parse_int64(value)
    "redzone" => self.redzone = parse_int64(value).to_int()
    "max_redzone" => self.max_redzone = parse_int64(value).to_int()
    "quarantine" => self.quarantine = parse_bool(value)
    "quarantine_size_mb" =>
      self.quarantine_size_mb = parse_int64(value).to_int()
    "thread_local_quarantine_size_kb" =>
      self.thread_local_quarantine_size_kb = parse_int64(value).to_int()
    "halt_on_error" => self.halt_on_error = parse_bool(value)
    "abort_on_error" => self.abort_on_error = parse_bool(value)
    "detect_leaks" => self.detect_leaks = parse_bool(value)
    "malloc_context_size" =>
      self.malloc_context_size = parse_int64(value).to_int()
    "verbosity" => self.verbosity = parse_int64(value).to_int()
    "log_path" => self.log_path = value
    "print_summary" => self.print_summary = parse_bool(value)
    "print_legend" => self.print_legend = parse_bool(value)
    "tag_backend" =>
      match TagBackend::parse(value) {
        Some(backend) => {
          self.tag_backend = backend
          self.tag_backend_auto = false
        }
        None => return false
      }
    "exitcode" => self.exitcode = parse_int64(value).to_int()
    "suppressions" => self.suppressions.push(value)
    _ => return false
  }
  true
}

///|
/// Parse an option string of the form `key=value:key=value`.
pub fn Options::parse(self : Options, text : String) -> Unit raise OptionsError {
  let parts = text.split(":")
  for part in parts {
    let trimmed = part.trim().to_owned()
    if trimmed == "" {
      continue
    }
    match trimmed.split_once("=") {
      Some((key, value)) =>
        if !self.set(key.trim().to_owned(), value.trim().to_owned()) {
          raise OptionsError("unknown option '\{key}'")
        }
      None =>
        if !self.set(trimmed, "1") {
          raise OptionsError("unknown option '\{trimmed}'")
        }
    }
  }
  self.validate()
}

///|
/// Apply an option string, ignoring malformed entries.
pub fn Options::apply(self : Options, text : String) -> Unit raise OptionsError {
  self.parse(text)
}

///|
/// Reject configurations that cannot work.
pub fn Options::validate(self : Options) -> Unit raise OptionsError {
  if self.tag_bits < 2 || self.tag_bits > 8 {
    raise OptionsError("tag_bits must be between 2 and 8")
  }
  if self.granule_size != 8L && self.granule_size != 16L {
    raise OptionsError("granule_size must be 8 or 16")
  }
  if self.redzone < 16 {
    raise OptionsError("redzone must be at least 16")
  }
  if self.max_redzone < self.redzone {
    raise OptionsError("max_redzone must not be smaller than redzone")
  }
  if self.max_redzone > 65536 {
    raise OptionsError("max_redzone must not exceed 65536")
  }
  if self.quarantine_size_mb < 0 {
    raise OptionsError("quarantine_size_mb must not be negative")
  }
}

///|
/// Parse a decimal integer, rejecting anything that is not a number.
pub fn parse_int64(text : String) -> Int64 {
  let trimmed = text.trim()
  let mut value = 0L
  let mut negative = false
  let mut i = 0
  if trimmed.length() == 0 {
    return 0L
  }
  if trimmed[0] == '-' {
    negative = true
    i = 1
  } else if trimmed[0] == '+' {
    i = 1
  }
  if i >= trimmed.length() {
    return 0L
  }
  while i < trimmed.length() {
    let c = trimmed[i].to_int()
    if c < 48 || c > 57 {
      return 0L
    }
    value = value * 10L + (c - 48).to_int64()
    i = i + 1
  }
  if negative {
    -value
  } else {
    value
  }
}

///|
/// Parse a boolean option value.
pub fn parse_bool(value : String) -> Bool {
  match value {
    "0" | "false" | "no" | "off" | "False" | "FALSE" => false
    _ => true
  }
}

///|
/// Render the options as a help text.
pub fn Options::help_text(self : Options) -> String {
  let lines = [
    "current: tag_bits=\{self.tag_bits} granule_size=\{self.granule_size} redzone=\{self.redzone}",
    "tag_bits - Number of bits a tag occupies (default 4)",
    "granule_size - Bytes covered by one tag granule, 8 or 16 (default 8)",
    "redzone - Minimum redzone per side, in bytes (default 16)",
    "max_redzone - Largest redzone the size class may grow into (default 2048)",
    "quarantine - Keep freed chunks so use-after-free stays detectable (default true)",
    "quarantine_size_mb - Quarantine budget in megabytes (default 256)",
    "thread_local_quarantine_size_kb - Per-thread quarantine cache in kilobytes (default 1024)",
    "halt_on_error - Stop at the first violation (default true)",
    "abort_on_error - Abort the process instead of raising (default false)",
    "detect_leaks - Report allocations that are still live (default true)",
    "malloc_context_size - Stack frames kept per allocation (default 30)",
    "verbosity - Verbosity of the runtime banner (default 0)",
    "log_path - Where reports go: stderr, stdout or a file (default stderr)",
    "print_summary - Print the SUMMARY line (default true)",
    "print_legend - Print the legend above the tag dump (default true)",
    "tag_backend - software or mte (default software)",
    "exitcode - Exit code used when a violation is fatal (default 1)",
    "suppressions - Bug kind to suppress, repeatable",
  ]
  let mut out = "KHWASAN_OPTIONS:\n"
  for line in lines {
    out = out + "  " + line + "\n"
  }
  out
}
