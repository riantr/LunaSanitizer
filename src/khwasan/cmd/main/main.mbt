///|
/// A small tour of what the sanitizer detects.
fn main {
  if !@khwasan.native_memory_available() {
    println("the sanitizer needs a native target")
    return
  }
  @khwasan.__khwasan_init_with("halt_on_error=0:verbosity=1") catch {
    _ => ()
  }
  println("backend: \{@khwasan.__khwasan_backend_name()}")
  println("")
  demo_overflow() catch {
    _ => ()
  }
  demo_use_after_free() catch {
    _ => ()
  }
  demo_tag_mismatch() catch {
    _ => ()
  }
  demo_leak() catch {
    _ => ()
  }
}

///|
/// Read past the end of a tagged allocation.
fn demo_overflow() -> Unit raise @khwasan.KhwasanError {
  println("--- heap overflow ---")
  let ptr = @khwasan.khwasan_malloc(32)
  let rt = @khwasan.runtime()
  rt.check_access(@khwasan.ptr_offset(ptr, 32L), 4L, @khwasan.AccessKind::Read) catch {
    _ => ()
  }
  rt.check_access(
    @khwasan.ptr_offset(ptr, 4096L),
    4L,
    @khwasan.AccessKind::Read,
  ) catch {
    _ => ()
  }
  @khwasan.khwasan_free(ptr)
  println("")
}

///|
/// Use a pointer after the block it points to has been released.
fn demo_use_after_free() -> Unit raise @khwasan.KhwasanError {
  println("--- use after free ---")
  let ptr = @khwasan.khwasan_malloc(32)
  @khwasan.khwasan_free(ptr)
  let rt = @khwasan.runtime()
  rt.check_access(ptr, 4L, @khwasan.AccessKind::Read) catch {
    _ => ()
  }
  println("")
}

///|
/// Use a pointer whose tag does not match the block it points to.
fn demo_tag_mismatch() -> Unit raise @khwasan.KhwasanError {
  println("--- tag mismatch ---")
  let ptr = @khwasan.khwasan_malloc(32)
  let forged = @khwasan.__khwasan_make_tagged_ptr(
    @khwasan.__khwasan_ptr_address(ptr),
    (@khwasan.__khwasan_ptr_tag(ptr) + 1) % 15,
  )
  let rt = @khwasan.runtime()
  rt.check_access(forged, 4L, @khwasan.AccessKind::Read) catch {
    _ => ()
  }
  @khwasan.khwasan_free(ptr)
  println("")
}

///|
/// Forget to release an allocation.
fn demo_leak() -> Unit raise @khwasan.KhwasanError {
  println("--- leak ---")
  let _ptr = @khwasan.khwasan_malloc(128)
  @khwasan.__khwasan_check_leaks()
  println("")
}
