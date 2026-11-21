///|
/// Per-thread bookkeeping.
#derive(Debug)
pub(all) struct ThreadInfo {
  id : Int32
  mut name : String
  mut stack_lo : Int64
  mut stack_hi : Int64
  creation_stack : StackTrace
  mut alive : Bool
  /// The identifier upstream prints as `T<unique_id>`.
  unique_id : Int64
  /// Source of the thread's random tags.
  mut tags : TagGenerator
  /// Number of tags handed out so far, used when `random_tags` is disabled.
  mut tag_counter : Int64
  /// Ring buffer of past allocations, as upstream's `heap_history_size`.
  mut history : Array[HeapRecord]
}

///|
/// A record of one heap allocation, kept per thread.
///
/// compiler-rt keeps a bounded ring buffer of these so that a report can name
/// the thread that freed an object and the thread that allocated it.
#derive(Debug)
pub(all) struct HeapRecord {
  /// The tagged pointer the caller received.
  tagged_addr : Int64
  /// Byte count the caller asked for.
  size : Int64
  /// The tag the chunk was allocated with.
  tag : Int32
  alloc_stack : StackTrace
  mut free_stack : StackTrace?
  alloc_tid : Int32
  mut free_tid : Int32
}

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
        tags: TagGenerator::new(unique * 2654435761L + 12345L),
        tag_counter: 0L,
        history: [],
      }
      self.threads.set(tid, info)
      if self.options.verbose_threads {
        self.output.push(
          "MemTagSanitizer: thread T\{info.unique_id} created (tid \{tid})",
        )
      }
      info
    }
  }
}

///|
/// Register an explicit thread, as `__mt_thread_enter` does.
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
    tags: TagGenerator::new(unique * 2654435761L + 12345L),
    tag_counter: 0L,
    history: [],
  }
  self.threads.set(tid, info)
  info
}

///|
/// Mark a thread as finished.
pub fn Runtime::unregister_thread(self : Runtime, tid : Int32) -> Unit {
  match self.threads.get(tid) {
    Some(info) => info.alive = false
    None => ()
  }
}

///|
/// The calling thread's registry entry, registering it on first use.
pub fn Runtime::current_thread(self : Runtime) -> ThreadInfo {
  self.register_current_thread()
}

///|
/// The calling thread's id.
pub fn Runtime::current_tid(self : Runtime) -> Int32 {
  self.register_current_thread().id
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
/// Rename a thread.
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
/// Build the tail magic of the runtime.
///
/// The hardware cannot detect a write that stays inside the last granule of an
/// object, because the whole granule carries one tag. The sanitizer therefore
/// fills the bytes between the end of an object and the end of its last
/// granule with a random pattern and verifies the pattern when the object is
/// freed, which turns a silent intra-granule overflow into an
/// `allocation-tail-overwritten` report.
///
/// Because the pattern is global, an object allocated on one thread and freed
/// on another still validates.
pub fn make_tail_magic(seed : Int64) -> FixedArray[Byte] {
  let magic : FixedArray[Byte] = FixedArray::make(15, b'\x00')
  let gen = TagGenerator::new(seed * 2654435761L + 999L)
  let mut i = 0
  while i < 15 {
    magic[i] = gen.next(8).to_byte()
    i = i + 1
  }
  magic
}

///|
/// Draw the next tag for the calling thread.
///
/// Upstream uses a per-thread random generator, or a simple counter when
/// `random_tags=0`. The tag is never zero, because a zero tag would match
/// untagged memory.
pub fn Runtime::next_tag(self : Runtime) -> Int32 {
  let info = self.register_current_thread()
  let bits = self.options.effective_tag_bits()
  if self.options.random_tags {
    info.tags.next(bits)
  } else {
    let tag = info.tags.next_counter(bits)
    info.tag_counter = info.tag_counter + 1L
    tag
  }
}

///|
/// Draw a tag for an allocation.
///
/// Two neighbouring allocations rarely carry the same tag, because a write
/// that runs from one object into the next is then caught by the tag check
/// instead of passing unnoticed.
pub fn Runtime::next_alloc_tag(self : Runtime) -> Int32 {
  let mut tag = self.next_tag()
  let mut attempts = 0
  while tag == self.last_alloc_tag && attempts < 16 {
    tag = self.next_tag()
    attempts = attempts + 1
  }
  self.last_alloc_tag = tag
  tag
}

///|
/// Push a logical frame onto the portable unwind stack.
///
/// MoonBit has no compiler-inserted instrumentation and no portable unwinder,
/// so instrumented code records its frames explicitly.
pub fn Runtime::push_frame(
  self : Runtime,
  file : String,
  line : Int32,
  function : String,
  column~ : Int32 = 0,
  module_name~ : String = "",
) -> Unit {
  let frame : Frame = {
    pc: self.next_pc(),
    function,
    file,
    line,
    column,
    module_name,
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
  errdefer self.pop_frame()
  let result = body()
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
  module_name~ : String = "",
) -> Unit {
  self.symbols.set(pc, { pc, function, file, line, column: 0, module_name, })
}

///|
/// Render a stack trace with the configured path prefix stripped.
pub fn Runtime::render_stack(self : Runtime, stack : StackTrace) -> String {
  let sb = StringBuilder()
  let mut i = 0
  for frame in stack {
    let prefix = self.options.strip_path_prefix
    let file = if prefix != "" && frame.file.has_prefix(prefix) {
      frame.file[prefix.length():].to_owned()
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
  let mod_part = if frame.module_name == "" {
    ""
  } else {
    " (\{frame.module_name})"
  }
  "    #\{index} 0x\{frame.pc.to_string(radix=16)} in \{fn_name}\{loc}\{mod_part}"
}
