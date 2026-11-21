///|
/// Error tag each example is expected to produce, or "" for a clean run.
fn expected_tag(name : String) -> String {
  match name {
    "uninit-stack"
    | "uninit-heap"
    | "origin-chain"
    | "uninit-printf"
    | "accumulator" => "use-of-uninitialized-value"
    "heap-overflow" => "heap-buffer-overflow"
    "use-after-free" => "heap-use-after-free"
    "double-free" => "attempting-double-free"
    "stack-overflow" => "stack-buffer-overflow"
    _ => ""
  }
}

///|
test "every embedded example produces its expected verdict" {
  let examples = @examples.all()
  assert_eq(examples.length(), 12)
  for e in examples {
    let o = @driver.run(e.source, file="\{e.name}.c")
    assert_true(o.ok)
    let tag = expected_tag(e.name)
    if tag == "" {
      assert_eq(o.count, 0)
    } else {
      assert_eq(o.count, 1)
      assert_true(o.report.contains("ERROR: MemorySanitizer: \{tag}"))
      assert_true(o.report.contains("SUMMARY: MemorySanitizer: \{tag}"))
      assert_true(o.report.contains("\{e.name}.c"))
    }
  }
}

///|
test "the clean example computes the right answer and reports nothing" {
  let e = @examples.find("clean")
  assert_true(e is Some(_))
  let o = @driver.run(e.unwrap().source, file="clean.c")
  assert_eq(o.count, 0)
  assert_eq(o.report, "")
  assert_eq(o.output, "total = 14\n")
  assert_eq(o.value, 0)
  assert_eq(o.status, 0)
}

///|
test "the leak example is reported at exit without a diagnostic" {
  let e = @examples.find("leak").unwrap()
  let o = @driver.run(e.source, file="leak.c")
  assert_eq(o.count, 0)
  assert_true(o.report.contains("LeakSanitizer: detected memory leaks"))
  assert_true(o.report.contains("Direct leak of 32 byte(s) in 1 object(s)"))
}

///|
test "the precision example keeps exactly four tainted bits" {
  let e = @examples.find("precision").unwrap()
  let o = @driver.run(e.source, file="precision.c")
  assert_eq(o.count, 0)
  assert_eq(o.output, "0 0\nshadow(partial) = 0xf\n")
}

///|
test "origin tracking can be turned off" {
  let e = @examples.find("origin-chain").unwrap()
  let opts = @base.Options::default()
  opts.track_origins = false
  let o = @driver.run(e.source, file="origin-chain.c", options=opts)
  assert_eq(o.count, 1)
  assert_true(o.report.contains("use-of-uninitialized-value"))
  assert_false(o.report.contains("created by"))
}

///|
test "halt_on_error=false keeps going and collects every report" {
  let opts = @base.Options::default()
  opts.halt_on_error = false
  let o = @driver.run(
    (
      #|int main() {
      #|  int a;
      #|  int b;
      #|  if (a) return 1;
      #|  if (b) return 2;
      #|  return 0;
      #|}
    ),
    file="multi.c",
    options=opts,
  )
  assert_eq(o.count, 2)
  assert_eq(o.status, 1)
}

///|
test "a compile error is surfaced instead of crashing" {
  let o = @driver.run("int main() { return nope; }", file="bad.c")
  assert_false(o.ok)
  assert_eq(o.status, 2)
  assert_true(o.compile_error.contains("undeclared identifier"))
  assert_true(o.compile_error.contains("bad.c"))
}

///|
test "a stack allocation origin points at the declaration" {
  let o = @driver.run(
    (
      #|int main() {
      #|  int x;
      #|  if (x) return 1;
      #|  return 0;
      #|}
    ),
    file="decl.c",
  )
  assert_eq(o.count, 1)
  assert_true(o.report.contains("created by a stack allocation"))
  assert_true(o.report.contains("#0 in main decl.c:2:7"))
  assert_false(o.report.contains("<unknown>"))
}

///|
test "a stack allocation origin blames the owning function, not the caller" {
  let o = @driver.run(
    (
      #|int f() {
      #|  int t;
      #|  return t;
      #|}
      #|int main() { return f(); }
    ),
    file="nested.c",
  )
  assert_eq(o.count, 1)
  assert_true(o.report.contains("#0 in f nested.c:2:7"))
  assert_true(o.report.contains("#1 in main nested.c:5:22"))
}

///|
test "find rejects an unknown name and names lists every example" {
  assert_true(@examples.find("does-not-exist") is None)
  let names = @examples.names()
  assert_eq(names.length(), @examples.all().length())
  assert_true(names.contains("uninit-stack"))
  assert_true(names.contains("clean"))
}
