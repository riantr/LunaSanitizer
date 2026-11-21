///|
test "signed to unsigned same width is a sign change" {
  let rt = fresh_rt()
  assert_eq(assign_int_to_uint(-1, rt~), 4294967295U)
  assert_eq(rt.error_count(), 1)
  assert_eq(rt.count_of(ImplicitIntegerSignChange), 1)
  assert_eq(
    first_line(rt).contains(
      "runtime error: implicit conversion from type 'int' of value '-1' (32-bit, signed) to type 'unsigned int' changed the value to '4294967295' (32-bit, unsigned)",
    ),
    true,
  )
}

///|
test "unsigned to signed same width is a sign change" {
  let rt = fresh_rt()
  assert_eq(assign_uint_to_int(4294967295U, rt~), -1)
  assert_eq(rt.count_of(ImplicitIntegerSignChange), 1)
  assert_eq(
    first_line(rt).contains(
      "from type 'unsigned int' of value '4294967295' (32-bit, unsigned) to type 'int' changed the value to '-1' (32-bit, signed)",
    ),
    true,
  )
}

///|
test "signed source narrowing is signed truncation" {
  let rt = fresh_rt()
  let expected : Byte = 0
  assert_eq(assign_int_to_uchar(256, rt~), expected)
  assert_eq(rt.count_of(ImplicitSignedIntegerTruncation), 1)
  assert_eq(
    first_line(rt).contains(
      "from type 'int' of value '256' (32-bit, signed) to type 'unsigned char' changed the value to '0' (8-bit, unsigned)",
    ),
    true,
  )
}

///|
test "unsigned source narrowing is unsigned truncation" {
  let rt = fresh_rt()
  let expected : Byte = 255
  assert_eq(assign_uint_to_uchar(4294967295U, rt~), expected)
  assert_eq(rt.count_of(ImplicitUnsignedIntegerTruncation), 1)
  assert_eq(
    first_line(rt).contains(
      "from type 'unsigned int' of value '4294967295' (32-bit, unsigned) to type 'unsigned char' changed the value to '255' (8-bit, unsigned)",
    ),
    true,
  )
}

///|
test "narrowing to short and ushort" {
  let rt = fresh_rt()
  assert_eq(assign_int_to_short(70000, rt~), Int16::from_int(4464))
  let expected : UInt16 = 65535
  assert_eq(assign_int_to_ushort(-1, rt~), expected)
  assert_eq(rt.error_count(), 2)
  assert_eq(rt.count_of(ImplicitSignedIntegerTruncation), 2)
}

///|
test "64-bit sources narrow correctly" {
  let rt = fresh_rt()
  assert_eq(assign_int64_to_int(4294967296L, rt~), 0)
  assert_eq(assign_uint64_to_uint(18446744073709551615UL, rt~), 4294967295U)
  assert_eq(rt.count_of(ImplicitSignedIntegerTruncation), 1)
  assert_eq(rt.count_of(ImplicitUnsignedIntegerTruncation), 1)
}

///|
test "value-preserving conversions are silent" {
  let rt = fresh_rt()
  assert_eq(assign_int_to_uint(5, rt~), 5U)
  let expected : Byte = 255
  assert_eq(assign_int_to_uchar(255, rt~), expected)
  assert_eq(assign_uint_to_int(2147483647U, rt~), 2147483647)
  assert_eq(assign_int_to_short(-32768, rt~), Int16::from_int(-32768))
  assert_eq(rt.error_count(), 0)
}

///|
test "widening is never instrumented" {
  let rt = fresh_rt()
  let to = implicit_convert(Signed(-1L), ty_int, ty_long, rt~)
  assert_eq(to, Signed(-1L))
  let up = implicit_convert(Unsigned(4294967295UL), ty_uint, ty_ulong, rt~)
  assert_eq(up, Unsigned(4294967295UL))
  assert_eq(rt.error_count(), 0)
}

///|
test "bitfield conversion reports the bitfield width" {
  let rt = fresh_rt()
  let to = assign_bitfield(Signed(8L), ty_int, "unsigned int", 3, false, rt~)
  assert_eq(to, Unsigned(0UL))
  assert_eq(rt.count_of(ImplicitBitfieldConversion), 1)
  assert_eq(
    first_line(rt).contains(
      "from type 'int' of value '8' (32-bit, signed) to type 'unsigned int' changed the value to '0' (3-bit, unsigned)",
    ),
    true,
  )
}

///|
test "signed bitfield keeps values that fit" {
  let rt = fresh_rt()
  assert_eq(
    assign_bitfield(Signed(-1L), ty_int, "int", 3, true, rt~),
    Signed(-1L),
  )
  assert_eq(rt.error_count(), 0)
  assert_eq(
    assign_bitfield(Signed(4L), ty_int, "int", 3, true, rt~),
    Signed(-4L),
  )
  assert_eq(rt.error_count(), 1)
}

///|
test "implicit conversions are outside the undefined group" {
  let rt = Runtime::new(Options::default(), CheckSet::undefined())
  rt.set_sink(Memory([]))
  let _ = assign_int_to_uint(-1, rt~)
  let _ = assign_uint_to_uchar(4294967295U, rt~)
  assert_eq(rt.error_count(), 0)
}

///|
test "implicit-conversion group enables all three integer checks" {
  let rt = Runtime::new(
    Options::default(),
    CheckSet::parse("implicit-conversion"),
  )
  rt.set_sink(Memory([]))
  let _ = assign_int_to_uint(-1, rt~)
  let _ = assign_int_to_uchar(256, rt~)
  let _ = assign_uint_to_uchar(4294967295U, rt~)
  assert_eq(rt.error_count(), 3)
}
