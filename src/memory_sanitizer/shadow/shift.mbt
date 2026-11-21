///|
/// Shift left. An uninitialized shift amount makes the whole result
/// indeterminate; a known amount shifts the shadow along with the payload and
/// fills the vacated low bits with known zeros.
pub fn Val::shl(a : Val, b : Val) -> Val {
  let m = mask(a.width)
  if b.shadow != 0 {
    return { bits: 0, shadow: m, width: a.width, }
  }
  if b.bits >= a.width.to_uint64() {
    return Val::zero(a.width)
  }
  let n = b.bits.to_int()
  { bits: (a.bits << n) & m, shadow: (a.shadow << n) & m, width: a.width, }
}

///|
/// Logical shift right; vacated high bits are known zeros.
pub fn Val::lshr(a : Val, b : Val) -> Val {
  let m = mask(a.width)
  if b.shadow != 0 {
    return { bits: 0, shadow: m, width: a.width, }
  }
  if b.bits >= a.width.to_uint64() {
    return Val::zero(a.width)
  }
  let n = b.bits.to_int()
  { bits: (a.bits >> n) & m, shadow: (a.shadow >> n) & m, width: a.width, }
}

///|
/// Arithmetic shift right. The vacated high bits replicate the sign bit, so
/// they inherit the *sign bit's* shadow rather than becoming known.
pub fn Val::ashr(a : Val, b : Val) -> Val {
  let m = mask(a.width)
  if b.shadow != 0 {
    return { bits: 0, shadow: m, width: a.width, }
  }
  if b.bits >= a.width.to_uint64() {
    let sign_shadow = (a.shadow >> (a.width - 1)) & 1
    let sign = (a.bits >> (a.width - 1)) & 1
    return {
      bits: if sign == 1 {
        m
      } else {
        0
      },
      shadow: if sign_shadow == 1 {
        m
      } else {
        0
      },
      width: a.width,
    }
  }
  let n = b.bits.to_int()
  let sign = (a.bits >> (a.width - 1)) & 1
  let sign_shadow = (a.shadow >> (a.width - 1)) & 1
  let fill = smear_up(a.width - n, a.width)
  {
    bits: ((a.bits >> n) | (if sign == 1 { fill } else { 0UL })) & m,
    shadow: ((a.shadow >> n) | (if sign_shadow == 1 { fill } else { 0UL })) & m,
    width: a.width,
  }
}
