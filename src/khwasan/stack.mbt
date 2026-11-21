///|
/// Push a logical frame onto the runtime's frame stack.
///
/// MoonBit has no unwinder, so the sanitizer keeps its own frame stack. Code
/// that wants a useful allocation context pushes a frame around the work it
/// does; the frames then show up in every report the allocator produces.
pub fn Runtime::push_frame(
  self : Runtime,
  file : String,
  line : Int32,
  function : String,
  column~ : Int32 = 0,
  origin~ : String = "",
) -> Unit {
  let pc = 0x100000000L + self.symbols.length().to_int64() * 16L
  let frame : Frame = { pc, function, file, line, column, origin, }
  self.symbols.set(pc, frame)
  self.frames.push(frame)
}

///|
/// Pop the innermost logical frame.
pub fn Runtime::pop_frame(self : Runtime) -> Unit {
  if self.frames.length() > 0 {
    ignore(self.frames.pop())
  }
}

///|
/// Run `body` with a logical frame pushed, and pop it afterwards even when
/// the body raises.
pub fn[T] Runtime::with_frame(
  self : Runtime,
  file : String,
  line : Int32,
  function : String,
  body : () -> T,
) -> T {
  self.push_frame(file, line, function)
  let result = body()
  self.pop_frame()
  result
}

///|
/// Capture the current logical frame stack, innermost frame first.
///
/// The result is truncated to `malloc_context_size` frames so that an
/// allocation context stays readable.
pub fn Runtime::capture_stack(self : Runtime) -> StackTrace {
  let limit = self.options.malloc_context_size
  let out : StackTrace = []
  let mut i = self.frames.length() - 1
  while i >= 0 {
    if limit > 0 && out.length() >= limit {
      break
    }
    out.push(self.frames[i])
    i = i - 1
  }
  out
}

///|
/// Capture the frame stack without truncating it.
pub fn Runtime::capture_fatal_stack(self : Runtime) -> StackTrace {
  let out : StackTrace = []
  let mut i = self.frames.length() - 1
  while i >= 0 {
    out.push(self.frames[i])
    i = i - 1
  }
  out
}

///|
/// Register a symbol so that a raw program counter can be symbolized.
pub fn Runtime::add_symbol(
  self : Runtime,
  pc : Int64,
  function : String,
  file : String,
  line : Int32,
  column~ : Int32 = 0,
  origin~ : String = "",
) -> Unit {
  self.symbols.set(pc, { pc, function, file, line, column, origin, })
}

///|
/// Symbolize a raw program counter, when a symbol is known for it.
pub fn Runtime::symbolize(self : Runtime, pc : Int64) -> Frame? {
  self.symbols.get(pc)
}

///|
/// Number of logical frames currently on the stack.
pub fn Runtime::frame_depth(self : Runtime) -> Int32 {
  self.frames.length().to_int()
}
