///|
/// Platform thread id of the caller, or 0 for the portable main thread.
fn platform_tid() -> Int32 {
  if @nativemem.available() {
    @nativemem.tid().to_int()
  } else {
    0
  }
}

///|
/// Register the calling thread if it is not known yet.
pub fn Runtime::register_current_thread(self : Runtime) -> ThreadInfo {
  let tid = platform_tid()
  match self.threads.get(tid) {
    Some(info) => {
      info.alive = true
      info
    }
    None => {
      let unique = self.next_unique_thread_id
      self.next_unique_thread_id = unique + 1L
      let info : ThreadInfo = {
        id: tid,
        name: if tid == 0 {
          "main"
        } else {
          "T\{tid}"
        },
        stack_lo: if @nativemem.available() {
          @nativemem.stack_lo()
        } else {
          0L
        },
        stack_hi: if @nativemem.available() {
          @nativemem.stack_hi()
        } else {
          0L
        },
        creation_stack: self.capture_stack(),
        alive: true,
        unique_id: unique,
      }
      self.threads.set(tid, info)
      info
    }
  }
}

///|
/// Register an explicit thread, as `__sanitizer_start_ignore_free` style hooks
/// and thread interceptors do.
pub fn Runtime::register_thread(
  self : Runtime,
  tid : Int32,
  name : String,
  stack_lo : Int64,
  stack_hi : Int64,
) -> ThreadInfo {
  let unique = self.next_unique_thread_id
  self.next_unique_thread_id = unique + 1L
  let info : ThreadInfo = {
    id: tid,
    name,
    stack_lo,
    stack_hi,
    creation_stack: self.capture_stack(),
    alive: true,
    unique_id: unique,
  }
  self.threads.set(tid, info)
  info
}

///|
/// Mark a thread as finished. Its stacks stop being leak-check roots.
pub fn Runtime::unregister_thread(self : Runtime, tid : Int32) -> Unit {
  match self.threads.get(tid) {
    Some(info) => info.alive = false
    None => ()
  }
  // Flush the thread's quarantine into the global one first; dropping the cache
  // outright would strand its chunks (and their native memory) forever.
  self.drain_thread_quarantine(tid)
  self.thread_quarantine.remove(tid)
  self.thread_quarantine_bytes.remove(tid)
  self.fake_stacks.remove(tid)
}

///|
/// The calling thread's registry entry, registering it on first use.
pub fn Runtime::current_thread(self : Runtime) -> ThreadInfo {
  self.register_current_thread()
}

///|
/// The calling thread's id.
pub fn Runtime::current_tid(self : Runtime) -> Int32 {
  platform_tid()
}

///|
/// Number of live threads.
pub fn Runtime::live_thread_count(self : Runtime) -> Int32 {
  let mut n = 0
  for (_, info) in self.threads {
    if info.alive {
      n = n + 1
    }
  }
  n
}

///|
/// Rename a thread, as `pthread_setname_np` interception does.
pub fn Runtime::set_thread_name(
  self : Runtime,
  tid : Int32,
  name : String,
) -> Unit {
  match self.threads.get(tid) {
    Some(info) => info.name = name
    None => ()
  }
}

///|
/// Push a logical frame onto the portable unwind stack.
///
/// MoonBit has no compiler-inserted instrumentation and no portable unwinder, so
/// instrumented code records its frames explicitly. On the native backend the
/// real stack pointer is still captured for the report header.
pub fn Runtime::push_frame(
  self : Runtime,
  file : String,
  line : Int32,
  function : String,
  column~ : Int32 = 0,
  module~ : String = "",
) -> Unit {
  let frame : Frame = {
    pc: self.next_pc(),
    function,
    file,
    line,
    column,
    module,
  }
  self.symbols.set(frame.pc, frame)
  self.frames.push(frame)
}

///|
/// Pop the innermost logical frame.
pub fn Runtime::pop_frame(self : Runtime) -> Unit {
  if self.frames.length() > 0 {
    let _ = self.frames.pop()
    ()
  }
}

///|
/// Synthetic program counter for a logical frame.
fn Runtime::next_pc(self : Runtime) -> Int64 {
  0x100000000L + (self.symbols.length() + 1).to_int64() * 16L
}

///|
/// Run `body` with a logical frame pushed, popping it even when `body` raises.
pub fn[T] Runtime::with_frame(
  self : Runtime,
  file : String,
  line : Int32,
  function : String,
  body : () -> T raise,
) -> T raise {
  self.push_frame(file, line, function)
  let result = body() catch {
    e => {
      self.pop_frame()
      raise e
    }
  }
  self.pop_frame()
  result
}

///|
/// Capture the current logical stack, innermost first, truncated to
/// `malloc_context_size` frames.
pub fn Runtime::capture_stack(self : Runtime) -> StackTrace {
  let limit = self.options.malloc_context_size
  let out : StackTrace = []
  let mut i = self.frames.length() - 1
  while i >= 0 && out.length() < limit {
    out.push(self.frames[i])
    i = i - 1
  }
  out
}

///|
/// Capture a fatal-error stack, which upstream captures more deeply than a
/// malloc stack.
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
/// Current stack pointer, real on native and simulated otherwise.
pub fn Runtime::current_sp(self : Runtime) -> Int64 {
  if @nativemem.available() {
    return @nativemem.sp()
  }
  match self.threads.get(platform_tid()) {
    Some(info) =>
      if info.stack_lo != 0L {
        info.stack_lo
      } else {
        0x7fff00000000L
      }
    None => 0x7fff00000000L
  }
}

///|
/// Current base pointer, real on native and simulated otherwise.
pub fn Runtime::current_bp(self : Runtime) -> Int64 {
  if @nativemem.available() {
    @nativemem.fp()
  } else {
    self.current_sp() + 64L
  }
}

///|
/// Look up a synthetic PC in the symbol table.
pub fn Runtime::symbolize(self : Runtime, pc : Int64) -> Frame? {
  self.symbols.get(pc)
}

///|
/// Register an external symbol for a real native address.
pub fn Runtime::add_symbol(
  self : Runtime,
  pc : Int64,
  function : String,
  file : String,
  line : Int32,
  module~ : String = "",
) -> Unit {
  self.symbols.set(pc, { pc, function, file, line, column: 0, module, })
}

///|
/// Render a stack trace with the configured path prefix stripped.
pub fn Runtime::render_stack(self : Runtime, stack : StackTrace) -> String {
  let sb = StringBuilder()
  let mut i = 0
  for frame in stack {
    let prefix = self.options.strip_path_prefix
    let file = if prefix != "" && frame.file.has_prefix(prefix) {
      frame.file[prefix.length():].to_string()
    } else {
      frame.file
    }
    let shown : Frame = { ..frame, file, }
    sb.write_string(render_frame(shown, i))
    sb.write_string("\n")
    i = i + 1
  }
  sb.to_string()
}

///|
fn render_frame(frame : Frame, index : Int32) -> String {
  let loc = if frame.file == "" {
    ""
  } else if frame.line > 0 {
    " \{frame.file}:\{frame.line}:\{frame.column}"
  } else {
    " \{frame.file}"
  }
  let fn_name = if frame.function == "" { "<unknown>" } else { frame.function }
  let mod_part = if frame.module == "" { "" } else { " (\{frame.module})" }
  "    #\{index} 0x\{frame.pc.to_string(radix=16)} in \{fn_name}\{loc}\{mod_part}"
}
