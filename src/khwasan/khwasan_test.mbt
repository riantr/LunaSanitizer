// Blackbox tests for the public KernelHWAddressSanitizer interface.

///|
/// Reset the process-wide runtime and apply `halt_on_error=0` plus `opts`.
fn new_rt(opts : String) -> @khwasan.Runtime {
  let rt = @khwasan.runtime()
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
fn grab(size : Int64) -> @khwasan.TaggedPtr {
  @khwasan.khwasan_malloc(size) catch {
    _ => panic()
  }
}

///|
fn release(ptr : @khwasan.TaggedPtr) -> Unit {
  @khwasan.khwasan_free(ptr) catch {
    _ => ()
  }
}

///|
fn last_report(rt : @khwasan.Runtime) -> @khwasan.ErrorReport {
  let reports = rt.reports()
  if reports.length() == 0 {
    panic()
  }
  reports[reports.length() - 1]
}

///|
fn last_kind(rt : @khwasan.Runtime) -> String {
  last_report(rt).kind.name()
}

///|

///|
test "an allocation carries a tag the sanitizer reserved for nobody" {
  let _rt = new_rt("")
  let ptr = grab(64)
  let tag = @khwasan.__khwasan_ptr_tag(ptr)
  assert_true(tag >= 0)
  assert_true(tag < 15)
  // The top tag belongs to the runtime itself and is never handed out.
  assert_true(tag != 15)
  release(ptr)
}

///|
test "a tagged pointer keeps its address and its tag apart" {
  let _rt = new_rt("")
  let ptr = grab(64)
  let addr = @khwasan.__khwasan_ptr_address(ptr)
  let tag = @khwasan.__khwasan_ptr_tag(ptr)
  let rebuilt = @khwasan.__khwasan_make_tagged_ptr(addr, tag)
  assert_eq(@khwasan.__khwasan_ptr_address(rebuilt), addr)
  assert_eq(@khwasan.__khwasan_ptr_tag(rebuilt), tag)
  release(ptr)
}

///|
test "moving a tagged pointer keeps its tag" {
  let _rt = new_rt("")
  let ptr = grab(64)
  let moved = @khwasan.ptr_offset(ptr, 8L)
  assert_eq(
    @khwasan.__khwasan_ptr_address(moved),
    @khwasan.__khwasan_ptr_address(ptr) + 8L,
  )
  assert_eq(@khwasan.__khwasan_ptr_tag(moved), @khwasan.__khwasan_ptr_tag(ptr))
  release(ptr)
}

///|
test "reading and writing through a tagged pointer works" {
  let rt = new_rt("")
  let ptr = grab(32)
  rt.store_u32(ptr, 0x11223344U)
  assert_eq(rt.load_u32(ptr), 0x11223344U)
  rt.store_u8(ptr, b'\x41')
  assert_eq(rt.load_u8(ptr), b'\x41')
  release(ptr)
}

///|
test "an access past the end of an allocation is reported" {
  let rt = new_rt("")
  let ptr = grab(32)
  rt.check_access(@khwasan.ptr_offset(ptr, 32L), 4L, @khwasan.AccessKind::Read) catch {
    _ => ()
  }
  assert_eq(last_kind(rt), "out-of-bounds")
  assert_true(
    last_report(rt).text.contains("SUMMARY: KernelHWAddressSanitizer"),
  )
  release(ptr)
}

///|
test "an access before the start of an allocation is reported" {
  let rt = new_rt("")
  let ptr = grab(32)
  rt.check_access(@khwasan.ptr_offset(ptr, -8L), 4L, @khwasan.AccessKind::Read) catch {
    _ => ()
  }
  assert_eq(last_kind(rt), "out-of-bounds")
  release(ptr)
}

///|
test "an access that runs past the end of an allocation is reported" {
  let rt = new_rt("")
  let ptr = grab(32)
  rt.check_access(
    @khwasan.ptr_offset(ptr, 24L),
    32L,
    @khwasan.AccessKind::Write,
  ) catch {
    _ => ()
  }
  assert_eq(last_kind(rt), "out-of-bounds")
  release(ptr)
}

///|
test "a released pointer is reported" {
  let rt = new_rt("")
  let ptr = grab(32)
  release(ptr)
  rt.check_access(ptr, 4L, @khwasan.AccessKind::Read) catch {
    _ => ()
  }
  assert_eq(last_kind(rt), "use-after-free")
}

///|
test "a pointer with the wrong tag is reported" {
  let rt = new_rt("")
  let ptr = grab(32)
  let wrong = @khwasan.__khwasan_make_tagged_ptr(
    @khwasan.__khwasan_ptr_address(ptr),
    (@khwasan.__khwasan_ptr_tag(ptr) + 1) % 15,
  )
  rt.check_access(wrong, 4L, @khwasan.AccessKind::Read) catch {
    _ => ()
  }
  assert_eq(last_kind(rt), "tag-mismatch")
  release(ptr)
}

///|
test "an address that belongs to no allocation is reported" {
  let rt = new_rt("")
  let wild = @khwasan.__khwasan_make_tagged_ptr(0x1000L, 3)
  rt.check_access(wild, 4L, @khwasan.AccessKind::Read) catch {
    _ => ()
  }
  assert_eq(last_kind(rt), "wild-pointer")
}

///|
test "releasing a block twice is reported" {
  let rt = new_rt("")
  let ptr = grab(32)
  release(ptr)
  release(ptr)
  assert_eq(last_kind(rt), "double-free")
}

///|
test "releasing an address the allocator never handed out is reported" {
  let rt = new_rt("")
  let foreign = @khwasan.__khwasan_make_tagged_ptr(0x2000L, 2)
  release(foreign)
  assert_eq(last_kind(rt), "invalid-free")
}

///|
test "poisoned bytes are reported" {
  let rt = new_rt("")
  let ptr = grab(32)
  @khwasan.__khwasan_poison(ptr, 8)
  rt.check_access(ptr, 4L, @khwasan.AccessKind::Read) catch {
    _ => ()
  }
  assert_eq(last_kind(rt), "use-after-poison")
  release(ptr)
}

///|
test "unpoisoned bytes are accessible again" {
  let rt = new_rt("")
  let ptr = grab(32)
  @khwasan.__khwasan_poison(ptr, 8)
  @khwasan.__khwasan_unpoison(ptr, 8)
  rt.check_access(ptr, 4L, @khwasan.AccessKind::Read) catch {
    _ => ()
  }
  assert_eq(rt.reports().length(), 0)
  release(ptr)
}

///|
test "a live allocation is reported as a leak" {
  let _rt = new_rt("")
  let _ptr = grab(128)
  @khwasan.__khwasan_check_leaks()
  let rt = @khwasan.runtime()
  assert_eq(rt.reports().length(), 1)
  assert_eq(last_kind(rt), "direct-leak")
}

///|
test "a released allocation is not reported as a leak" {
  let _rt = new_rt("")
  let ptr = grab(128)
  release(ptr)
  @khwasan.__khwasan_check_leaks()
  let rt = @khwasan.runtime()
  assert_eq(rt.reports().length(), 0)
}

///|
test "the quarantine keeps a released block around for the report" {
  let rt = new_rt("")
  let ptr = grab(32)
  release(ptr)
  assert_eq(rt.quarantine_count(), 1)
  assert_eq(rt.live_chunk_count(), 0)
}

///|
test "the counters follow the allocations" {
  let rt = new_rt("")
  let a = grab(32)
  let b = grab(64)
  assert_eq(rt.live_chunk_count(), 2)
  assert_eq(rt.stats().n_alloc, 2L)
  release(a)
  release(b)
  assert_eq(rt.live_chunk_count(), 0)
  assert_eq(rt.stats().n_free, 2L)
  assert_eq(rt.stats().live_bytes, 0L)
}

///|
test "every allocation gets a tag of its own" {
  let _rt = new_rt("")
  let tags : Array[Int32] = []
  let mut i = 0
  while i < 8 {
    let ptr = grab(32)
    tags.push(@khwasan.__khwasan_ptr_tag(ptr))
    release(ptr)
    i = i + 1
  }
  let mut distinct = 0
  let mut j = 0
  while j < tags.length() {
    let mut k = 0
    let mut duplicate = false
    while k < j {
      if tags[k] == tags[j] {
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
test "a buffer reports an access outside of itself" {
  let rt = new_rt("")
  let buffer = rt.new_buffer(32) catch { _ => panic() }
  buffer.set_u8(0, b'\x7a')
  assert_eq(buffer.get_u8(0), b'\x7a')
  rt.check_access(buffer.pointer_at(32), 4L, @khwasan.AccessKind::Read) catch {
    _ => ()
  }
  assert_eq(last_kind(rt), "out-of-bounds")
}

///|
test "a buffer copies bytes between allocations" {
  let rt = new_rt("")
  let src = rt.new_buffer(16) catch { _ => panic() }
  let dst = rt.new_buffer(16) catch { _ => panic() }
  src.set_u32(0, 0xcafebabeU)
  dst.copy_from(0, src, 0, 4)
  assert_eq(dst.get_u32(0), 0xcafebabeU)
}

///|
test "the tag map shows the tags around an address" {
  let _rt = new_rt("")
  let ptr = grab(64)
  let dump = @khwasan.__khwasan_print_tag_map(
    @khwasan.__khwasan_ptr_address(ptr),
  )
  assert_true(dump.contains("Tag map around"))
  assert_true(dump.contains("=>"))
  release(ptr)
}

///|
test "options are parsed and applied" {
  let rt = new_rt("tag_bits=8:granule_size=16:redzone=64")
  assert_eq(rt.options().tag_bits, 8)
  assert_eq(rt.options().granule_size, 16L)
  assert_eq(rt.options().redzone, 64)
}

///|
test "an unknown option is rejected" {
  assert_true(init_rejects("not_an_option=1"))
  assert_false(init_rejects("tag_bits=6"))
}

///|
fn init_rejects(text : String) -> Bool {
  let rt = @khwasan.runtime()
  rt.reset()
  rt.init_with(text) catch {
    _ => return true
  }
  false
}

///|
test "a report names the kind of violation it describes" {
  let rt = new_rt("")
  let ptr = grab(32)
  release(ptr)
  rt.check_access(ptr, 4L, @khwasan.AccessKind::Read) catch {
    _ => ()
  }
  let text = last_report(rt).text
  assert_true(text.contains("KernelHWAddressSanitizer"))
  assert_true(text.contains("use-after-free"))
  assert_true(text.contains("READ of size 4"))
}

///|
test "a zero sized access is not checked" {
  let rt = new_rt("")
  let ptr = grab(32)
  rt.check_access(
    @khwasan.ptr_offset(ptr, 1024L),
    0L,
    @khwasan.AccessKind::Read,
  ) catch {
    _ => ()
  }
  assert_eq(rt.reports().length(), 0)
  release(ptr)
}

///|
fn make_scoped_buffer(rt : @khwasan.Runtime) -> Int64 {
  let buffer = rt.new_buffer(32) catch { _ => panic() }
  buffer.raw_address()
}

///|
test "a buffer the collector reclaims is released" {
  let rt = new_rt("")
  let _base = make_scoped_buffer(rt)
  @khwasan.__khwasan_collect_garbage()
  rt.reconcile_released()
  assert_eq(rt.live_chunk_count(), 0)
  assert_true(rt.quarantine_count() >= 1)
}

///|
test "a buffer that is still reachable is not released" {
  let rt = new_rt("")
  let buffer = rt.new_buffer(32) catch { _ => panic() }
  @khwasan.__khwasan_collect_garbage()
  rt.reconcile_released()
  assert_eq(rt.live_chunk_count(), 1)
  assert_eq(buffer.length(), 32L)
}

///|
test "an access that leaves the container is reported as a container overflow" {
  let rt = new_rt("")
  let ptr = grab(64)
  @khwasan.__khwasan_annotate_container(ptr, 64, 16)
  // Inside the container: no report.
  rt.check_access(@khwasan.ptr_offset(ptr, 48L), 8L, @khwasan.AccessKind::Read) catch {
    _ => ()
  }
  assert_eq(rt.reports().length(), 0)
  // Before the container: also a container overflow.
  rt.check_access(@khwasan.ptr_offset(ptr, 0L), 8L, @khwasan.AccessKind::Read) catch {
    _ => ()
  }
  assert_eq(last_kind(rt), "container-overflow")
  // Past the container but still inside the allocation.
  rt.check_access(@khwasan.ptr_offset(ptr, 32L), 8L, @khwasan.AccessKind::Read) catch {
    _ => ()
  }
  assert_eq(last_kind(rt), "container-overflow")
  release(ptr)
}

///|
test "clearing the container restores the plain bounds check" {
  let rt = new_rt("")
  let ptr = grab(64)
  @khwasan.__khwasan_annotate_container(ptr, 64, 16)
  @khwasan.__khwasan_clear_container(ptr)
  rt.check_access(@khwasan.ptr_offset(ptr, 32L), 8L, @khwasan.AccessKind::Read) catch {
    _ => ()
  }
  assert_eq(rt.reports().length(), 0)
  release(ptr)
}

///|
test "the container bounds are reported back" {
  let _rt = new_rt("")
  let ptr = grab(64)
  @khwasan.__khwasan_annotate_container(ptr, 64, 16)
  assert_true(@khwasan.__khwasan_is_container_overflow(ptr, 64))
  assert_false(
    @khwasan.__khwasan_is_container_overflow(@khwasan.ptr_offset(ptr, 48L), 8),
  )
  assert_true(
    @khwasan.__khwasan_is_container_overflow(@khwasan.ptr_offset(ptr, 32L), 8),
  )
  release(ptr)
}

///|
test "calloc returns zeroed memory" {
  let rt = new_rt("")
  let ptr = @khwasan.khwasan_calloc(4, 8) catch { _ => panic() }
  assert_eq(rt.load_u32(ptr), 0U)
  assert_eq(rt.allocated_size(@khwasan.__khwasan_ptr_address(ptr)), 32L)
  @khwasan.khwasan_free(ptr) catch {
    _ => ()
  }
}

///|
test "realloc keeps the bytes that fit in both sizes" {
  let rt = new_rt("")
  let ptr = @khwasan.khwasan_malloc(16) catch { _ => panic() }
  rt.store_u32(ptr, 0x0badf00dU)
  let grown = @khwasan.khwasan_realloc(ptr, 64) catch { _ => panic() }
  assert_eq(rt.load_u32(grown), 0x0badf00dU)
  assert_eq(rt.allocated_size(@khwasan.__khwasan_ptr_address(grown)), 64L)
  // The old pointer is stale now.
  rt.check_access(ptr, 4L, @khwasan.AccessKind::Read) catch {
    _ => ()
  }
  assert_eq(last_kind(rt), "use-after-free")
  @khwasan.khwasan_free(grown) catch {
    _ => ()
  }
}

///|
test "the poisoned queries agree with the checks" {
  let _rt = new_rt("")
  let ptr = grab(32)
  assert_false(@khwasan.__khwasan_address_is_poisoned(ptr))
  @khwasan.__khwasan_poison(ptr, 8)
  assert_true(@khwasan.__khwasan_address_is_poisoned(ptr))
  assert_eq(
    @khwasan.__khwasan_region_is_poisoned(ptr, 32),
    @khwasan.__khwasan_ptr_address(ptr),
  )
  assert_eq(
    @khwasan.__khwasan_region_is_poisoned(@khwasan.ptr_offset(ptr, 16L), 8),
    -1L,
  )
  release(ptr)
}

///|
test "an address is described in words" {
  let _rt = new_rt("")
  let ptr = grab(32)
  let text = @khwasan.__khwasan_describe_address(
    @khwasan.__khwasan_ptr_address(ptr),
  )
  assert_true(text.contains("32-byte region"))
  release(ptr)
}

///|
test "the logical frame stack is captured with the allocation" {
  let rt = new_rt("")
  rt.push_frame("src/main.mbt", 10, "demo")
  let ptr = grab(32)
  rt.pop_frame()
  let chunk = rt.chunk_at(@khwasan.__khwasan_ptr_address(ptr))
  match chunk {
    Some(c) => {
      assert_true(c.alloc_stack.length() > 0)
      assert_eq(c.alloc_stack[0].function, "demo")
      assert_eq(c.alloc_stack[0].line, 10)
    }
    None => panic()
  }
  release(ptr)
}

///|
test "the error callback receives every report" {
  let rt = new_rt("")
  let mut seen = 0
  rt.set_error_report_callback(fn(_ : @khwasan.ErrorReport) { seen = seen + 1 })
  let ptr = grab(32)
  rt.check_access(@khwasan.ptr_offset(ptr, 32L), 4L, @khwasan.AccessKind::Read) catch {
    _ => ()
  }
  assert_eq(seen, 1)
  release(ptr)
}

///|
test "the help text lists the options" {
  let text = @khwasan.__khwasan_help()
  assert_true(text.contains("KHWASAN_OPTIONS"))
  assert_true(text.contains("tag_bits"))
}
