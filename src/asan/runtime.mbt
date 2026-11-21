///|
/// Lifecycle state of a heap chunk.
#derive(Eq, Debug, Show)
pub(all) enum ChunkState {
  /// Live and addressable.
  Allocated
  /// Freed but retained so that use-after-free stays detectable.
  Quarantined
  /// Released back to the address space.
  Freed
}

///|
/// Metadata for one heap allocation.
///
/// compiler-rt stores a `ChunkHeader` inside the left redzone; here the same
/// information lives in a side table so it is available on every backend and
/// cannot itself be corrupted by an overflow.
#derive(Debug)
pub(all) struct Chunk {
  /// First byte of the whole allocation, including the left redzone.
  alloc_beg : Int64
  /// First byte handed to the caller.
  user_beg : Int64
  /// Byte count the caller asked for.
  user_size : Int64
  /// Size-class rounded capacity of the user region.
  rounded_size : Int64
  /// One past the last byte of the whole allocation.
  alloc_end : Int64
  /// Redzone size on each side.
  rz_size : Int64
  /// Alignment the user region was allocated with, preserved across realloc.
  alignment : Int64
  /// How the chunk was obtained.
  alloc_kind : AllocKind
  mut state : ChunkState
  alloc_stack : StackTrace
  mut free_stack : StackTrace?
  /// Thread that performed the allocation.
  tid : Int32
  /// True when the allocation carries a poisoned array cookie.
  has_array_cookie : Bool
  /// Container annotation bounds, when the chunk is annotated.
  mut container_beg : Int64?
  mut container_end : Int64?
  /// Set when the chunk was produced by `realloc` from another chunk.
  mut realloc_from : Int64?
}

///|
/// Total bytes occupied by the chunk, redzones included.
pub fn Chunk::total_size(self : Chunk) -> Int64 {
  self.alloc_end - self.alloc_beg
}

///|
/// True when `addr` falls anywhere inside the chunk, redzones included.
pub fn Chunk::contains(self : Chunk, addr : Int64) -> Bool {
  addr >= self.alloc_beg && addr < self.alloc_end
}

///|
/// True when `addr` falls inside the caller-visible user region.
pub fn Chunk::contains_user(self : Chunk, addr : Int64) -> Bool {
  addr >= self.user_beg && addr < self.user_beg + self.user_size
}

///|
/// Per-thread bookkeeping.
#derive(Debug)
pub(all) struct ThreadInfo {
  id : Int32
  mut name : String
  mut stack_lo : Int64
  mut stack_hi : Int64
  creation_stack : StackTrace
  mut alive : Bool
  /// Detached thread ids are recycled by platforms; this distinguishes them.
  unique_id : Int64
}

///|
/// One local variable inside an instrumented stack frame.
#derive(Debug)
pub(all) struct LocalDesc {
  name : String
  beg : Int64
  size : Int64
  mut in_scope : Bool
}

///|
/// Description of an instrumented stack frame.
#derive(Debug)
pub(all) struct StackFrameDesc {
  /// Lowest address of the frame, including its left redzone.
  base : Int64
  /// Total frame size including redzones.
  size : Int64
  function : String
  file : String
  line : Int32
  tid : Int32
  locals : Array[LocalDesc]
  mut returned : Bool
  /// True when the frame lives on the fake stack rather than the real one.
  fake : Bool
  /// Address of the fake-stack slot, when `fake` is true.
  mut fake_slot : Int64
}

///|
/// A fake stack: per-size-class pools of detached frames used to keep
/// use-after-return detectable after the real frame has been popped.
pub struct FakeStack {
  /// log2 of the frame size -> reusable frame addresses.
  pools : Map[Int32, Array[Int64]]
  /// Frames currently handed out.
  live : Array[Int64]
  base : Int64
  size_log : Int32
  mut next_slot : Int64
}

///|
/// Create a fake stack covering `1 << size_log` bytes at `base`.
pub fn FakeStack::new(base : Int64, size_log : Int32) -> FakeStack {
  { pools: Map::new(), live: [], base, size_log, next_slot: base, }
}

///|
/// A registered global object together with its redzones.
#derive(Debug)
pub(all) struct GlobalDesc {
  name : String
  module : String
  /// First byte of the global's payload.
  beg : Int64
  size : Int64
  /// First byte of the whole region, including the left redzone.
  region_beg : Int64
  /// One past the last byte of the whole region.
  region_end : Int64
  file : String
  line : Int32
  mut initialized : Bool
  mut registered : Bool
}

///|
/// Where a LeakSanitizer root set comes from.
#derive(Eq, Debug, Show)
pub(all) enum RootKind {
  /// The current thread's stack.
  Stack
  /// Registered global objects.
  Globals
  /// Thread-local storage.
  Tls
  /// Saved register contents.
  Registers
  /// An explicitly registered user region.
  User
}

///|
/// A memory range scanned for pointers during leak checking.
#derive(Debug)
pub(all) struct RootRegion {
  name : String
  beg : Int64
  size : Int64
  kind : RootKind
}

///|
/// Allocator and runtime counters, printed by `print_stats=1`.
#derive(Debug)
pub(all) struct Stats {
  mut n_malloc : Int64
  mut n_calloc : Int64
  mut n_realloc : Int64
  mut n_free : Int64
  mut n_new : Int64
  mut n_delete : Int64
  mut n_stack_frames : Int64
  mut n_globals : Int64
  mut n_quarantine_puts : Int64
  mut n_quarantine_drains : Int64
  mut n_errors : Int64
  mut n_leaks : Int64
  mut live_bytes : Int64
  mut peak_live_bytes : Int64
  mut total_allocated_bytes : Int64
  mut quarantine_bytes : Int64
  mut max_quarantine_bytes : Int64
}

///|
/// Create a zeroed statistics block.
pub fn Stats::new() -> Stats {
  {
    n_malloc: 0L,
    n_calloc: 0L,
    n_realloc: 0L,
    n_free: 0L,
    n_new: 0L,
    n_delete: 0L,
    n_stack_frames: 0L,
    n_globals: 0L,
    n_quarantine_puts: 0L,
    n_quarantine_drains: 0L,
    n_errors: 0L,
    n_leaks: 0L,
    live_bytes: 0L,
    peak_live_bytes: 0L,
    total_allocated_bytes: 0L,
    quarantine_bytes: 0L,
    max_quarantine_bytes: 0L,
  }
}

///|
/// The complete sanitizer state.
///
/// A single `Runtime` owns the shadow, the address space, the allocator, the
/// thread/global/frame registries and the leak checker. Everything is reachable
/// from the package-level `rt`, and `reset` returns it to a pristine state so
/// tests can exercise independent scenarios.
pub struct Runtime {
  /// Parsed configuration.
  mut options : Options
  mut shadow : Shadow
  mut mem : VirtualMemory
  /// Chunks keyed by `alloc_beg`.
  mut chunks : Map[Int64, Chunk]
  /// `user_beg` -> `alloc_beg`, for O(1) exact lookup.
  mut user_index : Map[Int64, Int64]
  /// Sorted `alloc_beg` values backing interior-pointer lookup.
  mut sorted_begs : Array[Int64]
  mut chunks_dirty : Bool
  /// Bump cursor inside the primary allocator space.
  mut next_primary : Int64
  /// Bump cursor for allocations too large for a size class.
  mut next_secondary : Int64
  /// Recycled allocation bases per size class, mirroring ASan's free lists.
  mut free_lists : Map[Int64, Array[Int64]]
  /// Global FIFO quarantine, oldest first.
  mut quarantine : Array[Chunk]
  mut quarantine_bytes : Int64
  /// Per-thread quarantine caches, drained into the global one.
  mut thread_quarantine : Map[Int32, Array[Chunk]]
  mut thread_quarantine_bytes : Map[Int32, Int64]
  mut threads : Map[Int32, ThreadInfo]
  mut next_unique_thread_id : Int64
  /// Logical frame stack used for portable stack traces.
  mut frames : Array[Frame]
  /// Instrumented stack frames keyed by base address.
  mut stack_frames : Map[Int64, StackFrameDesc]
  /// Sorted stack frame bases for interior-pointer lookup.
  mut sorted_frames : Array[Int64]
  mut frames_dirty : Bool
  mut fake_stacks : Map[Int32, FakeStack]
  mut next_stack_region : Int64
  /// Registered globals keyed by region base.
  mut globals : Map[Int64, GlobalDesc]
  mut sorted_globals : Array[Int64]
  mut globals_dirty : Bool
  /// Globals in registration order, for initialization-order checking.
  mut global_init_order : Array[Int64]
  mut next_global_region : Int64
  /// True between `__asan_before_dynamic_init` and its `after` counterpart.
  mut dynamic_init_running : Bool
  mut dynamic_init_module : String
  /// Extra root regions registered for leak checking.
  mut lsan_roots : Array[RootRegion]
  mut lsan_disabled : Bool
  mut lsan_ignore_interceptors : Int32
  /// Every report produced, in detection order.
  mut reports : Array[ErrorReport]
  /// Rendered report text, mirroring what went to the log.
  mut output : Array[String]
  mut error_callback : ((ErrorReport) -> Unit)?
  mut death_callback : (() -> Unit)?
  /// Symbol table consulted when rendering frames.
  mut symbols : Map[Int64, Frame]
  mut initialized : Bool
  /// `start_deactivated` / `__asan_set_shadow_00` style global switch.
  mut deactivated : Bool
  /// Reentrancy guard so reporting never recurses into the allocator.
  mut in_report : Bool
  mut in_allocator : Bool
  mut stats : Stats
  /// Leak results from the most recent check.
  mut last_leak_report : LeakReport?
  mut exit_hook_ran : Bool
}

///|
/// Build a pristine runtime over the given address-space mode.
pub fn Runtime::new(mode : MemoryMode) -> Runtime {
  {
    options: Options::default(),
    shadow: Shadow::new(),
    mem: VirtualMemory::new(mode),
    chunks: Map::new(),
    user_index: Map::new(),
    sorted_begs: [],
    chunks_dirty: false,
    next_primary: ALLOCATOR_SPACE,
    next_secondary: 0x700000000000L,
    free_lists: Map::new(),
    quarantine: [],
    quarantine_bytes: 0L,
    thread_quarantine: Map::new(),
    thread_quarantine_bytes: Map::new(),
    threads: Map::new(),
    next_unique_thread_id: 1L,
    frames: [],
    stack_frames: Map::new(),
    sorted_frames: [],
    frames_dirty: false,
    fake_stacks: Map::new(),
    next_stack_region: 0x7fff00000000L,
    globals: Map::new(),
    sorted_globals: [],
    globals_dirty: false,
    global_init_order: [],
    next_global_region: HIGH_MEM_BEG + 0x100000L,
    dynamic_init_running: false,
    dynamic_init_module: "",
    lsan_roots: [],
    lsan_disabled: false,
    lsan_ignore_interceptors: 0,
    reports: [],
    output: [],
    error_callback: None,
    death_callback: None,
    symbols: Map::new(),
    initialized: false,
    deactivated: false,
    in_report: false,
    in_allocator: false,
    stats: Stats::new(),
    last_leak_report: None,
    exit_hook_ran: false,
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
/// Replace every part of the runtime with fresh state, keeping the address-space
/// mode. Used between tests and by `__asan_init` re-initialisation.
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
  self.next_primary = fresh.next_primary
  self.next_secondary = fresh.next_secondary
  self.free_lists = fresh.free_lists
  self.quarantine = fresh.quarantine
  self.quarantine_bytes = 0L
  self.thread_quarantine = fresh.thread_quarantine
  self.thread_quarantine_bytes = fresh.thread_quarantine_bytes
  self.threads = fresh.threads
  self.next_unique_thread_id = 1L
  self.frames = fresh.frames
  self.stack_frames = fresh.stack_frames
  self.sorted_frames = fresh.sorted_frames
  self.frames_dirty = false
  self.fake_stacks = fresh.fake_stacks
  self.next_stack_region = fresh.next_stack_region
  self.globals = fresh.globals
  self.sorted_globals = fresh.sorted_globals
  self.globals_dirty = false
  self.global_init_order = fresh.global_init_order
  self.next_global_region = fresh.next_global_region
  self.dynamic_init_running = false
  self.dynamic_init_module = ""
  self.lsan_roots = fresh.lsan_roots
  self.lsan_disabled = false
  self.lsan_ignore_interceptors = 0
  self.reports = fresh.reports
  self.output = fresh.output
  self.error_callback = None
  self.death_callback = None
  self.symbols = fresh.symbols
  self.initialized = false
  self.deactivated = false
  self.in_report = false
  self.in_allocator = false
  self.stats = fresh.stats
  self.last_leak_report = None
  self.exit_hook_ran = false
}

///|
/// Initialise the runtime once, honouring `ASAN_OPTIONS` from the environment.
pub fn Runtime::init(self : Runtime) -> Unit raise OptionsError {
  if self.initialized {
    return
  }
  self.initialized = true
  match @env.get_env_var("ASAN_OPTIONS") {
    Some(text) => self.options.apply(text)
    None => ()
  }
  self.shadow.poison_partial = self.options.poison_partial
  self.deactivated = self.options.start_deactivated
  ignore(self.register_current_thread())
  if self.options.verbosity > 0 {
    self.output.push("AddressSanitizer: initialized (mode=\{self.mem.mode()})")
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
  self.shadow.poison_partial = self.options.poison_partial
  self.deactivated = self.options.start_deactivated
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
/// Read-only access to the shadow.
pub fn Runtime::shadow(self : Runtime) -> Shadow {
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
/// True when checks are currently switched off.
pub fn Runtime::is_deactivated(self : Runtime) -> Bool {
  self.deactivated
}

///|
/// Switch all checks on or off (`__asan_set_shadow_00` style activation).
pub fn Runtime::set_deactivated(self : Runtime, value : Bool) -> Unit {
  self.deactivated = value
}
