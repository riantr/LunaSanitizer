///|
test "mask and bit helpers" {
  assert_eq(@shadow.mask(8), 0xFF)
  assert_eq(@shadow.mask(16), 0xFFFF)
  assert_eq(@shadow.mask(32), 0xFFFFFFFF)
  assert_eq(@shadow.mask(64), 0xFFFFFFFFFFFFFFFF)
  assert_eq(@shadow.ctz(0), 64)
  assert_eq(@shadow.ctz(1), 0)
  assert_eq(@shadow.ctz(0x80), 7)
  assert_eq(@shadow.ctz(0x18), 3)
  assert_true(@shadow.is_pow2(8))
  assert_true(!@shadow.is_pow2(6))
  assert_true(!@shadow.is_pow2(0))
  assert_eq(@shadow.smear_up(0, 8), 0xFF)
  assert_eq(@shadow.smear_up(3, 8), 0xF8)
  assert_eq(@shadow.smear_up(8, 8), 0)
}

///|
test "AND with a known zero clears those shadow bits" {
  let a = @shadow.Val::raw(0x00, 0xFF, 8)
  let zero = @shadow.Val::defined(0x00, 8)
  // x & 0 is always 0, no matter how uninitialized x is.
  assert_eq(@shadow.Val::bit_and(a, zero).shadow, 0x00)
  let mask_low = @shadow.Val::defined(0x0F, 8)
  // The mask's known zeros clear the high nibble; the low nibble stays tainted.
  assert_eq(@shadow.Val::bit_and(a, mask_low).shadow, 0x0F)
}

///|
test "OR with a known one clears those shadow bits" {
  let a = @shadow.Val::raw(0x00, 0xFF, 8)
  let ones = @shadow.Val::defined(0xFF, 8)
  assert_eq(@shadow.Val::bit_or(a, ones).shadow, 0x00)
  let high = @shadow.Val::defined(0xF0, 8)
  assert_eq(@shadow.Val::bit_or(a, high).shadow, 0x0F)
}

///|
test "XOR and NOT keep every tainted bit" {
  let a = @shadow.Val::raw(0x0F, 0xF0, 8)
  let b = @shadow.Val::raw(0x33, 0x0C, 8)
  assert_eq(@shadow.Val::bit_xor(a, b).shadow, 0xFC)
  assert_eq(@shadow.Val::bit_not(a).shadow, 0xF0)
}

///|
test "addition smears taint upwards through carries" {
  // a in {7, 15}, b = 1 -> results {8, 16}: bit 4 varies, so it must be tainted.
  let a = @shadow.Val::raw(0x07, 0x08, 8)
  let b = @shadow.Val::defined(1, 8)
  assert_eq(@shadow.Val::add(a, b).shadow, 0xF8)
  let clean = @shadow.Val::defined(3, 8)
  assert_eq(@shadow.Val::add(clean, b).shadow, 0)
}

///|
test "multiplication by a known power of two is an exact shift" {
  let a = @shadow.Val::raw(0x00, 0x04, 8)
  let four = @shadow.Val::defined(4, 8)
  assert_eq(@shadow.Val::mul(a, four).shadow, 0x10)
  let zero = @shadow.Val::defined(0, 8)
  assert_eq(@shadow.Val::mul(a, zero).shadow, 0x00)
  // a = 6 has one trailing zero, so taint in b starts one bit higher.
  let six = @shadow.Val::defined(6, 8)
  let b = @shadow.Val::raw(0x00, 0x01, 8)
  assert_eq(@shadow.Val::mul(six, b).shadow, 0xFE)
}

///|
test "shifts move the shadow with the payload" {
  let a = @shadow.Val::raw(0x0F, 0x0F, 8)
  let two = @shadow.Val::defined(2, 8)
  assert_eq(@shadow.Val::shl(a, two).shadow, 0x3C)
  assert_eq(@shadow.Val::lshr(a, two).shadow, 0x03)
  let unknown = @shadow.Val::uninit(8)
  assert_eq(@shadow.Val::shl(a, unknown).shadow, 0xFF)
  assert_eq(@shadow.Val::lshr(a, unknown).shadow, 0xFF)
}

///|
test "arithmetic shift right inherits the sign bit's shadow" {
  // Sign bit (7) is uninitialized: the vacated high bits must stay tainted.
  let a = @shadow.Val::raw(0x00, 0x80, 8)
  let two = @shadow.Val::defined(2, 8)
  assert_eq(@shadow.Val::ashr(a, two).shadow, 0xE0)
  // Sign bit known: vacated bits are known copies of it.
  let b = @shadow.Val::raw(0x80, 0x01, 8)
  assert_eq(@shadow.Val::ashr(b, two).shadow, 0x00)
}

///|
test "division is exact for powers of two and conservative otherwise" {
  let a = @shadow.Val::raw(0x00, 0xF0, 8)
  let four = @shadow.Val::defined(4, 8)
  assert_eq(@shadow.Val::udiv(a, four).shadow, 0x3C)
  assert_eq(@shadow.Val::urem(a, four).shadow, 0x00)
  let three = @shadow.Val::defined(3, 8)
  assert_eq(@shadow.Val::udiv(a, three).shadow, 0xFF)
  let uninit_divisor = @shadow.Val::raw(0x04, 0x01, 8)
  assert_eq(@shadow.Val::udiv(a, uninit_divisor).shadow, 0xFF)
}

///|
test "equality can be decided by a known differing bit" {
  let a = @shadow.Val::raw(0x01, 0xF0, 8)
  let b = @shadow.Val::raw(0x02, 0xF0, 8)
  // Low bits are known and differ, so `a == b` is definitely false.
  assert_eq(@shadow.Val::cmp(@shadow.Pred::Eq, a, b).shadow, 0)
  let c = @shadow.Val::raw(0x01, 0xF0, 8)
  assert_eq(@shadow.Val::cmp(@shadow.Pred::Eq, a, c).shadow, 1)
  assert_eq(@shadow.Val::cmp(@shadow.Pred::Slt, a, c).shadow, 1)
}

///|
test "select with an uninitialized condition keeps agreeing bits" {
  let cond = @shadow.Val::raw(0x00, 0x01, 32)
  let a = @shadow.Val::raw(0x0F, 0xF0, 8)
  let b = @shadow.Val::raw(0x0F, 0xF0, 8)
  // Both arms are identical, so the choice cannot matter.
  assert_eq(@shadow.Val::select(cond, a, b).shadow, 0xF0)
  let c = @shadow.Val::raw(0x03, 0xF0, 8)
  // Bits 2 and 3 are known and differ between the arms.
  assert_eq(@shadow.Val::select(cond, a, c).shadow, 0xFC)
  let defined_cond = @shadow.Val::defined(1, 32)
  assert_eq(@shadow.Val::select(defined_cond, a, c).shadow, 0xF0)
}

///|
test "casts track the sign bit" {
  let a = @shadow.Val::raw(0x80, 0x80, 8)
  let wide = @shadow.Val::sext(a, 16)
  assert_eq(wide.shadow, 0xFF80)
  assert_eq(wide.bits, 0xFF80)
  let z = @shadow.Val::zext(a, 16)
  assert_eq(z.shadow, 0x0080)
  assert_eq(@shadow.Val::trunc(wide, 8).shadow, 0x80)
  let known_sign = @shadow.Val::raw(0x80, 0x01, 8)
  assert_eq(@shadow.Val::sext(known_sign, 16).shadow, 0x0001)
}

///|
test "logical operators short-circuit on known operands" {
  let uninit = @shadow.Val::uninit(32)
  let zero = @shadow.Val::defined(0, 32)
  let one = @shadow.Val::defined(1, 32)
  assert_eq(@shadow.Val::logical_and(zero, uninit).shadow, 0)
  assert_eq(@shadow.Val::logical_or(one, uninit).shadow, 0)
  assert_eq(@shadow.Val::logical_and(one, uninit).shadow, 1)
  assert_eq(@shadow.Val::logical_not(uninit).shadow, 1)
  // A known set bit proves the value is non-zero even if other bits are tainted.
  let partly = @shadow.Val::raw(0x02, 0xFD, 32)
  assert_eq(@shadow.Val::logical_not(partly).shadow, 0)
}
