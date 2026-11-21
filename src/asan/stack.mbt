///|
/// Bytes of left redzone placed in front of an instrumented stack frame.
const STACK_LEFT_RZ : Int64 = 32L

///|
/// Bytes of redzone placed between adjacent locals and after the last one.
const STACK_MID_RZ : Int64 = 32L

///|
/// Bytes of right redzone closing an instrumented stack frame.
const STACK_RIGHT_RZ : Int64 = 32L

///|
/// log2 of the smallest fake-stack frame class (64 bytes). This is independent
/// of `min_uar_stack_size_log`, which sizes the per-thread fake stack span, not
/// individual frames; flooring frames at the span size would let one frame
/// consume the whole stack and force live frames to collide.
const MIN_UAR_FRAME_SIZE_LOG : Int32 = 6

///|
/// Rebuild the sorted frame index used for interior-pointer lookup.
fn Runtime::reindex_frames(self : Runtime) -> Unit {
  if !self.frames_dirty {
    return
  }
  let keys : Array[Int64] = [ for k in self.stack_frames.keys() => k ]
  keys.sort()
  self.sorted_frames = keys
  self.frames_dirty = false
}

///|
/// Find the instrumented frame containing `addr`.
pub fn Runtime::find_stack_frame(
  self : Runtime,
  addr : Int64,
) -> StackFrameDesc? {
  self.reindex_frames()
  let keys = self.sorted_frames
  let mut lo = 0
  let mut hi = keys.length() - 1
  let mut best = -1
  while lo <= hi {
    let mid = (lo + hi) / 2
    if keys[mid] <= addr {
      best = mid
      lo = mid + 1
    } else {
      hi = mid - 1
    }
  }
  if best < 0 {
    return None
  }
  match self.stack_frames.get(keys[best]) {
    Some(frame) =>
      if addr >= frame.base && addr < frame.base + frame.size {
        Some(frame)
      } else {
        None
      }
    None => None
  }
}

///|
/// Lay out and poison an instrumented stack frame.
///
/// The layout follows compiler-rt: a left redzone, each local separated by a
/// mid redzone, and a right redzone. `locals` gives each variable's name and
/// size in declaration order. The returned descriptor exposes the address of
/// every local so instrumented code can access them through checked loads.
pub fn Runtime::stack_allocate(
  self : Runtime,
  locals : Array[(String, Int64)],
  function : String,
  file : String,
  line : Int32,
) -> StackFrameDesc raise AsanError {
  ensure_init()
  let tid = self.current_tid()
  let mut use_fake = self.options.detect_stack_use_after_return
  // Compute the frame size before choosing where it lives.
  let mut payload = 0L
  for (_, size) in locals {
    if size < 0L {
      self.report_error(NegativeSizeParam, 0L, size.to_int(), Unknown)
    }
    payload = payload + round_up_to(size, 8L) + STACK_MID_RZ
  }
  let total = STACK_LEFT_RZ + payload + STACK_RIGHT_RZ
  let mut base = 0L
  if use_fake {
    base = self.fake_stack_take(tid, total)
    if base == 0L {
      use_fake = false
    }
  }
  if !use_fake {
    base = round_up_to(self.next_stack_region, 32L)
    self.next_stack_region = base + round_up_to(total, 32L)
  }
  self.mem.map_region(base, total)
  let frame : StackFrameDesc = {
    base,
    size: total,
    function,
    file,
    line,
    tid,
    locals: [],
    returned: false,
    fake: use_fake,
    fake_slot: base,
  }
  if self.options.poison_stack {
    self.shadow.fast_poison(base, total, STACK_LEFT_REDZONE_MAGIC)
    self.shadow.poison_region(base, STACK_LEFT_RZ, STACK_LEFT_REDZONE_MAGIC)
  }
  let mut cursor = base + STACK_LEFT_RZ
  let last = locals.length() - 1
  let mut index = 0
  for (name, size) in locals {
    let rounded = round_up_to(size, 8L)
    frame.locals.push({ name, beg: cursor, size, in_scope: true, })
    if self.options.poison_stack {
      self.shadow.unpoison_region(cursor, size)
      // The padding between the requested size and the granule boundary is a
      // partial redzone, exactly like ASan's stack partial redzone magic.
      if rounded > size {
        self.shadow.poison_region(
          cursor + size,
          rounded - size,
          STACK_PARTIAL_REDZONE_MAGIC,
        )
      }
      // LLVM marks the final variable's trailing redzone as the frame's right
      // redzone; every earlier one is a mid redzone.
      let magic = if index == last {
        STACK_RIGHT_REDZONE_MAGIC
      } else {
        STACK_MID_REDZONE_MAGIC
      }
      self.shadow.poison_region(cursor + rounded, STACK_MID_RZ, magic)
    }
    cursor = cursor + rounded + STACK_MID_RZ
    index = index + 1
  }
  if self.options.poison_stack && locals.length() == 0 {
    self.shadow.poison_region(cursor, STACK_RIGHT_RZ, STACK_RIGHT_REDZONE_MAGIC)
  }
  self.stack_frames.set(base, frame)
  self.frames_dirty = true
  self.stats.n_stack_frames = self.stats.n_stack_frames + 1L
  if use_fake {
    match self.fake_stacks.get(tid) {
      Some(fs) => fs.live.push(base)
      None => ()
    }
  }
  frame
}

///|
/// Address of a named local inside a frame.
pub fn Runtime::local_address(
  self : Runtime,
  frame : StackFrameDesc,
  name : String,
) -> Int64? {
  for local in frame.locals {
    if local.name == name {
      return Some(local.beg)
    }
  }
  None
}

///|
/// Close an instrumented frame, as the compiler-inserted epilogue does.
///
/// With `detect_stack_use_after_return` the frame is retired onto the fake
/// stack and poisoned with the after-return magic, so a dangling pointer into
/// it keeps reporting. Without it the frame is simply unpoisoned and forgotten.
pub fn Runtime::stack_deallocate(self : Runtime, base : Int64) -> Unit {
  match self.stack_frames.get(base) {
    Some(frame) => {
      frame.returned = true
      if frame.fake {
        if self.options.poison_stack {
          self.shadow.poison_region(
            frame.base,
            frame.size,
            STACK_AFTER_RETURN_MAGIC,
          )
        }
        self.fake_stack_give(frame.tid, frame)
      } else {
        self.shadow.unpoison_region(frame.base, frame.size)
        self.stack_frames.remove(base)
        self.frames_dirty = true
      }
    }
    None => ()
  }
}

///|
/// Poison a local that has gone out of scope (`stack-use-after-scope`).
pub fn Runtime::scope_exit(self : Runtime, base : Int64, name : String) -> Unit {
  if !self.options.detect_stack_use_after_scope {
    return
  }
  match self.stack_frames.get(base) {
    Some(frame) =>
      for local in frame.locals {
        if local.name == name && local.in_scope {
          local.in_scope = false
          self.shadow.poison_region(
            local.beg,
            round_up_to(local.size, 8L),
            STACK_AFTER_SCOPE_MAGIC,
          )
        }
      }
    None => ()
  }
}

///|
/// Re-open a local that has come back into scope.
pub fn Runtime::scope_enter(
  self : Runtime,
  base : Int64,
  name : String,
) -> Unit {
  match self.stack_frames.get(base) {
    Some(frame) =>
      for local in frame.locals {
        if local.name == name {
          local.in_scope = true
          self.shadow.unpoison_region(local.beg, local.size)
        }
      }
    None => ()
  }
}

///|
/// `__asan_handle_no_return`: unpoison the calling thread's stack before a
/// non-local exit such as longjmp or an exception unwind.
pub fn Runtime::handle_no_return(self : Runtime) -> Unit {
  let tid = self.current_tid()
  let bases : Array[Int64] = []
  for base, frame in self.stack_frames {
    if frame.tid == tid && !frame.returned {
      bases.push(base)
    }
  }
  for base in bases {
    match self.stack_frames.get(base) {
      Some(frame) => {
        self.shadow.unpoison_region(frame.base, frame.size)
        frame.returned = true
      }
      None => ()
    }
  }
}

///|
/// Take a frame slot from the thread's fake stack, growing it when needed.
fn Runtime::fake_stack_take(self : Runtime, tid : Int32, size : Int64) -> Int64 {
  let fs = match self.fake_stacks.get(tid) {
    Some(existing) => existing
    None => {
      let span = 1L << self.options.max_uar_stack_size_log
      let base = round_up_to(self.next_stack_region, 4096L)
      self.next_stack_region = base + span
      self.mem.map_region(base, span)
      let created = FakeStack::new(base, self.options.max_uar_stack_size_log)
      self.fake_stacks.set(tid, created)
      created
    }
  }
  let span = 1L << fs.size_log
  // A frame larger than the whole fake stack falls back to the real stack.
  if size > span {
    return 0L
  }
  let size_log = self.fake_stack_class(size)
  match fs.pools.get(size_log) {
    Some(pool) =>
      if pool.length() > 0 && !self.options.uar_noreplace {
        match pool.pop() {
          Some(slot) => return slot
          None => ()
        }
      }
    None => ()
  }
  let slot_size = 1L << size_log
  let slot = round_up_to(fs.next_slot, 32L)
  if slot + slot_size > fs.base + span {
    // Span exhausted: wrap to the base, but never clobber a still-live frame.
    let reused = round_up_to(fs.base, 32L)
    for live_base in fs.live {
      let live_size = match self.stack_frames.get(live_base) {
        Some(frame) => frame.size
        None => 0L
      }
      if reused < live_base + live_size && live_base < reused + slot_size {
        return 0L
      }
    }
    fs.next_slot = reused + slot_size
    return reused
  }
  fs.next_slot = slot + slot_size
  slot
}

///|
/// Return a retired frame to its fake-stack size class.
fn Runtime::fake_stack_give(
  self : Runtime,
  tid : Int32,
  frame : StackFrameDesc,
) -> Unit {
  match self.fake_stacks.get(tid) {
    Some(fs) => {
      let size_log = self.fake_stack_class(frame.size)
      let pool = fs.pools.get_or_init(size_log, () => [])
      pool.push(frame.base)
      let mut i = 0
      while i < fs.live.length() {
        if fs.live[i] == frame.base {
          let _ = ignore(fs.live.remove(i))
          break
        }
        i = i + 1
      }
    }
    None => ()
  }
}

///|
/// log2 of the fake-stack size class that can hold `size` bytes.
fn Runtime::fake_stack_class(self : Runtime, size : Int64) -> Int32 {
  let mut log = MIN_UAR_FRAME_SIZE_LOG
  while 1L << log < size && log < self.options.max_uar_stack_size_log {
    log = log + 1
  }
  log
}

///|
/// `__asan_stack_malloc_N`: allocate a detached frame of `1 << class_log` bytes.
pub fn Runtime::stack_malloc(
  self : Runtime,
  class_log : Int32,
  real_stack : Int64,
) -> Int64 {
  let _ = real_stack
  if !self.options.detect_stack_use_after_return {
    return 0L
  }
  let size = 1L << class_log
  let tid = self.current_tid()
  let base = self.fake_stack_take(tid, size)
  if base == 0L {
    return 0L
  }
  // Register the detached frame so `__asan_stack_free_N` can find it and
  // poison it for stack-use-after-return. The compiler's inline prologue
  // applies the fine-grained redzone poisoning afterwards, so the slot itself
  // starts fully accessible.
  self.mem.map_region(base, size)
  if self.options.poison_stack {
    self.shadow.unpoison_region(base, size)
  }
  let frame : StackFrameDesc = {
    base,
    size,
    function: "<fake stack>",
    file: "",
    line: 0,
    tid,
    locals: [],
    returned: false,
    fake: true,
    fake_slot: base,
  }
  self.stack_frames.set(base, frame)
  self.frames_dirty = true
  self.stats.n_stack_frames = self.stats.n_stack_frames + 1L
  match self.fake_stacks.get(tid) {
    Some(fs) => fs.live.push(base)
    None => ()
  }
  base
}

///|
/// `__asan_stack_free_N`: retire a detached frame, poisoning it for UAR.
pub fn Runtime::stack_free(
  self : Runtime,
  fake_stack : Int64,
  real_stack : Int64,
) -> Unit {
  let _ = real_stack
  if fake_stack == 0L {
    return
  }
  self.stack_deallocate(fake_stack)
}

///|
/// Number of instrumented frames currently registered.
pub fn Runtime::stack_frame_count(self : Runtime) -> Int32 {
  self.stack_frames.length()
}
