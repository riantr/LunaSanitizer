///|
/// The program point at which an uninitialized value became observable.
///
/// MSan only reports when an uninitialized value escapes into something that
/// can change program behaviour; a plain copy of uninitialized data is legal.
#derive(Eq, Debug)
pub(all) enum UninitUse {
  Branch
  PointerDereference
  ArrayIndex
  SyscallArg
  ReturnValue
  Divisor
  FunctionPointer
}

///|
pub fn UninitUse::describe(self : UninitUse) -> String {
  match self {
    Branch => "conditional branch"
    PointerDereference => "pointer dereference"
    ArrayIndex => "array index"
    SyscallArg => "argument passed to an external function"
    ReturnValue => "value returned from main"
    Divisor => "divisor"
    FunctionPointer => "indirect call target"
  }
}

///|
/// Every class of defect the sanitizer can report.
#derive(Eq, Debug)
pub(all) enum ErrorKind {
  UseOfUninitializedValue(UninitUse)
  HeapBufferOverflow
  HeapBufferUnderflow
  StackBufferOverflow
  GlobalBufferOverflow
  UseAfterFree
  StackUseAfterReturn
  DoubleFree
  InvalidFree
  NullDereference
  WildAccess
  MemoryLeak
  DivisionByZero
}

///|
/// The `MemorySanitizer: <name>` tag used in report headers and SUMMARY lines.
pub fn ErrorKind::tag(self : ErrorKind) -> String {
  match self {
    UseOfUninitializedValue(_) => "use-of-uninitialized-value"
    HeapBufferOverflow => "heap-buffer-overflow"
    HeapBufferUnderflow => "heap-buffer-underflow"
    StackBufferOverflow => "stack-buffer-overflow"
    GlobalBufferOverflow => "global-buffer-overflow"
    UseAfterFree => "heap-use-after-free"
    StackUseAfterReturn => "stack-use-after-return"
    DoubleFree => "attempting-double-free"
    InvalidFree => "attempting-free-on-address-which-was-not-malloced"
    NullDereference => "null-dereference"
    WildAccess => "wild-memory-access"
    MemoryLeak => "memory-leak"
    DivisionByZero => "division-by-zero"
  }
}

///|
/// Whether a defect belongs to the uninitialized-memory family (MSan proper)
/// or to the spatial/temporal family (ASan-style checks).
pub fn ErrorKind::is_uninit(self : ErrorKind) -> Bool {
  self is UseOfUninitializedValue(_)
}
