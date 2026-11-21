// Blackbox tests for the public `__asan_*` / `__sanitizer_*` / `__lsan_*`
// interface and for `ASAN_OPTIONS` handling.

///|
/// Reset the process-wide runtime and apply `halt_on_error=0` plus `opts`.
fn new_rt(opts : String) -> @asan.Runtime {
  let rt = @asan.runtime()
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
fn grab(size : Int64) -> Int64 {
  @asan.asan_malloc(size) catch {
    _ => panic()
  }
}

///|
fn release(ptr : Int64) -> Unit {
  @asan.asan_free(ptr) catch {
    _ => ()
  }
}

///|
fn last_report(rt : @asan.Runtime) -> @asan.ErrorReport {
  let reports = rt.reports()
  if reports.length() == 0 {
    panic()
  }
  reports[reports.length() - 1]
}

///|
fn last_kind(rt : @asan.Runtime) -> String {
  last_report(rt).kind.name()
}

///|
fn store_raises(addr : Int64) -> Bool {
  @asan.__asan_store1(addr, 1) catch {
    _ => return true
  }
  false
}

///|
fn parse_raises(text : String) -> Bool {
  let opts = @asan.Options::parse(text) catch { _ => return true }
  ignore(opts)
  false
}

///|
test "the interface version matches compiler-rt v6" {
  assert_eq(@asan.__asan_version_mismatch_check_v6(), 6)
}

///|
test "__asan_init is idempotent" {
  let rt = new_rt("")
  @asan.__asan_init() catch {
    _ => ()
  }
  assert_true(rt.is_initialized())
  @asan.__asan_init() catch {
    _ => ()
  }
  assert_true(rt.is_initialized())
}

///|
test "malloc hands out an addressable region with poisoned redzones" {
  let rt = new_rt("")
  let p = grab(32L)
  assert_true(!@asan.__asan_address_is_poisoned(p))
  assert_true(!@asan.__asan_address_is_poisoned(p + 31L))
  assert_true(@asan.__asan_address_is_poisoned(p + 32L))
  assert_eq(@asan.__asan_region_is_poisoned(p, 32L), 0L)
  release(p)
  assert_true(@asan.__asan_address_is_poisoned(p))
  assert_eq(rt.reports().length(), 0)
}

///|
test "poison and unpoison a memory region" {
  let rt = new_rt("")
  let p = grab(64L)
  @asan.__asan_poison_memory_region(p + 16L, 16L)
  assert_true(@asan.__asan_address_is_poisoned(p + 16L))
  assert_eq(@asan.__asan_region_is_poisoned(p, 64L), p + 16L)
  @asan.__asan_unpoison_memory_region(p + 16L, 16L)
  assert_true(!@asan.__asan_address_is_poisoned(p + 16L))
  assert_eq(@asan.__asan_region_is_poisoned(p, 64L), 0L)
  assert_eq(rt.reports().length(), 0)
  release(p)
}

///|
test "shadow address translation follows the 1:8 mapping" {
  let _ = new_rt("")
  let p = grab(16L)
  assert_eq(@asan.__asan_get_shadow_address(p), (p >> 3) + 0x7fff8000L)
  release(p)
}

///|
test "checked loads and stores round-trip" {
  let _ = new_rt("")
  let p = grab(32L)
  @asan.__asan_store1(p, 0x12)
  assert_eq(@asan.__asan_load1(p), 0x12)
  @asan.__asan_store2(p + 2L, 0x3456)
  assert_eq(@asan.__asan_load2(p + 2L), 0x3456)
  @asan.__asan_store4(p + 4L, 0x789abcde)
  assert_eq(@asan.__asan_load4(p + 4L), 0x789abcde)
  @asan.__asan_store8(p + 8L, 0x1122334455667788L)
  assert_eq(@asan.__asan_load8(p + 8L), 0x1122334455667788L)
  @asan.__asan_store16(p + 16L, 0x0102030405060708L)
  assert_eq(@asan.__asan_load16(p + 16L), 0x0102030405060708L)
  let bytes : FixedArray[Byte] = FixedArray::make(4, b'\x00')
  bytes[0] = b'\xaa'
  bytes[3] = b'\xbb'
  @asan.__asan_storeN(p + 24L, bytes)
  let back = @asan.__asan_loadN(p + 24L, 4L)
  assert_eq(back[0].to_int(), 0xaa)
  assert_eq(back[3].to_int(), 0xbb)
  release(p)
}

///|
test "an out-of-bounds store is reported as heap-buffer-overflow" {
  let rt = new_rt("")
  let p = grab(16L)
  @asan.__asan_store4(p + 16L, 7)
  let report = last_report(rt)
  assert_eq(report.kind.name(), "heap-buffer-overflow")
  assert_eq(report.addr, p + 16L)
  assert_eq(report.access_size, 4)
  assert_eq(report.access.to_string(), "write")
  release(p)
}

///|
test "a use-after-free load is reported" {
  let rt = new_rt("")
  rt.push_frame("demo.mbt", 20, "allocate_and_release")
  let p = grab(24L)
  release(p)
  rt.pop_frame()
  ignore(@asan.__asan_load1(p))
  let report = last_report(rt)
  assert_eq(report.kind.name(), "heap-use-after-free")
  assert_true(report.text.contains("freed by thread"))
}

///|
test "reports render in compiler-rt's layout" {
  let rt = new_rt("")
  rt.push_frame("demo.mbt", 30, "allocate_buffer")
  let p = grab(8L)
  rt.pop_frame()
  @asan.__asan_store1(p + 8L, 1)
  let report = last_report(rt)
  assert_true(
    report.text.contains("ERROR: AddressSanitizer: heap-buffer-overflow"),
  )
  assert_true(report.text.contains("WRITE of size 1"))
  assert_true(report.text.contains("is located"))
  assert_true(report.text.contains("allocated by thread"))
  assert_true(report.text.contains("Shadow bytes around the buggy address"))
  assert_true(report.text.contains("SUMMARY: AddressSanitizer"))
  assert_true(report.address_description.contains("bytes after"))
  release(p)
}

///|
test "halt_on_error makes violations raise" {
  let rt = new_rt("halt_on_error=1")
  let p = grab(8L)
  assert_true(store_raises(p + 8L))
  assert_eq(rt.reports().length(), 1)
  assert_eq(last_kind(rt), "heap-buffer-overflow")
}

///|
test "the error callback receives every report" {
  let rt = new_rt("")
  let kinds : Array[String] = []
  @asan.__asan_set_error_report_callback(fn(report) {
    kinds.push(report.kind.name())
  })
  let p = grab(8L)
  @asan.__asan_store1(p + 8L, 1)
  assert_eq(kinds.length(), 1)
  assert_eq(kinds[0], "heap-buffer-overflow")
  release(p)
}

///|
test "the death callback runs before halting" {
  let _ = new_rt("halt_on_error=1")
  let calls : Array[Unit] = []
  @asan.__asan_set_death_callback(fn() { calls.push(()) })
  let p = grab(8L)
  assert_true(store_raises(p + 8L))
  assert_eq(calls.length(), 1)
}

///|
test "calloc returns zeroed memory" {
  let _ = new_rt("")
  let p = @asan.asan_calloc(16L, 4L) catch { _ => panic() }
  assert_eq(@asan.__asan_load8(p), 0L)
  assert_eq(@asan.__asan_load8(p + 56L), 0L)
  release(p)
}

///|
test "realloc preserves contents and grows the region" {
  let _ = new_rt("")
  let p = grab(8L)
  @asan.__asan_store8(p, 0x1122334455667788L)
  let q = @asan.asan_realloc(p, 128L) catch { _ => panic() }
  assert_eq(@asan.__asan_load8(q), 0x1122334455667788L)
  assert_true(!@asan.__asan_address_is_poisoned(q + 127L))
  release(q)
}

///|
test "freeing a non-malloc pointer is reported" {
  let rt = new_rt("")
  let p = grab(32L)
  @asan.asan_free(p + 8L) catch {
    _ => ()
  }
  assert_eq(
    last_kind(rt),
    "attempting free on address which was not malloc()-ed",
  )
  release(p)
}

///|
test "globals get redzones and overflowing them is reported" {
  let rt = new_rt("")
  let specs : Array[@asan.GlobalSpec] = [
    { name: "counter", module: "app", size: 16L, file: "app.mbt", line: 3, },
  ]
  let descs = @asan.__asan_register_globals(specs) catch { _ => panic() }
  assert_eq(descs.length(), 1)
  let g = descs[0]
  assert_true(!@asan.__asan_address_is_poisoned(g.beg))
  assert_true(@asan.__asan_address_is_poisoned(g.beg + 16L))
  @asan.__asan_store1(g.beg + 16L, 1)
  assert_eq(last_kind(rt), "global-buffer-overflow")
  @asan.__asan_unregister_globals(g.beg)
}

///|
test "mismatched global registrations are ODR violations" {
  let rt = new_rt("detect_odr_violation=2")
  let first : Array[@asan.GlobalSpec] = [
    { name: "table", module: "app", size: 8L, file: "a.mbt", line: 1, },
  ]
  let second : Array[@asan.GlobalSpec] = [
    { name: "table", module: "app", size: 16L, file: "b.mbt", line: 1, },
  ]
  let a = @asan.__asan_register_globals(first) catch { _ => panic() }
  let b = @asan.__asan_register_globals(second) catch { _ => panic() }
  assert_eq(last_kind(rt), "odr-violation")
  @asan.__asan_unregister_globals(a[0].beg)
  @asan.__asan_unregister_globals(b[0].beg)
}

///|
test "fake stack slots can be taken and located" {
  let _ = new_rt("detect_stack_use_after_return=1")
  let fake = @asan.__asan_stack_malloc_1(0L)
  assert_true(fake != 0L)
  let base = @asan.__asan_get_current_fake_stack()
  assert_true(base != 0L)
  assert_true(@asan.__asan_addr_is_in_fake_stack(base, fake) >= 0)
  @asan.__asan_stack_free_n(fake, 0L)
}

///|
test "fake stacks stay disabled by default" {
  let _ = new_rt("")
  assert_eq(@asan.__asan_stack_malloc_1(0L), 0L)
  assert_eq(@asan.__asan_get_current_fake_stack(), 0L)
}

///|
test "container annotations report container-overflow" {
  let rt = new_rt("")
  let p = grab(64L)
  @asan.__sanitizer_annotate_contiguous_container(p, p + 64L, p, p + 32L) catch {
    _ => ()
  }
  assert_eq(
    @asan.__sanitizer_contiguous_container_find_bad_address(p, p + 32L, p + 64L),
    0L,
  )
  @asan.__asan_store1(p + 32L, 1)
  let report = last_report(rt)
  assert_eq(report.kind.name(), "container-overflow")
  assert_eq(report.addr, p + 32L)
  let before = rt.reports().length()
  @asan.__sanitizer_annotate_contiguous_container(p, p + 64L, p + 32L, p + 64L) catch {
    _ => ()
  }
  @asan.__asan_store1(p + 32L, 1)
  assert_eq(rt.reports().length(), before)
  release(p)
}

///|
test "intra-object poison is reported" {
  let rt = new_rt("")
  let p = grab(64L)
  @asan.__sanitizer_poison_intra_object_region(p + 16L, 16L)
  assert_true(@asan.__asan_address_is_poisoned(p + 16L))
  ignore(@asan.__asan_load1(p + 16L))
  assert_eq(last_kind(rt), "intra-object-overflow")
  let before = rt.reports().length()
  @asan.__sanitizer_unpoison_intra_object_region(p + 16L, 16L)
  ignore(@asan.__asan_load1(p + 16L))
  assert_eq(rt.reports().length(), before)
  release(p)
}

///|
test "print_stack_trace renders the current frames" {
  let rt = new_rt("")
  rt.push_frame("demo.mbt", 12, "demo_function")
  let text = @asan.__sanitizer_print_stack_trace()
  rt.pop_frame()
  assert_true(text.contains("demo_function"))
  assert_true(text.contains("demo.mbt"))
}

///|
test "the report path is stored in the options" {
  let rt = new_rt("")
  @asan.__sanitizer_set_report_path("asan.log")
  assert_eq(rt.options().log_path, "asan.log")
}

///|
test "the lsan interface detects leaks" {
  let _ = new_rt("")
  let p = grab(48L)
  let report = @asan.__lsan_do_leak_check() catch { _ => panic() }
  assert_eq(report.leaks.length(), 1)
  assert_eq(report.leaks[0].addr, p)
  assert_eq(report.total_bytes, 48)
  @asan.__lsan_disable()
  assert_true(@asan.__lsan_is_turned_off())
  let silent = @asan.__lsan_do_leak_check() catch { _ => panic() }
  assert_eq(silent.leaks.length(), 0)
  @asan.__lsan_enable()
  assert_true(!@asan.__lsan_is_turned_off())
  release(p)
}

///|
test "at_exit runs once and is safe to repeat" {
  let _ = new_rt("")
  ignore(grab(8L))
  @asan.__asan_at_exit() catch {
    _ => ()
  }
  @asan.__asan_at_exit() catch {
    _ => ()
  }
}

///|
test "the current thread id is usable" {
  let rt = new_rt("")
  assert_eq(@asan.__asan_get_current_thread_id(), rt.current_tid())
  assert_true(@asan.__asan_get_current_thread_id() >= 0)
}

///|
test "deactivation suspends checks" {
  let rt = new_rt("")
  let p = grab(8L)
  rt.set_deactivated(true)
  assert_true(rt.is_deactivated())
  @asan.__asan_store1(p + 8L, 1)
  assert_eq(rt.reports().length(), 0)
  rt.set_deactivated(false)
  assert_true(!rt.is_deactivated())
  release(p)
}

///|
test "describe_address names the heap region" {
  let _ = new_rt("")
  let p = grab(32L)
  let text = @asan.__asan_describe_address(p + 8L)
  assert_true(text.contains("bytes inside of 32-byte"))
  assert_true(text.contains("allocated region"))
  assert_true(@asan.__asan_print_shadow_memory(p).contains("Shadow"))
  release(p)
}

///|
test "options parse their defaults" {
  let opts = @asan.Options::default()
  assert_eq(opts.redzone, 16)
  assert_eq(opts.max_redzone, 2048)
  assert_eq(opts.quarantine_size_mb, 256)
  assert_eq(opts.thread_local_quarantine_size_kb, 1024)
  assert_true(opts.halt_on_error)
  assert_true(opts.detect_leaks)
  assert_true(opts.poison_heap)
  assert_true(opts.poison_stack)
  assert_true(opts.replace_str)
  assert_true(opts.detect_container_overflow)
  assert_eq(opts.min_uar_stack_size_log, 20)
  assert_eq(opts.max_uar_stack_size_log, 20)
  assert_eq(opts.log_path, "stderr")
}

///|
test "options parse a colon separated string" {
  let opts = @asan.Options::parse(
    "redzone=32:max_redzone=4096:quarantine_size_mb=64:detect_leaks=0:verbosity=2:log_path=/tmp/asan.log",
  )
  assert_eq(opts.redzone, 32)
  assert_eq(opts.max_redzone, 4096)
  assert_eq(opts.quarantine_size_mb, 64)
  assert_true(!opts.detect_leaks)
  assert_eq(opts.verbosity, 2)
  assert_eq(opts.log_path, "/tmp/asan.log")
}

///|
test "a bare flag means true" {
  let opts = @asan.Options::parse("start_deactivated")
  assert_true(opts.start_deactivated)
  let off = @asan.Options::parse("start_deactivated=0")
  assert_true(!off.start_deactivated)
}

///|
test "boolean spellings are accepted" {
  let a = @asan.Options::parse("detect_leaks=yes")
  assert_true(a.detect_leaks)
  let b = @asan.Options::parse("detect_leaks=off")
  assert_true(!b.detect_leaks)
  let c = @asan.Options::parse("detect_leaks=true")
  assert_true(c.detect_leaks)
  let d = @asan.Options::parse("detect_leaks=false")
  assert_true(!d.detect_leaks)
}

///|
test "unknown flags are rejected" {
  assert_true(parse_raises("not_a_real_flag=1"))
  assert_true(parse_raises("redzone=abc"))
  assert_true(parse_raises("detect_leaks=maybe"))
}

///|
test "validation rejects impossible configurations" {
  assert_true(parse_raises("redzone=8"))
  assert_true(parse_raises("redzone=64:max_redzone=32"))
  assert_true(parse_raises("max_redzone=131072"))
  assert_true(parse_raises("quarantine_size_mb=-1"))
  assert_true(
    parse_raises("min_uar_stack_size_log=30:max_uar_stack_size_log=30"),
  )
  assert_true(parse_raises("min_uar_stack_size_log=8"))
}

///|
test "quarantine sizes convert to bytes" {
  let opts = @asan.Options::default()
  assert_eq(opts.quarantine_bytes(), 268435456L)
  assert_eq(opts.thread_local_quarantine_bytes(), 1048576L)
  let big = @asan.Options::parse("quarantine_size=16777216")
  assert_eq(big.quarantine_bytes(), 16777216L)
}

///|
test "suppression lists gate reports" {
  let leaky = @asan.Options::parse(
    "suppressions=leaky_fn,other_fn:print_suppressions=1",
  )
  assert_eq(leaky.leak_suppressions.length(), 2)
  assert_true(leaky.print_suppressions)
  let opts = @asan.Options::parse(
    "suppress=heap-buffer-overflow:suppress=heap-use-after-free",
  )
  assert_true(opts.is_suppressed(@asan.HeapBufferOverflow))
  assert_true(opts.is_suppressed(@asan.HeapUseAfterFree))
  assert_true(!opts.is_suppressed(@asan.StackBufferOverflow))
  let wildcard = @asan.Options::parse("suppress=*")
  assert_true(wildcard.is_suppressed(@asan.StackBufferOverflow))
  let rt = new_rt("suppress=heap-buffer-overflow")
  let p = grab(8L)
  @asan.__asan_store1(p + 8L, 1)
  assert_eq(rt.reports().length(), 0)
  release(p)
}

///|
test "set reports unknown keys without raising" {
  let opts = @asan.Options::default()
  assert_true(!opts.set("not_a_flag", "1"))
  assert_true(opts.set("verbosity", "3"))
  assert_eq(opts.verbosity, 3)
}

///|
test "apply keeps earlier settings and the help text lists flags" {
  let opts = @asan.Options::parse("redzone=32:max_redzone=64")
  opts.apply("redzone=48") catch {
    _ => ()
  }
  assert_eq(opts.redzone, 48)
  assert_eq(opts.max_redzone, 64)
  let help = @asan.Options::help_text()
  assert_true(help.contains("ASAN_OPTIONS"))
  assert_true(help.contains("quarantine_size_mb"))
  assert_true(help.contains("detect_leaks"))
}

///|
test "runtime initialisation reads ASAN_OPTIONS" {
  let rt = @asan.runtime()
  rt.reset()
  rt.init_with("redzone=128:max_redzone=512") catch {
    _ => ()
  }
  assert_true(rt.is_initialized())
  assert_eq(rt.options().redzone, 128)
  assert_eq(rt.options().max_redzone, 512)
}

///|
fn has_leak_of_size(report : @asan.LeakReport, size : Int32) -> Bool {
  for record in report.leaks {
    if record.size == size {
      return true
    }
  }
  false
}

///|
/// Allocate `size` bytes and park the only pointer in `root`, so the chunk is
/// reachable only through a scannable root region.
fn allocate_pointer_into(root : Int64, size : Int64) -> Unit {
  let p = grab(size)
  @asan.runtime().memory().write(root, 8, p)
}

///|
test "__asan_option_detect_stack_use_after_return follows the option" {
  let _ = new_rt("")
  assert_eq(@asan.__asan_option_detect_stack_use_after_return(), 0)
  let _ = new_rt("detect_stack_use_after_return=1")
  assert_eq(@asan.__asan_option_detect_stack_use_after_return(), 1)
}

///|
test "__asan_stack_free_n poisons a detached frame for use-after-return" {
  let rt = new_rt("detect_stack_use_after_return=1")
  let slot = @asan.__asan_stack_malloc_2(0L)
  assert_true(slot != 0L)
  assert_eq(rt.stack_frame_count(), 1)
  @asan.__asan_store4(slot, 7)
  assert_true(!@asan.__asan_address_is_poisoned(slot))
  @asan.__asan_stack_free_n(slot, 0L)
  assert_true(@asan.__asan_address_is_poisoned(slot))
  @asan.__asan_store1(slot, 1) catch {
    _ => ()
  }
  assert_eq(last_kind(rt), "stack-use-after-return")
}

///|
test "__asan_handle_no_return unpoisons live frames" {
  let rt = new_rt("")
  let frame = rt.stack_allocate([("buf", 16L)], "victim", "t.mbt", 3) catch {
    _ => panic()
  }
  assert_true(@asan.__asan_address_is_poisoned(frame.base))
  @asan.__asan_handle_no_return()
  assert_true(!@asan.__asan_address_is_poisoned(frame.base))
  @asan.__asan_store1(frame.base + 32L, 1)
  assert_eq(rt.reports().length(), 0)
}

///|
test "__asan_set_shadow_* writes raw magics" {
  let rt = new_rt("")
  let p = grab(64L)
  @asan.__asan_set_shadow_fa(p, 16L)
  assert_eq(rt.shadow().get(p), 0xfa)
  @asan.__asan_set_shadow_00(p, 16L)
  assert_eq(rt.shadow().get(p), 0)
  @asan.__asan_set_shadow_fd(p + 16L, 16L)
  assert_eq(rt.shadow().get(p + 16L), 0xfd)
  release(p)
}

///|
test "report_loadN and report_storeN carry the access kind" {
  let rt = new_rt("")
  let p = grab(8L)
  release(p)
  @asan.__asan_report_load1(p) catch {
    _ => ()
  }
  assert_eq(last_report(rt).access.to_string(), "read")
  assert_eq(last_kind(rt), "heap-use-after-free")
  @asan.__asan_report_store1(p) catch {
    _ => ()
  }
  assert_eq(last_report(rt).access.to_string(), "write")
}

///|
test "allocation and free stacks are retrievable by address" {
  let rt = new_rt("")
  rt.push_frame("alloc.mbt", 10, "make_buffer")
  let p = grab(32L)
  rt.pop_frame()
  let (alloc, alloc_tid) = @asan.__asan_get_alloc_stack(p, 8)
  assert_eq(alloc.length(), 1)
  assert_eq(alloc[0].function, "make_buffer")
  assert_eq(alloc_tid, @asan.__asan_get_current_thread_id())
  let (freed_before, _) = @asan.__asan_get_free_stack(p, 8)
  assert_eq(freed_before.length(), 0)
  rt.push_frame("free.mbt", 20, "drop_buffer")
  release(p)
  rt.pop_frame()
  let (freed_after, _) = @asan.__asan_get_free_stack(p, 8)
  assert_eq(freed_after.length(), 1)
  assert_eq(freed_after[0].function, "drop_buffer")
  let (unknown, unknown_tid) = @asan.__asan_get_alloc_stack(0x1234L, 8)
  assert_eq(unknown.length(), 0)
  assert_eq(unknown_tid, -1)
}

///|
test "__asan_memcpy / memmove / memset round-trip and check bounds" {
  let rt = new_rt("")
  let a = grab(32L)
  let b = grab(32L)
  ignore(@asan.__asan_memset(a, 0x41, 8L))
  assert_eq(@asan.__asan_load8(a), 0x4141414141414141L)
  ignore(@asan.__asan_memcpy(b, a, 8L))
  assert_eq(@asan.__asan_load8(b), 0x4141414141414141L)
  ignore(@asan.__asan_memmove(a + 1L, a, 7L))
  let before = rt.reports().length()
  ignore(@asan.__asan_memcpy(b, a, 40L))
  assert_true(rt.reports().length() > before)
  assert_eq(last_kind(rt), "heap-buffer-overflow")
  release(a)
  release(b)
}

///|
test "poison_stack_memory and unpoison_stack_memory work on raw ranges" {
  let rt = new_rt("")
  let p = grab(64L)
  @asan.__asan_poison_stack_memory(p, 32L)
  assert_true(@asan.__asan_address_is_poisoned(p))
  @asan.__asan_store1(p, 1)
  assert_eq(last_kind(rt), "stack-buffer-overflow")
  @asan.__asan_unpoison_stack_memory(p, 32L)
  assert_true(!@asan.__asan_address_is_poisoned(p))
  release(p)
}

///|
test "dynamic alloca poisoning uses the alloca magics" {
  let rt = new_rt("")
  let region = grab(256L)
  let buf = region + 32L
  @asan.__asan_alloca_poison(buf, 64L)
  assert_eq(rt.shadow().get(buf - 32L), 0xca)
  assert_eq(rt.shadow().get(buf + 64L), 0xcb)
  assert_true(!@asan.__asan_address_is_poisoned(buf))
  assert_true(!@asan.__asan_address_is_poisoned(buf + 63L))
  @asan.__asan_store1(buf - 1L, 1)
  assert_eq(last_kind(rt), "dynamic-stack-buffer-overflow")
  @asan.__asan_store1(buf + 64L, 1)
  assert_eq(last_kind(rt), "dynamic-stack-buffer-overflow")
  @asan.__asan_allocas_unpoison(region + 128L, region)
  assert_true(!@asan.__asan_address_is_poisoned(buf - 1L))
  release(region)
}

///|
test "double-ended container annotations poison both edges" {
  let rt = new_rt("")
  let p = grab(64L)
  @asan.__sanitizer_annotate_double_ended_contiguous_container(
    p,
    p + 64L,
    p,
    p + 64L,
    p + 16L,
    p + 48L,
  ) catch {
    _ => ()
  }
  assert_true(@asan.__asan_address_is_poisoned(p))
  assert_true(!@asan.__asan_address_is_poisoned(p + 16L))
  assert_true(!@asan.__asan_address_is_poisoned(p + 47L))
  assert_true(@asan.__asan_address_is_poisoned(p + 48L))
  @asan.__asan_store1(p, 1)
  assert_eq(last_kind(rt), "container-overflow")
  @asan.__asan_store1(p + 63L, 1)
  assert_eq(last_kind(rt), "container-overflow")
  release(p)
}

///|
test "__sanitizer_print_memory_profile summarises the heap" {
  let _ = new_rt("")
  ignore(grab(16L))
  let text = @asan.__sanitizer_print_memory_profile()
  assert_true(text.contains("Stats:"))
  assert_true(text.contains("malloc/calloc/realloc/free"))
}

///|
test "__lsan_register_root_region controls reachability" {
  let _ = new_rt("")
  let root = grab(64L)
  allocate_pointer_into(root, 48L)
  @asan.__lsan_register_root_region(root, 64L)
  let kept = @asan.__lsan_do_leak_check() catch { _ => panic() }
  assert_true(!has_leak_of_size(kept, 48))
  @asan.__lsan_unregister_root_region(root, 64L)
  let gone = @asan.__lsan_do_leak_check() catch { _ => panic() }
  assert_true(has_leak_of_size(gone, 48))
  release(root)
}

///|
test "__lsan_ignore_interceptors suspends leak checks" {
  let _ = new_rt("")
  allocate_pointer_into(grab(64L), 48L)
  @asan.__lsan_ignore_interceptors()
  let silent = @asan.__lsan_do_leak_check() catch { _ => panic() }
  assert_eq(silent.leaks.length(), 0)
  @asan.__lsan_unignore_interceptors()
  let count = @asan.__lsan_do_recoverable_leak_check() catch { _ => 0 }
  assert_true(count >= 1)
}

///|
test "fiber switch helpers register and release a root region" {
  let _ = new_rt("")
  let root = grab(64L)
  allocate_pointer_into(root, 48L)
  @asan.__sanitizer_start_switch_fiber(0L, root, 64L)
  let kept = @asan.__lsan_do_leak_check() catch { _ => panic() }
  assert_true(!has_leak_of_size(kept, 48))
  @asan.__sanitizer_finish_switch_fiber(0L, root, 64L)
  let gone = @asan.__lsan_do_leak_check() catch { _ => panic() }
  assert_true(has_leak_of_size(gone, 48))
  release(root)
}

///|
test "dynamic initialisation hooks poison uninitialised globals" {
  let rt = new_rt("check_initialization_order=1")
  let specs : Array[@asan.GlobalSpec] = [
    { name: "early", module: "app", size: 16L, file: "a.mbt", line: 1, },
    { name: "late", module: "app", size: 16L, file: "b.mbt", line: 2, },
  ]
  let globals = @asan.__asan_register_globals(specs) catch { _ => panic() }
  @asan.__asan_before_dynamic_init("app")
  assert_eq(rt.shadow().get(globals[0].beg), 0xf6)
  @asan.__asan_store1(globals[0].beg, 1)
  assert_eq(last_kind(rt), "initialization-order-fiasco")
  rt.mark_global_initialized(globals[0].region_beg) catch {
    _ => ()
  }
  assert_eq(rt.shadow().get(globals[0].beg), 0)
  @asan.__asan_after_dynamic_init()
  assert_eq(rt.shadow().get(globals[1].beg), 0)
}

///|
test "__sanitizer ownership and allocated-size queries" {
  let _ = new_rt("")
  let p = grab(24L)
  assert_true(@asan.__sanitizer_get_ownership(p))
  assert_true(!@asan.__sanitizer_get_ownership(p + 8L))
  assert_eq(@asan.__sanitizer_get_allocated_size(p), 24L)
  assert_eq(@asan.__sanitizer_get_allocated_size(p + 8L), 0L)
  release(p)
  assert_true(!@asan.__sanitizer_get_ownership(p))
  assert_eq(@asan.__sanitizer_get_allocated_size(p), 0L)
}

///|
test "integer options reject overflow and malformed values" {
  assert_true(parse_raises("exitcode=99999999999"))
  assert_true(parse_raises("exitcode=-99999999999"))
  assert_true(parse_raises("exitcode="))
  assert_true(parse_raises("exitcode=-"))
  assert_true(parse_raises("exitcode=12x"))
  let opts = @asan.Options::parse("exitcode=+7") catch { _ => panic() }
  assert_eq(opts.exitcode, 7)
  let neg = @asan.Options::parse("exitcode=-5") catch { _ => panic() }
  assert_eq(neg.exitcode, -5)
}
