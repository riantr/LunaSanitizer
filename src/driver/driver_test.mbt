///|
test "parse_options reads --out in both spellings and keeps the target" {
  let first = @driver.parse_options(["luna", "./proj", "--out", "reports"])
  assert_eq(first.target, "./proj")
  assert_eq(first.out, "reports")
  assert_false(first.out_missing)
  let second = @driver.parse_options([
    "luna", "--out=reports", "--memcheck", "./proj", "--only", "src/util",
  ])
  assert_eq(second.target, "./proj")
  assert_eq(second.out, "reports")
  assert_eq(second.only, "src/util")
  assert_true(second.memcheck)
  let third = @driver.parse_options(["luna", "./proj", "--out"])
  assert_true(third.out_missing)
  let fourth = @driver.parse_options(["luna", "./proj", "--out="])
  assert_true(fourth.out_missing)
  let fifth = @driver.parse_options(["luna", "./proj", "--out", "--memcheck"])
  assert_true(fifth.out_missing)
  assert_eq(fifth.out, "")
  assert_false(fifth.memcheck)
  let sixth = @driver.parse_options(["luna", "./proj", "--out", ""])
  assert_true(sixth.out_missing)
}

///|
test "usage documents --out and the result file name" {
  let text = @driver.usage()
  assert_true(text.contains("--out <dir>"))
  assert_true(text.contains("LunaSanitizer-<version>_<mode>_<target>.txt"))
}
