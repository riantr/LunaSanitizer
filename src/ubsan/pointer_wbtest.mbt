///|
fn fresh_space() -> @memory.AddressSpace {
  @memory.AddressSpace::new()
}

///|
test "null dereference reports the reference-binding wording" {
  let rt = fresh_rt()
  let space = fresh_space()
  assert_eq(load_int(0UL, space~, rt~), None)
  assert_eq(rt.error_count(), 1)
  assert_eq(rt.count_of(Null), 1)
  assert_eq(
    first_line(rt).contains(
      "runtime error: reference binding to null pointer of type 'int'",
    ),
    true,
  )
}

///|
test "member access uses its own prefix" {
  let rt = fresh_rt()
  let space = fresh_space()
  assert_eq(check_pointer(0UL, ty_int, tck=MemberAccess, space~, rt~), false)
  assert_eq(
    first_line(rt).contains("member access within null pointer of type 'int'"),
    true,
  )
}

///|
test "misaligned address reports the required alignment" {
  let rt = fresh_rt()
  let space = fresh_space()
  let base = space.alloc(ty_int)
  assert_eq(load_int(base + 1UL, space~, rt~), None)
  assert_eq(rt.count_of(Alignment), 1)
  assert_eq(
    first_line(rt).contains(
      "runtime error: reference binding to misaligned address 0x10001 for type 'int', which requires 4 byte alignment",
    ),
    true,
  )
}

///|
test "aligned store and load round-trip through the sandbox" {
  let rt = fresh_rt()
  let space = fresh_space()
  let base = space.alloc(ty_int)
  assert_eq(store_int(base, -123456, space~, rt~), true)
  assert_eq(load_int(base, space~, rt~), Some(-123456))
  assert_eq(rt.error_count(), 0)
}

///|
test "signed narrowing loads sign-extend" {
  let rt = fresh_rt()
  let space = fresh_space()
  let base = space.alloc(ty_schar)
  assert_eq(space.write_bytes(base, 1, 0xFFUL), true)
  assert_eq(load(base, ty_schar, space~, rt~), Some(Signed(-1L)))
  assert_eq(rt.error_count(), 0)
}

///|
test "object-size catches an access past the end" {
  let rt = fresh_rt()
  let space = fresh_space()
  let base = space.alloc_array(ty_int, 4)
  assert_eq(load_int(base + 16UL, space~, rt~), None)
  assert_eq(rt.count_of(ObjectSize), 1)
  assert_eq(
    first_line(rt).contains(
      "runtime error: reference binding to address 0x10010 which does not point to an object of type 'int'",
    ),
    true,
  )
}

///|
test "object-size catches a straddling access" {
  let rt = fresh_rt()
  let space = fresh_space()
  // A 2-byte object cannot hold a 4-byte int even at an aligned address.
  let base = space.alloc_array(ty_schar, 2)
  assert_eq(load(base, ty_int, space~, rt~), None)
  assert_eq(rt.count_of(ObjectSize), 1)
  assert_eq(rt.count_of(Alignment), 0)
}

///|
test "freed objects no longer satisfy object-size" {
  let rt = fresh_rt()
  let space = fresh_space()
  let base = space.alloc(ty_int)
  assert_eq(space.free(base), true)
  assert_eq(load_int(base, space~, rt~), None)
  assert_eq(rt.count_of(ObjectSize), 1)
}

///|
test "object-size is skipped when the check is disabled" {
  let rt = Runtime::new(Options::default(), CheckSet::parse("null,alignment"))
  rt.set_sink(Memory([]))
  let space = fresh_space()
  let base = space.alloc_array(ty_int, 4)
  assert_eq(load_int(base + 16UL, space~, rt~), None)
  assert_eq(rt.error_count(), 0)
}

///|
test "array index out of bounds names the array type" {
  let rt = fresh_rt()
  let space = fresh_space()
  let base = space.alloc_array(ty_int, 4)
  assert_eq(array_at(base, ty_int, 4, 4, space~, rt~), None)
  assert_eq(rt.count_of(ArrayBounds), 1)
  assert_eq(
    first_line(rt).contains(
      "runtime error: index 4 out of bounds for type 'int [4]'",
    ),
    true,
  )
}

///|
test "negative array index is out of bounds" {
  let rt = fresh_rt()
  let space = fresh_space()
  let base = space.alloc_array(ty_int, 4)
  assert_eq(array_at(base, ty_int, 4, -1, space~, rt~), None)
  assert_eq(first_line(rt).contains("index -1 out of bounds"), true)
}

///|
test "in-range indices yield the element address" {
  let rt = fresh_rt()
  let space = fresh_space()
  let base = space.alloc_array(ty_int, 4)
  assert_eq(array_at(base, ty_int, 4, 0, space~, rt~), Some(base))
  assert_eq(array_at(base, ty_int, 4, 3, space~, rt~), Some(base + 12UL))
  assert_eq(rt.error_count(), 0)
}

///|
test "local-bounds is a separate check outside undefined" {
  let rt = fresh_rt()
  let space = fresh_space()
  let base = space.alloc_array(ty_int, 4)
  assert_eq(array_at(base, ty_int, 4, 9, local_bounds=true, space~, rt~), None)
  assert_eq(rt.count_of(LocalBounds), 1)
  assert_eq(rt.count_of(ArrayBounds), 0)
  let strict = Runtime::new(Options::default(), CheckSet::undefined())
  strict.set_sink(Memory([]))
  let _ = array_at(base, ty_int, 4, 9, local_bounds=true, space~, rt=strict)
  assert_eq(strict.error_count(), 0)
}

///|
test "bool load rejects bit patterns other than 0 and 1" {
  let rt = fresh_rt()
  let space = fresh_space()
  let base = space.alloc(ty_bool)
  assert_eq(space.write_bytes(base, 1, 2UL), true)
  assert_eq(load_bool(base, space~, rt~), None)
  assert_eq(rt.count_of(Bool), 1)
  assert_eq(
    first_line(rt).contains(
      "runtime error: load of value 2, which is not a valid value for type 'bool'",
    ),
    true,
  )
}

///|
test "valid bool loads are silent" {
  let rt = fresh_rt()
  let space = fresh_space()
  let base = space.alloc(ty_bool)
  assert_eq(space.write_bytes(base, 1, 1UL), true)
  assert_eq(load_bool(base, space~, rt~), Some(true))
  assert_eq(space.write_bytes(base, 1, 0UL), true)
  assert_eq(load_bool(base, space~, rt~), Some(false))
  assert_eq(rt.error_count(), 0)
}

///|
test "enum load rejects values outside the enumerator set" {
  let rt = fresh_rt()
  let space = fresh_space()
  let color = TypeInfo::enumeration("Color")
  let base = space.alloc(color)
  assert_eq(space.write_bytes(base, 4, 7UL), true)
  assert_eq(load_enum(base, color, [0L, 1L, 2L], space~, rt~), Some(7L))
  assert_eq(rt.count_of(Enum), 1)
  assert_eq(
    first_line(rt).contains(
      "runtime error: load of value 7, which is not a valid value for type 'Color'",
    ),
    true,
  )
}

///|
test "valid enum loads are silent" {
  let rt = fresh_rt()
  let space = fresh_space()
  let color = TypeInfo::enumeration("Color")
  let base = space.alloc(color)
  assert_eq(space.write_bytes(base, 4, 2UL), true)
  assert_eq(load_enum(base, color, [0L, 1L, 2L], space~, rt~), Some(2L))
  assert_eq(rt.error_count(), 0)
}

///|
test "pointer overflow: zero offset to null" {
  let rt = fresh_rt()
  assert_eq(ptr_add(0UL, 0UL, rt~), 0UL)
  assert_eq(rt.count_of(PointerOverflow), 1)
  assert_eq(
    first_line(rt).contains(
      "runtime error: applying zero offset to null pointer",
    ),
    true,
  )
}

///|
test "pointer overflow: non-zero offset to null" {
  let rt = fresh_rt()
  assert_eq(ptr_add(0UL, 8UL, rt~), 8UL)
  assert_eq(
    first_line(rt).contains(
      "runtime error: applying non-zero offset 0x8 to null pointer",
    ),
    true,
  )
}

///|
test "pointer overflow: non-null pointer wrapping to null" {
  let rt = fresh_rt()
  assert_eq(ptr_add(18446744073709551615UL, 1UL, rt~), 0UL)
  assert_eq(
    first_line(rt).contains(
      "applying non-zero offset 0xffffffffffffffff to non-null pointer resulted in null pointer",
    ),
    true,
  )
}

///|
test "pointer overflow: addition wraps" {
  let rt = fresh_rt()
  let result = ptr_add(18446744073709551610UL, 100UL, rt~)
  assert_eq(result, 94UL)
  assert_eq(
    first_line(rt).contains(
      "addition of unsigned offset to 0xfffffffffffffffa overflowed to 0x5e",
    ),
    true,
  )
}

///|
test "pointer overflow: subtraction wraps" {
  let rt = fresh_rt()
  let result = ptr_sub(16UL, 100UL, rt~)
  assert_eq(result, 18446744073709551532UL)
  assert_eq(
    first_line(rt).contains(
      "subtraction of unsigned offset from 0x10 overflowed to 0xffffffffffffffac",
    ),
    true,
  )
}

///|
test "clean pointer arithmetic is silent" {
  let rt = fresh_rt()
  assert_eq(ptr_add(4096UL, 8UL, rt~), 4104UL)
  assert_eq(ptr_sub(4096UL, 8UL, rt~), 4088UL)
  assert_eq(ptr_add(4096UL, 0UL, rt~), 4096UL)
  assert_eq(rt.error_count(), 0)
}

///|
test "pointer index expression overflow" {
  let rt = fresh_rt()
  // 8 * (2^61 + 1) wraps to 8, so the reported result differs from the base.
  let result = ptr_index(4096UL, 8UL, 2305843009213693953L, rt~)
  assert_eq(result, 4104UL)
  assert_eq(
    first_line(rt).contains(
      "pointer index expression with base 0x1000 overflowed to 0x1008",
    ),
    true,
  )
  let negative = fresh_rt()
  assert_eq(ptr_index(4096UL, 8UL, -2305843009213693953L, rt=negative), 4088UL)
  assert_eq(
    first_line(negative).contains(
      "pointer index expression with base 0x1000 overflowed to 0xff8",
    ),
    true,
  )
}

///|
test "pointer index offset that wraps to exactly zero" {
  let rt = fresh_rt()
  assert_eq(ptr_index(4096UL, 8UL, 2305843009213693952L, rt~), 4096UL)
  assert_eq(
    first_line(rt).contains(
      "pointer index expression with base 0x1000 overflowed to 0x1000",
    ),
    true,
  )
}

///|
test "clean pointer index expression" {
  let rt = fresh_rt()
  assert_eq(ptr_index(4096UL, 4UL, 3L, rt~), 4108UL)
  assert_eq(ptr_index(4096UL, 4UL, -1L, rt~), 4092UL)
  assert_eq(rt.error_count(), 0)
}

///|
test "downcast of null pointer" {
  let rt = fresh_rt()
  let derived = TypeInfo::structure("Derived")
  assert_eq(check_downcast(0UL, derived, rt~), None)
  // A null pointer is reported under `null`, as in __ubsan_handle_type_mismatch.
  assert_eq(rt.count_of(Null), 1)
  assert_eq(
    first_line(rt).contains(
      "runtime error: downcast of null pointer of type 'Derived'",
    ),
    true,
  )
}

///|
test "downcast to the wrong dynamic type notes the actual type" {
  let rt = fresh_rt()
  let space = fresh_space()
  let base_ty = TypeInfo::structure("Base")
  let derived = TypeInfo::structure("Derived")
  let base = space.alloc(base_ty, dynamic_ty=Some(base_ty))
  assert_eq(check_downcast(base, derived, space~, rt~), None)
  assert_eq(rt.count_of(Vptr), 1)
  let lines = rt.captured_lines()
  assert_eq(
    lines[0].contains(
      "downcast of address 0x10000 which does not point to an object of type 'Derived'",
    ),
    true,
  )
  assert_eq(lines[1].contains("object is of type 'Base'"), true)
}

///|
test "downcast to the correct dynamic type is silent" {
  let rt = fresh_rt()
  let space = fresh_space()
  let derived = TypeInfo::structure("Derived")
  let base = space.alloc(derived, dynamic_ty=Some(derived))
  assert_eq(check_downcast(base, derived, space~, rt~), Some(base))
  assert_eq(rt.error_count(), 0)
}

///|
test "function type mismatch names the expected signature" {
  let rt = fresh_rt()
  let expected = TypeInfo::function_type("void (int)")
  let actual = TypeInfo::function_type("void (long)")
  assert_eq(call_function("fp", expected, actual, rt~), false)
  assert_eq(rt.count_of(Function), 1)
  assert_eq(
    first_line(rt).contains(
      "runtime error: call to function fp through pointer to incorrect function type 'void (int)'",
    ),
    true,
  )
}

///|
test "matching function type is silent" {
  let rt = fresh_rt()
  let ty = TypeInfo::function_type("void (int)")
  assert_eq(call_function("fp", ty, ty, rt~), true)
  assert_eq(rt.error_count(), 0)
}
