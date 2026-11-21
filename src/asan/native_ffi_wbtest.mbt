// Whitebox tests for the real-memory FFI bridge.
//
// These only run on the `native` and `llvm` targets, where C interop can hand
// the sanitizer genuine process addresses; see the `targets` block in moon.pkg.

///|
fn native_rt(options : String) -> Runtime {
  let r = Runtime::new(Native)
  let text = if options == "" {
    "halt_on_error=0"
  } else {
    "halt_on_error=0:\{options}"
  }
  r.init_with(text) catch {
    _ => ()
  }
  r
}

///|
fn native_alloc(rt : Runtime, size : Int64) -> Int64 {
  rt.allocate(size, Malloc) catch {
    _ => 0L
  }
}

///|
fn native_store(rt : Runtime, addr : Int64, value : Int64) -> Unit {
  rt.store8(addr, value) catch {
    _ => ()
  }
}

///|
fn native_release(rt : Runtime, ptr : Int64) -> Unit {
  rt.free(ptr) catch {
    _ => ()
  }
}

///|
fn native_last_kind(rt : Runtime) -> String {
  let reports = rt.reports()
  if reports.length() == 0 {
    ""
  } else {
    reports[reports.length() - 1].kind.name()
  }
}

///|
/// Allocate and stash the pointer in native memory, so the only copy of it
/// lives in a buffer the caller controls.
fn allocate_into_buffer(rt : Runtime, buffer : Int64) -> Unit {
  let p = native_alloc(rt, 64L)
  @nativemem.write(buffer, 8, p)
}

///|
test "native primitives reach real process memory" {
  let p = @nativemem.malloc(64L)
  assert_true(p != 0L)
  @nativemem.write(p, 8, 0x1122334455667788L)
  assert_eq(@nativemem.read(p, 8), 0x1122334455667788L)
  @nativemem.fill(p, 0x5a, 64L)
  assert_eq(@nativemem.read(p, 8), 0x5a5a5a5a5a5a5a5aL)
  @nativemem.free(p)
}

///|
test "native calloc, realloc, copy and move" {
  let a = @nativemem.calloc(8L, 8L)
  assert_true(a != 0L)
  assert_eq(@nativemem.read(a, 8), 0L)
  assert_true(@nativemem.usable_size(a) >= 64L)
  @nativemem.write(a, 8, 111L)
  let b = @nativemem.malloc(64L)
  assert_true(b != 0L)
  @nativemem.copy(b, a, 8L)
  assert_eq(@nativemem.read(b, 8), 111L)
  @nativemem.move(b + 4L, b, 8L)
  assert_eq(@nativemem.read(b + 4L, 8), 111L)
  let before = @nativemem.read(b, 8)
  let grown = @nativemem.realloc(b, 256L)
  assert_true(grown != 0L)
  assert_eq(@nativemem.read(grown, 8), before)
  @nativemem.free(grown)
  @nativemem.free(a)
}

///|
test "aligned native allocations respect their alignment" {
  let p = @nativemem.aligned_alloc(64L, 128L)
  assert_true(p != 0L)
  assert_eq(p % 64L, 0L)
  @nativemem.write(p, 8, 7L)
  assert_eq(@nativemem.read(p, 8), 7L)
  @nativemem.aligned_free(p)
}

///|
test "process introspection reflects the running process" {
  assert_true(@nativemem.available())
  assert_true(@nativemem.page_size() >= 4096L)
  assert_true(@nativemem.getpid() > 0L)
  assert_true(@nativemem.tid() != 0L)
  let sp = @nativemem.sp()
  assert_true(sp != 0L)
  assert_true(@nativemem.fp() != 0L)
  let lo = @nativemem.stack_lo()
  let hi = @nativemem.stack_hi()
  assert_true(hi > lo)
  assert_true(sp >= lo && sp < hi)
  assert_true(@nativemem.probe(sp))
  assert_true(!@nativemem.probe(0L))
  @nativemem.sleep(0L)
  let buf = @nativemem.malloc(256L)
  assert_true(buf != 0L)
  assert_true(@nativemem.cmdline(buf, 256L) >= 0L)
  @nativemem.free(buf)
}

///|
test "reserved address space is inaccessible and releasable" {
  let size = 1L << 20
  let p = @nativemem.reserve(0L, size)
  assert_true(p != 0L)
  assert_true(!@nativemem.probe(p))
  assert_true(@nativemem.release(p, size))
}

///|
test "native runtime hands out genuine process memory" {
  let rt = native_rt("")
  assert_true(rt.mem.mode() is Native)
  let p = native_alloc(rt, 32L)
  assert_true(p != 0L)
  assert_true(@nativemem.probe(p))
  match rt.chunk_at(p) {
    Some(chunk) => {
      assert_eq(chunk.user_beg, p)
      assert_eq(chunk.user_size, 32L)
      assert_true(chunk.alloc_beg < p)
      assert_eq(chunk.alloc_beg % 16L, 0L)
    }
    None => panic()
  }
  // Stores go to the real bytes C interop can read.
  native_store(rt, p, 0x1122334455667788L)
  assert_eq(@nativemem.read(p, 8), 0x1122334455667788L)
  assert_eq(rt.shadow.get(p), 0)
  assert_eq(rt.shadow.get(p + 32L), HEAP_RIGHT_REDZONE_MAGIC)
}

///|
test "native runtime reports redzone overflows on real addresses" {
  let rt = native_rt("")
  let p = native_alloc(rt, 32L)
  assert_true(p != 0L)
  native_store(rt, p + 32L, 1L)
  assert_eq(native_last_kind(rt), "heap-buffer-overflow")
  assert_eq(rt.reports().length(), 1)
  assert_eq(rt.reports()[0].addr, p + 32L)
  native_store(rt, p - 8L, 1L)
  assert_eq(native_last_kind(rt), "heap-buffer-underflow")
}

///|
test "native free poisons and quarantines real memory" {
  let rt = native_rt("")
  let p = native_alloc(rt, 48L)
  assert_true(p != 0L)
  native_release(rt, p)
  assert_eq(rt.shadow.get(p), HEAP_FREE_MAGIC)
  assert_eq(rt.quarantine_count(), 1)
  native_store(rt, p, 1L)
  assert_eq(native_last_kind(rt), "heap-use-after-free")
  // The physical bytes survive the free; only the shadow changed.
  assert_true(@nativemem.probe(p))
}

///|
test "large native chunks are returned to the system allocator" {
  let rt = native_rt("")
  let p = native_alloc(rt, 200000L)
  assert_true(p != 0L)
  native_store(rt, p, 9L)
  assert_eq(@nativemem.read(p, 8), 9L)
  native_release(rt, p)
  rt.purge_quarantine()
  assert_eq(rt.quarantine_count(), 0)
  assert_eq(rt.shadow.get(p), 0)
  let again = native_alloc(rt, 200000L)
  assert_true(again != 0L)
  native_store(rt, again, 11L)
  assert_eq(@nativemem.read(again, 8), 11L)
  native_release(rt, again)
  rt.purge_quarantine()
}

///|
test "native aligned allocations are honoured by the sanitized heap" {
  let rt = native_rt("")
  let p = rt.allocate(24L, Malloc, alignment=64L) catch { _ => 0L }
  assert_true(p != 0L)
  assert_eq(p % 64L, 0L)
  native_store(rt, p, 5L)
  assert_eq(@nativemem.read(p, 8), 5L)
  native_release(rt, p)
}

///|
test "native leak check scans root regions through real memory" {
  // `use_stacks=0` turns the thread-stack scan off, so the ONLY root that can
  // keep the block alive is the registered root region -- which is what this
  // test is about.
  //
  // With the stack scan on, the block stays reachable whenever the compiler
  // happens to leave the pointer in a stack slot, and the expectation below
  // turns into a coin flip that depends on the shape of the test binary. It
  // passed in the standalone repository and failed here only because merging
  // ten modules into one changed the binary, not because the detector
  // misbehaved: a pointer that really is on the stack really is a root.
  let rt = native_rt("use_stacks=0")
  let root = @nativemem.malloc(8L)
  assert_true(root != 0L)
  allocate_into_buffer(rt, root)
  rt.lsan_register_root_region(root, 8L, name="native root")
  let reachable = rt.do_leak_check() catch { _ => panic() }
  assert_eq(reachable.leaks.length(), 0)
  rt.lsan_unregister_root_region(root, 8L)
  let leaked = rt.do_leak_check() catch { _ => panic() }
  assert_eq(leaked.leaks.length(), 1)
  assert_true(leaked.leaks[0].direct)
  assert_eq(leaked.leaks[0].size, 64)
  @nativemem.free(root)
}

///|
test "native memory is visible through the runtime's own accessors" {
  let rt = native_rt("")
  let p = rt.allocate(16L, Malloc, zeroed=true) catch { _ => 0L }
  assert_true(p != 0L)
  rt.mem.write_bytes(p, FixedArray::from_array([b'a', b'b', b'c', b'\x00'][:]))
  assert_eq(rt.strlen(p), 3L)
  let bytes = rt.loadN(p, 3L)
  assert_eq(bytes[0], b'a')
  assert_eq(bytes[2], b'c')
  native_release(rt, p)
}

///|
test "native memory availability is reported" {
  assert_true(native_memory_available())
}

///|
test "native fake stack slots are poisoned after release" {
  let rt = native_rt("detect_stack_use_after_return=1")
  let slot = rt.stack_malloc(20, 0L)
  assert_true(slot != 0L)
  assert_eq(rt.stack_frame_count(), 1)
  assert_true(!rt.shadow.address_is_poisoned(slot))
  rt.stack_free(slot, 0L)
  assert_true(rt.shadow.address_is_poisoned(slot))
  match rt.stack_frames.get(slot) {
    Some(frame) => assert_true(frame.returned)
    None => panic()
  }
}

///|
test "native alloca redzones are poisoned in the shadow" {
  let rt = native_rt("")
  let region = @nativemem.aligned_alloc(16L, 256L)
  assert_true(region != 0L)
  let buf = region + 32L
  rt.alloca_poison(buf, 64L)
  assert_eq(rt.shadow.get(buf - 32L), 0xca)
  assert_eq(rt.shadow.get(buf + 64L), 0xcb)
  assert_true(!rt.shadow.address_is_poisoned(buf))
  assert_true(!rt.shadow.address_is_poisoned(buf + 63L))
  rt.allocas_unpoison(region + 128L, region)
  assert_true(!rt.shadow.address_is_poisoned(buf - 1L))
  @nativemem.aligned_free(region)
}
