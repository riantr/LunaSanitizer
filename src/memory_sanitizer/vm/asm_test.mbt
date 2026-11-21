///|
/// A small assembler so the tests read like the programs they model.
struct Builder {
  name : String
  params : Array[Int32]
  slots : Array[@ir.Slot]
  body : Array[@ir.Instr]
  mut next_reg : Int32
  mut next_label : Int32
  mut line : Int32
}

///|
fn Builder::new(name : String, nparams~ : Int32 = 0) -> Builder {
  let params : Array[Int32] = []
  for i in 0..<nparams {
    params.push(i)
  }
  {
    name,
    params,
    slots: [],
    body: [],
    next_reg: nparams,
    next_label: 0,
    line: 1,
  }
}

///|
fn Builder::reg(self : Builder) -> Int32 {
  let r = self.next_reg
  self.next_reg += 1
  r
}

///|
fn Builder::fresh_label(self : Builder) -> Int32 {
  let l = self.next_label
  self.next_label += 1
  l
}

///|
fn Builder::slot(self : Builder, name : String, size : Int32) -> Int32 {
  let i = self.slots.length()
  self.slots.push({ name, size, loc: @base.Loc::at("t.c", self.line, 1), })
  i
}

///|
fn Builder::emit(self : Builder, op : @ir.Op) -> Unit {
  self.body.push({ op, loc: @base.Loc::at("t.c", self.line, 1), })
  self.line += 1
}

///|
fn Builder::iconst(
  self : Builder,
  value : UInt64,
  width~ : Int32 = 32,
) -> Int32 {
  let d = self.reg()
  self.emit(Const(dst=d, value~, width~))
  d
}

///|
fn Builder::addr_of(self : Builder, slot : Int32) -> Int32 {
  let d = self.reg()
  self.emit(AddrOf(dst=d, slot~))
  d
}

///|
fn Builder::load(self : Builder, ptr : Int32, nbytes : Int32) -> Int32 {
  let d = self.reg()
  self.emit(Load(dst=d, ptr~, nbytes~))
  d
}

///|
fn Builder::store(
  self : Builder,
  ptr : Int32,
  src : Int32,
  nbytes : Int32,
) -> Unit {
  self.emit(Store(ptr~, src~, nbytes~))
}

///|
fn Builder::bin(
  self : Builder,
  op : @ir.BinOp,
  lhs : Int32,
  rhs : Int32,
  width~ : Int32 = 32,
) -> Int32 {
  let d = self.reg()
  self.emit(Bin(dst=d, op~, lhs~, rhs~, width~))
  d
}

///|
fn Builder::call(self : Builder, callee : String, args : Array[Int32]) -> Int32 {
  let d = self.reg()
  self.emit(Call(dst=Some(d), callee~, args~))
  d
}

///|
fn Builder::call_void(
  self : Builder,
  callee : String,
  args : Array[Int32],
) -> Unit {
  self.emit(Call(dst=None, callee~, args~))
}

///|
fn Builder::branch(self : Builder, cond : Int32, t : Int32, e : Int32) -> Unit {
  self.emit(Branch(cond~, then_label=t, else_label=e))
}

///|
fn Builder::mark(self : Builder, label : Int32) -> Unit {
  self.emit(Label(id=label))
}

///|
fn Builder::ret(self : Builder, value : Int32?) -> Unit {
  self.emit(Ret(value~))
}

///|
fn Builder::func(self : Builder, ret_width~ : Int32 = 32) -> @ir.Func {
  {
    name: self.name,
    params: self.params,
    nregs: self.next_reg,
    slots: self.slots,
    body: self.body,
    ret_width,
    loc: @base.Loc::at("t.c", 1, 1),
  }
}

///|
fn program(funcs : Array[@ir.Func]) -> @ir.Program {
  { funcs, globals: [], entry: "main", }
}

///|
fn first_kind(m : @vm.Machine) -> @base.ErrorKind? {
  match m.sink().diagnostics().get(0) {
    Some(d) => Some(d.kind)
    None => None
  }
}
