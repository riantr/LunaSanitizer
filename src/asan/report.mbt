///|
/// Width of the separator line ASan prints around every report.
const REPORT_SEPARATOR : String = "================================================================="

///|
/// The shadow byte legend printed under every report.
pub fn shadow_legend() -> Array[String] {
  [
    "Shadow byte legend (one shadow byte represents 8 application bytes):", "  Addressable:           00",
    "  Partially addressable: 01 02 03 04 05 06 07 ", "  Heap left redzone:       fa",
    "  Freed heap region:       fd", "  Stack left redzone:      f1", "  Stack mid redzone:       f2",
    "  Stack right redzone:     f3", "  Stack after return:      f5", "  Stack use after scope:   f8",
    "  Global redzone:          f9", "  Global init order:       f6", "  Poisoned by user:        f7",
    "  Container overflow:      fc", "  Array cookie:            ac", "  Intra object redzone:    bb",
    "  ASan internal:           fe", "  Left alloca redzone:     ca", "  Right alloca redzone:    cb",
  ]
}

///|
/// Explain where an address lives, the way `__asan_describe_address` does.
pub fn Runtime::describe_address(self : Runtime, addr : Int64) -> String {
  if self.mem.mode() is Portable {
    // The fixed compiler-rt layout only classifies the simulated address
    // space; a real native heap may legitimately live inside those ranges.
    if is_shadow_gap(addr) {
      return "\{hex(addr)} is in the shadow gap (a poisoned, unmapped hole between low and high shadow)"
    }
    if !is_app_memory(addr) {
      return "\{hex(addr)} is a shadow address, not application memory"
    }
  }
  match self.find_chunk(addr) {
    Some(chunk) => return self.describe_heap_address(addr, chunk)
    None => ()
  }
  match self.find_stack_frame(addr) {
    Some(frame) => return self.describe_stack_address(addr, frame)
    None => ()
  }
  match self.find_global(addr) {
    Some(g) => return self.describe_global_address(addr, g)
    None => ()
  }
  let mapped = if self.mem.mode() is Native {
    @nativemem.available() && @nativemem.probe(addr)
  } else {
    self.mem.is_mapped(addr)
  }
  if !mapped {
    return "\{hex(addr)} is a wild pointer (the page is not mapped)"
  }
  "\{hex(addr)} is in an unattributed mapped region"
}

///|
fn Runtime::describe_heap_address(
  self : Runtime,
  addr : Int64,
  chunk : Chunk,
) -> String {
  let user_end = chunk.user_beg + chunk.user_size
  let region = "[\{hex(chunk.user_beg)},\{hex(user_end)})"
  let size = chunk.user_size
  let state = match chunk.state {
    Allocated => "allocated"
    Quarantined => "freed"
    Freed => "recycled"
  }
  if addr >= chunk.user_beg && addr < user_end {
    let off = addr - chunk.user_beg
    return "\{hex(addr)} is located \{off} bytes inside of \{size}-byte \{state} region \{region}"
  }
  if addr >= user_end {
    let off = addr - user_end
    return "\{hex(addr)} is located \{off} bytes after \{size}-byte \{state} region \{region}"
  }
  let off = chunk.user_beg - addr
  "\{hex(addr)} is located \{off} bytes before \{size}-byte \{state} region \{region}"
}

///|
fn Runtime::describe_stack_address(
  self : Runtime,
  addr : Int64,
  frame : StackFrameDesc,
) -> String {
  let offset = addr - frame.base
  let mut locals = ""
  for local in frame.locals {
    if addr >= local.beg && addr < local.beg + local.size {
      locals = " (variable '\{local.name}' at [\{hex(local.beg)},\{hex(local.beg + local.size)}))"
    }
  }
  let state = if frame.returned { "after return of" } else { "inside" }
  "\{hex(addr)} is located in stack of thread T\{frame.tid} at offset \{offset} \{state} frame '\{frame.function}' \{frame.file}:\{frame.line}\{locals}"
}

///|
fn Runtime::describe_global_address(
  self : Runtime,
  addr : Int64,
  g : GlobalDesc,
) -> String {
  let end = g.beg + g.size
  if addr >= g.beg && addr < end {
    return "\{hex(addr)} is \{addr - g.beg} bytes inside the global variable '\{g.name}' of size \{g.size} (\{g.module}) \{g.file}:\{g.line}"
  }
  if addr >= end {
    return "\{hex(addr)} is \{addr - end} bytes after the global variable '\{g.name}' of size \{g.size} (\{g.module}) \{g.file}:\{g.line}"
  }
  "\{hex(addr)} is \{g.beg - addr} bytes before the global variable '\{g.name}' of size \{g.size} (\{g.module}) \{g.file}:\{g.line}"
}

///|
/// Refine a raw shadow magic into the precise violation, using the registries
/// to distinguish e.g. a container overflow from a plain heap overflow.
fn Runtime::classify_access(
  self : Runtime,
  addr : Int64,
  shadow_value : Int32,
) -> BugKind {
  let base = bug_kind_of_shadow(shadow_value)
  match self.find_chunk(addr) {
    Some(chunk) => {
      if self.options.detect_container_overflow {
        match (chunk.container_beg, chunk.container_end) {
          (Some(_), Some(cend)) =>
            if addr >= cend && addr < chunk.user_beg + chunk.user_size {
              return ContainerOverflow
            }
          _ => ()
        }
      }
      if chunk.state != Allocated {
        return HeapUseAfterFree
      }
      // Position inside the chunk is exact even when the shadow byte is a
      // partial-granule count (1..7), which carries no poison magic.
      if shadow_value >= 0x80 &&
        base != HeapBufferOverflow &&
        base != HeapBufferUnderflow {
        return base
      }
      if addr < chunk.user_beg {
        return HeapBufferUnderflow
      }
      if addr >= chunk.user_beg + chunk.user_size {
        return HeapBufferOverflow
      }
      // A poisoned byte inside the live user region carries only a partial
      // granule count (no magic) when it was poisoned by the user.
      return if base == UnknownCrash { UseAfterPoison } else { base }
    }
    None => ()
  }
  match self.find_stack_frame(addr) {
    Some(frame) =>
      if frame.returned {
        return StackUseAfterReturn
      } else {
        for local in frame.locals {
          if !local.in_scope &&
            addr >= local.beg &&
            addr < local.beg + local.size {
            return StackUseAfterScope
          }
        }
        if shadow_value == STACK_LEFT_REDZONE_MAGIC {
          return StackBufferUnderflow
        }
        return StackBufferOverflow
      }
    None => ()
  }
  match self.find_global(addr) {
    Some(_) =>
      // An explicit magic (init-order, user poison, intra-object) is more
      // precise than assuming a plain global overflow.
      return if base != UnknownCrash { base } else { GlobalBufferOverflow }
    None => ()
  }
  base
}

///|
/// Build the structured report for a violation without emitting it.
pub fn Runtime::build_report(
  self : Runtime,
  kind : BugKind,
  addr : Int64,
  access_size : Int32,
  access : AccessKind,
  extra~ : Array[String] = [],
) -> ErrorReport {
  let thread = self.current_thread()
  let stack = self.capture_fatal_stack()
  let chunk = self.find_chunk(addr)
  let alloc_stack = match chunk {
    Some(c) => Some(c.alloc_stack)
    None => None
  }
  let free_stack = match chunk {
    Some(c) => c.free_stack
    None => None
  }
  let shadow_lines = if self.options.print_legend {
    let rows = self.shadow.dump_lines(addr)
    let all : Array[String] = ["Shadow bytes around the buggy address:"]
    for row in rows {
      all.push(row)
    }
    for line in shadow_legend() {
      all.push(line)
    }
    all
  } else {
    self.shadow.dump_lines(addr)
  }
  let pc = match stack.get(0) {
    Some(frame) => frame.pc
    None => 0L
  }
  let report : ErrorReport = {
    kind,
    addr,
    access_size,
    access,
    pc,
    bp: self.current_bp(),
    sp: self.current_sp(),
    tid: thread.id,
    thread_name: thread.name,
    stack,
    alloc_stack,
    free_stack,
    address_description: self.describe_address(addr),
    shadow_lines,
    extra,
    text: "",
  }
  { ..report, text: self.render_report(report), }
}

///|
/// Render a report in compiler-rt's layout.
pub fn Runtime::render_report(self : Runtime, report : ErrorReport) -> String {
  let sb = StringBuilder()
  sb.write_string(REPORT_SEPARATOR)
  sb.write_string("\n")
  let pid = process_id()
  sb.write_string(
    "==\{pid}==ERROR: AddressSanitizer: \{report.kind.name()} on address \{hex(report.addr)} at pc \{hex(report.pc)} bp \{hex(report.bp)} sp \{hex(report.sp)}\n",
  )
  if report.access_size > 0 {
    let verb = match report.access {
      Read => "READ"
      Write => "WRITE"
      Unknown => "ACCESS"
    }
    sb.write_string(
      "\{verb} of size \{report.access_size} at \{hex(report.addr)} thread T\{report.tid}\n",
    )
  }
  if report.stack.length() > 0 {
    sb.write_string(self.render_stack(report.stack))
  }
  sb.write_string("\n")
  sb.write_string(report.address_description)
  sb.write_string("\n")
  for line in report.extra {
    sb.write_string(line)
    sb.write_string("\n")
  }
  match report.alloc_stack {
    Some(stack) =>
      if stack.length() > 0 {
        sb.write_string("\nallocated by thread T\{report.tid} here:\n")
        sb.write_string(self.render_stack(stack))
      }
    None => ()
  }
  match report.free_stack {
    Some(stack) =>
      if stack.length() > 0 {
        sb.write_string("\nfreed by thread T\{report.tid} here:\n")
        sb.write_string(self.render_stack(stack))
      }
    None => ()
  }
  if report.shadow_lines.length() > 0 {
    sb.write_string("\n")
    for line in report.shadow_lines {
      sb.write_string(line)
      sb.write_string("\n")
    }
  }
  if self.options.print_summary {
    let location = match report.stack.get(0) {
      Some(frame) =>
        if frame.function == "" {
          hex(frame.pc)
        } else {
          frame.function
        }
      None => hex(report.addr)
    }
    sb.write_string(
      "SUMMARY: AddressSanitizer: \{report.kind.name()} \{location}\n",
    )
  }
  sb.write_string(REPORT_SEPARATOR)
  sb.to_string()
}

///|
/// Process identifier shown in the report header.
fn process_id() -> Int32 {
  @nativemem.getpid().to_int()
}

///|
/// Deliver rendered text to the configured sink.
fn Runtime::emit(self : Runtime, text : String) -> Unit {
  self.output.push(text)
  if self.options.log_path == "stderr" || self.options.log_path == "" {
    eprintln(text)
  } else if self.options.log_path == "stdout" {
    println(text)
  } else {
    // A file destination. The text is always retained in `output`; on native
    // targets it is additionally appended to `<log_path>.<pid>`.
    let path = "\{self.options.log_path}.\{process_id()}"
    write_log_file(path, text)
  }
}

///|
/// Detect and report a violation.
///
/// Honours `halt_on_error`, `abort_on_error`, suppressions and the user error
/// callback. When halting, raises `AsanError` carrying the full report so that
/// MoonBit callers can catch it instead of losing the process.
pub fn Runtime::report_error(
  self : Runtime,
  kind : BugKind,
  addr : Int64,
  access_size : Int32,
  access : AccessKind,
  extra~ : Array[String] = [],
) -> Unit raise AsanError {
  if self.in_report {
    return
  }
  if self.options.is_suppressed(kind) {
    return
  }
  self.in_report = true
  self.stats.n_errors = self.stats.n_errors + 1L
  let report = self.build_report(kind, addr, access_size, access, extra~)
  self.reports.push(report)
  self.emit(report.text)
  match self.error_callback {
    Some(cb) => cb(report)
    None => ()
  }
  let halt = self.options.halt_on_error || self.options.abort_on_error
  if halt {
    if self.options.sleep_before_dying > 0 {
      @nativemem.sleep(self.options.sleep_before_dying.to_int64())
    }
    match self.death_callback {
      Some(cb) => cb()
      None => ()
    }
    self.in_report = false
    raise AsanError(report)
  }
  self.in_report = false
}

///|
/// The instrumentation check every sanitized load and store goes through.
///
/// This is the moral equivalent of compiler-rt's `__asan_report_loadN` /
/// `__asan_report_storeN`: consult the shadow first so the report names the
/// exact violation, then fall back to a mapping check so wild pointers surface
/// as SEGV rather than silently reading zero.
pub fn Runtime::check_access(
  self : Runtime,
  addr : Int64,
  size : Int32,
  access : AccessKind,
) -> Unit raise AsanError {
  if self.deactivated || self.in_report {
    return
  }
  if size < 0 {
    self.report_error(NegativeSizeParam, addr, size, access)
    return
  }
  if size == 0 {
    return
  }
  let len = size.to_int64()
  if addr < 0L || addr + len < addr {
    self.report_error(Segv, addr, size, access, extra=[
      "address is outside the canonical user address space",
    ])
    return
  }
  match self.shadow.region_is_poisoned(addr, len) {
    Some(bad) => {
      let value = self.shadow.get(bad)
      let kind = self.classify_access(bad, value)
      self.report_error(kind, bad, size, access)
      return
    }
    None => ()
  }
  if !self.mem.is_mapped_range(addr, len) {
    self.report_error(Segv, addr, size, access, extra=[
      "\{self.describe_address(addr)}",
    ])
  }
}

///|
/// Check a whole range without performing an access, as the interceptors do.
pub fn Runtime::check_range(
  self : Runtime,
  addr : Int64,
  size : Int64,
  access : AccessKind,
) -> Unit raise AsanError {
  if size <= 0L {
    if size < 0L {
      self.report_error(NegativeSizeParam, addr, size.to_int(), access)
    }
    return
  }
  if size > MAX_ALLOWED_MALLOC_SIZE {
    self.report_error(NegativeSizeParam, addr, size.to_int(), access)
    return
  }
  self.check_access(addr, size.to_int(), access)
}

///|
/// `__asan_address_is_poisoned`: true when the byte at `addr` is inaccessible.
pub fn Runtime::address_is_poisoned(self : Runtime, addr : Int64) -> Bool {
  self.shadow.address_is_poisoned(addr)
}

///|
/// `__asan_region_is_poisoned`: first inaccessible address in the range, or 0.
pub fn Runtime::region_is_poisoned(
  self : Runtime,
  addr : Int64,
  size : Int64,
) -> Int64 {
  match self.shadow.region_is_poisoned(addr, size) {
    Some(bad) => bad
    None => 0L
  }
}

///|
/// Append text to a log file. Implemented over C interop on native targets and
/// as an in-memory no-op elsewhere, where no filesystem is reachable.
fn write_log_file(path : String, text : String) -> Unit {
  if !@nativemem.available() {
    return
  }
  let pb = @utf8.encode(path)
  let tb = @utf8.encode(text)
  let plen = pb.length().to_int64()
  let tlen = tb.length().to_int64()
  let pbuf = @nativemem.malloc(plen + 1L)
  let tbuf = @nativemem.malloc(tlen + 1L)
  if pbuf == 0L || tbuf == 0L {
    if pbuf != 0L {
      @nativemem.free(pbuf)
    }
    if tbuf != 0L {
      @nativemem.free(tbuf)
    }
    return
  }
  let mut i = 0
  while i < pb.length() {
    match pb.get(i) {
      Some(b) => @nativemem.write(pbuf + i.to_int64(), 1, b.to_int64())
      None => ()
    }
    i = i + 1
  }
  i = 0
  while i < tb.length() {
    match tb.get(i) {
      Some(b) => @nativemem.write(tbuf + i.to_int64(), 1, b.to_int64())
      None => ()
    }
    i = i + 1
  }
  ignore(@nativemem.file_append(pbuf, plen, tbuf, tlen))
  @nativemem.free(pbuf)
  @nativemem.free(tbuf)
}
