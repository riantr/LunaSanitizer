///|
/// The product name used in report headlines.
pub const PRODUCT_NAME : String = "KernelHWAddressSanitizer"

///|
/// Report a violation.
///
/// The report is always recorded, even when the runtime continues after it,
/// so that a test or an embedder can inspect what happened.
pub fn Runtime::report_error(
  self : Runtime,
  kind : BugKind,
  addr : Int64,
  access_size : Int32,
  access : AccessKind,
  extra~ : Array[String] = [],
  ptr_tag~ : Int32 = -1,
  mem_tag~ : Int32 = -1,
  stack~ : StackTrace = [],
) -> Unit raise KhwasanError {
  ensure_init()
  if self.in_report {
    return
  }
  if self.options.is_suppressed(kind) {
    return
  }
  self.in_report = true
  self.stats.n_errors = self.stats.n_errors + 1L
  match kind {
    TagMismatch =>
      self.stats.n_tag_mismatches = self.stats.n_tag_mismatches + 1L
    OutOfBounds | ContainerOverflow => self.stats.n_oob = self.stats.n_oob + 1L
    UseAfterFree => self.stats.n_uaf = self.stats.n_uaf + 1L
    WildPointer => self.stats.n_wild = self.stats.n_wild + 1L
    UseAfterPoison => self.stats.n_poison = self.stats.n_poison + 1L
    _ => ()
  }
  let chunk = self.find_chunk(addr)
  let mut alloc_stack : StackTrace? = None
  let mut free_stack : StackTrace? = None
  let mut description = ""
  match chunk {
    Some(c) => {
      alloc_stack = Some(c.alloc_stack)
      free_stack = c.free_stack
      description = describe_address(c, addr)
    }
    None =>
      description = "Address \{hex(addr)} is not part of any allocation known to the sanitizer"
  }
  let tag_lines = self.tags.dump_lines(addr, self.options.granule_size)
  let report = self.build_report(
    kind, addr, access_size, access, ptr_tag, mem_tag, description, tag_lines, extra,
    alloc_stack, free_stack, stack,
  )
  self.reports.push(report)
  self.output.push(report.text)
  self.emit(report.text)
  match self.error_callback {
    Some(cb) => cb(report)
    None => ()
  }
  self.in_report = false
  if self.options.halt_on_error {
    match self.death_callback {
      Some(cb) => cb()
      None => ()
    }
    raise KhwasanError(report)
  }
}

///|
/// Assemble the structured report and render its text.
fn Runtime::build_report(
  self : Runtime,
  kind : BugKind,
  addr : Int64,
  access_size : Int32,
  access : AccessKind,
  ptr_tag : Int32,
  mem_tag : Int32,
  description : String,
  tag_lines : Array[String],
  extra : Array[String],
  alloc_stack : StackTrace?,
  free_stack : StackTrace?,
  access_stack : StackTrace,
) -> ErrorReport {
  let stack = if access_stack.length() > 0 {
    access_stack
  } else {
    self.capture_fatal_stack()
  }
  let text = self.render_report(
    kind, addr, access_size, access, ptr_tag, mem_tag, description, tag_lines, extra,
    alloc_stack, free_stack, stack,
  )
  {
    kind,
    addr,
    ptr_tag,
    mem_tag,
    access_size,
    access,
    pc: 0L,
    bp: @nativemem.fp(),
    sp: @nativemem.sp(),
    tid: current_tid(),
    thread_name: "",
    stack,
    alloc_stack,
    free_stack,
    address_description: description,
    tag_lines,
    extra,
    text,
  }
}

///|
/// Describe where `addr` sits relative to the chunk it belongs to.
fn describe_address(chunk : Chunk, addr : Int64) -> String {
  if addr < chunk.user_beg {
    let left = chunk.user_beg - addr
    return "Address \{hex(addr)} is located \{left} bytes to the left of \{chunk.user_size}-byte region [\{hex(chunk.user_beg)}, \{hex(chunk.user_beg + chunk.user_size)})"
  }
  if addr >= chunk.user_beg + chunk.user_size {
    let right = addr - (chunk.user_beg + chunk.user_size)
    return "Address \{hex(addr)} is located \{right} bytes to the right of \{chunk.user_size}-byte region [\{hex(chunk.user_beg)}, \{hex(chunk.user_beg + chunk.user_size)})"
  }
  "Address \{hex(addr)} is located \{addr - chunk.user_beg} bytes inside of \{chunk.user_size}-byte region [\{hex(chunk.user_beg)}, \{hex(chunk.user_beg + chunk.user_size)})"
}

///|
/// Render the report text the way KASAN does.
fn Runtime::render_report(
  self : Runtime,
  kind : BugKind,
  addr : Int64,
  access_size : Int32,
  access : AccessKind,
  ptr_tag : Int32,
  mem_tag : Int32,
  description : String,
  tag_lines : Array[String],
  extra : Array[String],
  alloc_stack : StackTrace?,
  free_stack : StackTrace?,
  stack : StackTrace,
) -> String {
  let sep = "================================================================="
  let access_text = match access {
    Read => "READ"
    Write => "WRITE"
    Unknown => "ACCESS"
  }
  let mut out = sep + "\n"
  out = out +
    "==\{@nativemem.getpid()}==ERROR: \{PRODUCT_NAME}: \{kind.name()} on address \{hex(addr)}"
  out = out +
    " at pc 0x0 bp 0x\{@nativemem.fp().to_string(radix=16)} sp 0x\{@nativemem.sp().to_string(radix=16)}\n"
  out = out +
    "\{access_text} of size \{access_size} at \{hex(addr)} thread T\{current_tid()}\n"
  for frame in stack {
    out = out + frame.render() + "\n"
  }
  out = out + "\n"
  out = out + description + "\n"
  if ptr_tag >= 0 || mem_tag >= 0 {
    out = out +
      "Memory tag of the region is 0x\{if mem_tag >= 0 { hex_tag(mem_tag) } else { "??" }}, pointer tag is 0x\{if ptr_tag >= 0 { hex_tag(ptr_tag) } else { "??" }}\n"
  }
  for line in extra {
    out = out + line + "\n"
  }
  match alloc_stack {
    Some(frames) => {
      out = out + "\nallocated by thread T\{current_tid()} here:\n"
      for frame in frames {
        out = out + frame.render() + "\n"
      }
    }
    None => ()
  }
  match free_stack {
    Some(frames) => {
      out = out + "\nfreed by thread T0 here:\n"
      for frame in frames {
        out = out + frame.render() + "\n"
      }
    }
    None => ()
  }
  if tag_lines.length() > 0 {
    out = out + "\n"
    if self.options.print_legend {
      out = out + "Tag map around the buggy address:\n"
    }
    for line in tag_lines {
      out = out + "  " + line + "\n"
    }
  }
  if self.options.print_summary {
    out = out +
      "\nSUMMARY: \{PRODUCT_NAME}: \{kind.name()}\{summarize(stack)}\n"
  }
  out = out + sep + "\n"
  out
}

///|
/// Render the source location of the innermost frame, the way the SUMMARY
/// line of KASAN ends.
fn summarize(stack : StackTrace) -> String {
  if stack.length() == 0 {
    return ""
  }
  let frame = stack[0]
  let loc = if frame.file == "" {
    ""
  } else {
    " \{frame.file}:\{frame.line}:\{frame.column}"
  }
  let fn_part = if frame.function == "" { "" } else { " in \{frame.function}" }
  loc + fn_part
}

///|
/// Write the report to the configured destination.
fn Runtime::emit(self : Runtime, text : String) -> Unit {
  match self.options.log_path {
    "stdout" => println(text)
    "stderr" | "" => eprintln(text)
    path => {
      let bytes = @utf8.encode(text.to_string_view())
      ignore(@nativemem.file_append(path, bytes))
    }
  }
}

///|
/// Render the tag map around `addr`.
pub fn Runtime::print_tag_map(self : Runtime, addr : Int64) -> String {
  let lines = self.tags.dump_lines(addr, self.options.granule_size)
  let mut out = "Tag map around \{hex(addr)}:\n"
  for line in lines {
    out = out + "  " + line + "\n"
  }
  out
}
