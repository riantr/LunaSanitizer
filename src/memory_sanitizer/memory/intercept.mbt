///|
/// Copy payload *and* shadow. Overlap-safe, so it serves memcpy and memmove.
/// The caller must have validated both ranges.
pub fn Space::move_bytes(
  self : Space,
  dst : @base.Addr,
  src : @base.Addr,
  size : Int32,
) -> Unit {
  if size <= 0 || dst == src {
    return
  }
  if dst < src {
    for i in 0..<size {
      self.data[dst + i] = self.data[src + i]
      self.shadow[dst + i] = self.shadow[src + i]
    }
  } else {
    for i in 0..<size {
      let j = size - 1 - i
      self.data[dst + j] = self.data[src + j]
      self.shadow[dst + j] = self.shadow[src + j]
    }
  }
  self.move_origins(dst, src, size)
}

///|
/// `memset` with a known byte value clears the shadow.
pub fn Space::set_bytes(
  self : Space,
  dst : @base.Addr,
  value : Byte,
  size : Int32,
) -> Unit {
  self.fill(dst, size, value)
  self.set_origin(dst, size, @base.NO_ORIGIN)
}

///|
/// Store a compile-time constant (a string literal), fully initialized.
pub fn Space::write_bytes(
  self : Space,
  dst : @base.Addr,
  bytes : Bytes,
) -> Unit {
  for i in 0..<bytes.length() {
    let a = dst + i
    if a >= 0 && a < @base.SPACE_SIZE {
      self.data[a] = bytes[i]
      self.shadow[a] = 0
    }
  }
}

///|
/// `memcmp`. The result is uninitialized if a byte that could decide the
/// ordering is itself uninitialized; a difference between two known bytes
/// settles it regardless of taint elsewhere.
pub fn Space::compare_bytes(
  self : Space,
  a : @base.Addr,
  b : @base.Addr,
  size : Int32,
) -> @shadow.Val {
  let mut tainted = false
  for i in 0..<size {
    let sa = self.shadow_byte(a + i)
    let sb = self.shadow_byte(b + i)
    let da = self.data_byte(a + i)
    let db = self.data_byte(b + i)
    if sa != 0 || sb != 0 {
      tainted = true
    }
    if da != db {
      let decided = sa == 0 && sb == 0
      let r : UInt64 = if da < db { 0xFFFFFFFF } else { 1 }
      return @shadow.Val::raw(r, if decided { 0 } else { 0xFFFFFFFF }, 32)
    }
  }
  @shadow.Val::raw(0, if tainted { 0xFFFFFFFF } else { 0 }, 32)
}

///|
/// `strlen`. Scanning through an uninitialized byte means the length cannot be
/// known, so the result is tainted.
pub fn Space::str_len(self : Space, addr : @base.Addr) -> @shadow.Val {
  let mut n = 0
  let mut tainted = false
  while addr + n < @base.SPACE_SIZE {
    if self.shadow_byte(addr + n) != 0 {
      tainted = true
    }
    if self.data_byte(addr + n) == 0 {
      return @shadow.Val::raw(
        n.to_uint64(),
        if tainted {
          0xFFFFFFFFFFFFFFFF
        } else {
          0
        },
        64,
      )
    }
    n += 1
  }
  @shadow.Val::uninit(64)
}
