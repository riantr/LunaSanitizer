// The public `__asan_*` / `__sanitizer_*` / `__lsan_*` interface.
//
// Names and signatures mirror compiler-rt's `asan_interface_internal.h` and
// `sanitizer_common_interface.h` so the correspondence with upstream is
// one-to-one. Each entry point delegates to the process-wide runtime.

///|
/// `__asan_init`.
pub fn __asan_init() -> Unit raise OptionsError {
  runtime().init()
}

///|
/// `__asan_version_mismatch_check_v6`: the interface version this runtime
/// implements. A mismatch would abort in upstream; here it is a no-op because
/// there is exactly one implementation.
pub fn __asan_version_mismatch_check_v6() -> Int32 {
  6
}

///|
/// `__asan_option_detect_stack_use_after_return`, read by instrumented code to
/// decide whether to emit fake-stack prologues.
pub fn __asan_option_detect_stack_use_after_return() -> Int32 {
  if runtime().options.detect_stack_use_after_return {
    1
  } else {
    0
  }
}

///|
/// `__asan_poison_memory_region`.
pub fn __asan_poison_memory_region(addr : Int64, size : Int64) -> Unit {
  runtime().poison_memory_region(addr, size)
}

///|
/// `__asan_unpoison_memory_region`.
pub fn __asan_unpoison_memory_region(addr : Int64, size : Int64) -> Unit {
  runtime().unpoison_memory_region(addr, size)
}

///|
/// `__asan_address_is_poisoned`.
pub fn __asan_address_is_poisoned(addr : Int64) -> Bool {
  runtime().address_is_poisoned(addr)
}

///|
/// `__asan_region_is_poisoned`: first bad address, or 0 when the range is clean.
pub fn __asan_region_is_poisoned(addr : Int64, size : Int64) -> Int64 {
  runtime().region_is_poisoned(addr, size)
}

///|
/// `__asan_get_shadow_address`.
pub fn __asan_get_shadow_address(addr : Int64) -> Int64 {
  mem_to_shadow(addr)
}

///|
/// `__asan_describe_address`.
pub fn __asan_describe_address(addr : Int64) -> String {
  runtime().describe_address(addr)
}

///|
/// `__asan_print_shadow_memory`.
pub fn __asan_print_shadow_memory(addr : Int64) -> String {
  runtime().print_shadow_memory(addr)
}

///|
/// `__asan_set_error_report_callback`.
pub fn __asan_set_error_report_callback(cb : (ErrorReport) -> Unit) -> Unit {
  runtime().set_error_report_callback(cb)
}

///|
/// `__asan_set_death_callback`.
pub fn __asan_set_death_callback(cb : () -> Unit) -> Unit {
  runtime().set_death_callback(cb)
}

///|
/// `__asan_get_current_thread_id`.
pub fn __asan_get_current_thread_id() -> Int32 {
  runtime().current_tid()
}

///|
/// `__asan_get_alloc_stack`.
pub fn __asan_get_alloc_stack(
  addr : Int64,
  limit : Int32,
) -> (StackTrace, Int32) {
  runtime().get_alloc_stack(addr, limit)
}

///|
/// `__asan_get_free_stack`.
pub fn __asan_get_free_stack(
  addr : Int64,
  limit : Int32,
) -> (StackTrace, Int32) {
  runtime().get_free_stack(addr, limit)
}

///|
/// `__asan_handle_no_return`.
pub fn __asan_handle_no_return() -> Unit {
  runtime().handle_no_return()
}

///|
/// `__asan_loadN` family: check then read.
pub fn __asan_load1(addr : Int64) -> Int32 raise AsanError {
  runtime().load1(addr)
}

///|
pub fn __asan_load2(addr : Int64) -> Int32 raise AsanError {
  runtime().load2(addr)
}

///|
pub fn __asan_load4(addr : Int64) -> Int32 raise AsanError {
  runtime().load4(addr)
}

///|
pub fn __asan_load8(addr : Int64) -> Int64 raise AsanError {
  runtime().load8(addr)
}

///|
pub fn __asan_load16(addr : Int64) -> Int64 raise AsanError {
  runtime().load16(addr)
}

///|
pub fn __asan_loadN(
  addr : Int64,
  size : Int64,
) -> FixedArray[Byte] raise AsanError {
  runtime().loadN(addr, size)
}

///|
/// `__asan_storeN` family: check then write.
pub fn __asan_store1(addr : Int64, value : Int32) -> Unit raise AsanError {
  runtime().store1(addr, value)
}

///|
pub fn __asan_store2(addr : Int64, value : Int32) -> Unit raise AsanError {
  runtime().store2(addr, value)
}

///|
pub fn __asan_store4(addr : Int64, value : Int32) -> Unit raise AsanError {
  runtime().store4(addr, value)
}

///|
pub fn __asan_store8(addr : Int64, value : Int64) -> Unit raise AsanError {
  runtime().store8(addr, value)
}

///|
pub fn __asan_store16(addr : Int64, value : Int64) -> Unit raise AsanError {
  runtime().store16(addr, value)
}

///|
pub fn __asan_storeN(
  addr : Int64,
  bytes : FixedArray[Byte],
) -> Unit raise AsanError {
  runtime().storeN(addr, bytes)
}

///|
/// `__asan_report_loadN` family: unconditional slow-path reporting.
pub fn __asan_report_load1(addr : Int64) -> Unit raise AsanError {
  runtime().report_loadN(addr, 1)
}

///|
pub fn __asan_report_load2(addr : Int64) -> Unit raise AsanError {
  runtime().report_loadN(addr, 2)
}

///|
pub fn __asan_report_load4(addr : Int64) -> Unit raise AsanError {
  runtime().report_loadN(addr, 4)
}

///|
pub fn __asan_report_load8(addr : Int64) -> Unit raise AsanError {
  runtime().report_loadN(addr, 8)
}

///|
pub fn __asan_report_load16(addr : Int64) -> Unit raise AsanError {
  runtime().report_loadN(addr, 16)
}

///|
pub fn __asan_report_loadN(addr : Int64, size : Int32) -> Unit raise AsanError {
  runtime().report_loadN(addr, size)
}

///|
pub fn __asan_report_store1(addr : Int64) -> Unit raise AsanError {
  runtime().report_storeN(addr, 1)
}

///|
pub fn __asan_report_store2(addr : Int64) -> Unit raise AsanError {
  runtime().report_storeN(addr, 2)
}

///|
pub fn __asan_report_store4(addr : Int64) -> Unit raise AsanError {
  runtime().report_storeN(addr, 4)
}

///|
pub fn __asan_report_store8(addr : Int64) -> Unit raise AsanError {
  runtime().report_storeN(addr, 8)
}

///|
pub fn __asan_report_store16(addr : Int64) -> Unit raise AsanError {
  runtime().report_storeN(addr, 16)
}

///|
pub fn __asan_report_storeN(addr : Int64, size : Int32) -> Unit raise AsanError {
  runtime().report_storeN(addr, size)
}

///|
/// `__asan_set_shadow_00` .. `__asan_set_shadow_fd`: raw shadow writes used by
/// compiler-generated frame prologues.
pub fn __asan_set_shadow_00(addr : Int64, size : Int64) -> Unit {
  runtime().set_shadow(addr, size, SHADOW_ADDRESSABLE)
}

///|
pub fn __asan_set_shadow_f1(addr : Int64, size : Int64) -> Unit {
  runtime().set_shadow(addr, size, STACK_LEFT_REDZONE_MAGIC)
}

///|
pub fn __asan_set_shadow_f2(addr : Int64, size : Int64) -> Unit {
  runtime().set_shadow(addr, size, STACK_MID_REDZONE_MAGIC)
}

///|
pub fn __asan_set_shadow_f3(addr : Int64, size : Int64) -> Unit {
  runtime().set_shadow(addr, size, STACK_RIGHT_REDZONE_MAGIC)
}

///|
pub fn __asan_set_shadow_f5(addr : Int64, size : Int64) -> Unit {
  runtime().set_shadow(addr, size, STACK_AFTER_RETURN_MAGIC)
}

///|
pub fn __asan_set_shadow_f8(addr : Int64, size : Int64) -> Unit {
  runtime().set_shadow(addr, size, STACK_AFTER_SCOPE_MAGIC)
}

///|
pub fn __asan_set_shadow_fa(addr : Int64, size : Int64) -> Unit {
  runtime().set_shadow(addr, size, HEAP_LEFT_REDZONE_MAGIC)
}

///|
pub fn __asan_set_shadow_fb(addr : Int64, size : Int64) -> Unit {
  runtime().set_shadow(addr, size, HEAP_RIGHT_REDZONE_MAGIC)
}

///|
pub fn __asan_set_shadow_fd(addr : Int64, size : Int64) -> Unit {
  runtime().set_shadow(addr, size, HEAP_FREE_MAGIC)
}

///|
/// `__asan_register_globals`.
pub fn __asan_register_globals(
  specs : Array[GlobalSpec],
) -> Array[GlobalDesc] raise AsanError {
  runtime().register_globals(specs)
}

///|
/// `__asan_unregister_globals`.
pub fn __asan_unregister_globals(region_beg : Int64) -> Unit {
  runtime().unregister_global(region_beg)
}

///|
/// `__asan_before_dynamic_init`: open the dynamic-initialisation window.
pub fn __asan_before_dynamic_init(module_name : String) -> Unit {
  runtime().before_dynamic_init(module_name)
}

///|
/// `__asan_after_dynamic_init`.
pub fn __asan_after_dynamic_init() -> Unit {
  runtime().after_dynamic_init()
}

///|
/// `__asan_stack_malloc_N`: the compiler picks N from the frame size. Returns 0
/// when fake stacks are disabled, meaning "use the real stack".
pub fn __asan_stack_malloc_n(class_log : Int32, real_stack : Int64) -> Int64 {
  runtime().stack_malloc(class_log, real_stack)
}

///|
pub fn __asan_stack_malloc_0(real_stack : Int64) -> Int64 {
  runtime().stack_malloc(MIN_UAR_FRAME_SIZE_LOG, real_stack)
}

///|
pub fn __asan_stack_malloc_1(real_stack : Int64) -> Int64 {
  runtime().stack_malloc(MIN_UAR_FRAME_SIZE_LOG + 1, real_stack)
}

///|
pub fn __asan_stack_malloc_2(real_stack : Int64) -> Int64 {
  runtime().stack_malloc(MIN_UAR_FRAME_SIZE_LOG + 2, real_stack)
}

///|
pub fn __asan_stack_malloc_3(real_stack : Int64) -> Int64 {
  runtime().stack_malloc(MIN_UAR_FRAME_SIZE_LOG + 3, real_stack)
}

///|
/// `__asan_stack_free_N`.
pub fn __asan_stack_free_n(fake_stack : Int64, real_stack : Int64) -> Unit {
  runtime().stack_free(fake_stack, real_stack)
}

///|
/// `__asan_get_current_fake_stack`: base of the calling thread's fake stack.
pub fn __asan_get_current_fake_stack() -> Int64 {
  let rt = runtime()
  match rt.fake_stacks.get(rt.current_tid()) {
    Some(fs) => fs.base
    None => 0L
  }
}

///|
/// `__asan_addr_is_in_fake_stack`: slot index holding `addr`, or -1.
pub fn __asan_addr_is_in_fake_stack(fake_stack : Int64, addr : Int64) -> Int32 {
  let rt = runtime()
  for (_, fs) in rt.fake_stacks {
    if fs.base != fake_stack {
      continue
    }
    let span = 1L << fs.size_log
    if addr < fs.base || addr >= fs.base + span {
      return -1
    }
    // Index in units of the smallest frame class; dividing by the whole span
    // would collapse every in-range address to 0.
    let slot = 1L << MIN_UAR_FRAME_SIZE_LOG
    return ((addr - fs.base) / slot).to_int()
  }
  -1
}

///|
/// `__asan_poison_stack_memory`.
pub fn __asan_poison_stack_memory(addr : Int64, size : Int64) -> Unit {
  runtime().poison_stack_memory(addr, size)
}

///|
/// `__asan_unpoison_stack_memory`.
pub fn __asan_unpoison_stack_memory(addr : Int64, size : Int64) -> Unit {
  runtime().unpoison_stack_memory(addr, size)
}

///|
/// `__asan_alloca_poison`: poison the redzones around a dynamic alloca.
pub fn __asan_alloca_poison(addr : Int64, size : Int64) -> Unit {
  runtime().alloca_poison(addr, size)
}

///|
/// `__asan_allocas_unpoison`: unpoison a dynamic alloca scope `[bottom, top)`.
pub fn __asan_allocas_unpoison(top : Int64, bottom : Int64) -> Unit {
  runtime().allocas_unpoison(top, bottom)
}

///|
/// `__sanitizer_annotate_contiguous_container`.
pub fn __sanitizer_annotate_contiguous_container(
  beg : Int64,
  end : Int64,
  old_mid : Int64,
  new_mid : Int64,
) -> Unit raise AsanError {
  runtime().annotate_contiguous_container(beg, end, old_mid, new_mid)
}

///|
/// `__sanitizer_annotate_double_ended_contiguous_container`.
pub fn __sanitizer_annotate_double_ended_contiguous_container(
  beg : Int64,
  end : Int64,
  old_beg_mid : Int64,
  old_end_mid : Int64,
  new_beg_mid : Int64,
  new_end_mid : Int64,
) -> Unit raise AsanError {
  runtime().annotate_double_ended_contiguous_container(
    beg, end, old_beg_mid, old_end_mid, new_beg_mid, new_end_mid,
  )
}

///|
/// `__sanitizer_contiguous_container_find_bad_address`.
pub fn __sanitizer_contiguous_container_find_bad_address(
  beg : Int64,
  mid : Int64,
  end : Int64,
) -> Int64 {
  runtime().contiguous_container_find_bad_address(beg, mid, end)
}

///|
/// `__sanitizer_poison_intra_object_region`.
pub fn __sanitizer_poison_intra_object_region(
  addr : Int64,
  size : Int64,
) -> Unit {
  runtime().poison_intra_object_region(addr, size)
}

///|
/// `__sanitizer_unpoison_intra_object_region`.
pub fn __sanitizer_unpoison_intra_object_region(
  addr : Int64,
  size : Int64,
) -> Unit {
  runtime().unpoison_intra_object_region(addr, size)
}

///|
/// `__sanitizer_print_stack_trace`.
pub fn __sanitizer_print_stack_trace() -> String {
  let rt = runtime()
  rt.render_stack(rt.capture_stack())
}

///|
/// `__sanitizer_print_memory_profile`: a compact heap summary.
pub fn __sanitizer_print_memory_profile() -> String {
  runtime().render_stats()
}

///|
/// `__sanitizer_get_ownership`.
pub fn __sanitizer_get_ownership(addr : Int64) -> Bool {
  runtime().owns(addr)
}

///|
/// `__sanitizer_get_allocated_size`.
pub fn __sanitizer_get_allocated_size(addr : Int64) -> Int64 {
  runtime().allocated_size(addr)
}

///|
/// `__sanitizer_set_report_path`: redirect reports to `<path>.<pid>`.
pub fn __sanitizer_set_report_path(path : String) -> Unit {
  runtime().options.log_path = path
}

///|
/// `__asan_memcpy` / `__asan_memmove` / `__asan_memset`.
pub fn __asan_memcpy(
  dst : Int64,
  src : Int64,
  n : Int64,
) -> Int64 raise AsanError {
  runtime().memcpy(dst, src, n)
}

///|
pub fn __asan_memmove(
  dst : Int64,
  src : Int64,
  n : Int64,
) -> Int64 raise AsanError {
  runtime().memmove(dst, src, n)
}

///|
pub fn __asan_memset(
  dst : Int64,
  value : Int32,
  n : Int64,
) -> Int64 raise AsanError {
  runtime().memset(dst, value, n)
}

///|
/// `__lsan_disable` / `__lsan_enable`.
pub fn __lsan_disable() -> Unit {
  runtime().lsan_disable()
}

///|
pub fn __lsan_enable() -> Unit {
  runtime().lsan_enable()
}

///|
/// `__lsan_is_turned_off`.
pub fn __lsan_is_turned_off() -> Bool {
  runtime().lsan_is_turned_off()
}

///|
/// `__lsan_register_root_region` / `__lsan_unregister_root_region`.
pub fn __lsan_register_root_region(beg : Int64, size : Int64) -> Unit {
  runtime().lsan_register_root_region(beg, size)
}

///|
pub fn __lsan_unregister_root_region(beg : Int64, size : Int64) -> Unit {
  runtime().lsan_unregister_root_region(beg, size)
}

///|
/// `__lsan_do_leak_check`.
pub fn __lsan_do_leak_check() -> LeakReport raise AsanError {
  runtime().do_leak_check()
}

///|
/// `__lsan_do_recoverable_leak_check`.
pub fn __lsan_do_recoverable_leak_check() -> Int32 raise AsanError {
  runtime().do_recoverable_leak_check()
}

///|
/// `__lsan_ignore_interceptors` / `__lsan_unignore_interceptors`.
pub fn __lsan_ignore_interceptors() -> Unit {
  runtime().lsan_ignore_interceptors()
}

///|
pub fn __lsan_unignore_interceptors() -> Unit {
  runtime().lsan_unignore_interceptors()
}

///|
/// ASan's atexit handler: leak check, statistics, module map.
pub fn __asan_at_exit() -> Unit raise AsanError {
  runtime().at_exit()
}

///|
/// `__sanitizer_start_switch_fiber` / `__sanitizer_finish_switch_fiber`.
///
/// ASan unpoisons the outgoing fake stack and records the incoming one so a
/// coroutine's locals are not reported as use-after-return.
pub fn __sanitizer_start_switch_fiber(
  fake_stack_save : Int64,
  stack_bottom : Int64,
  stack_size : Int64,
) -> Unit {
  let rt = runtime()
  let _ = fake_stack_save
  if stack_size > 0L {
    rt.lsan_register_root_region(stack_bottom, stack_size, name="fiber stack")
  }
}

///|
pub fn __sanitizer_finish_switch_fiber(
  fake_stack_save : Int64,
  stack_bottom : Int64,
  stack_size : Int64,
) -> Unit {
  let rt = runtime()
  let _ = fake_stack_save
  if stack_size > 0L {
    rt.lsan_unregister_root_region(stack_bottom, stack_size)
  }
}

///|
/// Allocate through the sanitizer. Mirrors `malloc` as instrumented code sees it.
pub fn asan_malloc(size : Int64) -> Int64 raise AsanError {
  runtime().malloc(size)
}

///|
pub fn asan_calloc(count : Int64, size : Int64) -> Int64 raise AsanError {
  runtime().calloc(count, size)
}

///|
pub fn asan_realloc(ptr : Int64, size : Int64) -> Int64 raise AsanError {
  runtime().realloc(ptr, size)
}

///|
pub fn asan_free(ptr : Int64) -> Unit raise AsanError {
  runtime().free(ptr)
}

///|
/// True when real native memory is available (native/LLVM targets).
pub fn native_memory_available() -> Bool {
  @nativemem.available()
}
