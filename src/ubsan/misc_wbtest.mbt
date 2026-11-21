///|
test "unreachable reports the builtin wording" {
  let rt = fresh_rt()
  builtin_unreachable(rt~)
  assert_eq(rt.count_of(Unreachable), 1)
  assert_eq(
    first_line(rt).contains(
      "runtime error: execution reached a __builtin_unreachable() call",
    ),
    true,
  )
}

///|
test "missing return reports falling off the end" {
  let rt = fresh_rt()
  missing_return(rt~)
  assert_eq(rt.count_of(Return), 1)
  assert_eq(
    first_line(rt).contains(
      "runtime error: execution reached the end of a value-returning function without returning a value",
    ),
    true,
  )
}

///|
test "vla bound must be positive" {
  let rt = fresh_rt()
  assert_eq(vla_bound(0L, rt~), false)
  assert_eq(vla_bound(-5L, rt~), false)
  assert_eq(vla_bound(10L, rt~), true)
  assert_eq(rt.count_of(VlaBound), 2)
  assert_eq(
    first_line(rt).contains(
      "runtime error: variable length array bound evaluates to non-positive value 0",
    ),
    true,
  )
  assert_eq(rt.captured_lines()[2].contains("non-positive value -5"), true)
}

///|
test "builtin clz and ctz reject zero" {
  let rt = fresh_rt()
  assert_eq(builtin_clz(0U, rt~), 32)
  assert_eq(builtin_ctz(0U, rt~), 32)
  assert_eq(builtin_clzll(0UL, rt~), 64)
  assert_eq(builtin_ctzll(0UL, rt~), 64)
  assert_eq(rt.count_of(Builtin), 4)
  let lines = rt.captured_lines()
  assert_eq(
    lines[0].contains(
      "runtime error: passing zero to __builtin_clz(), which is not a valid argument",
    ),
    true,
  )
  assert_eq(lines[2].contains("passing zero to __builtin_ctz()"), true)
  assert_eq(lines[4].contains("passing zero to __builtin_clzll()"), true)
  assert_eq(lines[6].contains("passing zero to __builtin_ctzll()"), true)
}

///|
test "builtin counts are correct for non-zero operands" {
  let rt = fresh_rt()
  assert_eq(builtin_clz(1U, rt~), 31)
  assert_eq(builtin_clz(2147483648U, rt~), 0)
  assert_eq(builtin_ctz(8U, rt~), 3)
  assert_eq(builtin_ctz(1U, rt~), 0)
  assert_eq(builtin_clzll(1UL, rt~), 63)
  assert_eq(builtin_ctzll(9223372036854775808UL, rt~), 63)
  assert_eq(builtin_clzll(18446744073709551615UL, rt~), 0)
  assert_eq(rt.error_count(), 0)
}

///|
test "nonnull attribute argument and return" {
  let rt = fresh_rt()
  assert_eq(check_nonnull_arg(0UL, 1, rt~), false)
  assert_eq(check_nonnull_return(0UL, rt~), false)
  assert_eq(rt.count_of(NonnullAttribute), 1)
  assert_eq(rt.count_of(ReturnsNonnullAttribute), 1)
  assert_eq(
    first_line(rt).contains(
      "runtime error: null pointer passed as argument 1, which is declared to never be null",
    ),
    true,
  )
  assert_eq(
    rt.captured_lines()[2].contains(
      "runtime error: null pointer returned from function declared to never return null",
    ),
    true,
  )
}

///|
test "nullability argument, assignment and return" {
  let rt = fresh_rt()
  assert_eq(check_nullability_arg(0UL, 2, rt~), false)
  assert_eq(check_nullability_assign(0UL, ty_int, rt~), false)
  assert_eq(check_nullability_return(0UL, rt~), false)
  assert_eq(rt.error_count(), 3)
  let lines = rt.captured_lines()
  assert_eq(
    lines[0].contains(
      "runtime error: null passed as argument 2, which is declared to never be null",
    ),
    true,
  )
  assert_eq(
    lines[2].contains(
      "runtime error: null assigned to lvalue of type 'int', which is declared to never be null",
    ),
    true,
  )
  assert_eq(
    lines[4].contains(
      "runtime error: null returned from function declared to never return null",
    ),
    true,
  )
}

///|
test "non-null pointers pass every annotation check" {
  let rt = fresh_rt()
  assert_eq(check_nonnull_arg(4096UL, 1, rt~), true)
  assert_eq(check_nonnull_return(4096UL, rt~), true)
  assert_eq(check_nullability_arg(4096UL, 1, rt~), true)
  assert_eq(check_nullability_assign(4096UL, ty_int, rt~), true)
  assert_eq(check_nullability_return(4096UL, rt~), true)
  assert_eq(rt.error_count(), 0)
}

///|
test "nonnull attributes are in undefined, nullability is not" {
  let rt = Runtime::new(Options::default(), CheckSet::undefined())
  rt.set_sink(Memory([]))
  let _ = check_nonnull_arg(0UL, 1, rt~)
  let _ = check_nonnull_return(0UL, rt~)
  assert_eq(rt.error_count(), 2)
  let _ = check_nullability_arg(0UL, 1, rt~)
  let _ = check_nullability_assign(0UL, ty_int, rt~)
  let _ = check_nullability_return(0UL, rt~)
  assert_eq(rt.error_count(), 2)
}

///|
test "unreachable, return, vla and builtin are in the undefined group" {
  let rt = Runtime::new(Options::default(), CheckSet::undefined())
  rt.set_sink(Memory([]))
  builtin_unreachable(rt~)
  missing_return(rt~)
  let _ = vla_bound(0L, rt~)
  let _ = builtin_clz(0U, rt~)
  assert_eq(rt.error_count(), 4)
}
