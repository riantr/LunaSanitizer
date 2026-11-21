///|
/// One allocated object in the sandbox: the metadata UBSan's pointer checks
/// need, plus the backing bytes so loads and stores are real.
pub(all) struct Object {
  base : UInt64
  size : UInt64
  align : Int32
  ty : @runtime.TypeInfo
  mut alive : Bool
  mut dynamic_ty : @runtime.TypeInfo?
  mut data : Array[Byte]
}

///|
/// A bump allocator over a flat 64-bit address space. Address 0 is never
/// handed out, so a null pointer is always distinguishable from a live object.
pub(all) struct AddressSpace {
  mut next : UInt64
  mut objects : Array[Object]
}

///|
pub fn AddressSpace::new() -> AddressSpace {
  { next: 65536UL, objects: [], }
}

///|
/// The process-wide sandbox used when a caller does not supply one.
pub let default_space : AddressSpace = AddressSpace::new()

///|
pub fn size_of(ty : @runtime.TypeInfo) -> UInt64 {
  if ty.bit_width <= 0 {
    1UL
  } else {
    ((ty.bit_width + 7) / 8).to_uint64()
  }
}

///|
pub fn alignment_of(ty : @runtime.TypeInfo) -> Int32 {
  let s = size_of(ty).to_int()
  if s < 1 {
    1
  } else if s > 8 {
    8
  } else {
    s
  }
}

///|
fn round_up(addr : UInt64, align : Int32) -> UInt64 {
  let a = align.to_uint64()
  if a <= 1UL {
    return addr
  }
  let rem = addr % a
  if rem == 0UL {
    addr
  } else {
    addr + (a - rem)
  }
}

///|
fn install(
  space : AddressSpace,
  base : UInt64,
  size : UInt64,
  align : Int32,
  ty : @runtime.TypeInfo,
  dynamic_ty : @runtime.TypeInfo?,
) -> UInt64 {
  let obj : Object = {
    base,
    size,
    align,
    ty,
    alive: true,
    dynamic_ty,
    data: Array::make(size.to_int(), 0),
  }
  space.objects.push(obj)
  space.next = round_up(base + size, align)
  base
}

///|
pub fn AddressSpace::alloc(
  self : AddressSpace,
  ty : @runtime.TypeInfo,
  align~ : Int32 = 0,
  dynamic_ty~ : @runtime.TypeInfo? = None,
) -> UInt64 {
  let a = if align > 0 { align } else { alignment_of(ty) }
  let base = round_up(self.next, a)
  install(self, base, size_of(ty), a, ty, dynamic_ty)
}

///|
/// Allocate `count` elements. The object's declared type is the array type, so
/// out-of-range indices report against `'int [4]'` exactly as clang does.
pub fn AddressSpace::alloc_array(
  self : AddressSpace,
  elem : @runtime.TypeInfo,
  count : Int32,
  align~ : Int32 = 0,
) -> UInt64 {
  let a = if align > 0 { align } else { alignment_of(elem) }
  let base = round_up(self.next, a)
  let size = size_of(elem) * count.to_uint64()
  let ty = @runtime.TypeInfo::array_of(elem, count)
  install(self, base, size, a, ty, None)
}

///|
pub fn AddressSpace::free(self : AddressSpace, addr : UInt64) -> Bool {
  for i in 0..<self.objects.length() {
    let obj = self.objects[i]
    if obj.base == addr && obj.alive {
      obj.alive = false
      return true
    }
  }
  false
}

///|
/// The live object containing `addr`, or None when the address is null,
/// unmapped, or belongs to a freed object.
pub fn AddressSpace::find(self : AddressSpace, addr : UInt64) -> Object? {
  for obj in self.objects {
    if obj.alive && addr >= obj.base && addr < obj.base + obj.size {
      return Some(obj)
    }
  }
  None
}

///|
/// The live object starting exactly at `addr`.
pub fn AddressSpace::find_base(self : AddressSpace, addr : UInt64) -> Object? {
  for obj in self.objects {
    if obj.alive && obj.base == addr {
      return Some(obj)
    }
  }
  None
}

///|
pub fn AddressSpace::set_dynamic_ty(
  self : AddressSpace,
  addr : UInt64,
  ty : @runtime.TypeInfo,
) -> Bool {
  match self.find_base(addr) {
    None => false
    Some(obj) => {
      obj.dynamic_ty = Some(ty)
      true
    }
  }
}

///|
/// Little-endian read of `n` bytes. None when the access leaves the object.
pub fn AddressSpace::read_bytes(
  self : AddressSpace,
  addr : UInt64,
  n : Int32,
) -> UInt64? {
  match self.find(addr) {
    None => None
    Some(obj) => {
      let off = (addr - obj.base).to_int()
      if n <= 0 || off + n > obj.data.length() {
        return None
      }
      let mut v = 0UL
      for i in 0..<n {
        v = v | (obj.data[off + i].to_uint().to_uint64() << (i * 8))
      }
      Some(v)
    }
  }
}

///|
pub fn AddressSpace::write_bytes(
  self : AddressSpace,
  addr : UInt64,
  n : Int32,
  value : UInt64,
) -> Bool {
  match self.find(addr) {
    None => false
    Some(obj) => {
      let off = (addr - obj.base).to_int()
      if n <= 0 || off + n > obj.data.length() {
        return false
      }
      for i in 0..<n {
        obj.data[off + i] = ((value >> (i * 8)) & 0xFFUL).to_byte()
      }
      true
    }
  }
}

///|
pub fn AddressSpace::reset(self : AddressSpace) -> Unit {
  self.objects.clear()
  self.next = 65536UL
}
