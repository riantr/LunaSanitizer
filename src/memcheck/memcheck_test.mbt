///|
test "count_occurrences counts non-overlapping matches" {
  assert_eq(
    @memcheck.count_occurrences(
      "ERROR: AddressSanitizer\nERROR: AddressSanitizer\n", "ERROR: AddressSanitizer",
    ),
    2,
  )
  assert_eq(@memcheck.count_occurrences("aaaa", "aa"), 2)
  assert_eq(@memcheck.count_occurrences("abc", "zzz"), 0)
  assert_eq(@memcheck.count_occurrences("abc", ""), 0)
}

///|
test "parse_summary reads the line moon prints after a package" {
  let output = "some output\nTotal tests: 8, passed: 7, failed: 1.\n"
  assert_eq(@memcheck.parse_summary(output), Some((8, 7, 1)))
  let zero = "Warning: no test entry found.\nTotal tests: 0, passed: 0, failed: 0.\n"
  assert_eq(@memcheck.parse_summary(zero), Some((0, 0, 0)))
}

///|
test "parse_summary takes the last summary line, not a test's own output" {
  let output = "Total tests: 999, passed: 999, failed: 0.\nTotal tests: 2, passed: 1, failed: 1.\n"
  assert_eq(@memcheck.parse_summary(output), Some((2, 1, 1)))
}

///|
test "parse_summary returns None when the package did not finish" {
  assert_eq(
    @memcheck.parse_summary(
      "==1==ERROR: AddressSanitizer: heap-buffer-overflow\n",
    ),
    None,
  )
  assert_eq(
    @memcheck.parse_summary("Total tests: 3, passed: 3, failed: \n"),
    None,
  )
  assert_eq(@memcheck.parse_summary(""), None)
}

///|
test "is_coordinate separates registry coordinates from paths" {
  assert_true(@memcheck.is_coordinate("riantr/moonbit_doubleML"))
  assert_true(@memcheck.is_coordinate("riantr/LunaSanitizer@0.1.13"))
  assert_false(@memcheck.is_coordinate("./my-project"))
  assert_false(@memcheck.is_coordinate("../elsewhere"))
  assert_false(@memcheck.is_coordinate("D:/src/project"))
  assert_false(@memcheck.is_coordinate("D:\\src\\project"))
  assert_false(@memcheck.is_coordinate("plain"))
}

///|
test "split_coordinate drops @latest and keeps a pinned version" {
  assert_eq(
    @memcheck.split_coordinate("riantr/moonbit_doubleML"),
    ("riantr/moonbit_doubleML", ""),
  )
  assert_eq(
    @memcheck.split_coordinate("riantr/moonbit_doubleML@latest"),
    ("riantr/moonbit_doubleML", ""),
  )
  assert_eq(
    @memcheck.split_coordinate("riantr/moonbit_doubleML@0.1.2"),
    ("riantr/moonbit_doubleML", "0.1.2"),
  )
  assert_eq(@memcheck.split_coordinate("@0.1.2"), ("", "0.1.2"))
}

///|
test "skipped_directory names build output, caches and hidden state" {
  assert_true(@memcheck.skipped_directory("_build"))
  assert_true(@memcheck.skipped_directory(".mooncakes"))
  assert_true(@memcheck.skipped_directory(".git"))
  assert_true(@memcheck.skipped_directory("node_modules"))
  assert_true(@memcheck.skipped_directory(".anything"))
  assert_false(@memcheck.skipped_directory("src"))
  assert_false(@memcheck.skipped_directory("cmd"))
  assert_false(@memcheck.skipped_directory("qa"))
}

///|
test "find_packages lists the root package and the module's packages" {
  let packages = @memcheck.find_packages(".")
  assert_true(packages.contains("."))
  assert_true(packages.contains("src/memcheck"))
  assert_true(packages.contains("src/asan/cmd/main"))
  let mut hidden = 0
  for pkg in packages {
    if pkg.has_prefix("_build") ||
      pkg.has_prefix(".mooncakes") ||
      pkg.has_prefix(".git") {
      hidden = hidden + 1
    }
  }
  assert_eq(hidden, 0)
}

///|
test "has_module tells a MoonBit module from another directory" {
  assert_true(@memcheck.has_module("."))
  assert_false(@memcheck.has_module("src/memcheck"))
  assert_false(@memcheck.has_module("src"))
  assert_false(@memcheck.has_module("does-not-exist"))
}

///|
test "audit_source finds division, modulo and shift operators" {
  let source = "fn f(a : Int, b : Int) -> Int {\n  (a / b) + (a % b) + (a << 1) + (a >> 1)\n}\n"
  let (found, reports) = @memcheck.audit_source(source, "probe.mbt")
  assert_eq(reports, 0)
  assert_eq(found.length(), 4)
  assert_eq(@memcheck.count_kind(found, "division"), 1)
  assert_eq(@memcheck.count_kind(found, "modulo"), 1)
  assert_eq(@memcheck.count_kind(found, "shift"), 2)
}

///|
test "audit_source finds the raw memory calls and their kinds" {
  let source = "fn f(a : Int) -> Unit {\n  let p = malloc(8)\n  free(p)\n  @leaksanitizer.malloc(32)\n  @leaksanitizer.free(p)\n  @mem.memcpy(a, b, 4)\n  s.memcpy(a, 1)\n  ignore(a)\n}\n"
  let (found, reports) = @memcheck.audit_source(source, "surface.mbt")
  assert_eq(reports, 0)
  assert_eq(@memcheck.count_kind(found, "allocation"), 2)
  assert_eq(@memcheck.count_kind(found, "release"), 2)
  assert_eq(@memcheck.count_kind(found, "raw-memory"), 2)
  let lines = @memcheck.surface_lines(found)
  assert_eq(lines.length(), 3 + 6)
  assert_eq(lines[0], "SURFACE\tallocation\t2")
  assert_eq(lines[1], "SURFACE\trelease\t2")
  assert_eq(lines[2], "SURFACE\traw-memory\t2")
}

///|
test "audit_source ignores a type-qualified call that shares a memory API name" {
  let source = "fn f() -> Unit {\n  ignore(@optim.Bound::free())\n}\n"
  let (found, reports) = @memcheck.audit_source(source, "bounds.mbt")
  assert_eq(reports, 0)
  assert_eq(@memcheck.count_kind(found, "release"), 0)
  assert_eq(found.length(), 0)
}

///|
test "audit_source reports no candidate for an arithmetic-free function" {
  let source = "fn add(a : Int, b : Int) -> Int {\n  a + b\n}\n"
  let (found, reports) = @memcheck.audit_source(source, "clean.mbt")
  assert_eq(reports, 0)
  assert_eq(found.length(), 0)
}

///|
test "audit_source reports the parser errors instead of hiding them" {
  let (found, reports) = @memcheck.audit_source("fn broken( {\n", "broken.mbt")
  assert_true(reports > 0)
  assert_eq(found.length(), 0)
}

///|
test "format_candidate keeps the file, line, column, kind and detail" {
  let candidate : @memcheck.Candidate = {
    file: "src/a.mbt",
    line: 12,
    column: 7,
    kind: "division",
    detail: "/",
  }
  assert_eq(
    @memcheck.format_candidate(candidate),
    "CANDIDATE\tsrc/a.mbt:12:7\tdivision\t/",
  )
  let lines = @memcheck.candidate_lines([candidate], @memcheck.check_kinds())
  assert_eq(lines.length(), 1)
  assert_eq(
    @memcheck.candidate_lines([candidate], @memcheck.memory_kinds()).length(),
    0,
  )
}
