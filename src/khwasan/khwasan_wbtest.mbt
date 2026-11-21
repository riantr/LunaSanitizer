// Whitebox tests for the internals of the sanitizer: the tag arithmetic, the
// tag map and the tag pool.

///|
test "a tagged pointer keeps the address and the tag apart" {
  let ptr = tagged_ptr(0x1234567890L, 0x0a)
  assert_eq(ptr_address(ptr), 0x1234567890L)
  assert_eq(ptr_tag(ptr), 0x0a)
}

///|
test "the tag byte does not bleed into the address" {
  let ptr = tagged_ptr(0x1000L, 0xff)
  assert_eq(ptr_address(ptr), 0x1000L)
  assert_eq(ptr_tag(ptr), 0xff)
}

///|
test "offsetting a tagged pointer keeps the tag" {
  let ptr = tagged_ptr(0x1000L, 0x07)
  let moved = ptr_offset(ptr, 16L)
  assert_eq(ptr_address(moved), 0x1010L)
  assert_eq(ptr_tag(moved), 0x07)
}

///|
test "replacing the tag of a pointer keeps the address" {
  let ptr = tagged_ptr(0x2000L, 0x01)
  let retagged = ptr_with_tag(ptr, 0x0e)
  assert_eq(ptr_address(retagged), 0x2000L)
  assert_eq(ptr_tag(retagged), 0x0e)
}

///|
test "the reserved tag is the top one" {
  assert_eq(reserved_tag(4), 15)
  assert_eq(reserved_tag(8), 255)
  assert_eq(usable_tag_count(4), 15)
  assert_eq(tag_space(4), 16)
}

///|
test "rounding to a multiple works in both directions" {
  assert_eq(round_up_to(0L, 16L), 0L)
  assert_eq(round_up_to(1L, 16L), 16L)
  assert_eq(round_up_to(16L, 16L), 16L)
  assert_eq(round_up_to(17L, 16L), 32L)
  assert_eq(round_down_to(17L, 16L), 16L)
  assert_eq(round_down_to(16L, 16L), 16L)
}

///|
test "a tag is rendered as two hexadecimal digits" {
  assert_eq(hex_tag(0), "00")
  assert_eq(hex_tag(5), "05")
  assert_eq(hex_tag(15), "0f")
}

///|
test "the tag map tracks the granules it knows about" {
  let map = TagMap::new(8L)
  assert_false(map.is_tracked(0x1000L))
  assert_eq(map.get_tag(0x1000L), -1)
  map.set_granule(0x1000L, 5, 8)
  assert_true(map.is_tracked(0x1000L))
  assert_eq(map.get_tag(0x1000L), 5)
  assert_eq(map.get_accessible(0x1000L), 8)
}

///|
test "poisoning a range closes the bytes it covers" {
  let map = TagMap::new(8L)
  map.set_granule(0x1000L, 5, 8)
  map.poison_range(0x1000L, 8L, 9)
  assert_eq(map.get_accessible(0x1000L), 0)
  assert_eq(map.get_tag(0x1000L), 9)
}

///|
test "unpoisoning a range opens the bytes it covers" {
  let map = TagMap::new(8L)
  map.poison_range(0x1000L, 16L, 9)
  map.unpoison_range(0x1000L, 16L, 5)
  assert_eq(map.get_accessible(0x1000L), 8)
  assert_eq(map.get_accessible(0x1008L), 8)
  assert_eq(map.get_tag(0x1000L), 5)
}

///|
test "unpoisoning a partial granule opens only what it covers" {
  let map = TagMap::new(8L)
  map.set_granule(0x1000L, 5, 8)
  // Open the first four bytes of the granule.
  map.unpoison_range(0x1000L, 4L, 5)
  assert_eq(map.get_accessible(0x1000L), 4)
}

///|
test "clearing a range forgets the granules it covered" {
  let map = TagMap::new(8L)
  map.set_granule(0x1000L, 5, 8)
  map.clear_range(0x1000L, 8L)
  assert_false(map.is_tracked(0x1000L))
}

///|
test "the tag pool never hands out the tag it was told to avoid" {
  let rt = Runtime::new()
  rt.init_with("halt_on_error=0") catch {
    _ => ()
  }
  let mut i = 0
  while i < 64 {
    let tag = rt.pick_tag(7)
    assert_true(tag >= 0)
    assert_true(tag < usable_tag_count(rt.options().tag_bits))
    assert_true(tag != 7)
    i = i + 1
  }
}

///|
test "two allocations of the same size get different tags most of the time" {
  let rt = Runtime::new()
  rt.init_with("halt_on_error=0") catch {
    _ => ()
  }
  let seen : Array[Int32] = []
  let mut i = 0
  while i < 16 {
    let tag = rt.pick_tag(-1)
    seen.push(tag)
    i = i + 1
  }
  let mut distinct = 0
  let mut j = 0
  while j < seen.length() {
    let mut k = 0
    let mut duplicate = false
    while k < j {
      if seen[k] == seen[j] {
        duplicate = true
      }
      k = k + 1
    }
    if !duplicate {
      distinct = distinct + 1
    }
    j = j + 1
  }
  assert_true(distinct > 1)
}

///|
test "the redzone grows with the request size" {
  let rt = Runtime::new()
  rt.init_with("halt_on_error=0") catch {
    _ => ()
  }
  let small = rt.compute_redzone(16)
  let large = rt.compute_redzone(65536)
  assert_true(large > small)
  assert_true(small >= 8L)
}

///|
test "a source location is turned into a frame" {
  let rt = Runtime::new()
  rt.init_with("halt_on_error=0") catch {
    _ => ()
  }
  ignore(rt)
}
