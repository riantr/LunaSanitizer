///|
/// Every concrete 8-bit value consistent with a (payload, shadow) pair.
fn concrete_values(v : @shadow.Val) -> Array[UInt64] {
  let base = v.bits & v.shadow.lnot()
  let mut out : Array[UInt64] = [base]
  for i in 0..<v.width {
    if ((v.shadow >> i) & 1) == 1 {
      let next : Array[UInt64] = []
      for x in out {
        next.push(x)
        next.push(x | (1UL << i))
      }
      out = next
    }
  }
  out
}

///|
/// Soundness by exhaustive enumeration: run the concrete operation over every
/// pair of values the operands could hold, then require that every result bit
/// that actually varies is marked uninitialized by the propagated shadow.
/// A failure here is a missed report (false negative) in the engine.
fn assert_sound(
  name : String,
  a : @shadow.Val,
  b : @shadow.Val,
  got : @shadow.Val,
  concrete : (UInt64, UInt64) -> UInt64,
) -> Unit raise {
  let xs = concrete_values(a)
  let ys = concrete_values(b)
  let mut or_all = 0UL
  let mut and_all = 0xFFUL
  for x in xs {
    for y in ys {
      let r = concrete(x, y) & 0xFF
      or_all = or_all | r
      and_all = and_all & r
    }
  }
  let varying = or_all ^ and_all
  let missed = varying & got.shadow.lnot() & 0xFF
  assert_eq(
    missed,
    0,
    msg="\{name}: a=\{a.bits}/\{a.shadow} b=\{b.bits}/\{b.shadow} shadow=\{got.shadow} missed=\{missed}",
  )
}

///|
/// Operand patterns with at most three tainted bits, keeping enumeration cheap.
fn patterns() -> Array[@shadow.Val] {
  let shadows : Array[UInt64] = [
    0x00, 0x01, 0x02, 0x04, 0x80, 0x03, 0x05, 0x81, 0x07, 0xC0, 0x88,
  ]
  let payloads : Array[UInt64] = [0x00, 0x01, 0x06, 0xFF]
  let out : Array[@shadow.Val] = []
  for s in shadows {
    for p in payloads {
      out.push(@shadow.Val::raw(p, s, 8))
    }
  }
  out
}

///|
test "soundness: bitwise operations are bit-exact" {
  let ps = patterns()
  for a in ps {
    for b in ps {
      assert_sound("and", a, b, @shadow.Val::bit_and(a, b), (x, y) => x & y)
      assert_sound("or", a, b, @shadow.Val::bit_or(a, b), (x, y) => x | y)
      assert_sound("xor", a, b, @shadow.Val::bit_xor(a, b), (x, y) => x ^ y)
    }
  }
}

///|
test "soundness: additive operations cover carries" {
  let ps = patterns()
  for a in ps {
    for b in ps {
      assert_sound("add", a, b, @shadow.Val::add(a, b), (x, y) => x + y)
      assert_sound("sub", a, b, @shadow.Val::sub(a, b), (x, y) => x - y)
    }
    assert_sound("neg", a, @shadow.Val::zero(8), @shadow.Val::neg(a), (x, _) => {
      0UL - x
    })
  }
}

///|
test "soundness: multiplication" {
  let ps = patterns()
  for a in ps {
    for b in ps {
      assert_sound("mul", a, b, @shadow.Val::mul(a, b), (x, y) => x * y)
    }
  }
}

///|
test "soundness: shifts" {
  let ps = patterns()
  for a in ps {
    for b in ps {
      assert_sound("shl", a, b, @shadow.Val::shl(a, b), (x, y) => {
        if y >= 8 {
          0UL
        } else {
          x << y.to_int()
        }
      })
      assert_sound("lshr", a, b, @shadow.Val::lshr(a, b), (x, y) => {
        if y >= 8 {
          0UL
        } else {
          x >> y.to_int()
        }
      })
      assert_sound("ashr", a, b, @shadow.Val::ashr(a, b), (x, y) => {
        if y >= 8 {
          if (x & 0x80) == 0 {
            0UL
          } else {
            0xFFUL
          }
        } else {
          let n = y.to_int()
          let logical = x >> n
          let fill = @shadow.smear_up(8 - n, 8)
          if (x & 0x80) == 0 {
            logical
          } else {
            logical | fill
          }
        }
      })
    }
  }
}

///|
test "soundness: division and remainder" {
  let ps = patterns()
  for a in ps {
    for b in ps {
      assert_sound("udiv", a, b, @shadow.Val::udiv(a, b), (x, y) => {
        if y == 0 {
          0UL
        } else {
          x / y
        }
      })
      assert_sound("urem", a, b, @shadow.Val::urem(a, b), (x, y) => {
        if y == 0 {
          0UL
        } else {
          x % y
        }
      })
    }
  }
}

///|
test "soundness: selection" {
  let ps = patterns()
  let conds : Array[@shadow.Val] = [
    @shadow.Val::raw(0, 0, 8),
    @shadow.Val::raw(1, 0, 8),
    @shadow.Val::raw(0, 1, 8),
    @shadow.Val::raw(1, 1, 8),
  ]
  for c in conds {
    for a in ps {
      for b in ps {
        assert_sound("select", a, b, @shadow.Val::select(c, a, b), (x, y) => {
          if c.bits == 0 {
            y
          } else {
            x
          }
        })
      }
    }
  }
}

///|
test "soundness: fully uninitialized operands" {
  let full = @shadow.Val::uninit(8)
  let vals = concrete_values(full)
  assert_eq(vals.length(), 256)
  for b in [@shadow.Val::defined(3, 8), @shadow.Val::defined(0, 8)] {
    assert_sound("full+add", full, b, @shadow.Val::add(full, b), (x, y) => x + y)
    assert_sound("full*mul", full, b, @shadow.Val::mul(full, b), (x, y) => x * y)
    assert_sound("full/div", full, b, @shadow.Val::udiv(full, b), (x, y) => {
      if y == 0 {
        0UL
      } else {
        x / y
      }
    })
  }
}
