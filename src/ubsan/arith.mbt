///|
/// Instrumented `Int16` addition. Reports `signed-integer-overflow` and, in
/// recover mode, returns the wrapped result exactly as the hardware would.
#callsite(autofill(loc))
pub fn add_int16(
  lhs : Int16,
  rhs : Int16,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> Int16 {
  check_signed(rt, Add, lhs.to_int64(), rhs.to_int64(), ty_short, loc)
  lhs + rhs
}

///|
#callsite(autofill(loc))
pub fn sub_int16(
  lhs : Int16,
  rhs : Int16,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> Int16 {
  check_signed(rt, Sub, lhs.to_int64(), rhs.to_int64(), ty_short, loc)
  lhs - rhs
}

///|
#callsite(autofill(loc))
pub fn mul_int16(
  lhs : Int16,
  rhs : Int16,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> Int16 {
  check_signed(rt, Mul, lhs.to_int64(), rhs.to_int64(), ty_short, loc)
  lhs * rhs
}

///|
#callsite(autofill(loc))
pub fn neg_int16(
  value : Int16,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> Int16 {
  let v = value.to_int64()
  if signed_negate_overflow(v, ty_short) {
    rt.report(NegateOverflow(Signed(v), ty_short), Loc::from_source(loc))
  }
  -value
}

///|
#callsite(autofill(loc))
pub fn div_int16(
  lhs : Int16,
  rhs : Int16,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> Int16 raise UbsanTrap {
  check_divrem(rt, lhs.to_int64(), rhs.to_int64(), ty_short, loc)
  lhs / rhs
}

///|
#callsite(autofill(loc))
pub fn rem_int16(
  lhs : Int16,
  rhs : Int16,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> Int16 raise UbsanTrap {
  check_divrem(rt, lhs.to_int64(), rhs.to_int64(), ty_short, loc)
  lhs % rhs
}

///|
/// Instrumented `Int` (32-bit) addition.
#callsite(autofill(loc))
pub fn add_int(
  lhs : Int32,
  rhs : Int32,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> Int32 {
  check_signed(rt, Add, lhs.to_int64(), rhs.to_int64(), ty_int, loc)
  lhs + rhs
}

///|
#callsite(autofill(loc))
pub fn sub_int(
  lhs : Int32,
  rhs : Int32,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> Int32 {
  check_signed(rt, Sub, lhs.to_int64(), rhs.to_int64(), ty_int, loc)
  lhs - rhs
}

///|
#callsite(autofill(loc))
pub fn mul_int(
  lhs : Int32,
  rhs : Int32,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> Int32 {
  check_signed(rt, Mul, lhs.to_int64(), rhs.to_int64(), ty_int, loc)
  lhs * rhs
}

///|
#callsite(autofill(loc))
pub fn neg_int(
  value : Int32,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> Int32 {
  let v = value.to_int64()
  if signed_negate_overflow(v, ty_int) {
    rt.report(NegateOverflow(Signed(v), ty_int), Loc::from_source(loc))
  }
  -value
}

///|
#callsite(autofill(loc))
pub fn div_int(
  lhs : Int32,
  rhs : Int32,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> Int32 raise UbsanTrap {
  check_divrem(rt, lhs.to_int64(), rhs.to_int64(), ty_int, loc)
  lhs / rhs
}

///|
#callsite(autofill(loc))
pub fn rem_int(
  lhs : Int32,
  rhs : Int32,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> Int32 raise UbsanTrap {
  check_divrem(rt, lhs.to_int64(), rhs.to_int64(), ty_int, loc)
  lhs % rhs
}

///|
/// Instrumented `Int64` addition.
#callsite(autofill(loc))
pub fn add_int64(
  lhs : Int64,
  rhs : Int64,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> Int64 {
  check_signed(rt, Add, lhs, rhs, ty_long, loc)
  lhs + rhs
}

///|
#callsite(autofill(loc))
pub fn sub_int64(
  lhs : Int64,
  rhs : Int64,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> Int64 {
  check_signed(rt, Sub, lhs, rhs, ty_long, loc)
  lhs - rhs
}

///|
#callsite(autofill(loc))
pub fn mul_int64(
  lhs : Int64,
  rhs : Int64,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> Int64 {
  check_signed(rt, Mul, lhs, rhs, ty_long, loc)
  lhs * rhs
}

///|
#callsite(autofill(loc))
pub fn neg_int64(
  value : Int64,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> Int64 {
  if signed_negate_overflow(value, ty_long) {
    rt.report(NegateOverflow(Signed(value), ty_long), Loc::from_source(loc))
  }
  -value
}

///|
#callsite(autofill(loc))
pub fn div_int64(
  lhs : Int64,
  rhs : Int64,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> Int64 raise UbsanTrap {
  check_divrem(rt, lhs, rhs, ty_long, loc)
  lhs / rhs
}

///|
#callsite(autofill(loc))
pub fn rem_int64(
  lhs : Int64,
  rhs : Int64,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> Int64 raise UbsanTrap {
  check_divrem(rt, lhs, rhs, ty_long, loc)
  lhs % rhs
}

///|
/// Instrumented `Byte` (unsigned 8-bit) addition.
#callsite(autofill(loc))
pub fn add_byte(
  lhs : Byte,
  rhs : Byte,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> Byte {
  check_unsigned(rt, Add, lhs.to_uint64(), rhs.to_uint64(), ty_uchar, loc)
  lhs + rhs
}

///|
#callsite(autofill(loc))
pub fn sub_byte(
  lhs : Byte,
  rhs : Byte,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> Byte {
  check_unsigned(rt, Sub, lhs.to_uint64(), rhs.to_uint64(), ty_uchar, loc)
  lhs - rhs
}

///|
#callsite(autofill(loc))
pub fn mul_byte(
  lhs : Byte,
  rhs : Byte,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> Byte {
  check_unsigned(rt, Mul, lhs.to_uint64(), rhs.to_uint64(), ty_uchar, loc)
  lhs * rhs
}

///|
#callsite(autofill(loc))
pub fn neg_byte(
  value : Byte,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> Byte {
  let v = value.to_uint64()
  if unsigned_negate_overflow(v) {
    rt.report(NegateOverflow(Unsigned(v), ty_uchar), Loc::from_source(loc))
  }
  0 - value
}

///|
#callsite(autofill(loc))
pub fn div_byte(
  lhs : Byte,
  rhs : Byte,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> Byte raise UbsanTrap {
  check_divrem_unsigned(rt, rhs.to_uint64(), loc)
  lhs / rhs
}

///|
#callsite(autofill(loc))
pub fn rem_byte(
  lhs : Byte,
  rhs : Byte,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> Byte raise UbsanTrap {
  check_divrem_unsigned(rt, rhs.to_uint64(), loc)
  lhs % rhs
}

///|
/// Instrumented `UInt16` addition.
#callsite(autofill(loc))
pub fn add_uint16(
  lhs : UInt16,
  rhs : UInt16,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> UInt16 {
  check_unsigned(rt, Add, lhs.to_uint64(), rhs.to_uint64(), ty_ushort, loc)
  lhs + rhs
}

///|
#callsite(autofill(loc))
pub fn sub_uint16(
  lhs : UInt16,
  rhs : UInt16,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> UInt16 {
  check_unsigned(rt, Sub, lhs.to_uint64(), rhs.to_uint64(), ty_ushort, loc)
  lhs - rhs
}

///|
#callsite(autofill(loc))
pub fn mul_uint16(
  lhs : UInt16,
  rhs : UInt16,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> UInt16 {
  check_unsigned(rt, Mul, lhs.to_uint64(), rhs.to_uint64(), ty_ushort, loc)
  lhs * rhs
}

///|
#callsite(autofill(loc))
pub fn neg_uint16(
  value : UInt16,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> UInt16 {
  let v = value.to_uint64()
  if unsigned_negate_overflow(v) {
    rt.report(NegateOverflow(Unsigned(v), ty_ushort), Loc::from_source(loc))
  }
  0 - value
}

///|
#callsite(autofill(loc))
pub fn div_uint16(
  lhs : UInt16,
  rhs : UInt16,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> UInt16 raise UbsanTrap {
  check_divrem_unsigned(rt, rhs.to_uint64(), loc)
  lhs / rhs
}

///|
#callsite(autofill(loc))
pub fn rem_uint16(
  lhs : UInt16,
  rhs : UInt16,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> UInt16 raise UbsanTrap {
  check_divrem_unsigned(rt, rhs.to_uint64(), loc)
  lhs % rhs
}

///|
/// Instrumented `UInt` (32-bit) addition.
#callsite(autofill(loc))
pub fn add_uint(
  lhs : UInt32,
  rhs : UInt32,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> UInt32 {
  check_unsigned(rt, Add, lhs.to_uint64(), rhs.to_uint64(), ty_uint, loc)
  lhs + rhs
}

///|
#callsite(autofill(loc))
pub fn sub_uint(
  lhs : UInt32,
  rhs : UInt32,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> UInt32 {
  check_unsigned(rt, Sub, lhs.to_uint64(), rhs.to_uint64(), ty_uint, loc)
  lhs - rhs
}

///|
#callsite(autofill(loc))
pub fn mul_uint(
  lhs : UInt32,
  rhs : UInt32,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> UInt32 {
  check_unsigned(rt, Mul, lhs.to_uint64(), rhs.to_uint64(), ty_uint, loc)
  lhs * rhs
}

///|
#callsite(autofill(loc))
pub fn neg_uint(
  value : UInt32,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> UInt32 {
  let v = value.to_uint64()
  if unsigned_negate_overflow(v) {
    rt.report(NegateOverflow(Unsigned(v), ty_uint), Loc::from_source(loc))
  }
  0 - value
}

///|
#callsite(autofill(loc))
pub fn div_uint(
  lhs : UInt32,
  rhs : UInt32,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> UInt32 raise UbsanTrap {
  check_divrem_unsigned(rt, rhs.to_uint64(), loc)
  lhs / rhs
}

///|
#callsite(autofill(loc))
pub fn rem_uint(
  lhs : UInt32,
  rhs : UInt32,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> UInt32 raise UbsanTrap {
  check_divrem_unsigned(rt, rhs.to_uint64(), loc)
  lhs % rhs
}

///|
/// Instrumented `UInt64` addition.
#callsite(autofill(loc))
pub fn add_uint64(
  lhs : UInt64,
  rhs : UInt64,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> UInt64 {
  check_unsigned(rt, Add, lhs, rhs, ty_ulong, loc)
  lhs + rhs
}

///|
#callsite(autofill(loc))
pub fn sub_uint64(
  lhs : UInt64,
  rhs : UInt64,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> UInt64 {
  check_unsigned(rt, Sub, lhs, rhs, ty_ulong, loc)
  lhs - rhs
}

///|
#callsite(autofill(loc))
pub fn mul_uint64(
  lhs : UInt64,
  rhs : UInt64,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> UInt64 {
  check_unsigned(rt, Mul, lhs, rhs, ty_ulong, loc)
  lhs * rhs
}

///|
#callsite(autofill(loc))
pub fn neg_uint64(
  value : UInt64,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> UInt64 {
  if unsigned_negate_overflow(value) {
    rt.report(NegateOverflow(Unsigned(value), ty_ulong), Loc::from_source(loc))
  }
  0UL - value
}

///|
#callsite(autofill(loc))
pub fn div_uint64(
  lhs : UInt64,
  rhs : UInt64,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> UInt64 raise UbsanTrap {
  check_divrem_unsigned(rt, rhs, loc)
  lhs / rhs
}

///|
#callsite(autofill(loc))
pub fn rem_uint64(
  lhs : UInt64,
  rhs : UInt64,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> UInt64 raise UbsanTrap {
  check_divrem_unsigned(rt, rhs, loc)
  lhs % rhs
}
