///|
fn kind_name(check : Check) -> String {
  check.kind().name()
}

///|
fn sample_checks() -> Array[Check] {
  let checks : Array[Check] = [
    IntegerOverflow(Add, Signed(1L), Signed(1L), ty_int),
    IntegerOverflow(Add, Unsigned(1UL), Unsigned(1UL), ty_uint),
    NegateOverflow(Signed(-2147483648L), ty_int),
    DivremOverflow(Signed(-9223372036854775808L), Signed(-1L), ty_long),
    IntegerDivideByZero,
    ShiftOutOfBounds(ExponentNegative, Signed(1L), Signed(-1L), ty_int),
    ShiftOutOfBounds(BaseNegative, Signed(-1L), Signed(1L), ty_int),
    ShiftOutOfBounds(BaseOverflow, Unsigned(1UL), Unsigned(31UL), ty_uint),
    FloatCastOverflow(Real(-1.5), ty_uchar),
    FloatDivideByZero,
    ImplicitUnsignedTruncation(
      Unsigned(4294967295UL),
      ty_uint,
      Unsigned(255UL),
      ty_uchar,
    ),
    ImplicitSignedTruncation(Signed(300L), ty_int, Signed(44L), ty_schar),
    ImplicitSignChange(Signed(-1L), ty_int, Unsigned(4294967295UL), ty_uint),
    ImplicitBitfieldConversion(
      Signed(8L),
      ty_int,
      Unsigned(0UL),
      TypeInfo::integer("unsigned int", 3, false),
    ),
    TypeMismatch(ReferenceBinding, 0UL, ty_int, 4, None),
    TypeMismatch(MemberAccess, 3UL, ty_int, 4, None),
    TypeMismatch(
      DowncastPointer,
      8UL,
      ty_int,
      4,
      Some(TypeInfo::structure("Base")),
    ),
    TypeMismatch(MemberAccess, 8UL, ty_int, 4, None),
    OutOfBounds(Signed(4L), TypeInfo::array_of(ty_int, 4)),
    LocalOutOfBounds(Signed(-1L), TypeInfo::array_of(ty_int, 4)),
    InvalidValueLoad(Unsigned(2UL), ty_bool),
    InvalidValueLoad(Signed(7L), TypeInfo::enumeration("Color")),
    FunctionTypeMismatch("foo", TypeInfo::function_type("void (int)")),
    PointerOverflow(ZeroOffsetToNull, 0UL, 0UL),
    InvalidBuiltin("__builtin_clz"),
    MissingReturn,
    Unreachable,
    VlaBoundNotPositive(Signed(0L)),
    NonNullArg(2),
    NonNullReturn,
    NullabilityArg(1),
    NullabilityAssign(TypeInfo::pointer_to(ty_int)),
    NullabilityReturn,
  ]
  checks
}

///|
test "every fine-grained check kind is reachable from some violation" {
  let seen : Map[String, Bool] = Map([])
  for check in sample_checks() {
    seen[check.kind().name()] = true
  }
  for kind in CheckKind::all() {
    assert_eq(seen.get(kind.name()), Some(true))
  }
}

///|
test "IntOp symbols" {
  assert_eq(Add.symbol(), "+")
  assert_eq(Sub.symbol(), "-")
  assert_eq(Mul.symbol(), "*")
}

///|
test "TypeCheckKind prefixes" {
  assert_eq(ReferenceBinding.prefix(), "reference binding to ")
  assert_eq(MemberAccess.prefix(), "member access within ")
  assert_eq(MemberCall.prefix(), "member call on ")
  assert_eq(ConstructorCall.prefix(), "constructor call on ")
  assert_eq(DowncastPointer.prefix(), "downcast of ")
  assert_eq(DowncastReference.prefix(), "downcast of ")
  assert_eq(Upcast.prefix(), "upcast of ")
  assert_eq(UpcastToVirtualBase.prefix(), "upcast to virtual base of ")
  assert_eq(NonnullAssign.prefix(), "assignment of ")
}

///|
test "only the four cast kinds are vptr checks" {
  let casts : Array[TypeCheckKind] = [
    DowncastPointer,
    DowncastReference,
    Upcast,
    UpcastToVirtualBase,
  ]
  for tck in casts {
    assert_eq(tck.is_cast(), true)
  }
  let others : Array[TypeCheckKind] = [
    ReferenceBinding,
    MemberAccess,
    MemberCall,
    ConstructorCall,
    NonnullAssign,
  ]
  for tck in others {
    assert_eq(tck.is_cast(), false)
  }
}

///|
test "integer overflow wording and signedness" {
  let signed : Check = IntegerOverflow(
    Add,
    Signed(2147483647L),
    Signed(1L),
    ty_int,
  )
  assert_eq(kind_name(signed), "signed-integer-overflow")
  assert_eq(
    signed.message(),
    "signed integer overflow: 2147483647 + 1 cannot be represented in type 'int'",
  )
  let unsigned : Check = IntegerOverflow(
    Mul,
    Unsigned(4294967295UL),
    Unsigned(2UL),
    ty_uint,
  )
  assert_eq(kind_name(unsigned), "unsigned-integer-overflow")
  assert_eq(
    unsigned.message(),
    "unsigned integer overflow: 4294967295 * 2 cannot be represented in type 'unsigned int'",
  )
  let sub : Check = IntegerOverflow(Sub, Signed(0L), Signed(1L), ty_schar)
  assert_eq(
    sub.message(),
    "signed integer overflow: 0 - 1 cannot be represented in type 'signed char'",
  )
}

///|
test "negation and divrem overflow wording" {
  let neg : Check = NegateOverflow(Signed(-2147483648L), ty_int)
  assert_eq(kind_name(neg), "signed-integer-overflow")
  assert_eq(
    neg.message(),
    "negation of -2147483648 cannot be represented in type 'int'; " +
    "cast to an unsigned type to negate this value to itself",
  )
  let unsigned_neg : Check = NegateOverflow(Unsigned(1UL), ty_uint)
  assert_eq(kind_name(unsigned_neg), "unsigned-integer-overflow")
  let divrem : Check = DivremOverflow(
    Signed(-9223372036854775808L),
    Signed(-1L),
    ty_long,
  )
  assert_eq(kind_name(divrem), "signed-integer-overflow")
  assert_eq(
    divrem.message(),
    "division of -9223372036854775808 by -1 cannot be represented in type 'long'",
  )
}

///|
test "both division-by-zero checks share the same wording" {
  let int : Check = IntegerDivideByZero
  let float : Check = FloatDivideByZero
  assert_eq(kind_name(int), "integer-divide-by-zero")
  assert_eq(kind_name(float), "float-divide-by-zero")
  assert_eq(int.message(), "division by zero")
  assert_eq(float.message(), "division by zero")
}

///|
test "shift diagnostics pick the right fine-grained check" {
  let negative : Check = ShiftOutOfBounds(
    ExponentNegative,
    Signed(1L),
    Signed(-1L),
    ty_int,
  )
  assert_eq(kind_name(negative), "shift-exponent")
  assert_eq(negative.message(), "shift exponent -1 is negative")
  let too_large : Check = ShiftOutOfBounds(
    ExponentTooLarge,
    Signed(1L),
    Signed(32L),
    ty_int,
  )
  assert_eq(kind_name(too_large), "shift-exponent")
  assert_eq(
    too_large.message(),
    "shift exponent 32 is too large for 32-bit type 'int'",
  )
  let base : Check = ShiftOutOfBounds(
    BaseNegative,
    Signed(-1L),
    Signed(1L),
    ty_int,
  )
  assert_eq(kind_name(base), "shift-base")
  assert_eq(base.message(), "left shift of negative value -1")
  let signed_overflow : Check = ShiftOutOfBounds(
    BaseOverflow,
    Signed(1L),
    Signed(31L),
    ty_int,
  )
  assert_eq(kind_name(signed_overflow), "shift-base")
  assert_eq(
    signed_overflow.message(),
    "left shift of 1 by 31 places cannot be represented in type 'int'",
  )
  let unsigned_overflow : Check = ShiftOutOfBounds(
    BaseOverflow,
    Unsigned(1UL),
    Unsigned(31UL),
    ty_uint,
  )
  assert_eq(kind_name(unsigned_overflow), "unsigned-shift-base")
  assert_eq(
    unsigned_overflow.message(),
    "left shift of 1 by 31 places cannot be represented in type 'unsigned int'",
  )
}

///|
test "float cast overflow wording" {
  let check : Check = FloatCastOverflow(Real(-1.5), ty_uchar)
  assert_eq(kind_name(check), "float-cast-overflow")
  assert_eq(
    check.message(),
    "value -1.5 is outside the range of representable values of type 'unsigned char'",
  )
}

///|
test "implicit conversion wording carries both widths and signednesses" {
  let trunc : Check = ImplicitUnsignedTruncation(
    Unsigned(4294967295UL),
    ty_uint,
    Unsigned(255UL),
    ty_uchar,
  )
  assert_eq(kind_name(trunc), "implicit-unsigned-integer-truncation")
  assert_eq(
    trunc.message(),
    "implicit conversion from type 'unsigned int' of value '4294967295' " +
    "(32-bit, unsigned) to type 'unsigned char' changed the value to '255' " +
    "(8-bit, unsigned)",
  )
  let signed : Check = ImplicitSignedTruncation(
    Signed(300L),
    ty_int,
    Signed(44L),
    ty_schar,
  )
  assert_eq(kind_name(signed), "implicit-signed-integer-truncation")
  assert_eq(
    signed.message(),
    "implicit conversion from type 'int' of value '300' (32-bit, signed) " +
    "to type 'signed char' changed the value to '44' (8-bit, signed)",
  )
  let sign : Check = ImplicitSignChange(
    Signed(-1L),
    ty_int,
    Unsigned(4294967295UL),
    ty_uint,
  )
  assert_eq(kind_name(sign), "implicit-integer-sign-change")
  assert_eq(
    sign.message(),
    "implicit conversion from type 'int' of value '-1' (32-bit, signed) " +
    "to type 'unsigned int' changed the value to '4294967295' (32-bit, unsigned)",
  )
}

///|
test "bitfield conversions report the field width, not the storage width" {
  let check : Check = ImplicitBitfieldConversion(
    Signed(8L),
    ty_int,
    Unsigned(0UL),
    TypeInfo::integer("unsigned int", 3, false),
  )
  assert_eq(kind_name(check), "implicit-bitfield-conversion")
  assert_eq(
    check.message(),
    "implicit conversion from type 'int' of value '8' (32-bit, signed) " +
    "to type 'unsigned int' changed the value to '0' (3-bit, unsigned)",
  )
}

///|
test "TypeMismatch classifies null, alignment, vptr and object size" {
  let null : Check = TypeMismatch(ReferenceBinding, 0UL, ty_int, 4, None)
  assert_eq(kind_name(null), "null")
  assert_eq(null.message(), "reference binding to null pointer of type 'int'")
  let misaligned : Check = TypeMismatch(MemberAccess, 3UL, ty_int, 4, None)
  assert_eq(kind_name(misaligned), "alignment")
  assert_eq(
    misaligned.message(),
    "member access within misaligned address 0x3 for type 'int', " +
    "which requires 4 byte alignment",
  )
  let vptr : Check = TypeMismatch(
    DowncastPointer,
    8UL,
    ty_int,
    4,
    Some(TypeInfo::structure("Base")),
  )
  assert_eq(kind_name(vptr), "vptr")
  assert_eq(
    vptr.message(),
    "downcast of address 0x8 which does not point to an object of type 'int'",
  )
  let size : Check = TypeMismatch(MemberAccess, 8UL, ty_int, 4, None)
  assert_eq(kind_name(size), "object-size")
  assert_eq(
    size.message(),
    "member access within address 0x8 which does not point to an object of type 'int'",
  )
}

///|
test "a zero alignment requirement skips the alignment branch" {
  let check : Check = TypeMismatch(MemberAccess, 3UL, ty_int, 0, None)
  assert_eq(kind_name(check), "object-size")
  assert_eq(
    check.message(),
    "member access within address 0x3 which does not point to an object of type 'int'",
  )
}

///|
test "a null cast is a null check, not a vptr check" {
  let check : Check = TypeMismatch(
    DowncastPointer,
    0UL,
    ty_int,
    4,
    Some(TypeInfo::structure("Base")),
  )
  assert_eq(kind_name(check), "null")
  assert_eq(check.message(), "downcast of null pointer of type 'int'")
  assert_eq(check.notes().length(), 0)
}

///|
test "every TypeCheckKind prefix reaches the diagnostic" {
  let kinds : Array[TypeCheckKind] = [
    ReferenceBinding,
    MemberAccess,
    MemberCall,
    ConstructorCall,
    DowncastPointer,
    DowncastReference,
    Upcast,
    UpcastToVirtualBase,
    NonnullAssign,
  ]
  for tck in kinds {
    let check : Check = TypeMismatch(tck, 0UL, ty_int, 4, None)
    assert_eq(check.message(), tck.prefix() + "null pointer of type 'int'")
  }
}

///|
test "only casts with a known dynamic type get a note" {
  let base = TypeInfo::structure("Base")
  let cast : Check = TypeMismatch(DowncastPointer, 8UL, ty_int, 4, Some(base))
  assert_eq(cast.notes().length(), 1)
  assert_eq(cast.notes()[0], "object is of type 'Base'")
  let no_dynamic : Check = TypeMismatch(DowncastPointer, 8UL, ty_int, 4, None)
  assert_eq(no_dynamic.notes().length(), 0)
  let not_cast : Check = TypeMismatch(MemberAccess, 8UL, ty_int, 4, Some(base))
  assert_eq(not_cast.notes().length(), 0)
  let overflow : Check = IntegerOverflow(Add, Signed(1L), Signed(1L), ty_int)
  assert_eq(overflow.notes().length(), 0)
}

///|
test "bounds diagnostics name the array type" {
  let array_ty = TypeInfo::array_of(ty_int, 4)
  assert_eq(array_ty.name, "int [4]")
  let array_check : Check = OutOfBounds(Signed(4L), array_ty)
  assert_eq(kind_name(array_check), "array-bounds")
  assert_eq(array_check.message(), "index 4 out of bounds for type 'int [4]'")
  let local_check : Check = LocalOutOfBounds(Signed(-1L), array_ty)
  assert_eq(kind_name(local_check), "local-bounds")
  assert_eq(local_check.message(), "index -1 out of bounds for type 'int [4]'")
}

///|
test "bool and enum loads are distinct checks with shared wording" {
  let bool_load : Check = InvalidValueLoad(Unsigned(2UL), ty_bool)
  assert_eq(kind_name(bool_load), "bool")
  assert_eq(
    bool_load.message(),
    "load of value 2, which is not a valid value for type 'bool'",
  )
  let enum_load : Check = InvalidValueLoad(
    Signed(7L),
    TypeInfo::enumeration("Color"),
  )
  assert_eq(kind_name(enum_load), "enum")
  assert_eq(
    enum_load.message(),
    "load of value 7, which is not a valid value for type 'Color'",
  )
}

///|
test "function type mismatch wording" {
  let check : Check = FunctionTypeMismatch(
    "foo",
    TypeInfo::function_type("void (int)"),
  )
  assert_eq(kind_name(check), "function")
  assert_eq(
    check.message(),
    "call to function foo through pointer to incorrect function type 'void (int)'",
  )
}

///|
test "all six pointer overflow branches" {
  let cases : Array[(PointerOverflowKind, UInt64, UInt64, String)] = [
    (ZeroOffsetToNull, 0UL, 0UL, "applying zero offset to null pointer"),
    (
      NonZeroOffsetToNull,
      0UL,
      8UL,
      "applying non-zero offset 0x8 to null pointer",
    ),
    (
      NonNullToNull,
      8UL,
      0UL,
      "applying non-zero offset 0x8 to non-null pointer resulted in null pointer",
    ),
    (
      AdditionOverflow,
      0xFFFFFFFFFFFFFFF0UL,
      0x10UL,
      "addition of unsigned offset to 0xfffffffffffffff0 overflowed to 0x10",
    ),
    (
      SubtractionOverflow,
      0x8UL,
      0xFFFFFFFFFFFFFFF0UL,
      "subtraction of unsigned offset from 0x8 overflowed to 0xfffffffffffffff0",
    ),
    (
      IndexOverflow,
      0xFFFFFFFFFFFFFFF0UL,
      0x10UL,
      "pointer index expression with base 0xfffffffffffffff0 overflowed to 0x10",
    ),
  ]
  for (kind, base, result, text) in cases {
    let check : Check = PointerOverflow(kind, base, result)
    assert_eq(kind_name(check), "pointer-overflow")
    assert_eq(check.message(), text)
  }
}

///|
test "builtin, return and unreachable wording" {
  let builtin : Check = InvalidBuiltin("__builtin_clz")
  assert_eq(kind_name(builtin), "builtin")
  assert_eq(
    builtin.message(),
    "passing zero to __builtin_clz(), which is not a valid argument",
  )
  let ret : Check = MissingReturn
  assert_eq(kind_name(ret), "return")
  assert_eq(
    ret.message(),
    "execution reached the end of a value-returning function without returning a value",
  )
  let unreach : Check = Unreachable
  assert_eq(kind_name(unreach), "unreachable")
  assert_eq(
    unreach.message(),
    "execution reached a __builtin_unreachable() call",
  )
}

///|
test "vla bound wording" {
  let zero : Check = VlaBoundNotPositive(Signed(0L))
  assert_eq(kind_name(zero), "vla-bound")
  assert_eq(
    zero.message(),
    "variable length array bound evaluates to non-positive value 0",
  )
  let negative : Check = VlaBoundNotPositive(Signed(-3L))
  assert_eq(
    negative.message(),
    "variable length array bound evaluates to non-positive value -3",
  )
}

///|
test "nonnull attributes and nullability are separate checks" {
  let arg : Check = NonNullArg(2)
  assert_eq(kind_name(arg), "nonnull-attribute")
  assert_eq(
    arg.message(),
    "null pointer passed as argument 2, which is declared to never be null",
  )
  let ret : Check = NonNullReturn
  assert_eq(kind_name(ret), "returns-nonnull-attribute")
  assert_eq(
    ret.message(),
    "null pointer returned from function declared to never return null",
  )
  let narg : Check = NullabilityArg(1)
  assert_eq(kind_name(narg), "nullability-arg")
  assert_eq(
    narg.message(),
    "null passed as argument 1, which is declared to never be null",
  )
  let assign : Check = NullabilityAssign(TypeInfo::pointer_to(ty_int))
  assert_eq(kind_name(assign), "nullability-assign")
  assert_eq(
    assign.message(),
    "null assigned to lvalue of type 'int *', which is declared to never be null",
  )
  let nret : Check = NullabilityReturn
  assert_eq(kind_name(nret), "nullability-return")
  assert_eq(
    nret.message(),
    "null returned from function declared to never return null",
  )
}

///|
test "Frame carries a function name and a location" {
  let frame = Frame::make("demo_null", Loc::make("src/demo.c", 3, 5))
  assert_eq(frame.function, "demo_null")
  assert_eq(frame.loc.to_string(), "src/demo.c:3:5")
}
