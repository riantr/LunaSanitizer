///|
/// Sign-extend the low `bits` bits of a raw pattern into an `Int64`.
fn signed_from_bits(raw : UInt64, bits : Int32) -> Int64 {
  if bits >= 64 {
    return raw.reinterpret_as_int64()
  }
  let span = 1UL << bits
  let masked = raw & (span - 1UL)
  if masked >= span / 2UL {
    (masked - span).reinterpret_as_int64()
  } else {
    masked.reinterpret_as_int64()
  }
}

///|
fn bits_of(v : Value) -> UInt64 {
  match v {
    Signed(x) => x.reinterpret_as_uint64()
    Unsigned(x) => x
    Real(x) => x.reinterpret_as_uint64()
    Address(x) => x
  }
}

///|
/// Decode a raw pattern as a value of `ty`.
fn value_from_bits(raw : UInt64, ty : TypeInfo) -> Value {
  match ty.kind {
    Pointer => Address(raw)
    Float => Real(raw.reinterpret_as_double())
    _ =>
      if ty.is_signed {
        Signed(signed_from_bits(raw, ty.bit_width))
      } else {
        Unsigned(raw)
      }
  }
}

///|
/// The null / alignment / object-size test behind `__ubsan_handle_type_mismatch_v1`.
/// Returns false when the access must not proceed. Only the first violation is
/// reported, matching compiler-rt's if-else chain.
fn check_access(
  rt : Runtime,
  space : @memory.AddressSpace,
  addr : UInt64,
  ty : TypeInfo,
  tck : TypeCheckKind,
  access_size : UInt64,
  loc : SourceLoc,
) -> Bool {
  let align = @memory.alignment_of(ty)
  if addr == 0UL {
    rt.report(TypeMismatch(tck, 0UL, ty, align, None), Loc::from_source(loc))
    return false
  }
  if addr % align.to_uint64() != 0UL {
    rt.report(TypeMismatch(tck, addr, ty, align, None), Loc::from_source(loc))
    return false
  }
  if rt.enabled(ObjectSize) {
    let inside = match space.find(addr) {
      None => false
      Some(obj) => addr + access_size <= obj.base + obj.size
    }
    if !inside {
      rt.report(TypeMismatch(tck, addr, ty, align, None), Loc::from_source(loc))
      return false
    }
  }
  true
}

///|
/// Instrumented pointer use: null dereference, misalignment and object-size.
/// `tck~` selects the diagnostic prefix ("reference binding to ", "member
/// access within ", ...).
#callsite(autofill(loc))
pub fn check_pointer(
  addr : UInt64,
  ty : TypeInfo,
  tck~ : TypeCheckKind = ReferenceBinding,
  space~ : @memory.AddressSpace = @memory.default_space,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> Bool {
  check_access(rt, space, addr, ty, tck, @memory.size_of(ty), loc)
}

///|
/// Instrumented load. Returns None when the address is invalid, so recover
/// mode cannot fabricate a value out of unmapped memory.
#callsite(autofill(loc))
pub fn load(
  addr : UInt64,
  ty : TypeInfo,
  space~ : @memory.AddressSpace = @memory.default_space,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> Value? {
  let size = @memory.size_of(ty)
  if !check_access(rt, space, addr, ty, ReferenceBinding, size, loc) {
    return None
  }
  match space.read_bytes(addr, size.to_int()) {
    None => None
    Some(raw) => {
      let v = value_from_bits(raw, ty)
      if ty.kind is Bool && raw > 1UL {
        rt.report(InvalidValueLoad(v, ty), Loc::from_source(loc))
      }
      Some(v)
    }
  }
}

///|
/// Instrumented store. Returns false when the address is invalid.
#callsite(autofill(loc))
pub fn store(
  addr : UInt64,
  ty : TypeInfo,
  value : Value,
  space~ : @memory.AddressSpace = @memory.default_space,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> Bool {
  let size = @memory.size_of(ty)
  if !check_access(rt, space, addr, ty, ReferenceBinding, size, loc) {
    return false
  }
  space.write_bytes(addr, size.to_int(), bits_of(value))
}

///|
#callsite(autofill(loc))
pub fn load_int(
  addr : UInt64,
  space~ : @memory.AddressSpace = @memory.default_space,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> Int32? {
  match load(addr, ty_int, space~, rt~, loc~) {
    Some(Signed(v)) => Some(v.to_int())
    _ => None
  }
}

///|
#callsite(autofill(loc))
pub fn store_int(
  addr : UInt64,
  value : Int32,
  space~ : @memory.AddressSpace = @memory.default_space,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> Bool {
  store(addr, ty_int, Signed(value.to_int64()), space~, rt~, loc~)
}

///|
/// Instrumented `_Bool` load: any bit pattern other than 0 or 1 is undefined.
#callsite(autofill(loc))
pub fn load_bool(
  addr : UInt64,
  space~ : @memory.AddressSpace = @memory.default_space,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> Bool? {
  match load(addr, ty_bool, space~, rt~, loc~) {
    Some(Unsigned(0UL)) => Some(false)
    Some(Unsigned(1UL)) => Some(true)
    _ => None
  }
}

///|
/// Instrumented enum load. `valid` lists the enumerators; a value outside that
/// set is reported as `load of value N, which is not a valid value for type 'E'`.
#callsite(autofill(loc))
pub fn load_enum(
  addr : UInt64,
  ty : TypeInfo,
  valid : Array[Int64],
  space~ : @memory.AddressSpace = @memory.default_space,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> Int64? {
  match load(addr, ty, space~, rt~, loc~) {
    None => None
    Some(v) => {
      let raw = bits_of(v)
      let mut found = false
      for e in valid {
        if e.reinterpret_as_uint64() == raw {
          found = true
        }
      }
      if !found {
        rt.report(InvalidValueLoad(v, ty), Loc::from_source(loc))
      }
      Some(signed_from_bits(raw, ty.bit_width))
    }
  }
}

///|
/// Instrumented array subscript. `local~` selects `-fsanitize=local-bounds`,
/// which is deliberately outside the `undefined` group.
#callsite(autofill(loc))
pub fn array_at(
  base : UInt64,
  elem : TypeInfo,
  count : Int32,
  index : Int32,
  local_bounds~ : Bool = false,
  space~ : @memory.AddressSpace = @memory.default_space,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> UInt64? {
  let array_ty = TypeInfo::array_of(elem, count)
  if index < 0 || index >= count {
    let check : Check = if local_bounds {
      LocalOutOfBounds(Signed(index.to_int64()), array_ty)
    } else {
      OutOfBounds(Signed(index.to_int64()), array_ty)
    }
    rt.report(check, Loc::from_source(loc))
    return None
  }
  let addr = base + index.to_uint64() * @memory.size_of(elem)
  if !check_access(
      rt,
      space,
      addr,
      elem,
      ReferenceBinding,
      @memory.size_of(elem),
      loc,
    ) {
    return None
  }
  Some(addr)
}

///|
/// Instrumented `ptr + offset`. Reports the pointer-overflow branches in
/// compiler-rt's order and returns the wrapped result in recover mode.
#callsite(autofill(loc))
pub fn ptr_add(
  addr : UInt64,
  offset : UInt64,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> UInt64 {
  let result = addr + offset
  let issue : PointerOverflowKind? = if addr == 0UL {
    if offset == 0UL {
      Some(ZeroOffsetToNull)
    } else {
      Some(NonZeroOffsetToNull)
    }
  } else if result == 0UL {
    Some(NonNullToNull)
  } else if offset > 0UL && result < addr {
    Some(AdditionOverflow)
  } else {
    None
  }
  match issue {
    Some(k) =>
      rt.report(PointerOverflow(k, addr, result), Loc::from_source(loc))
    None => ()
  }
  result
}

///|
#callsite(autofill(loc))
pub fn ptr_sub(
  addr : UInt64,
  offset : UInt64,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> UInt64 {
  let result = addr - offset
  let issue : PointerOverflowKind? = if addr == 0UL {
    if offset == 0UL {
      Some(ZeroOffsetToNull)
    } else {
      Some(NonZeroOffsetToNull)
    }
  } else if result == 0UL {
    Some(NonNullToNull)
  } else if offset > 0UL && result > addr {
    Some(SubtractionOverflow)
  } else {
    None
  }
  match issue {
    Some(k) =>
      rt.report(PointerOverflow(k, addr, result), Loc::from_source(loc))
    None => ()
  }
  result
}

///|
/// Instrumented `ptr[i]` where the byte offset `elem_size * i` is computed in
/// 64-bit unsigned arithmetic and may itself wrap.
#callsite(autofill(loc))
pub fn ptr_index(
  addr : UInt64,
  elem_size : UInt64,
  index : Int64,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> UInt64 {
  let negative = index < 0L
  let magnitude = if negative {
    0UL - index.reinterpret_as_uint64()
  } else {
    index.reinterpret_as_uint64()
  }
  let mut overflowed = false
  let mut offset = 0UL
  if magnitude != 0UL && elem_size != 0UL {
    // MoonBit wraps here just like the instrumented C code would; the division
    // guard detects it, the wrapped product is what the report must show.
    offset = magnitude * elem_size
    if magnitude > 18446744073709551615UL / elem_size {
      overflowed = true
    }
  }
  let result = if negative {
    let r = addr - offset
    if !overflowed && offset > 0UL && r > addr {
      overflowed = true
    }
    r
  } else {
    let r = addr + offset
    if !overflowed && offset > 0UL && r < addr {
      overflowed = true
    }
    r
  }
  if overflowed {
    rt.report(
      PointerOverflow(IndexOverflow, addr, result),
      Loc::from_source(loc),
    )
  }
  result
}

///|
/// Instrumented downcast (`-fsanitize=vptr`). The sandbox records each object's
/// dynamic type, so a bad downcast reports the real mismatch and notes the
/// object's actual type.
#callsite(autofill(loc))
pub fn check_downcast(
  addr : UInt64,
  target : TypeInfo,
  space~ : @memory.AddressSpace = @memory.default_space,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> UInt64? {
  let align = @memory.alignment_of(target)
  if addr == 0UL {
    rt.report(
      TypeMismatch(DowncastPointer, 0UL, target, align, None),
      Loc::from_source(loc),
    )
    return None
  }
  if addr % align.to_uint64() != 0UL {
    rt.report(
      TypeMismatch(DowncastPointer, addr, target, align, None),
      Loc::from_source(loc),
    )
    return None
  }
  match space.find_base(addr) {
    None => {
      rt.report(
        TypeMismatch(DowncastPointer, addr, target, align, None),
        Loc::from_source(loc),
      )
      None
    }
    Some(obj) => {
      let actual = match obj.dynamic_ty {
        Some(t) => t
        None => obj.ty
      }
      if actual.name != target.name {
        rt.report(
          TypeMismatch(DowncastPointer, addr, target, align, Some(actual)),
          Loc::from_source(loc),
        )
        return None
      }
      Some(addr)
    }
  }
}

///|
/// Instrumented indirect call (`-fsanitize=function`).
#callsite(autofill(loc))
pub fn call_function(
  name : String,
  expected : TypeInfo,
  actual : TypeInfo,
  rt~ : Runtime = @runtime.global,
  loc~ : SourceLoc,
) -> Bool {
  if expected.name != actual.name {
    rt.report(FunctionTypeMismatch(name, expected), Loc::from_source(loc))
    return false
  }
  true
}
