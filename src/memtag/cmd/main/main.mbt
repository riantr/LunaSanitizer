// A self-contained tour of the sanitizer: allocation, a valid access, a stale
// pointer into freed memory, a foreign pointer, and the reports they produce.
//
// Run with `moon run cmd/main --target native` to see genuine process
// addresses through the C interop bridge; on wasm, wasm-gc and js the same
// code runs over the portable simulated address space.

///|
fn main {
  let mode = if @memtag.native_memory_available() {
    @memtag.Native
  } else {
    @memtag.Portable
  }
  let rt = @memtag.Runtime::new(mode)
  rt.init_with("halt_on_error=0:print_summary=1") catch {
    _ => ()
  }
  println("MemTagSanitizer demo (mode=\{rt.memory().mode()})\n")

  // A normal allocation carries a random tag, and a pointer into it may
  // reach the memory.
  let p = rt.allocate(32L) catch { _ => 0L }
  println("malloc(32) = \{@memtag.hex(@memtag.address_of(p))}")
  println(
    "pointer tag = 0x\{@memtag.hex1(@memtag.tag_of_pointer(p))}, memory tag = 0x\{@memtag.hex1(rt.granule_tag(@memtag.address_of(p)))}",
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
  let tag = @memtag.tag_of_pointer(q)
  let forged = @memtag.__mt_tag_pointer(q, if tag == 1 { 2 } else { 1 })
  rt.store8(forged, 1L) catch {
    _ => ()
  }
  println("")

  // A write that runs past the end of an object lands in the granule of the
  // next object, which carries a different tag.
  println("--- write past the end of an object ---")
  let a = rt.allocate(32L) catch { _ => 0L }
  let b = rt.allocate(32L) catch { _ => 0L }
  println(
    "the two objects carry the tags 0x\{@memtag.hex1(@memtag.tag_of_pointer(a))} and 0x\{@memtag.hex1(@memtag.tag_of_pointer(b))}",
  )
  rt.store8(a + 32L, 0x41L) catch {
    _ => ()
  }
  println("")
}
