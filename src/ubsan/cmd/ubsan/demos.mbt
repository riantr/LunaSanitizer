///|
/// Push an instrumentation frame whose location is this call site, so
/// `print_stacktrace=1` renders a real source position.
#callsite(autofill(loc))
fn enter(name : String, rt : @u.Runtime, loc~ : SourceLoc) -> Unit {
  rt.push_frame(@u.Frame::make(name, @u.Loc::from_source(loc)))
}

///|
fn demo_signed_overflow(rt : @u.Runtime, _space : @u.AddressSpace) -> Unit {
  enter("demo_signed_overflow", rt)
  let _ = @u.add_int(2147483647, 1, rt~)
  let _ = @u.sub_int(-2147483648, 1, rt~)
  let _ = @u.mul_int(2147483647, 2, rt~)
  let _ = @u.neg_int(-2147483648, rt~)
  rt.pop_frame()
}

///|
fn demo_unsigned_overflow(rt : @u.Runtime, _space : @u.AddressSpace) -> Unit {
  enter("demo_unsigned_overflow", rt)
  let _ = @u.add_uint(4294967295U, 1U, rt~)
  let _ = @u.sub_uint(0U, 1U, rt~)
  let _ = @u.mul_uint(65536U, 65536U, rt~)
  rt.pop_frame()
}

///|
fn demo_divide_by_zero(rt : @u.Runtime, _space : @u.AddressSpace) -> Unit {
  enter("demo_divide_by_zero", rt)
  try {
    let _ = @u.div_int(1, 0, rt~)
  } catch {
    @u.UbsanTrap(_) => ()
  }
  try {
    let _ = @u.rem_int(1, 0, rt~)
  } catch {
    @u.UbsanTrap(_) => ()
  }
  rt.pop_frame()
}

///|
fn demo_divrem_overflow(rt : @u.Runtime, _space : @u.AddressSpace) -> Unit {
  enter("demo_divrem_overflow", rt)
  try {
    let _ = @u.div_int(-2147483648, -1, rt~)
  } catch {
    @u.UbsanTrap(_) => ()
  }
  rt.pop_frame()
}

///|
fn demo_shift_exponent(rt : @u.Runtime, _space : @u.AddressSpace) -> Unit {
  enter("demo_shift_exponent", rt)
  let _ = @u.shl_int(1, 32, rt~)
  let _ = @u.shr_int(1, -1, rt~)
  rt.pop_frame()
}

///|
fn demo_shift_base(rt : @u.Runtime, _space : @u.AddressSpace) -> Unit {
  enter("demo_shift_base", rt)
  let _ = @u.shl_int(-1, 1, rt~)
  let _ = @u.shl_int(1073741824, 2, rt~)
  rt.pop_frame()
}

///|
fn demo_unsigned_shift_base(rt : @u.Runtime, _space : @u.AddressSpace) -> Unit {
  enter("demo_unsigned_shift_base", rt)
  let _ = @u.shl_uint(2U, 31, rt~)
  rt.pop_frame()
}

///|
fn demo_float_cast_overflow(rt : @u.Runtime, _space : @u.AddressSpace) -> Unit {
  enter("demo_float_cast_overflow", rt)
  let _ = @u.cast_double_to_int(1.0e30, rt~)
  let zero = 0.0
  let _ = @u.cast_double_to_int(zero / zero, rt~)
  rt.pop_frame()
}

///|
fn demo_float_divide_by_zero(rt : @u.Runtime, _space : @u.AddressSpace) -> Unit {
  enter("demo_float_divide_by_zero", rt)
  let _ = @u.div_double(1.0, 0.0, rt~)
  rt.pop_frame()
}

///|
fn demo_implicit_truncation(rt : @u.Runtime, _space : @u.AddressSpace) -> Unit {
  enter("demo_implicit_truncation", rt)
  let _ = @u.assign_uint_to_uchar(4294967295U, rt~)
  let _ = @u.assign_int_to_uchar(256, rt~)
  let _ = @u.assign_int64_to_int(4294967296L, rt~)
  rt.pop_frame()
}

///|
fn demo_implicit_sign_change(rt : @u.Runtime, _space : @u.AddressSpace) -> Unit {
  enter("demo_implicit_sign_change", rt)
  let _ = @u.assign_int_to_uint(-1, rt~)
  let _ = @u.assign_uint_to_int(4294967295U, rt~)
  rt.pop_frame()
}

///|
fn demo_bitfield_conversion(rt : @u.Runtime, _space : @u.AddressSpace) -> Unit {
  enter("demo_bitfield_conversion", rt)
  let _ = @u.assign_bitfield(
    @u.Value::Signed(8L),
    @u.ty_int,
    "unsigned int",
    3,
    false,
    rt~,
  )
  rt.pop_frame()
}

///|
fn demo_null(rt : @u.Runtime, _space : @u.AddressSpace) -> Unit {
  enter("demo_null", rt)
  let _ = @u.load_int(0UL, rt~)
  rt.pop_frame()
}

///|
fn demo_alignment(rt : @u.Runtime, space : @u.AddressSpace) -> Unit {
  enter("demo_alignment", rt)
  let base = space.alloc(@u.ty_int)
  let _ = @u.load_int(base + 1UL, space~, rt~)
  rt.pop_frame()
}

///|
fn demo_object_size(rt : @u.Runtime, space : @u.AddressSpace) -> Unit {
  enter("demo_object_size", rt)
  let base = space.alloc_array(@u.ty_int, 4)
  let _ = @u.load_int(base + 16UL, space~, rt~)
  rt.pop_frame()
}

///|
fn demo_bounds(rt : @u.Runtime, space : @u.AddressSpace) -> Unit {
  enter("demo_bounds", rt)
  let base = space.alloc_array(@u.ty_int, 4)
  let _ = @u.array_at(base, @u.ty_int, 4, 4, space~, rt~)
  let _ = @u.array_at(base, @u.ty_int, 4, -1, space~, rt~)
  rt.pop_frame()
}

///|
fn demo_local_bounds(rt : @u.Runtime, space : @u.AddressSpace) -> Unit {
  enter("demo_local_bounds", rt)
  let base = space.alloc_array(@u.ty_int, 4)
  let _ = @u.array_at(base, @u.ty_int, 4, 7, local_bounds=true, space~, rt~)
  rt.pop_frame()
}

///|
fn demo_bool(rt : @u.Runtime, space : @u.AddressSpace) -> Unit {
  enter("demo_bool", rt)
  let base = space.alloc(@u.ty_bool)
  let _ = space.write_bytes(base, 1, 2UL)
  let _ = @u.load_bool(base, space~, rt~)
  rt.pop_frame()
}

///|
fn demo_enum(rt : @u.Runtime, space : @u.AddressSpace) -> Unit {
  enter("demo_enum", rt)
  let color = @u.TypeInfo::enumeration("Color")
  let base = space.alloc(color)
  let _ = space.write_bytes(base, 4, 7UL)
  let _ = @u.load_enum(base, color, [0L, 1L, 2L], space~, rt~)
  rt.pop_frame()
}

///|
fn demo_vptr(rt : @u.Runtime, space : @u.AddressSpace) -> Unit {
  enter("demo_vptr", rt)
  let base_ty = @u.TypeInfo::structure("Base")
  let derived = @u.TypeInfo::structure("Derived")
  let base = space.alloc(base_ty, dynamic_ty=Some(base_ty))
  let _ = @u.check_downcast(base, derived, space~, rt~)
  rt.pop_frame()
}

///|
fn demo_function(rt : @u.Runtime, _space : @u.AddressSpace) -> Unit {
  enter("demo_function", rt)
  let expected = @u.TypeInfo::function_type("void (int)")
  let actual = @u.TypeInfo::function_type("void (long)")
  let _ = @u.call_function("fp", expected, actual, rt~)
  rt.pop_frame()
}

///|
fn demo_pointer_overflow(rt : @u.Runtime, _space : @u.AddressSpace) -> Unit {
  enter("demo_pointer_overflow", rt)
  let _ = @u.ptr_add(0UL, 0UL, rt~)
  let _ = @u.ptr_add(0UL, 8UL, rt~)
  let _ = @u.ptr_sub(16UL, 100UL, rt~)
  let _ = @u.ptr_index(4096UL, 8UL, 2305843009213693953L, rt~)
  rt.pop_frame()
}

///|
fn demo_builtin(rt : @u.Runtime, _space : @u.AddressSpace) -> Unit {
  enter("demo_builtin", rt)
  let _ = @u.builtin_clz(0U, rt~)
  let _ = @u.builtin_ctzll(0UL, rt~)
  rt.pop_frame()
}

///|
fn demo_return(rt : @u.Runtime, _space : @u.AddressSpace) -> Unit {
  enter("demo_return", rt)
  @u.missing_return(rt~)
  rt.pop_frame()
}

///|
fn demo_unreachable(rt : @u.Runtime, _space : @u.AddressSpace) -> Unit {
  enter("demo_unreachable", rt)
  @u.builtin_unreachable(rt~)
  rt.pop_frame()
}

///|
fn demo_vla_bound(rt : @u.Runtime, _space : @u.AddressSpace) -> Unit {
  enter("demo_vla_bound", rt)
  let _ = @u.vla_bound(0L, rt~)
  let _ = @u.vla_bound(-3L, rt~)
  rt.pop_frame()
}

///|
fn demo_nonnull(rt : @u.Runtime, _space : @u.AddressSpace) -> Unit {
  enter("demo_nonnull", rt)
  let _ = @u.check_nonnull_arg(0UL, 1, rt~)
  let _ = @u.check_nonnull_return(0UL, rt~)
  rt.pop_frame()
}

///|
fn demo_nullability(rt : @u.Runtime, _space : @u.AddressSpace) -> Unit {
  enter("demo_nullability", rt)
  let _ = @u.check_nullability_arg(0UL, 2, rt~)
  let _ = @u.check_nullability_assign(0UL, @u.ty_int, rt~)
  let _ = @u.check_nullability_return(0UL, rt~)
  rt.pop_frame()
}

///|
/// A clean operation, to show that the instrumentation is not simply noisy.
fn demo_clean(rt : @u.Runtime, space : @u.AddressSpace) -> Unit {
  enter("demo_clean", rt)
  let _ = @u.add_int(1000, 2000, rt~)
  let _ = @u.shl_int(1, 4, rt~)
  let base = space.alloc(@u.ty_int)
  let _ = @u.store_int(base, 42, space~, rt~)
  let _ = @u.load_int(base, space~, rt~)
  let _ = @u.ptr_add(4096UL, 8UL, rt~)
  rt.pop_frame()
}

///|
struct Demo {
  name : String
  run : (@u.Runtime, @u.AddressSpace) -> Unit
}

///|
fn all_demos() -> Array[Demo] {
  [
    { name: "signed-integer-overflow", run: demo_signed_overflow, },
    { name: "unsigned-integer-overflow", run: demo_unsigned_overflow, },
    { name: "integer-divide-by-zero", run: demo_divide_by_zero, },
    { name: "divrem-overflow", run: demo_divrem_overflow, },
    { name: "shift-exponent", run: demo_shift_exponent, },
    { name: "shift-base", run: demo_shift_base, },
    { name: "unsigned-shift-base", run: demo_unsigned_shift_base, },
    { name: "float-cast-overflow", run: demo_float_cast_overflow, },
    { name: "float-divide-by-zero", run: demo_float_divide_by_zero, },
    { name: "implicit-truncation", run: demo_implicit_truncation, },
    { name: "implicit-sign-change", run: demo_implicit_sign_change, },
    { name: "implicit-bitfield-conversion", run: demo_bitfield_conversion, },
    { name: "null", run: demo_null, },
    { name: "alignment", run: demo_alignment, },
    { name: "object-size", run: demo_object_size, },
    { name: "bounds", run: demo_bounds, },
    { name: "local-bounds", run: demo_local_bounds, },
    { name: "bool", run: demo_bool, },
    { name: "enum", run: demo_enum, },
    { name: "vptr", run: demo_vptr, },
    { name: "function", run: demo_function, },
    { name: "pointer-overflow", run: demo_pointer_overflow, },
    { name: "builtin", run: demo_builtin, },
    { name: "return", run: demo_return, },
    { name: "unreachable", run: demo_unreachable, },
    { name: "vla-bound", run: demo_vla_bound, },
    { name: "nonnull", run: demo_nonnull, },
    { name: "nullability", run: demo_nullability, },
    { name: "clean", run: demo_clean, },
  ]
}
