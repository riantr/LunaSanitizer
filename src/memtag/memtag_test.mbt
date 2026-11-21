// Black box tests of the public interface.
//
// Every test drives its own runtime, so the tests do not depend on each
// other and can run in any order.

///|
fn new_runtime() -> @memtag.Runtime {
  let rt = @memtag.Runtime::new(@memtag.Portable)
  rt.init_with("halt_on_error=0:log_path=none") catch {
    _ => ()
  }
  rt
}

///|
fn alloc(rt : @memtag.Runtime, size : Int64) -> Int64 {
  rt.allocate(size) catch {
    _ => 0L
  }
}

///|
test "a fresh allocation carries a tag" {
  let rt = new_runtime()
  let p = alloc(rt, 32L)
  assert_true(p != 0L)
  let tag = @memtag.tag_of_pointer(p)
  assert_true(tag > 0)
  assert_true(tag <= 15)
  assert_eq(rt.shadow().get(@memtag.address_of(p)), tag)
}

///|
test "a valid access through a tagged pointer is allowed" {
  let rt = new_runtime()
  let p = alloc(rt, 32L)
  rt.store8(p, 0x1234L) catch {
    _ => ()
  }
  let value = rt.load8(p) catch { _ => 0L }
  assert_eq(value, 0x1234L)
  assert_eq(rt.reports().length(), 0)
}

///|
test "a stale pointer is detected after the memory was freed" {
  let rt = new_runtime()
  let p = alloc(rt, 32L)
  rt.free(p) catch {
    _ => ()
  }
  ignore(rt.load8(p) catch { _ => 0L })
  let reports = rt.reports()
  assert_eq(reports.length(), 1)
  assert_true(reports[0].kind is @memtag.TagMismatch)
  assert_eq(reports[0].cause, "use-after-free")
  assert_eq(reports[0].ptr_tag, @memtag.tag_of_pointer(p))
}

///|
test "a pointer with a foreign tag is rejected" {
  let rt = new_runtime()
  let p = alloc(rt, 32L)
  let tag = @memtag.tag_of_pointer(p)
  let foreign = if tag == 1 { 2 } else { 1 }
  let forged = @memtag.__mt_tag_pointer(p, foreign)
  rt.store8(forged, 1L) catch {
    _ => ()
  }
  let reports = rt.reports()
  assert_eq(reports.length(), 1)
  assert_true(reports[0].kind is @memtag.TagMismatch)
  assert_eq(reports[0].cause, "type-confusion")
  assert_eq(reports[0].ptr_tag, foreign)
  assert_true(reports[0].mem_tag != foreign)
}

///|
test "a write that runs into the next object is caught" {
  let rt = new_runtime()
  let first = alloc(rt, 32L)
  let second = alloc(rt, 32L)
  assert_true(@memtag.tag_of_pointer(first) != @memtag.tag_of_pointer(second))
  // The second object starts right after the first one, so a write of one byte
  // past the end of the first lands in the granule of the second.
  rt.store8(first + 32L, 0x41L) catch {
    _ => ()
  }
  let reports = rt.reports()
  assert_eq(reports.length(), 1)
  assert_true(reports[0].kind is @memtag.TagMismatch)
}

///|
test "a double free is reported" {
  let rt = new_runtime()
  let p = alloc(rt, 32L)
  rt.free(p) catch {
    _ => ()
  }
  rt.free(p) catch {
    _ => ()
  }
  let reports = rt.reports()
  assert_eq(reports.length(), 1)
  assert_true(reports[0].kind is @memtag.InvalidFree)
}

///|
test "the free of a foreign pointer is reported" {
  let rt = new_runtime()
  let p = alloc(rt, 32L)
  rt.free(p + 8L) catch {
    _ => ()
  }
  let reports = rt.reports()
  assert_eq(reports.length(), 1)
  assert_true(reports[0].kind is @memtag.InvalidFree)
}

///|
test "a write into the tail of an object is caught when it is freed" {
  let rt = new_runtime()
  let p = alloc(rt, 20L)
  // The bytes between the end of the object and the end of its last granule
  // hold the tail magic, which the write below destroys.
  rt.store8(p + 20L, 0x41L) catch {
    _ => ()
  }
  assert_eq(rt.reports().length(), 0)
  rt.free(p) catch {
    _ => ()
  }
  let reports = rt.reports()
  assert_eq(reports.length(), 1)
  assert_true(reports[0].kind is @memtag.AllocationTailOverwritten)
}

///|
test "the shadow of an allocation holds its tag in every granule" {
  let rt = new_runtime()
  let p = alloc(rt, 64L)
  let tag = @memtag.tag_of_pointer(p)
  let addr = @memtag.address_of(p)
  let mut offset = 0L
  while offset < 64L {
    assert_eq(rt.shadow().get(addr + offset), tag)
    offset = offset + 16L
  }
}

///|
test "the shadow packs two granules into one byte" {
  let rt = new_runtime()
  let p = alloc(rt, 32L)
  let addr = @memtag.address_of(p)
  let first = @memtag.mem_to_shadow(addr)
  let second = @memtag.mem_to_shadow(addr + 16L)
  assert_eq(first, second)
}

///|
test "the test of the shadow reports the first unreachable byte" {
  let rt = new_runtime()
  let p = alloc(rt, 32L)
  assert_eq(rt.test_shadow(p, 32L), -1L)
  let tag = @memtag.tag_of_pointer(p)
  let foreign = @memtag.__mt_tag_pointer(p, if tag == 1 { 2 } else { 1 })
  assert_eq(rt.test_shadow(foreign, 32L), 0L)
}

///|
test "the locals of a stack frame carry different tags" {
  let rt = new_runtime()
  let frame = rt.stack_allocate(
    [("first", 16L), ("second", 16L)],
    "demo",
    "demo.mbt",
    12,
  ) catch {
    _ => return
  }
  assert_eq(frame.locals.length(), 2)
  assert_true(frame.locals[0].tag != frame.locals[1].tag)
  let pointer = rt.local_pointer(frame, "first")
  assert_true(pointer is Some(_))
}

///|
test "the globals of a module carry increasing tags" {
  let rt = new_runtime()
  let first = rt.register_global({
    name: "first",
    module_name: "demo",
    size: 32L,
    file: "demo.mbt",
    line: 1,
  }) catch {
    _ => return
  }
  let second = rt.register_global({
    name: "second",
    module_name: "demo",
    size: 32L,
    file: "demo.mbt",
    line: 2,
  }) catch {
    _ => return
  }
  assert_true(first.tag != second.tag)
  assert_eq(rt.shadow().get(first.beg), first.tag)
}

///|
test "a mixed granule is reported on the next access" {
  let rt = @memtag.Runtime::new(@memtag.Portable)
  rt.init_with("halt_on_error=0:log_path=none:poison_on_partial_store=1") catch {
    _ => ()
  }
  let p = alloc(rt, 32L)
  // A store of one byte leaves the granule mixed, because the bytes that were
  // not written still belong to the same object.
  rt.store8(p, 0x41L) catch {
    _ => ()
  }
  ignore(rt.load8(p) catch { _ => 0L })
  let reports = rt.reports()
  assert_eq(reports.length(), 1)
  assert_true(reports[0].kind is @memtag.PoisonedGranule)
}

///|
test "the report names the violation and the memory tags" {
  let rt = new_runtime()
  let p = alloc(rt, 32L)
  rt.free(p) catch {
    _ => ()
  }
  ignore(rt.load8(p) catch { _ => 0L })
  let reports = rt.reports()
  assert_eq(reports.length(), 1)
  let text = reports[0].text
  assert_true(text.contains("MemTagSanitizer: tag-mismatch"))
  assert_true(text.contains("SUMMARY: MemTagSanitizer: tag-mismatch"))
  assert_true(text.contains("Memory tags around the buggy address"))
}

///|
test "the options are read from the environment" {
  let rt = @memtag.Runtime::new(@memtag.Portable)
  rt.init_with("halt_on_error=0:log_path=none:tag_bits=2") catch {
    _ => ()
  }
  assert_eq(rt.options().effective_tag_bits(), 2)
}

///|
test "an unknown option is refused" {
  let rt = @memtag.Runtime::new(@memtag.Portable)
  let mut failed = false
  rt.init_with("no_such_flag=1") catch {
    _ => failed = true
  }
  assert_true(failed)
}

///|
test "the tag bits are validated" {
  let rt = @memtag.Runtime::new(@memtag.Portable)
  let mut failed = false
  rt.init_with("tag_bits=9") catch {
    _ => failed = true
  }
  assert_true(failed)
}

///|
test "a suppressed report kind is not reported" {
  let rt = @memtag.Runtime::new(@memtag.Portable)
  rt.init_with("halt_on_error=0:log_path=none:suppress=tag-mismatch") catch {
    _ => ()
  }
  let p = alloc(rt, 32L)
  rt.free(p) catch {
    _ => ()
  }
  ignore(rt.load8(p) catch { _ => 0L })
  assert_eq(rt.reports().length(), 0)
}

///|
test "the buffer of the sanitizer checks every access" {
  let rt = new_runtime()
  let buffer = @memtag.TaggedBuffer::new(32L) catch { _ => return }
  buffer.set(0L, 0x2a) catch {
    _ => ()
  }
  assert_eq(buffer.get(0L) catch { _ => 0 }, 0x2a)
  assert_eq(rt.reports().length(), 0)
}

///|
test "the memory usage is summarised" {
  let rt = new_runtime()
  let p = alloc(rt, 32L)
  rt.free(p) catch {
    _ => ()
  }
  let usage = @memtag.__mt_print_memory_usage()
  assert_true(usage.contains("MemTagSanitizer"))
}

///|
test "a zeroed allocation reads as zero" {
  let rt = new_runtime()
  let p = rt.allocate(32L) catch { _ => return }
  rt.memory().fill(@memtag.address_of(p), 32L, 0)
  assert_eq(rt.load8(p) catch { _ => 1L }, 0L)
}

///|
test "the resize of an allocation moves the data and changes the tag" {
  let rt = new_runtime()
  let p = rt.allocate(32L) catch { _ => return }
  rt.store8(p, 0x5aL) catch {
    _ => ()
  }
  let q = rt.realloc(p, 64L) catch { _ => return }
  assert_eq(rt.load8(q) catch { _ => 0L }, 0x5aL)
  assert_true(@memtag.tag_of_pointer(p) != @memtag.tag_of_pointer(q))
  assert_eq(rt.reports().length(), 0)
}

///|
test "the resize of a freed allocation is refused" {
  let rt = new_runtime()
  let p = rt.allocate(32L) catch { _ => return }
  rt.free(p) catch {
    _ => ()
  }
  ignore(rt.realloc(p, 64L) catch { _ => 0L })
  assert_eq(rt.reports().length(), 1)
  assert_true(rt.reports()[0].kind is @memtag.InvalidFree)
}

///|
test "the quarantine releases the oldest chunk when it grows too large" {
  let rt = @memtag.Runtime::new(@memtag.Portable)
  rt.init_with("halt_on_error=0:log_path=none:quarantine_size=32") catch {
    _ => ()
  }
  let first = rt.allocate(32L) catch { _ => return }
  rt.free(first) catch {
    _ => ()
  }
  let second = rt.allocate(32L) catch { _ => return }
  rt.free(second) catch {
    _ => ()
  }
  // The first chunk was released, so the runtime does not know it any more.
  assert_true(rt.find_chunk(@memtag.address_of(first)) is None)
  assert_true(rt.find_chunk(@memtag.address_of(second)) is Some(_))
}

///|
test "the check of an access does not perform it" {
  let rt = new_runtime()
  let p = rt.allocate(32L) catch { _ => return }
  rt.store8(p, 0x11L) catch {
    _ => ()
  }
  @memtag.__mt_check_load(p, 8L) catch {
    _ => ()
  }
  assert_eq(rt.load8(p) catch { _ => 0L }, 0x11L)
  assert_eq(rt.reports().length(), 0)
}

///|
test "a region can be untagged by hand" {
  let rt = new_runtime()
  let p = rt.allocate(32L) catch { _ => return }
  rt.untag_memory(@memtag.address_of(p), 32L)
  // The memory carries no tag now, so a tagged pointer into it no longer
  // matches.
  ignore(rt.load8(p) catch { _ => 0L })
  assert_eq(rt.reports().length(), 1)
}

///|
test "the jump of a long jump leaves the heap alone" {
  let rt = new_runtime()
  let p = rt.allocate(32L) catch { _ => return }
  @memtag.__mt_handle_longjmp(@memtag.address_of(p))
  ignore(rt.load8(p) catch { _ => 0L })
  assert_eq(rt.reports().length(), 0)
}

///|
test "the statistics of the runtime count the allocations" {
  let rt = new_runtime()
  let p = rt.allocate(48L) catch { _ => return }
  rt.free(p) catch {
    _ => ()
  }
  let stats = rt.stats()
  assert_eq(stats.n_malloc, 1L)
  assert_eq(stats.n_free, 1L)
  assert_eq(stats.live_bytes, 0L)
  assert_eq(stats.peak_live_bytes, 48L)
  assert_true(rt.stats_text().contains("MemTagSanitizer stats"))
}
