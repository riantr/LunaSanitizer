///|
/// Names the machine implements itself, i.e. the libc interceptors.
pub fn is_builtin(name : String) -> Bool {
  match name {
    "malloc"
    | "calloc"
    | "realloc"
    | "free"
    | "memcpy"
    | "memmove"
    | "memset"
    | "memcmp"
    | "strlen"
    | "printf"
    | "puts"
    | "putchar"
    | "print_int"
    | "print_str"
    | "exit"
    | "abort"
    | "__msan_shadow"
    | "__msan_uninit" => true
    _ => false
  }
}

///|
/// Pointers handed back to the program are always fully initialized.
fn ptr_result(v : UInt64) -> (@shadow.Val, Int32) {
  (@shadow.Val::defined(v, 64), @base.NO_ORIGIN)
}

///|
fn Machine::exec_call(
  self : Machine,
  dst : Int32?,
  callee : String,
  args : Array[Int32],
) -> Unit {
  let vals : Array[@shadow.Val] = args.map(a => self.reg(a))
  let origins : Array[Int32] = args.map(a => self.reg_origin(a))
  if is_builtin(callee) {
    let (result, origin) = self.call_builtin(callee, vals, origins)
    match dst {
      Some(d) => self.set_reg(d, result, origin)
      None => ()
    }
    return
  }
  match self.program.find_func(callee) {
    Some(f) => ignore(self.push_frame(f, vals, origins, dst))
    None => self.abort("call to undefined function '\{callee}'")
  }
}

///|
/// Flag an argument that must be initialized to be meaningful.
fn Machine::require_defined(
  self : Machine,
  vals : Array[@shadow.Val],
  origins : Array[Int32],
  i : Int32,
  name : String,
) -> Unit {
  if i < vals.length() && vals[i].any_uninit() {
    self.flag(
      @report.Diagnostic::uninit(
        SyscallArg,
        self.capture_stack(),
        origin=origins[i],
        note="argument \{i + 1} of '\{name}'",
      ),
    )
  }
}

///|
fn Machine::pointer_arg(
  self : Machine,
  vals : Array[@shadow.Val],
  origins : Array[Int32],
  i : Int32,
) -> @base.Addr? {
  if i >= vals.length() {
    return None
  }
  if vals[i].any_uninit() {
    self.flag(
      @report.Diagnostic::uninit(
        PointerDereference,
        self.capture_stack(),
        origin=origins[i],
      ),
    )
    return None
  }
  Some(vals[i].bits.to_int())
}

///|
fn arg_bits(vals : Array[@shadow.Val], i : Int32) -> UInt64 {
  match vals.get(i) {
    Some(v) => v.bits
    None => 0
  }
}

///|
fn Machine::call_builtin(
  self : Machine,
  name : String,
  vals : Array[@shadow.Val],
  origins : Array[Int32],
) -> (@shadow.Val, Int32) {
  let stack = self.capture_stack()
  match name {
    "malloc" => {
      self.require_defined(vals, origins, 0, name)
      ptr_result(
        self.space.malloc(arg_bits(vals, 0).to_int(), stack).to_uint64(),
      )
    }
    "calloc" => {
      self.require_defined(vals, origins, 0, name)
      self.require_defined(vals, origins, 1, name)
      ptr_result(
        self.space
        .calloc(arg_bits(vals, 0).to_int(), arg_bits(vals, 1).to_int(), stack)
        .to_uint64(),
      )
    }
    "realloc" => {
      self.require_defined(vals, origins, 1, name)
      let p = arg_bits(vals, 0).to_int()
      if p != 0 {
        self.report_bad_free(p, stack)
      }
      ptr_result(
        self.space.realloc(p, arg_bits(vals, 1).to_int(), stack).to_uint64(),
      )
    }
    "free" => {
      let p = arg_bits(vals, 0).to_int()
      if vals[0].any_uninit() {
        self.flag(
          @report.Diagnostic::uninit(
            SyscallArg,
            stack,
            origin=origins[0],
            note="pointer passed to 'free'",
          ),
        )
      } else if p != 0 {
        self.report_bad_free(p, stack)
        self.space.free(p, stack)
      }
      (@shadow.Val::zero(32), @base.NO_ORIGIN)
    }
    "memcpy" | "memmove" => {
      self.require_defined(vals, origins, 2, name)
      let n = arg_bits(vals, 2).to_int()
      match
        (self.pointer_arg(vals, origins, 0), self.pointer_arg(vals, origins, 1)) {
        (Some(d), Some(s)) =>
          if self.check_range(d, n, true) && self.check_range(s, n, false) {
            self.space.move_bytes(d, s, n)
          }
        _ => ()
      }
      ptr_result(arg_bits(vals, 0))
    }
    "memset" => {
      self.require_defined(vals, origins, 2, name)
      let n = arg_bits(vals, 2).to_int()
      match self.pointer_arg(vals, origins, 0) {
        Some(d) =>
          if self.check_range(d, n, true) {
            let byte = (arg_bits(vals, 1) & 0xFF).to_byte()
            if vals[1].any_uninit() {
              // An indeterminate fill value leaves the bytes indeterminate.
              for i in 0..<n {
                self.space.store(
                  d + i,
                  @shadow.Val::raw(byte.to_uint64(), 0xFF, 8),
                )
              }
            } else {
              self.space.set_bytes(d, byte, n)
            }
          }
        None => ()
      }
      ptr_result(arg_bits(vals, 0))
    }
    "memcmp" => {
      self.require_defined(vals, origins, 2, name)
      let n = arg_bits(vals, 2).to_int()
      match
        (self.pointer_arg(vals, origins, 0), self.pointer_arg(vals, origins, 1)) {
        (Some(a), Some(b)) =>
          if self.check_range(a, n, false) && self.check_range(b, n, false) {
            let r = self.space.compare_bytes(a, b, n)
            (r, @base.NO_ORIGIN)
          } else {
            (@shadow.Val::zero(32), @base.NO_ORIGIN)
          }
        _ => (@shadow.Val::zero(32), @base.NO_ORIGIN)
      }
    }
    "strlen" =>
      match self.pointer_arg(vals, origins, 0) {
        Some(a) => (self.bounded_strlen(a), @base.NO_ORIGIN)
        None => (@shadow.Val::zero(64), @base.NO_ORIGIN)
      }
    "printf" => (self.do_printf(vals, origins), @base.NO_ORIGIN)
    "puts" => {
      match self.pointer_arg(vals, origins, 0) {
        Some(a) => {
          let text = self.read_c_string(a)
          self.emit(text + "\n")
        }
        None => ()
      }
      (@shadow.Val::zero(32), @base.NO_ORIGIN)
    }
    "putchar" => {
      self.require_defined(vals, origins, 0, name)
      let c = (arg_bits(vals, 0) & 0xFF).to_int()
      self.emit(c.to_byte().to_char().to_string())
      (@shadow.Val::defined(arg_bits(vals, 0), 32), @base.NO_ORIGIN)
    }
    "print_int" => {
      self.require_defined(vals, origins, 0, name)
      self.emit(vals[0].signed_bits().to_string())
      (@shadow.Val::zero(32), @base.NO_ORIGIN)
    }
    "print_str" => {
      match self.pointer_arg(vals, origins, 0) {
        Some(a) => self.emit(self.read_c_string(a))
        None => ()
      }
      (@shadow.Val::zero(32), @base.NO_ORIGIN)
    }
    "__msan_shadow" =>
      // Sanitizer introspection: expose the shadow as an initialized value.
      (@shadow.Val::defined(vals[0].shadow, 64), @base.NO_ORIGIN)
    "__msan_uninit" =>
      (
        @shadow.Val::defined(if vals[0].any_uninit() { 1 } else { 0 }, 32),
        @base.NO_ORIGIN,
      )
    "exit" => {
      self.require_defined(vals, origins, 0, name)
      self.exit_value = @shadow.Val::defined(arg_bits(vals, 0), 32)
      self.aborted = true
      (@shadow.Val::zero(32), @base.NO_ORIGIN)
    }
    "abort" => {
      self.abort("program called abort()")
      (@shadow.Val::zero(32), @base.NO_ORIGIN)
    }
    _ => (@shadow.Val::zero(32), @base.NO_ORIGIN)
  }
}

///|
fn Machine::report_bad_free(
  self : Machine,
  ptr : @base.Addr,
  stack : Array[@base.Frame],
) -> Unit {
  match self.space.validate_free(ptr) {
    Ok(_) => ()
    DoubleFree(meta) =>
      self.flag(
        @report.Diagnostic::memory(
          DoubleFree,
          ptr,
          0,
          true,
          Some(meta),
          @base.region_of(ptr),
          stack,
        ),
      )
    NotMalloced(region) =>
      self.flag(
        @report.Diagnostic::memory(
          InvalidFree,
          ptr,
          0,
          true,
          self.space.find(ptr),
          region,
          stack,
        ),
      )
  }
}

///|
/// Read a NUL-terminated string, stopping at the end of the enclosing object.
fn Machine::read_c_string(self : Machine, addr : @base.Addr) -> String {
  let sb = StringBuilder()
  let mut n = 0
  while addr + n < @base.SPACE_SIZE && n < 4096 {
    if !self.check_range(addr + n, 1, false) {
      break
    }
    let b = self.space.data_byte(addr + n)
    if b == 0 {
      break
    }
    sb.write_char(b.to_char())
    n += 1
  }
  sb.to_string()
}

///|
fn Machine::bounded_strlen(self : Machine, addr : @base.Addr) -> @shadow.Val {
  let mut n = 0
  let mut tainted = false
  while addr + n < @base.SPACE_SIZE {
    if !self.check_range(addr + n, 1, false) {
      return @shadow.Val::uninit(64)
    }
    if self.space.shadow_byte(addr + n) != 0 {
      tainted = true
    }
    if self.space.data_byte(addr + n) == 0 {
      return @shadow.Val::raw(
        n.to_uint64(),
        if tainted {
          0xFFFFFFFFFFFFFFFF
        } else {
          0
        },
        64,
      )
    }
    n += 1
  }
  @shadow.Val::uninit(64)
}
