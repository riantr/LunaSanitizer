///|
/// Instrumented `__builtin_unreachable()`. Reaching it is undefined, so the
/// report is emitted and execution continues in recover mode.
#callsite(autofill(loc))
pub fn builtin_unreachable(
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> Unit {
  rt.report(Unreachable, Loc::from_source(loc))
}

///|
/// Instrumented fall-off-the-end of a value-returning function.
#callsite(autofill(loc))
pub fn missing_return(
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> Unit {
  rt.report(MissingReturn, Loc::from_source(loc))
}

///|
/// Instrumented variable-length array bound. Returns false when the bound is
/// non-positive, in which case the array must not be created.
#callsite(autofill(loc))
pub fn vla_bound(
  bound : Int64,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> Bool {
  if bound <= 0L {
    rt.report(VlaBoundNotPositive(Signed(bound)), Loc::from_source(loc))
    return false
  }
  true
}

///|
fn clz64(v : UInt64) -> Int32 {
  if v == 0UL {
    return 64
  }
  let mut n = 0
  let mut x = v
  while (x & 0x8000000000000000UL) == 0UL {
    n = n + 1
    x = x << 1
  }
  n
}

///|
fn ctz64(v : UInt64) -> Int32 {
  if v == 0UL {
    return 64
  }
  let mut n = 0
  let mut x = v
  while (x & 1UL) == 0UL {
    n = n + 1
    x = x >> 1
  }
  n
}

///|
/// Instrumented `__builtin_clz`. Zero is not a valid argument; in recover mode
/// the result is the operand width, as `lzcnt` produces on x86.
#callsite(autofill(loc))
pub fn builtin_clz(
  value : UInt32,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> Int32 {
  if value == 0U {
    rt.report(InvalidBuiltin("__builtin_clz"), Loc::from_source(loc))
    return 32
  }
  clz64(value.to_uint64()) - 32
}

///|
#callsite(autofill(loc))
pub fn builtin_ctz(
  value : UInt32,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> Int32 {
  if value == 0U {
    rt.report(InvalidBuiltin("__builtin_ctz"), Loc::from_source(loc))
    return 32
  }
  ctz64(value.to_uint64())
}

///|
#callsite(autofill(loc))
pub fn builtin_clzll(
  value : UInt64,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> Int32 {
  if value == 0UL {
    rt.report(InvalidBuiltin("__builtin_clzll"), Loc::from_source(loc))
    return 64
  }
  clz64(value)
}

///|
#callsite(autofill(loc))
pub fn builtin_ctzll(
  value : UInt64,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> Int32 {
  if value == 0UL {
    rt.report(InvalidBuiltin("__builtin_ctzll"), Loc::from_source(loc))
    return 64
  }
  ctz64(value)
}

///|
/// Instrumented `__attribute__((nonnull))` argument. `index` is 1-based, as in
/// the compiler-rt diagnostic.
#callsite(autofill(loc))
pub fn check_nonnull_arg(
  addr : UInt64,
  index : Int32,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> Bool {
  if addr == 0UL {
    rt.report(NonNullArg(index), Loc::from_source(loc))
    return false
  }
  true
}

///|
#callsite(autofill(loc))
pub fn check_nonnull_return(
  addr : UInt64,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> Bool {
  if addr == 0UL {
    rt.report(NonNullReturn, Loc::from_source(loc))
    return false
  }
  true
}

///|
/// Instrumented `_Nonnull` argument (`-fsanitize=nullability-arg`).
#callsite(autofill(loc))
pub fn check_nullability_arg(
  addr : UInt64,
  index : Int32,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> Bool {
  if addr == 0UL {
    rt.report(NullabilityArg(index), Loc::from_source(loc))
    return false
  }
  true
}

///|
#callsite(autofill(loc))
pub fn check_nullability_assign(
  addr : UInt64,
  ty : TypeInfo,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> Bool {
  if addr == 0UL {
    rt.report(NullabilityAssign(ty), Loc::from_source(loc))
    return false
  }
  true
}

///|
#callsite(autofill(loc))
pub fn check_nullability_return(
  addr : UInt64,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> Bool {
  if addr == 0UL {
    rt.report(NullabilityReturn, Loc::from_source(loc))
    return false
  }
  true
}
