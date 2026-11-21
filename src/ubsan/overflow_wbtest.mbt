///|
/// Differential test: every overflow predicate must agree with exact arbitrary
/// precision arithmetic, over random operands and over the boundary values.
fn rand_signed(rng : @random.Rand, bits : Int32) -> Int64 {
  let raw = rng.int64()
  if bits >= 64 {
    return raw
  }
  let span = 1L << bits
  let v = raw & (span - 1L)
  if v >= span / 2L {
    v - span
  } else {
    v
  }
}

///|
fn rand_unsigned(rng : @random.Rand, bits : Int32) -> UInt64 {
  let raw = rng.uint64()
  if bits >= 64 {
    raw
  } else {
    raw & ((1UL << bits) - 1UL)
  }
}

///|
fn big(v : Int64) -> @bigint.BigInt {
  @bigint.BigInt::from_int64(v)
}

///|
fn exact_signed_overflow(
  op : IntOp,
  lhs : Int64,
  rhs : Int64,
  ty : TypeInfo,
) -> Bool {
  let a = big(lhs)
  let b = big(rhs)
  let exact = match op {
    Add => a + b
    Sub => a - b
    Mul => a * b
  }
  exact.compare(big(ty.signed_min())) < 0 ||
  exact.compare(big(ty.signed_max())) > 0
}

///|
fn exact_unsigned_overflow(
  op : IntOp,
  lhs : UInt64,
  rhs : UInt64,
  ty : TypeInfo,
) -> Bool {
  let a = @bigint.BigInt::from_uint64(lhs)
  let b = @bigint.BigInt::from_uint64(rhs)
  let exact = match op {
    Add => a + b
    Sub => a - b
    Mul => a * b
  }
  exact.compare(@bigint.BigInt::from_int(0)) < 0 ||
  exact.compare(@bigint.BigInt::from_uint64(ty.unsigned_max())) > 0
}

///|
test "signed overflow predicates match bigint exactly" {
  let rng = @random.Rand::chacha8(seed=b"ubsan-signed-differential-seed!!")
  let types : Array[TypeInfo] = [ty_schar, ty_short, ty_int, ty_long]
  let ops : Array[IntOp] = [Add, Sub, Mul]
  let mut checked = 0
  for ty in types {
    let boundaries = [
      ty.signed_min(),
      ty.signed_max(),
      -1L,
      0L,
      1L,
      ty.signed_min() + 1L,
      ty.signed_max() - 1L,
    ]
    for op in ops {
      for lhs in boundaries {
        for rhs in boundaries {
          assert_eq(
            signed_overflow(op, lhs, rhs, ty),
            exact_signed_overflow(op, lhs, rhs, ty),
          )
          checked = checked + 1
        }
      }
      for _ in 0..<1500 {
        let lhs = rand_signed(rng, ty.bit_width)
        let rhs = rand_signed(rng, ty.bit_width)
        assert_eq(
          signed_overflow(op, lhs, rhs, ty),
          exact_signed_overflow(op, lhs, rhs, ty),
        )
        checked = checked + 1
      }
    }
  }
  assert_eq(checked, types.length() * ops.length() * (7 * 7 + 1500))
}

///|
test "unsigned overflow predicates match bigint exactly" {
  let rng = @random.Rand::chacha8(seed=b"ubsan-unsigned-differential-seed")
  let types : Array[TypeInfo] = [ty_uchar, ty_ushort, ty_uint, ty_ulong]
  let ops : Array[IntOp] = [Add, Sub, Mul]
  let mut checked = 0
  for ty in types {
    let boundaries = [0UL, 1UL, ty.unsigned_max(), ty.unsigned_max() - 1UL]
    for op in ops {
      for lhs in boundaries {
        for rhs in boundaries {
          assert_eq(
            unsigned_overflow(op, lhs, rhs, ty),
            exact_unsigned_overflow(op, lhs, rhs, ty),
          )
          checked = checked + 1
        }
      }
      for _ in 0..<1500 {
        let lhs = rand_unsigned(rng, ty.bit_width)
        let rhs = rand_unsigned(rng, ty.bit_width)
        assert_eq(
          unsigned_overflow(op, lhs, rhs, ty),
          exact_unsigned_overflow(op, lhs, rhs, ty),
        )
        checked = checked + 1
      }
    }
  }
  assert_eq(checked, types.length() * ops.length() * (4 * 4 + 1500))
}

///|
test "negate overflow predicates match bigint exactly" {
  let types : Array[TypeInfo] = [ty_schar, ty_short, ty_int, ty_long]
  for ty in types {
    for v in [ty.signed_min(), ty.signed_max(), -1L, 0L, 1L] {
      let exact = big(v).neg()
      let expected = exact.compare(big(ty.signed_min())) < 0 ||
        exact.compare(big(ty.signed_max())) > 0
      assert_eq(signed_negate_overflow(v, ty), expected)
    }
  }
  assert_eq(unsigned_negate_overflow(0UL), false)
  assert_eq(unsigned_negate_overflow(1UL), true)
  assert_eq(unsigned_negate_overflow(18446744073709551615UL), true)
}

///|
test "magnitude handles INT64_MIN without overflowing" {
  assert_eq(magnitude_i64(-9223372036854775808L), 9223372036854775808UL)
  assert_eq(magnitude_i64(-1L), 1UL)
  assert_eq(magnitude_i64(0L), 0UL)
  assert_eq(magnitude_i64(9223372036854775807L), 9223372036854775807UL)
}
