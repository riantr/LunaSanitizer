///|
/// One activation record: a register file of (value, shadow) pairs, the origin
/// id behind each register, and the stack objects belonging to the frame.
struct CallFrame {
  func : @ir.Func
  regs : Array[@shadow.Val]
  origins : Array[Int32]
  slots : Array[@base.Addr]
  mut pc : Int32
  mut cur_loc : @base.Loc
  ret_dst : Int32?
}

///|
/// The instrumented machine. Every instruction propagates shadow, and the
/// points where an uninitialized value becomes observable are checked.
pub struct Machine {
  space : @memory.Space
  sink : @report.Sink
  program : @ir.Program
  labels : Map[String, Map[Int32, Int32]]
  globals : Array[@base.Addr]
  frames : Array[CallFrame]
  output : Array[String]
  mut steps : Int32
  mut aborted : Bool
  mut exit_value : @shadow.Val
  mut abort_reason : String
  mut last_origin : Int32
}

///|
pub fn Machine::new(
  program : @ir.Program,
  options~ : @base.Options = @base.Options::default(),
) -> Machine {
  let space = @memory.Space::new(options~)
  let labels : Map[String, Map[Int32, Int32]] = Map([])
  for f in program.funcs {
    labels[f.name] = f.label_map()
  }
  let m : Machine = {
    space,
    sink: @report.Sink::new(options~),
    program,
    labels,
    globals: [],
    frames: [],
    output: [],
    steps: 0,
    aborted: false,
    exit_value: @shadow.Val::zero(32),
    abort_reason: "",
    last_origin: @base.NO_ORIGIN,
  }
  let startup : Array[@base.Frame] = [
    { func: "<startup>", loc: @base.Loc::unknown(), },
  ]
  for g in program.globals {
    let addr = space.global_slot(g.size, g.name, startup)
    match g.init {
      Some(bytes) => space.write_bytes(addr, bytes)
      None => ()
    }
    m.globals.push(addr)
  }
  m
}

///|
pub fn Machine::space(self : Machine) -> @memory.Space {
  self.space
}

///|
pub fn Machine::sink(self : Machine) -> @report.Sink {
  self.sink
}

///|
pub fn Machine::steps(self : Machine) -> Int32 {
  self.steps
}

///|
pub fn Machine::output(self : Machine) -> String {
  self.output.join("")
}

///|
pub fn Machine::exit_value(self : Machine) -> @shadow.Val {
  self.exit_value
}

///|
pub fn Machine::abort_reason(self : Machine) -> String {
  self.abort_reason
}

///|
fn Machine::emit(self : Machine, text : String) -> Unit {
  self.output.push(text)
}

///|
/// Innermost frame first, which is the order sanitizer reports use.
pub fn Machine::capture_stack(self : Machine) -> Array[@base.Frame] {
  let out : Array[@base.Frame] = []
  let mut i = self.frames.length() - 1
  while i >= 0 {
    let f = self.frames[i]
    out.push({ func: f.func.name, loc: f.cur_loc, })
    i -= 1
  }
  out
}

///|
fn Machine::push_frame(
  self : Machine,
  func : @ir.Func,
  args : Array[@shadow.Val],
  arg_origins : Array[Int32],
  ret_dst : Int32?,
) -> Bool {
  if self.frames.length() >= self.space.options().max_call_depth {
    self.abort("call stack depth limit exceeded")
    return false
  }
  let regs : Array[@shadow.Val] = Array::make(func.nregs, @shadow.Val::zero(64))
  let origins : Array[Int32] = Array::make(func.nregs, @base.NO_ORIGIN)
  for i in 0..<func.params.length() {
    if i < args.length() {
      regs[func.params[i]] = args[i]
      origins[func.params[i]] = arg_origins[i]
    }
  }
  let frame : CallFrame = {
    func,
    regs,
    origins,
    slots: [],
    pc: 0,
    cur_loc: func.loc,
    ret_dst,
  }
  self.frames.push(frame)
  // Captured after the push so the allocation origin blames this frame's own
  // declaration, not the caller that happened to be on top.
  let stack = self.capture_stack()
  for s in func.slots {
    stack[0] = { func: func.name, loc: s.loc, }
    let addr = self.space.stack_slot(s.size, s.name, stack)
    if addr == 0 {
      ignore(self.frames.pop())
      self.abort("stack space exhausted")
      return false
    }
    frame.slots.push(addr)
  }
  true
}

///|
fn Machine::abort(self : Machine, reason : String) -> Unit {
  self.aborted = true
  self.abort_reason = reason
}

///|
/// Run the entry function to completion. Returns the program's exit status.
pub fn Machine::run(self : Machine) -> Int32 {
  match self.program.find_func(self.program.entry) {
    None => {
      self.abort("entry function '\{self.program.entry}' not found")
      return 1
    }
    Some(entry) => if !self.push_frame(entry, [], [], None) { return 1 }
  }
  self.loop_until_done()
  if self.aborted {
    1
  } else {
    @report.exit_code(self.sink, self.space)
  }
}

///|
fn Machine::loop_until_done(self : Machine) -> Unit {
  let limit = self.space.options().step_limit
  while !self.aborted && self.frames.length() > 0 {
    self.steps += 1
    if self.steps > limit {
      self.abort("instruction limit exceeded")
      return
    }
    let frame = self.frames[self.frames.length() - 1]
    if frame.pc >= frame.func.body.length() {
      self.do_return(None)
      continue
    }
    let instr = frame.func.body[frame.pc]
    frame.pc += 1
    frame.cur_loc = instr.loc
    self.exec(instr.op)
  }
}

///|
fn Machine::do_return(self : Machine, value : @shadow.Val?) -> Unit {
  let frame = match self.frames.pop() {
    Some(f) => f
    None => return
  }
  for i in 0..<frame.slots.length() {
    self.space.release_stack(frame.slots[frame.slots.length() - 1 - i])
  }
  let result = value.unwrap_or(@shadow.Val::zero(32))
  if self.frames.length() == 0 {
    // Returning an uninitialized value from main is observable behaviour.
    if result.any_uninit() {
      let d = @report.Diagnostic::uninit(
        ReturnValue,
        [{ func: frame.func.name, loc: frame.cur_loc, }],
        origin=self.last_origin,
      )
      ignore(self.sink.report(d))
    }
    self.exit_value = result
    return
  }
  let caller = self.frames[self.frames.length() - 1]
  match frame.ret_dst {
    Some(dst) => {
      caller.regs[dst] = result
      caller.origins[dst] = self.last_origin
    }
    None => ()
  }
}
