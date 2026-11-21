///|
/// The four shift violations, checked in compiler-rt's order: exponent first,
/// then base. Only the first violation is reported, matching the if-else chain
/// clang emits.
///
/// Shifts are checked against the operand's own bit width. MoonBit does not
/// perform C's integer promotion, so a 16-bit operand really does shift within
/// 16 bits and a shift by 16 really is out of bounds here.
fn check_shift(
  rt : Runtime,
  lhs : Value,
  rhs : Int32,
  ty : TypeInfo,
  is_left : Bool,
  loc : SourceLoc,
) -> Unit {
  let amount : Value = Signed(rhs.to_int64())
  let at = Loc::from_source(loc)
  if rhs < 0 {
    rt.report(ShiftOutOfBounds(ExponentNegative, lhs, amount, ty), at)
    return
  }
  if rhs >= ty.bit_width {
    rt.report(ShiftOutOfBounds(ExponentTooLarge, lhs, amount, ty), at)
    return
  }
  if !is_left {
    return
  }
  match lhs {
    Signed(v) =>
      if v < 0L {
        rt.report(ShiftOutOfBounds(BaseNegative, lhs, amount, ty), at)
      } else if v > ty.signed_max() >> rhs {
        rt.report(ShiftOutOfBounds(BaseOverflow, lhs, amount, ty), at)
      }
    Unsigned(v) =>
      if v > ty.unsigned_max() >> rhs {
        rt.report(ShiftOutOfBounds(BaseOverflow, lhs, amount, ty), at)
      }
    _ => ()
  }
}

///|
#callsite(autofill(loc))
pub fn shl_int16(
  lhs : Int16,
  rhs : Int32,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> Int16 {
  check_shift(rt, Signed(lhs.to_int64()), rhs, ty_short, true, loc)
  lhs << rhs
}

///|
#callsite(autofill(loc))
pub fn shr_int16(
  lhs : Int16,
  rhs : Int32,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> Int16 {
  check_shift(rt, Signed(lhs.to_int64()), rhs, ty_short, false, loc)
  lhs >> rhs
}

///|
#callsite(autofill(loc))
pub fn shl_int(
  lhs : Int32,
  rhs : Int32,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> Int32 {
  check_shift(rt, Signed(lhs.to_int64()), rhs, ty_int, true, loc)
  lhs << rhs
}

///|
#callsite(autofill(loc))
pub fn shr_int(
  lhs : Int32,
  rhs : Int32,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> Int32 {
  check_shift(rt, Signed(lhs.to_int64()), rhs, ty_int, false, loc)
  lhs >> rhs
}

///|
#callsite(autofill(loc))
pub fn shl_int64(
  lhs : Int64,
  rhs : Int32,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> Int64 {
  check_shift(rt, Signed(lhs), rhs, ty_long, true, loc)
  lhs << rhs
}

///|
#callsite(autofill(loc))
pub fn shr_int64(
  lhs : Int64,
  rhs : Int32,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> Int64 {
  check_shift(rt, Signed(lhs), rhs, ty_long, false, loc)
  lhs >> rhs
}

///|
#callsite(autofill(loc))
pub fn shl_byte(
  lhs : Byte,
  rhs : Int32,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> Byte {
  check_shift(rt, Unsigned(lhs.to_uint64()), rhs, ty_uchar, true, loc)
  lhs << rhs
}

///|
#callsite(autofill(loc))
pub fn shr_byte(
  lhs : Byte,
  rhs : Int32,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> Byte {
  check_shift(rt, Unsigned(lhs.to_uint64()), rhs, ty_uchar, false, loc)
  lhs >> rhs
}

///|
#callsite(autofill(loc))
pub fn shl_uint16(
  lhs : UInt16,
  rhs : Int32,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> UInt16 {
  check_shift(rt, Unsigned(lhs.to_uint64()), rhs, ty_ushort, true, loc)
  lhs << rhs
}

///|
#callsite(autofill(loc))
pub fn shr_uint16(
  lhs : UInt16,
  rhs : Int32,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> UInt16 {
  check_shift(rt, Unsigned(lhs.to_uint64()), rhs, ty_ushort, false, loc)
  lhs >> rhs
}

///|
#callsite(autofill(loc))
pub fn shl_uint(
  lhs : UInt32,
  rhs : Int32,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> UInt32 {
  check_shift(rt, Unsigned(lhs.to_uint64()), rhs, ty_uint, true, loc)
  lhs << rhs
}

///|
#callsite(autofill(loc))
pub fn shr_uint(
  lhs : UInt32,
  rhs : Int32,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> UInt32 {
  check_shift(rt, Unsigned(lhs.to_uint64()), rhs, ty_uint, false, loc)
  lhs >> rhs
}

///|
#callsite(autofill(loc))
pub fn shl_uint64(
  lhs : UInt64,
  rhs : Int32,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> UInt64 {
  check_shift(rt, Unsigned(lhs), rhs, ty_ulong, true, loc)
  lhs << rhs
}

///|
#callsite(autofill(loc))
pub fn shr_uint64(
  lhs : UInt64,
  rhs : Int32,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> UInt64 {
  check_shift(rt, Unsigned(lhs), rhs, ty_ulong, false, loc)
  lhs >> rhs
}
