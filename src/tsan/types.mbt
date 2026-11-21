///|
/// Identifier of a thread. On native targets this is the platform thread id;
/// the sanitizer maps it onto a dense index that the vector clocks use.
pub type ThreadId = Int64

///|
/// The kind of memory access the sanitizer observed.
#derive(Eq, Debug)
pub(all) enum AccessType {
  Read
  Write
  AtomicRead
  AtomicWrite
}

///|
/// True for accesses that modify memory.
pub fn AccessType::is_write(self : AccessType) -> Bool {
  match self {
    Read => false
    Write => true
    AtomicRead => false
    AtomicWrite => true
  }
}

///|
/// True for accesses performed through an atomic operation.
pub fn AccessType::is_atomic(self : AccessType) -> Bool {
  match self {
    Read => false
    Write => false
    AtomicRead => true
    AtomicWrite => true
  }
}

///|
/// The word upstream compiler-rt prints for this access kind.
pub fn AccessType::name(self : AccessType) -> String {
  match self {
    Read => "Read"
    Write => "Write"
    AtomicRead => "Atomic read"
    AtomicWrite => "Atomic write"
  }
}

///|
/// Taxonomy of the concurrency defects the runtime reports.
#derive(Eq, Debug)
pub(all) enum BugKind {
  DataRace
  PotentialDeadlock
  DestroyLockedMutex
  UnlockUnlockedMutex
  ThreadLeak
}

///|
/// The exact `ThreadSanitizer:` headline token used by compiler-rt.
pub fn BugKind::name(self : BugKind) -> String {
  match self {
    DataRace => "data race"
    PotentialDeadlock => "potential deadlock"
    DestroyLockedMutex => "destroy of a locked mutex"
    UnlockUnlockedMutex => "unlock of an unlocked mutex"
    ThreadLeak => "thread leak"
  }
}

///|
/// A small number that identifies a kind of report.
pub fn bug_kind_as_int(kind : BugKind) -> Int32 {
  match kind {
    DataRace => 0
    PotentialDeadlock => 1
    DestroyLockedMutex => 2
    UnlockUnlockedMutex => 3
    ThreadLeak => 4
  }
}

///|
/// A reference to one snapshot of a thread's vector clock.
///
/// The sanitizer never copies a clock when it records an access; it stores the
/// owning thread and the version of that thread's clock instead, which keeps
/// the hot path allocation free.
pub(all) struct ClockRef {
  tid : ThreadId
  version : Int32
}

///|
/// One entry of a logical stack trace.
///
/// MoonBit has no compiler inserted instrumentation and no portable unwinder,
/// so instrumented code records its frames explicitly.
pub(all) struct StackFrame {
  loc : String
}

///|
/// A single memory access recorded for the report.
pub(all) struct AccessRecord {
  tid : ThreadId
  thread_name : String
  access : AccessType
  size : Int32
  addr : Int64
  loc : String
}

///|
/// Render a hexadecimal address the way compiler-rt does.
pub fn hex(addr : Int64) -> String {
  "0x" + addr.to_string(radix=16)
}

///|
/// Render a hexadecimal address padded to the width compiler-rt uses.
pub fn hex_padded(addr : Int64) -> String {
  let s = addr.to_string(radix=16)
  let mut out = "0x"
  let mut i = s.length()
  while i < 16 {
    out = out + "0"
    i = i + 1
  }
  out + s
}
