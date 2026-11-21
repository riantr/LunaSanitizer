///|
/// Minimum redzone placed on each side of a registered global.
const GLOBAL_MIN_RZ : Int64 = 32L

///|
/// Specification of one global object, as passed to `__asan_register_globals`.
#derive(Debug)
pub(all) struct GlobalSpec {
  name : String
  module : String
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
      lo = mid + 1
    } else {
      hi = mid - 1
    }
  }
  if best < 0 {
    return None
  }
  match self.globals.get(keys[best]) {
    Some(g) =>
      if addr >= g.region_beg && addr < g.region_end {
        Some(g)
      } else {
        None
      }
    None => None
  }
}

///|
/// Register one global object with redzones on both sides.
///
/// Returns the descriptor; `beg` is the address instrumented code should use for
/// the object itself. Registering the same `(module, name)` twice with a
/// different size reports an `odr-violation`, matching `detect_odr_violation`.
pub fn Runtime::register_global(
  self : Runtime,
  spec : GlobalSpec,
) -> GlobalDesc raise AsanError {
  ensure_init()
  if spec.size < 0L {
    self.report_error(NegativeSizeParam, 0L, spec.size.to_int(), Unknown)
  }
  if self.options.detect_odr_violation > 0 {
    for (_, existing) in self.globals {
      if existing.name == spec.name &&
        existing.module == spec.module &&
        existing.size != spec.size {
        self.report_error(OdrViolation, existing.beg, 0, Unknown, extra=[
          "global '\{spec.name}' in module '\{spec.module}' is registered with size \{spec.size} but was already registered with size \{existing.size}",
        ])
      }
    }
  }
  let rz = if round_up_to(spec.size, 32L) > GLOBAL_MIN_RZ {
    round_up_to(spec.size, 32L)
  } else {
    GLOBAL_MIN_RZ
  }
  let total = rz + round_up_to(spec.size, 8L) + rz
  let base = round_up_to(self.next_global_region, 32L)
  self.next_global_region = base + total
  self.mem.map_region(base, total)
  let g : GlobalDesc = {
    name: spec.name,
    module: spec.module,
    beg: base + rz,
    size: spec.size,
    region_beg: base,
    region_end: base + total,
    file: spec.file,
    line: spec.line,
    initialized: false,
    registered: true,
  }
  if self.options.poison_globals {
    self.shadow.fast_poison(base, total, GLOBAL_REDZONE_MAGIC)
    self.shadow.unpoison_region(g.beg, g.size)
    let rounded = round_up_to(spec.size, 8L)
    if rounded > spec.size {
      self.shadow.poison_region(
        g.beg + spec.size,
        rounded - spec.size,
        GLOBAL_REDZONE_MAGIC,
      )
    }
  }
  self.globals.set(base, g)
  self.globals_dirty = true
  self.global_init_order.push(base)
  self.stats.n_globals = self.stats.n_globals + 1L
  g
}

///|
/// Register a batch of globals, as the compiler's module constructor does.
pub fn Runtime::register_globals(
  self : Runtime,
  specs : Array[GlobalSpec],
) -> Array[GlobalDesc] raise AsanError {
  let out : Array[GlobalDesc] = []
  for spec in specs {
    let g = self.register_global(spec)
    out.push(g)
  }
  out
}

///|
/// Unregister a global and unpoison its region, as a module destructor does.
pub fn Runtime::unregister_global(self : Runtime, region_beg : Int64) -> Unit {
  match self.globals.get(region_beg) {
    Some(g) => {
      g.registered = false
      self.shadow.unpoison_region(g.region_beg, g.region_end - g.region_beg)
      self.globals.remove(region_beg)
      self.globals_dirty = true
    }
    None => ()
  }
}

///|
/// Mark a global as initialised and check for an initialization-order fiasco.
///
/// With `check_initialization_order`, reading a global that has not been
/// initialised yet from another global's initialiser is reported. `strict_init_order`
/// additionally assumes registration order equals initialisation order.
pub fn Runtime::mark_global_initialized(
  self : Runtime,
  region_beg : Int64,
) -> Unit raise AsanError {
  match self.globals.get(region_beg) {
    Some(g) => {
      if self.options.check_initialization_order && !g.initialized {
        let index = self.global_index(region_beg)
        let mut earlier_uninit : GlobalDesc? = None
        let mut i = 0
        while i < index {
          match self.globals.get(self.global_init_order[i]) {
            Some(other) =>
              if !other.initialized {
                earlier_uninit = Some(other)
                break
              }
            None => ()
          }
          i = i + 1
        }
        if self.options.strict_init_order {
          match earlier_uninit {
            Some(other) =>
              self.report_error(InitializationOrderFiasco, g.beg, 0, Read, extra=[
                "global '\{g.name}' (\{g.module}) is initialised before '\{other.name}' which precedes it in registration order",
              ])
            None => ()
          }
        }
      }
      g.initialized = true
      if self.options.check_initialization_order {
        self.shadow.unpoison_region(g.beg, g.size)
      }
    }
    None => ()
  }
}

///|
fn Runtime::global_index(self : Runtime, region_beg : Int64) -> Int32 {
  let mut i = 0
  while i < self.global_init_order.length() {
    if self.global_init_order[i] == region_beg {
      return i
    }
    i = i + 1
  }
  -1
}

///|
/// Check a read of a global during dynamic initialisation.
pub fn Runtime::check_global_read(
  self : Runtime,
  addr : Int64,
  size : Int32,
) -> Unit raise AsanError {
  if !self.options.check_initialization_order {
    return
  }
  match self.find_global(addr) {
    Some(g) =>
      if !g.initialized {
        self.report_error(InitializationOrderFiasco, addr, size, Read, extra=[
          "read of global '\{g.name}' (\{g.module}) before it was initialised",
        ])
      }
    None => ()
  }
}

///|
/// `__asan_before_dynamic_init`: open the dynamic-initialisation window.
///
/// Every global that has not been marked initialised is poisoned with the
/// initialisation-order magic for the duration of the window, so a read from
/// another translation unit's initialiser is reported even when `strict_init_order`
/// would not catch it through registration order alone.
pub fn Runtime::before_dynamic_init(
  self : Runtime,
  module_name : String,
) -> Unit {
  ensure_init()
  if !self.options.check_initialization_order {
    return
  }
  self.dynamic_init_running = true
  self.dynamic_init_module = module_name
  for (_, g) in self.globals {
    if !g.initialized {
      self.shadow.poison_region(g.beg, g.size, INITIALIZATION_ORDER_MAGIC)
    }
  }
}

///|
/// `__asan_after_dynamic_init`: close the window and reopen any globals whose
/// initialiser never ran, so they do not stay falsely poisoned.
pub fn Runtime::after_dynamic_init(self : Runtime) -> Unit {
  if !self.dynamic_init_running {
    return
  }
  self.dynamic_init_running = false
  self.dynamic_init_module = ""
  for (_, g) in self.globals {
    if !g.initialized {
      self.shadow.unpoison_region(g.beg, g.size)
    }
  }
}

///|
/// Number of registered globals.
pub fn Runtime::global_count(self : Runtime) -> Int32 {
  self.globals.length()
}
