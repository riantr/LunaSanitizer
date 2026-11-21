///|
/// A machine value paired with its shadow, the unit MSan propagates.
///
/// `shadow` has one bit per value bit; a set bit means the corresponding value
/// bit is uninitialized. `width` is the bit width (8, 16, 32 or 64) and both
/// `bits` and `shadow` are kept masked to it.
pub(all) struct Val {
  bits : UInt64
  shadow : UInt64
  width : Int32
}

///|
pub const W8 : Int32 = 8

///|
pub const W16 : Int32 = 16

///|
pub const W32 : Int32 = 32

///|
pub const W64 : Int32 = 64

///|
/// Low `width` bits set, the shadow of a fully uninitialized value.
pub fn mask(width : Int32) -> UInt64 {
  if width >= 64 {
    0xFFFFFFFFFFFFFFFF
  } else {
    (1UL << width) - 1UL
  }
}

///|
pub fn Val::defined(bits : UInt64, width : Int32) -> Val {
  { bits: bits & mask(width), shadow: 0, width, }
}

///|
/// A value whose every bit is uninitialized. The payload bits are zero, which
/// stands in for the indeterminate contents of fresh memory.
pub fn Val::uninit(width : Int32) -> Val {
  { bits: 0, shadow: mask(width), width, }
}

///|
pub fn Val::raw(bits : UInt64, shadow : UInt64, width : Int32) -> Val {
  let m = mask(width)
  { bits: bits & m, shadow: shadow & m, width, }
}

///|
pub fn Val::zero(width : Int32) -> Val {
  Val::defined(0, width)
}

///|
pub fn Val::one(width : Int32) -> Val {
  Val::defined(1, width)
}

///|
/// A boolean result, modelled as a C `int`.
pub fn Val::bool_value(t : Bool, uninit : Bool) -> Val {
  {
    bits: if t {
      1
    } else {
      0
    },
    shadow: if uninit {
      1
    } else {
      0
    },
    width: W32,
  }
}

///|
pub fn Val::is_fully_defined(self : Val) -> Bool {
  self.shadow == 0
}

///|
pub fn Val::any_uninit(self : Val) -> Bool {
  self.shadow != 0
}

///|
/// Bits whose value is known, i.e. the complement of the shadow.
pub fn Val::known_mask(self : Val) -> UInt64 {
  self.shadow.lnot() & mask(self.width)
}

///|
pub fn Val::truthy(self : Val) -> Bool {
  self.bits != 0
}

///|
/// Sign-extend the payload to 64 bits so signed operations can use Int64.
pub fn Val::signed_bits(self : Val) -> Int64 {
  let m = mask(self.width)
  let v = self.bits & m
  if self.width >= 64 {
    v.reinterpret_as_int64()
  } else {
    let sign_bit = 1UL << (self.width - 1)
    if (v & sign_bit) == 0 {
      v.reinterpret_as_int64()
    } else {
      (v | m.lnot()).reinterpret_as_int64()
    }
  }
}

///|
/// Index of the lowest set bit, or 64 when the word is zero.
pub fn ctz(x : UInt64) -> Int32 {
  if x == 0 {
    return 64
  }
  let mut n = 0
  let mut v = x
  while (v & 1) == 0 {
    n += 1
    v = v >> 1
  }
  n
}

///|
/// Whether exactly one bit is set.
pub fn is_pow2(x : UInt64) -> Bool {
  x != 0 && (x & (x - 1)) == 0
}

///|
/// Set every bit at or above `from`. Used where an operation can carry
/// uninitialized bits upwards (multiplication).
pub fn smear_up(from : Int32, width : Int32) -> UInt64 {
  let m = mask(width)
  if from <= 0 {
    m
  } else if from >= width {
    0
  } else {
    m & ((1UL << from) - 1).lnot()
  }
}
