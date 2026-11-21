///|
fn FnGen::type_of_name(
  self : FnGen,
  name : String,
  loc : @base.Loc,
) -> CType raise CompileError {
  match self.lookup(name) {
    Some(l) => l.ty
    None =>
      match self.env.global_types.get(name) {
        Some(ty) => ty
        None => raise compile_error("undeclared identifier '\{name}'", loc)
      }
  }
}

///|
fn result_type(op : BinOp, ta : CType, tb : CType) -> CType {
  let a = ta.decay()
  let b = tb.decay()
  if a is Ptr(_) && op is (Add | Sub) && !(b is Ptr(_)) {
    return a
  }
  if b is Ptr(_) && op is Add && !(a is Ptr(_)) {
    return b
  }
  if a is Ptr(_) && b is Ptr(_) && op is Sub {
    return Int(64, true)
  }
  common_type(a, b)
}

///|
/// Static type inference, used by `sizeof(expr)` and by the ternary join.
fn FnGen::infer(self : FnGen, e : Expr) -> CType raise CompileError {
  match e.node {
    Num(_, ty) => ty
    Str(bytes) => Arr(Int(8, true), bytes.length())
    Var(name) => self.type_of_name(name, e.loc)
    Un(AddrOf, a) => Ptr(self.infer(a))
    Un(Deref, a) => self.infer(a).pointee()
    Un(LNot, _) => Int(32, true)
    Un(op, a) => {
      let t = self.infer(a)
      match op {
        PreInc | PreDec | PostInc | PostDec => t
        _ => t.promote()
      }
    }
    Bin(op, a, b) =>
      if op.is_logical() || op.is_comparison() {
        Int(32, true)
      } else {
        let ta = self.infer(a)
        let tb = self.infer(b)
        if op is (Shl | Shr) {
          ta.promote()
        } else {
          result_type(op, ta, tb)
        }
      }
    Set(a, _) => self.infer(a)
    Compound(_, a, _) => self.infer(a)
    Ternary(_, a, b) => common_type(self.infer(a), self.infer(b))
    Call(name, _) =>
      match self.env.signatures.get(name) {
        Some(s) => s.ret
        None =>
          raise compile_error("call to undeclared function '\{name}'", e.loc)
      }
    Subscript(a, _) => self.infer(a).pointee()
    Cast(ty, _) => ty
    SizeOfType(_) | SizeOfExpr(_) => Int(64, false)
  }
}

///|
/// Address and object type of an lvalue.
fn FnGen::addr(self : FnGen, e : Expr) -> (Int32, CType) raise CompileError {
  self.loc = e.loc
  match e.node {
    Var(name) =>
      match self.lookup(name) {
        Some(l) => {
          let d = self.fresh()
          self.emit(AddrOf(dst=d, slot=l.slot))
          (d, l.ty)
        }
        None =>
          match self.env.global_index.get(name) {
            Some(i) => {
              let d = self.fresh()
              self.emit(GlobalAddr(dst=d, global=i))
              (d, self.env.global_types[name])
            }
            None =>
              raise compile_error("undeclared identifier '\{name}'", e.loc)
          }
      }
    Un(Deref, p) => {
      let (a, t) = self.expr(p)
      if !(t.decay() is Ptr(_)) {
        fail("dereference of a non-pointer value", e.loc)
      }
      (a, t.pointee())
    }
    Subscript(base, idx) => {
      let (a, t) = self.expr(base)
      if !(t.decay() is Ptr(_)) {
        fail("subscript of a non-pointer value", e.loc)
      }
      let elem = t.pointee()
      let (i, it) = self.expr(idx)
      let scaled = self.scale(i, it, elem.size())
      let d = self.fresh()
      self.emit(Bin(dst=d, op=@ir.BinOp::Add, lhs=a, rhs=scaled, width=64))
      (d, elem)
    }
    _ => raise compile_error("expression is not an lvalue", e.loc)
  }
}

///|
fn FnGen::expr(self : FnGen, e : Expr) -> (Int32, CType) raise CompileError {
  self.loc = e.loc
  match e.node {
    Num(v, ty) => (self.iconst(v, ty.width()), ty)
    Str(bytes) => {
      let idx = self.env.add_string(bytes)
      let d = self.fresh()
      self.emit(GlobalAddr(dst=d, global=idx))
      (d, Arr(Int(8, true), bytes.length()))
    }
    Var(_) | Un(Deref, _) | Subscript(_, _) => {
      let (a, ty) = self.addr(e)
      self.load(a, ty)
    }
    Un(op, arg) => self.unary(op, arg, e.loc)
    Bin(op, a, b) =>
      if op.is_logical() {
        self.logical(op, a, b)
      } else {
        let (x, tx) = self.expr(a)
        let (y, ty) = self.expr(b)
        self.binary_values(op, x, tx, y, ty)
      }
    Set(lhs, rhs) => {
      let (a, lty) = self.addr(lhs)
      if lty is Arr(_) {
        fail("cannot assign to an array", e.loc)
      }
      let (v, vt) = self.expr(rhs)
      let stored = self.coerce(v, vt, lty)
      self.store(a, stored, lty)
      (stored, lty)
    }
    Compound(op, lhs, rhs) => {
      let (a, lty) = self.addr(lhs)
      if lty is Arr(_) {
        fail("cannot assign to an array", e.loc)
      }
      let (old, _) = self.load(a, lty)
      let (rv, rt) = self.expr(rhs)
      let (res, rty) = self.binary_values(op, old, lty, rv, rt)
      let stored = self.coerce(res, rty, lty)
      self.store(a, stored, lty)
      (stored, lty)
    }
    Ternary(c, y, n) => self.ternary(c, y, n)
    Call(name, args) => self.call(name, args, e.loc)
    Cast(ty, arg) => {
      let (a, at) = self.expr(arg)
      (self.coerce(a, at, ty), ty)
    }
    SizeOfType(ty) => (self.iconst(ty.size().to_uint64(), 64), Int(64, false))
    SizeOfExpr(arg) => {
      let ty = self.infer(arg)
      (self.iconst(ty.size().to_uint64(), 64), Int(64, false))
    }
  }
}

///|
fn FnGen::unary(
  self : FnGen,
  op : UnOp,
  arg : Expr,
  loc : @base.Loc,
) -> (Int32, CType) raise CompileError {
  match op {
    AddrOf => {
      let (a, ty) = self.addr(arg)
      (a, Ptr(ty))
    }
    Deref => {
      let (a, ty) = self.addr(arg)
      self.load(a, ty)
    }
    Neg | Plus | BNot | LNot => {
      let (a, at) = self.expr(arg)
      let t = at.promote()
      let x = self.coerce(a, at, t)
      match op {
        Neg => {
          let d = self.fresh()
          self.emit(Un(dst=d, op=@ir.UnOp::Neg, src=x, width=t.width()))
          (d, t)
        }
        BNot => {
          let d = self.fresh()
          self.emit(Un(dst=d, op=@ir.UnOp::Not, src=x, width=t.width()))
          (d, t)
        }
        LNot => {
          let zero = self.iconst(0, t.width())
          let d = self.fresh()
          self.emit(
            Cmp(dst=d, pred=@shadow.Pred::Eq, lhs=x, rhs=zero, width=t.width()),
          )
          (d, Int(32, true))
        }
        _ => (x, t)
      }
    }
    PreInc | PreDec | PostInc | PostDec => {
      let (a, ty) = self.addr(arg)
      if ty is Arr(_) {
        fail("cannot increment an array", loc)
      }
      let (old, _) = self.load(a, ty)
      let step = if ty is Ptr(_) { ty.pointee().size() } else { 1 }
      let one = self.iconst(step.to_uint64(), ty.width())
      let iop = if op is (PreInc | PostInc) {
        @ir.BinOp::Add
      } else {
        @ir.BinOp::Sub
      }
      let d = self.fresh()
      self.emit(Bin(dst=d, op=iop, lhs=old, rhs=one, width=ty.width()))
      self.store(a, d, ty)
      if op is (PostInc | PostDec) {
        (old, ty)
      } else {
        (d, ty)
      }
    }
  }
}

///|
fn comparison_pred(op : BinOp, signed : Bool) -> @shadow.Pred {
  match op {
    Eq => @shadow.Pred::Eq
    Ne => @shadow.Pred::Ne
    Lt => if signed { @shadow.Pred::Slt } else { @shadow.Pred::Ult }
    Le => if signed { @shadow.Pred::Sle } else { @shadow.Pred::Ule }
    Gt => if signed { @shadow.Pred::Sgt } else { @shadow.Pred::Ugt }
    _ => if signed { @shadow.Pred::Sge } else { @shadow.Pred::Uge }
  }
}

///|
fn FnGen::binary_values(
  self : FnGen,
  op : BinOp,
  a : Int32,
  at : CType,
  b : Int32,
  bt : CType,
) -> (Int32, CType) {
  let ta = at.decay()
  let tb = bt.decay()
  if ta is Ptr(_) && op is (Add | Sub) && !(tb is Ptr(_)) {
    let scaled = self.scale(b, bt, ta.pointee().size())
    let iop = if op is Add { @ir.BinOp::Add } else { @ir.BinOp::Sub }
    let d = self.fresh()
    self.emit(Bin(dst=d, op=iop, lhs=a, rhs=scaled, width=64))
    return (d, ta)
  }
  if tb is Ptr(_) && op is Add && !(ta is Ptr(_)) {
    let scaled = self.scale(a, at, tb.pointee().size())
    let d = self.fresh()
    self.emit(Bin(dst=d, op=@ir.BinOp::Add, lhs=b, rhs=scaled, width=64))
    return (d, tb)
  }
  if ta is Ptr(_) && tb is Ptr(_) && op is Sub {
    let d = self.fresh()
    self.emit(Bin(dst=d, op=@ir.BinOp::Sub, lhs=a, rhs=b, width=64))
    let esize = ta.pointee().size()
    if esize == 1 {
      return (d, Int(64, true))
    }
    let k = self.iconst(esize.to_uint64(), 64)
    let q = self.fresh()
    self.emit(Bin(dst=q, op=@ir.BinOp::SDiv, lhs=d, rhs=k, width=64))
    return (q, Int(64, true))
  }
  if op.is_comparison() {
    let t = common_type(ta, tb)
    let x = self.coerce(a, at, t)
    let y = self.coerce(b, bt, t)
    let d = self.fresh()
    self.emit(
      Cmp(
        dst=d,
        pred=comparison_pred(op, t.is_signed()),
        lhs=x,
        rhs=y,
        width=t.width(),
      ),
    )
    return (d, Int(32, true))
  }
  if op is (Shl | Shr) {
    let t = ta.promote()
    let x = self.coerce(a, at, t)
    let y = self.coerce(b, bt, Int(32, true))
    let iop = if op is Shl {
      @ir.BinOp::Shl
    } else if t.is_signed() {
      @ir.BinOp::AShr
    } else {
      @ir.BinOp::LShr
    }
    let d = self.fresh()
    self.emit(Bin(dst=d, op=iop, lhs=x, rhs=y, width=t.width()))
    return (d, t)
  }
  let t = common_type(ta, tb)
  let x = self.coerce(a, at, t)
  let y = self.coerce(b, bt, t)
  let iop = match op {
    Add => @ir.BinOp::Add
    Sub => @ir.BinOp::Sub
    Mul => @ir.BinOp::Mul
    Div => if t.is_signed() { @ir.BinOp::SDiv } else { @ir.BinOp::UDiv }
    Mod => if t.is_signed() { @ir.BinOp::SRem } else { @ir.BinOp::URem }
    BAnd => @ir.BinOp::And
    BOr => @ir.BinOp::Or
    _ => @ir.BinOp::Xor
  }
  let d = self.fresh()
  self.emit(Bin(dst=d, op=iop, lhs=x, rhs=y, width=t.width()))
  (d, t)
}

///|
/// `&&` and `||` short-circuit, so the right operand is only evaluated when
/// the left one does not already decide the result.
fn FnGen::logical(
  self : FnGen,
  op : BinOp,
  lhs : Expr,
  rhs : Expr,
) -> (Int32, CType) raise CompileError {
  let result = self.fresh()
  let l_rhs = self.label()
  let l_short = self.label()
  let l_end = self.label()
  let (a, at) = self.expr(lhs)
  let short_value : UInt64 = if op is LAnd { 0 } else { 1 }
  // For && jump to the shortcut when a == 0; for || when a != 0.
  let pred = if op is LAnd { @shadow.Pred::Eq } else { @shadow.Pred::Ne }
  let zero = self.iconst(0, at.width())
  let cmp_reg = self.fresh()
  self.emit(Cmp(dst=cmp_reg, pred~, lhs=a, rhs=zero, width=at.width()))
  self.emit(Branch(cond=cmp_reg, then_label=l_short, else_label=l_rhs))
  self.mark(l_rhs)
  let (b, bt) = self.expr(rhs)
  let bzero = self.iconst(0, bt.width())
  let truth = self.fresh()
  self.emit(
    Cmp(dst=truth, pred=@shadow.Pred::Ne, lhs=b, rhs=bzero, width=bt.width()),
  )
  self.emit(Mov(dst=result, src=truth))
  self.emit(Jump(label=l_end))
  self.mark(l_short)
  self.emit(Const(dst=result, value=short_value, width=32))
  self.mark(l_end)
  (result, Int(32, true))
}

///|
fn FnGen::ternary(
  self : FnGen,
  cond : Expr,
  yes : Expr,
  no : Expr,
) -> (Int32, CType) raise CompileError {
  let (c, _) = self.expr(cond)
  let join = self.fresh()
  let l_yes = self.label()
  let l_no = self.label()
  let l_end = self.label()
  self.emit(Branch(cond=c, then_label=l_yes, else_label=l_no))
  self.mark(l_yes)
  let (a, ta) = self.expr(yes)
  let a64 = self.coerce(a, ta, Int(64, ta.is_signed()))
  self.emit(Mov(dst=join, src=a64))
  self.emit(Jump(label=l_end))
  self.mark(l_no)
  let (b, tb) = self.expr(no)
  let b64 = self.coerce(b, tb, Int(64, tb.is_signed()))
  self.emit(Mov(dst=join, src=b64))
  self.emit(Jump(label=l_end))
  self.mark(l_end)
  let ty = common_type(ta, tb)
  (self.coerce(join, Int(64, ty.is_signed()), ty), ty)
}

///|
fn FnGen::call(
  self : FnGen,
  name : String,
  args : Array[Expr],
  loc : @base.Loc,
) -> (Int32, CType) raise CompileError {
  let sig = match self.env.signatures.get(name) {
    Some(s) => s
    None => raise compile_error("call to undeclared function '\{name}'", loc)
  }
  // The introspection intrinsics must see the register exactly as it is.
  let raw = name == "__msan_shadow" || name == "__msan_uninit"
  let regs : Array[Int32] = []
  for i in 0..<args.length() {
    let (v, vt) = self.expr(args[i])
    let target = if i < sig.params.length() {
      sig.params[i]
    } else if sig.variadic {
      vt.promote()
    } else {
      raise compile_error("too many arguments to '\{name}'", loc)
    }
    regs.push(if raw { v } else { self.coerce(v, vt, target) })
  }
  if !raw && args.length() < sig.params.length() {
    raise compile_error("too few arguments to '\{name}'", loc)
  }
  if sig.ret is Void {
    self.emit(Call(dst=None, callee=name, args=regs))
    (self.iconst(0, 32), Void)
  } else {
    let d = self.fresh()
    self.emit(Call(dst=Some(d), callee=name, args=regs))
    (d, sig.ret)
  }
}
