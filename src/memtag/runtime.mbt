///|
/// Allocator and runtime counters, printed by `print_stats=1`.
#derive(Debug)
pub(all) struct Stats {
  mut n_malloc : Int64
  mut n_free : Int64
  mut n_errors : Int64
  mut live_bytes : Int64
  mut peak_live_bytes : Int64
  mut total_allocated_bytes : Int64
  mut n_tag_mismatches : Int64
  mut n_poisoned_granules : Int64
}

///|
/// Create a zeroed statistics block.
pub fn Stats::new() -> Stats {
  {
    n_malloc: 0L,
    n_free: 0L,
    n_errors: 0L,
    live_bytes: 0L,
    peak_live_bytes: 0L,
    total_allocated_bytes: 0L,
    n_tag_mismatches: 0L,
    n_poisoned_granules: 0L,
  }
}

///|
/// The complete sanitizer state.
///
/// A single `Runtime` owns the tag shadow, the address space, the allocator,
/// the thread and global registries and the collected reports. Everything is
/// reachable from the package-level `rt`, and `reset` returns it to a pristine
/// state so tests can exercise independent scenarios.
pub struct Runtime {
  /// Parsed configuration.
  mut options : Options
  /// Tag shadow memory.
  mut shadow : TagShadow
  /// The application address space.
  mut mem : VirtualMemory
  /// Chunks keyed by their user-visible start.
  mut chunks : Map[Int64, Chunk]
  /// `user_beg` -> `user_beg`, for O(1) exact lookup.
  mut user_index : Map[Int64, Int64]
  /// Sorted `user_beg` values backing interior-pointer lookup.
  mut sorted_begs : Array[Int64]
  mut chunks_dirty : Bool
  /// Bump cursor inside the allocator space.
  mut next_alloc : Int64
  /// Freed chunks that are still kept around for the use-after-free report.
  mut quarantine : Array[Int64]
  /// Bytes held by the quarantine.
  mut quarantine_bytes : Int64
  /// Granules that a partial store left in a mixed state.
  mut poisoned : Map[Int64, Int32]
  /// The tag of the most recent allocation, so that two neighbouring
  /// allocations rarely share a tag.
  mut last_alloc_tag : Int32
  /// Registered threads.
  mut threads : Map[Int32, ThreadInfo]
  mut next_unique_thread_id : Int64
  /// Logical frame stack used for traces.
  mut frames : Array[Frame]
  /// Symbol table consulted when rendering frames.
  mut symbols : Map[Int64, Frame]
  /// Registered globals.
  mut globals : Map[Int64, GlobalDesc]
  /// Sorted global starts for interior-pointer lookup.
  mut sorted_globals : Array[Int64]
  mut globals_dirty : Bool
  /// Bump cursor inside the globals region.
  mut next_global_region : Int64
  /// Instrumented stack frames keyed by their base address.
  mut stack_frames : Map[Int64, StackFrameDesc]
  /// Sorted frame bases for interior-pointer lookup.
  mut sorted_frames : Array[Int64]
  mut frames_dirty : Bool
  /// Bump cursor inside the stack region.
  mut next_stack_region : Int64
  /// Every report produced, in detection order.
  mut reports : Array[ErrorReport]
  /// Rendered report text.
  mut output : Array[String]
  mut error_callback : ((ErrorReport) -> Unit)?
  mut death_callback : (() -> Unit)?
  mut initialized : Bool
  /// Reentrancy guard so reporting never recurses into the allocator.
  mut in_report : Bool
  mut stats : Stats
  /// True while the allocator is allowed to tag memory.
  mut allocator_tagging_enabled : Bool
  /// The tail magic, as upstream's global `tail_magic` array.
  tail_magic : FixedArray[Byte]
}

///|
/// Build a pristine runtime over the given address-space mode.
pub fn Runtime::new(mode : MemoryMode) -> Runtime {
  {
    options: Options::default(),
    shadow: TagShadow::new(),
    mem: VirtualMemory::new(mode),
    chunks: Map([]),
    user_index: Map([]),
    sorted_begs: [],
    chunks_dirty: false,
    next_alloc: ALLOCATOR_SPACE,
    quarantine: [],
    quarantine_bytes: 0L,
    poisoned: Map([]),
    last_alloc_tag: 0,
    threads: Map([]),
    next_unique_thread_id: 1L,
    frames: [],
    symbols: Map([]),
    globals: Map([]),
    sorted_globals: [],
    globals_dirty: false,
    next_global_region: HIGH_MEM_BEG,
    stack_frames: Map([]),
    sorted_frames: [],
    frames_dirty: false,
    next_stack_region: HIGH_MEM_BEG,
    reports: [],
    output: [],
    error_callback: None,
    death_callback: None,
    initialized: false,
    in_report: false,
    stats: Stats::new(),
    allocator_tagging_enabled: true,
    tail_magic: make_tail_magic(0x5eed1L),
  }
}

///|
/// The process-wide sanitizer instance.
let rt : Runtime = Runtime::new(Portable)

///|
/// The active runtime. Exposed so embedders can inspect state directly.
pub fn runtime() -> Runtime {
  rt
}

///|
/// Replace every part of the runtime with fresh state, keeping the
/// address-space mode.
pub fn Runtime::reset(self : Runtime) -> Unit {
  let mode = self.mem.mode()
  let fresh = Runtime::new(mode)
  self.options = fresh.options
  self.shadow = fresh.shadow
  self.mem = fresh.mem
  self.chunks = fresh.chunks
  self.user_index = fresh.user_index
  self.sorted_begs = fresh.sorted_begs
  self.chunks_dirty = false
  self.next_alloc = fresh.next_alloc
  self.quarantine = fresh.quarantine
  self.quarantine_bytes = 0L
  self.poisoned = fresh.poisoned
  self.last_alloc_tag = 0
  self.threads = fresh.threads
  self.next_unique_thread_id = 1L
  self.frames = fresh.frames
  self.symbols = fresh.symbols
  self.globals = fresh.globals
  self.sorted_globals = fresh.sorted_globals
  self.globals_dirty = false
  self.next_global_region = fresh.next_global_region
  self.stack_frames = fresh.stack_frames
  self.sorted_frames = fresh.sorted_frames
  self.frames_dirty = false
  self.next_stack_region = fresh.next_stack_region
  self.reports = fresh.reports
  self.output = fresh.output
  self.error_callback = None
  self.death_callback = None
  self.initialized = false
  self.in_report = false
  self.stats = fresh.stats
  self.allocator_tagging_enabled = true
}

///|
/// Initialise the runtime once, honouring `MEMTAG_OPTIONS` from the
/// environment.
pub fn Runtime::init(self : Runtime) -> Unit raise OptionsError {
  if self.initialized {
    return
  }
  self.initialized = true
  match @env.get_env_var("MEMTAG_OPTIONS") {
    Some(text) => self.options.apply(text)
    None => ()
  }
  if self.options.disable_allocator_tagging {
    self.allocator_tagging_enabled = false
  }
  @nativemem.set_native_tagging(
    if self.options.intercept_native {
      1
    } else {
      0
    },
  )
  ignore(self.register_current_thread())
  if self.options.verbosity > 0 {
    self.output.push("MemTagSanitizer: initialized (mode=\{self.mem.mode()})")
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
  if self.options.disable_allocator_tagging {
    self.allocator_tagging_enabled = false
  }
  @nativemem.set_native_tagging(
    if self.options.intercept_native {
      1
    } else {
      0
    },
  )
  ignore(self.register_current_thread())
}

///|
/// True once `init` has run.
pub fn Runtime::is_initialized(self : Runtime) -> Bool {
  self.initialized
}

///|
/// Ensure the runtime is initialised, ignoring option errors so that a bad
/// environment string cannot prevent the sanitizer from loading.
fn ensure_init() -> Unit {
  if rt.initialized {
    return
  }
  rt.init() catch {
    _ => rt.initialized = true
  }
  ignore(rt.register_current_thread())
}

///|
/// Read-only access to the configuration.
pub fn Runtime::options(self : Runtime) -> Options {
  self.options
}

///|
/// Read-only access to the tag shadow.
pub fn Runtime::shadow(self : Runtime) -> TagShadow {
  self.shadow
}

///|
/// Read-only access to the address space.
pub fn Runtime::memory(self : Runtime) -> VirtualMemory {
  self.mem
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
/// True when the allocator is currently allowed to tag memory.
pub fn Runtime::allocator_tagging_enabled(self : Runtime) -> Bool {
  self.allocator_tagging_enabled
}

///|
/// Enable allocator tagging, as `__mt_enable_allocator_tagging` does.
pub fn Runtime::enable_allocator_tagging(self : Runtime) -> Unit {
  self.allocator_tagging_enabled = true
}

///|
/// Disable allocator tagging, as `__mt_disable_allocator_tagging` does.
pub fn Runtime::disable_allocator_tagging(self : Runtime) -> Unit {
  self.allocator_tagging_enabled = false
}
