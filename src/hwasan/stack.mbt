// Stack frames.
//
// compiler-rt tags stack frames the same way it tags globals: the frame gets a
// base tag, and every alloca in it derives its own tag from the base with
// `ReTag`. Upstream's `ReTag` is an exclusive-or with the alloca's number,
// which keeps the tags of one frame distinct while staying cheap to compute.
//
// MoonBit has no compiler instrumentation, so instrumented code registers its
// frames explicitly, the same way it registers globals.

///|
/// One local variable of an instrumented stack frame.
#derive(Debug)
pub(all) struct LocalDesc {
  name : String
  /// First byte of the local.
  beg : Int64
  size : Int64
  /// The tag every pointer into this local carries.
  tag : Int32
}

///|
/// Description of an instrumented stack frame.
#derive(Debug)
pub(all) struct StackFrameDesc {
  /// Lowest address of the frame.
  base : Int64
  /// Total frame size.
  size : Int64
  /// The frame's base tag.
  base_tag : Int32
  function : String
  file : String
  line : Int32
  tid : Int32
  locals : Array[LocalDesc]
  mut returned : Bool
}

///|
/// Lay out and tag an instrumented stack frame.
///
/// The frame gets a fresh base tag, and each local derives its own tag from
/// it with `retag`, mirroring upstream's `ReTag`.
pub fn Runtime::stack_allocate(
  self : Runtime,
  locals : Array[(String, Int64)],
  function : String,
  file : String,
  line : Int32,
) -> StackFrameDesc raise HwasanError {
  ensure_init()
  let tid = self.current_tid()
  let mut payload = 0L
  for (_, size) in locals {
    if size < 0L {
      self.report_error(OutOfMemory, 0L, 0, Unknown, extra=[
        "stack local in '\{function}' has a negative size: \{size}",
      ])
      return {
        base: 0L,
        size: 0L,
        base_tag: 0,
        function,
        file,
        line,
        tid,
        locals: [],
        returned: true,
      }
    }
    payload = payload + round_up_to(size, SHADOW_GRANULARITY)
  }
  let total = payload
  let base = self.next_stack_region
  self.next_stack_region = base + round_up_to(total, SHADOW_GRANULARITY)
  self.mem.map_region(base, total)
  let base_tag = self.next_tag()
  let frame : StackFrameDesc = {
    base,
    size: total,
    base_tag,
    function,
    file,
    line,
    tid,
    locals: [],
    returned: false,
  }
  // Tag each local with its derived tag.
  let mut cursor = base
  let mut index = 0
  for (name, size) in locals {
    let tag = retag(base_tag, index)
    let rounded = round_up_to(size, SHADOW_GRANULARITY)
    frame.locals.push({ name, beg: cursor, size, tag, })
    let full = round_down_to(size, SHADOW_GRANULARITY)
    if full > 0L {
      self.shadow.set_range(cursor, full, tag)
    }
    let rest = size - full
    if rest > 0L {
      self.shadow.set(cursor + full, short_granule_size(rest))
      self.mem.write8(cursor + full + SHADOW_GRANULARITY - 1L, tag)
    }
    cursor = cursor + rounded
    index = index + 1
  }
  self.stack_frames.set(base, frame)
  self.frames_dirty = true
  frame
}

///|
/// The tagged pointer to a local of an instrumented frame.
pub fn Runtime::local_pointer(
  self : Runtime,
  frame : StackFrameDesc,
  name : String,
) -> Int64? {
  for local in frame.locals {
    if local.name == name {
      return Some(tag_ptr(local.beg, local.tag))
    }
  }
  None
}

///|
/// Close an instrumented frame, as the compiler-inserted epilogue does.
///
/// The frame's memory is untagged, so a stale pointer into it no longer
/// matches the shadow.
pub fn Runtime::stack_deallocate(self : Runtime, base : Int64) -> Unit {
  match self.stack_frames.get(base) {
    Some(frame) => {
      frame.returned = true
      for local in frame.locals {
        let full = round_down_to(local.size, SHADOW_GRANULARITY)
        if full > 0L {
          self.shadow.clear_range(local.beg, full)
        }
        let rest = local.size - full
        if rest > 0L {
          self.shadow.clear_range(local.beg + full, SHADOW_GRANULARITY)
        }
      }
      self.stack_frames.remove(base)
      self.frames_dirty = true
    }
    None => ()
  }
}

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
      lo = lo + 1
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
/// Number of instrumented frames currently registered.
pub fn Runtime::stack_frame_count(self : Runtime) -> Int32 {
  self.stack_frames.length()
}
