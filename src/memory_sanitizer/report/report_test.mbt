///|
fn stack_at(line : Int32) -> Array[@base.Frame] {
  [
    { func: "main", loc: @base.Loc::at("demo.c", line, 3), },
    { func: "__libc_start_main", loc: @base.Loc::unknown(), },
  ]
}

///|
test "uninitialized branch report with origin chain" {
  let s = @memory.Space::new()
  let p = s.malloc(8, stack_at(2))
  let d = @report.Diagnostic::uninit(Branch, stack_at(5), origin=s.origin_at(p))
  debug_inspect(
    @report.render(d, s),
    content=(
      #|"==1==ERROR: MemorySanitizer: use-of-uninitialized-value\n    #0 in main demo.c:5:3\n    #1 in __libc_start_main <unknown>\n\n  Uninitialized value was used in a conditional branch\n\n  Uninitialized value was created by a heap allocation\n    #0 in main demo.c:2:3\n    #1 in __libc_start_main <unknown>\n\nSUMMARY: MemorySanitizer: use-of-uninitialized-value demo.c:5:3 in main\n"
    ),
  )
}

///|
test "heap overflow report locates the redzone" {
  let s = @memory.Space::new()
  let p = s.malloc(16, stack_at(2))
  let addr = p + 16
  let d = @report.Diagnostic::memory(
    HeapBufferOverflow,
    addr,
    4,
    false,
    s.find(p),
    @base.region_of(addr),
    stack_at(6),
  )
  debug_inspect(
    @report.render(d, s),
    content=(
      #|"==1==ERROR: MemorySanitizer: heap-buffer-overflow on address 0x00004020\nREAD of size 4 at 0x00004020\n    #0 in main demo.c:6:3\n    #1 in __libc_start_main <unknown>\n0x00004020 is located 0 bytes after 16-byte heap region [0x00004010, 0x00004020)\n\nallocated here:\n    #0 in main demo.c:2:3\n    #1 in __libc_start_main <unknown>\n\nShadow bytes around the buggy address:\n  0x00004000: ff ff ff ff ff ff ff ff ff ff ff ff ff ff ff ff\n  0x00004010: ff ff ff ff ff ff ff ff ff ff ff ff ff ff ff ff\n=>0x00004020: ff ff ff ff ff ff ff ff ff ff ff ff ff ff ff ff\n  0x00004030: 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00\n  0x00004040: 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00\nShadow byte legend: 00 = fully initialized, ff = fully uninitialized,\nother values are bit-precise (one shadow bit per value bit).\n\nSUMMARY: MemorySanitizer: heap-buffer-overflow demo.c:6:3 in main\n"
    ),
  )
}

///|
test "use after free report shows both allocation and free sites" {
  let s = @memory.Space::new()
  let p = s.malloc(8, stack_at(2))
  s.free(p, stack_at(4))
  let d = @report.Diagnostic::memory(
    UseAfterFree,
    p,
    4,
    true,
    s.find(p),
    @base.region_of(p),
    stack_at(7),
  )
  debug_inspect(
    @report.render(d, s),
    content=(
      #|"==1==ERROR: MemorySanitizer: heap-use-after-free on address 0x00004010\nWRITE of size 4 at 0x00004010\n    #0 in main demo.c:7:3\n    #1 in __libc_start_main <unknown>\n0x00004010 is located 0 bytes inside 8-byte heap region [0x00004010, 0x00004018)\n\nallocated here:\n    #0 in main demo.c:2:3\n    #1 in __libc_start_main <unknown>\n\nfreed here:\n    #0 in main demo.c:4:3\n    #1 in __libc_start_main <unknown>\n\nShadow bytes around the buggy address:\n  0x00003ff0: 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00\n  0x00004000: ff ff ff ff ff ff ff ff ff ff ff ff ff ff ff ff\n=>0x00004010: ff ff ff ff ff ff ff ff 00 00 00 00 00 00 00 00\n  0x00004020: ff ff ff ff ff ff ff ff ff ff ff ff ff ff ff ff\n  0x00004030: 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00\nShadow byte legend: 00 = fully initialized, ff = fully uninitialized,\nother values are bit-precise (one shadow bit per value bit).\n\nSUMMARY: MemorySanitizer: heap-use-after-free demo.c:7:3 in main\n"
    ),
  )
}

///|
test "leak summary and exit code" {
  let s = @memory.Space::new()
  ignore(s.malloc(24, stack_at(2)))
  let sink = @report.Sink::new()
  assert_eq(@report.exit_code(sink, s), 1)
  debug_inspect(
    @report.render_all(sink, s),
    content=(
      #|"==1==ERROR: LeakSanitizer: detected memory leaks\n\nDirect leak of 24 byte(s) in 1 object(s)\n\n  24 byte(s) at 0x00004010 allocated here:\n    #0 in main demo.c:2:3\n    #1 in __libc_start_main <unknown>\n\nSUMMARY: MemorySanitizer: 24 byte(s) leaked in 1 allocation(s).\n"
    ),
  )
}

///|
test "clean run reports nothing and exits zero" {
  let s = @memory.Space::new()
  let p = s.calloc(1, 8, stack_at(2))
  s.free(p, stack_at(3))
  let sink = @report.Sink::new()
  assert_eq(@report.exit_code(sink, s), 0)
  assert_eq(@report.render_all(sink, s), "")
}

///|
test "sink honours halt_on_error and max_reports" {
  let opts = @base.Options::default()
  opts.halt_on_error = false
  opts.max_reports = 2
  let sink = @report.Sink::new(options=opts)
  let d = @report.Diagnostic::uninit(Branch, stack_at(1))
  assert_eq(sink.report(d), false)
  assert_eq(sink.report(d), true)
  assert_eq(sink.count(), 2)
  assert_eq(sink.report(d), true)
  assert_eq(sink.count(), 2)
  let halting = @report.Sink::new()
  assert_eq(halting.report(d), true)
}

///|
test "hex formatting pads to the requested width" {
  assert_eq(@report.hex(0x4010, 8), "00004010")
  assert_eq(@report.hex(0, 8), "00000000")
  assert_eq(@report.hex(0xFF, 2), "ff")
}
