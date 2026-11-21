///|
/// Identifier of a thread. On native targets this is the platform thread id.
pub type ThreadId = Int64

///|
/// The kind of a real-time violation the sanitizer reports.
#derive(Eq, Debug)
pub(all) enum ViolationKind {
  /// A call to a library function that is not real-time safe happened inside
  /// a real-time context.
  UnsafeLibraryCall
  /// A call to a function the program marked as blocking happened inside a
  /// real-time context.
  BlockingCall
}

///|
/// The exact `RealtimeSanitizer:` token compiler-rt prints for this kind.
pub fn ViolationKind::name(self : ViolationKind) -> String {
  match self {
    UnsafeLibraryCall => "unsafe-library-call"
    BlockingCall => "blocking-call"
  }
}

///|
/// A small number that identifies a kind of violation.
pub fn violation_kind_as_int(kind : ViolationKind) -> Int32 {
  match kind {
    UnsafeLibraryCall => 0
    BlockingCall => 1
  }
}

///|
/// The calls the sanitizer intercepts because they are not real-time safe.
///
/// Upstream compiler-rt intercepts the whole C library; MoonBit reaches the
/// C library through the native bridge of this package, so the bridge is
/// where the interception happens.
#derive(Eq, Debug)
pub(all) enum UnsafeCall {
  Malloc
  Calloc
  Realloc
  Free
  MutexLock
  MutexUnlock
  Sleep
  FileIo
  ThreadCreate
  Print
}

///|
/// The name of the intercepted call, the way compiler-rt prints it.
pub fn UnsafeCall::name(self : UnsafeCall) -> String {
  match self {
    Malloc => "malloc"
    Calloc => "calloc"
    Realloc => "realloc"
    Free => "free"
    MutexLock => "pthread_mutex_lock"
    MutexUnlock => "pthread_mutex_unlock"
    Sleep => "sleep"
    FileIo => "fopen"
    ThreadCreate => "pthread_create"
    Print => "printf"
  }
}

///|
/// The number the native bridge uses for this call.
pub fn UnsafeCall::code(self : UnsafeCall) -> Int64 {
  match self {
    Malloc => 1L
    Calloc => 2L
    Realloc => 3L
    Free => 4L
    MutexLock => 5L
    MutexUnlock => 6L
    Sleep => 7L
    FileIo => 8L
    ThreadCreate => 9L
    Print => 10L
  }
}

///|
/// The call the native bridge reported.
pub fn UnsafeCall::from_code(code : Int64) -> UnsafeCall {
  match code {
    2L => Calloc
    3L => Realloc
    4L => Free
    5L => MutexLock
    6L => MutexUnlock
    7L => Sleep
    8L => FileIo
    9L => ThreadCreate
    10L => Print
    _ => Malloc
  }
}

///|
/// One entry of a logical stack trace.
///
/// MoonBit has no compiler inserted instrumentation and no portable
/// unwinder, so instrumented code records its frames explicitly.
pub(all) struct StackFrame {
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

///|
/// A source location that carries no information.
///
/// MoonBit does not let user code build a `SourceLoc`, so the reports start
/// out with the location of this function.
#callsite(autofill(loc))
pub fn empty_source_loc(loc~ : SourceLoc) -> SourceLoc {
  loc
}
