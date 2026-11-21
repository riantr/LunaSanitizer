///|
fn kind_of(check : @memory.AccessCheck) -> @base.ErrorKind? {
  match check {
    Ok => None
    Violation(k, _, _) => Some(k)
  }
}

///|
fn no_stack() -> Array[@base.Frame] {
  [{ func: "main", loc: @base.Loc::at("t.c", 1, 1), }]
}

///|
test "malloc is uninitialized, calloc is zeroed" {
  let s = @memory.Space::new()
  let a = s.malloc(8, no_stack())
  assert_true(a != 0)
  assert_eq(s.load(a, 8).shadow, 0xFFFFFFFFFFFFFFFF)
  let b = s.calloc(2, 4, no_stack())
  assert_eq(s.load(b, 8).shadow, 0)
  assert_eq(s.load(b, 8).bits, 0)
}

///|
test "stores clear shadow only for the bytes they cover" {
  let s = @memory.Space::new()
  let a = s.malloc(8, no_stack())
  s.store(a, @shadow.Val::defined(0x41, 8))
  let v = s.load(a, 8)
  assert_eq(v.bits, 0x41)
  assert_eq(v.shadow, 0xFFFFFFFFFFFFFF00)
  // A partial write leaves the untouched bytes tainted.
  s.store(a + 1, @shadow.Val::defined(0x42, 8))
  assert_eq(s.load(a + 1, 2).shadow, 0xFF00)
}

///|
test "little-endian load and store round trip" {
  let s = @memory.Space::new()
  let a = s.calloc(1, 8, no_stack())
  s.store(a, @shadow.Val::defined(0x1122334455667788, 64))
  assert_eq(s.data_byte(a), 0x88)
  assert_eq(s.data_byte(a + 7), 0x11)
  assert_eq(s.load(a, 8).bits, 0x1122334455667788)
  assert_eq(s.load(a + 4, 4).bits, 0x11223344)
}

///|
test "heap redzones catch overflow and underflow" {
  let s = @memory.Space::new()
  let a = s.malloc(16, no_stack())
  assert_true(s.check(a, 16).is_ok())
  assert_eq(
    kind_of(s.check(a + 16, 1)),
    Some(@base.ErrorKind::HeapBufferOverflow),
  )
  assert_eq(
    kind_of(s.check(a - 1, 1)),
    Some(@base.ErrorKind::HeapBufferUnderflow),
  )
  // A range starting inside the object but running past it is still caught.
  assert_eq(
    kind_of(s.check(a + 12, 8)),
    Some(@base.ErrorKind::HeapBufferOverflow),
  )
}

///|
test "use after free and double free" {
  let s = @memory.Space::new()
  let a = s.malloc(8, no_stack())
  s.free(a, no_stack())
  assert_eq(kind_of(s.check(a, 4)), Some(@base.ErrorKind::UseAfterFree))
  assert_true(s.validate_free(a) is DoubleFree(_))
}

///|
test "freeing a non-heap or interior pointer is rejected" {
  let s = @memory.Space::new()
  let a = s.malloc(16, no_stack())
  assert_true(s.validate_free(a + 4) is NotMalloced(_))
  let g = s.global_slot(4, "g", no_stack())
  assert_true(s.validate_free(g) is NotMalloced(_))
  let st = s.stack_slot(4, "x", no_stack())
  assert_true(s.validate_free(st) is NotMalloced(_))
  assert_true(s.validate_free(0) is NotMalloced(_))
}

///|
test "null and wild addresses" {
  let s = @memory.Space::new()
  assert_eq(kind_of(s.check(0, 4)), Some(@base.ErrorKind::NullDereference))
  assert_eq(kind_of(s.check(0x80, 1)), Some(@base.ErrorKind::NullDereference))
  assert_eq(
    kind_of(s.check(@base.SPACE_SIZE + 100, 4)),
    Some(@base.ErrorKind::WildAccess),
  )
}

///|
test "stack slots are uninitialized and detect use after return" {
  let s = @memory.Space::new()
  let x = s.stack_slot(4, "x", no_stack())
  assert_eq(s.load(x, 4).shadow, 0xFFFFFFFF)
  assert_eq(
    kind_of(s.check(x + 4, 1)),
    Some(@base.ErrorKind::StackBufferOverflow),
  )
  s.release_stack(x)
  assert_eq(kind_of(s.check(x, 4)), Some(@base.ErrorKind::StackUseAfterReturn))
}

///|
test "globals are zero initialized" {
  let s = @memory.Space::new()
  let g = s.global_slot(8, "counter", no_stack())
  assert_eq(s.load(g, 8).shadow, 0)
  assert_eq(s.load(g, 8).bits, 0)
  assert_eq(
    kind_of(s.check(g + 8, 1)),
    Some(@base.ErrorKind::GlobalBufferOverflow),
  )
}

///|
test "memcpy carries shadow, memset clears it" {
  let s = @memory.Space::new()
  let src = s.malloc(8, no_stack())
  let dst = s.malloc(8, no_stack())
  s.store(src, @shadow.Val::defined(0xFF, 8))
  s.move_bytes(dst, src, 8)
  assert_eq(s.load(dst, 8).shadow, 0xFFFFFFFFFFFFFF00)
  s.set_bytes(dst, 0, 8)
  assert_eq(s.load(dst, 8).shadow, 0)
}

///|
test "memmove handles overlap" {
  let s = @memory.Space::new()
  let a = s.calloc(1, 8, no_stack())
  s.store(a, @shadow.Val::defined(0x0102030405060708, 64))
  s.move_bytes(a + 1, a, 7)
  assert_eq(s.load(a, 8).bits, 0x0203040506070808)
}

///|
test "realloc keeps the initialization state of surviving bytes" {
  let s = @memory.Space::new()
  let a = s.malloc(4, no_stack())
  s.store(a, @shadow.Val::defined(0x11223344, 32))
  let b = s.realloc(a, 8, no_stack())
  assert_true(b != 0)
  assert_eq(s.load(b, 4).bits, 0x11223344)
  assert_eq(s.load(b, 4).shadow, 0)
  assert_eq(s.load(b + 4, 4).shadow, 0xFFFFFFFF)
  assert_eq(kind_of(s.check(a, 4)), Some(@base.ErrorKind::UseAfterFree))
}

///|
test "memcmp and strlen propagate taint" {
  let s = @memory.Space::new()
  let a = s.calloc(1, 8, no_stack())
  let b = s.calloc(1, 8, no_stack())
  s.write_bytes(a, b"abc")
  s.write_bytes(b, b"abd")
  // The deciding byte pair is fully known.
  assert_eq(s.compare_bytes(a, b, 4).shadow, 0)
  // Taint the byte that decides the ordering, not one after it.
  s.poison(b + 2, 1, 0xFF)
  assert_eq(s.compare_bytes(a, b, 4).shadow, 0xFFFFFFFF)
  assert_eq(s.str_len(a).bits, 3)
  assert_eq(s.str_len(a).shadow, 0)
  s.poison(a + 1, 1, 0xFF)
  assert_eq(s.str_len(a).shadow, 0xFFFFFFFFFFFFFFFF)
}

///|
test "leaks reports live heap blocks only" {
  let s = @memory.Space::new()
  let a = s.malloc(8, no_stack())
  ignore(s.malloc(16, no_stack()))
  ignore(s.stack_slot(4, "x", no_stack()))
  s.free(a, no_stack())
  let ls = s.leaks()
  assert_eq(ls.length(), 1)
  assert_eq(ls[0].size, 16)
}

///|
test "origin chain links a store back to its allocation" {
  let s = @memory.Space::new()
  let a = s.malloc(8, no_stack())
  let alloc_origin = s.origin_at(a)
  assert_true(alloc_origin != @base.NO_ORIGIN)
  let store_origin = s.new_origin(UninitStore, no_stack(), prev=alloc_origin)
  let b = s.malloc(8, no_stack())
  s.set_origin(b, 8, store_origin)
  let chain = s.origin_chain(s.origin_at(b))
  assert_eq(chain.length(), 2)
  assert_true(chain[0].kind is UninitStore)
  assert_true(chain[1].kind is HeapAllocation)
}

///|
test "origin tracking can be disabled" {
  let opts = @base.Options::default()
  opts.track_origins = false
  let s = @memory.Space::new(options=opts)
  let a = s.malloc(8, no_stack())
  assert_eq(s.origin_at(a), @base.NO_ORIGIN)
  assert_eq(s.new_origin(HeapAllocation, no_stack()), @base.NO_ORIGIN)
}

///|
test "quarantine eventually recycles address space" {
  let opts = @base.Options::default()
  opts.quarantine_size = 256
  let s = @memory.Space::new(options=opts)
  for _ in 0..<40 {
    let a = s.malloc(32, no_stack())
    assert_true(a != 0)
    s.free(a, no_stack())
  }
  // Reuse keeps the arena from exhausting even after many allocations.
  assert_true(s.bytes_allocated() == 40 * 32)
  assert_eq(s.leaks().length(), 0)
}
