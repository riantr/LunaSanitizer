///|
test "reading an uninitialized local and branching on it is reported" {
  let b = Builder::new("main")
  let x = b.slot("x", 4)
  let p = b.addr_of(x)
  let v = b.load(p, 4)
  let t = b.fresh_label()
  let e = b.fresh_label()
  b.branch(v, t, e)
  b.mark(t)
  b.ret(Some(b.iconst(1)))
  b.mark(e)
  b.ret(Some(b.iconst(0)))
  let m = @vm.Machine::new(program([b.func()]))
  assert_eq(m.run(), 1)
  assert_eq(m.sink().count(), 1)
  assert_eq(
    first_kind(m),
    Some(@base.ErrorKind::UseOfUninitializedValue(Branch)),
  )
  let d = m.sink().diagnostics()[0]
  assert_eq(d.stack.length(), 1)
  assert_eq(d.stack[0].func, "main")
  assert_eq(d.stack[0].loc.line, 3)
}

///|
test "an initialized local branches cleanly" {
  let b = Builder::new("main")
  let x = b.slot("x", 4)
  let p = b.addr_of(x)
  b.store(p, b.iconst(0), 4)
  let v = b.load(p, 4)
  let t = b.fresh_label()
  let e = b.fresh_label()
  b.branch(v, t, e)
  b.mark(t)
  b.ret(Some(b.iconst(1)))
  b.mark(e)
  b.ret(Some(b.iconst(0)))
  let m = @vm.Machine::new(program([b.func()]))
  assert_eq(m.run(), 0)
  assert_eq(m.sink().count(), 0)
  assert_eq(m.exit_value().bits, 0)
}

///|
test "malloc yields taint and calloc does not" {
  for (callee, expected) in [("malloc", 1), ("calloc", 0)] {
    let b = Builder::new("main")
    let n = b.iconst(8, width=64)
    let p = if callee == "malloc" {
      b.call("malloc", [n])
    } else {
      b.call("calloc", [b.iconst(1, width=64), n])
    }
    let v = b.load(p, 4)
    let u = b.call("__msan_uninit", [v])
    b.call_void("free", [p])
    b.ret(Some(u))
    let m = @vm.Machine::new(program([b.func()]))
    assert_eq(m.run(), 0)
    assert_eq(m.sink().count(), 0)
    assert_eq(m.exit_value().bits, expected.to_uint64())
  }
}

///|
test "the shadow intrinsic exposes bit-precise taint" {
  let b = Builder::new("main")
  let x = b.slot("x", 4)
  let p = b.addr_of(x)
  // Write one known byte into a four byte local.
  b.store(p, b.iconst(0x41, width=8), 1)
  let v = b.load(p, 4)
  let s = b.call("__msan_shadow", [v])
  b.ret(Some(s))
  let m = @vm.Machine::new(program([b.func()]))
  assert_eq(m.run(), 0)
  assert_eq(m.exit_value().bits, 0xFFFFFF00)
}

///|
test "heap overflow, use after free and double free are reported" {
  let b = Builder::new("main")
  let p = b.call("malloc", [b.iconst(16, width=64)])
  let past = b.bin(Add, p, b.iconst(16, width=64), width=64)
  ignore(b.load(past, 4))
  b.ret(Some(b.iconst(0)))
  let m = @vm.Machine::new(program([b.func()]))
  assert_eq(m.run(), 1)
  assert_eq(first_kind(m), Some(@base.ErrorKind::HeapBufferOverflow))

  let b2 = Builder::new("main")
  let q = b2.call("malloc", [b2.iconst(8, width=64)])
  b2.call_void("free", [q])
  ignore(b2.load(q, 4))
  b2.ret(Some(b2.iconst(0)))
  let m2 = @vm.Machine::new(program([b2.func()]))
  assert_eq(m2.run(), 1)
  assert_eq(first_kind(m2), Some(@base.ErrorKind::UseAfterFree))

  let b3 = Builder::new("main")
  let r = b3.call("malloc", [b3.iconst(8, width=64)])
  b3.call_void("free", [r])
  b3.call_void("free", [r])
  b3.ret(Some(b3.iconst(0)))
  let m3 = @vm.Machine::new(program([b3.func()]))
  assert_eq(m3.run(), 1)
  assert_eq(first_kind(m3), Some(@base.ErrorKind::DoubleFree))
}

///|
test "freeing a stack address is an invalid free" {
  let b = Builder::new("main")
  let x = b.slot("x", 4)
  let p = b.addr_of(x)
  b.call_void("free", [p])
  b.ret(Some(b.iconst(0)))
  let m = @vm.Machine::new(program([b.func()]))
  assert_eq(m.run(), 1)
  assert_eq(first_kind(m), Some(@base.ErrorKind::InvalidFree))
}

///|
test "a leaked block makes the exit status non-zero" {
  let b = Builder::new("main")
  ignore(b.call("malloc", [b.iconst(24, width=64)]))
  b.ret(Some(b.iconst(0)))
  let m = @vm.Machine::new(program([b.func()]))
  assert_eq(m.run(), 1)
  assert_eq(m.sink().count(), 0)
  assert_true(@report.render_all(m.sink(), m.space()).contains("LeakSanitizer"))
}

///|
test "origins chain from a branch back through a store to the allocation" {
  let b = Builder::new("main")
  let p = b.call("malloc", [b.iconst(8, width=64)])
  let v = b.load(p, 4)
  let y = b.slot("y", 4)
  let q = b.addr_of(y)
  b.store(q, v, 4)
  let w = b.load(q, 4)
  let t = b.fresh_label()
  let e = b.fresh_label()
  b.branch(w, t, e)
  b.mark(t)
  b.call_void("free", [p])
  b.ret(Some(b.iconst(1)))
  b.mark(e)
  b.call_void("free", [p])
  b.ret(Some(b.iconst(0)))
  let m = @vm.Machine::new(program([b.func()]))
  assert_eq(m.run(), 1)
  let d = m.sink().diagnostics()[0]
  let chain = m.space().origin_chain(d.origin)
  assert_eq(chain.length(), 2)
  assert_true(chain[0].kind is UninitStore)
  assert_true(chain[1].kind is HeapAllocation)
  let text = @report.render(d, m.space())
  assert_true(text.contains("Uninitialized value was stored to memory"))
  assert_true(
    text.contains("Uninitialized value was created by a heap allocation"),
  )
}

///|
test "taint crosses a call boundary in both directions" {
  let callee = Builder::new("check", nparams=1)
  let t = callee.fresh_label()
  let e = callee.fresh_label()
  callee.branch(0, t, e)
  callee.mark(t)
  callee.ret(Some(callee.iconst(1)))
  callee.mark(e)
  callee.ret(Some(callee.iconst(0)))

  let b = Builder::new("main")
  let x = b.slot("x", 4)
  let v = b.load(b.addr_of(x), 4)
  ignore(b.call("check", [v]))
  b.ret(Some(b.iconst(0)))
  let m = @vm.Machine::new(program([b.func(), callee.func()]))
  assert_eq(m.run(), 1)
  let d = m.sink().diagnostics()[0]
  assert_eq(d.stack.length(), 2)
  assert_eq(d.stack[0].func, "check")
  assert_eq(d.stack[1].func, "main")
}

///|
test "a tainted return value from main is reported" {
  let b = Builder::new("main")
  let x = b.slot("x", 4)
  let v = b.load(b.addr_of(x), 4)
  b.ret(Some(v))
  let m = @vm.Machine::new(program([b.func()]))
  assert_eq(m.run(), 1)
  assert_eq(
    first_kind(m),
    Some(@base.ErrorKind::UseOfUninitializedValue(ReturnValue)),
  )
}

///|
test "printf flags a tainted argument and still prints" {
  let b = Builder::new("main")
  let g = b.reg()
  b.emit(GlobalAddr(dst=g, global=0))
  let x = b.slot("x", 4)
  let v = b.load(b.addr_of(x), 4)
  ignore(b.call("printf", [g, v]))
  b.ret(Some(b.iconst(0)))
  let prog : @ir.Program = {
    funcs: [b.func()],
    globals: [{ name: "fmt", size: 8, init: Some(b"%d\n"), }],
    entry: "main",
  }
  let m = @vm.Machine::new(prog)
  assert_eq(m.run(), 1)
  assert_eq(
    first_kind(m),
    Some(@base.ErrorKind::UseOfUninitializedValue(SyscallArg)),
  )
  assert_eq(m.output(), "0\n")
}

///|
test "printf on initialized data is clean" {
  let b = Builder::new("main")
  let g = b.reg()
  b.emit(GlobalAddr(dst=g, global=0))
  let x = b.slot("x", 4)
  let p = b.addr_of(x)
  b.store(p, b.iconst(42), 4)
  ignore(b.call("printf", [g, b.load(p, 4)]))
  b.ret(Some(b.iconst(0)))
  let prog : @ir.Program = {
    funcs: [b.func()],
    globals: [{ name: "fmt", size: 8, init: Some(b"%d\n"), }],
    entry: "main",
  }
  let m = @vm.Machine::new(prog)
  assert_eq(m.run(), 0)
  assert_eq(m.output(), "42\n")
}

///|
test "bitwise and arithmetic propagation survive the instruction stream" {
  let b = Builder::new("main")
  let x = b.slot("x", 4)
  let v = b.load(b.addr_of(x), 4)
  // x & 0 is fully known even though x is not.
  let masked = b.bin(And, v, b.iconst(0))
  let a = b.call("__msan_uninit", [masked])
  // x + 1 stays tainted.
  let added = b.bin(Add, v, b.iconst(1))
  let c = b.call("__msan_uninit", [added])
  // 0 * x is known to be zero.
  let mulled = b.bin(Mul, v, b.iconst(0))
  let d = b.call("__msan_uninit", [mulled])
  let sum = b.bin(Add, a, b.bin(Add, c, d))
  b.ret(Some(sum))
  let m = @vm.Machine::new(program([b.func()]))
  assert_eq(m.run(), 0)
  assert_eq(m.sink().count(), 0)
  assert_eq(m.exit_value().bits, 1)
}

///|
test "a tainted divisor and a zero divisor are both reported" {
  let b = Builder::new("main")
  let x = b.slot("x", 4)
  let v = b.load(b.addr_of(x), 4)
  ignore(b.bin(UDiv, b.iconst(10), v))
  b.ret(Some(b.iconst(0)))
  let opts = @base.Options::default()
  opts.halt_on_error = false
  let m = @vm.Machine::new(program([b.func()]), options=opts)
  assert_eq(m.run(), 1)
  assert_eq(
    first_kind(m),
    Some(@base.ErrorKind::UseOfUninitializedValue(Divisor)),
  )

  let b2 = Builder::new("main")
  ignore(b2.bin(SDiv, b2.iconst(10), b2.iconst(0)))
  b2.ret(Some(b2.iconst(0)))
  let m2 = @vm.Machine::new(program([b2.func()]))
  assert_eq(m2.run(), 1)
  assert_eq(first_kind(m2), Some(@base.ErrorKind::DivisionByZero))
}

///|
test "a tainted pointer is reported before it is dereferenced" {
  let b = Builder::new("main")
  let x = b.slot("p", 8)
  let p = b.load(b.addr_of(x), 8)
  ignore(b.load(p, 4))
  b.ret(Some(b.iconst(0)))
  let m = @vm.Machine::new(program([b.func()]))
  assert_eq(m.run(), 1)
  assert_eq(
    first_kind(m),
    Some(@base.ErrorKind::UseOfUninitializedValue(PointerDereference)),
  )
}

///|
test "memcpy carries taint and memset clears it" {
  let b = Builder::new("main")
  let src = b.call("malloc", [b.iconst(8, width=64)])
  let dst = b.call("malloc", [b.iconst(8, width=64)])
  let n = b.iconst(8, width=64)
  ignore(b.call("memcpy", [dst, src, n]))
  let copied = b.call("__msan_uninit", [b.load(dst, 4)])
  ignore(b.call("memset", [dst, b.iconst(0), n]))
  let cleared = b.call("__msan_uninit", [b.load(dst, 4)])
  let sum = b.bin(Add, copied, cleared)
  b.call_void("free", [src])
  b.call_void("free", [dst])
  b.ret(Some(sum))
  let m = @vm.Machine::new(program([b.func()]))
  assert_eq(m.run(), 0)
  assert_eq(m.exit_value().bits, 1)
}

///|
test "memset with an indeterminate value leaves the bytes indeterminate" {
  let b = Builder::new("main")
  let x = b.slot("c", 4)
  let c = b.load(b.addr_of(x), 4)
  let dst = b.call("malloc", [b.iconst(8, width=64)])
  ignore(b.call("memset", [dst, c, b.iconst(8, width=64)]))
  let u = b.call("__msan_uninit", [b.load(dst, 4)])
  b.call_void("free", [dst])
  b.ret(Some(u))
  let opts = @base.Options::default()
  opts.halt_on_error = false
  let m = @vm.Machine::new(program([b.func()]), options=opts)
  assert_eq(m.run(), 0)
  assert_eq(m.exit_value().bits, 1)
}

///|
test "strlen reports taint and detects an unterminated string" {
  let b = Builder::new("main")
  let g = b.reg()
  b.emit(GlobalAddr(dst=g, global=0))
  let n = b.call("strlen", [g])
  let u = b.call("__msan_uninit", [n])
  b.ret(Some(u))
  let prog : @ir.Program = {
    funcs: [b.func()],
    globals: [{ name: "s", size: 4, init: Some(b"ab"), }],
    entry: "main",
  }
  let m = @vm.Machine::new(prog)
  assert_eq(m.run(), 0)
  assert_eq(m.exit_value().bits, 0)

  let b2 = Builder::new("main")
  let g2 = b2.reg()
  b2.emit(GlobalAddr(dst=g2, global=0))
  ignore(b2.call("strlen", [g2]))
  b2.ret(Some(b2.iconst(0)))
  let prog2 : @ir.Program = {
    funcs: [b2.func()],
    globals: [{ name: "s", size: 4, init: Some(b"abcd"), }],
    entry: "main",
  }
  let m2 = @vm.Machine::new(prog2)
  assert_eq(m2.run(), 1)
  assert_eq(first_kind(m2), Some(@base.ErrorKind::GlobalBufferOverflow))
}

///|
test "globals start zeroed and locals do not" {
  let b = Builder::new("main")
  let g = b.reg()
  b.emit(GlobalAddr(dst=g, global=0))
  let u = b.call("__msan_uninit", [b.load(g, 4)])
  b.ret(Some(u))
  let prog : @ir.Program = {
    funcs: [b.func()],
    globals: [{ name: "counter", size: 4, init: None, }],
    entry: "main",
  }
  let m = @vm.Machine::new(prog)
  assert_eq(m.run(), 0)
  assert_eq(m.exit_value().bits, 0)
}

///|
test "use after return is detected when a callee's slot is read later" {
  let callee = Builder::new("leak_addr")
  let x = callee.slot("x", 4)
  callee.ret(Some(callee.addr_of(x)))
  let b = Builder::new("main")
  let p = b.call("leak_addr", [])
  ignore(b.load(p, 4))
  b.ret(Some(b.iconst(0)))
  let m = @vm.Machine::new(program([b.func(), callee.func()]))
  assert_eq(m.run(), 1)
  assert_eq(first_kind(m), Some(@base.ErrorKind::StackUseAfterReturn))
}

///|
test "runaway recursion and infinite loops are cut off" {
  let rec = Builder::new("f")
  rec.call_void("f", [])
  rec.ret(None)
  let b = Builder::new("main")
  b.call_void("f", [])
  b.ret(Some(b.iconst(0)))
  let opts = @base.Options::default()
  opts.max_call_depth = 8
  let m = @vm.Machine::new(program([b.func(), rec.func()]), options=opts)
  assert_eq(m.run(), 1)
  assert_eq(m.abort_reason(), "call stack depth limit exceeded")

  let loop_b = Builder::new("main")
  let l = loop_b.fresh_label()
  loop_b.mark(l)
  loop_b.emit(Jump(label=l))
  let opts2 = @base.Options::default()
  opts2.step_limit = 100
  let m2 = @vm.Machine::new(program([loop_b.func()]), options=opts2)
  assert_eq(m2.run(), 1)
  assert_eq(m2.abort_reason(), "instruction limit exceeded")
}

///|
test "halt_on_error stops at the first report" {
  let b = Builder::new("main")
  let x = b.slot("x", 4)
  let v = b.load(b.addr_of(x), 4)
  let t = b.fresh_label()
  let e = b.fresh_label()
  let join = b.fresh_label()
  b.branch(v, t, e)
  b.mark(t)
  b.emit(Jump(label=join))
  b.mark(e)
  b.mark(join)
  // Both arms fall through here, so a non-halting run reports twice.
  let t2 = b.fresh_label()
  let e2 = b.fresh_label()
  b.branch(v, t2, e2)
  b.mark(t2)
  b.ret(Some(b.iconst(1)))
  b.mark(e2)
  b.ret(Some(b.iconst(0)))
  let m = @vm.Machine::new(program([b.func()]))
  assert_eq(m.run(), 1)
  assert_eq(m.sink().count(), 1)
  let steps_at_halt = m.steps()

  let opts = @base.Options::default()
  opts.halt_on_error = false
  let m2 = @vm.Machine::new(program([b.func()]), options=opts)
  assert_eq(m2.run(), 1)
  assert_eq(m2.sink().count(), 2)
  assert_true(m2.steps() > steps_at_halt)
}

///|
test "a clean program produces no output and exits zero" {
  let b = Builder::new("main")
  let p = b.call("calloc", [b.iconst(1, width=64), b.iconst(8, width=64)])
  b.store(p, b.iconst(7), 4)
  let v = b.load(p, 4)
  let t = b.fresh_label()
  let e = b.fresh_label()
  b.branch(v, t, e)
  b.mark(t)
  b.call_void("free", [p])
  b.ret(Some(b.iconst(0)))
  b.mark(e)
  b.call_void("free", [p])
  b.ret(Some(b.iconst(1)))
  let m = @vm.Machine::new(program([b.func()]))
  assert_eq(m.run(), 0)
  assert_eq(@report.render_all(m.sink(), m.space()), "")
  assert_eq(m.exit_value().bits, 0)
}
