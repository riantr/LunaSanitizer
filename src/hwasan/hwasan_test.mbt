// Blackbox tests for the public `__hwasan_*` interface.
//
// These exercise the same properties compiler-rt's own tests check: a pointer
// may only reach the memory whose tag it carries, freeing an object makes
// stale pointers fail, and a foreign pointer fails as well.

///|
/// Reset the process-wide runtime and apply `opts`.
fn new_rt(opts : String) -> @hwasan.Runtime {
  let rt = @hwasan.runtime()
  rt.reset()
  let text = if opts == "" {
    "halt_on_error=0"
  } else {
    "halt_on_error=0:\{opts}"
  }
  rt.init_with(text) catch {
    _ => ()
  }
  rt
}

///|
fn last_report(rt : @hwasan.Runtime) -> @hwasan.ErrorReport {
  let reports = rt.reports()
  if reports.length() == 0 {
    panic()
  }
  reports[reports.length() - 1]
}

///|
fn alloc(rt : @hwasan.Runtime, size : Int64) -> Int64 {
  rt.allocate(size) catch {
    _ => panic()
  }
}

///|
test "a tagged pointer can reach the memory it was allocated for" {
  let rt = new_rt("")
  let p = alloc(rt, 64L)
  @hwasan.__hwasan_store8(p, 0x1122334455667788L) catch {
    _ => panic()
  }
  let v = @hwasan.__hwasan_load8(p) catch { _ => panic() }
  assert_eq(v, 0x1122334455667788L)
  assert_eq(rt.reports().length(), 0)
}

///|
test "the allocation carries a non-zero tag" {
  let rt = new_rt("")
  let p = alloc(rt, 64L)
  assert_true(@hwasan.tag_of_pointer(p) != 0)
}

///|
test "a pointer whose tag was changed cannot reach the memory" {
  let rt = new_rt("")
  let p = alloc(rt, 64L)
  let forged = @hwasan.__hwasan_tag_pointer(
    p,
    (@hwasan.tag_of_pointer(p) + 1).to_int(),
  )
  @hwasan.__hwasan_store8(forged, 1L) catch {
    _ => ()
  }
  assert_eq(rt.reports().length(), 1)
  assert_eq(last_report(rt).kind.name(), "tag-mismatch")
}

///|
test "a stale pointer into freed memory is detected" {
  let rt = new_rt("")
  let p = alloc(rt, 64L)
  rt.free(p) catch {
    _ => panic()
  }
  // The memory was re-tagged on free, so the stale pointer no longer matches.
  ignore(@hwasan.__hwasan_load8(p) catch { _ => 0L })
  assert_eq(rt.reports().length(), 1)
  assert_eq(last_report(rt).kind.name(), "tag-mismatch")
}

///|
test "freeing a pointer with a wrong tag is reported as an invalid free" {
  let rt = new_rt("")
  let p = alloc(rt, 64L)
  let forged = @hwasan.__hwasan_tag_pointer(
    p,
    (@hwasan.tag_of_pointer(p) + 7).to_int(),
  )
  rt.free(forged) catch {
    _ => ()
  }
  assert_eq(rt.reports().length(), 1)
  assert_eq(last_report(rt).kind.name(), "invalid-free")
}

///|
test "freeing twice is reported" {
  let rt = new_rt("")
  let p = alloc(rt, 64L)
  rt.free(p) catch {
    _ => panic()
  }
  rt.free(p) catch {
    _ => ()
  }
  assert_eq(rt.reports().length(), 1)
  assert_eq(last_report(rt).kind.name(), "invalid-free")
}

///|
test "the pointer tag equals the shadow tag of a fresh allocation" {
  let rt = new_rt("")
  let p = alloc(rt, 64L)
  assert_eq(
    @hwasan.memory_tag_of(@hwasan.address_of(p)),
    @hwasan.tag_of_pointer(p),
  )
}

///|
test "an access past the end of an allocation is detected" {
  let rt = new_rt("")
  let p = alloc(rt, 64L)
  // 64 bytes are exactly four granules, so the byte right after the object
  // belongs to whatever comes next and carries a different tag.
  let past = p + 64L
  @hwasan.__hwasan_store1(past, 1) catch {
    _ => ()
  }
  assert_eq(rt.reports().length(), 1)
  assert_eq(last_report(rt).kind.name(), "tag-mismatch")
}

///|
test "a small allocation uses the short-granule encoding" {
  let rt = new_rt("")
  let p = alloc(rt, 4L)
  // A four-byte object lives in the first granule; the shadow holds the size of
  // the short granule and the tag lives in the last byte of the granule.
  @hwasan.__hwasan_store4(p, 0x01020304) catch {
    _ => panic()
  }
  assert_eq(rt.reports().length(), 0)
  let v = @hwasan.__hwasan_load4(p) catch { _ => panic() }
  assert_eq(v, 0x01020304)
}

///|
test "the report names both the pointer tag and the memory tag" {
  let rt = new_rt("")
  let p = alloc(rt, 64L)
  let forged = @hwasan.__hwasan_tag_pointer(
    p,
    (@hwasan.tag_of_pointer(p) + 1).to_int(),
  )
  @hwasan.__hwasan_store8(forged, 1L) catch {
    _ => ()
  }
  let report = last_report(rt)
  assert_eq(report.ptr_tag, @hwasan.tag_of_pointer(forged))
  assert_true(report.mem_tag != report.ptr_tag)
}

///|
test "the report text follows compiler-rt's layout" {
  let rt = new_rt("")
  let p = alloc(rt, 64L)
  let forged = @hwasan.__hwasan_tag_pointer(
    p,
    (@hwasan.tag_of_pointer(p) + 1).to_int(),
  )
  @hwasan.__hwasan_store8(forged, 1L) catch {
    _ => ()
  }
  let text = last_report(rt).text
  assert_true(text.contains("HWAddressSanitizer: tag-mismatch"))
  assert_true(text.contains("tags:"))
  assert_true(text.contains("(ptr/mem)"))
  assert_true(text.contains("Memory tags around the buggy address"))
  assert_true(text.contains("Tags for short granules around the buggy address"))
}

///|
test "the report describes the allocation site" {
  let rt = new_rt("")
  rt.push_frame("test.mbt", 42, "test_fn")
  let p = alloc(rt, 64L)
  rt.pop_frame()
  let forged = @hwasan.__hwasan_tag_pointer(
    p,
    (@hwasan.tag_of_pointer(p) + 1).to_int(),
  )
  @hwasan.__hwasan_store8(forged, 1L) catch {
    _ => ()
  }
  let report = last_report(rt)
  assert_true(report.alloc_stack is Some(_))
}

///|
test "check_mem_access reports a mismatch without performing the access" {
  let rt = new_rt("")
  let p = alloc(rt, 64L)
  let forged = @hwasan.__hwasan_tag_pointer(
    p,
    (@hwasan.tag_of_pointer(p) + 1).to_int(),
  )
  @hwasan.__hwasan_check_mem_access(forged, 8L, false) catch {
    _ => ()
  }
  assert_eq(rt.reports().length(), 1)
}

///|
test "the tag of a freed allocation differs from the one it had" {
  let rt = new_rt("")
  let p = alloc(rt, 64L)
  let before = @hwasan.memory_tag_of(@hwasan.address_of(p))
  rt.free(p) catch {
    _ => panic()
  }
  let after = @hwasan.memory_tag_of(@hwasan.address_of(p))
  assert_true(before != after)
}

///|
test "two allocations of the same size get different tags" {
  let rt = new_rt("")
  let a = alloc(rt, 64L)
  let b = alloc(rt, 64L)
  assert_true(@hwasan.tag_of_pointer(a) != @hwasan.tag_of_pointer(b))
}

///|
test "the allocator hands out granule-aligned memory" {
  let rt = new_rt("")
  let p = alloc(rt, 40L)
  assert_eq(@hwasan.address_of(p) % 16L, 0L)
}

///|
test "test_shadow reports the first inaccessible byte" {
  let rt = new_rt("")
  let p = alloc(rt, 64L)
  let forged = @hwasan.__hwasan_tag_pointer(
    p,
    (@hwasan.tag_of_pointer(p) + 1).to_int(),
  )
  assert_eq(@hwasan.__hwasan_test_shadow(forged, 8L), 0L)
  assert_eq(@hwasan.__hwasan_test_shadow(p, 8L), -1L)
}

///|
test "tagging a region lets a matching pointer reach it" {
  let rt = new_rt("")
  let p = alloc(rt, 64L)
  let tag = @hwasan.__hwasan_generate_tag()
  @hwasan.__hwasan_tag_memory(p, tag, 64L)
  let retagged = @hwasan.__hwasan_tag_pointer(p, tag)
  @hwasan.__hwasan_store8(retagged, 1L) catch {
    _ => panic()
  }
  assert_eq(rt.reports().length(), 0)
}

///|
test "untagging a region makes pointers into it fail" {
  let rt = new_rt("")
  let p = alloc(rt, 64L)
  @hwasan.__hwasan_untag_memory(p, 64L)
  @hwasan.__hwasan_store8(p, 1L) catch {
    _ => ()
  }
  assert_eq(rt.reports().length(), 1)
}

///|
test "options are parsed and unknown flags are rejected" {
  let opts = @hwasan.Options::parse("halt_on_error=0:random_tags=0:tag_bits=4") catch {
    _ => panic()
  }
  assert_false(opts.halt_on_error)
  assert_false(opts.random_tags)
  assert_eq(opts.tag_bits, 4)
}

///|
test "an unknown option is an error" {
  let mut rejected = false
  ignore(
    @hwasan.Options::parse("not_a_real_flag=1") catch {
      _ => {
        rejected = true
        @hwasan.Options::default()
      }
    },
  )
  assert_true(rejected)
}

///|
test "the interface version helpers behave" {
  assert_eq(
    @hwasan.__hwasan_get_tag_from_pointer(
      @hwasan.__hwasan_tag_pointer(0x1234L, 0x5a),
    ),
    0x5a,
  )
}

///|
test "a small allocation can be freed" {
  let rt = new_rt("")
  let p = alloc(rt, 4L)
  rt.free(p) catch {
    _ => panic()
  }
  assert_eq(rt.reports().length(), 0)
}

///|
test "an allocation whose size is not a multiple of the granule can be freed" {
  let rt = new_rt("")
  let p = alloc(rt, 20L)
  rt.free(p) catch {
    _ => panic()
  }
  assert_eq(rt.reports().length(), 0)
}

///|
test "a write into the last granule of an object is detected at free time" {
  let rt = new_rt("")
  let p = alloc(rt, 20L)
  // The tail magic sits in the padding behind the object, where only an
  // uninstrumented write can reach it.
  rt.memory().write8(@hwasan.address_of(p) + 20L, 0x41)
  assert_eq(rt.reports().length(), 0)
  rt.free(p) catch {
    _ => ()
  }
  assert_eq(rt.reports().length(), 1)
  assert_eq(last_report(rt).kind.name(), "allocation-tail-overwritten")
}

///|
test "an instrumented write into the tail of an object is rejected" {
  let rt = new_rt("")
  let p = alloc(rt, 20L)
  // The shadow byte of the last granule holds the number of valid bytes, so
  // the tag check already rejects a write past the end of the object.
  @hwasan.__hwasan_store1(p + 20L, 1) catch {
    _ => ()
  }
  assert_eq(rt.reports().length(), 1)
  assert_eq(last_report(rt).kind.name(), "tag-mismatch")
}

///|
test "with tag_in_malloc off the memory is untagged" {
  let rt = new_rt("tag_in_malloc=0")
  let p = alloc(rt, 64L)
  assert_eq(@hwasan.tag_of_pointer(p), 0)
  assert_eq(rt.reports().length(), 0)
}

///|
test "with tag_in_free off the memory keeps its tag" {
  let rt = new_rt("tag_in_free=0")
  let p = alloc(rt, 64L)
  let tag = @hwasan.memory_tag_of(@hwasan.address_of(p))
  rt.free(p) catch {
    _ => panic()
  }
  assert_eq(@hwasan.memory_tag_of(@hwasan.address_of(p)), tag)
}

///|
test "disabling the allocator tagging stops the tags" {
  let rt = new_rt("disable_allocator_tagging=1")
  let p = alloc(rt, 64L)
  assert_eq(@hwasan.tag_of_pointer(p), 0)
}

///|
test "the allocation bisection narrows the tagged allocations" {
  // The default range keeps every allocation tagged.
  let rt = new_rt("")
  let p = alloc(rt, 64L)
  assert_true(@hwasan.tag_of_pointer(p) != 0)
}

///|
test "a narrow bisection range leaves an allocation untagged" {
  // Only the allocations whose stack hash falls into the range keep their
  // tag, so a range of a single value almost never matches.
  let rt = new_rt("malloc_bisect_left=1:malloc_bisect_right=1")
  let p = alloc(rt, 64L)
  assert_eq(@hwasan.tag_of_pointer(p), 0)
}

///|
test "a wide bisection range keeps every allocation tagged" {
  let rt = new_rt("malloc_bisect_left=0:malloc_bisect_right=4294967295")
  let p = alloc(rt, 64L)
  assert_true(@hwasan.tag_of_pointer(p) != 0)
}

///|
test "the bisection range is parsed" {
  let opts = @hwasan.Options::parse(
    "malloc_bisect_left=10:malloc_bisect_right=20:malloc_bisect_dump=1",
  ) catch {
    _ => panic()
  }
  assert_eq(opts.malloc_bisect_left, 10L)
  assert_eq(opts.malloc_bisect_right, 20L)
  assert_true(opts.malloc_bisect_dump)
}

///|
test "the upstream flags are all accepted" {
  let opts = @hwasan.Options::parse(
    "atexit=1:export_memory_stats=0:fail_without_syscall_abi=0:fixed_shadow_base=4096",
  ) catch {
    _ => panic()
  }
  assert_true(opts.atexit)
  assert_false(opts.export_memory_stats)
  assert_false(opts.fail_without_syscall_abi)
  assert_eq(opts.fixed_shadow_base, 4096L)
}

///|
test "an access to the tail of a small object is rejected" {
  let rt = new_rt("")
  let p = alloc(rt, 4L)
  // The object only occupies four bytes of its granule, so the fifth byte is
  // already out of bounds.
  @hwasan.__hwasan_store1(p + 4L, 1) catch {
    _ => ()
  }
  assert_eq(rt.reports().length(), 1)
  assert_eq(last_report(rt).kind.name(), "tag-mismatch")
}

///|
test "test_shadow finds the first inaccessible byte" {
  let rt = new_rt("")
  let p = alloc(rt, 4L)
  assert_eq(@hwasan.__hwasan_test_shadow(p, 4L), -1L)
  assert_eq(@hwasan.__hwasan_test_shadow(p, 8L), 4L)
}
