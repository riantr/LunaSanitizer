// White box tests of the internals of the sanitizer.

///|
test "the shadow stores one tag per granule" {
  let shadow = TagShadow::new()
  shadow.set(0x1000L, 5)
  assert_eq(shadow.get(0x1000L), 5)
  assert_eq(shadow.get(0x1001L), 5)
  assert_eq(shadow.get(0x100fL), 5)
  assert_eq(shadow.get(0x1010L), 0)
}

///|
test "the shadow packs two granules into one byte" {
  let shadow = TagShadow::new()
  shadow.set(0x1000L, 3)
  shadow.set(0x1010L, 12)
  assert_eq(shadow.get(0x1000L), 3)
  assert_eq(shadow.get(0x1010L), 12)
}

///|
test "the shadow clears a range" {
  let shadow = TagShadow::new()
  shadow.set_range(0x2000L, 32L, 7)
  assert_eq(shadow.get(0x2000L), 7)
  assert_eq(shadow.get(0x2010L), 7)
  shadow.clear_range(0x2000L, 32L)
  assert_eq(shadow.get(0x2000L), 0)
  assert_eq(shadow.get(0x2010L), 0)
}

///|
test "the shadow of an allocation holds its tag" {
  let rt = Runtime::new(Portable)
  let p = rt.allocate(32L) catch { _ => 0L }
  let addr = untag(p)
  assert_eq(rt.shadow().get(addr), tag_of(p))
}

///|
test "the tag of a pointer survives the round trip" {
  let p = tag_ptr(0x3000_0000_0000L, 9)
  assert_eq(tag_of(p), 9)
  assert_eq(untag(p), 0x3000_0000_0000L)
}

///|
test "the tag generator never returns zero" {
  let gen = TagGenerator::new(12345L)
  let mut i = 0
  while i < 100 {
    let tag = gen.next(4)
    assert_true(tag > 0)
    assert_true(tag <= 15)
    i = i + 1
  }
}

///|
test "the counter of the tag generator is predictable" {
  let gen = TagGenerator::new(1L)
  assert_eq(gen.next_counter(4), 1)
  assert_eq(gen.next_counter(4), 2)
}

///|
test "the retag of an alloca differs from the base tag" {
  assert_true(retag(4, 0) != retag(4, 1))
  assert_true(retag(4, 0) != 0)
}
