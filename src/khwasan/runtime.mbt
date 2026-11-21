///|
/// The complete sanitizer state.
///
/// A single `Runtime` owns the tag map, the chunk registry, the quarantine,
/// the frame stack and the report log. Everything is reachable from the
/// package-level `rt`, and `reset` returns it to a pristine state so tests
/// can exercise independent scenarios.
pub struct Runtime {
  /// Parsed configuration.
  mut options : Options
  /// Tag of every tracked granule.
  mut tags : TagMap
  /// Chunks keyed by `alloc_beg`; freed records stay until their address is
  /// reused so that a stale pointer can still be explained.
  mut chunks : Map[Int64, Chunk]
  /// `user_beg` -> `alloc_beg`, for O(1) exact lookup.
  mut user_index : Map[Int64, Int64]
  /// Sorted `alloc_beg` values backing interior-pointer lookup.
  mut sorted_begs : Array[Int64]
  mut chunks_dirty : Bool
  /// Recycled allocation bases per span size.
  mut free_lists : Map[Int64, Array[Int64]]
  /// Global FIFO quarantine, oldest first.
  mut quarantine : Array[Chunk]
  mut quarantine_bytes : Int64
  /// Per-thread quarantine caches, drained into the global one.
  mut thread_quarantine : Map[Int32, Array[Chunk]]
  mut thread_quarantine_bytes : Map[Int32, Int64]
  /// Logical frame stack used for stack traces.
  mut frames : Array[Frame]
  /// Symbol table consulted when rendering frames.
  mut symbols : Map[Int64, Frame]
  /// Every report produced, in detection order.
  mut reports : Array[ErrorReport]
  /// Rendered report text, mirroring what went to the log.
  mut output : Array[String]
  mut error_callback : ((ErrorReport) -> Unit)?
  mut death_callback : (() -> Unit)?
  mut initialized : Bool
  /// `start_deactivated` style global switch.
  mut deactivated : Bool
  /// Reentrancy guard so reporting never recurses into the allocator.
  mut in_report : Bool
  /// True when the arm64 Memory Tagging Extension carries the tags.
  mut mte_enabled : Bool
  /// Tags that have been handed out at least once.
  mut used_tags : Array[Int32]
  mut stats : Stats
}

///|
/// Build a pristine runtime.
pub fn Runtime::new() -> Runtime {
  {
    options: Options::default(),
    tags: TagMap::new(DEFAULT_GRANULE_SIZE),
    chunks: Map([], capacity=8),
    user_index: Map([], capacity=8),
    sorted_begs: [],
    chunks_dirty: false,
    free_lists: Map([], capacity=8),
    quarantine: [],
    quarantine_bytes: 0L,
    thread_quarantine: Map([], capacity=8),
    thread_quarantine_bytes: Map([], capacity=8),
    frames: [],
    symbols: Map([], capacity=8),
    reports: [],
    output: [],
    error_callback: None,
    death_callback: None,
    initialized: false,
    deactivated: false,
    in_report: false,
    mte_enabled: false,
    used_tags: [],
    stats: Stats::new(),
  }
}

///|
/// The process-wide sanitizer instance.
let rt : Runtime = Runtime::new()

///|
/// The active runtime. Exposed so embedders can inspect state directly.
pub fn runtime() -> Runtime {
  rt
}

///|
/// Replace every part of the runtime with fresh state.
pub fn Runtime::reset(self : Runtime) -> Unit {
  let fresh = Runtime::new()
  self.options = fresh.options
  self.tags = fresh.tags
  self.chunks = fresh.chunks
  self.user_index = fresh.user_index
  self.sorted_begs = []
  self.chunks_dirty = false
  self.free_lists = fresh.free_lists
  self.quarantine = []
  self.quarantine_bytes = 0L
  self.thread_quarantine = Map([], capacity=8)
  self.thread_quarantine_bytes = Map([], capacity=8)
  self.frames = []
  self.symbols = Map([], capacity=8)
  self.reports = []
  self.output = []
  self.error_callback = None
  self.death_callback = None
  self.initialized = false
  self.deactivated = false
  self.in_report = false
  self.mte_enabled = false
  self.used_tags = []
  self.stats = Stats::new()
}

///|
/// Initialise the runtime once, honouring `KHWASAN_OPTIONS` from the
/// environment.
pub fn Runtime::init(self : Runtime) -> Unit raise OptionsError {
  if self.initialized {
    return
  }
  self.initialized = true
  match @env.get_env_var("KHWASAN_OPTIONS") {
    Some(text) => self.options.apply(text)
    None => ()
  }
  self.apply_backend()
  if self.options.verbosity > 0 {
    self.output.push(
      "KernelHWAddressSanitizer: initialized (tags=\{self.options.tag_bits} bits, granule=\{self.options.granule_size} bytes, backend=\{self.backend_name()})",
    )
  }
}

///|
/// Initialise with an explicit option string instead of the environment.
pub fn Runtime::init_with(
  self : Runtime,
  options : String,
) -> Unit raise OptionsError {
  if self.initialized {
    return
  }
  self.initialized = true
  self.options.apply(options)
  self.apply_backend()
}

///|
/// Pick the tag source the platform supports.
fn Runtime::apply_backend(self : Runtime) -> Unit {
  self.tags = TagMap::new(self.options.granule_size)
  if self.options.tag_backend_auto {
    if @nativemem.have_mte() && @nativemem.mte_enable() {
      self.mte_enabled = true
    } else {
      self.mte_enabled = false
    }
  } else {
    self.mte_enabled = self.options.tag_backend == HardwareMte &&
      @nativemem.have_mte() &&
      @nativemem.mte_enable()
  }
}

///|
/// Name of the tag source in use.
pub fn Runtime::backend_name(self : Runtime) -> String {
  if self.mte_enabled {
    "mte"
  } else {
    "software"
  }
}

///|
/// True once `init` has run.
pub fn Runtime::is_initialized(self : Runtime) -> Bool {
  self.initialized
}

///|
/// Ensure the runtime is initialised, ignoring option errors so that a bad
/// environment string cannot prevent the sanitizer from loading.
pub fn ensure_init() -> Unit {
  if rt.initialized {
    return
  }
  rt.init() catch {
    _ => rt.initialized = true
  }
}

///|
/// Read-only access to the configuration.
pub fn Runtime::options(self : Runtime) -> Options {
  self.options
}

///|
/// Read-only access to the tag map.
pub fn Runtime::tag_map(self : Runtime) -> TagMap {
  self.tags
}

///|
/// Read-only access to the counters.
pub fn Runtime::stats(self : Runtime) -> Stats {
  self.stats
}

///|
/// Every report produced so far.
pub fn Runtime::reports(self : Runtime) -> Array[ErrorReport] {
  self.reports
}

///|
/// Rendered report text produced so far.
pub fn Runtime::output(self : Runtime) -> Array[String] {
  self.output
}

///|
/// Install a callback invoked for every report.
pub fn Runtime::set_error_report_callback(
  self : Runtime,
  cb : (ErrorReport) -> Unit,
) -> Unit {
  self.error_callback = Some(cb)
}

///|
/// Install a callback invoked just before the runtime would terminate.
pub fn Runtime::set_death_callback(self : Runtime, cb : () -> Unit) -> Unit {
  self.death_callback = Some(cb)
}

///|
/// True when checks are currently switched off.
pub fn Runtime::is_deactivated(self : Runtime) -> Bool {
  self.deactivated
}

///|
/// Switch all checks on or off.
pub fn Runtime::set_deactivated(self : Runtime, value : Bool) -> Unit {
  self.deactivated = value
}

///|
/// Count one reallocation.
pub fn Runtime::count_realloc(self : Runtime) -> Unit {
  self.stats.n_realloc = self.stats.n_realloc + 1L
}

///|
/// Platform thread identifier of the calling thread.
pub fn current_tid() -> Int32 {
  @nativemem.tid().to_int()
}
