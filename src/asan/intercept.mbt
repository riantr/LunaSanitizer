// libc interceptors.
//
// Every interceptor validates the ranges it is about to touch *before* doing
// the work, exactly as compiler-rt's ASan interceptors do. `replace_intrin`
// gates the mem* family, `replace_str` gates the str* family, and
// `strict_string_checks` additionally requires NUL terminators to be readable.

///|
/// Unchecked length scan used to size the ranges the interceptors validate.
fn Runtime::raw_strlen(self : Runtime, s : Int64) -> Int64 {
  let mut n = 0L
  while self.mem.read8(s + n) != 0 {
    n = n + 1L
  }
  n
}

///|
/// Bounded length scan, as `strnlen`.
fn Runtime::raw_strnlen(self : Runtime, s : Int64, maxlen : Int64) -> Int64 {
  let mut n = 0L
  while n < maxlen && self.mem.read8(s + n) != 0 {
    n = n + 1L
  }
  n
}

///|
/// True when `[a, a + asize)` and `[b, b + bsize)` share any byte.
fn ranges_overlap(a : Int64, asize : Int64, b : Int64, bsize : Int64) -> Bool {
  asize > 0L && bsize > 0L && a < b + bsize && b < a + asize
}

///|
/// `memcpy`: validate both ranges and reject overlapping arguments.
pub fn Runtime::memcpy(
  self : Runtime,
  dst : Int64,
  src : Int64,
  n : Int64,
) -> Int64 raise AsanError {
  ensure_init()
  if n < 0L {
    self.report_error(NegativeSizeParam, dst, n.to_int(), Write)
    return dst
  }
  if n == 0L {
    return dst
  }
  if self.options.replace_intrin {
    if dst != src && ranges_overlap(dst, n, src, n) {
      self.report_error(MemcpyParamOverlap, dst, n.to_int(), Write, extra=[
        "memcpy argument memory ranges overlap, dst=\{hex(dst)} src=\{hex(src)} size=\{n}",
      ])
    }
    self.check_range(src, n, Read)
    self.check_range(dst, n, Write)
  }
  self.mem.copy(dst, src, n)
  dst
}

///|
/// `memmove`: overlapping arguments are legal, so only the ranges are checked.
pub fn Runtime::memmove(
  self : Runtime,
  dst : Int64,
  src : Int64,
  n : Int64,
) -> Int64 raise AsanError {
  ensure_init()
  if n < 0L {
    self.report_error(NegativeSizeParam, dst, n.to_int(), Write)
    return dst
  }
  if n == 0L {
    return dst
  }
  if self.options.replace_intrin {
    self.check_range(src, n, Read)
    self.check_range(dst, n, Write)
  }
  self.mem.move(dst, src, n)
  dst
}

///|
/// `memset`: validate the destination range, then fill.
pub fn Runtime::memset(
  self : Runtime,
  dst : Int64,
  value : Int32,
  n : Int64,
) -> Int64 raise AsanError {
  ensure_init()
  if n < 0L {
    self.report_error(NegativeSizeParam, dst, n.to_int(), Write)
    return dst
  }
  if n == 0L {
    return dst
  }
  if self.options.replace_intrin {
    self.check_range(dst, n, Write)
  }
  self.mem.fill(dst, n, value)
  dst
}

///|
/// `memcmp`: validate both ranges, then compare lexicographically.
pub fn Runtime::memcmp(
  self : Runtime,
  a : Int64,
  b : Int64,
  n : Int64,
) -> Int32 raise AsanError {
  ensure_init()
  if n < 0L {
    self.report_error(NegativeSizeParam, a, n.to_int(), Read)
    return 0
  }
  if n > 0L && self.options.replace_intrin {
    self.check_range(a, n, Read)
    self.check_range(b, n, Read)
  }
  let mut i = 0L
  while i < n {
    let x = self.mem.read8(a + i)
    let y = self.mem.read8(b + i)
    if x != y {
      return x - y
    }
    i = i + 1L
  }
  0
}

///|
/// `bcmp`: BSD spelling of `memcmp`.
pub fn Runtime::bcmp(
  self : Runtime,
  a : Int64,
  b : Int64,
  n : Int64,
) -> Int32 raise AsanError {
  self.memcmp(a, b, n)
}

///|
/// `memchr`: validate the scanned range, then search for `value`.
pub fn Runtime::memchr(
  self : Runtime,
  s : Int64,
  value : Int32,
  n : Int64,
) -> Int64 raise AsanError {
  ensure_init()
  if n < 0L {
    self.report_error(NegativeSizeParam, s, n.to_int(), Read)
    return 0L
  }
  if n > 0L && self.options.replace_intrin {
    self.check_range(s, n, Read)
  }
  let target = value & 0xff
  let mut i = 0L
  while i < n {
    if self.mem.read8(s + i) == target {
      return s + i
    }
    i = i + 1L
  }
  0L
}

///|
/// `bzero` / `explicit_bzero`: validate, then zero. The explicit variant must
/// not be elided, so it always performs the fill.
pub fn Runtime::bzero(
  self : Runtime,
  dst : Int64,
  n : Int64,
) -> Unit raise AsanError {
  ignore(self.memset(dst, 0, n))
}

///|
pub fn Runtime::explicit_bzero(
  self : Runtime,
  dst : Int64,
  n : Int64,
) -> Unit raise AsanError {
  ignore(self.memset(dst, 0, n))
}

///|
/// `bcopy(src, dst, n)`: note the BSD argument order is the reverse of memcpy.
pub fn Runtime::bcopy(
  self : Runtime,
  src : Int64,
  dst : Int64,
  n : Int64,
) -> Unit raise AsanError {
  ignore(self.memmove(dst, src, n))
}

///|
/// `strlen`: measure, then validate `[s, length + 1)` under strict checks.
pub fn Runtime::strlen(self : Runtime, s : Int64) -> Int64 raise AsanError {
  ensure_init()
  let length = self.raw_strlen(s)
  if self.options.replace_str && self.options.strict_string_checks {
    self.check_range(s, length + 1L, Read)
  }
  length
}

///|
/// `strnlen`: the terminator is only required when the scan stopped early.
pub fn Runtime::strnlen(
  self : Runtime,
  s : Int64,
  maxlen : Int64,
) -> Int64 raise AsanError {
  ensure_init()
  if maxlen < 0L {
    self.report_error(NegativeSizeParam, s, maxlen.to_int(), Read)
    return 0L
  }
  let length = self.raw_strnlen(s, maxlen)
  if self.options.replace_str && self.options.strict_string_checks {
    let extra = if length < maxlen { 1L } else { 0L }
    self.check_range(s, length + extra, Read)
  }
  length
}

///|
/// `strcmp`: validate both strings including their terminators.
pub fn Runtime::strcmp(
  self : Runtime,
  a : Int64,
  b : Int64,
) -> Int32 raise AsanError {
  ensure_init()
  let la = self.raw_strlen(a)
  let lb = self.raw_strlen(b)
  if self.options.replace_str {
    self.check_range(a, la + 1L, Read)
    self.check_range(b, lb + 1L, Read)
  }
  let n = if la < lb { la } else { lb }
  let mut i = 0L
  while i <= n {
    let x = self.mem.read8(a + i)
    let y = self.mem.read8(b + i)
    if x != y {
      return x - y
    }
    i = i + 1L
  }
  0
}

///|
/// `strncmp`: compare at most `n` bytes, stopping at a terminator.
pub fn Runtime::strncmp(
  self : Runtime,
  a : Int64,
  b : Int64,
  n : Int64,
) -> Int32 raise AsanError {
  ensure_init()
  if n < 0L {
    self.report_error(NegativeSizeParam, a, n.to_int(), Read)
    return 0
  }
  if n == 0L {
    return 0
  }
  let la = self.raw_strnlen(a, n)
  let lb = self.raw_strnlen(b, n)
  if self.options.replace_str {
    self.check_range(a, la + (if la < n { 1L } else { 0L }), Read)
    self.check_range(b, lb + (if lb < n { 1L } else { 0L }), Read)
  }
  let limit = if la < lb { la } else { lb }
  let mut i = 0L
  while i <= limit && i < n {
    let x = self.mem.read8(a + i)
    let y = self.mem.read8(b + i)
    if x != y {
      return x - y
    }
    i = i + 1L
  }
  0
}

///|
fn ascii_lower(c : Int32) -> Int32 {
  if c >= 65 && c <= 90 {
    c + 32
  } else {
    c
  }
}

///|
/// `strcasecmp`: locale-independent ASCII case folding.
pub fn Runtime::strcasecmp(
  self : Runtime,
  a : Int64,
  b : Int64,
) -> Int32 raise AsanError {
  ensure_init()
  let la = self.raw_strlen(a)
  let lb = self.raw_strlen(b)
  if self.options.replace_str {
    self.check_range(a, la + 1L, Read)
    self.check_range(b, lb + 1L, Read)
  }
  let n = if la < lb { la } else { lb }
  let mut i = 0L
  while i <= n {
    let x = ascii_lower(self.mem.read8(a + i))
    let y = ascii_lower(self.mem.read8(b + i))
    if x != y {
      return x - y
    }
    i = i + 1L
  }
  0
}

///|
/// `strncasecmp`.
pub fn Runtime::strncasecmp(
  self : Runtime,
  a : Int64,
  b : Int64,
  n : Int64,
) -> Int32 raise AsanError {
  ensure_init()
  if n <= 0L {
    if n < 0L {
      self.report_error(NegativeSizeParam, a, n.to_int(), Read)
    }
    return 0
  }
  let la = self.raw_strnlen(a, n)
  let lb = self.raw_strnlen(b, n)
  if self.options.replace_str {
    self.check_range(a, la + (if la < n { 1L } else { 0L }), Read)
    self.check_range(b, lb + (if lb < n { 1L } else { 0L }), Read)
  }
  let limit = if la < lb { la } else { lb }
  let mut i = 0L
  while i <= limit && i < n {
    let x = ascii_lower(self.mem.read8(a + i))
    let y = ascii_lower(self.mem.read8(b + i))
    if x != y {
      return x - y
    }
    i = i + 1L
  }
  0
}

///|
/// `strcpy`: the destination must hold `strlen(src) + 1` writable bytes.
pub fn Runtime::strcpy(
  self : Runtime,
  dst : Int64,
  src : Int64,
) -> Int64 raise AsanError {
  ensure_init()
  let from_size = self.raw_strlen(src) + 1L
  if self.options.replace_str {
    self.check_range(src, from_size, Read)
    self.check_range(dst, from_size, Write)
  }
  self.mem.copy(dst, src, from_size)
  dst
}

///|
/// `strncpy`: always writes exactly `size` bytes, padding with NUL.
pub fn Runtime::strncpy(
  self : Runtime,
  dst : Int64,
  src : Int64,
  size : Int64,
) -> Int64 raise AsanError {
  ensure_init()
  if size < 0L {
    self.report_error(NegativeSizeParam, dst, size.to_int(), Write)
    return dst
  }
  if size == 0L {
    return dst
  }
  let copy_size = self.raw_strnlen(src, size)
  if self.options.replace_str {
    let read_size = copy_size + (if copy_size < size { 1L } else { 0L })
    self.check_range(src, read_size, Read)
    self.check_range(dst, size, Write)
  }
  self.mem.copy(dst, src, copy_size)
  if size > copy_size {
    self.mem.fill(dst + copy_size, size - copy_size, 0)
  }
  dst
}

///|
/// `strcat`: append after the destination's terminator.
pub fn Runtime::strcat(
  self : Runtime,
  dst : Int64,
  src : Int64,
) -> Int64 raise AsanError {
  ensure_init()
  let to_length = self.raw_strlen(dst)
  let from_size = self.raw_strlen(src) + 1L
  if self.options.replace_str {
    self.check_range(dst, to_length + 1L, Read)
    self.check_range(src, from_size, Read)
    self.check_range(dst + to_length, from_size, Write)
  }
  self.mem.copy(dst + to_length, src, from_size)
  dst
}

///|
/// `strncat`: append at most `size` source bytes plus a terminator, and reject
/// overlapping arguments with `strncat-param-overlap`.
pub fn Runtime::strncat(
  self : Runtime,
  dst : Int64,
  src : Int64,
  size : Int64,
) -> Int64 raise AsanError {
  ensure_init()
  if size < 0L {
    self.report_error(NegativeSizeParam, dst, size.to_int(), Write)
    return dst
  }
  let to_length = self.raw_strlen(dst)
  let copy_size = self.raw_strnlen(src, size)
  let from_size = copy_size + (if copy_size < size { 1L } else { 0L })
  if self.options.replace_str {
    if ranges_overlap(dst + to_length, copy_size + 1L, src, from_size) {
      self.report_error(
        StrncatParamOverlap,
        dst + to_length,
        (copy_size + 1L).to_int(),
        Write,
        extra=[
          "strncat argument memory ranges overlap, dst=\{hex(dst)} src=\{hex(src)}",
        ],
      )
    }
    self.check_range(dst, to_length + 1L, Read)
    self.check_range(src, from_size, Read)
    self.check_range(dst + to_length, copy_size + 1L, Write)
  }
  self.mem.copy(dst + to_length, src, copy_size)
  self.mem.write8(dst + to_length + copy_size, 0)
  dst
}

///|
/// `strchr`: locate the first occurrence of `value`, including the terminator.
pub fn Runtime::strchr(
  self : Runtime,
  s : Int64,
  value : Int32,
) -> Int64 raise AsanError {
  ensure_init()
  let length = self.raw_strlen(s)
  if self.options.replace_str {
    self.check_range(s, length + 1L, Read)
  }
  let target = value & 0xff
  let mut i = 0L
  while i <= length {
    if self.mem.read8(s + i) == target {
      return s + i
    }
    i = i + 1L
  }
  0L
}

///|
/// `strrchr`: locate the last occurrence of `value`.
pub fn Runtime::strrchr(
  self : Runtime,
  s : Int64,
  value : Int32,
) -> Int64 raise AsanError {
  ensure_init()
  let length = self.raw_strlen(s)
  if self.options.replace_str {
    self.check_range(s, length + 1L, Read)
  }
  let target = value & 0xff
  let mut i = length
  while i >= 0L {
    if self.mem.read8(s + i) == target {
      return s + i
    }
    i = i - 1L
  }
  0L
}

///|
/// `strstr`: locate the first occurrence of the NUL-terminated `needle`.
pub fn Runtime::strstr(
  self : Runtime,
  haystack : Int64,
  needle : Int64,
) -> Int64 raise AsanError {
  ensure_init()
  let hlen = self.raw_strlen(haystack)
  let nlen = self.raw_strlen(needle)
  if self.options.replace_str {
    self.check_range(haystack, hlen + 1L, Read)
    self.check_range(needle, nlen + 1L, Read)
  }
  if nlen == 0L {
    return haystack
  }
  let mut i = 0L
  while i + nlen <= hlen {
    let mut j = 0L
    let mut matched = true
    while j < nlen {
      if self.mem.read8(haystack + i + j) != self.mem.read8(needle + j) {
        matched = false
        break
      }
      j = j + 1L
    }
    if matched {
      return haystack + i
    }
    i = i + 1L
  }
  0L
}

///|
/// Interceptor for I/O entry points (`read`, `write`, `pread`, `pwrite`,
/// `recv`, `send`, ...): validate the `count` bytes the call actually moved.
pub fn Runtime::check_io_buffer(
  self : Runtime,
  buf : Int64,
  count : Int64,
  access : AccessKind,
) -> Unit raise AsanError {
  if count <= 0L {
    return
  }
  self.check_range(buf, count, access)
}

///|
/// `__asan_handle_string_plus_mem`: report when a string function is handed a
/// buffer that is not a string at all.
pub fn Runtime::report_string_plus_mem(
  self : Runtime,
  addr : Int64,
  size : Int64,
) -> Unit raise AsanError {
  self.report_error(StringPlusMem, addr, size.to_int(), Read, extra=[
    "string function argument is not a NUL-terminated string",
  ])
}
