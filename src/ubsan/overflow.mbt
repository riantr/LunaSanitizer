///|
/// Exact overflow test for a signed operation whose operands already fit in
/// `ty`.
///
/// Below 64 bits the widened `Int64` computation is exact (the largest possible
/// product is 2^62), so a range comparison suffices. At 64 bits `Int64`
/// arithmetic itself wraps, so boundary predicates are used instead.
fn signed_overflow(op : IntOp, lhs : Int64, rhs : Int64, ty : TypeInfo) -> Bool {
  if ty.bit_width >= 64 {
    return signed_overflow_64(op, lhs, rhs)
  }
  let result = match op {
    Add => lhs + rhs
    Sub => lhs - rhs
    Mul => lhs * rhs
  }
  result < ty.signed_min() || result > ty.signed_max()
}

///|
fn signed_overflow_64(op : IntOp, lhs : Int64, rhs : Int64) -> Bool {
  let max = 9223372036854775807L
  let min = -9223372036854775808L
  match op {
    Add => (rhs > 0L && lhs > max - rhs) || (rhs < 0L && lhs < min - rhs)
    Sub => (rhs < 0L && lhs > max + rhs) || (rhs > 0L && lhs < min + rhs)
    Mul => mul_overflows_i64(lhs, rhs)
  }
}

///|
/// Compare the exact product magnitude against the signed 64-bit range.
///
/// Working in `UInt64` keeps `INT64_MIN` representable as a magnitude (2^63),
/// which `Int64::abs` cannot do.
fn mul_overflows_i64(lhs : Int64, rhs : Int64) -> Bool {
  if lhs == 0L || rhs == 0L {
    return false
  }
  let a = magnitude_i64(lhs)
  let b = magnitude_i64(rhs)
  if b > 18446744073709551615UL / a {
    return true
  }
  let product = a * b
  if (lhs < 0L) != (rhs < 0L) {
    product > 9223372036854775808UL
  } else {
    product > 9223372036854775807UL
  }
}

///|
fn magnitude_i64(v : Int64) -> UInt64 {
  if v < 0L {
    0UL - v.reinterpret_as_uint64()
  } else {
    v.reinterpret_as_uint64()
  }
}

///|
/// Exact overflow test for an unsigned operation. Unsigned wraparound is not
/// undefined behavior, but `-fsanitize=unsigned-integer-overflow` reports it.
fn unsigned_overflow(
  op : IntOp,
  lhs : UInt64,
  rhs : UInt64,
  ty : TypeInfo,
) -> Bool {
  let max = ty.unsigned_max()
  match op {
    Add => lhs > max - rhs
    Sub => lhs < rhs
    Mul => lhs != 0UL && rhs > max / lhs
  }
}

///|
fn signed_negate_overflow(lhs : Int64, ty : TypeInfo) -> Bool {
  if ty.bit_width >= 64 {
    lhs == ty.signed_min()
  } else {
    -lhs > ty.signed_max()
  }
}

///|
fn unsigned_negate_overflow(lhs : UInt64) -> Bool {
  lhs != 0UL
}

///|
/// `INT_MIN / -1` (and `INT_MIN % -1`) are the only signed division overflows.
fn divrem_overflow(lhs : Int64, rhs : Int64, ty : TypeInfo) -> Bool {
  ty.is_signed && lhs == ty.signed_min() && rhs == -1L
}

///|
fn check_signed(
  rt : Runtime,
  op : IntOp,
  lhs : Int64,
  rhs : Int64,
  ty : TypeInfo,
  loc : SourceLoc,
) -> Unit {
  if signed_overflow(op, lhs, rhs, ty) {
    rt.report(
      IntegerOverflow(op, Signed(lhs), Signed(rhs), ty),
      Loc::from_source(loc),
    )
  }
}

///|
fn check_unsigned(
  rt : Runtime,
  op : IntOp,
  lhs : UInt64,
  rhs : UInt64,
  ty : TypeInfo,
  loc : SourceLoc,
) -> Unit {
  if unsigned_overflow(op, lhs, rhs, ty) {
    rt.report(
      IntegerOverflow(op, Unsigned(lhs), Unsigned(rhs), ty),
      Loc::from_source(loc),
    )
  }
}

///|
fn check_divrem(
  rt : Runtime,
  lhs : Int64,
  rhs : Int64,
  ty : TypeInfo,
  loc : SourceLoc,
) -> Unit raise UbsanTrap {
  if rhs == 0L {
    rt.report(IntegerDivideByZero, Loc::from_source(loc))
    raise UbsanTrap("division by zero")
  }
  if divrem_overflow(lhs, rhs, ty) {
    rt.report(
      DivremOverflow(Signed(lhs), Signed(rhs), ty),
      Loc::from_source(loc),
    )
    raise UbsanTrap("division overflow")
  }
}

///|
fn check_divrem_unsigned(
  rt : Runtime,
  rhs : UInt64,
  loc : SourceLoc,
) -> Unit raise UbsanTrap {
  if rhs == 0UL {
    rt.report(IntegerDivideByZero, Loc::from_source(loc))
    raise UbsanTrap("division by zero")
  }
}
