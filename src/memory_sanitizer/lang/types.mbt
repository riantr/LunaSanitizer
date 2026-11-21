///|
/// The C subset understood by the front end. Sizes follow the LP64 model that
/// the simulated address space uses: `long` and pointers are 64 bits.
#derive(Eq, Debug)
pub(all) enum CType {
  Void
  /// Width in bits, and whether the type is signed.
  Int(Int32, Bool)
  Ptr(CType)
  Arr(CType, Int32)
}

///|
pub const PTR_BITS : Int32 = 64

///|
pub fn CType::size(self : CType) -> Int32 {
  match self {
    Void => 1
    Int(bits, _) => bits / 8
    Ptr(_) => PTR_BITS / 8
    Arr(of, len) => of.size() * len
  }
}

///|
/// Width of the value a register holds for this type. Arrays decay to pointers.
pub fn CType::width(self : CType) -> Int32 {
  match self {
    Void => 32
    Int(bits, _) => bits
    Ptr(_) => PTR_BITS
    Arr(_) => PTR_BITS
  }
}

///|
pub fn CType::is_signed(self : CType) -> Bool {
  match self {
    Int(_, signed) => signed
    _ => false
  }
}

///|
pub fn CType::is_integer(self : CType) -> Bool {
  self is Int(_)
}

///|
pub fn CType::is_pointer(self : CType) -> Bool {
  self is Ptr(_)
}

///|
pub fn CType::decay(self : CType) -> CType {
  match self {
    Arr(of, _) => Ptr(of)
    _ => self
  }
}

///|
pub fn CType::pointee(self : CType) -> CType {
  match self {
    Ptr(to) => to
    Arr(of, _) => of
    _ => Int(8, true)
  }
}

///|
/// C integer promotions: anything narrower than `int` becomes `int`.
pub fn CType::promote(self : CType) -> CType {
  match self {
    Int(bits, _) => if bits < 32 { Int(32, true) } else { self }
    _ => self.decay()
  }
}

///|
pub fn common_type(a : CType, b : CType) -> CType {
  let x = a.promote()
  let y = b.promote()
  if x is Ptr(_) {
    return x
  }
  if y is Ptr(_) {
    return y
  }
  if x.width() > y.width() {
    return x
  }
  if y.width() > x.width() {
    return y
  }
  Int(x.width(), x.is_signed() && y.is_signed())
}

///|
pub fn CType::format(self : CType) -> String {
  match self {
    Void => "void"
    Int(bits, signed) => {
      let prefix = if signed { "" } else { "unsigned " }
      let base = match bits {
        8 => "char"
        16 => "short"
        32 => "int"
        _ => "long"
      }
      prefix + base
    }
    Ptr(to) => to.format() + "*"
    Arr(of, len) => "\{of.format()}[\{len}]"
  }
}

///|
pub(all) suberror CompileError {
  Msg(String)
}

///|
pub fn compile_error(msg : String, loc : @base.Loc) -> CompileError {
  Msg("\{loc.format()}: \{msg}")
}

///|
pub fn fail(msg : String, loc : @base.Loc) -> Unit raise CompileError {
  raise compile_error(msg, loc)
}
