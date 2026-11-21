///|
/// Runtime configuration, mirroring the `MEMTAG_OPTIONS` flag surface.
///
/// The defaults follow the behaviour of the hardware memory tagging extension:
/// every allocation gets a random tag, freed memory is re-tagged so that stale
/// pointers are detected, and the first violation ends the program.
#derive(Debug)
pub(all) struct Options {
  /// Stop after the first error.
  mut halt_on_error : Bool
  /// Whether the allocator tags the memory it hands out.
  mut tag_in_malloc : Bool
  /// Whether `free` re-tags the memory it releases, so that stale pointers
  /// into freed memory are detected.
  mut tag_in_free : Bool
  /// Use random tags instead of a per-thread counter.
  mut random_tags : Bool
  /// Restrict the number of tag bits; 0 means "use the full four bits".
  mut tag_bits : Int32
  /// Verify the tail magic bytes at `free` time.
  mut check_tail_magic : Bool
  /// Number of heap (de)allocations remembered per thread.
  mut heap_history_size : Int32
  /// Number of stack frames remembered per thread.
  mut stack_history_size : Int32
  /// Bytes filled into freshly allocated memory.
  mut max_malloc_fill_size : Int32
  /// Fill byte for fresh allocations.
  mut malloc_fill_byte : Int32
  /// Bytes filled into freed memory.
  mut max_free_fill_size : Int32
  /// Fill byte for freed memory.
  mut free_fill_byte : Int32
  /// Log thread creation and destruction.
  mut verbose_threads : Bool
  /// Print the remaining threads in a report.
  mut print_live_threads_info : Bool
  /// Print allocator statistics at exit.
  mut print_stats : Bool
  /// Report destination: `stderr`, `stdout` or a file prefix.
  mut log_path : String
  /// Logging verbosity.
  mut verbosity : Int32
  /// Frames captured per allocation.
  mut malloc_context_size : Int32
  /// Exit code used when an error is reported.
  mut exitcode : Int32
  /// Print the one-line summary at the end of a report.
  mut print_summary : Bool
  /// Prefix stripped from source paths in reports.
  mut strip_path_prefix : String
  /// Report the free of a pointer the allocator does not own.
  mut detect_invalid_free : Bool
  /// Names of report kinds to suppress.
  mut suppressions : Array[String]
  mut help : Bool
  /// Left bound of the allocation bisection range, inclusive.
  mut malloc_bisect_left : Int64
  /// Right bound of the allocation bisection range, inclusive.
  mut malloc_bisect_right : Int64
  /// Print the allocations that fall into the bisection range.
  mut malloc_bisect_dump : Bool
  /// Disable the allocator's tagging entirely. Tagging can be re-enabled at
  /// runtime.
  mut disable_allocator_tagging : Bool
  /// Bytes of freed memory kept for the use-after-free report. Zero keeps
  /// every freed chunk.
  mut quarantine_size : Int64
  /// Mark a granule as mixed when a store covers only part of it. The
  /// hardware cannot do this, so the option is off by default.
  mut poison_on_partial_store : Bool
  /// Tag the memory the native allocator hands out, so that memory obtained
  /// through C interop carries a tag as well.
  mut intercept_native : Bool
}

///|
/// Upstream defaults.
pub fn Options::default() -> Options {
  {
    halt_on_error: true,
    tag_in_malloc: true,
    tag_in_free: true,
    random_tags: true,
    tag_bits: 0,
    check_tail_magic: true,
    heap_history_size: 1023,
    stack_history_size: 1024,
    max_malloc_fill_size: 0,
    malloc_fill_byte: 0xbe,
    max_free_fill_size: 0,
    free_fill_byte: 0x55,
    verbose_threads: false,
    print_live_threads_info: true,
    print_stats: false,
    log_path: "stderr",
    verbosity: 0,
    malloc_context_size: 30,
    exitcode: 1,
    print_summary: true,
    strip_path_prefix: "",
    detect_invalid_free: true,
    suppressions: [],
    help: false,
    malloc_bisect_left: 0L,
    malloc_bisect_right: 0L,
    malloc_bisect_dump: false,
    disable_allocator_tagging: false,
    quarantine_size: 0L,
    poison_on_partial_store: false,
    intercept_native: true,
  }
}

///|
/// The number of tag bits actually in use.
///
/// Upstream restricts the tag to `min(flag, kTagBits)` bits, and a tag of
/// zero is never generated.
pub fn Options::effective_tag_bits(self : Options) -> Int32 {
  if self.tag_bits > 0 && self.tag_bits < DEFAULT_TAG_BITS {
    self.tag_bits
  } else {
    DEFAULT_TAG_BITS
  }
}

///|
fn parse_bool(text : String) -> Bool? {
  match text {
    "1" | "true" | "yes" | "on" => Some(true)
    "0" | "false" | "no" | "off" => Some(false)
    _ => None
  }
}

///|
fn parse_int(text : String) -> Int32? {
  match parse_int64(text) {
    Some(v) =>
      if v > 2147483647L || v < -2147483648L {
        None
      } else {
        Some(v.to_int())
      }
    None => None
  }
}

///|
fn parse_int64(text : String) -> Int64? {
  let trimmed = text.trim()
  if trimmed == "" {
    return None
  }
  let mut value = 0L
  let mut negative = false
  let mut i = 0
  if trimmed[0] == '-' {
    negative = true
    i = 1
  } else if trimmed[0] == '+' {
    i = 1
  }
  if i >= trimmed.length() {
    return None
  }
  while i < trimmed.length() {
    let c = trimmed[i].to_int()
    if c < 48 || c > 57 {
      return None
    }
    value = value * 10L + (c - 48).to_int64()
    if value > 9223372036854775807L {
      return None
    }
    i = i + 1
  }
  if negative {
    Some(-value)
  } else {
    Some(value)
  }
}

///|
/// Raised when a `MEMTAG_OPTIONS` string cannot be understood.
pub(all) suberror OptionsError {
  OptionsError(String)
}

///|
/// Apply a single `key=value` pair. Returns false for an unknown key.
pub fn Options::set(
  self : Options,
  key : String,
  value : String,
) -> Bool raise OptionsError {
  let bool_val = parse_bool(value)
  let int_val = parse_int(value)
  let int64_val = parse_int64(value)
  fn need_bool() -> Bool raise OptionsError {
    match bool_val {
      Some(b) => b
      None =>
        raise OptionsError("invalid boolean value '\{value}' for '\{key}'")
    }
  }
  fn need_int() -> Int32 raise OptionsError {
    match int_val {
      Some(n) => n
      None =>
        raise OptionsError("invalid integer value '\{value}' for '\{key}'")
    }
  }
  fn need_int64() -> Int64 raise OptionsError {
    match int64_val {
      Some(n) => n
      None =>
        raise OptionsError("invalid integer value '\{value}' for '\{key}'")
    }
  }
  match key {
    "halt_on_error" => self.halt_on_error = need_bool()
    "tag_in_malloc" => self.tag_in_malloc = need_bool()
    "tag_in_free" => self.tag_in_free = need_bool()
    "random_tags" => self.random_tags = need_bool()
    "tag_bits" => self.tag_bits = need_int()
    "check_tail_magic" => self.check_tail_magic = need_bool()
    "heap_history_size" => self.heap_history_size = need_int()
    "stack_history_size" => self.stack_history_size = need_int()
    "max_malloc_fill_size" => self.max_malloc_fill_size = need_int()
    "malloc_fill_byte" => self.malloc_fill_byte = need_int()
    "max_free_fill_size" => self.max_free_fill_size = need_int()
    "free_fill_byte" => self.free_fill_byte = need_int()
    "verbose_threads" => self.verbose_threads = need_bool()
    "print_live_threads_info" => self.print_live_threads_info = need_bool()
    "print_stats" => self.print_stats = need_bool()
    "log_path" => self.log_path = value
    "verbosity" => self.verbosity = need_int()
    "malloc_context_size" => self.malloc_context_size = need_int()
    "exitcode" => self.exitcode = need_int()
    "print_summary" => self.print_summary = need_bool()
    "strip_path_prefix" => self.strip_path_prefix = value
    "detect_invalid_free" => self.detect_invalid_free = need_bool()
    "suppress" => self.suppressions.push(value)
    "help" => self.help = need_bool()
    "malloc_bisect_left" => self.malloc_bisect_left = need_int64()
    "malloc_bisect_right" => self.malloc_bisect_right = need_int64()
    "malloc_bisect_dump" => self.malloc_bisect_dump = need_bool()
    "disable_allocator_tagging" => self.disable_allocator_tagging = need_bool()
    "quarantine_size" => self.quarantine_size = need_int64()
    "poison_on_partial_store" => self.poison_on_partial_store = need_bool()
    "intercept_native" => self.intercept_native = need_bool()
    _ => return false
  }
  true
}

///|
/// Parse a colon-separated `MEMTAG_OPTIONS` string.
pub fn Options::parse(text : String) -> Options raise OptionsError {
  let opts = Options::default()
  opts.apply(text)
  opts
}

///|
/// Apply a colon-separated option string onto an existing configuration.
pub fn Options::apply(self : Options, text : String) -> Unit raise OptionsError {
  if text.trim() == "" {
    return
  }
  for part in text.split(":") {
    let item = part.trim().to_owned()
    if item == "" {
      continue
    }
    let eq = item.find("=")
    let (key, value) = match eq {
      Some(i) => (item[:i].trim().to_owned(), item[i + 1:].trim().to_owned())
      None => (item, "1")
    }
    if !self.set(key, value) {
      raise OptionsError("unknown flag '\{key}'")
    }
  }
  self.validate()
}

///|
/// Reject combinations that the hardware would also refuse.
pub fn Options::validate(self : Options) -> Unit raise OptionsError {
  if self.tag_bits < 0 || self.tag_bits > DEFAULT_TAG_BITS {
    raise OptionsError("tag_bits must be between 0 and \{DEFAULT_TAG_BITS}")
  }
  if self.heap_history_size < 0 {
    raise OptionsError("heap_history_size must be non-negative")
  }
  if self.stack_history_size < 0 {
    raise OptionsError("stack_history_size must be non-negative")
  }
  if self.malloc_context_size < 0 {
    raise OptionsError("malloc_context_size must be non-negative")
  }
  if self.quarantine_size < 0L {
    raise OptionsError("quarantine_size must be non-negative")
  }
}

///|
/// True when reports of `kind` should be suppressed.
pub fn Options::is_suppressed(self : Options, kind : BugKind) -> Bool {
  let name = kind.name()
  for pattern in self.suppressions {
    if pattern == name || pattern == "*" {
      return true
    }
  }
  false
}

///|
/// The `help=1` listing, in upstream's `key: description (default)` shape.
pub fn Options::help_text() -> String {
  let lines : Array[String] = [
    "Available flags for MEMTAG_OPTIONS (colon separated key=value):", "  halt_on_error - Stop after the first error (default true)",
    "  tag_in_malloc - Tag the memory the allocator hands out (default true)", "  tag_in_free - Re-tag freed memory so stale pointers are caught (default true)",
    "  random_tags - Use random tags instead of a per-thread counter (default true)",
    "  tag_bits - Restrict the number of tag bits, 0 means all (default 0)", "  check_tail_magic - Verify tail magic at free time (default true)",
    "  heap_history_size - Heap (de)allocations remembered per thread (default 1023)",
    "  stack_history_size - Stack frames remembered per thread (default 1024)", "  max_malloc_fill_size - Bytes filled on allocation (default 0)",
    "  malloc_fill_byte - Fill byte for fresh allocations (default 0xbe)", "  max_free_fill_size - Bytes filled on free (default 0)",
    "  free_fill_byte - Fill byte for freed memory (default 0x55)", "  verbose_threads - Log thread creation and destruction (default false)",
    "  print_live_threads_info - Print the remaining threads in a report (default true)",
    "  print_stats - Print allocator statistics at exit (default false)", "  log_path - Report destination, 'stderr' or a file prefix (default stderr)",
    "  verbosity - Logging verbosity (default 0)", "  malloc_context_size - Frames captured per allocation (default 30)",
    "  exitcode - Process exit code on error (default 1)", "  print_summary - Print the one-line summary at the end of a report (default true)",
    "  strip_path_prefix - Prefix stripped from source paths in reports (default empty)",
    "  detect_invalid_free - Report frees of foreign pointers (default true)", "  suppress - Suppress a report kind; repeatable (default none)",
    "  help - Print this listing (default false)", "  malloc_bisect_left - Left bound of the allocation bisection range (default 0)",
    "  malloc_bisect_right - Right bound of the allocation bisection range (default 0)",
    "  malloc_bisect_dump - Print the allocations inside the bisection range (default false)",
    "  disable_allocator_tagging - Disable the allocator's tagging (default false)",
    "  quarantine_size - Bytes of freed memory kept, 0 keeps everything (default 0)",
    "  poison_on_partial_store - Mark a granule mixed after a partial store (default false)",
    "  intercept_native - Tag the memory of the native allocator (default true)",
  ]
  lines.join("\n")
}
