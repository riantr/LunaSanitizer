// The access check.
//
// This is the equivalent of the inline sequence every piece of
// HWAddressSanitizer-instrumented code runs before a load or a store: read the
// tag of the granule being touched, compare it with the tag the pointer
// carries, and report a tag mismatch when they differ.
//
// Upstream splits the check in two parts, and so does this one:
//
//   - the granules an access fully covers are compared for *equality*, because
//     a fully covered granule always holds a plain tag;
//   - the last, partially covered granule goes through the short-granule
//     rule, because the shadow byte of a partially covered granule holds the
//     *size* of the valid prefix instead of a tag.
//
// See `PossiblyShortTagMatches` in `tagcheck.mbt` for the details of the
// second rule.

///|
/// The result of checking one access.
#derive(Debug)
pub(all) enum CheckResult {
  /// The access is allowed.
  Ok
  /// The pointer's tag does not match the memory's tag.
  TagMismatch(Int32, Int32)
}

///|
/// Check whether an access of `size` bytes through the tagged pointer
/// `tagged_ptr` is allowed.
///
/// Returns the pointer tag and the memory tag on a mismatch.
pub fn Runtime::check_access(
  self : Runtime,
  tagged_ptr : Int64,
  size : Int64,
) -> CheckResult {
  match self.shadow_mismatch(tagged_ptr, size) {
    (-1L, _) => Ok
    (_, mem_tag) => TagMismatch(tag_of(tagged_ptr), mem_tag)
  }
}

///|
/// Find the first byte of an access that the pointer cannot reach.
///
/// This is upstream's `__hwasan_test_shadow`: it returns the offset of the
/// first inaccessible byte, or `-1` when the whole range is reachable. The
/// second element of the pair is the shadow byte of the offending granule.
pub fn Runtime::shadow_mismatch(
  self : Runtime,
  tagged_ptr : Int64,
  size : Int64,
) -> (Int64, Int32) {
  if size <= 0L {
    return (-1L, 0)
  }
  let ptr_tag = tag_of(tagged_ptr)
  let addr = untag(tagged_ptr)
  let end = addr + size
  // The granules the access covers completely must carry the pointer's tag.
  let mut granule = granule_start(addr)
  let last = granule_start(end)
  while granule < last {
    let mem_tag = self.shadow.get(granule)
    if mem_tag != ptr_tag {
      let short = self.short_tag_size(granule, mem_tag, ptr_tag)
      return (granule - addr + short, mem_tag)
    }
    granule = granule + SHADOW_GRANULARITY
  }
  // The last granule is only partially covered, so the short-granule rule
  // decides whether the access stays inside the valid prefix.
  let tail = end & (SHADOW_GRANULARITY - 1L)
  if tail == 0L {
    return (-1L, 0)
  }
  let granule = granule_start(end)
  let mem_tag = self.shadow.get(granule)
  let short = self.short_tag_size(granule, mem_tag, ptr_tag)
  if tail <= short {
    return (-1L, 0)
  }
  (size - tail + short, mem_tag)
}

///|
/// The number of valid bytes a granule offers to a pointer with `ptr_tag`.
///
/// A granule whose shadow holds the pointer's tag is fully valid. A granule
/// whose shadow holds a smaller value is a short granule: it offers that many
/// valid bytes, but only when the granule's last byte carries the tag.
fn Runtime::short_tag_size(
  self : Runtime,
  granule : Int64,
  mem_tag : Int32,
  ptr_tag : Int32,
) -> Int64 {
  if ptr_tag == mem_tag {
    return SHADOW_GRANULARITY
  }
  if mem_tag == 0 || mem_tag >= SHADOW_GRANULARITY.to_int() {
    return 0L
  }
  let short_tag = self.mem.read8(granule + SHADOW_GRANULARITY - 1L)
  if short_tag == ptr_tag {
    mem_tag.to_int64()
  } else {
    0L
  }
}

///|
/// Check an access and report a tag mismatch when it is not allowed.
///
/// This is the entry point every instrumented load and store goes through.
pub fn Runtime::check_mem_access(
  self : Runtime,
  tagged_ptr : Int64,
  size : Int64,
  is_write : Bool,
) -> Unit raise HwasanError {
  ensure_init()
  if self.in_report {
    return
  }
  match self.check_access(tagged_ptr, size) {
    Ok => ()
    TagMismatch(ptr_tag, mem_tag) => {
      self.stats.n_tag_mismatches = self.stats.n_tag_mismatches + 1L
      // Upstream names the access address in the report and gives the offset
      // of the first inaccessible byte on a line of its own.
      let (offset, _) = self.shadow_mismatch(tagged_ptr, size)
      let extra = [
        "pointer tag 0x\{hex2(ptr_tag)} does not match memory tag 0x\{hex2(mem_tag)}",
      ]
      if offset != 0L {
        extra.push("invalid access starting at offset \{offset}")
      }
      self.report_error(
        TagMismatch,
        untag(tagged_ptr),
        size,
        if is_write {
          Write
        } else {
          Read
        },
        extra~,
        ptr_tag~,
        mem_tag~,
      )
    }
  }
}

///|
/// Build the structured report for a tag mismatch.
///
/// The report names the pointer tag and the memory tag, describes the region
/// the address belongs to, shows the allocation site and dumps the memory tags
/// around the faulty address.
pub fn Runtime::build_tag_mismatch_report(
  self : Runtime,
  addr : Int64,
  size : Int64,
  access : AccessKind,
  ptr_tag : Int32,
  mem_tag : Int32,
) -> ErrorReport {
  let thread = self.current_thread()
  let stack = self.capture_fatal_stack()
  let chunk = self.find_chunk(addr)
  let record = self.find_heap_record(addr)
  let alloc_stack = match chunk {
    Some(c) => Some(c.alloc_stack)
    None =>
      match record {
        Some(r) => Some(r.alloc_stack)
        None => None
      }
  }
  let free_stack = match chunk {
    Some(c) => c.free_stack
    None =>
      match record {
        Some(r) => r.free_stack
        None => None
      }
  }
  let short_tag = self.mem.read8(granule_start(addr) + SHADOW_GRANULARITY - 1L)
  let report : ErrorReport = {
    kind: TagMismatch,
    addr,
    access_size: size,
    access,
    pc: match stack.get(0) {
      Some(frame) => frame.pc
      None => 0L
    },
    ptr_tag,
    mem_tag,
    short_tag: Some(short_tag),
    tid: thread.unique_id.to_int(),
    thread_name: thread.name,
    stack,
    alloc_stack,
    free_stack,
    address_description: self.describe_address(addr),
    cause: self.classify_cause(addr, chunk, record),
    tag_lines: self.dump_memory_tags(addr),
    short_tag_lines: self.dump_short_granule_tags(addr),
    extra: [],
    text: "",
  }
  { ..report, text: self.render_report(report), }
}

///|
/// The `Cause:` line of a tag-mismatch report.
///
/// Upstream distinguishes a use-after-free from an overflow into a
/// neighbouring allocation; a mismatching tag on its own says only that the
/// memory carries a different tag than the pointer expects.
pub fn Runtime::classify_cause(
  self : Runtime,
  addr : Int64,
  chunk : Chunk?,
  record : HeapRecord?,
) -> String {
  match chunk {
    Some(c) =>
      if c.allocated {
        // The address is inside a live object but the pointer carries a
        // foreign tag: the classic type confusion HWASan is meant to catch.
        "type-confusion"
      } else {
        "use-after-free"
      }
    None =>
      match record {
        Some(r) =>
          if r.free_stack is None {
            "unknown-crash"
          } else {
            "use-after-free"
          }
        None =>
          if self.is_after_live_chunk(addr) {
            "heap-buffer-overflow"
          } else if self.find_global(addr) is Some(_) {
            "global-overflow"
          } else if self.find_stack_frame(addr) is Some(_) {
            "stack tag-mismatch"
          } else {
            "unknown-crash"
          }
      }
  }
}

///|
/// True when `addr` sits just past the end of a live allocation, which is what
/// an overflow into the neighbouring object looks like.
fn Runtime::is_after_live_chunk(self : Runtime, addr : Int64) -> Bool {
  for (_, chunk) in self.chunks {
    if chunk.allocated &&
      addr >= chunk.user_beg + chunk.size &&
      addr < chunk.user_beg + chunk.size + SHADOW_GRANULARITY {
      return true
    }
  }
  false
}

///|
/// Describe the region an address belongs to, in compiler-rt's wording.
pub fn Runtime::describe_address(self : Runtime, addr : Int64) -> String {
  match self.find_chunk(addr) {
    Some(chunk) => {
      let user_end = chunk.user_beg + chunk.size
      let region = "[\{hex(chunk.user_beg)},\{hex(user_end)})"
      let state = if chunk.allocated { "allocated" } else { "unallocated" }
      let kind = if chunk.size <= 1024L { "small" } else { "large" }
      let sb = StringBuilder()
      sb.write_string(
        "[\{hex(chunk.user_beg)},\{hex(chunk.user_beg + chunk.tagged_size)}) is a \{kind} \{state} heap chunk; size: \{chunk.size} offset: \{addr - chunk.user_beg}\n",
      )
      if addr >= chunk.user_beg && addr < user_end {
        let off = addr - chunk.user_beg
        sb.write_string(
          "\{hex(addr)} is located \{off} bytes inside a \{chunk.size}-byte region \{region}",
        )
      } else if addr >= user_end {
        let off = addr - user_end
        sb.write_string(
          "\{hex(addr)} is located \{off} bytes to the right of a \{chunk.size}-byte region \{region}",
        )
      } else {
        let off = chunk.user_beg - addr
        sb.write_string(
          "\{hex(addr)} is located \{off} bytes to the left of a \{chunk.size}-byte region \{region}",
        )
      }
      sb.to_string()
    }
    None => {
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
  }
}

///|
/// Render a report in compiler-rt's layout.
pub fn Runtime::render_report(self : Runtime, report : ErrorReport) -> String {
  let sb = StringBuilder()
  let pid = process_id()
  sb.write_string(
    "==\{pid}==ERROR: HWAddressSanitizer: tag-mismatch on address \{hex(report.addr)} at pc \{hex(report.pc)}\n",
  )
  sb.write_string(
    "\{report.access.to_string()} of size \{report.access_size} at \{hex(report.addr)} tags: \{hex2(report.ptr_tag)}/\{hex2(report.mem_tag)} (ptr/mem) in thread T\{report.tid}\n",
  )
  sb.write_string(self.render_stack(report.stack))
  sb.write_string("\n")
  sb.write_string(report.cause)
  sb.write_string("\n")
  sb.write_string(report.address_description)
  sb.write_string("\n")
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
  sb.write_string(
    "\nMemory tags around the buggy address (one tag corresponds to \{SHADOW_GRANULARITY} bytes):\n",
  )
  for line in report.tag_lines {
    sb.write_string(line)
    sb.write_string("\n")
  }
  sb.write_string(
    "\nTags for short granules around the buggy address (one tag corresponds to \{SHADOW_GRANULARITY} bytes):\n",
  )
  for line in report.short_tag_lines {
    sb.write_string(line)
    sb.write_string("\n")
  }
  sb.write_string(
    "See https://clang.llvm.org/docs/HardwareAssistedAddressSanitizerDesign.html#short-granules for a description of short granule tags\n",
  )
  if self.options.print_summary {
    sb.write_string(
      "SUMMARY: HWAddressSanitizer: tag-mismatch (\{hex(report.addr)} in \{report.thread_name})\n",
    )
  }
  sb.to_string()
}

///|
/// Number of tag columns in the memory-tag dump.
const TAG_DUMP_WIDTH : Int32 = 16

///|
/// Number of rows in the memory-tag dump.
const TAG_DUMP_ROWS : Int32 = 17

///|
/// Number of rows in the short-granule dump.
const SHORT_DUMP_ROWS : Int32 = 3

///|
/// Dump the memory tags around `addr`, the way compiler-rt does.
///
/// Every column is one tagging granule, so one column covers sixteen bytes of
/// application memory. The granule the faulty address falls into is marked
/// with brackets, and the row it is in is marked with `=>`.
pub fn Runtime::dump_memory_tags(self : Runtime, addr : Int64) -> Array[String] {
  let lines : Array[String] = []
  let center = mem_to_shadow(addr)
  let row_start = center -
    (TAG_DUMP_ROWS / 2).to_int64() * TAG_DUMP_WIDTH.to_int64()
  let mut row = row_start
  let mut i = 0
  while i < TAG_DUMP_ROWS {
    let sb = StringBuilder()
    sb.write_string(if row == center { "=>" } else { "  " })
    sb.write_string("0x\{shadow_to_mem(row).to_string(radix=16)}:")
    let mut col = 0
    while col < TAG_DUMP_WIDTH {
      let tag_addr = row + col.to_int64()
      let value = self.shadow.get(shadow_to_mem(tag_addr))
      sb.write_string(
        if tag_addr == center {
          "[\{hex2(value)}]"
        } else {
          " \{hex2(value)} "
        },
      )
      col = col + 1
    }
    lines.push(sb.to_string())
    row = row + TAG_DUMP_WIDTH.to_int64()
    i = i + 1
  }
  lines
}

///|
/// Dump the short-granule tags around `addr`.
///
/// A granule whose shadow byte holds a small value is a partially covered
/// granule; its tag lives in the last byte of the granule in application
/// memory. Granules that are fully covered show `..`, exactly as upstream does.
pub fn Runtime::dump_short_granule_tags(
  self : Runtime,
  addr : Int64,
) -> Array[String] {
  let lines : Array[String] = []
  let center = mem_to_shadow(addr)
  let row_start = center -
    (SHORT_DUMP_ROWS / 2).to_int64() * TAG_DUMP_WIDTH.to_int64()
  let mut row = row_start
  let mut i = 0
  while i < SHORT_DUMP_ROWS {
    let sb = StringBuilder()
    sb.write_string("  0x\{shadow_to_mem(row).to_string(radix=16)}:")
    let mut col = 0
    while col < TAG_DUMP_WIDTH {
      let tag_addr = row + col.to_int64()
      let mem_addr = shadow_to_mem(tag_addr)
      let value = self.shadow.get(mem_addr)
      sb.write_string(if tag_addr == center { "[" } else { " " })
      if value >= 1 && value <= SHADOW_GRANULARITY.to_int() {
        // A partially covered granule: the tag lives in the last byte of the
        // granule in application memory.
        let short_tag = self.mem.read8(mem_addr + SHADOW_GRANULARITY - 1L)
        sb.write_string(hex2(short_tag))
      } else {
        sb.write_string("..")
      }
      sb.write_string(if tag_addr == center { "]" } else { " " })
      col = col + 1
    }
    lines.push(sb.to_string())
    row = row + TAG_DUMP_WIDTH.to_int64()
    i = i + 1
  }
  lines
}

///|
/// Detect and report a violation.
pub fn Runtime::report_error(
  self : Runtime,
  kind : BugKind,
  addr : Int64,
  access_size : Int64,
  access : AccessKind,
  extra~ : Array[String] = [],
  ptr_tag~ : Int32 = 0,
  mem_tag~ : Int32 = 0,
) -> Unit raise HwasanError {
  if self.in_report {
    return
  }
  if self.options.is_suppressed(kind) {
    return
  }
  self.in_report = true
  self.stats.n_errors = self.stats.n_errors + 1L
  let report = match kind {
    TagMismatch =>
      self.build_tag_mismatch_report(
        addr, access_size, access, ptr_tag, mem_tag,
      )
    _ => self.build_report(kind, addr, access_size, access, extra~)
  }
  self.reports.push(report)
  self.emit(report.text)
  match self.error_callback {
    Some(cb) => cb(report)
    None => ()
  }
  if self.options.halt_on_error {
    match self.death_callback {
      Some(cb) => cb()
      None => ()
    }
    self.in_report = false
    raise HwasanError(report)
  }
  self.in_report = false
}

///|
/// Build the structured report for a violation without emitting it.
pub fn Runtime::build_report(
  self : Runtime,
  kind : BugKind,
  addr : Int64,
  access_size : Int64,
  access : AccessKind,
  extra~ : Array[String] = [],
) -> ErrorReport {
  let thread = self.current_thread()
  let stack = self.capture_fatal_stack()
  let chunk = self.find_chunk(addr)
  let record = self.find_heap_record(addr)
  let alloc_stack = match chunk {
    Some(c) => Some(c.alloc_stack)
    None =>
      match record {
        Some(r) => Some(r.alloc_stack)
        None => None
      }
  }
  let free_stack = match chunk {
    Some(c) => c.free_stack
    None =>
      match record {
        Some(r) => r.free_stack
        None => None
      }
  }
  {
    kind,
    addr,
    access_size,
    access,
    pc: 0L,
    ptr_tag: 0,
    mem_tag: 0,
    short_tag: None,
    tid: thread.unique_id.to_int(),
    thread_name: thread.name,
    stack,
    alloc_stack,
    free_stack,
    address_description: self.describe_address(addr),
    cause: "",
    tag_lines: [],
    short_tag_lines: [],
    extra,
    text: "",
  }
}

///|
/// Deliver rendered text to the configured sink.
fn Runtime::emit(self : Runtime, text : String) -> Unit {
  self.output.push(text)
  if self.options.log_path == "stderr" || self.options.log_path == "" {
    eprintln(text)
  } else if self.options.log_path == "stdout" {
    println(text)
  }
}

///|
/// Process identifier shown in the report header.
fn process_id() -> Int32 {
  @nativemem.getpid().to_int()
}
