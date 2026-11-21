// A self-contained tour of the sanitizer: allocation, a valid access, a stale
// pointer into freed memory, a foreign pointer, and the reports they produce.
//
// Run with `moon run cmd/main --target native` to see genuine process
// addresses through the C interop bridge; on wasm, wasm-gc and js the same
// code runs over the portable simulated address space.

///|
fn main {
  let mode = if @hwasan.native_memory_available() {
    @hwasan.Native
  } else {
    @hwasan.Portable
  }
  let rt = @hwasan.Runtime::new(mode)
  rt.init_with("halt_on_error=0:print_summary=1") catch {
    _ => ()
  }
  println("HWAddressSanitizer demo (mode=\{rt.memory().mode()})\n")

  // A normal allocation carries a random tag, and a pointer into it may
  // reach the memory.
  let p = rt.allocate(32L) catch { _ => 0L }
  println("malloc(32) = \{@hwasan.hex(@hwasan.address_of(p))}")
  println(
    "pointer tag = 0x\{@hwasan.hex2(@hwasan.tag_of_pointer(p))}, memory tag = 0x\{@hwasan.hex2(rt.shadow().get(@hwasan.address_of(p)))}",
  )
  rt.store8(p, 0x1122334455667788L) catch {
    _ => ()
  }
  let v = rt.load8(p) catch { _ => 0L }
  println("stored and loaded back: 0x\{v.to_string(radix=16)}\n")

  // Freeing re-tags the memory, so a stale pointer no longer matches.
  println("--- access through a stale pointer after free ---")
  rt.free(p) catch {
    _ => ()
  }
  ignore(rt.load8(p) catch { _ => 0L })
  println("")

  // A pointer with a foreign tag is rejected as well.
  println("--- access through a pointer with the wrong tag ---")
  let q = rt.allocate(32L) catch { _ => 0L }
  let forged = @hwasan.__hwasan_tag_pointer(
    q,
    (@hwasan.tag_of_pointer(q) + 1).to_int(),
  )
  rt.store8(forged, 1L) catch {
    _ => ()
  }
  println("")
}
