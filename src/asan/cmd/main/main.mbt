///|
/// Allocate without keeping a reference, so a leak check run after this frame
/// has returned sees an unreachable chunk.
fn leak_64_bytes(rt : @asan.Runtime) -> Unit {
  ignore(rt.allocate(64L, @asan.Malloc) catch { _ => 0L })
}

///|
/// A self-contained tour of the sanitizer: allocation, an in-bounds access, a
/// heap-buffer-overflow, a use-after-free and a leak check.
///
/// Run with `moon run cmd/main --target native` to see genuine process
/// addresses through the C interop bridge; on wasm, wasm-gc and js the same
/// code runs over the portable simulated address space.
fn main {
  let mode = if @asan.native_memory_available() {
    @asan.Native
  } else {
    @asan.Portable
  }
  let rt = @asan.Runtime::new(mode)
  rt.init_with("halt_on_error=0:detect_leaks=1:print_legend=1") catch {
    _ => ()
  }
  println("AddressSanitizer demo (mode=\{rt.memory().mode()})\n")

  let p = rt.allocate(32L, @asan.Malloc) catch { _ => 0L }
  if p == 0L {
    println("allocation failed")
    return
  }
  println("malloc(32) = \{@asan.hex(p)}")
  println("describe: \{rt.describe_address(p)}")
  rt.store4(p, 0x11223344) catch {
    _ => ()
  }
  let back = rt.load4(p) catch { _ => 0 }
  println("stored and loaded back: 0x\{back.to_string(radix=16)}")

  println("\n--- write 4 bytes one past the end ---")
  rt.store4(p + 32L, 1) catch {
    _ => ()
  }

  println("\n--- write to freed memory ---")
  rt.free(p) catch {
    _ => ()
  }
  rt.store1(p, 1) catch {
    _ => ()
  }

  println("\n--- leak check ---")
  leak_64_bytes(rt)
  println("allocated 64 bytes and dropped the only reference")
  let report = rt.do_leak_check() catch { _ => panic() }
  println(
    "leak check: \{report.leaks.length()} leak(s), \{report.total_bytes} byte(s)",
  )

  println("\ntotal error reports: \{rt.reports().length()}")
}
