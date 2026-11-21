///|
/// Narrow a value, dropping the high payload and shadow bits.
pub fn Val::trunc(a : Val, width : Int32) -> Val {
  Val::raw(a.bits, a.shadow, width)
}

///|
/// Zero-extend: the new high bits are known zeros.
pub fn Val::zext(a : Val, width : Int32) -> Val {
  Val::raw(a.bits, a.shadow, width)
}

///|
/// Sign-extend: the new high bits replicate the sign bit and therefore inherit
/// its shadow.
pub fn Val::sext(a : Val, width : Int32) -> Val {
  if width <= a.width {
    return Val::raw(a.bits, a.shadow, width)
  }
  let sign = (a.bits >> (a.width - 1)) & 1
  let sign_shadow = (a.shadow >> (a.width - 1)) & 1
  let fill = mask(width) & mask(a.width).lnot()
  Val::raw(
    a.bits | (if sign == 1 { fill } else { 0UL }),
    a.shadow | (if sign_shadow == 1 { fill } else { 0UL }),
    width,
  )
}

///|
/// Reinterpret a value at another width, as a C cast between integer types of
/// the same size or a pointer/integer round trip does.
pub fn Val::resize(a : Val, width : Int32, signed : Bool) -> Val {
  if width == a.width {
    a
  } else if width < a.width {
    a.trunc(width)
  } else if signed {
    a.sext(width)
  } else {
    a.zext(width)
  }
}

///|
/// Ternary selection.
///
/// With a defined condition the selected arm is returned untouched. With an
/// uninitialized condition a bit stays known only when *both* arms are known
/// and agree on it.
pub fn Val::select(cond : Val, a : Val, b : Val) -> Val {
  let m = mask(a.width)
  let bits = if cond.truthy() { a.bits } else { b.bits }
  if cond.shadow == 0 {
    return if cond.truthy() { a } else { b }
  }
  let disagree = (a.bits ^ b.bits) & a.known_mask() & b.known_mask()
  {
    bits: bits & m,
    shadow: (a.shadow | b.shadow | disagree) & m,
    width: a.width,
  }
}
