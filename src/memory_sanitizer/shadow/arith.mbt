///|
/// Addition.
///
/// A sum bit depends on operand bits at or below it, so taint travels upwards
/// through carries. Everything from the lowest uninitialized operand bit up is
/// therefore tainted. MSan itself only unions the operand shadows here, which
/// can miss a carry out of a tainted region; smearing keeps this engine sound.
pub fn Val::add(a : Val, b : Val) -> Val {
  let m = mask(a.width)
  {
    bits: (a.bits + b.bits) & m,
    shadow: carry_shadow(a, b) & m,
    width: a.width,
  }
}

///|
pub fn Val::sub(a : Val, b : Val) -> Val {
  let m = mask(a.width)
  {
    bits: (a.bits - b.bits) & m,
    shadow: carry_shadow(a, b) & m,
    width: a.width,
  }
}

///|
pub fn Val::neg(a : Val) -> Val {
  let m = mask(a.width)
  {
    bits: (0UL - a.bits) & m,
    shadow: smear_up(ctz(a.shadow), a.width) & m,
    width: a.width,
  }
}

///|
fn carry_shadow(a : Val, b : Val) -> UInt64 {
  if a.shadow == 0 && b.shadow == 0 {
    return 0
  }
  let la = ctz(a.shadow)
  let lb = ctz(b.shadow)
  smear_up(if la < lb { la } else { lb }, a.width)
}

///|
/// Multiplication.
///
/// A product bit only depends on input bits at or below it, so uninitialized
/// bits travel upwards. Multiplying by a known power of two is an exact shift.
/// Otherwise the lowest tainted product bit is the lowest tainted input bit
/// plus the number of trailing zeros of the other (fully known) operand.
/// Zero is absorbing and clears the shadow entirely.
pub fn Val::mul(a : Val, b : Val) -> Val {
  let m = mask(a.width)
  let bits = (a.bits * b.bits) & m
  let s = if a.shadow == 0 && a.bits == 0 {
    0UL
  } else if b.shadow == 0 && b.bits == 0 {
    0UL
  } else if a.shadow == 0 && b.shadow == 0 {
    0UL
  } else if a.shadow == 0 && is_pow2(a.bits) {
    b.shadow << ctz(a.bits)
  } else if b.shadow == 0 && is_pow2(b.bits) {
    a.shadow << ctz(b.bits)
  } else if a.shadow == 0 {
    smear_up(ctz(b.shadow) + ctz(a.bits), a.width)
  } else if b.shadow == 0 {
    smear_up(ctz(a.shadow) + ctz(b.bits), a.width)
  } else {
    let la = ctz(a.shadow)
    let lb = ctz(b.shadow)
    smear_up(if la < lb { la } else { lb }, a.width)
  }
  { bits, shadow: s & m, width: a.width, }
}

///|
/// Unsigned division.
///
/// Division moves bits *downwards*, so a partial shadow cannot be trusted:
/// unless the divisor is a known power of two (an exact shift) any taint in the
/// dividend poisons the whole result. An uninitialized divisor poisons
/// everything as well.
pub fn Val::udiv(a : Val, b : Val) -> Val {
  let m = mask(a.width)
  let bits = if b.bits == 0 { 0UL } else { a.bits / b.bits }
  { bits: bits & m, shadow: div_shadow(a, b) & m, width: a.width, }
}

///|
pub fn Val::sdiv(a : Val, b : Val) -> Val {
  let m = mask(a.width)
  let x = a.signed_bits()
  let y = b.signed_bits()
  let bits = if y == 0 { 0UL } else { (x / y).reinterpret_as_uint64() }
  { bits: bits & m, shadow: div_shadow(a, b) & m, width: a.width, }
}

///|
pub fn Val::urem(a : Val, b : Val) -> Val {
  let m = mask(a.width)
  let bits = if b.bits == 0 { 0UL } else { a.bits % b.bits }
  let s = if b.shadow != 0 || b.bits == 0 {
    m
  } else if a.shadow == 0 {
    0UL
  } else if is_pow2(b.bits) {
    a.shadow & (b.bits - 1)
  } else {
    m
  }
  { bits: bits & m, shadow: s & m, width: a.width, }
}

///|
pub fn Val::srem(a : Val, b : Val) -> Val {
  let m = mask(a.width)
  let x = a.signed_bits()
  let y = b.signed_bits()
  let bits = if y == 0 { 0UL } else { (x % y).reinterpret_as_uint64() }
  let s = if b.shadow != 0 || b.bits == 0 {
    m
  } else if a.shadow == 0 {
    0UL
  } else if is_pow2(b.bits) {
    a.shadow & (b.bits - 1)
  } else {
    m
  }
  { bits: bits & m, shadow: s & m, width: a.width, }
}

///|
fn div_shadow(a : Val, b : Val) -> UInt64 {
  let m = mask(a.width)
  if b.shadow != 0 || b.bits == 0 {
    m
  } else if a.shadow == 0 {
    0UL
  } else if is_pow2(b.bits) {
    a.shadow >> ctz(b.bits)
  } else {
    m
  }
}
