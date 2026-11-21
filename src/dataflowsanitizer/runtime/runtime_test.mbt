///|
test "a marked value carries its taint" {
  let value = @runtime.mark("hello", @runtime.SOURCE_STDIN)
  assert_eq(value, "hello")
  assert_true(@runtime.is_tainted("hello"))
  assert_eq(@runtime.taint_of("hello"), [@runtime.SOURCE_STDIN])
}

///|
test "an unmarked value carries no taint" {
  assert_false(@runtime.is_tainted("clean"))
  assert_eq(@runtime.taint_of("clean"), [])
}

///|
test "the taint can be propagated to another value" {
  ignore(@runtime.mark("source", @runtime.SOURCE_HTTP))
  let derived = @runtime.propagate("source", "derived")
  assert_eq(derived, "derived")
  assert_true(@runtime.is_tainted("derived"))
  assert_eq(@runtime.taint_of("derived"), [@runtime.SOURCE_HTTP])
}

///|
test "the taint can be sanitized" {
  ignore(@runtime.mark("dirty", @runtime.SOURCE_ENV))
  let clean = @runtime.sanitize("dirty", [@runtime.SOURCE_ENV])
  assert_eq(clean, "dirty")
  assert_false(@runtime.is_tainted("dirty"))
}

///|
test "a tainted value is reported at a sink" {
  @runtime.clear_violations()
  ignore(@runtime.mark("payload", @runtime.SOURCE_STDIN))
  assert_true(@runtime.check_sink("command", "payload"))
  assert_false(@runtime.check_sink("command", "harmless"))
  let recorded = @runtime.recorded_violations()
  assert_eq(recorded.length(), 1)
  assert_eq(recorded[0].sink, "command")
  assert_eq(recorded[0].labels, [@runtime.SOURCE_STDIN])
  @runtime.clear_violations()
}

///|
test "an explicit tainted value keeps its labels" {
  let tainted = @runtime.Tainted::source("value", @runtime.SOURCE_HTTP)
  assert_true(tainted.is_tainted())
  assert_eq(tainted.value(), "value")
  assert_eq(tainted.labels(), [@runtime.SOURCE_HTTP])
}

///|
test "the taint of two values is merged" {
  let first = @runtime.Tainted::source("a", @runtime.SOURCE_STDIN)
  let second = @runtime.Tainted::source("b", @runtime.SOURCE_ENV)
  let merged = @runtime.Tainted::union(first, second)
  assert_eq(merged.labels().length(), 2)
}

///|
test "a sanitizer removes the labels it is given" {
  let tainted = @runtime.Tainted::source("value", @runtime.SOURCE_HTTP)
  let clean = tainted.sanitize([@runtime.SOURCE_HTTP])
  assert_false(clean.is_tainted())
}

///|
test "mapping a value keeps its taint" {
  let tainted = @runtime.Tainted::source("value", @runtime.SOURCE_CLI)
  let mapped = tainted.map(fn(v) { v.length() })
  assert_eq(mapped.value(), 5)
  assert_true(mapped.is_tainted())
}
