///|
priv struct Local {
  ty : CType
  slot : Int32
}

///|
/// Per-function generation state. Every local object gets a stack slot, so an
/// uninitialized declaration really is uninitialized memory in the machine.
priv struct FnGen {
  env : Env
  ret : CType
  slots : Array[@ir.Slot]
  body : Array[@ir.Instr]
  scopes : Array[Map[String, Local]]
  breaks : Array[Int32]
  continues : Array[Int32]
  mut next_reg : Int32
  mut next_label : Int32
  mut loc : @base.Loc
}

///|
fn compile_function(
  env : Env,
  f : Function,
  body : Array[Stmt],
) -> @ir.Func raise CompileError {
  let params : Array[Int32] = []
  for i in 0..<f.params.length() {
    params.push(i)
  }
  let g : FnGen = {
    env,
    ret: f.ret,
    slots: [],
    body: [],
    scopes: [Map([])],
    breaks: [],
    continues: [],
    next_reg: f.params.length(),
    next_label: 0,
    loc: f.loc,
  }
  for i in 0..<f.params.length() {
    let p = f.params[i]
    if p.name == "" {
      continue
    }
    let slot = g.add_slot(p.name, p.ty.size())
    g.scopes[0][p.name] = { ty: p.ty, slot, }
    let addr = g.fresh()
    g.emit(AddrOf(dst=addr, slot~))
    // The caller already converted the argument to the parameter type.
    g.emit(Store(ptr=addr, src=i, nbytes=p.ty.size()))
  }
  for s in body {
    g.stmt(s)
  }
  // Falling off the end of a non-void function returns an indeterminate value.
  let last_is_ret = match g.body.last() {
    Some(instr) => instr.op is Ret(_)
    None => false
  }
  if !last_is_ret {
    g.loc = f.loc
    if f.ret is Void {
      g.emit(Ret(value=None))
    } else {
      let r = g.fresh()
      g.emit(Const(dst=r, value=0, width=f.ret.width()))
      g.emit(Ret(value=Some(r)))
    }
  }
  {
    name: f.name,
    params,
    nregs: g.next_reg,
    slots: g.slots,
    body: g.body,
    ret_width: f.ret.width(),
    loc: f.loc,
  }
}

///|
fn FnGen::fresh(self : FnGen) -> Int32 {
  let r = self.next_reg
  self.next_reg += 1
  r
}

///|
fn FnGen::label(self : FnGen) -> Int32 {
  let l = self.next_label
  self.next_label += 1
  l
}

///|
fn FnGen::mark(self : FnGen, label : Int32) -> Unit {
  self.emit(Label(id=label))
}

///|
fn FnGen::emit(self : FnGen, op : @ir.Op) -> Unit {
  self.body.push({ op, loc: self.loc, })
}

///|
fn FnGen::iconst(self : FnGen, value : UInt64, width : Int32) -> Int32 {
  let d = self.fresh()
  self.emit(Const(dst=d, value~, width~))
  d
}

///|
fn FnGen::add_slot(self : FnGen, name : String, size : Int32) -> Int32 {
  let i = self.slots.length()
  self.slots.push({ name, size, loc: self.loc, })
  i
}

///|
fn FnGen::push_scope(self : FnGen) -> Unit {
  self.scopes.push(Map([]))
}

///|
fn FnGen::pop_scope(self : FnGen) -> Unit {
  ignore(self.scopes.pop())
}

///|
fn FnGen::lookup(self : FnGen, name : String) -> Local? {
  let mut i = self.scopes.length() - 1
  while i >= 0 {
    match self.scopes[i].get(name) {
      Some(l) => return Some(l)
      None => ()
    }
    i -= 1
  }
  None
}

///|
/// Convert a value to another type, inserting the widen/narrow instruction
/// that keeps both the payload and the shadow correct.
fn FnGen::coerce(self : FnGen, reg : Int32, from : CType, to : CType) -> Int32 {
  let fw = from.width()
  let tw = to.width()
  if fw == tw {
    return reg
  }
  let d = self.fresh()
  if tw < fw {
    self.emit(Cast(dst=d, op=@ir.CastOp::Trunc, src=reg, width=tw))
  } else {
    let op = if from.is_signed() { @ir.CastOp::SExt } else { @ir.CastOp::ZExt }
    self.emit(Cast(dst=d, op~, src=reg, width=tw))
  }
  d
}

///|
/// Load an object. Arrays decay to a pointer to their first element.
fn FnGen::load(self : FnGen, addr : Int32, ty : CType) -> (Int32, CType) {
  match ty {
    Arr(of, _) => (addr, Ptr(of))
    _ => {
      let d = self.fresh()
      self.emit(Load(dst=d, ptr=addr, nbytes=ty.size()))
      (d, ty)
    }
  }
}

///|
fn FnGen::store(self : FnGen, addr : Int32, reg : Int32, ty : CType) -> Unit {
  self.emit(Store(ptr=addr, src=reg, nbytes=ty.size()))
}

///|
fn FnGen::zero_fill(self : FnGen, addr : Int32, size : Int32) -> Unit {
  let zero = self.iconst(0, 32)
  let n = self.iconst(size.to_uint64(), 64)
  self.emit(Call(dst=None, callee="memset", args=[addr, zero, n]))
}

///|
fn FnGen::scale(self : FnGen, reg : Int32, ty : CType, factor : Int32) -> Int32 {
  let wide = self.coerce(reg, ty, Int(64, true))
  if factor == 1 {
    return wide
  }
  let k = self.iconst(factor.to_uint64(), 64)
  let d = self.fresh()
  self.emit(Bin(dst=d, op=Mul, lhs=wide, rhs=k, width=64))
  d
}
