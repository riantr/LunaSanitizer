///|
/// Re-export the runtime vocabulary so callers only need `@ubsan`.
pub using @runtime {
  type Check,
  type CheckKind,
  type CheckSet,
  type Frame,
  type IntOp,
  type Loc,
  type Options,
  type PointerOverflowKind,
  type Runtime,
  type ShiftIssue,
  type Sink,
  type Suppression,
  type TypeCheckKind,
  type TypeInfo,
  type TypeKind,
  type Value,
  ty_bool,
  ty_double,
  ty_float,
  ty_int,
  ty_long,
  ty_schar,
  ty_short,
  ty_uchar,
  ty_uint,
  ty_ulong,
  ty_ushort,
}

///|
/// Re-export the sandbox so callers can allocate objects and drive the
/// pointer-class checks without importing `@memory` separately.
pub using @memory {
  type AddressSpace,
  type Object,
  alignment_of,
  default_space,
  size_of,
}

///|
/// Raised when an instrumented operation cannot produce a value at all
/// (integer division by zero, `INT_MIN / -1`).
///
/// C would raise SIGFPE here, so even in recover mode the operation cannot
/// continue; the report has already been emitted by the time this is raised.
pub(all) suberror UbsanTrap {
  UbsanTrap(String)
}
