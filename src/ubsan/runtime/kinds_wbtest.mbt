///|
fn names_of(kinds : Array[CheckKind]) -> String {
  let mut out = ""
  for i, kind in kinds {
    if i > 0 {
      out = out + ","
    }
    out = out + kind.name()
  }
  out
}

///|
fn group(name : String) -> String {
  match expand_group(name) {
    Some(kinds) => names_of(kinds)
    None => "<none>"
  }
}

///|
fn set_names(spec : String) -> String {
  names_of(CheckSet::parse(spec).enabled_kinds())
}

///|
test "there are 31 fine-grained checks with unique names" {
  let all = CheckKind::all()
  assert_eq(all.length(), 31)
  let seen : Map[String, Bool] = Map([])
  for kind in all {
    assert_eq(seen.get(kind.name()), None)
    seen[kind.name()] = true
  }
  let mut distinct = 0
  for _ in seen {
    distinct = distinct + 1
  }
  assert_eq(distinct, 31)
}

///|
test "every check name resolves to exactly itself" {
  for kind in CheckKind::all() {
    assert_eq(names_of(resolve_check_name(kind.name())), kind.name())
  }
}

///|
test "unknown names resolve to nothing" {
  assert_eq(names_of(resolve_check_name("not-a-check")), "")
  assert_eq(names_of(resolve_check_name("")), "")
  assert_eq(names_of(resolve_check_name("undefined-ish")), "")
}

///|
test "undefined group is exactly the UB subset" {
  assert_eq(
    group("undefined"),
    "alignment,bool,builtin,array-bounds,enum,float-cast-overflow,function," +
    "integer-divide-by-zero,nonnull-attribute,null,object-size," +
    "pointer-overflow,return,returns-nonnull-attribute,shift-base," +
    "shift-exponent,signed-integer-overflow,unreachable,vla-bound",
  )
}

///|
test "undefined-trap is an alias of undefined" {
  assert_eq(group("undefined-trap"), group("undefined"))
}

///|
test "undefined excludes the non-UB checks" {
  let excluded : Array[CheckKind] = [
    UnsignedIntegerOverflow,
    UnsignedShiftBase,
    ImplicitUnsignedIntegerTruncation,
    ImplicitSignedIntegerTruncation,
    ImplicitIntegerSignChange,
    ImplicitBitfieldConversion,
    LocalBounds,
    FloatDivideByZero,
    Vptr,
    NullabilityArg,
    NullabilityAssign,
    NullabilityReturn,
  ]
  let set = CheckSet::undefined()
  for kind in excluded {
    assert_eq(set.contains(kind), false)
  }
  assert_eq(set.enabled_kinds().length(), 31 - excluded.length())
}

///|
test "integer group" {
  assert_eq(
    group("integer"),
    "signed-integer-overflow,unsigned-integer-overflow,shift-base," +
    "shift-exponent,integer-divide-by-zero," +
    "implicit-unsigned-integer-truncation," +
    "implicit-signed-integer-truncation,implicit-integer-sign-change",
  )
}

///|
test "implicit conversion groups" {
  assert_eq(
    group("implicit-integer-conversion"),
    "implicit-unsigned-integer-truncation," +
    "implicit-signed-integer-truncation,implicit-integer-sign-change",
  )
  assert_eq(
    group("implicit-conversion"),
    group("implicit-integer-conversion") + ",implicit-bitfield-conversion",
  )
  assert_eq(
    group("implicit-integer-truncation"),
    "implicit-unsigned-integer-truncation,implicit-signed-integer-truncation",
  )
  assert_eq(
    group("implicit-integer-arithmetic-value-change"),
    "implicit-signed-integer-truncation,implicit-integer-sign-change",
  )
}

///|
test "nullability, shift, bounds and default-ub groups" {
  assert_eq(
    group("nullability"),
    "nullability-arg,nullability-assign,nullability-return",
  )
  assert_eq(group("shift"), "shift-base,shift-exponent")
  assert_eq(group("bounds"), "array-bounds,local-bounds")
  assert_eq(
    group("default-ub"),
    "bool,integer-divide-by-zero,return,returns-nonnull-attribute," +
    "shift-exponent,unreachable,vla-bound",
  )
}

///|
test "all group is every check" {
  assert_eq(group("all"), names_of(CheckKind::all()))
}

///|
test "unknown group names return None" {
  assert_eq(group("nope"), "<none>")
  assert_eq(group("Undefined"), "<none>")
}

///|
test "a single flag enables just that check" {
  assert_eq(set_names("signed-integer-overflow"), "signed-integer-overflow")
  assert_eq(set_names("vptr"), "vptr")
}

///|
test "comma separated flags are unioned, whitespace ignored" {
  assert_eq(set_names("null, vptr ,alignment"), "alignment,null,vptr")
  assert_eq(set_names(",,null,,,"), "null")
  assert_eq(set_names(""), "")
}

///|
test "a group and a flag can be mixed" {
  assert_eq(set_names("shift,null"), "null,shift-base,shift-exponent")
}

///|
test "minus prefix disables and the last mention wins" {
  assert_eq(
    set_names("integer,-signed-integer-overflow"),
    "implicit-unsigned-integer-truncation," +
    "implicit-signed-integer-truncation,implicit-integer-sign-change," +
    "integer-divide-by-zero,shift-base,shift-exponent,unsigned-integer-overflow",
  )
  assert_eq(set_names("null,-null"), "")
  assert_eq(set_names("-null,null"), "null")
  assert_eq(set_names("undefined,-undefined"), "")
  assert_eq(set_names("all,-all,null"), "null")
  assert_eq(set_names("vptr,-vptr,vptr"), "vptr")
}

///|
test "disabling one member of a group keeps the others" {
  let set = CheckSet::parse("shift,-shift-base")
  assert_eq(set.contains(ShiftBase), false)
  assert_eq(set.contains(ShiftExponent), true)
  assert_eq(names_of(set.enabled_kinds()), "shift-exponent")
}

///|
test "unknown flags are ignored rather than fatal" {
  assert_eq(set_names("null,bogus,vptr"), "null,vptr")
}

///|
test "empty, undefined and all constructors" {
  assert_eq(names_of(CheckSet::empty().enabled_kinds()), "")
  assert_eq(names_of(CheckSet::undefined().enabled_kinds()), group("undefined"))
  assert_eq(names_of(CheckSet::all().enabled_kinds()), group("all"))
}

///|
test "enabled_kinds keeps the canonical declaration order" {
  assert_eq(set_names("vptr,null,alignment"), "alignment,null,vptr")
}

///|
test "enable and disable round trip" {
  let set = CheckSet::empty()
  set.enable(Null)
  assert_eq(set.contains(Null), true)
  set.disable(Null)
  assert_eq(set.contains(Null), false)
  set.disable(Null)
  assert_eq(set.contains(Null), false)
  set.enable(Null)
  assert_eq(names_of(set.enabled_kinds()), "null")
}
