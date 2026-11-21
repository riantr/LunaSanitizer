///|
/// Taxonomy of memory-safety violations detected by the sanitizer.
///
/// The names follow the Linux `KHWASan` / `KASAN_HW_TAGS` vocabulary: a
/// violation is either a tag mismatch between the pointer and the memory it
/// points at, an access outside the object the pointer was derived from, or a
/// misuse of the allocator itself.
#derive(Eq, Debug)
pub(all) enum BugKind {
  /// The tag carried by the pointer differs from the tag of the memory.
  TagMismatch
  /// The access reaches outside the user region of its allocation.
  OutOfBounds
  /// The pointer refers to memory that has already been released.
  UseAfterFree
  /// The pointer does not refer to any object known to the sanitizer.
  WildPointer
  /// The accessed bytes were explicitly poisoned by the user.
  UseAfterPoison
  /// A chunk was released twice.
  DoubleFree
  /// A pointer that the allocator never handed out was released.
  InvalidFree
  /// The requested allocation size is not usable.
  InvalidAllocationSize
  /// The allocator ran out of memory.
  OutOfMemory
  /// The access overflowed a container annotation.
  ContainerOverflow
  /// A negative size reached an allocator or interceptor entry point.
  NegativeSizeParam
  /// `memcpy` was called with overlapping ranges.
  MemcpyParamOverlap
  /// A chunk was released with a different kind than it was allocated with.
  AllocDeallocMismatch
  /// An allocation was still live when the leak check ran.
  DirectLeak
}

///|
/// The headline token used in reports.
pub fn BugKind::name(self : BugKind) -> String {
  match self {
    TagMismatch => "tag-mismatch"
    OutOfBounds => "out-of-bounds"
    UseAfterFree => "use-after-free"
    WildPointer => "wild-pointer"
    UseAfterPoison => "use-after-poison"
    DoubleFree => "double-free"
    InvalidFree => "invalid-free"
    InvalidAllocationSize => "invalid-allocation-size"
    OutOfMemory => "out-of-memory"
    ContainerOverflow => "container-overflow"
    NegativeSizeParam => "negative-size-param"
    MemcpyParamOverlap => "memcpy-param-overlap"
    AllocDeallocMismatch => "alloc-dealloc-mismatch"
    DirectLeak => "direct-leak"
  }
}

///|
/// Whether the offending access reads or writes memory.
#derive(Eq, Debug)
pub(all) enum AccessKind {
  Read
  Write
  Unknown
}

///|
pub fn AccessKind::to_string(self : AccessKind) -> String {
  match self {
    Read => "read"
    Write => "write"
    Unknown => "unknown"
  }
}

///|
/// One symbolized frame of a captured stack trace.
#derive(Eq, Debug)
pub(all) struct Frame {
  pc : Int64
  function : String
  file : String
  line : Int32
  column : Int32
  origin : String
}

///|
/// Render a frame the way the KASAN symbolizer does.
pub fn Frame::render(self : Frame) -> String {
  let loc = if self.file == "" {
    ""
  } else if self.line > 0 {
    " \{self.file}:\{self.line}:\{self.column}"
  } else {
    " \{self.file}"
  }
  let fn_name = if self.function == "" { "<unknown>" } else { self.function }
  let mod_part = if self.origin == "" { "" } else { " (\{self.origin})" }
  "    #\{0} 0x\{self.pc.to_string(radix=16)} in \{fn_name}\{loc}\{mod_part}"
}

///|
/// A captured stack trace, innermost frame first.
pub type StackTrace = Array[Frame]

///|
/// Lifecycle state of a heap chunk.
#derive(Eq, Debug)
pub(all) enum ChunkState {
  /// Live and addressable.
  Allocated
  /// Freed but retained so that use-after-free stays detectable.
  Quarantined
  /// Released back to the allocator.
  Freed
}

///|
/// Metadata for one tagged allocation.
///
/// compiler-rt stores a chunk header inside the left redzone; here the same
/// information lives in a side table so it survives a buffer overflow and is
/// available on every backend.
#derive(Debug)
pub(all) struct Chunk {
  /// First byte of the whole allocation, including the left redzone.
  alloc_beg : Int64
  /// First byte handed to the caller.
  user_beg : Int64
  /// Byte count the caller asked for.
  user_size : Int64
  /// One past the last byte of the whole allocation.
  alloc_end : Int64
  /// Redzone size on each side of the user region.
  rz_size : Int64
  /// Alignment the user region was allocated with.
  alignment : Int64
  /// The tag every pointer into this chunk carries.
  tag : Int32
  /// The tag stored in the left redzone granules.
  left_poison_tag : Int32
  /// The tag stored in the right redzone granules.
  right_poison_tag : Int32
  mut state : ChunkState
  alloc_stack : StackTrace
  mut free_stack : StackTrace?
  /// Thread that performed the allocation.
  tid : Int32
  /// Tag of the previous occupant of this address, -1 when there was none.
  mut prev_tag : Int32
  /// Release stack of the previous occupant of this address.
  mut prev_free_stack : StackTrace?
  /// First byte of the container annotation, when the chunk carries one.
  mut container_beg : Int64?
  /// One past the last byte of the container annotation.
  mut container_end : Int64?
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
/// Structured description of a single detected violation.
#derive(Debug)
pub(all) struct ErrorReport {
  kind : BugKind
  /// Faulting address, without the tag.
  addr : Int64
  /// Tag carried by the faulting pointer.
  ptr_tag : Int32
  /// Tag stored in the memory the pointer refers to, -1 when unknown.
  mem_tag : Int32
  /// Size in bytes of the offending access (0 when not applicable).
  access_size : Int32
  access : AccessKind
  /// Program counter / base pointer / stack pointer at the fault.
  pc : Int64
  bp : Int64
  sp : Int64
  tid : Int32
  thread_name : String
  /// Access stack at the point of the violation.
  stack : StackTrace
  /// Allocation stack, when the address belongs to a heap chunk.
  alloc_stack : StackTrace?
  /// Deallocation stack, when the chunk has already been freed.
  free_stack : StackTrace?
  /// Human readable description of the region containing `addr`.
  address_description : String
  /// Tag map dump lines, already formatted.
  tag_lines : Array[String]
  /// Extra contextual lines (chunk sizes, thread creation, ...).
  extra : Array[String]
  /// Fully rendered report text.
  text : String
}

///|
/// Raised when a violation is detected and `halt_on_error` is enabled.
pub(all) suberror KhwasanError {
  KhwasanError(ErrorReport)
}

///|
/// Allocator and runtime counters.
#derive(Debug)
pub(all) struct Stats {
  mut n_alloc : Int64
  mut n_free : Int64
  mut n_realloc : Int64
  mut n_errors : Int64
  mut n_leaks : Int64
  mut n_tag_mismatches : Int64
  mut n_oob : Int64
  mut n_uaf : Int64
  mut n_wild : Int64
  mut n_poison : Int64
  mut n_quarantine_puts : Int64
  mut n_quarantine_drains : Int64
  mut live_bytes : Int64
  mut peak_live_bytes : Int64
  mut total_allocated_bytes : Int64
  mut quarantine_bytes : Int64
  mut max_quarantine_bytes : Int64
  /// Number of distinct tags handed out so far.
  mut n_tags_used : Int64
}

///|
/// Create a zeroed statistics block.
pub fn Stats::new() -> Stats {
  {
    n_alloc: 0L,
    n_free: 0L,
    n_realloc: 0L,
    n_errors: 0L,
    n_leaks: 0L,
    n_tag_mismatches: 0L,
    n_oob: 0L,
    n_uaf: 0L,
    n_wild: 0L,
    n_poison: 0L,
    n_quarantine_puts: 0L,
    n_quarantine_drains: 0L,
    live_bytes: 0L,
    peak_live_bytes: 0L,
    total_allocated_bytes: 0L,
    quarantine_bytes: 0L,
    max_quarantine_bytes: 0L,
    n_tags_used: 0L,
  }
}
