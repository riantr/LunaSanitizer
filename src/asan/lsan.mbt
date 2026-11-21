// LeakSanitizer.
//
// Reachability is computed exactly as upstream LSan does: flood-fill from the
// root regions (thread stacks, globals, TLS, registers, user-registered
// regions), then classify every still-allocated chunk that the fill did not
// reach. A leaked chunk referenced by another leaked chunk is an *indirect*
// leak; one nobody references is a *direct* leak.

///|
/// Pointer width used when scanning memory for references.
const LSAN_PTR_SIZE : Int64 = 8L

///|
/// `__lsan_disable`: suspend leak checking until the matching enable.
pub fn Runtime::lsan_disable(self : Runtime) -> Unit {
  self.lsan_disabled = true
}

///|
/// `__lsan_enable`.
pub fn Runtime::lsan_enable(self : Runtime) -> Unit {
  self.lsan_disabled = false
}

///|
/// `__lsan_is_turned_off`.
pub fn Runtime::lsan_is_turned_off(self : Runtime) -> Bool {
  self.lsan_disabled || !self.options.detect_leaks
}

///|
/// `__lsan_ignore_interceptors`: interceptors that intentionally retain memory
/// (libc's own caches, for instance) bracket themselves with this counter.
pub fn Runtime::lsan_ignore_interceptors(self : Runtime) -> Unit {
  self.lsan_ignore_interceptors = self.lsan_ignore_interceptors + 1
}

///|
/// Matching decrement for `lsan_ignore_interceptors`.
pub fn Runtime::lsan_unignore_interceptors(self : Runtime) -> Unit {
  if self.lsan_ignore_interceptors > 0 {
    self.lsan_ignore_interceptors = self.lsan_ignore_interceptors - 1
  }
}

///|
/// `__lsan_register_root_region`: declare `[beg, beg + size)` a root so pointers
/// stored there keep chunks alive.
pub fn Runtime::lsan_register_root_region(
  self : Runtime,
  beg : Int64,
  size : Int64,
  name~ : String = "user",
) -> Unit {
  if size <= 0L {
    return
  }
  self.lsan_roots.push({ name, beg, size, kind: User, })
}

///|
/// `__lsan_unregister_root_region`.
pub fn Runtime::lsan_unregister_root_region(
  self : Runtime,
  beg : Int64,
  size : Int64,
) -> Unit {
  let kept : Array[RootRegion] = []
  for region in self.lsan_roots {
    if region.beg == beg && region.size == size {
      continue
    }
    kept.push(region)
  }
  self.lsan_roots = kept
}

///|
/// True when `value` is an interior pointer into the chunk's user region.
fn points_into_chunk(chunk : Chunk, value : Int64) -> Bool {
  chunk.state is Allocated && chunk.contains_user(value)
}

///|
/// Gather every root region the leak check should scan.
fn Runtime::collect_roots(self : Runtime) -> Array[RootRegion] {
  let roots : Array[RootRegion] = []
  if self.options.lsan_use_stacks {
    // Instrumented frames of every live thread.
    for (_, frame) in self.stack_frames {
      if !frame.returned {
        roots.push({
          name: frame.function,
          beg: frame.base,
          size: frame.size,
          kind: Stack,
        })
      }
    }
    // Fake stacks hold locals that outlived their real frame.
    for (_, fs) in self.fake_stacks {
      roots.push({
        name: "fake stack",
        beg: fs.base,
        size: 1L << fs.size_log,
        kind: Stack,
      })
    }
    // The real machine stack, when C interop can tell us where it is.
    if @nativemem.available() {
      let lo = @nativemem.stack_lo()
      let hi = @nativemem.stack_hi()
      let sp = @nativemem.sp()
      if hi > lo && sp >= lo && sp < hi {
        roots.push({
          name: "thread stack",
          beg: sp,
          size: hi - sp,
          kind: Stack,
        })
      }
    }
  }
  if self.options.lsan_use_globals {
    for (_, g) in self.globals {
      if g.registered {
        roots.push({ name: g.name, beg: g.beg, size: g.size, kind: Globals, })
      }
    }
  }
  for region in self.lsan_roots {
    roots.push(region)
  }
  roots
}

///|
/// Scan one root/chunk range for pointers, marking reachable chunks.
///
/// `worklist` grows as new chunks are reached, giving the transitive closure.
fn Runtime::scan_for_pointers(
  self : Runtime,
  beg : Int64,
  size : Int64,
  reachable : Map[Int64, Unit],
  worklist : Array[Int64],
  counts : Map[Int64, Int32],
  skip : Int64,
) -> Unit {
  if size <= 0L {
    return
  }
  let mut addr = round_up_to(beg, LSAN_PTR_SIZE)
  let end = beg + size - LSAN_PTR_SIZE
  while addr <= end {
    let value = self.mem.read(addr, 8)
    if value > 0L {
      match self.find_chunk(value) {
        Some(chunk) =>
          if points_into_chunk(chunk, value) && chunk.user_beg != skip {
            let prev = counts.get_or_init(chunk.user_beg, () => 0)
            counts[chunk.user_beg] = prev + 1
            if !reachable.contains(chunk.user_beg) {
              reachable[chunk.user_beg] = ()
              worklist.push(chunk.user_beg)
            }
          }
        None => ()
      }
    }
    addr = addr + LSAN_PTR_SIZE
  }
}

///|
/// True when any allocation frame matches a leak suppression pattern.
fn Runtime::leak_is_suppressed(self : Runtime, stack : StackTrace) -> Bool {
  for pattern in self.options.leak_suppressions {
    if pattern == "*" {
      return true
    }
    for frame in stack {
      if frame.function.contains(pattern) ||
        frame.module.contains(pattern) ||
        frame.file.contains(pattern) {
        return true
      }
    }
  }
  false
}

///|
/// `__lsan_do_leak_check` / `DoLeakCheck`.
///
/// Returns the structured result; the rendered text is also stored in
/// `last_leak_report` and emitted through the normal report channel.
pub fn Runtime::do_leak_check(self : Runtime) -> LeakReport raise AsanError {
  ensure_init()
  let empty : LeakReport = {
    leaks: [],
    total_bytes: 0,
    direct_bytes: 0,
    indirect_bytes: 0,
    suppressed_bytes: 0,
    text: "",
  }
  if self.lsan_is_turned_off() || self.lsan_ignore_interceptors > 0 {
    self.last_leak_report = Some(empty)
    return empty
  }
  // Reachability closure from the roots.
  let reachable : Map[Int64, Unit] = Map::new()
  let counts : Map[Int64, Int32] = Map::new()
  let worklist : Array[Int64] = []
  for root in self.collect_roots() {
    self.scan_for_pointers(
      root.beg,
      root.size,
      reachable,
      worklist,
      counts,
      -1L,
    )
  }
  let mut i = 0
  while i < worklist.length() {
    let base = worklist[i]
    match self.chunk_at(base) {
      Some(chunk) =>
        self.scan_for_pointers(
          chunk.user_beg,
          chunk.user_size,
          reachable,
          worklist,
          counts,
          chunk.user_beg,
        )
      None => ()
    }
    i = i + 1
  }
  // Everything still allocated and unreachable is a leak.
  let leaked : Array[Chunk] = []
  for (_, chunk) in self.chunks {
    if chunk.state is Allocated && !reachable.contains(chunk.user_beg) {
      leaked.push(chunk)
    }
  }
  // A leaked chunk referenced by another leaked chunk is indirect.
  let indirect : Map[Int64, Unit] = Map::new()
  let leak_set : Map[Int64, Unit] = Map::new()
  for chunk in leaked {
    leak_set[chunk.user_beg] = ()
  }
  for chunk in leaked {
    let mut addr = round_up_to(chunk.user_beg, LSAN_PTR_SIZE)
    let end = chunk.user_beg + chunk.user_size - LSAN_PTR_SIZE
    while addr <= end {
      let value = self.mem.read(addr, 8)
      if value > 0L {
        match self.find_chunk(value) {
          Some(target) =>
            if points_into_chunk(target, value) &&
              target.user_beg != chunk.user_beg &&
              leak_set.contains(target.user_beg) {
              indirect[target.user_beg] = ()
            }
          None => ()
        }
      }
      addr = addr + LSAN_PTR_SIZE
    }
  }
  let records : Array[LeakRecord] = []
  let mut total = 0
  let mut direct_bytes = 0
  let mut indirect_bytes = 0
  let mut suppressed_bytes = 0
  for chunk in leaked {
    if self.leak_is_suppressed(chunk.alloc_stack) {
      suppressed_bytes = suppressed_bytes + chunk.user_size.to_int()
      continue
    }
    let is_direct = !indirect.contains(chunk.user_beg)
    let size = chunk.user_size.to_int()
    total = total + size
    if is_direct {
      direct_bytes = direct_bytes + size
    } else {
      indirect_bytes = indirect_bytes + size
    }
    records.push({
      addr: chunk.user_beg,
      size,
      direct: is_direct,
      stack: chunk.alloc_stack,
      ref_count: counts.get_or_init(chunk.user_beg, () => 0),
    })
  }
  // Direct leaks first, largest first, matching upstream's ordering. Apply
  // `max_leaks` only afterwards so the *largest* leaks are the ones kept.
  records.sort_by((a, b) => {
    if a.direct != b.direct {
      if a.direct {
        -1
      } else {
        1
      }
    } else {
      b.size.compare(a.size)
    }
  })
  if self.options.lsan_max_leaks > 0 &&
    records.length() > self.options.lsan_max_leaks {
    while records.length() > self.options.lsan_max_leaks {
      ignore(records.pop())
    }
  }
  let text = self.render_leak_report(
    records, total, direct_bytes, indirect_bytes, suppressed_bytes,
  )
  let report : LeakReport = {
    leaks: records,
    total_bytes: total,
    direct_bytes,
    indirect_bytes,
    suppressed_bytes,
    text,
  }
  self.last_leak_report = Some(report)
  self.stats.n_leaks = self.stats.n_leaks + records.length().to_int64()
  if records.length() > 0 {
    self.emit(text)
    if self.options.halt_on_error {
      let kind = if direct_bytes > 0 { DirectLeak } else { IndirectLeak }
      self.report_error(kind, records[0].addr, records[0].size, Unknown, extra=[
        "\{total} byte(s) leaked in \{records.length()} allocation(s).",
      ])
    }
  }
  report
}

///|
/// `__lsan_do_recoverable_leak_check`: report leaks without halting, returning
/// the number of leaked allocations so the caller can decide what to do.
pub fn Runtime::do_recoverable_leak_check(
  self : Runtime,
) -> Int32 raise AsanError {
  let saved = self.options.halt_on_error
  self.options.halt_on_error = false
  let report = self.do_leak_check()
  self.options.halt_on_error = saved
  report.leaks.length()
}

///|
/// Render the LSan report in upstream's format.
pub fn Runtime::render_leak_report(
  self : Runtime,
  records : Array[LeakRecord],
  total : Int32,
  direct_bytes : Int32,
  indirect_bytes : Int32,
  suppressed_bytes : Int32,
) -> String {
  if records.length() == 0 && suppressed_bytes == 0 {
    return ""
  }
  let sb = StringBuilder::new()
  sb.write_string("\n")
  sb.write_string(REPORT_SEPARATOR)
  sb.write_string("\n")
  sb.write_string(
    "==\{process_id()}==ERROR: LeakSanitizer: detected memory leaks\n",
  )
  let mut shown = 0
  for record in records {
    if !record.direct && !self.options.lsan_report_objects {
      continue
    }
    sb.write_string("\n")
    let label = if record.direct { "Direct" } else { "Indirect" }
    sb.write_string("\{label} leak of size \{record.size}:\n")
    sb.write_string("    #0 \{hex(record.addr)} in allocated here\n")
    sb.write_string(self.render_stack(record.stack))
    shown = shown + 1
  }
  if shown == 0 && records.length() > 0 {
    sb.write_string(
      "\n\{records.length()} leak(s) suppressed from the object listing; set report_objects=1 to show them.\n",
    )
  }
  sb.write_string(
    "\nSUMMARY: AddressSanitizer: \{total} byte(s) leaked in \{records.length()} allocation(s).\n",
  )
  if direct_bytes > 0 || indirect_bytes > 0 {
    sb.write_string(
      "  \{direct_bytes} byte(s) in direct leak(s), \{indirect_bytes} byte(s) in indirect leak(s).\n",
    )
  }
  if suppressed_bytes > 0 {
    sb.write_string("Suppressed \{suppressed_bytes} byte(s) of leaks.\n")
  }
  sb.write_string(REPORT_SEPARATOR)
  sb.write_string("\n")
  sb.to_string()
}

///|
/// The most recent leak check result, if one has run.
pub fn Runtime::last_leak_report(self : Runtime) -> LeakReport? {
  self.last_leak_report
}

///|
/// Exit-time hook: run the leak check once, then print statistics when asked.
/// Mirrors ASan's `atexit` handler.
pub fn Runtime::at_exit(self : Runtime) -> Unit raise AsanError {
  if self.exit_hook_ran {
    return
  }
  self.exit_hook_ran = true
  if self.options.atexit && self.options.print_cmdline {
    self.emit("AddressSanitizer: exit-time hook\n")
  }
  if self.options.detect_leaks && self.options.leak_check_at_exit {
    ignore(self.do_leak_check())
  }
  if self.options.print_stats {
    self.emit(self.render_stats())
  }
  if self.options.print_module_map > 0 {
    self.emit(self.render_module_map())
  }
  if self.options.unmap_shadow_on_exit {
    self.shadow.clear()
  }
}

///|
/// `print_stats=1` output, in upstream's allocator-summary shape.
pub fn Runtime::render_stats(self : Runtime) -> String {
  let s = self.stats
  let sb = StringBuilder::new()
  sb.write_string("Stats: \n")
  sb.write_string(
    "  malloc/calloc/realloc/free: \{s.n_malloc}/\{s.n_calloc}/\{s.n_realloc}/\{s.n_free}\n",
  )
  sb.write_string("  new/delete: \{s.n_new}/\{s.n_delete}\n")
  sb.write_string("  stack frames: \{s.n_stack_frames}\n")
  sb.write_string("  globals: \{s.n_globals}\n")
  sb.write_string(
    "  quarantine puts/drains: \{s.n_quarantine_puts}/\{s.n_quarantine_drains}\n",
  )
  sb.write_string("  errors: \{s.n_errors}\n")
  sb.write_string("  leaks: \{s.n_leaks}\n")
  sb.write_string("  live bytes: \{s.live_bytes} (peak \{s.peak_live_bytes})\n")
  sb.write_string("  total allocated bytes: \{s.total_allocated_bytes}\n")
  sb.write_string(
    "  quarantine bytes: \{s.quarantine_bytes} (max \{s.max_quarantine_bytes})\n",
  )
  sb.write_string(
    "  mapped bytes: \{self.mem.mapped_bytes()} (peak \{self.mem.peak_bytes()})\n",
  )
  sb.write_string("  shadow pages: \{self.shadow.page_count()}\n")
  sb.to_string()
}

///|
/// `print_module_map=1` output: one line per loaded module.
pub fn Runtime::render_module_map(self : Runtime) -> String {
  let modules : Map[String, (Int64, Int64)] = Map::new()
  for (_, frame) in self.symbols {
    if frame.module == "" {
      continue
    }
    match modules.get(frame.module) {
      Some((lo, hi)) => {
        let new_lo = if frame.pc < lo { frame.pc } else { lo }
        let new_hi = if frame.pc > hi { frame.pc } else { hi }
        modules[frame.module] = (new_lo, new_hi)
      }
      None => modules[frame.module] = (frame.pc, frame.pc)
    }
  }
  let names : Array[String] = []
  for (name, _) in modules {
    names.push(name)
  }
  names.sort_by((a, b) => a.compare(b))
  let sb = StringBuilder::new()
  sb.write_string("Process module map:\n")
  for name in names {
    match modules.get(name) {
      Some((lo, hi)) =>
        sb.write_string("  \{hex(lo)} \{hex(hi + 16L)} \{name}\n")
      None => ()
    }
  }
  sb.to_string()
}
