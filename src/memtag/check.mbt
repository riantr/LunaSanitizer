// The access check.
//
// This is the equivalent of the instruction the hardware inserts before every
// load and every store: read the tag of the granule that is being touched,
// compare it with the tag the pointer carries, and report a tag mismatch when
// the two differ.
//
// The hardware checks one granule per access, so the check below walks the
// granules the access covers and stops at the first one that does not match.
// The offset of the first byte that cannot be reached is reported as well, in
// the same spirit as upstream's `__hwasan_test_shadow`.
//
// A store that covers only part of a granule leaves the granule in a mixed
// state: the bytes that were written now belong to a different object than
// the bytes that were not. The hardware cannot express that, so the
// sanitizer records it in a separate map and reports it on the next access to
// the granule. The behaviour is off by default and enabled with
// `poison_on_partial_store=1`.

///|
/// The result of checking one access.
#derive(Debug)
pub(all) enum CheckResult {
  /// The access is allowed.
  Ok
  /// The pointer's tag does not match the memory's tag.
  TagMismatch(Int32, Int32)
  /// The granule was left in a mixed state by a partial store.
  PoisonedGranule
}

///|
/// The tag the shadow holds for the granule containing `addr`.
///
/// Memory the sanitizer manages is described by the shadow of the runtime;
/// memory that the native allocator handed out is described by the tag table
/// the native bridge keeps.
pub fn Runtime::granule_tag(self : Runtime, addr : Int64) -> Int32 {
  let tag = self.shadow.get(addr)
  if tag != 0 {
    return tag
  }
  if @nativemem.available() {
    return @nativemem.native_tag_of(addr)
  }
  0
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
    (_, mem_tag) =>
      if mem_tag < 0 {
        PoisonedGranule
      } else {
        TagMismatch(tag_of(tagged_ptr), mem_tag)
      }
  }
}

///|
/// Find the first byte of an access that the pointer cannot reach.
///
/// This is upstream's `__hwasan_test_shadow`: it returns the offset of the
/// first inaccessible byte, or `-1` when the whole range is reachable. The
/// second element of the pair is the tag of the offending granule, or a
/// negative value when the granule is in a mixed state.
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
  let mut granule = granule_start(addr)
  let last = granule_start(end - 1L)
  while granule <= last {
    let mem_tag = self.granule_tag(granule)
    if mem_tag != ptr_tag {
      return (first_bad_offset(addr, granule), mem_tag)
    }
    if self.poisoned.contains(granule) {
      return (first_bad_offset(addr, granule), -1)
    }
    granule = granule + GRANULE_SIZE
  }
  (-1L, 0)
}

///|
/// The offset of the first byte of the offending granule, relative to the
/// start of the access.
fn first_bad_offset(addr : Int64, granule : Int64) -> Int64 {
  if granule <= addr {
    0L
  } else {
    granule - addr
  }
}

///|
/// Check an access and report a violation when it is not allowed.
///
/// This is the entry point every instrumented load and store goes through.
pub fn Runtime::check_mem_access(
  self : Runtime,
  tagged_ptr : Int64,
  size : Int64,
  is_write : Bool,
) -> Unit raise MemtagError {
  ensure_init()
  if self.in_report {
    return
  }
  let (offset, mem_tag) = self.shadow_mismatch(tagged_ptr, size)
  if offset == -1L {
    if is_write {
      self.apply_store_effects(tagged_ptr, size)
    }
    return
  }
  let ptr_tag = tag_of(tagged_ptr)
  let addr = untag(tagged_ptr)
  if mem_tag < 0 {
    self.stats.n_poisoned_granules = self.stats.n_poisoned_granules + 1L
    let granule_tag = self.granule_tag(granule_start(addr + offset))
    let extra = [
      "the granule was left in a mixed state by a partial store",
      "access of size \{size} at offset \{offset} inside the granule",
    ]
    self.report_error(
      PoisonedGranule,
      addr,
      size,
      if is_write {
        Write
      } else {
        Read
      },
      extra~,
      ptr_tag~,
      mem_tag=granule_tag,
      bad_offset=offset,
    )
    return
  }
  self.stats.n_tag_mismatches = self.stats.n_tag_mismatches + 1L
  let extra = [
    "pointer tag 0x\{hex1(ptr_tag)} does not match memory tag 0x\{hex1(mem_tag)}",
  ]
  if offset != 0L {
    extra.push("invalid access starting at offset \{offset}")
  }
  self.report_error(
    TagMismatch,
    addr,
    size,
    if is_write {
      Write
    } else {
      Read
    },
    extra~,
    ptr_tag~,
    mem_tag~,
    bad_offset=offset,
  )
}

///|
/// Apply the effect a store has on the state of the granules it touches.
///
/// A store that covers a whole granule makes the granule consistent again and
/// clears the mixed state a partial store may have left behind. A store that
/// covers only part of a granule leaves the granule mixed, because the bytes
/// that were not written still belong to the previous object.
fn Runtime::apply_store_effects(
  self : Runtime,
  tagged_ptr : Int64,
  size : Int64,
) -> Unit {
  if !self.options.poison_on_partial_store {
    return
  }
  let addr = untag(tagged_ptr)
  let end = addr + size
  let mut granule = granule_start(addr)
  let last = granule_start(end - 1L)
  while granule <= last {
    let whole = granule >= addr && granule + GRANULE_SIZE <= end
    if whole {
      if self.poisoned.contains(granule) {
        self.poisoned.remove(granule)
      }
    } else if !self.poisoned.contains(granule) {
      self.poisoned.set(granule, 1)
      self.stats.n_poisoned_granules = self.stats.n_poisoned_granules + 1L
    }
    granule = granule + GRANULE_SIZE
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
  bad_offset : Int64,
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
    bad_offset,
    tid: thread.unique_id.to_int(),
    thread_name: thread.name,
    stack,
    alloc_stack,
    free_stack,
    address_description: self.describe_address(addr),
    cause: self.classify_cause(addr, ptr_tag, chunk, record),
    tag_lines: self.dump_memory_tags(addr),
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
///
/// The tag of the pointer identifies the object the pointer came from: every
/// live object carries its own tag, and two neighbouring objects never share
/// one. When the access lands outside the object the pointer belongs to, the
/// access ran past the end of that object.
pub fn Runtime::classify_cause(
  self : Runtime,
  addr : Int64,
  ptr_tag : Int32,
  chunk : Chunk?,
  record : HeapRecord?,
) -> String {
  match chunk {
    Some(c) =>
      if !c.allocated {
        "use-after-free"
      } else {
        match self.source_chunk_of_tag(ptr_tag, addr) {
          Some(source) =>
            if source.user_beg != c.user_beg &&
              addr >= source.user_beg + source.size {
              // The pointer belonged to another object and the access landed
              // past the end of that object.
              "heap-buffer-overflow"
            } else {
              "type-confusion"
            }
          None => "type-confusion"
        }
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
            "stack-buffer-overflow"
          } else {
            "unknown-crash"
          }
      }
  }
}

///|
/// The live chunk the pointer with `tag` most likely belongs to.
///
/// Among the live chunks that carry the tag, the one that starts closest
/// before `addr` is the best candidate.
fn Runtime::source_chunk_of_tag(
  self : Runtime,
  tag : Int32,
  addr : Int64,
) -> Chunk? {
  let mut best : Chunk? = None
  for (_, chunk) in self.chunks {
    if !chunk.allocated || chunk.tag != tag {
      continue
    }
    match best {
      Some(current) =>
        if chunk.user_beg > current.user_beg && chunk.user_beg <= addr {
          best = Some(chunk)
        }
      None => best = Some(chunk)
    }
  }
  best
}

///|
/// True when `addr` sits just past the end of a live allocation, which is what
/// an overflow into the neighbouring object looks like.
fn Runtime::is_after_live_chunk(self : Runtime, addr : Int64) -> Bool {
  for (_, chunk) in self.chunks {
    if chunk.allocated &&
      addr >= chunk.user_beg + chunk.size &&
      addr < chunk.user_beg + chunk.size + GRANULE_SIZE {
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
    "==\{pid}==ERROR: MemTagSanitizer: \{report.kind.name()} on address \{hex(report.addr)} at pc \{hex(report.pc)}\n",
  )
  sb.write_string(
    "\{report.access.to_string()} of size \{report.access_size} at \{hex(report.addr)} tags: \{hex1(report.ptr_tag)}/\{hex1(report.mem_tag)} (ptr/mem) in thread T\{report.tid}\n",
  )
  sb.write_string(self.render_stack(report.stack))
  sb.write_string("\n")
  sb.write_string(report.cause)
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
  sb.write_string(
    "\nMemory tags around the buggy address (one tag corresponds to \{GRANULE_SIZE} bytes):\n",
  )
  for line in report.tag_lines {
    sb.write_string(line)
    sb.write_string("\n")
  }
  sb.write_string(
    "See https://clang.llvm.org/docs/HardwareAssistedAddressSanitizerDesign.html for a description of the memory tagging scheme\n",
  )
  if self.options.print_summary {
    sb.write_string(
      "SUMMARY: MemTagSanitizer: \{report.kind.name()} (\{hex(report.addr)} in \{report.thread_name})\n",
    )
  }
  sb.to_string()
}

///|
/// Number of tag columns in the memory-tag dump.
const TAG_DUMP_WIDTH : Int32 = 16

///|
/// Number of rows in the memory-tag dump.
const TAG_DUMP_ROWS : Int32 = 9

///|
/// Dump the memory tags around `addr`, the way compiler-rt does.
///
/// Every column is one tagging granule, so one column covers sixteen bytes of
/// application memory. The granule the faulty address falls into is marked
/// with brackets, and the row it is in is marked with `=>`.
pub fn Runtime::dump_memory_tags(self : Runtime, addr : Int64) -> Array[String] {
  let lines : Array[String] = []
  let center = granule_start(addr)
  let rows = TAG_DUMP_ROWS
  let first = center - (rows / 2).to_int64() * GRANULE_SIZE
  let mut row = first
  let mut i = 0
  while i < rows {
    let sb = StringBuilder()
    sb.write_string(if row == center { "=>" } else { "  " })
    sb.write_string("0x\{row.to_string(radix=16)}:")
    let mut col = 0
    while col < TAG_DUMP_WIDTH {
      let granule = row + col.to_int64() * GRANULE_SIZE
      let value = self.granule_tag(granule)
      sb.write_string(
        if granule == center {
          "[\{hex1(value)}]"
        } else {
          " \{hex1(value)} "
        },
      )
      col = col + 1
    }
    lines.push(sb.to_string())
    row = row + TAG_DUMP_WIDTH.to_int64() * GRANULE_SIZE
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
  bad_offset~ : Int64 = 0L,
) -> Unit raise MemtagError {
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
        addr, access_size, access, ptr_tag, mem_tag, bad_offset,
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
    raise MemtagError(report)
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
    bad_offset: 0L,
    tid: thread.unique_id.to_int(),
    thread_name: thread.name,
    stack,
    alloc_stack,
    free_stack,
    address_description: self.describe_address(addr),
    cause: if kind is PoisonedGranule {
      "mixed-granule"
    } else {
      self.classify_cause(addr, 0, chunk, record)
    },
    tag_lines: self.dump_memory_tags(addr),
    extra,
    text: "",
  }
}

///|
/// Process identifier shown in the report header.
fn process_id() -> Int32 {
  @nativemem.getpid().to_int()
}
