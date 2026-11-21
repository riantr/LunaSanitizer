// Whitebox regression tests for the shadow, allocator, stack and global layers.
//
// Every test starts from a pristine runtime with `halt_on_error=0` so a
// detection records a report instead of unwinding, then asserts on the report
// kind and address. This mirrors how upstream's ASan unit tests drive the
// runtime directly.

///|
/// Unwrap helpers: a missing chunk or local is a test bug, so abort loudly.
fn chunk_of(r : Runtime, p : Int64) -> Chunk {
  match r.chunk_at(p) {
    Some(c) => c
    None => panic()
  }
}

///|
fn addr_of(r : Runtime, frame : StackFrameDesc, name : String) -> Int64 {
  match r.local_address(frame, name) {
    Some(a) => a
    None => panic()
  }
}

///|
/// Reset the process runtime and apply test options.
fn fresh(opts : String) -> Runtime raise {
  let r = runtime()
  r.reset()
  let text = if opts == "" {
    "halt_on_error=0"
  } else {
    "halt_on_error=0:\{opts}"
  }
  r.init_with(text) catch {
    _ => ()
  }
  assert_true(r.is_initialized())
  r
}

///|
/// malloc that tolerates the declared error type (halt_on_error=0 never raises).
fn alloc(r : Runtime, size : Int64) -> Int64 {
  r.malloc(size) catch {
    _ => 0L
  }
}

///|
/// free that tolerates the declared error type.
fn release(r : Runtime, ptr : Int64) -> Unit {
  r.free(ptr) catch {
    _ => ()
  }
}

///|
/// Run an access check, swallowing the halt-on-error unwind.
fn probe(r : Runtime, addr : Int64, size : Int32, access : AccessKind) -> Unit {
  r.check_access(addr, size, access) catch {
    _ => ()
  }
}

///|
/// Kind of the most recent report, or "" when nothing was reported.
fn last_kind(r : Runtime) -> String {
  let reports = r.reports()
  if reports.length() == 0 {
    ""
  } else {
    reports[reports.length() - 1].kind.name()
  }
}

///|
/// Address of the most recent report.
fn last_addr(r : Runtime) -> Int64 {
  let reports = r.reports()
  if reports.length() == 0 {
    0L
  } else {
    reports[reports.length() - 1].addr
  }
}

///|
test "shadow mapping round-trips" {
  let addr = 0x600000000000L
  assert_eq(mem_to_shadow(addr), (addr >> 3) + DEFAULT_SHADOW_OFFSET)
  assert_eq(shadow_to_mem(mem_to_shadow(addr)), addr)
  assert_true(is_shadow_gap(SHADOW_GAP_BEG))
  assert_true(!is_shadow_gap(addr))
  assert_true(is_app_memory(addr))
}

///|
test "unmap_region keeps edge pages shared with a neighbour" {
  let m = VirtualMemory::new(Portable)
  m.map_region(0L, 16L)
  m.map_region(16L, 200000L)
  m.unmap_region(16L, 200000L)
  // Page 0 hosts the 16-byte neighbour and must survive; interior pages go.
  assert_true(m.is_mapped(0L))
  assert_true(!m.is_mapped(4096L))
}

///|
test "shadow poison and unpoison are granule exact" {
  let s = Shadow::new()
  let base = 0x1000L
  s.poison_region(base, 32L, HEAP_LEFT_REDZONE_MAGIC)
  assert_true(s.address_is_poisoned(base))
  assert_true(s.address_is_poisoned(base + 31L))
  assert_true(!s.address_is_poisoned(base + 32L))
  s.unpoison_region(base + 8L, 8L)
  assert_true(s.address_is_poisoned(base + 7L))
  assert_true(!s.address_is_poisoned(base + 8L))
  assert_true(!s.address_is_poisoned(base + 15L))
  assert_true(s.address_is_poisoned(base + 16L))
}

///|
test "region_is_poisoned names the first bad byte, not the granule start" {
  let s = Shadow::new()
  let base = 0x2000L
  // Granule [base, base+8) keeps its first 3 bytes addressable.
  s.set(base, 3)
  s.poison_region(base + 8L, 8L, HEAP_RIGHT_REDZONE_MAGIC)
  assert_eq(s.region_is_poisoned(base, 16L), Some(base + 3L))
  assert_eq(s.region_is_poisoned(base, 3L), None)
  assert_eq(s.region_is_poisoned(base + 4L, 4L), Some(base + 4L))
  assert_eq(s.region_is_poisoned(base + 8L, 8L), Some(base + 8L))
}

///|
test "shadow dump marks the buggy row and byte" {
  let s = Shadow::new()
  let addr = 0x3000L
  s.poison_region(addr, 8L, HEAP_FREE_MAGIC)
  let lines = s.dump_lines(addr)
  assert_eq(lines.length(), 5)
  let marked = lines.filter(line => line.contains("=>"))
  assert_eq(marked.length(), 1)
  assert_true(marked[0].contains("[fd]"))
}

///|
test "size class map is monotonic and round-trips" {
  let mut prev = 0L
  for id in 1..<=NUM_SIZE_CLASSES {
    let cap = size_class_capacity(id)
    assert_true(cap >= prev)
    assert_eq(size_class_id(cap), id)
    if cap > 16L {
      assert_true(size_class_id(cap - 1L) <= id)
    }
    prev = cap
  }
  assert_eq(size_class_id(0L), 0)
  assert_eq(size_class_id(MAX_CLASS_SIZE + 1L), 0)
}

///|
test "size_class_id maps small requests into the first size classes" {
  assert_eq(size_class_id(1L), 1)
  assert_eq(size_class_id(16L), 1)
  assert_eq(size_class_id(17L), 2)
  assert_eq(size_class_id(128L), 8)
  assert_eq(size_class_id(129L), 9)
}

///|
test "fake_stack_class terminates and clamps at max_uar_stack_size_log" {
  let r = fresh("")
  let max_log = r.options.max_uar_stack_size_log
  assert_eq(r.fake_stack_class(0L), MIN_UAR_FRAME_SIZE_LOG)
  assert_eq(r.fake_stack_class(64L), MIN_UAR_FRAME_SIZE_LOG)
  assert_eq(r.fake_stack_class(65L), MIN_UAR_FRAME_SIZE_LOG + 1)
  assert_eq(r.fake_stack_class(128L), MIN_UAR_FRAME_SIZE_LOG + 1)
  assert_eq(r.fake_stack_class(129L), MIN_UAR_FRAME_SIZE_LOG + 2)
  assert_eq(r.fake_stack_class(1L << 40), max_log)
}

///|
test "redzone schedule follows the upstream thresholds" {
  let r = fresh("")
  assert_eq(r.compute_redzone(16L), 16L)
  assert_eq(r.compute_redzone(64L), 32L)
  assert_eq(r.compute_redzone(128L), 64L)
  assert_eq(r.compute_redzone(512L), 128L)
  assert_eq(r.compute_redzone(4096L), 256L)
  assert_true(r.compute_redzone(1L << 20) <= r.options.max_redzone.to_int64())
}

///|
test "malloc poisons both redzones and opens the user region" {
  let r = fresh("")
  let p = alloc(r, 32L)
  assert_true(p != 0L)
  assert_eq(p % 16L, 0L)
  let chunk = chunk_of(r, p)
  assert_eq(r.shadow.get(chunk.alloc_beg), HEAP_LEFT_REDZONE_MAGIC)
  assert_eq(r.shadow.get(p), 0)
  assert_eq(r.shadow.get(p + 31L), 0)
  assert_eq(r.shadow.get(p + 32L), HEAP_RIGHT_REDZONE_MAGIC)
  assert_eq(r.shadow.get(chunk.alloc_end - 1L), HEAP_RIGHT_REDZONE_MAGIC)
  assert_eq(r.reports().length(), 0)
}

///|
test "heap-buffer-overflow is reported at the first byte past the region" {
  let r = fresh("")
  let p = alloc(r, 16L)
  probe(r, p + 16L, 1, Write)
  assert_eq(last_kind(r), "heap-buffer-overflow")
  assert_eq(last_addr(r), p + 16L)
}

///|
test "heap-buffer-underflow is reported at the redzone byte" {
  let r = fresh("")
  let p = alloc(r, 16L)
  probe(r, p - 1L, 1, Read)
  assert_eq(last_kind(r), "heap-buffer-underflow")
  assert_eq(last_addr(r), p - 1L)
}

///|
test "a multi-byte access straddling the end reports the boundary" {
  let r = fresh("")
  let p = alloc(r, 16L)
  probe(r, p + 12L, 8, Write)
  assert_eq(last_kind(r), "heap-buffer-overflow")
  assert_eq(last_addr(r), p + 16L)
}

///|
test "heap-use-after-free while the chunk is quarantined" {
  let r = fresh("")
  let p = alloc(r, 24L)
  release(r, p)
  assert_eq(r.quarantine_count(), 1)
  probe(r, p, 4, Read)
  assert_eq(last_kind(r), "heap-use-after-free")
  assert_eq(last_addr(r), p)
  let report = r.reports()[0]
  assert_true(report.free_stack is Some(_))
  assert_true(report.address_description.contains("freed"))
}

///|
test "double-free is reported" {
  let r = fresh("")
  let p = alloc(r, 8L)
  release(r, p)
  release(r, p)
  assert_eq(last_kind(r), "attempting double-free")
}

///|
test "free of a wild pointer is reported as invalid-free" {
  let r = fresh("")
  release(r, 0xdeadbeefL)
  assert_eq(
    last_kind(r),
    "attempting free on address which was not malloc()-ed",
  )
}

///|
test "free of an interior pointer is invalid" {
  let r = fresh("")
  let p = alloc(r, 64L)
  release(r, p + 8L)
  assert_eq(
    last_kind(r),
    "attempting free on address which was not malloc()-ed",
  )
}

///|
test "free(NULL) is a no-op" {
  let r = fresh("")
  release(r, 0L)
  assert_eq(r.reports().length(), 0)
}

///|
test "alloc-dealloc-mismatch: malloc released with delete" {
  let r = fresh("")
  let p = alloc(r, 16L)
  r.operator_delete(p) catch {
    _ => ()
  }
  assert_eq(last_kind(r), "alloc-dealloc-mismatch")
}

///|
test "alloc-dealloc-mismatch can be disabled" {
  let r = fresh("alloc_dealloc_mismatch=0")
  let p = alloc(r, 16L)
  r.operator_delete(p) catch {
    _ => ()
  }
  assert_eq(r.reports().length(), 0)
}

///|
test "new[] released with scalar delete is a type mismatch" {
  let r = fresh("")
  let p = r.operator_new_array(16L) catch { _ => 0L }
  r.operator_delete(p) catch {
    _ => ()
  }
  let kind = last_kind(r)
  assert_true(
    kind == "new-delete-type-mismatch" || kind == "alloc-dealloc-mismatch",
  )
}

///|
test "array cookie is poisoned" {
  let r = fresh("")
  let p = r.operator_new_array(32L) catch { _ => 0L }
  let chunk = chunk_of(r, p)
  assert_true(chunk.has_array_cookie)
  assert_eq(r.shadow.get(p - ARRAY_COOKIE_SIZE), ARRAY_COOKIE_MAGIC)
  assert_eq(r.shadow.get(p), 0)
}

///|
test "calloc zeroes and rejects multiplication overflow" {
  let r = fresh("")
  let p = r.calloc(8L, 8L) catch { _ => 0L }
  for i in 0L..<64L {
    assert_eq(r.mem.read8(p + i), 0)
  }
  let bad = r.calloc(0x7fffffffffffffffL, 8L) catch { _ => 0L }
  assert_eq(bad, 0L)
  assert_eq(last_kind(r), "calloc-overflow")
}

///|
test "malloc fill byte marks fresh memory" {
  let r = fresh("")
  let p = alloc(r, 16L)
  assert_eq(r.mem.read8(p), r.options.malloc_fill_byte)
}

///|
test "negative and oversized allocations are rejected" {
  let r = fresh("")
  assert_eq(alloc(r, -1L), 0L)
  assert_eq(last_kind(r), "invalid-allocation-size")
  let r2 = fresh("")
  assert_eq(alloc(r2, MAX_ALLOWED_MALLOC_SIZE + 1L), 0L)
  assert_eq(last_kind(r2), "invalid-allocation-size")
}

///|
test "allocator_may_return_null turns OOM into a null return" {
  let r = fresh("allocator_may_return_null=1")
  assert_eq(alloc(r, MAX_ALLOWED_MALLOC_SIZE + 1L), 0L)
  assert_eq(r.reports().length(), 0)
}

///|
test "aligned_alloc validates alignment and size" {
  let r = fresh("")
  let bad = r.aligned_alloc(24L, 64L) catch { _ => 0L }
  assert_eq(bad, 0L)
  assert_eq(last_kind(r), "invalid-aligned-alloc")
  let r2 = fresh("")
  let bad2 = r2.aligned_alloc(64L, 24L) catch { _ => 0L }
  assert_eq(bad2, 0L)
  let r3 = fresh("")
  let good = r3.aligned_alloc(64L, 128L) catch { _ => 0L }
  assert_true(good != 0L)
  assert_eq(good % 64L, 0L)
}

///|
test "realloc copies the payload and quarantines the old chunk" {
  let r = fresh("")
  let p = alloc(r, 16L)
  r.storeN(p, FixedArray::make(16, 0x41)) catch {
    _ => ()
  }
  let q = r.realloc(p, 64L) catch { _ => 0L }
  assert_true(q != p)
  assert_eq(r.mem.read8(q), 0x41)
  assert_eq(r.mem.read8(q + 15L), 0x41)
  probe(r, p, 1, Read)
  assert_eq(last_kind(r), "heap-use-after-free")
}

///|
test "realloc(p, 0) frees and returns null" {
  let r = fresh("")
  let p = alloc(r, 16L)
  let q = r.realloc(p, 0L) catch { _ => -1L }
  assert_eq(q, 0L)
  assert_eq(r.quarantine_count(), 1)
}

///|
test "realloc(NULL, n) behaves like malloc" {
  let r = fresh("")
  let p = r.realloc(0L, 32L) catch { _ => 0L }
  assert_true(p != 0L)
  assert_eq(r.reports().length(), 0)
}

///|
test "quarantine limit recycles the oldest chunk" {
  let r = fresh("quarantine_size_mb=0:thread_local_quarantine_size_kb=0")
  let p = alloc(r, 16L)
  release(r, p)
  r.enforce_quarantine_limit()
  assert_eq(r.quarantine_count(), 0)
  // The recycled region is handed out again and is addressable.
  let q = alloc(r, 16L)
  assert_eq(q, p)
  assert_eq(r.shadow.get(q), 0)
}

///|
test "malloc_usable_size reports the size-class capacity" {
  let r = fresh("")
  let p = alloc(r, 17L)
  assert_true(r.malloc_usable_size(p) >= 17L)
  assert_eq(r.malloc_usable_size(0L), 0L)
}

///|
test "stack frame lays out left, mid and right redzones" {
  let r = fresh("")
  let frame = r.stack_allocate([("a", 8L), ("b", 16L)], "victim", "t.mbt", 10) catch {
    _ => panic()
  }
  assert_eq(r.shadow.get(frame.base), STACK_LEFT_REDZONE_MAGIC)
  let a = addr_of(r, frame, "a")
  let b = addr_of(r, frame, "b")
  assert_eq(r.shadow.get(a), 0)
  assert_eq(r.shadow.get(a + 7L), 0)
  assert_eq(r.shadow.get(a + 8L), STACK_MID_REDZONE_MAGIC)
  assert_eq(r.shadow.get(b), 0)
  assert_eq(r.shadow.get(b + 15L), 0)
  assert_eq(r.shadow.get(b + 16L), STACK_RIGHT_REDZONE_MAGIC)
}

///|
test "stack-buffer-overflow past a local" {
  let r = fresh("")
  let frame = r.stack_allocate([("buf", 16L)], "f", "t.mbt", 1) catch {
    _ => panic()
  }
  let buf = addr_of(r, frame, "buf")
  probe(r, buf + 16L, 1, Write)
  assert_eq(last_kind(r), "stack-buffer-overflow")
}

///|
test "stack-buffer-underflow before a local" {
  let r = fresh("")
  let frame = r.stack_allocate([("buf", 16L)], "f", "t.mbt", 1) catch {
    _ => panic()
  }
  let buf = addr_of(r, frame, "buf")
  probe(r, buf - 1L, 1, Read)
  assert_eq(last_kind(r), "stack-buffer-underflow")
}

///|
test "partial local padding carries the partial-granule magic" {
  let r = fresh("")
  let frame = r.stack_allocate([("odd", 5L)], "f", "t.mbt", 1) catch {
    _ => panic()
  }
  let odd = addr_of(r, frame, "odd")
  assert_eq(r.shadow.get(odd), 5)
  probe(r, odd + 5L, 1, Write)
  assert_eq(last_kind(r), "stack-buffer-overflow")
}

///|
test "stack-use-after-return with fake stacks enabled" {
  let r = fresh("detect_stack_use_after_return=1")
  let base = {
    let frame = r.stack_allocate([("buf", 16L)], "gone", "t.mbt", 1) catch {
      _ => panic()
    }
    let addr = addr_of(r, frame, "buf")
    r.stack_deallocate(frame.base)
    addr
  }
  probe(r, base, 1, Read)
  assert_eq(last_kind(r), "stack-use-after-return")
}

///|
test "without fake stacks a returned frame is simply unpoisoned" {
  let r = fresh("detect_stack_use_after_return=0")
  let frame = r.stack_allocate([("buf", 16L)], "gone", "t.mbt", 1) catch {
    _ => panic()
  }
  let addr = addr_of(r, frame, "buf")
  r.stack_deallocate(frame.base)
  probe(r, addr, 1, Read)
  assert_eq(r.reports().length(), 0)
}

///|
test "stack-use-after-scope" {
  let r = fresh("")
  let frame = r.stack_allocate([("scoped", 16L)], "f", "t.mbt", 1) catch {
    _ => panic()
  }
  let addr = addr_of(r, frame, "scoped")
  r.scope_exit(frame.base, "scoped")
  probe(r, addr, 1, Write)
  assert_eq(last_kind(r), "stack-use-after-scope")
  r.scope_enter(frame.base, "scoped")
  let before = r.reports().length()
  probe(r, addr, 1, Write)
  assert_eq(r.reports().length(), before)
}

///|
test "handle_no_return unpoisons the calling thread's frames" {
  let r = fresh("")
  let frame = r.stack_allocate([("buf", 16L)], "f", "t.mbt", 1) catch {
    _ => panic()
  }
  let addr = addr_of(r, frame, "buf")
  r.handle_no_return()
  probe(r, addr, 1, Read)
  assert_eq(r.reports().length(), 0)
}

///|
test "stack_malloc returns zero when fake stacks are off" {
  let r = fresh("detect_stack_use_after_return=0")
  assert_eq(r.stack_malloc(20, 0L), 0L)
  let r2 = fresh("detect_stack_use_after_return=1")
  let fake = r2.stack_malloc(20, 0L)
  assert_true(fake != 0L)
  r2.stack_free(fake, 0L)
}

///|
test "concurrent fake-stack frames occupy distinct slots" {
  let r = fresh("detect_stack_use_after_return=1")
  let a = r.stack_malloc(7, 0L)
  let b = r.stack_malloc(7, 0L)
  assert_true(a != 0L)
  assert_true(b != 0L)
  assert_true(a != b)
  r.stack_free(a, 0L)
  r.stack_free(b, 0L)
}

///|
test "addr_is_in_fake_stack returns a slot index, not always zero" {
  let r = fresh("detect_stack_use_after_return=1")
  let a = r.stack_malloc(7, 0L)
  let base = match r.fake_stacks.get(r.current_tid()) {
    Some(fs) => fs.base
    None => panic()
  }
  assert_eq(__asan_addr_is_in_fake_stack(base, a), 0)
  assert_true(__asan_addr_is_in_fake_stack(base, a + 64L) > 0)
  assert_eq(__asan_addr_is_in_fake_stack(base, base - 1L), -1)
  r.stack_free(a, 0L)
}

///|
test "globals are surrounded by the global redzone magic" {
  let r = fresh("")
  let g = r.register_global({
    name: "table",
    module: "m",
    size: 32L,
    file: "t.mbt",
    line: 1,
  }) catch {
    _ => panic()
  }
  assert_eq(r.shadow.get(g.beg), 0)
  assert_eq(r.shadow.get(g.beg + 31L), 0)
  assert_eq(r.shadow.get(g.beg + 32L), GLOBAL_REDZONE_MAGIC)
  assert_eq(r.shadow.get(g.region_beg), GLOBAL_REDZONE_MAGIC)
}

///|
test "global-buffer-overflow" {
  let r = fresh("")
  let g = r.register_global({
    name: "table",
    module: "m",
    size: 16L,
    file: "t.mbt",
    line: 1,
  }) catch {
    _ => panic()
  }
  probe(r, g.beg + 16L, 4, Read)
  assert_eq(last_kind(r), "global-buffer-overflow")
}

///|
test "registering the same global with a different size is an ODR violation" {
  let r = fresh("")
  ignore(
    r.register_global({
      name: "dup",
      module: "m",
      size: 16L,
      file: "a.mbt",
      line: 1,
    }) catch {
      _ => panic()
    },
  )
  ignore(
    r.register_global({
      name: "dup",
      module: "m",
      size: 32L,
      file: "b.mbt",
      line: 1,
    }) catch {
      _ => panic()
    },
  )
  assert_eq(last_kind(r), "odr-violation")
}

///|
test "detect_odr_violation=0 disables the check" {
  let r = fresh("detect_odr_violation=0")
  for size in [16L, 32L] {
    ignore(
      r.register_global({
        name: "dup",
        module: "m",
        size,
        file: "a.mbt",
        line: 1,
      }) catch {
        _ => panic()
      },
    )
  }
  assert_eq(r.reports().length(), 0)
}

///|
test "detect_odr_violation=1 reports a size mismatch" {
  let r = fresh("detect_odr_violation=1")
  for size in [16L, 32L] {
    ignore(
      r.register_global({
        name: "dup",
        module: "m",
        size,
        file: "a.mbt",
        line: 1,
      }) catch {
        _ => panic()
      },
    )
  }
  assert_eq(last_kind(r), "odr-violation")
}

///|
test "reading an uninitialized global is an initialization-order fiasco" {
  let r = fresh("check_initialization_order=1:strict_init_order=1")
  let g = r.register_global({
    name: "early",
    module: "m",
    size: 16L,
    file: "a.mbt",
    line: 1,
  }) catch {
    _ => panic()
  }
  r.check_global_read(g.beg, 4) catch {
    _ => ()
  }
  assert_eq(last_kind(r), "initialization-order-fiasco")
  r.mark_global_initialized(g.region_beg)
  let before = r.reports().length()
  r.check_global_read(g.beg, 4) catch {
    _ => ()
  }
  assert_eq(r.reports().length(), before)
}

///|
test "unregister_global unpoisons the region" {
  let r = fresh("")
  let g = r.register_global({
    name: "temp",
    module: "m",
    size: 16L,
    file: "a.mbt",
    line: 1,
  }) catch {
    _ => panic()
  }
  r.unregister_global(g.region_beg)
  assert_eq(r.shadow.get(g.beg + 16L), 0)
}

///|
test "user poisoning reports use-after-poison" {
  let r = fresh("")
  let p = alloc(r, 32L)
  r.poison_memory_region(p + 8L, 8L)
  probe(r, p + 8L, 1, Read)
  assert_eq(last_kind(r), "use-after-poison")
  r.unpoison_memory_region(p + 8L, 8L)
  let before = r.reports().length()
  probe(r, p + 8L, 1, Read)
  assert_eq(r.reports().length(), before)
}

///|
test "poisoning the unaligned tail of an addressable granule is detected" {
  let r = fresh("")
  let p = alloc(r, 64L)
  // [p, p+8) starts fully addressable (shadow 0). Poisoning [p+4, p+8) must
  // drop the granule to 4 addressable bytes, not leave it at 0.
  r.poison_memory_region(p + 4L, 4L)
  assert_eq(r.shadow.get(p), 4)
  assert_true(!r.shadow.address_is_poisoned(p + 3L))
  assert_true(r.shadow.address_is_poisoned(p + 4L))
  probe(r, p + 4L, 1, Read)
  assert_eq(last_kind(r), "use-after-poison")
}

///|
test "a stale over-aligned pointer cannot free a recycled live block" {
  let r = fresh("")
  let p = r.aligned_alloc(128L, 128L) catch { _ => 0L }
  let region = chunk_of(r, p).alloc_beg
  release(r, p)
  r.purge_quarantine()
  let q = alloc(r, 256L)
  // The plain allocation reuses the recycled over-aligned region, but its user
  // pointer sits at a different offset inside the same span.
  assert_eq(chunk_of(r, q).alloc_beg, region)
  assert_true(q != p)
  assert_true(r.owns(q))
  let before = r.reports().length()
  release(r, p)
  // The stale pointer must be rejected, not silently free the live block q.
  assert_true(r.reports().length() > before)
  assert_true(r.owns(q))
}

///|
test "unregister_thread drains its quarantine instead of discarding it" {
  let r = fresh("")
  let p = alloc(r, 32L)
  release(r, p)
  let tid = r.current_tid()
  let before = r.quarantine_count()
  assert_true(before > 0)
  r.unregister_thread(tid)
  // The cached chunk must survive in the global quarantine, not be dropped.
  assert_eq(r.quarantine_count(), before)
}

///|
test "realloc preserves the original over-alignment" {
  let r = fresh("")
  let p = r.aligned_alloc(128L, 128L) catch { _ => 0L }
  let q = r.realloc(p, 256L) catch { _ => 0L }
  assert_true(q != 0L)
  assert_eq(chunk_of(r, q).alignment, 128L)
  assert_eq(q % 128L, 0L)
  release(r, q)
}

///|
test "intra-object redzones report intra-object-overflow" {
  let r = fresh("")
  let p = alloc(r, 64L)
  r.poison_intra_object_region(p + 16L, 16L)
  probe(r, p + 20L, 4, Write)
  assert_eq(last_kind(r), "intra-object-overflow")
}

///|
test "an unmapped address reports SEGV rather than reading zero" {
  let r = fresh("")
  probe(r, 0x123456789L, 8, Read)
  assert_eq(last_kind(r), "SEGV")
}

///|
test "a negative size reports negative-size-param" {
  let r = fresh("")
  probe(r, 0x1000L, -1, Write)
  assert_eq(last_kind(r), "negative-size-param")
}

///|
test "halt_on_error raises AsanError carrying the report" {
  let r = runtime()
  r.reset()
  r.init_with("halt_on_error=1") catch {
    _ => ()
  }
  let p = alloc(r, 16L)
  let mut caught = false
  r.check_access(p + 16L, 1, Write) catch {
    AsanError(report) => {
      caught = true
      assert_eq(report.kind, HeapBufferOverflow)
      assert_true(report.text.contains("SUMMARY: AddressSanitizer"))
    }
    _ => ()
  }
  assert_true(caught)
}

///|
test "the error report callback sees every report" {
  let r = fresh("")
  let seen : Array[String] = []
  r.set_error_report_callback(report => seen.push(report.kind.name()))
  let p = alloc(r, 16L)
  probe(r, p + 16L, 1, Write)
  release(r, p)
  release(r, p)
  assert_eq(seen.length(), 2)
  assert_eq(seen[0], "heap-buffer-overflow")
  assert_eq(seen[1], "attempting double-free")
}

///|
test "suppressed kinds produce no report" {
  let r = fresh("suppress=heap-buffer-overflow")
  let p = alloc(r, 16L)
  probe(r, p + 16L, 1, Write)
  assert_eq(r.reports().length(), 0)
}

///|
test "deactivated runtime skips all checks" {
  let r = fresh("start_deactivated=1")
  let p = alloc(r, 16L)
  probe(r, p + 16L, 1, Write)
  assert_eq(r.reports().length(), 0)
  r.set_deactivated(false)
  probe(r, p + 16L, 1, Write)
  assert_eq(last_kind(r), "heap-buffer-overflow")
}

///|
test "poison_heap=0 leaves redzones addressable" {
  let r = fresh("poison_heap=0")
  let p = alloc(r, 16L)
  let chunk = chunk_of(r, p)
  assert_eq(r.shadow.get(chunk.alloc_beg), 0)
}

///|
test "report text carries the upstream structure" {
  let r = fresh("")
  r.push_frame("victim.mbt", 42, "victim")
  let p = alloc(r, 16L)
  probe(r, p + 16L, 8, Write)
  let text = r.reports()[0].text
  assert_true(text.contains("ERROR: AddressSanitizer: heap-buffer-overflow"))
  assert_true(text.contains("WRITE of size 8"))
  assert_true(text.contains("allocated by thread"))
  assert_true(text.contains("Shadow bytes around the buggy address"))
  assert_true(text.contains("SUMMARY: AddressSanitizer: heap-buffer-overflow"))
  assert_true(text.contains("victim.mbt:42"))
}

///|
test "describe_address distinguishes heap, stack, global and wild pointers" {
  let r = fresh("")
  let p = alloc(r, 16L)
  assert_true(r.describe_address(p).contains("allocated"))
  assert_true(r.describe_address(p + 16L).contains("allocated"))
  assert_true(r.describe_address(SHADOW_GAP_BEG).contains("shadow gap"))
  assert_true(r.describe_address(0x1L).contains("wild"))
  let g = r.register_global({
    name: "glob",
    module: "m",
    size: 16L,
    file: "a.mbt",
    line: 1,
  }) catch {
    _ => panic()
  }
  assert_true(r.describe_address(g.beg).contains("glob"))
  let frame = r.stack_allocate([("v", 16L)], "fn", "s.mbt", 3) catch {
    _ => panic()
  }
  let v = addr_of(r, frame, "v")
  assert_true(r.describe_address(v).contains("stack"))
}

///|
test "find_chunk locates interior and redzone addresses" {
  let r = fresh("")
  let p = alloc(r, 64L)
  let chunk = chunk_of(r, p)
  assert_true(r.find_chunk(p + 32L) is Some(_))
  assert_true(r.find_chunk(chunk.alloc_beg) is Some(_))
  assert_true(r.find_chunk(chunk.alloc_end - 1L) is Some(_))
  assert_true(r.find_chunk(chunk.alloc_end) is None)
}

///|
test "statistics track allocation and free activity" {
  let r = fresh("")
  let p = alloc(r, 16L)
  let q = alloc(r, 32L)
  assert_eq(r.stats().n_malloc, 2L)
  assert_eq(r.stats().live_bytes, 48L)
  release(r, p)
  assert_eq(r.stats().n_free, 1L)
  assert_eq(r.stats().live_bytes, 32L)
  assert_true(r.stats().peak_live_bytes >= 48L)
  release(r, q)
  assert_eq(r.stats().live_bytes, 0L)
}

///|
test "portable memory reads and writes round-trip little endian" {
  let r = fresh("")
  let p = alloc(r, 16L)
  r.checked_write(p, 8, 0x1122334455667788L) catch {
    _ => ()
  }
  let value = r.checked_read(p, 8) catch { _ => 0L }
  assert_eq(value, 0x1122334455667788L)
  assert_eq(r.mem.read8(p), 0x88)
  assert_eq(r.mem.read8(p + 7L), 0x11)
}

///|
test "checked reads refuse poisoned bytes" {
  let r = fresh("")
  let p = alloc(r, 16L)
  let value = r.checked_read(p + 16L, 8) catch { _ => -1L }
  assert_eq(value, 0L)
  assert_eq(last_kind(r), "heap-buffer-overflow")
}
