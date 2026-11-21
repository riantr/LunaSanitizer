///|
fn fresh_rt() -> Runtime {
  let rt = Runtime::new(Options::default(), CheckSet::all())
  rt.set_sink(Memory([]))
  rt
}

///|
fn first_line(rt : Runtime) -> String {
  let lines = rt.captured_lines()
  if lines.length() == 0 {
    ""
  } else {
    lines[0]
  }
}

///|
test "signed add overflow reports and wraps" {
  let rt = fresh_rt()
  let result = add_int(2147483647, 1, rt~)
  assert_eq(result, -2147483648)
  assert_eq(rt.error_count(), 1)
  assert_eq(
    first_line(rt).contains(
      "runtime error: signed integer overflow: 2147483647 + 1 cannot be represented in type 'int'",
    ),
    true,
  )
}

///|
test "clean add does not report" {
  let rt = fresh_rt()
  assert_eq(add_int(1000, 2000, rt~), 3000)
  assert_eq(rt.error_count(), 0)
}

///|
test "signed sub and mul overflow" {
  let rt = fresh_rt()
  let _ = sub_int(-2147483648, 1, rt~)
  let _ = mul_int(2147483647, 2, rt~)
  assert_eq(rt.error_count(), 2)
  assert_eq(rt.count_of(SignedIntegerOverflow), 2)
}

///|
test "negate overflow message" {
  let rt = fresh_rt()
  let _ = neg_int(-2147483648, rt~)
  assert_eq(
    first_line(rt).contains(
      "negation of -2147483648 cannot be represented in type 'int'; cast to an unsigned type to negate this value to itself",
    ),
    true,
  )
}

///|
test "int64 overflow boundaries are exact" {
  let rt = fresh_rt()
  let max = 9223372036854775807L
  let min = -9223372036854775808L
  assert_eq(add_int64(max, 0L, rt~), max)
  assert_eq(rt.error_count(), 0)
  let _ = add_int64(max, 1L, rt~)
  assert_eq(rt.error_count(), 1)
  let _ = sub_int64(min, 1L, rt~)
  assert_eq(rt.error_count(), 2)
  let _ = mul_int64(max, 1L, rt~)
  assert_eq(rt.error_count(), 2)
  let _ = mul_int64(min, 1L, rt~)
  assert_eq(rt.error_count(), 2)
  let _ = mul_int64(min, -1L, rt~)
  assert_eq(rt.error_count(), 3)
  let _ = mul_int64(4294967296L, 4294967296L, rt~)
  assert_eq(rt.error_count(), 4)
  let _ = mul_int64(4294967295L, 2147483647L, rt~)
  assert_eq(rt.error_count(), 4)
}

///|
test "int16 overflow uses 16-bit range" {
  let rt = fresh_rt()
  let _ = add_int16(32767, 1, rt~)
  assert_eq(rt.error_count(), 1)
  assert_eq(first_line(rt).contains("in type 'short'"), true)
  let _ = add_int16(30000, 2000, rt~)
  assert_eq(rt.error_count(), 1)
}

///|
test "unsigned overflow is reported under its own check" {
  let rt = fresh_rt()
  let _ = add_uint(4294967295, 1, rt~)
  assert_eq(rt.count_of(UnsignedIntegerOverflow), 1)
  assert_eq(rt.count_of(SignedIntegerOverflow), 0)
  assert_eq(
    first_line(rt).contains(
      "unsigned integer overflow: 4294967295 + 1 cannot be represented in type 'unsigned int'",
    ),
    true,
  )
}

///|
test "unsigned byte and uint64 overflow" {
  let rt = fresh_rt()
  let _ = add_byte(255, 1, rt~)
  let _ = sub_byte(0, 1, rt~)
  let _ = mul_uint64(18446744073709551615UL, 2UL, rt~)
  let _ = neg_uint64(1UL, rt~)
  assert_eq(rt.error_count(), 4)
}

///|
test "silence_unsigned_overflow suppresses only unsigned reports" {
  let opts = Options::default()
  opts.silence_unsigned_overflow = true
  let rt = Runtime::new(opts, CheckSet::all())
  rt.set_sink(Memory([]))
  let _ = add_uint(4294967295, 1, rt~)
  let _ = add_int(2147483647, 1, rt~)
  assert_eq(rt.error_count(), 1)
  assert_eq(rt.count_of(SignedIntegerOverflow), 1)
}

///|
test "division by zero reports then traps" {
  let rt = fresh_rt()
  let outcome = div_int(10, 0, rt~) catch { UbsanTrap(_) => -1 }
  assert_eq(outcome, -1)
  assert_eq(first_line(rt).contains("runtime error: division by zero"), true)
  assert_eq(rt.count_of(IntegerDivideByZero), 1)
}

///|
test "INT_MIN / -1 reports divrem overflow" {
  let rt = fresh_rt()
  let outcome = div_int(-2147483648, -1, rt~) catch { UbsanTrap(_) => 0 }
  assert_eq(outcome, 0)
  assert_eq(
    first_line(rt).contains(
      "division of -2147483648 by -1 cannot be represented in type 'int'",
    ),
    true,
  )
}

///|
test "INT_MIN % -1 reports divrem overflow" {
  let rt = fresh_rt()
  let _ = rem_int64(-9223372036854775808L, -1L, rt~) catch {
    UbsanTrap(_) => 0L
  }
  assert_eq(rt.count_of(SignedIntegerOverflow), 1)
}

///|
test "clean division and remainder" {
  let rt = fresh_rt()
  assert_eq(div_int(-2147483648, 1, rt~), -2147483648)
  assert_eq(rem_int(7, 3, rt~), 1)
  assert_eq(div_uint(4294967295, 1, rt~), 4294967295)
  assert_eq(rt.error_count(), 0)
}

///|
test "shift exponent too large" {
  let rt = fresh_rt()
  let _ = shl_int(1, 32, rt~)
  assert_eq(
    first_line(rt).contains(
      "shift exponent 32 is too large for 32-bit type 'int'",
    ),
    true,
  )
}

///|
test "shift exponent negative" {
  let rt = fresh_rt()
  let _ = shl_int(1, -1, rt~)
  assert_eq(first_line(rt).contains("shift exponent -1 is negative"), true)
}

///|
test "left shift of negative value" {
  let rt = fresh_rt()
  let _ = shl_int(-1, 1, rt~)
  assert_eq(first_line(rt).contains("left shift of negative value -1"), true)
}

///|
test "left shift base overflow" {
  let rt = fresh_rt()
  let _ = shl_int(1, 31, rt~)
  assert_eq(
    first_line(rt).contains(
      "left shift of 1 by 31 places cannot be represented in type 'int'",
    ),
    true,
  )
}

///|
test "clean shifts do not report" {
  let rt = fresh_rt()
  assert_eq(shl_int(1, 30, rt~), 1073741824)
  assert_eq(shr_int(-8, 1, rt~), -4)
  assert_eq(shr_int64(-8L, 1, rt~), -4L)
  assert_eq(shl_uint64(1UL, 63, rt~), 9223372036854775808UL)
  assert_eq(rt.error_count(), 0)
}

///|
test "unsigned shift base is its own check" {
  let rt = fresh_rt()
  let _ = shl_uint(2, 31, rt~)
  assert_eq(rt.count_of(UnsignedShiftBase), 1)
  assert_eq(rt.count_of(ShiftBase), 0)
  assert_eq(
    first_line(rt).contains(
      "left shift of 2 by 31 places cannot be represented in type 'unsigned int'",
    ),
    true,
  )
  let only_undefined = Runtime::new(Options::default(), CheckSet::undefined())
  only_undefined.set_sink(Memory([]))
  let _ = shl_uint(2, 31, rt=only_undefined)
  assert_eq(only_undefined.error_count(), 0)
}

///|
test "shift on narrow types uses their own width" {
  let rt = fresh_rt()
  let _ = shl_int16(1, 16, rt~)
  assert_eq(
    first_line(rt).contains(
      "shift exponent 16 is too large for 16-bit type 'short'",
    ),
    true,
  )
  let _ = shl_byte(1, 8, rt~)
  assert_eq(rt.error_count(), 2)
}

///|
test "right shift only checks the exponent" {
  let rt = fresh_rt()
  let _ = shr_int(-1, 31, rt~)
  assert_eq(rt.error_count(), 0)
  let _ = shr_int(-1, 32, rt~)
  assert_eq(rt.count_of(ShiftExponent), 1)
}
