///|
#derive(Eq, Debug)
pub(all) enum BinOp {
  Add
  Sub
  Mul
  UDiv
  SDiv
  URem
  SRem
  And
  Or
  Xor
  Shl
  LShr
  AShr
}

///|
#derive(Eq, Debug)
pub(all) enum UnOp {
  Neg
  Not
  LNot
}

///|
#derive(Eq, Debug)
pub(all) enum CastOp {
  Trunc
  ZExt
  SExt
}

///|
/// One IR instruction. Every value-producing instruction carries a width in
/// bits, which is what makes shadow propagation bit-precise.
///
/// Registers are indices into the current frame's register file; slots are
/// indices into the frame's stack objects; labels are branch targets.
#derive(Debug)
pub(all) enum Op {
  Const(dst~ : Int32, value~ : UInt64, width~ : Int32)
  Mov(dst~ : Int32, src~ : Int32)
  /// Address of a local stack slot.
  AddrOf(dst~ : Int32, slot~ : Int32)
  /// Address of a global object.
  GlobalAddr(dst~ : Int32, global~ : Int32)
  Load(dst~ : Int32, ptr~ : Int32, nbytes~ : Int32)
  Store(ptr~ : Int32, src~ : Int32, nbytes~ : Int32)
  Bin(dst~ : Int32, op~ : BinOp, lhs~ : Int32, rhs~ : Int32, width~ : Int32)
  Un(dst~ : Int32, op~ : UnOp, src~ : Int32, width~ : Int32)
  Cast(dst~ : Int32, op~ : CastOp, src~ : Int32, width~ : Int32)
  Cmp(
    dst~ : Int32,
    pred~ : @shadow.Pred,
    lhs~ : Int32,
    rhs~ : Int32,
    width~ : Int32,
  )
  Select(
    dst~ : Int32,
    cond~ : Int32,
    if_true~ : Int32,
    if_false~ : Int32,
    width~ : Int32,
  )
  Branch(cond~ : Int32, then_label~ : Int32, else_label~ : Int32)
  Jump(label~ : Int32)
  Label(id~ : Int32)
  /// `dst` is None for a void call.
  Call(dst~ : Int32?, callee~ : String, args~ : Array[Int32])
  Ret(value~ : Int32?)
  /// An observable boundary: arguments must be initialized.
  Syscall(name~ : String, args~ : Array[Int32])
}

///|
#derive(Debug)
pub(all) struct Instr {
  op : Op
  loc : @base.Loc
}

///|
/// A local object. Its contents start out uninitialized, exactly like a C
/// automatic variable without an initializer.
#derive(Debug)
pub(all) struct Slot {
  name : String
  size : Int32
  loc : @base.Loc
}

///|
#derive(Debug)
pub(all) struct Func {
  name : String
  /// Registers that receive the arguments, in order.
  params : Array[Int32]
  nregs : Int32
  slots : Array[Slot]
  body : Array[Instr]
  ret_width : Int32
  loc : @base.Loc
}

///|
#derive(Debug)
pub(all) struct Global {
  name : String
  size : Int32
  /// `None` means zero-initialized, as C requires for static storage.
  init : Bytes?
}

///|
#derive(Debug)
pub(all) struct Program {
  funcs : Array[Func]
  globals : Array[Global]
  entry : String
}

///|
pub fn Program::find_func(self : Program, name : String) -> Func? {
  for f in self.funcs {
    if f.name == name {
      return Some(f)
    }
  }
  None
}

///|
/// Map each label id to its instruction index.
pub fn Func::label_map(self : Func) -> Map[Int32, Int32] {
  let m : Map[Int32, Int32] = Map([])
  for i in 0..<self.body.length() {
    match self.body[i].op {
      Label(id~) => m[id] = i
      _ => ()
    }
  }
  m
}
