///|
/// Runtime configuration, mirroring the `ASAN_OPTIONS` flag surface of
/// compiler-rt. Defaults match upstream ASan on Linux/x86-64.
#derive(Debug)
pub(all) struct Options {
  mut quarantine_size_mb : Int32
  mut thread_local_quarantine_size_kb : Int32
  mut redzone : Int32
  mut max_redzone : Int32
  mut halt_on_error : Bool
  mut abort_on_error : Bool
  mut detect_leaks : Bool
  mut leak_check_at_exit : Bool
  mut allocator_may_return_null : Bool
  mut allow_user_segv_handler : Bool
  mut use_sigaltstack : Bool
  mut detect_stack_use_after_return : Bool
  mut detect_stack_use_after_scope : Bool
  mut check_initialization_order : Bool
  mut strict_init_order : Bool
  mut detect_invalid_pointer_pairs : Int32
  mut strict_string_checks : Bool
  mut detect_odr_violation : Int32
  mut intercept_tls_get_addr : Bool
  mut replace_intrin : Bool
  mut replace_str : Bool
  mut detect_container_overflow : Bool
  mut alloc_dealloc_mismatch : Bool
  mut new_delete_type_mismatch : Bool
  mut max_malloc_fill_size : Int32
  mut malloc_fill_byte : Int32
  mut free_fill_byte : Int32
  mut max_free_fill_size : Int32
  mut malloc_context_size : Int32
  mut log_path : String
  mut verbosity : Int32
  mut strip_path_prefix : String
  mut symbolize : Bool
  mut external_symbolizer_path : String
  mut fast_unwind_on_fatal : Bool
  mut fast_unwind_on_check : Bool
  mut fast_unwind_on_malloc : Bool
  mut handle_segv : Bool
  mut handle_sigbus : Bool
  mut handle_sigill : Bool
  mut handle_abort : Bool
  mut handle_sigfpe : Bool
  mut print_summary : Bool
  mut print_legend : Bool
  mut print_stats : Bool
  mut print_module_map : Int32
  mut print_cmdline : Bool
  mut atexit : Bool
  mut sleep_before_dying : Int32
  mut sleep_after_init : Int32
  mut mmap_limit_mb : Int32
  mut hard_rss_limit_mb : Int32
  mut soft_rss_limit_mb : Int32
  mut heap_profile : Bool
  mut unmap_shadow_on_exit : Bool
  mut protect_shadow_gap : Bool
  mut no_huge_pages_for_shadow : Bool
  mut full_address_space : Bool
  mut poison_heap : Bool
  mut poison_stack : Bool
  mut poison_globals : Bool
  mut poison_partial : Bool
  mut poison_array_cookie : Bool
  mut allow_reexec : Bool
  mut start_deactivated : Bool
  mut exitcode : Int32
  mut log_to_syslog : Bool
  mut color : String
  mut help : Bool
  mut min_uar_stack_size_log : Int32
  mut max_uar_stack_size_log : Int32
  mut uar_noreplace : Bool
  mut detect_leaks_suppressed : Bool
  mut resolution : Int32
  /// LeakSanitizer: scan thread stacks for root pointers.
  mut lsan_use_stacks : Bool
  /// LeakSanitizer: scan registered globals for root pointers.
  mut lsan_use_globals : Bool
  /// LeakSanitizer: scan thread-local storage for root pointers.
  mut lsan_use_tls : Bool
  /// LeakSanitizer: stop after this many leaks (0 = unlimited).
  mut lsan_max_leaks : Int32
  /// LeakSanitizer: report individual leaked objects, not just totals.
  mut lsan_report_objects : Bool
  /// LeakSanitizer: process exit code when leaks are found.
  mut lsan_exitcode : Int32
  /// Print how many reports each suppression rule matched.
  mut print_suppressions : Bool
  /// Substring patterns matched against allocation stack frames.
  mut leak_suppressions : Array[String]
  /// Names of report kinds to suppress, matched against `BugKind::name`.
  mut suppressions : Array[String]
  /// Extra option files pulled in through `include` / `include_if_exists`.
  mut included_files : Array[String]
}

///|
/// Upstream defaults.
pub fn Options::default() -> Options {
  {
    quarantine_size_mb: 256,
    thread_local_quarantine_size_kb: 1024,
    redzone: 16,
    max_redzone: 2048,
    halt_on_error: true,
    abort_on_error: false,
    detect_leaks: true,
    leak_check_at_exit: true,
    allocator_may_return_null: false,
    allow_user_segv_handler: false,
    use_sigaltstack: true,
    detect_stack_use_after_return: false,
    detect_stack_use_after_scope: true,
    check_initialization_order: false,
    strict_init_order: false,
    detect_invalid_pointer_pairs: 0,
    strict_string_checks: false,
    detect_odr_violation: 2,
    intercept_tls_get_addr: true,
    replace_intrin: true,
    replace_str: true,
    detect_container_overflow: true,
    alloc_dealloc_mismatch: true,
    new_delete_type_mismatch: true,
    max_malloc_fill_size: 4096,
    malloc_fill_byte: 0xbe,
    free_fill_byte: 0x55,
    max_free_fill_size: 0,
    malloc_context_size: 30,
    log_path: "stderr",
    verbosity: 0,
    strip_path_prefix: "",
    symbolize: true,
    external_symbolizer_path: "",
    fast_unwind_on_fatal: false,
    fast_unwind_on_check: false,
    fast_unwind_on_malloc: true,
    handle_segv: true,
    handle_sigbus: true,
    handle_sigill: false,
    handle_abort: false,
    handle_sigfpe: true,
    print_summary: true,
    print_legend: true,
    print_stats: false,
    print_module_map: 0,
    print_cmdline: false,
    atexit: false,
    sleep_before_dying: 0,
    sleep_after_init: 0,
    mmap_limit_mb: 0,
    hard_rss_limit_mb: 0,
    soft_rss_limit_mb: 0,
    heap_profile: false,
    unmap_shadow_on_exit: false,
    protect_shadow_gap: true,
    no_huge_pages_for_shadow: true,
    full_address_space: false,
    poison_heap: true,
    poison_stack: true,
    poison_globals: true,
    poison_partial: true,
    poison_array_cookie: true,
    allow_reexec: true,
    start_deactivated: false,
    exitcode: 1,
    log_to_syslog: false,
    color: "auto",
    help: false,
    min_uar_stack_size_log: 20,
    max_uar_stack_size_log: 20,
    uar_noreplace: false,
    detect_leaks_suppressed: true,
    resolution: 0,
    lsan_use_stacks: true,
    lsan_use_globals: true,
    lsan_use_tls: true,
    lsan_max_leaks: 0,
    lsan_report_objects: false,
    lsan_exitcode: 23,
    print_suppressions: false,
    leak_suppressions: [],
    suppressions: [],
    included_files: [],
  }
}

///|
/// Total quarantine capacity in bytes.
pub fn Options::quarantine_bytes(self : Options) -> Int64 {
  self.quarantine_size_mb.to_int64() * 1024L * 1024L
}

///|
/// Per-thread quarantine capacity in bytes.
pub fn Options::thread_local_quarantine_bytes(self : Options) -> Int64 {
  self.thread_local_quarantine_size_kb.to_int64() * 1024L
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
    // Accumulate in Int64 and reject out-of-range values instead of letting
    // Int32 wrap around and silently accept a garbage option value.
    if value > 2147483648L {
      return None
    }
    i = i + 1
  }
  if negative {
    Some((-value).to_int())
  } else {
    if value > 2147483647L {
      return None
    }
    Some(value.to_int())
  }
}

///|
/// Raised when an `ASAN_OPTIONS` string cannot be understood.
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
  match key {
    "quarantine_size_mb" => self.quarantine_size_mb = need_int()
    "quarantine_size" => self.quarantine_size_mb = need_int() / (1024 * 1024)
    "thread_local_quarantine_size_kb" =>
      self.thread_local_quarantine_size_kb = need_int()
    "redzone" => self.redzone = need_int()
    "max_redzone" => self.max_redzone = need_int()
    "halt_on_error" => self.halt_on_error = need_bool()
    "abort_on_error" => self.abort_on_error = need_bool()
    "detect_leaks" => self.detect_leaks = need_bool()
    "leak_check_at_exit" => self.leak_check_at_exit = need_bool()
    "allocator_may_return_null" => self.allocator_may_return_null = need_bool()
    "allow_user_segv_handler" => self.allow_user_segv_handler = need_bool()
    "use_sigaltstack" => self.use_sigaltstack = need_bool()
    "detect_stack_use_after_return" =>
      self.detect_stack_use_after_return = need_bool()
    "detect_stack_use_after_scope" =>
      self.detect_stack_use_after_scope = need_bool()
    "check_initialization_order" =>
      self.check_initialization_order = need_bool()
    "strict_init_order" => self.strict_init_order = need_bool()
    "detect_invalid_pointer_pairs" =>
      self.detect_invalid_pointer_pairs = need_int()
    "strict_string_checks" => self.strict_string_checks = need_bool()
    "detect_odr_violation" => self.detect_odr_violation = need_int()
    "intercept_tls_get_addr" => self.intercept_tls_get_addr = need_bool()
    "replace_intrin" => self.replace_intrin = need_bool()
    "replace_str" => self.replace_str = need_bool()
    "detect_container_overflow" => self.detect_container_overflow = need_bool()
    "alloc_dealloc_mismatch" => self.alloc_dealloc_mismatch = need_bool()
    "new_delete_type_mismatch" => self.new_delete_type_mismatch = need_bool()
    "max_malloc_fill_size" => self.max_malloc_fill_size = need_int()
    "malloc_fill_byte" => self.malloc_fill_byte = need_int()
    "free_fill_byte" => self.free_fill_byte = need_int()
    "max_free_fill_size" => self.max_free_fill_size = need_int()
    "malloc_context_size" => self.malloc_context_size = need_int()
    "log_path" => self.log_path = value
    "verbosity" => self.verbosity = need_int()
    "strip_path_prefix" => self.strip_path_prefix = value
    "symbolize" => self.symbolize = need_bool()
    "external_symbolizer_path" => self.external_symbolizer_path = value
    "fast_unwind_on_fatal" => self.fast_unwind_on_fatal = need_bool()
    "fast_unwind_on_check" => self.fast_unwind_on_check = need_bool()
    "fast_unwind_on_malloc" => self.fast_unwind_on_malloc = need_bool()
    "handle_segv" => self.handle_segv = need_bool()
    "handle_sigbus" => self.handle_sigbus = need_bool()
    "handle_sigill" => self.handle_sigill = need_bool()
    "handle_abort" => self.handle_abort = need_bool()
    "handle_sigfpe" => self.handle_sigfpe = need_bool()
    "print_summary" => self.print_summary = need_bool()
    "print_legend" => self.print_legend = need_bool()
    "print_stats" => self.print_stats = need_bool()
    "print_module_map" => self.print_module_map = need_int()
    "print_cmdline" => self.print_cmdline = need_bool()
    "atexit" => self.atexit = need_bool()
    "sleep_before_dying" => self.sleep_before_dying = need_int()
    "sleep_after_init" => self.sleep_after_init = need_int()
    "mmap_limit_mb" => self.mmap_limit_mb = need_int()
    "hard_rss_limit_mb" => self.hard_rss_limit_mb = need_int()
    "soft_rss_limit_mb" => self.soft_rss_limit_mb = need_int()
    "heap_profile" => self.heap_profile = need_bool()
    "unmap_shadow_on_exit" => self.unmap_shadow_on_exit = need_bool()
    "protect_shadow_gap" => self.protect_shadow_gap = need_bool()
    "no_huge_pages_for_shadow" => self.no_huge_pages_for_shadow = need_bool()
    "full_address_space" => self.full_address_space = need_bool()
    "poison_heap" => self.poison_heap = need_bool()
    "poison_stack" => self.poison_stack = need_bool()
    "poison_globals" => self.poison_globals = need_bool()
    "poison_partial" => self.poison_partial = need_bool()
    "poison_array_cookie" => self.poison_array_cookie = need_bool()
    "allow_reexec" => self.allow_reexec = need_bool()
    "start_deactivated" => self.start_deactivated = need_bool()
    "exitcode" => self.exitcode = need_int()
    "log_to_syslog" => self.log_to_syslog = need_bool()
    "color" => self.color = value
    "help" => self.help = need_bool()
    "min_uar_stack_size_log" => self.min_uar_stack_size_log = need_int()
    "max_uar_stack_size_log" => self.max_uar_stack_size_log = need_int()
    "uar_noreplace" => self.uar_noreplace = need_bool()
    "resolution" => self.resolution = need_int()
    "suppress" => self.suppressions.push(value)
    "use_stacks" => self.lsan_use_stacks = need_bool()
    "use_globals" => self.lsan_use_globals = need_bool()
    "use_tls" => self.lsan_use_tls = need_bool()
    "max_leaks" => self.lsan_max_leaks = need_int()
    "report_objects" => self.lsan_report_objects = need_bool()
    "leak_exitcode" => self.lsan_exitcode = need_int()
    "print_suppressions" => self.print_suppressions = need_bool()
    "leak_suppressions" | "suppressions" =>
      for piece in value.split(",") {
        let pattern = piece.trim().to_string()
        if pattern != "" {
          self.leak_suppressions.push(pattern)
        }
      }
    "include" | "include_if_exists" => self.included_files.push(value)
    _ => return false
  }
  true
}

///|
/// Parse a colon-separated `ASAN_OPTIONS` string.
///
/// Unknown keys are rejected the way upstream ASan rejects them, so typos in a
/// deployment's option string surface immediately instead of silently disabling
/// a check.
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
    let item = part.trim().to_string()
    if item == "" {
      continue
    }
    let eq = item.find("=")
    let (key, value) = match eq {
      Some(i) => (item[:i].trim().to_string(), item[i + 1:].trim().to_string())
      None => (item, "1")
    }
    if !self.set(key, value) {
      raise OptionsError("unknown flag '\{key}'")
    }
  }
  self.validate()
}

///|
/// Reject combinations that upstream ASan also refuses.
pub fn Options::validate(self : Options) -> Unit raise OptionsError {
  if self.redzone < 16 {
    raise OptionsError("redzone must be at least 16")
  }
  if self.max_redzone < self.redzone {
    raise OptionsError("max_redzone must be >= redzone")
  }
  if self.max_redzone > 1 << 16 {
    raise OptionsError("max_redzone must be <= 65536")
  }
  if self.quarantine_size_mb < 0 {
    raise OptionsError("quarantine_size_mb must be non-negative")
  }
  if self.malloc_context_size < 0 || self.malloc_context_size > 1 << 20 {
    raise OptionsError("malloc_context_size out of range")
  }
  if self.max_uar_stack_size_log < self.min_uar_stack_size_log {
    raise OptionsError(
      "max_uar_stack_size_log must be >= min_uar_stack_size_log",
    )
  }
  if self.min_uar_stack_size_log < 10 || self.max_uar_stack_size_log > 28 {
    raise OptionsError("uar stack size log out of range")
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
    "Available flags for ASAN_OPTIONS (colon separated key=value):", "  quarantine_size_mb - Size of thread-local quarantine in MiB (default 256)",
    "  thread_local_quarantine_size_kb - Per-thread quarantine chunk in KiB (default 1024)",
    "  redzone - Minimum redzone size in bytes (default 16)", "  max_redzone - Maximum redzone size in bytes (default 2048)",
    "  halt_on_error - Stop after the first error (default true)", "  abort_on_error - Abort instead of exiting on error (default false)",
    "  detect_leaks - Enable LeakSanitizer (default true)", "  leak_check_at_exit - Run a leak check during shutdown (default true)",
    "  allocator_may_return_null - Return null instead of reporting OOM (default false)",
    "  detect_stack_use_after_return - Enable fake stack (default false)", "  detect_stack_use_after_scope - Poison locals at scope exit (default true)",
    "  check_initialization_order - Detect global init order fiascos (default false)",
    "  strict_init_order - Assume globals initialize in registration order (default false)",
    "  detect_invalid_pointer_pairs - Level of pointer pair validation (default 0)",
    "  strict_string_checks - Check that string arguments are NUL terminated (default false)",
    "  detect_odr_violation - ODR violation detection level (default 2)", "  replace_intrin - Intercept memcpy/memset/memmove (default true)",
    "  replace_str - Intercept strlen/strcmp/strncmp and friends (default true)",
    "  detect_container_overflow - Honour container annotations (default true)",
    "  alloc_dealloc_mismatch - Report malloc/delete mismatches (default true)",
    "  new_delete_type_mismatch - Report sized delete mismatches (default true)",
    "  max_malloc_fill_size - Bytes filled on allocation (default 4096)", "  malloc_fill_byte - Fill byte for fresh allocations (default 0xbe)",
    "  free_fill_byte - Fill byte for freed memory (default 0x55)", "  max_free_fill_size - Bytes filled on free (default 0)",
    "  malloc_context_size - Frames captured per allocation (default 30)", "  log_path - Report destination, 'stderr' or a file prefix (default stderr)",
    "  verbosity - Logging verbosity (default 0)", "  strip_path_prefix - Prefix stripped from source paths (default empty)",
    "  symbolize - Symbolize reports (default true)", "  external_symbolizer_path - Path to an external symbolizer (default empty)",
    "  fast_unwind_on_fatal - Use fast unwinding for fatal errors (default false)",
    "  fast_unwind_on_check - Use fast unwinding for checks (default false)", "  fast_unwind_on_malloc - Use fast unwinding for allocations (default true)",
    "  handle_segv - Install a SEGV handler (default true)", "  handle_sigbus - Install a SIGBUS handler (default true)",
    "  handle_sigill - Install a SIGILL handler (default false)", "  handle_abort - Install a SIGABRT handler (default false)",
    "  handle_sigfpe - Install a SIGFPE handler (default true)", "  print_summary - Print the one-line summary (default true)",
    "  print_legend - Print the shadow byte legend (default true)", "  print_stats - Print allocator statistics at exit (default false)",
    "  print_module_map - Module map verbosity (default 0)", "  print_cmdline - Print the command line in reports (default false)",
    "  atexit - Print a message at exit (default false)", "  sleep_before_dying - Seconds to sleep before dying (default 0)",
    "  sleep_after_init - Seconds to sleep after init (default 0)", "  mmap_limit_mb - Limit on mmap'd memory in MiB (default unlimited)",
    "  hard_rss_limit_mb - Hard RSS limit in MiB (default 0)", "  soft_rss_limit_mb - Soft RSS limit in MiB (default 0)",
    "  heap_profile - Enable heap profiling (default false)", "  unmap_shadow_on_exit - Unmap shadow at exit (default false)",
    "  protect_shadow_gap - Protect the shadow gap (default true)", "  no_huge_pages_for_shadow - Disable huge pages for shadow (default true)",
    "  full_address_space - Sanitize the full address space (default false)", "  poison_heap - Poison heap redzones (default true)",
    "  poison_stack - Poison stack redzones (default true)", "  poison_globals - Poison global redzones (default true)",
    "  poison_partial - Poison partial granules precisely (default true)", "  poison_array_cookie - Poison array cookies (default true)",
    "  allow_user_segv_handler - Let user SEGV handlers run first (default false)",
    "  use_sigaltstack - Use an alternate signal stack (default true)", "  allow_reexec - Allow re-execution for symbolization (default true)",
    "  start_deactivated - Start with checks disabled (default false)", "  exitcode - Process exit code on error (default 1)",
    "  log_to_syslog - Also send reports to syslog (default false)", "  color - Colourise reports: auto/always/never (default auto)",
    "  min_uar_stack_size_log - log2 of the smallest fake stack (default 20)", "  max_uar_stack_size_log - log2 of the largest fake stack (default 20)",
    "  uar_noreplace - Never reuse fake stack frames (default false)", "  suppress - Suppress a report kind; repeatable (default none)",
    "  include - Read additional options from a file; repeatable", "  help - Print this listing (default false)",
  ]
  lines.join("\n")
}
