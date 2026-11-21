///|
/// Taxonomy of memory-safety violations detected by the sanitizer.
///
/// Variant names map one-to-one onto the error strings emitted by LLVM
/// compiler-rt's AddressSanitizer so that reports stay recognisable.
#derive(Eq, Debug)
pub(all) enum BugKind {
  HeapBufferOverflow
  HeapBufferUnderflow
  HeapUseAfterFree
  StackBufferOverflow
  StackBufferUnderflow
  StackUseAfterReturn
  StackUseAfterScope
  GlobalBufferOverflow
  DynamicStackBufferOverflow
  ContainerOverflow
  IntraObjectOverflow
  UseAfterPoison
  InitializationOrderFiasco
  AllocDeallocMismatch
  NewDeleteTypeMismatch
  DoubleFree
  InvalidFree
  InvalidAllocationSize
  InvalidAlignedAlloc
  CallocOverflow
  OutOfMemory
  MemcpyParamOverlap
  StrncatParamOverlap
  StringPlusMem
  NegativeSizeParam
  InvalidPointerPair
  Segv
  StackOverflow
  UnknownCrash
  DirectLeak
  IndirectLeak
  OdrViolation
}

///|
/// The exact `AddressSanitizer:` headline token used by compiler-rt.
pub fn BugKind::name(self : BugKind) -> String {
  match self {
    HeapBufferOverflow => "heap-buffer-overflow"
    HeapBufferUnderflow => "heap-buffer-underflow"
    HeapUseAfterFree => "heap-use-after-free"
    StackBufferOverflow => "stack-buffer-overflow"
    StackBufferUnderflow => "stack-buffer-underflow"
    StackUseAfterReturn => "stack-use-after-return"
    StackUseAfterScope => "stack-use-after-scope"
    GlobalBufferOverflow => "global-buffer-overflow"
    DynamicStackBufferOverflow => "dynamic-stack-buffer-overflow"
    ContainerOverflow => "container-overflow"
    IntraObjectOverflow => "intra-object-overflow"
    UseAfterPoison => "use-after-poison"
    InitializationOrderFiasco => "initialization-order-fiasco"
    AllocDeallocMismatch => "alloc-dealloc-mismatch"
    NewDeleteTypeMismatch => "new-delete-type-mismatch"
    DoubleFree => "attempting double-free"
    InvalidFree => "attempting free on address which was not malloc()-ed"
    InvalidAllocationSize => "invalid-allocation-size"
    InvalidAlignedAlloc => "invalid-aligned-alloc"
    CallocOverflow => "calloc-overflow"
    OutOfMemory => "out-of-memory"
    MemcpyParamOverlap => "memcpy-param-overlap"
    StrncatParamOverlap => "strncat-param-overlap"
    StringPlusMem => "string-plus-mem"
    NegativeSizeParam => "negative-size-param"
    InvalidPointerPair => "invalid-pointer-pair"
    Segv => "SEGV"
    StackOverflow => "stack-overflow"
    UnknownCrash => "unknown-crash"
    DirectLeak => "direct-leak"
    IndirectLeak => "indirect-leak"
    OdrViolation => "odr-violation"
  }
}

///|
/// Whether the offending access reads or writes memory.
#derive(Eq, Debug, Show)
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
  module : String
}

///|
/// Render a frame the way ASan's symbolizer does.
pub fn Frame::render(self : Frame) -> String {
  let loc = if self.file == "" {
    ""
  } else if self.line > 0 {
    " \{self.file}:\{self.line}:\{self.column}"
  } else {
    " \{self.file}"
  }
  let fn_name = if self.function == "" { "<unknown>" } else { self.function }
  let mod_part = if self.module == "" { "" } else { " (\{self.module})" }
  "    #\{0} 0x\{self.pc.to_string(radix=16)} in \{fn_name}\{loc}\{mod_part}"
}

///|
/// A captured stack trace, innermost frame first.
pub type StackTrace = Array[Frame]

///|
/// How a chunk of memory was obtained, used for alloc/dealloc mismatch checks.
#derive(Eq, Debug, Show)
pub(all) enum AllocKind {
  Malloc
  Calloc
  Realloc
  New
  NewArray
  Mmap
  Stack
  Global
  External
}

///|
/// How a chunk of memory was released.
#derive(Eq, Debug, Show)
pub(all) enum DeallocKind {
  Free
  Delete
  DeleteArray
  Munmap
  StackReturn
  ScopeExit
  GlobalUnregister
}

///|
/// Structured description of a single detected violation.
#derive(Debug)
pub(all) struct ErrorReport {
  kind : BugKind
  /// Faulting address.
  addr : Int64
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
  /// Shadow byte dump lines, already formatted.
  shadow_lines : Array[String]
  /// Extra contextual lines (chunk sizes, thread creation, ...).
  extra : Array[String]
  /// Fully rendered report text.
  text : String
}

///|
/// Raised when a violation is detected and `halt_on_error` is enabled.
pub(all) suberror AsanError {
  AsanError(ErrorReport)
}

///|
/// A single leaked chunk as classified by LeakSanitizer.
#derive(Debug)
pub(all) struct LeakRecord {
  addr : Int64
  size : Int32
  /// True when no live pointer references the chunk.
  direct : Bool
  stack : StackTrace
  /// Number of distinct pointer references found into this chunk.
  ref_count : Int32
}

///|
/// Result of a leak check.
#derive(Debug)
pub(all) struct LeakReport {
  leaks : Array[LeakRecord]
  total_bytes : Int32
  direct_bytes : Int32
  indirect_bytes : Int32
  suppressed_bytes : Int32
  text : String
}
