///|
/// Bitwise AND.
///
/// A result bit is known when either operand contributes a *known zero*, or
/// when both bits are known. Written with `s` for shadow and `v` for payload:
/// `s = (sa|a) & (sb|b) & (sa|sb)`. The last term removes the both-known case.
pub fn Val::bit_and(a : Val, b : Val) -> Val {
  let m = mask(a.width)
  let s = (a.shadow | a.bits) & (b.shadow | b.bits) & (a.shadow | b.shadow)
  { bits: a.bits & b.bits & m, shadow: s & m, width: a.width, }
}

///|
/// Bitwise OR: a *known one* in either operand pins the result bit.
pub fn Val::bit_or(a : Val, b : Val) -> Val {
  let m = mask(a.width)
  let s = (a.shadow | a.bits.lnot()) &
    (b.shadow | b.bits.lnot()) &
    (a.shadow | b.shadow)
  { bits: (a.bits | b.bits) & m, shadow: s & m, width: a.width, }
}

///|
/// Bitwise XOR: every result bit needs both input bits.
pub fn Val::bit_xor(a : Val, b : Val) -> Val {
  let m = mask(a.width)
  {
    bits: (a.bits ^ b.bits) & m,
    shadow: (a.shadow | b.shadow) & m,
    width: a.width,
  }
}

///|
pub fn Val::bit_not(a : Val) -> Val {
  let m = mask(a.width)
  { bits: a.bits.lnot() & m, shadow: a.shadow & m, width: a.width, }
}
