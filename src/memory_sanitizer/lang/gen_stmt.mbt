///|
fn FnGen::stmt(self : FnGen, s : Stmt) -> Unit raise CompileError {
  self.loc = s.loc
  match s.node {
    Empty => ()
    ExprStmt(e) => ignore(self.expr(e))
    Decl(decls) =>
      for d in decls {
        self.decl(d)
      }
    Block(body) => {
      self.push_scope()
      for inner in body {
        self.stmt(inner)
      }
      self.pop_scope()
    }
    If(cond, yes, no) => {
      let (c, _) = self.expr(cond)
      let l_yes = self.label()
      let l_no = self.label()
      let l_end = self.label()
      self.emit(Branch(cond=c, then_label=l_yes, else_label=l_no))
      self.mark(l_yes)
      self.stmt(yes)
      self.emit(Jump(label=l_end))
      self.mark(l_no)
      match no {
        Some(alt) => self.stmt(alt)
        None => ()
      }
      self.emit(Jump(label=l_end))
      self.mark(l_end)
    }
    While(cond, body) => {
      let l_cond = self.label()
      let l_body = self.label()
      let l_end = self.label()
      self.emit(Jump(label=l_cond))
      self.mark(l_cond)
      let (c, _) = self.expr(cond)
      self.emit(Branch(cond=c, then_label=l_body, else_label=l_end))
      self.mark(l_body)
      self.breaks.push(l_end)
      self.continues.push(l_cond)
      self.stmt(body)
      ignore(self.breaks.pop())
      ignore(self.continues.pop())
      self.emit(Jump(label=l_cond))
      self.mark(l_end)
    }
    DoWhile(body, cond) => {
      let l_body = self.label()
      let l_cond = self.label()
      let l_end = self.label()
      self.mark(l_body)
      self.breaks.push(l_end)
      self.continues.push(l_cond)
      self.stmt(body)
      ignore(self.breaks.pop())
      ignore(self.continues.pop())
      self.mark(l_cond)
      let (c, _) = self.expr(cond)
      self.emit(Branch(cond=c, then_label=l_body, else_label=l_end))
      self.mark(l_end)
    }
    For(init, cond, step, body) => {
      self.push_scope()
      match init {
        Some(s0) => self.stmt(s0)
        None => ()
      }
      let l_cond = self.label()
      let l_body = self.label()
      let l_step = self.label()
      let l_end = self.label()
      self.emit(Jump(label=l_cond))
      self.mark(l_cond)
      match cond {
        Some(c) => {
          let (v, _) = self.expr(c)
          self.emit(Branch(cond=v, then_label=l_body, else_label=l_end))
        }
        None => self.emit(Jump(label=l_body))
      }
      self.mark(l_body)
      self.breaks.push(l_end)
      self.continues.push(l_step)
      self.stmt(body)
      ignore(self.breaks.pop())
      ignore(self.continues.pop())
      self.mark(l_step)
      match step {
        Some(e) => ignore(self.expr(e))
        None => ()
      }
      self.emit(Jump(label=l_cond))
      self.mark(l_end)
      self.pop_scope()
    }
    Return(value) =>
      match value {
        Some(e) => {
          let (v, vt) = self.expr(e)
          let converted = self.coerce(v, vt, self.ret)
          self.emit(Ret(value=Some(converted)))
        }
        None => self.emit(Ret(value=None))
      }
    Break =>
      match self.breaks.last() {
        Some(l) => self.emit(Jump(label=l))
        None => fail("'break' outside of a loop or switch", s.loc)
      }
    Continue =>
      match self.continues.last() {
        Some(l) => self.emit(Jump(label=l))
        None => fail("'continue' outside of a loop", s.loc)
      }
  }
}

///|
fn FnGen::decl(self : FnGen, d : Declarator) -> Unit raise CompileError {
  self.loc = d.loc
  let ty = deduce_array(d.ty, d.init)
  if ty is Void {
    fail("variable '\{d.name}' has void type", d.loc)
  }
  let slot = self.add_slot(d.name, ty.size())
  self.scopes[self.scopes.length() - 1][d.name] = { ty, slot, }
  let addr = self.fresh()
  self.emit(AddrOf(dst=addr, slot~))
  match d.init {
    None => ()
    Some(Single(e)) =>
      match e.node {
        Str(bytes) => {
          if ty.size() > bytes.length() {
            self.zero_fill(addr, ty.size())
          }
          let src_idx = self.env.add_string(bytes)
          let src = self.fresh()
          self.emit(GlobalAddr(dst=src, global=src_idx))
          let n = self.iconst(bytes.length().to_uint64(), 64)
          self.emit(Call(dst=None, callee="memcpy", args=[addr, src, n]))
        }
        _ => {
          let (v, vt) = self.expr(e)
          let stored = self.coerce(v, vt, ty)
          self.store(addr, stored, ty)
        }
      }
    Some(List(items)) => {
      self.zero_fill(addr, ty.size())
      let elem = ty.pointee()
      let esize = elem.size()
      for i in 0..<items.length() {
        if (i + 1) * esize > ty.size() {
          fail("too many initializers for '\{d.name}'", d.loc)
        }
        let offset = self.iconst((i * esize).to_uint64(), 64)
        let at = self.fresh()
        self.emit(
          Bin(dst=at, op=@ir.BinOp::Add, lhs=addr, rhs=offset, width=64),
        )
        match items[i].node {
          Str(bytes) => {
            let src_idx = self.env.add_string(bytes)
            let src = self.fresh()
            self.emit(GlobalAddr(dst=src, global=src_idx))
            let n = self.iconst(bytes.length().min(esize).to_uint64(), 64)
            self.emit(Call(dst=None, callee="memcpy", args=[at, src, n]))
          }
          _ => {
            let (v, vt) = self.expr(items[i])
            let stored = self.coerce(v, vt, elem)
            self.store(at, stored, elem)
          }
        }
      }
    }
  }
}
