///|
fn Machine::set_reg(
  self : Machine,
  dst : Int32,
  val : @shadow.Val,
  origin : Int32,
) -> Unit {
  let frame = self.frames[self.frames.length() - 1]
  frame.regs[dst] = val
  frame.origins[dst] = origin
}

///|
fn Machine::reg(self : Machine, idx : Int32) -> @shadow.Val {
  self.frames[self.frames.length() - 1].regs[idx]
}

///|
fn Machine::reg_origin(self : Machine, idx : Int32) -> Int32 {
  self.frames[self.frames.length() - 1].origins[idx]
}

///|
/// Origin of a computed value: follow whichever operand carried the taint.
fn Machine::join_origin(self : Machine, a : Int32, b : Int32) -> Int32 {
  if self.reg(a).any_uninit() {
    self.reg_origin(a)
  } else {
    self.reg_origin(b)
  }
}

///|
fn Machine::flag(self : Machine, d : @report.Diagnostic) -> Unit {
  if self.sink.report(d) {
    self.aborted = true
  }
}

///|
/// A dereference is only meaningful when the pointer itself is initialized.
fn Machine::check_pointer(self : Machine, ptr : Int32) -> Bool {
  if self.reg(ptr).any_uninit() {
    self.flag(
      @report.Diagnostic::uninit(
        PointerDereference,
        self.capture_stack(),
        origin=self.reg_origin(ptr),
      ),
    )
    return false
  }
  true
}

///|
fn Machine::check_range(
  self : Machine,
  addr : @base.Addr,
  size : Int32,
  is_write : Bool,
) -> Bool {
  match self.space.check(addr, size) {
    Ok => true
    Violation(kind, meta, region) => {
      self.flag(
        @report.Diagnostic::memory(
          kind,
          addr,
          size,
          is_write,
          meta,
          region,
          self.capture_stack(),
        ),
      )
      false
    }
  }
}

///|
fn Machine::exec(self : Machine, op : @ir.Op) -> Unit {
  match op {
    Const(dst~, value~, width~) =>
      self.set_reg(dst, @shadow.Val::defined(value, width), @base.NO_ORIGIN)
    Mov(dst~, src~) => self.set_reg(dst, self.reg(src), self.reg_origin(src))
    AddrOf(dst~, slot~) => {
      let frame = self.frames[self.frames.length() - 1]
      self.set_reg(
        dst,
        @shadow.Val::defined(frame.slots[slot].to_uint64(), 64),
        @base.NO_ORIGIN,
      )
    }
    GlobalAddr(dst~, global~) =>
      self.set_reg(
        dst,
        @shadow.Val::defined(self.globals[global].to_uint64(), 64),
        @base.NO_ORIGIN,
      )
    Load(dst~, ptr~, nbytes~) => self.exec_load(dst, ptr, nbytes)
    Store(ptr~, src~, nbytes~) => self.exec_store(ptr, src, nbytes)
    Bin(dst~, op~, lhs~, rhs~, width~) => {
      let a = self.reg(lhs)
      let b = self.reg(rhs)
      if op is (UDiv | SDiv | URem | SRem) {
        if b.any_uninit() {
          self.flag(
            @report.Diagnostic::uninit(
              Divisor,
              self.capture_stack(),
              origin=self.reg_origin(rhs),
            ),
          )
        } else if b.bits == 0 {
          self.flag(
            @report.Diagnostic::memory(
              DivisionByZero,
              0,
              width / 8,
              false,
              None,
              Unmapped,
              self.capture_stack(),
            ),
          )
        }
      }
      let result = apply_bin(op, a, b, width)
      self.set_reg(dst, result, self.join_origin(lhs, rhs))
    }
    Un(dst~, op~, src~, width~) => {
      let a = self.reg(src)
      let result = match op {
        Neg => @shadow.Val::neg(a)
        Not => @shadow.Val::bit_not(a)
        LNot => @shadow.Val::logical_not(a)
      }
      self.set_reg(dst, result, self.reg_origin(src))
      ignore(width)
    }
    Cast(dst~, op~, src~, width~) => {
      let a = self.reg(src)
      let result = match op {
        Trunc => @shadow.Val::trunc(a, width)
        ZExt => @shadow.Val::zext(a, width)
        SExt => @shadow.Val::sext(a, width)
      }
      self.set_reg(dst, result, self.reg_origin(src))
    }
    Cmp(dst~, pred~, lhs~, rhs~, width~) => {
      let result = @shadow.Val::cmp(pred, self.reg(lhs), self.reg(rhs))
      self.set_reg(dst, result, self.join_origin(lhs, rhs))
      ignore(width)
    }
    Select(dst~, cond~, if_true~, if_false~, width~) => {
      let result = @shadow.Val::select(
        self.reg(cond),
        self.reg(if_true),
        self.reg(if_false),
      )
      let origin = if self.reg(cond).any_uninit() {
        self.reg_origin(cond)
      } else if self.reg(cond).truthy() {
        self.reg_origin(if_true)
      } else {
        self.reg_origin(if_false)
      }
      self.set_reg(dst, result, origin)
      ignore(width)
    }
    Branch(cond~, then_label~, else_label~) => {
      let c = self.reg(cond)
      if c.any_uninit() {
        self.flag(
          @report.Diagnostic::uninit(
            Branch,
            self.capture_stack(),
            origin=self.reg_origin(cond),
          ),
        )
      }
      let target = if c.truthy() { then_label } else { else_label }
      self.jump(target)
    }
    Jump(label~) => self.jump(label)
    Label(id~) => ignore(id)
    Call(dst~, callee~, args~) => self.exec_call(dst, callee, args)
    Ret(value~) =>
      match value {
        Some(r) => {
          self.last_origin = self.reg_origin(r)
          self.do_return(Some(self.reg(r)))
        }
        None => {
          self.last_origin = @base.NO_ORIGIN
          self.do_return(None)
        }
      }
    Syscall(name~, args~) =>
      for a in args {
        if self.reg(a).any_uninit() {
          self.flag(
            @report.Diagnostic::uninit(
              SyscallArg,
              self.capture_stack(),
              origin=self.reg_origin(a),
              note="argument of '\{name}'",
            ),
          )
        }
      }
  }
}

///|
fn Machine::jump(self : Machine, label : Int32) -> Unit {
  let frame = self.frames[self.frames.length() - 1]
  match self.labels[frame.func.name].get(label) {
    Some(pc) => frame.pc = pc
    None => self.abort("undefined label \{label} in \{frame.func.name}")
  }
}

///|
fn Machine::exec_load(
  self : Machine,
  dst : Int32,
  ptr : Int32,
  nbytes : Int32,
) -> Unit {
  if !self.check_pointer(ptr) {
    self.set_reg(dst, @shadow.Val::uninit(nbytes * 8), @base.NO_ORIGIN)
    return
  }
  let addr = self.reg(ptr).bits.to_int()
  if !self.check_range(addr, nbytes, false) {
    self.set_reg(dst, @shadow.Val::uninit(nbytes * 8), @base.NO_ORIGIN)
    return
  }
  let origin = self.space.origin_at(addr)
  self.set_reg(dst, self.space.load(addr, nbytes), origin)
}

///|
fn Machine::exec_store(
  self : Machine,
  ptr : Int32,
  src : Int32,
  nbytes : Int32,
) -> Unit {
  if !self.check_pointer(ptr) {
    return
  }
  let addr = self.reg(ptr).bits.to_int()
  if !self.check_range(addr, nbytes, true) {
    return
  }
  let val = self.reg(src)
  self.space.store(addr, val)
  if val.any_uninit() {
    // Record the store so a later report can walk back to the source.
    let origin = self.space.new_origin(
      UninitStore,
      self.capture_stack(),
      prev=self.reg_origin(src),
    )
    self.space.set_origin(addr, nbytes, origin)
  } else {
    self.space.set_origin(addr, nbytes, @base.NO_ORIGIN)
  }
}

///|
fn apply_bin(
  op : @ir.BinOp,
  a : @shadow.Val,
  b : @shadow.Val,
  width : Int32,
) -> @shadow.Val {
  ignore(width)
  match op {
    Add => @shadow.Val::add(a, b)
    Sub => @shadow.Val::sub(a, b)
    Mul => @shadow.Val::mul(a, b)
    UDiv => @shadow.Val::udiv(a, b)
    SDiv => @shadow.Val::sdiv(a, b)
    URem => @shadow.Val::urem(a, b)
    SRem => @shadow.Val::srem(a, b)
    And => @shadow.Val::bit_and(a, b)
    Or => @shadow.Val::bit_or(a, b)
    Xor => @shadow.Val::bit_xor(a, b)
    Shl => @shadow.Val::shl(a, b)
    LShr => @shadow.Val::lshr(a, b)
    AShr => @shadow.Val::ashr(a, b)
  }
}
