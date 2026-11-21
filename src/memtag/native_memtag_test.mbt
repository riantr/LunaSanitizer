// Tests of the native bridge.
//
// The file only builds for the native and the llvm target, because the bridge
// reaches the real memory of the process there.

///|
test "the native allocator tags the memory it hands out" {
  @nativemem.set_native_tagging(1)
  let ptr = @nativemem.malloc(128L)
  assert_true(ptr != 0L)
  let tag = @nativemem.native_tag_of(ptr)
  assert_true(tag > 0)
  assert_true(tag <= 15)
  // Every granule of the allocation carries the same tag.
  assert_eq(@nativemem.native_tag_of(ptr + 16L), tag)
  assert_eq(@nativemem.native_tag_of(ptr + 112L), tag)
  @nativemem.free(ptr)
}

///|
test "the tag of a native allocation disappears when it is freed" {
  @nativemem.set_native_tagging(1)
  let ptr = @nativemem.malloc(64L)
  assert_true(@nativemem.native_tag_of(ptr) != 0)
  @nativemem.free(ptr)
  assert_eq(@nativemem.native_tag_of(ptr), 0)
}

///|
test "the native tagging can be switched off" {
  @nativemem.set_native_tagging(0)
  let ptr = @nativemem.malloc(64L)
  assert_eq(@nativemem.native_tag_of(ptr), 0)
  @nativemem.free(ptr)
  @nativemem.set_native_tagging(1)
}

///|
test "the sanitizer reaches the native memory" {
  let rt = @memtag.Runtime::new(@memtag.Native)
  rt.init_with("halt_on_error=0:log_path=none") catch {
    _ => ()
  }
  let p = rt.allocate(64L) catch { _ => 0L }
  assert_true(p != 0L)
  let tag = @memtag.tag_of_pointer(p)
  assert_eq(rt.granule_tag(@memtag.address_of(p)), tag)
  rt.store8(p, 0x1122334455667788L) catch {
    _ => ()
  }
  assert_eq(rt.load8(p) catch { _ => 0L }, 0x1122334455667788L)
  assert_eq(rt.reports().length(), 0)
}
