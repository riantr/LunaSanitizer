// Whitebox tests for the libc interceptors and container annotations.

///|
/// A fresh runtime plus a heap buffer pre-filled with `text` (NUL terminated).
fn buf_with(r : Runtime, text : String) -> Int64 {
  let n = text.length().to_int64() + 1L
  let p = alloc(r, n + 8L)
  let bytes = @utf8.encode(text)
  let mut i = 0
  while i < bytes.length() {
    match bytes.get(i) {
      Some(b) => r.mem.write8(p + i.to_int64(), b.to_int())
      None => ()
    }
    i = i + 1
  }
  r.mem.write8(p + n - 1L, 0)
  p
}

///|
test "memcpy copies and validates both ranges" {
  let r = fresh("")
  let dst = alloc(r, 16L)
  let src = buf_with(r, "hello")
  let n = r.memcpy(dst, src, 6L) catch { _ => 0L }
  assert_eq(n, dst)
  assert_eq(r.mem.read8(dst), 'h'.to_int())
  assert_eq(r.mem.read8(dst + 4L), 'o'.to_int())
  assert_eq(r.reports().length(), 0)
}

///|
test "memcpy reports a poisoned destination" {
  let r = fresh("")
  let dst = alloc(r, 8L)
  let src = alloc(r, 16L)
  ignore(r.memcpy(dst, src, 16L) catch { _ => 0L })
  assert_eq(last_kind(r), "heap-buffer-overflow")
  assert_eq(last_addr(r), dst + 8L)
}

///|
test "memcpy reports a poisoned source" {
  let r = fresh("")
  let dst = alloc(r, 32L)
  let src = alloc(r, 8L)
  ignore(r.memcpy(dst, src, 16L) catch { _ => 0L })
  assert_eq(last_kind(r), "heap-buffer-overflow")
  assert_eq(last_addr(r), src + 8L)
}

///|
test "memcpy rejects overlapping ranges" {
  let r = fresh("")
  let p = alloc(r, 32L)
  ignore(r.memcpy(p + 1L, p, 16L) catch { _ => 0L })
  assert_eq(last_kind(r), "memcpy-param-overlap")
}

///|
test "memmove allows overlap and copies correctly" {
  let r = fresh("")
  let p = alloc(r, 32L)
  for i in 0L..<4L {
    r.mem.write8(p + i, 'a'.to_int() + i.to_int())
  }
  ignore(r.memmove(p + 1L, p, 4L) catch { _ => 0L })
  assert_eq(r.mem.read8(p + 1L), 'a'.to_int())
  assert_eq(r.mem.read8(p + 4L), 'd'.to_int())
  assert_eq(r.reports().length(), 0)
}

///|
test "memset validates the destination" {
  let r = fresh("")
  let p = alloc(r, 8L)
  ignore(r.memset(p, 0x42, 8L) catch { _ => 0L })
  assert_eq(r.mem.read8(p), 0x42)
  assert_eq(r.mem.read8(p + 7L), 0x42)
  ignore(r.memset(p, 0, 9L) catch { _ => 0L })
  assert_eq(last_kind(r), "heap-buffer-overflow")
}

///|
test "memcmp compares and validates" {
  let r = fresh("")
  let a = buf_with(r, "abc")
  let b = buf_with(r, "abd")
  let order = r.memcmp(a, b, 3L) catch { _ => 0 }
  assert_true(order < 0)
  assert_eq(r.memcmp(a, a, 3L) catch { _ => 1 }, 0)
  ignore(r.memcmp(a, b, 100L) catch { _ => 0 })
  assert_eq(last_kind(r), "heap-buffer-overflow")
}

///|
test "memchr finds a byte within the checked range" {
  let r = fresh("")
  let p = buf_with(r, "hello")
  let found = r.memchr(p, 'l'.to_int(), 6L) catch { _ => 0L }
  assert_eq(found, p + 2L)
  assert_eq(r.memchr(p, 'z'.to_int(), 6L) catch { _ => 1L }, 0L)
}

///|
test "strlen measures and demands a readable terminator" {
  let r = fresh("strict_string_checks=1")
  let p = buf_with(r, "moonbit")
  assert_eq(r.strlen(p) catch { _ => -1L }, 7L)
  let unterminated = alloc(r, 8L)
  ignore(r.strlen(unterminated) catch { _ => 0L })
  assert_eq(last_kind(r), "heap-buffer-overflow")
}

///|
test "strnlen is bounded" {
  let r = fresh("")
  let p = buf_with(r, "abc")
  assert_eq(r.strnlen(p, 2L) catch { _ => -1L }, 2L)
  assert_eq(r.strnlen(p, 99L) catch { _ => -1L }, 3L)
}

///|
test "strcmp and strncmp" {
  let r = fresh("")
  let a = buf_with(r, "abc")
  let b = buf_with(r, "abd")
  assert_true((r.strcmp(a, b) catch { _ => 0 }) < 0)
  assert_eq(r.strncmp(a, b, 2L) catch { _ => 1 }, 0)
}

///|
test "strcasecmp folds ASCII case" {
  let r = fresh("")
  let a = buf_with(r, "MiXeD")
  let b = buf_with(r, "mixed")
  assert_eq(r.strcasecmp(a, b) catch { _ => 1 }, 0)
}

///|
test "strcpy validates the destination" {
  let r = fresh("")
  let src = buf_with(r, "12345678")
  let dst = alloc(r, 4L)
  ignore(r.strcpy(dst, src) catch { _ => 0L })
  assert_eq(last_kind(r), "heap-buffer-overflow")
  let good = alloc(r, 16L)
  ignore(r.strcpy(good, src) catch { _ => 0L })
  assert_eq(r.reports().length(), 1)
}

///|
test "strncpy pads with NUL and writes exactly size bytes" {
  let r = fresh("")
  let src = buf_with(r, "ab")
  let dst = alloc(r, 8L)
  ignore(r.strncpy(dst, src, 8L) catch { _ => 0L })
  assert_eq(r.mem.read8(dst), 'a'.to_int())
  assert_eq(r.mem.read8(dst + 1L), 'b'.to_int())
  assert_eq(r.mem.read8(dst + 2L), 0)
  assert_eq(r.mem.read8(dst + 7L), 0)
}

///|
test "strcat appends after the terminator" {
  let r = fresh("")
  let dst = alloc(r, 16L)
  let first = buf_with(r, "ab")
  let second = buf_with(r, "cd")
  ignore(r.strcpy(dst, first) catch { _ => 0L })
  ignore(r.strcat(dst, second) catch { _ => 0L })
  assert_eq(r.mem.read8(dst), 'a'.to_int())
  assert_eq(r.mem.read8(dst + 2L), 'c'.to_int())
  assert_eq(r.mem.read8(dst + 4L), 0)
}

///|
test "strncat rejects overlapping arguments" {
  let r = fresh("")
  let p = alloc(r, 32L)
  ignore(r.strcpy(p, buf_with(r, "abcdef")) catch { _ => 0L })
  ignore(r.strncat(p, p + 1L, 10L) catch { _ => 0L })
  assert_eq(last_kind(r), "strncat-param-overlap")
}

///|
test "strchr and strrchr locate bytes" {
  let r = fresh("")
  let p = buf_with(r, "abcabc")
  assert_eq(r.strchr(p, 'b'.to_int()) catch { _ => 0L }, p + 1L)
  assert_eq(r.strrchr(p, 'b'.to_int()) catch { _ => 0L }, p + 4L)
}

///|
test "strstr locates a needle" {
  let r = fresh("")
  let hay = buf_with(r, "hello world")
  let needle = buf_with(r, "wor")
  assert_eq(r.strstr(hay, needle) catch { _ => 0L }, hay + 6L)
  let missing = buf_with(r, "zzz")
  assert_eq(r.strstr(hay, missing) catch { _ => 1L }, 0L)
}

///|
test "replace_intrin=0 disables mem* checks" {
  let r = fresh("replace_intrin=0")
  let dst = alloc(r, 4L)
  let src = alloc(r, 64L)
  let result = r.memcpy(dst, src, 64L) catch { _ => 0L }
  assert_eq(result, dst)
  assert_eq(r.reports().length(), 0)
}

///|
test "replace_str=0 disables str* checks" {
  let r = fresh("replace_str=0")
  let dst = alloc(r, 4L)
  let src = buf_with(r, "1234567890")
  let result = r.strcpy(dst, src) catch { _ => 0L }
  assert_eq(result, dst)
  assert_eq(r.reports().length(), 0)
}

///|
test "bzero and explicit_bzero zero the range" {
  let r = fresh("")
  let p = alloc(r, 8L)
  ignore(r.memset(p, 0xff, 8L) catch { _ => 0L })
  r.bzero(p, 8L) catch {
    _ => ()
  }
  assert_eq(r.mem.read8(p), 0)
  ignore(r.memset(p, 0xff, 8L) catch { _ => 0L })
  r.explicit_bzero(p, 8L) catch {
    _ => ()
  }
  assert_eq(r.mem.read8(p + 7L), 0)
}

///|
test "bcopy reverses the memcpy argument order" {
  let r = fresh("")
  let dst = alloc(r, 8L)
  let src = buf_with(r, "xy")
  r.bcopy(src, dst, 3L) catch {
    _ => ()
  }
  assert_eq(r.mem.read8(dst), 'x'.to_int())
  assert_eq(r.mem.read8(dst + 1L), 'y'.to_int())
}

///|
test "check_io_buffer validates the transferred count" {
  let r = fresh("")
  let p = alloc(r, 16L)
  r.check_io_buffer(p, 16L, Read) catch {
    _ => ()
  }
  assert_eq(r.reports().length(), 0)
  r.check_io_buffer(p, 17L, Read) catch {
    _ => ()
  }
  assert_eq(last_kind(r), "heap-buffer-overflow")
}

///|
test "container annotation poisons the inactive tail" {
  let r = fresh("")
  let p = alloc(r, 64L)
  let end = p + 64L
  r.annotate_contiguous_container(p, end, p, p + 32L) catch {
    _ => ()
  }
  assert_eq(r.shadow.get(p + 31L), 0)
  assert_eq(r.shadow.get(p + 32L), CONTAINER_OVERFLOW_MAGIC)
  r.check_access(p + 32L, 1, Write) catch {
    _ => ()
  }
  assert_eq(last_kind(r), "container-overflow")
  assert_eq(last_addr(r), p + 32L)
}

///|
test "growing a container unpoisons the new tail" {
  let r = fresh("")
  let p = alloc(r, 64L)
  let end = p + 64L
  r.annotate_contiguous_container(p, end, p, p + 16L) catch {
    _ => ()
  }
  r.annotate_contiguous_container(p, end, p + 16L, p + 48L) catch {
    _ => ()
  }
  let before = r.reports().length()
  r.check_access(p + 47L, 1, Write) catch {
    _ => ()
  }
  assert_eq(r.reports().length(), before)
  r.check_access(p + 48L, 1, Write) catch {
    _ => ()
  }
  assert_eq(last_kind(r), "container-overflow")
}

///|
test "container annotation handles unaligned mid points" {
  let r = fresh("")
  let p = alloc(r, 32L)
  let end = p + 32L
  r.annotate_contiguous_container(p, end, p, p + 13L) catch {
    _ => ()
  }
  // Bytes [p, p+13) stay addressable, the rest of the granule and beyond is not.
  r.check_access(p + 12L, 1, Write) catch {
    _ => ()
  }
  assert_eq(r.reports().length(), 0)
  r.check_access(p + 13L, 1, Write) catch {
    _ => ()
  }
  assert_eq(last_kind(r), "container-overflow")
}

///|
test "find_bad_address verifies a consistent annotation" {
  let r = fresh("")
  let p = alloc(r, 64L)
  let end = p + 64L
  r.annotate_contiguous_container(p, end, p, p + 40L) catch {
    _ => ()
  }
  assert_eq(r.contiguous_container_find_bad_address(p, p + 40L, end), 0L)
  // Claiming more usable bytes than were unpoisoned must be caught.
  assert_true(
    r.contiguous_container_find_bad_address(p, p + 41L, end) >= p + 40L,
  )
}

///|
test "double-ended annotation moves both edges" {
  let r = fresh("")
  let p = alloc(r, 64L)
  let end = p + 64L
  r.annotate_contiguous_container(p, end, p, p + 32L) catch {
    _ => ()
  }
  r.annotate_double_ended_contiguous_container(
    p,
    end,
    p,
    p + 32L,
    p + 8L,
    p + 24L,
  ) catch {
    _ => ()
  }
  let before = r.reports().length()
  r.check_access(p + 8L, 1, Write) catch {
    _ => ()
  }
  r.check_access(p + 16L, 1, Write) catch {
    _ => ()
  }
  assert_eq(r.reports().length(), before)
  r.check_access(p + 7L, 1, Write) catch {
    _ => ()
  }
  assert_eq(last_kind(r), "container-overflow")
  r.check_access(p + 24L, 1, Write) catch {
    _ => ()
  }
  assert_eq(last_kind(r), "container-overflow")
}

///|
test "poison_container and unpoison_container bracket a range" {
  let r = fresh("")
  let p = alloc(r, 32L)
  let end = p + 32L
  r.poison_container(p, end, p) catch {
    _ => ()
  }
  assert_eq(r.shadow.get(p), CONTAINER_OVERFLOW_MAGIC)
  r.unpoison_container(p, end) catch {
    _ => ()
  }
  assert_eq(r.shadow.get(p), 0)
  assert_eq(r.shadow.get(p + 31L), 0)
}

///|
test "detect_container_overflow=0 disables annotations" {
  let r = fresh("detect_container_overflow=0")
  let p = alloc(r, 64L)
  let end = p + 64L
  r.annotate_contiguous_container(p, end, p, p + 32L) catch {
    _ => ()
  }
  assert_eq(r.shadow.get(p + 32L), 0)
  r.check_access(p + 32L, 1, Write) catch {
    _ => ()
  }
  assert_eq(r.reports().length(), 0)
}

///|
test "annotation rejects an unaligned range" {
  let r = fresh("")
  let p = alloc(r, 64L)
  r.annotate_contiguous_container(p + 1L, p + 64L, p + 1L, p + 32L) catch {
    _ => ()
  }
  assert_eq(last_kind(r), "invalid-pointer-pair")
}

///|
test "SanitizedBuffer checks every access" {
  let r = fresh("")
  let buf = SanitizedBuffer::new(16L) catch { _ => panic() }
  buf.set(0L, 0x41) catch {
    _ => ()
  }
  assert_eq(buf.get(0L) catch { _ => 0 }, 0x41)
  buf.set(16L, 0x42) catch {
    _ => ()
  }
  assert_eq(last_kind(r), "heap-buffer-overflow")
  buf.free() catch {
    _ => ()
  }
}

///|
test "SanitizedBuffer round-trips strings" {
  let r = fresh("")
  let buf = SanitizedBuffer::new(32L) catch { _ => panic() }
  buf.write_string("moonbit") catch {
    _ => ()
  }
  assert_eq(buf.to_string() catch { _ => "" }, "moonbit")
  let text = buf.to_string() catch { _ => "" }
  assert_eq(text, "moonbit")
  buf.free() catch {
    _ => ()
  }
}

///|
test "SanitizedBuffer copy_from respects the smaller size" {
  let r = fresh("")
  let a = SanitizedBuffer::new(8L) catch { _ => panic() }
  let b = SanitizedBuffer::new(16L) catch { _ => panic() }
  a.fill(0x5a) catch {
    _ => ()
  }
  b.copy_from(a) catch {
    _ => ()
  }
  assert_eq(b.get(7L) catch { _ => 0 }, 0x5a)
  assert_eq(b.get(8L) catch { _ => 0 }, 0xbe)
  a.free() catch {
    _ => ()
  }
  b.free() catch {
    _ => ()
  }
}
