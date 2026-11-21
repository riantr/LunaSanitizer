///|
/// The source operand as a raw 64-bit pattern.
fn source_bits(v : Value) -> UInt64 {
  match v {
    Signed(x) => x.reinterpret_as_uint64()
    Unsigned(x) => x
    _ => 0UL
  }
}

///|
/// Keep only the low `ty.bit_width` bits, exactly as a C assignment does.
fn truncate_bits(raw : UInt64, ty : TypeInfo) -> UInt64 {
  if ty.bit_width >= 64 {
    raw
  } else {
    raw & ty.unsigned_max()
  }
}

///|
/// Interpret a truncated pattern as a value of `ty`, sign-extending when needed.
fn value_of_bits(raw : UInt64, ty : TypeInfo) -> Value {
  if ty.is_unsigned() {
    return Unsigned(raw)
  }
  if ty.bit_width >= 64 {
    return Signed(raw.reinterpret_as_int64())
  }
  let span = 1UL << ty.bit_width
  if raw >= span / 2UL {
    Signed((raw - span).reinterpret_as_int64())
  } else {
    Signed(raw.reinterpret_as_int64())
  }
}

///|
/// (is negative, magnitude) so signed and unsigned values compare by meaning
/// rather than by bit pattern.
fn sign_magnitude(v : Value) -> (Bool, UInt64) {
  match v {
    Signed(x) =>
      if x < 0L {
        (true, 0UL - x.reinterpret_as_uint64())
      } else {
        (false, x.reinterpret_as_uint64())
      }
    Unsigned(x) => (false, x)
    _ => (false, 0UL)
  }
}

///|
/// Which implicit-conversion check applies, following clang's classification:
/// narrowing is truncation (signed or unsigned by the *source*), and a
/// same-width signedness flip is a sign change. Widening between types of the
/// same signedness can never change a value, so it is not instrumented.
fn implicit_kind(from_ty : TypeInfo, to_ty : TypeInfo) -> CheckKind? {
  if to_ty.bit_width < from_ty.bit_width {
    if from_ty.is_unsigned() {
      Some(ImplicitUnsignedIntegerTruncation)
    } else {
      Some(ImplicitSignedIntegerTruncation)
    }
  } else if from_ty.is_signed != to_ty.is_signed {
    Some(ImplicitIntegerSignChange)
  } else {
    None
  }
}

///|
fn implicit_check(
  kind : CheckKind,
  from : Value,
  from_ty : TypeInfo,
  to : Value,
  to_ty : TypeInfo,
) -> Check {
  match kind {
    ImplicitUnsignedIntegerTruncation =>
      ImplicitUnsignedTruncation(from, from_ty, to, to_ty)
    ImplicitSignedIntegerTruncation =>
      ImplicitSignedTruncation(from, from_ty, to, to_ty)
    _ => ImplicitSignChange(from, from_ty, to, to_ty)
  }
}

///|
/// Instrumented implicit integer conversion. Reports only when the destination
/// actually holds a different mathematical value, and returns that value.
#callsite(autofill(loc))
pub fn implicit_convert(
  from : Value,
  from_ty : TypeInfo,
  to_ty : TypeInfo,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> Value {
  let to = value_of_bits(truncate_bits(source_bits(from), to_ty), to_ty)
  match implicit_kind(from_ty, to_ty) {
    Some(kind) =>
      if sign_magnitude(from) != sign_magnitude(to) {
        rt.report(
          implicit_check(kind, from, from_ty, to, to_ty),
          Loc::from_source(loc),
        )
      }
    None => ()
  }
  to
}

///|
/// Instrumented assignment to a bitfield of `width` bits. The destination type
/// keeps the declared type's name but carries the bitfield's width, which is
/// what makes the report read `(3-bit, unsigned)`.
#callsite(autofill(loc))
pub fn assign_bitfield(
  from : Value,
  from_ty : TypeInfo,
  name : String,
  width : Int32,
  is_signed : Bool,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> Value {
  let to_ty = TypeInfo::integer(name, width, is_signed)
  let to = value_of_bits(truncate_bits(source_bits(from), to_ty), to_ty)
  if sign_magnitude(from) != sign_magnitude(to) {
    rt.report(
      ImplicitBitfieldConversion(from, from_ty, to, to_ty),
      Loc::from_source(loc),
    )
  }
  to
}

///|
#callsite(autofill(loc))
pub fn assign_int_to_uint(
  v : Int32,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> UInt32 {
  let to = implicit_convert(Signed(v.to_int64()), ty_int, ty_uint, rt~, loc~)
  match to {
    Unsigned(x) => x.to_uint()
    _ => 0U
  }
}

///|
#callsite(autofill(loc))
pub fn assign_uint_to_int(
  v : UInt32,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> Int32 {
  let to = implicit_convert(Unsigned(v.to_uint64()), ty_uint, ty_int, rt~, loc~)
  match to {
    Signed(x) => x.to_int()
    _ => 0
  }
}

///|
#callsite(autofill(loc))
pub fn assign_int_to_uchar(
  v : Int32,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> Byte {
  let to = implicit_convert(Signed(v.to_int64()), ty_int, ty_uchar, rt~, loc~)
  match to {
    Unsigned(x) => x.to_byte()
    _ => 0
  }
}

///|
#callsite(autofill(loc))
pub fn assign_uint_to_uchar(
  v : UInt32,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> Byte {
  let to = implicit_convert(
    Unsigned(v.to_uint64()),
    ty_uint,
    ty_uchar,
    rt~,
    loc~,
  )
  match to {
    Unsigned(x) => x.to_byte()
    _ => 0
  }
}

///|
#callsite(autofill(loc))
pub fn assign_int_to_short(
  v : Int32,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> Int16 {
  let to = implicit_convert(Signed(v.to_int64()), ty_int, ty_short, rt~, loc~)
  match to {
    Signed(x) => Int16::from_int64(x)
    _ => Int16::from_int(0)
  }
}

///|
#callsite(autofill(loc))
pub fn assign_int_to_ushort(
  v : Int32,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> UInt16 {
  let to = implicit_convert(Signed(v.to_int64()), ty_int, ty_ushort, rt~, loc~)
  match to {
    Unsigned(x) => x.to_uint16()
    _ => 0
  }
}

///|
#callsite(autofill(loc))
pub fn assign_int64_to_int(
  v : Int64,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> Int32 {
  let to = implicit_convert(Signed(v), ty_long, ty_int, rt~, loc~)
  match to {
    Signed(x) => x.to_int()
    _ => 0
  }
}

///|
#callsite(autofill(loc))
pub fn assign_uint64_to_uint(
  v : UInt64,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> UInt32 {
  let to = implicit_convert(Unsigned(v), ty_ulong, ty_uint, rt~, loc~)
  match to {
    Unsigned(x) => x.to_uint()
    _ => 0U
  }
}
