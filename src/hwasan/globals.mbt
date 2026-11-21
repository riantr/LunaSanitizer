// Globals and stack frames.
//
// compiler-rt gives every global its own tag. The first global of a
// translation unit gets a pseudorandom tag derived from the hash of the file
// path, and the globals that follow get incremental tags from the previous
// one, so that a stale pointer into one global cannot be used to reach
// another.
//
// Stack frames are tagged the same way: a frame gets a base tag, and each
// alloca in the frame derives its own tag from the base with `ReTag`, which
// upstream implements as an exclusive-or with the alloca's number.

///|
/// A registered global together with its tag.
#derive(Debug)
pub(all) struct GlobalDesc {
  name : String
  module_name : String
  /// First byte of the global's payload.
  beg : Int64
  size : Int64
  /// The tag every pointer into this global carries.
  tag : Int32
  file : String
  line : Int32
}

///|
/// Specification of one global, as passed to `__hwasan_register_globals`.
#derive(Debug)
pub(all) struct GlobalSpec {
  name : String
  module_name : String
  size : Int64
  file : String
  line : Int32
}

///|
/// Rebuild the sorted global index used for interior-pointer lookup.
fn Runtime::reindex_globals(self : Runtime) -> Unit {
  if !self.globals_dirty {
    return
  }
  let keys : Array[Int64] = [ for k in self.globals.keys() => k ]
  keys.sort()
  self.sorted_globals = keys
  self.globals_dirty = false
}

///|
/// Find the registered global whose region contains `addr`.
pub fn Runtime::find_global(self : Runtime, addr : Int64) -> GlobalDesc? {
  self.reindex_globals()
  let keys = self.sorted_globals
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
  match self.globals.get(keys[best]) {
    Some(g) =>
      if addr >= g.beg && addr < g.beg + g.size {
        Some(g)
      } else {
        None
      }
    None => None
  }
}

///|
/// The base tag of a translation unit.
///
/// Upstream derives it from the hash of the file path, so that two modules
/// never start with the same tag.
pub fn global_base_tag(module_name : String) -> Int32 {
  let h = hash_string(module_name)
  let tag = (h & 0xffL).to_int()
  if tag == 0 {
    1
  } else {
    tag
  }
}

///|
/// Register one global and return its descriptor.
///
/// The global's tag is the module's base tag plus the number of globals
/// already registered for that module, which is how upstream assigns
/// incremental tags.
pub fn Runtime::register_global(
  self : Runtime,
  spec : GlobalSpec,
) -> GlobalDesc raise HwasanError {
  ensure_init()
  if spec.size < 0L {
    self.report_error(OutOfMemory, 0L, 0, Unknown, extra=[
      "global '\{spec.name}' has a negative size: \{spec.size}",
    ])
    return {
      name: spec.name,
      module_name: spec.module_name,
      beg: 0L,
      size: 0L,
      tag: 0,
      file: spec.file,
      line: spec.line,
    }
  }
  // Count the globals already registered for this module to derive the
  // incremental tag.
  let mut index = 0
  for (_, g) in self.globals {
    if g.module_name == spec.module_name {
      index = index + 1
    }
  }
  let base = global_base_tag(spec.module_name)
  let tag = (base + index) & 0xff
  let beg = self.next_global_region
  self.next_global_region = beg + round_up_to(spec.size, SHADOW_GRANULARITY)
  self.mem.map_region(beg, round_up_to(spec.size, SHADOW_GRANULARITY))
  // Tag the global's memory the same way the allocator tags a heap object.
  let full = round_down_to(spec.size, SHADOW_GRANULARITY)
  if full > 0L {
    self.shadow.set_range(beg, full, tag)
  }
  let rest = spec.size - full
  if rest > 0L {
    self.shadow.set(beg + full, short_granule_size(rest))
    self.mem.write8(beg + full + SHADOW_GRANULARITY - 1L, tag)
  }
  let desc : GlobalDesc = {
    name: spec.name,
    module_name: spec.module_name,
    beg,
    size: spec.size,
    tag,
    file: spec.file,
    line: spec.line,
  }
  self.globals.set(beg, desc)
  self.globals_dirty = true
  desc
}

///|
/// Register a batch of globals, as the compiler's module constructor does.
pub fn Runtime::register_globals(
  self : Runtime,
  specs : Array[GlobalSpec],
) -> Array[GlobalDesc] raise HwasanError {
  let out : Array[GlobalDesc] = []
  for spec in specs {
    out.push(self.register_global(spec))
  }
  out
}

///|
/// Number of registered globals.
pub fn Runtime::global_count(self : Runtime) -> Int32 {
  self.globals.length()
}
