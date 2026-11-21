///|
/// The taxonomy of memory-safety violations detected by the sanitizer.
///
/// MemTagSanitizer has one primary error kind — a tag mismatch — and a handful
/// of allocator-side errors that the tag check itself cannot express.
#derive(Eq, Debug)
pub(all) enum BugKind {
  /// The tag in the pointer disagrees with the tag stored in the shadow.
  TagMismatch
  /// The granule was left in a mixed state by a partial store, so the data it
  /// holds is not the data the pointer expects.
  PoisonedGranule
  /// `free` was called on memory the sanitizer does not own, or whose tag no
  /// longer matches the pointer's tag.
  InvalidFree
  /// The tail of the object's last granule was overwritten, which is how the
  /// sanitizer notices a write that stayed inside the granule.
  AllocationTailOverwritten
  /// The allocator could not satisfy the request.
  OutOfMemory
  /// A fault the sanitizer could not classify.
  UnknownCrash
}

///|
/// The exact headline token used by compiler-rt.
pub fn BugKind::name(self : BugKind) -> String {
  match self {
    TagMismatch => "tag-mismatch"
    PoisonedGranule => "poisoned-granule"
    InvalidFree => "invalid-free"
    AllocationTailOverwritten => "allocation-tail-overwritten"
    OutOfMemory => "out-of-memory"
    UnknownCrash => "unknown-crash"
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
    Read => "READ"
    Write => "WRITE"
    Unknown => "ACCESS"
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
  module_name : String
}

///|
/// A captured stack trace, innermost frame first.
pub type StackTrace = Array[Frame]

///|
/// Structured description of a single detected violation.
#derive(Debug)
pub(all) struct ErrorReport {
  kind : BugKind
  /// Untagged address of the offending access.
  addr : Int64
  /// Size in bytes of the offending access.
  access_size : Int64
  access : AccessKind
  /// Program counter of the access, when known.
  pc : Int64
  /// The tag carried by the pointer used for the access.
  ptr_tag : Int32
  /// The value stored in the shadow for the accessed granule.
  mem_tag : Int32
  /// Offset of the first byte the pointer cannot reach.
  bad_offset : Int64
  tid : Int32
  thread_name : String
  /// Access stack at the point of the violation.
  stack : StackTrace
  /// Allocation stack, when the address belongs to a known heap chunk.
  alloc_stack : StackTrace?
  /// Deallocation stack, when the chunk was already freed.
  free_stack : StackTrace?
  /// Human readable description of the region containing `addr`.
  address_description : String
  /// The `Cause:` line, e.g. `use-after-free`.
  cause : String
  /// The memory-tag dump around the faulty address.
  tag_lines : Array[String]
  /// Extra contextual lines.
  extra : Array[String]
  /// Fully rendered report text.
  text : String
}

///|
/// Raised when a violation is detected and `halt_on_error` is enabled.
pub(all) suberror MemtagError {
  MemtagError(ErrorReport)
}
