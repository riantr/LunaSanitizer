///|
test "double to int overflow at the exact power of two" {
  let rt = fresh_rt()
  let _ = cast_double_to_int(2147483648.0, rt~)
  assert_eq(rt.error_count(), 1)
  assert_eq(
    first_line(rt).contains(
      "runtime error: value 2147483648 is outside the range of representable values of type 'int'",
    ),
    true,
  )
}

///|
test "truncation inside the open interval is clean" {
  let rt = fresh_rt()
  assert_eq(cast_double_to_int(2147483647.5, rt~), 2147483647)
  assert_eq(cast_double_to_int(-2147483648.5, rt~), -2147483648)
  assert_eq(cast_double_to_int(255.5, rt~), 255)
  assert_eq(cast_double_to_int(-0.5, rt~), 0)
  assert_eq(rt.error_count(), 0)
}

///|
test "one past the negative bound is reported" {
  let rt = fresh_rt()
  let _ = cast_double_to_int(-2147483649.0, rt~)
  assert_eq(rt.error_count(), 1)
  assert_eq(
    first_line(rt).contains("value -2147483649 is outside the range"),
    true,
  )
}

///|
test "nan and both infinities are reported" {
  let rt = fresh_rt()
  let zero = 0.0
  let one = 1.0
  let _ = cast_double_to_int(zero / zero, rt~)
  let _ = cast_double_to_int(one / zero, rt~)
  let _ = cast_double_to_int(-one / zero, rt~)
  assert_eq(rt.error_count(), 3)
  let lines = rt.captured_lines()
  assert_eq(lines[0].contains("value nan is outside the range"), true)
  assert_eq(lines[2].contains("value inf is outside the range"), true)
  assert_eq(lines[4].contains("value -inf is outside the range"), true)
}

///|
test "unsigned destination rejects -1 but accepts -0.5" {
  let rt = fresh_rt()
  assert_eq(cast_double_to_uint(-0.5, rt~), 0U)
  assert_eq(rt.error_count(), 0)
  let _ = cast_double_to_uint(-1.0, rt~)
  assert_eq(rt.error_count(), 1)
  assert_eq(
    first_line(rt).contains(
      "value -1 is outside the range of representable values of type 'unsigned int'",
    ),
    true,
  )
}

///|
test "unsigned char bound is 256 not 255" {
  let rt = fresh_rt()
  let expected : Byte = 255
  assert_eq(cast_double_to_byte(255.5, rt~), expected)
  assert_eq(rt.error_count(), 0)
  let _ = cast_double_to_byte(256.0, rt~)
  assert_eq(rt.error_count(), 1)
  assert_eq(
    first_line(rt).contains(
      "is outside the range of representable values of type 'unsigned char'",
    ),
    true,
  )
}

///|
test "int64 lower bound is inclusive despite double rounding" {
  let rt = fresh_rt()
  let _ = cast_double_to_int64(-9223372036854775808.0, rt~)
  assert_eq(rt.error_count(), 0)
  let _ = cast_double_to_int64(9223372036854775808.0, rt~)
  assert_eq(rt.error_count(), 1)
  assert_eq(
    first_line(rt).contains(
      "is outside the range of representable values of type 'long'",
    ),
    true,
  )
}

///|
test "uint64 upper bound is 2^64" {
  let rt = fresh_rt()
  let _ = cast_double_to_uint64(18446744073709551616.0, rt~)
  assert_eq(rt.error_count(), 1)
  // 2^64-1 rounds up to 2^64 as a Double, so it is out of range too.
  let _ = cast_double_to_uint64(18446744073709551615.0, rt~)
  assert_eq(rt.error_count(), 2)
}

///|
test "float source is checked at its own value" {
  let rt = fresh_rt()
  // 2^31 is exactly representable as a Float, so the report quotes it verbatim.
  let big : Float = Float::from_double(2147483648.0)
  let _ = cast_float_to_int(big, rt~)
  assert_eq(rt.error_count(), 1)
  assert_eq(
    first_line(rt).contains("value 2147483648 is outside the range"),
    true,
  )
  let small : Float = Float::from_double(1.5)
  assert_eq(cast_float_to_int(small, rt~), 1)
  assert_eq(rt.error_count(), 1)
}

///|
test "float division by zero reports and yields infinity" {
  let rt = fresh_rt()
  let result = div_double(1.0, 0.0, rt~)
  assert_eq(result.is_pos_inf(), true)
  assert_eq(rt.error_count(), 1)
  assert_eq(first_line(rt).contains("runtime error: division by zero"), true)
}

///|
test "float 0/0 reports once and yields nan" {
  let rt = fresh_rt()
  let zero : Float = Float::from_double(0.0)
  let result = div_float(zero, zero, rt~)
  assert_eq(result.is_nan(), true)
  assert_eq(rt.error_count(), 1)
}

///|
test "float-divide-by-zero is outside the undefined group" {
  let rt = Runtime::new(Options::default(), CheckSet::undefined())
  rt.set_sink(Memory([]))
  let _ = div_double(1.0, 0.0, rt~)
  assert_eq(rt.error_count(), 0)
}

///|
test "clean float division does not report" {
  let rt = fresh_rt()
  assert_eq(div_double(1.0, 0.5, rt~), 2.0)
  assert_eq(div_double(-1.0, 0.0, rt~).is_neg_inf(), true)
  assert_eq(rt.error_count(), 1)
}

///|
test "float cast overflow uses the float-cast-overflow check kind" {
  let rt = fresh_rt()
  let _ = cast_double_to_int(1.0e30, rt~)
  assert_eq(rt.count_of(FloatCastOverflow), 1)
  assert_eq(first_line(rt).contains("value 1e+30 is outside"), true)
}
