///|
fn rt_with(options : Options) -> Runtime {
  let rt = Runtime::new(options, CheckSet::all())
  rt.set_sink(Memory([]))
  rt.set_on_halt(fn(_) { () })
  rt
}

///|
fn demo_loc() -> Loc {
  Loc::make("src/demo.c", 10, 5)
}

///|
fn overflow_check() -> Check {
  IntegerOverflow(
    Add,
    Signed(2147483647L),
    Signed(1L),
    TypeInfo::integer("int", 32, true),
  )
}

///|
test "default report has a header and a SUMMARY" {
  let rt = rt_with(Options::default())
  rt.report(overflow_check(), demo_loc())
  let lines = rt.captured_lines()
  assert_eq(lines.length(), 2)
  assert_eq(
    lines[0],
    "src/demo.c:10:5: runtime error: signed integer overflow: 2147483647 + 1 cannot be represented in type 'int'",
  )
  assert_eq(
    lines[1],
    "SUMMARY: UndefinedBehaviorSanitizer: signed-integer-overflow src/demo.c:10:5 in ",
  )
}

///|
test "print_summary=0 emits only the header" {
  let options = Options::default()
  options.print_summary = false
  let rt = rt_with(options)
  rt.report(overflow_check(), demo_loc())
  assert_eq(rt.captured_lines().length(), 1)
}

///|
test "report_error_type=1 prefixes the check name" {
  let options = Options::default()
  options.report_error_type = true
  let rt = rt_with(options)
  rt.report(overflow_check(), demo_loc())
  assert_eq(
    rt.captured_lines()[0].contains(
      "runtime error: [signed-integer-overflow] signed integer overflow",
    ),
    true,
  )
}

///|
test "dedup collapses repeats at the same location" {
  let rt = rt_with(Options::default())
  rt.report(overflow_check(), demo_loc())
  rt.report(overflow_check(), demo_loc())
  rt.report(overflow_check(), demo_loc())
  assert_eq(rt.error_count(), 1)
  assert_eq(rt.hits_at(SignedIntegerOverflow, demo_loc()), 3)
  assert_eq(rt.captured_lines().length(), 2)
}

///|
test "dedup=0 reports every occurrence" {
  let options = Options::default()
  options.dedup = false
  let rt = rt_with(options)
  rt.report(overflow_check(), demo_loc())
  rt.report(overflow_check(), demo_loc())
  assert_eq(rt.error_count(), 2)
  assert_eq(rt.captured_lines().length(), 4)
}

///|
test "distinct locations are not deduplicated" {
  let rt = rt_with(Options::default())
  rt.report(overflow_check(), demo_loc())
  rt.report(overflow_check(), Loc::make("src/demo.c", 11, 5))
  assert_eq(rt.error_count(), 2)
}

///|
test "halt_on_error stops after the first report" {
  let options = Options::default()
  options.halt_on_error = true
  let rt = rt_with(options)
  let codes : Array[Int32] = []
  rt.set_on_halt(fn(code) { codes.push(code) })
  rt.report(overflow_check(), demo_loc())
  assert_eq(rt.is_halted(), true)
  assert_eq(codes, [1])
  rt.report(overflow_check(), Loc::make("src/demo.c", 20, 1))
  assert_eq(rt.error_count(), 1)
}

///|
test "no_recover halts only for the listed checks" {
  let options = Options::default()
  options.no_recover = CheckSet::parse("null")
  let rt = rt_with(options)
  rt.report(overflow_check(), demo_loc())
  assert_eq(rt.is_halted(), false)
  rt.report(
    TypeMismatch(
      ReferenceBinding,
      0UL,
      TypeInfo::integer("int", 32, true),
      4,
      None,
    ),
    demo_loc(),
  )
  assert_eq(rt.is_halted(), true)
  assert_eq(rt.error_count(), 2)
}

///|
test "trap mode halts without emitting a report" {
  let options = Options::default()
  options.trap = CheckSet::parse("signed-integer-overflow")
  let rt = rt_with(options)
  let codes : Array[Int32] = []
  rt.set_on_halt(fn(code) { codes.push(code) })
  rt.report(overflow_check(), demo_loc())
  assert_eq(rt.is_halted(), true)
  assert_eq(codes, [1])
  assert_eq(rt.captured_lines().length(), 0)
  assert_eq(rt.error_count(), 0)
}

///|
test "disabled checks produce nothing" {
  let rt = Runtime::new(Options::default(), CheckSet::parse("null"))
  rt.set_sink(Memory([]))
  rt.report(overflow_check(), demo_loc())
  assert_eq(rt.error_count(), 0)
  assert_eq(rt.captured_lines().length(), 0)
}

///|
test "silence_unsigned_overflow only affects unsigned overflow" {
  let options = Options::default()
  options.silence_unsigned_overflow = true
  let rt = rt_with(options)
  let unsigned = IntegerOverflow(
    Add,
    Unsigned(4294967295UL),
    Unsigned(1UL),
    TypeInfo::integer("unsigned int", 32, false),
  )
  rt.report(unsigned, demo_loc())
  assert_eq(rt.error_count(), 0)
  rt.report(overflow_check(), demo_loc())
  assert_eq(rt.error_count(), 1)
}

///|
test "suppressions match by file substring" {
  let options = Options::default()
  options.add_suppressions("signed-integer-overflow:demo.c\n")
  let rt = rt_with(options)
  rt.report(overflow_check(), demo_loc())
  assert_eq(rt.error_count(), 0)
}

///|
test "suppressions match by function name and wildcard" {
  let options = Options::default()
  options.add_suppressions("signed-integer-overflow:legacy_*\n")
  let rt = rt_with(options)
  rt.push_frame(Frame::make("legacy_parser", demo_loc()))
  rt.report(overflow_check(), Loc::make("other.c", 1, 1))
  assert_eq(rt.error_count(), 0)
  rt.pop_frame()
  rt.report(overflow_check(), Loc::make("other.c", 2, 1))
  assert_eq(rt.error_count(), 1)
}

///|
test "suppressions ignore comments and blank lines" {
  let options = Options::default()
  options.add_suppressions("# a comment\n\nsigned-integer-overflow:demo.c\n")
  assert_eq(options.suppressions.length(), 1)
  assert_eq(options.unknown_flags.length(), 0)
}

///|
test "strip_path_components shortens the reported file" {
  let options = Options::default()
  options.strip_path_components = 1
  let rt = rt_with(options)
  rt.report(overflow_check(), Loc::make("src/demo.c", 10, 5))
  assert_eq(rt.captured_lines()[0].has_prefix("demo.c:10:5:"), true)
}

///|
test "stacktrace lists frames innermost first" {
  let options = Options::default()
  options.print_stacktrace = true
  let rt = rt_with(options)
  rt.push_frame(Frame::make("outer", Loc::make("a.c", 1, 1)))
  rt.push_frame(Frame::make("inner", Loc::make("b.c", 2, 2)))
  rt.report(overflow_check(), demo_loc())
  let lines = rt.captured_lines()
  assert_eq(lines[1], "    #0 in inner b.c:2:2")
  assert_eq(lines[2], "    #1 in outer a.c:1:1")
}

///|
test "stacktrace with no frames reports unknown" {
  let options = Options::default()
  options.print_stacktrace = true
  let rt = rt_with(options)
  rt.report(overflow_check(), demo_loc())
  assert_eq(rt.captured_lines()[1], "    #0 in <unknown> src/demo.c:10:5")
}

///|
test "downcast notes name the actual object type" {
  let rt = rt_with(Options::default())
  let base = TypeInfo::structure("Base")
  let derived = TypeInfo::structure("Derived")
  rt.report(
    TypeMismatch(DowncastPointer, 4096UL, derived, 8, Some(base)),
    demo_loc(),
  )
  let lines = rt.captured_lines()
  assert_eq(
    lines[0].contains(
      "downcast of address 0x1000 which does not point to an object of type 'Derived'",
    ),
    true,
  )
  assert_eq(lines[1], "src/demo.c:10:5: note: object is of type 'Base'")
}

///|
test "reset clears counters, dedup state and halt" {
  let options = Options::default()
  options.halt_on_error = true
  let rt = rt_with(options)
  rt.report(overflow_check(), demo_loc())
  assert_eq(rt.is_halted(), true)
  rt.reset()
  assert_eq(rt.is_halted(), false)
  assert_eq(rt.error_count(), 0)
  rt.report(overflow_check(), demo_loc())
  assert_eq(rt.error_count(), 1)
}

///|
test "custom sink receives every line" {
  let rt = Runtime::new(Options::default(), CheckSet::all())
  let seen : Array[String] = []
  rt.set_sink(Custom(fn(line) { seen.push(line) }))
  rt.report(overflow_check(), demo_loc())
  assert_eq(seen.length(), 2)
}
