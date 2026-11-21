///|
fn opts(spec : String) -> Options {
  Options::parse(spec)
}

///|
test "default options match compiler-rt defaults" {
  let o = Options::default()
  assert_eq(o.halt_on_error, false)
  assert_eq(o.print_stacktrace, false)
  assert_eq(o.print_summary, true)
  assert_eq(o.report_error_type, false)
  assert_eq(o.silence_unsigned_overflow, false)
  assert_eq(o.symbolize, true)
  assert_eq(o.dedup, true)
  assert_eq(o.log_path, None)
  assert_eq(o.suppressions_path, None)
  assert_eq(o.strip_path_components, 0)
  assert_eq(o.suppressions.length(), 0)
  assert_eq(o.no_recover.enabled_kinds().length(), 0)
  assert_eq(o.trap.enabled_kinds().length(), 0)
  assert_eq(o.ignore_overflow_patterns.length(), 0)
  assert_eq(o.unknown_flags.length(), 0)
}

///|
test "an empty specification is the default" {
  for spec in ["", ":", "::  :"] {
    let o = opts(spec)
    assert_eq(o.print_summary, true)
    assert_eq(o.dedup, true)
    assert_eq(o.halt_on_error, false)
    assert_eq(o.log_path, None)
    assert_eq(o.unknown_flags.length(), 0)
  }
}

///|
test "truthy boolean spellings" {
  for text in ["1", "true", "yes", "on", "TRUE", "Yes", "On"] {
    let o = opts("halt_on_error=" + text)
    assert_eq(o.halt_on_error, true)
  }
}

///|
test "everything else is falsy" {
  for text in ["0", "false", "no", "off", "", "maybe", "2"] {
    let o = opts("halt_on_error=" + text)
    assert_eq(o.halt_on_error, false)
  }
}

///|
test "every boolean flag is recognised" {
  let o = opts(
    "halt_on_error=1:print_stacktrace=1:print_summary=0:report_error_type=1:" +
    "silence_unsigned_overflow=1:symbolize=0:dedup=0",
  )
  assert_eq(o.halt_on_error, true)
  assert_eq(o.print_stacktrace, true)
  assert_eq(o.print_summary, false)
  assert_eq(o.report_error_type, true)
  assert_eq(o.silence_unsigned_overflow, true)
  assert_eq(o.symbolize, false)
  assert_eq(o.dedup, false)
  assert_eq(o.unknown_flags.length(), 0)
}

///|
test "colon separators, whitespace and empty tokens" {
  let o = opts(" : halt_on_error = 1 :: dedup=0 : ")
  assert_eq(o.halt_on_error, true)
  assert_eq(o.dedup, false)
  assert_eq(o.unknown_flags.length(), 0)
}

///|
test "a bare key means an empty value" {
  let o = opts("halt_on_error:log_path")
  assert_eq(o.halt_on_error, false)
  assert_eq(o.log_path, None)
}

///|
test "log_path and suppressions are optional strings" {
  let o = opts("log_path=ubsan.log:suppressions=demo.supp")
  assert_eq(o.log_path, Some("ubsan.log"))
  assert_eq(o.suppressions_path, Some("demo.supp"))
  let empty = opts("log_path=:suppressions=")
  assert_eq(empty.log_path, None)
  assert_eq(empty.suppressions_path, None)
}

///|
test "strip_path_components accepts negatives and rejects junk" {
  assert_eq(opts("strip_path_components=2").strip_path_components, 2)
  assert_eq(opts("strip_path_components=-2").strip_path_components, -2)
  assert_eq(opts("strip_path_components=0").strip_path_components, 0)
  assert_eq(opts("strip_path_components=").strip_path_components, 0)
  assert_eq(opts("strip_path_components=abc").strip_path_components, 0)
  assert_eq(opts("strip_path_components=1x").strip_path_components, 0)
  assert_eq(opts("strip_path_components=-").strip_path_components, 0)
}

///|
test "ignore_overflow_pattern takes a comma separated idiom list" {
  let o = opts(
    "ignore_overflow_pattern=add-overflow, sub-overflow ,,negate-overflow",
  )
  assert_eq(o.ignore_overflow_patterns.length(), 3)
  assert_eq(o.ignore_overflow_patterns[0], "add-overflow")
  assert_eq(o.ignore_overflow_patterns[1], "sub-overflow")
  assert_eq(o.ignore_overflow_patterns[2], "negate-overflow")
  assert_eq(
    opts("ignore_overflow_pattern=").ignore_overflow_patterns.length(),
    0,
  )
  assert_eq(
    opts("ignore_overflow_pattern=,,,").ignore_overflow_patterns.length(),
    0,
  )
}

///|
test "a later mention replaces an earlier one" {
  let o = opts("halt_on_error=1:halt_on_error=0:dedup=0:dedup=1")
  assert_eq(o.halt_on_error, false)
  assert_eq(o.dedup, true)
  let p = opts("ignore_overflow_pattern=a:ignore_overflow_pattern=b,c")
  assert_eq(p.ignore_overflow_patterns.length(), 2)
  assert_eq(p.ignore_overflow_patterns[0], "b")
}

///|
test "unknown flags are collected in order, not rejected" {
  let o = opts("halt_on_error=1:verbosity=2:foo:bar=3")
  assert_eq(o.halt_on_error, true)
  assert_eq(o.unknown_flags.length(), 3)
  assert_eq(o.unknown_flags[0], "verbosity")
  assert_eq(o.unknown_flags[1], "foo")
  assert_eq(o.unknown_flags[2], "bar")
}

///|
test "parse leaves the compile-time check sets empty" {
  let o = opts("halt_on_error=1")
  assert_eq(o.no_recover.contains(SignedIntegerOverflow), false)
  assert_eq(o.trap.contains(SignedIntegerOverflow), false)
  o.no_recover.enable(SignedIntegerOverflow)
  o.trap.enable(Null)
  assert_eq(o.no_recover.contains(SignedIntegerOverflow), true)
  assert_eq(o.trap.contains(Null), true)
}

///|
test "suppression files skip comments and blank lines" {
  let o = Options::default()
  o.add_suppressions(
    "# a comment\n\n  \nsigned-integer-overflow:src/demo.c\nnull:*\n",
  )
  assert_eq(o.suppressions.length(), 2)
  assert_eq(o.suppressions[0].check, "signed-integer-overflow")
  assert_eq(o.suppressions[0].pattern, "src/demo.c")
  assert_eq(o.suppressions[1].check, "null")
  assert_eq(o.suppressions[1].pattern, "*")
  assert_eq(o.unknown_flags.length(), 0)
}

///|
test "malformed suppression lines are reported as unknown flags" {
  let o = Options::default()
  o.add_suppressions("no-colon-here\nnull:*\n")
  assert_eq(o.suppressions.length(), 1)
  assert_eq(o.unknown_flags.length(), 1)
  assert_eq(o.unknown_flags[0], "no-colon-here")
}

///|
test "suppressions are trimmed and accumulate across calls" {
  let o = Options::default()
  o.add_suppressions(" null : demo_* \n")
  o.add_suppressions("vptr:other.c\n")
  assert_eq(o.suppressions.length(), 2)
  assert_eq(o.suppressions[0].check, "null")
  assert_eq(o.suppressions[0].pattern, "demo_*")
}

///|
test "is_suppressed matches the check name and the file" {
  let o = Options::default()
  o.add_suppressions("signed-integer-overflow:src/demo.c\n")
  let loc = Loc::make("src/demo.c", 3, 5)
  assert_eq(o.is_suppressed(SignedIntegerOverflow, loc, "f"), true)
  assert_eq(o.is_suppressed(UnsignedIntegerOverflow, loc, "f"), false)
  assert_eq(
    o.is_suppressed(SignedIntegerOverflow, Loc::make("src/other.c", 3, 5), "f"),
    false,
  )
}

///|
test "is_suppressed also matches the function name" {
  let o = Options::default()
  o.add_suppressions("null:demo_*\n")
  let loc = Loc::make("elsewhere.c", 1, 1)
  assert_eq(o.is_suppressed(Null, loc, "demo_null"), true)
  assert_eq(o.is_suppressed(Null, loc, "other"), false)
}

///|
test "a star pattern suppresses everywhere" {
  let o = Options::default()
  o.add_suppressions("null:*\n")
  assert_eq(o.is_suppressed(Null, Loc::make("a/b.c", 9, 9), "anything"), true)
}

///|
test "glob_match without a star is a substring test" {
  assert_eq(glob_match("demo.c", "src/demo.c"), true)
  assert_eq(glob_match("demo.c", "src/demos.cc"), false)
  assert_eq(glob_match("", "anything"), true)
}

///|
test "glob_match anchors the first and last segments" {
  assert_eq(glob_match("src/*.c", "src/demo.c"), true)
  assert_eq(glob_match("src/*.c", "lib/demo.c"), false)
  assert_eq(glob_match("src/*.c", "src/demo.cc"), false)
  assert_eq(glob_match("demo_*", "demo_null"), true)
  assert_eq(glob_match("demo_*", "not_demo_null"), false)
  assert_eq(glob_match("*_test", "arith_test"), true)
  assert_eq(glob_match("*_test", "arith_test_extra"), false)
}

///|
test "glob_match handles interior and repeated stars" {
  assert_eq(glob_match("a*b*c", "axxbyyc"), true)
  assert_eq(glob_match("a*b*c", "axxc"), false)
  assert_eq(glob_match("*foo*", "xxfooyy"), true)
  assert_eq(glob_match("*foo*", "xxbar"), false)
  assert_eq(glob_match("*", ""), true)
  assert_eq(glob_match("src*", "src/demo.c"), true)
  assert_eq(glob_match("a*b", "ab"), true)
}
