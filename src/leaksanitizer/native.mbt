///|
/// A pointer to native memory that is not managed by the MoonBit runtime.
///
/// Pointers of this type are produced by `lsan.malloc` and friends and must be
/// released with `lsan.free`.
#external
type Ptr

///|
/// An opaque handle to a MoonBit external object.
///
/// The handle is used as a lifetime guard: as long as the guard is reachable
/// the tracked value is considered alive, and once the runtime reclaims the
/// guard the tracking record is dropped.
type Guard

///|
extern "C" fn native_malloc(size : Int64) -> Ptr = "lsan_malloc"

///|
extern "C" fn native_calloc(count : Int64, size : Int64) -> Ptr = "lsan_calloc"

///|
extern "C" fn native_realloc(ptr : Ptr, size : Int64) -> Ptr = "lsan_realloc"

///|
extern "C" fn native_free(ptr : Ptr) -> Unit = "lsan_free"

///|
#borrow(text)
extern "C" fn native_strdup_bytes(text : Bytes, len : Int64) -> Ptr = "lsan_strdup_bytes"

///|
#borrow(loc)
extern "C" fn native_register_managed(
  size : Int64,
  loc : Bytes,
  loc_len : Int64,
) -> Int64 = "lsan_register_managed"

///|
extern "C" fn native_make_guard(id : Int64) -> Guard = "lsan_make_guard"

///|
extern "C" fn native_pointer_value(ptr : Ptr) -> Int64 = "lsan_pointer_value"

///|
extern "C" fn native_check() -> Int64 = "lsan_check"

///|
extern "C" fn native_live_count() -> Int64 = "lsan_live_count"

///|
extern "C" fn native_live_bytes() -> Int64 = "lsan_live_bytes"

///|
extern "C" fn native_reset() -> Unit = "lsan_reset"

///|
extern "C" fn native_set_enabled(enabled : Int32) -> Unit = "lsan_set_enabled"

///|
extern "C" fn native_is_enabled() -> Int32 = "lsan_is_enabled"

///|
#borrow(key, value)
extern "C" fn native_set_option(
  key : Bytes,
  key_len : Int64,
  value : Bytes,
  value_len : Int64,
) -> Unit = "lsan_set_option"

///|
extern "C" fn native_get_detect_leaks() -> Int32 = "lsan_get_detect_leaks"

///|
extern "C" fn native_get_exitcode() -> Int32 = "lsan_get_exitcode"

///|
extern "C" fn native_get_verbosity() -> Int32 = "lsan_get_verbosity"

///|
extern "C" fn native_get_report_objects() -> Int32 = "lsan_get_report_objects"

///|
extern "C" fn native_get_report_managed() -> Int32 = "lsan_get_report_managed"

///|
extern "C" fn native_get_max_leaks() -> Int32 = "lsan_get_max_leaks"

///|
extern "C" fn native_get_print_suppressions() -> Int32 = "lsan_get_print_suppressions"

///|
extern "C" fn native_get_print_report() -> Int32 = "lsan_get_print_report"

///|
extern "C" fn native_suppressed_count() -> Int64 = "lsan_suppressed_count"

///|
extern "C" fn native_clear_suppressions() -> Unit = "lsan_clear_suppressions"

///|
#borrow(pattern)
extern "C" fn native_add_suppression(pattern : Bytes, len : Int64) -> Unit = "lsan_add_suppression"

///|
extern "C" fn native_suppression_count() -> Int32 = "lsan_suppression_count"

///|
extern "C" fn native_collect_garbage() -> Unit = "lsan_collect_garbage"
