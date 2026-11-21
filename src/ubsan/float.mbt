///|
/// 2^k as a `Double`. Exact for every k a C integer type can need (k <= 64),
/// which is what makes the range test below free of rounding error.
fn pow2_double(k : Int32) -> Double {
  let mut r = 1.0
  for _ in 0..<k {
    r = r * 2.0
  }
  r
}

///|
/// True when truncating `v` toward zero cannot land inside `ty`.
///
/// The exact condition is `min - 1 < v < max + 1`: truncation maps the open
/// interval onto the closed integer range. `max + 1` is always a power of two
/// and therefore exact. `min - 1` is exact too, except for 64-bit signed types
/// where it rounds to `min`; there `v >= min` is equivalent, because the next
/// representable `Double` below `-2^63` is `-2^63 - 1024`, already out of range.
///
/// NaN fails both comparisons, so it is reported, as are both infinities.
fn float_cast_overflows(v : Double, ty : TypeInfo) -> Bool {
  if v.is_nan() {
    return true
  }
  let upper = if ty.is_signed {
    pow2_double(ty.bit_width - 1)
  } else {
    pow2_double(ty.bit_width)
  }
  if ty.is_unsigned() {
    return !(v > -1.0 && v < upper)
  }
  let lower = -pow2_double(ty.bit_width - 1)
  if ty.bit_width >= 64 {
    !(v >= lower && v < upper)
  } else {
    !(v > lower - 1.0 && v < upper)
  }
}

///|
fn check_float_cast(
  rt : Runtime,
  v : Double,
  ty : TypeInfo,
  loc : SourceLoc,
) -> Unit {
  if float_cast_overflows(v, ty) {
    rt.report(FloatCastOverflow(Real(v), ty), Loc::from_source(loc))
  }
}

///|
/// Instrumented `double` -> `int`. MoonBit saturates where x86 would produce
/// `INT_MIN`; the report is emitted either way, and recover mode returns the
/// platform's saturated value.
#callsite(autofill(loc))
pub fn cast_double_to_int(
  v : Double,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> Int32 {
  check_float_cast(rt, v, ty_int, loc)
  v.to_int()
}

///|
#callsite(autofill(loc))
pub fn cast_double_to_int16(
  v : Double,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> Int16 {
  check_float_cast(rt, v, ty_short, loc)
  Int16::from_int(v.to_int())
}

///|
#callsite(autofill(loc))
pub fn cast_double_to_int64(
  v : Double,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> Int64 {
  check_float_cast(rt, v, ty_long, loc)
  v.to_int64()
}

///|
#callsite(autofill(loc))
pub fn cast_double_to_byte(
  v : Double,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> Byte {
  check_float_cast(rt, v, ty_uchar, loc)
  v.to_uint().to_byte()
}

///|
#callsite(autofill(loc))
pub fn cast_double_to_uint16(
  v : Double,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> UInt16 {
  check_float_cast(rt, v, ty_ushort, loc)
  v.to_uint().to_uint16()
}

///|
#callsite(autofill(loc))
pub fn cast_double_to_uint(
  v : Double,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> UInt32 {
  check_float_cast(rt, v, ty_uint, loc)
  v.to_uint()
}

///|
#callsite(autofill(loc))
pub fn cast_double_to_uint64(
  v : Double,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> UInt64 {
  check_float_cast(rt, v, ty_ulong, loc)
  v.to_uint64()
}

///|
#callsite(autofill(loc))
pub fn cast_float_to_int(
  v : Float,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> Int32 {
  check_float_cast(rt, v.to_double(), ty_int, loc)
  v.to_int()
}

///|
#callsite(autofill(loc))
pub fn cast_float_to_int16(
  v : Float,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> Int16 {
  check_float_cast(rt, v.to_double(), ty_short, loc)
  Int16::from_int(v.to_int())
}

///|
#callsite(autofill(loc))
pub fn cast_float_to_int64(
  v : Float,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> Int64 {
  check_float_cast(rt, v.to_double(), ty_long, loc)
  v.to_double().to_int64()
}

///|
#callsite(autofill(loc))
pub fn cast_float_to_byte(
  v : Float,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> Byte {
  check_float_cast(rt, v.to_double(), ty_uchar, loc)
  v.to_double().to_uint().to_byte()
}

///|
#callsite(autofill(loc))
pub fn cast_float_to_uint16(
  v : Float,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> UInt16 {
  check_float_cast(rt, v.to_double(), ty_ushort, loc)
  v.to_double().to_uint().to_uint16()
}

///|
#callsite(autofill(loc))
pub fn cast_float_to_uint(
  v : Float,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> UInt32 {
  check_float_cast(rt, v.to_double(), ty_uint, loc)
  v.to_double().to_uint()
}

///|
#callsite(autofill(loc))
pub fn cast_float_to_uint64(
  v : Float,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> UInt64 {
  check_float_cast(rt, v.to_double(), ty_ulong, loc)
  v.to_double().to_uint64()
}

///|
/// Instrumented `float` division. IEEE 754 defines the result, so this check is
/// outside the `undefined` group and must be requested explicitly.
#callsite(autofill(loc))
pub fn div_float(
  lhs : Float,
  rhs : Float,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> Float {
  if rhs == 0.0F {
    rt.report(FloatDivideByZero, Loc::from_source(loc))
  }
  lhs / rhs
}

///|
#callsite(autofill(loc))
pub fn div_double(
  lhs : Double,
  rhs : Double,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> Double {
  if rhs == 0.0 {
    rt.report(FloatDivideByZero, Loc::from_source(loc))
  }
  lhs / rhs
}
