///|
/// Number of released guards drained in one pass.
const RECONCILE_BATCH : Int64 = 256L

///|
/// Pick up the buffers the garbage collector released.
///
/// MoonBit has no allocation callback, so a tagged buffer cannot be freed the
/// moment it becomes unreachable. Instead the guard object carries a finalizer
/// that records the address; the sanitizer collects those records the next
/// time it touches the heap and turns them into ordinary quarantined chunks.
pub fn Runtime::reconcile_released(self : Runtime) -> Unit {
  let buf = @nativemem.malloc(RECONCILE_BATCH * 8L)
  if buf == 0L {
    return
  }
  let n = @nativemem.drain_released(buf, RECONCILE_BATCH)
  let mut i = 0L
  while i < n {
    let base = @nativemem.read(buf + i * 8L, 8)
    match self.chunks.get(base) {
      Some(chunk) => if chunk.state == Allocated { self.quarantine_put(chunk) }
      None => ()
    }
    i = i + 1L
  }
  @nativemem.free(buf)
}

///|
/// Report every allocation that is still live.
///
/// A tagged buffer that the program never released, and that the garbage
/// collector never reclaimed, is a leak.
pub fn Runtime::check_leaks(self : Runtime) -> Unit {
  ensure_init()
  if !self.options.detect_leaks {
    return
  }
  self.reconcile_released()
  self.drain_all_quarantines()
  let mut leaked = 0
  let mut bytes = 0L
  let pending : Array[Chunk] = []
  for (_, chunk) in self.chunks {
    if chunk.state == Allocated {
      leaked = leaked + 1
      bytes = bytes + chunk.user_size
      pending.push(chunk)
    }
  }
  if leaked == 0 {
    return
  }
  for chunk in pending {
    self.report_leak(chunk)
  }
  self.emit(
    "SUMMARY: \{PRODUCT_NAME}: \{leaked} allocation(s) leaked, \{bytes} byte(s) in total\n",
  )
}

///|
/// Build and emit the report of one leaked allocation.
fn Runtime::report_leak(self : Runtime, chunk : Chunk) -> Unit {
  if self.in_report {
    return
  }
  self.in_report = true
  self.stats.n_leaks = self.stats.n_leaks + 1L
  let sep = "================================================================="
  let mut out = sep + "\n"
  out = out +
    "==\{@nativemem.getpid()}==ERROR: \{PRODUCT_NAME}: direct-leak on address \{hex(chunk.user_beg)}\n"
  out = out +
    "Direct leak of \{chunk.user_size} byte(s) in \{chunk.user_size}-byte region [\{hex(chunk.user_beg)}, \{hex(chunk.user_beg + chunk.user_size)})\n"
  out = out + "Memory tag of the region is 0x\{hex_tag(chunk.tag)}\n"
  for frame in chunk.alloc_stack {
    out = out + frame.render() + "\n"
  }
  out = out +
    "\nSUMMARY: \{PRODUCT_NAME}: direct-leak\{summarize(chunk.alloc_stack)}\n"
  out = out + sep + "\n"
  let report : ErrorReport = {
    kind: DirectLeak,
    addr: chunk.user_beg,
    ptr_tag: chunk.tag,
    mem_tag: chunk.tag,
    access_size: chunk.user_size.to_int(),
    access: Unknown,
    pc: 0L,
    bp: @nativemem.fp(),
    sp: @nativemem.sp(),
    tid: current_tid(),
    thread_name: "",
    stack: chunk.alloc_stack,
    alloc_stack: Some(chunk.alloc_stack),
    free_stack: None,
    address_description: "Address \{hex(chunk.user_beg)} is the start of a \{chunk.user_size}-byte region that was never released",
    tag_lines: [],
    extra: [],
    text: out,
  }
  self.reports.push(report)
  self.output.push(out)
  self.emit(out)
  match self.error_callback {
    Some(cb) => cb(report)
    None => ()
  }
  self.in_report = false
}
