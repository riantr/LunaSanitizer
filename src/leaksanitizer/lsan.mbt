///|
/// A MoonBit value whose lifetime is watched by the leak detector.
///
/// The value is handed out unchanged; the struct only carries the lifetime
/// guard that lets the detector know when the value became unreachable. Drop
/// the `Tracked` value, or call `lsan.untrack`, to stop watching it.
pub struct Tracked[A] {
  value : A
  watcher : Guard
}

///|
/// The value that is being watched.
pub fn[A] Tracked::value(self : Tracked[A]) -> A {
  self.value
}

///|
/// Allocates `size` bytes of tracked native memory.
///
/// The block is registered with the leak detector and stays registered until
/// it is released with `lsan.free` or `lsan.realloc`. A block that is still
/// registered when a leak check runs is reported as a leak, together with the
/// stack that produced it.
///
/// # Parameters
///
/// - `size`: the number of bytes to allocate.
pub fn malloc(size : Int64) -> Ptr {
  native_malloc(size)
}

///|
/// Allocates `count * size` bytes of zeroed tracked native memory.
///
/// # Parameters
///
/// - `count`: the number of elements.
/// - `size`: the size of a single element in bytes.
pub fn calloc(count : Int64, size : Int64) -> Ptr {
  native_calloc(count, size)
}

///|
/// Resizes a tracked allocation, keeping the tracked state.
///
/// Passing a null pointer allocates a new block, and a size of zero releases
/// the block.
///
/// # Parameters
///
/// - `ptr`: the block to resize.
/// - `size`: the new size in bytes.
pub fn realloc(ptr : Ptr, size : Int64) -> Ptr {
  native_realloc(ptr, size)
}

///|
/// Releases a tracked allocation.
///
/// # Parameters
///
/// - `ptr`: the block to release.
pub fn free(ptr : Ptr) -> Unit {
  native_free(ptr)
}

///|
/// Copies a string into tracked native memory and terminates it with a NUL
/// byte, so that it can be handed to C code that expects a C string.
///
/// # Parameters
///
/// - `text`: the string to copy.
pub fn strdup(text : String) -> Ptr {
  let bytes = utf8_bytes(text)
  native_strdup_bytes(bytes, bytes.length().to_int64())
}

///|
/// Watches a MoonBit value so that it is reported by the leak check.
///
/// The detector learns about the death of the value through MoonBit's own
/// memory management: the returned wrapper carries a lifetime guard, and once
/// the runtime reclaims the guard the tracking record disappears. A value
/// whose registration is still alive during a leak check is reported.
///
/// MoonBit releases a value as soon as it is no longer used, so the
/// registration can end before a later check. Keep the returned wrapper
/// reachable until the check, or release it explicitly with `untrack`.
///
/// # Parameters
///
/// - `value`: the value to watch.
/// - `size`: the size of the value in bytes, used for the leak summary. Pass
///   zero when the size is unknown.
///
/// # Examples
///
/// ```moonbit nocheck
/// let buffer = lsan.track([1, 2, 3])
/// lsan.check() // reports the buffer, the registration is still alive
/// lsan.untrack(buffer) // the buffer leaves the report
/// ```
#callsite(autofill(loc))
pub fn[A] track(value : A, size~ : Int64 = 0, loc~ : SourceLoc) -> Tracked[A] {
  let bytes = utf8_bytes(loc.to_string())
  let id = native_register_managed(size, bytes, bytes.length().to_int64())
  let watcher = native_make_guard(id)
  Tracked::{ value, watcher, }
}

///|
/// Stops watching a value and returns it.
///
/// The value stays alive, but the detector no longer reports it.
///
/// # Parameters
///
/// - `tracked`: the watched value.
pub fn[A] untrack(tracked : Tracked[A]) -> A {
  tracked.value
}

///|
/// Runs a leak check and prints the report.
///
/// The check first reclaims unreachable cyclic garbage, so that only values
/// that are genuinely still alive are reported. It returns the number of
/// leaked allocations.
pub fn check() -> Int32 {
  native_collect_garbage()
  native_check().to_int()
}

///|
/// The numeric address of a native pointer, for diagnostics.
pub fn address_of(ptr : Ptr) -> Int64 {
  native_pointer_value(ptr)
}

///|
/// The number of allocations that are currently tracked.
pub fn live_count() -> Int32 {
  native_live_count().to_int()
}

///|
/// The number of bytes that are currently tracked.
pub fn live_bytes() -> Int32 {
  native_live_bytes().to_int()
}

///|
/// The number of allocations that were hidden by a suppression rule during the
/// last leak check.
pub fn suppressed_count() -> Int32 {
  native_suppressed_count().to_int()
}

///|
/// Forgets every tracked allocation without releasing the underlying memory.
///
/// This is meant for tests that want a clean slate between cases.
pub fn reset() -> Unit {
  native_reset()
}

///|
/// Enables tracking. Tracking is enabled by default.
pub fn enable() -> Unit {
  native_set_enabled(1)
}

///|
/// Disables tracking. While tracking is disabled, allocations are not recorded
/// and leak checks report nothing.
pub fn disable() -> Unit {
  native_set_enabled(0)
}

///|
/// Whether tracking is currently enabled.
pub fn is_enabled() -> Bool {
  native_is_enabled() != 0
}

///|
/// Sets a single option.
///
/// The option names match the ones of the `LSAN_OPTIONS` environment
/// variable, so a program can be configured either way.
///
/// # Parameters
///
/// - `key`: the option name.
/// - `value`: the option value.
pub fn set_option(key : String, value : String) -> Unit {
  let key_bytes = utf8_bytes(key)
  let value_bytes = utf8_bytes(value)
  native_set_option(
    key_bytes,
    key_bytes.length().to_int64(),
    value_bytes,
    value_bytes.length().to_int64(),
  )
}

///|
/// Whether leak detection is active.
pub fn detect_leaks() -> Bool {
  native_get_detect_leaks() != 0
}

///|
/// The exit code that is used when leaks are found at process exit.
pub fn exit_code() -> Int32 {
  native_get_exitcode().to_int()
}

///|
/// The verbosity level of the leak report.
pub fn verbosity() -> Int32 {
  native_get_verbosity().to_int()
}

///|
/// Whether every leaked object is reported on its own instead of being
/// grouped by allocation stack.
pub fn report_objects() -> Bool {
  native_get_report_objects() != 0
}

///|
/// Whether tracked MoonBit objects are reported as well.
pub fn report_managed() -> Bool {
  native_get_report_managed() != 0
}

///|
/// The maximum number of leak reports that are printed, zero meaning no limit.
pub fn max_leaks() -> Int32 {
  native_get_max_leaks().to_int()
}

///|
/// Whether the suppression rules that were applied are printed.
pub fn print_suppressions() -> Bool {
  native_get_print_suppressions() != 0
}

///|
/// Whether the leak report is printed. The report is printed by default;
/// turning it off keeps the leak counts available without writing to stderr.
pub fn print_report() -> Bool {
  native_get_print_report() != 0
}

///|
/// Removes every suppression rule.
pub fn clear_suppressions() -> Unit {
  native_clear_suppressions()
}

///|
/// Adds a suppression rule.
///
/// A tracked allocation is hidden from the report when the pattern occurs in
/// the MoonBit source location of the allocation or in one of the symbols of
/// its allocation stack. The pattern is a plain substring.
///
/// # Parameters
///
/// - `pattern`: the pattern to suppress.
pub fn add_suppression(pattern : String) -> Unit {
  let bytes = utf8_bytes(pattern)
  native_add_suppression(bytes, bytes.length().to_int64())
}

///|
/// The number of suppression rules that are currently active.
pub fn suppression_count() -> Int32 {
  native_suppression_count().to_int()
}

///|
/// Encodes a string as UTF-8 bytes.
fn utf8_bytes(text : String) -> Bytes {
  @utf8.encode(text.to_string_view())
}
