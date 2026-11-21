///|
/// Fixed-width lowercase hex, as used for addresses in sanitizer reports.
pub fn hex(value : Int32, digits : Int32) -> String {
  let s = value.to_string(radix=16)
  let mut out = ""
  for _ in 0..<(digits - s.length()) {
    out = out + "0"
  }
  out + s
}

///|
fn hex_byte(b : Byte) -> String {
  let s = b.to_int().to_string(radix=16)
  if s.length() < 2 {
    "0" + s
  } else {
    s
  }
}

///|
fn render_stack(stack : Array[@base.Frame], indent : String) -> String {
  let sb = StringBuilder()
  for i in 0..<stack.length() {
    let f = stack[i]
    sb.write_string("\{indent}#\{i} in \{f.func} \{f.loc.format()}\n")
  }
  if stack.length() == 0 {
    sb.write_string("\{indent}#0 in <unknown>\n")
  }
  sb.to_string()
}

///|
/// The top frame is the program point the SUMMARY line blames.
fn blame_frame(d : Diagnostic) -> @base.Frame {
  match d.stack.get(0) {
    Some(f) => f
    None => { func: "<unknown>", loc: @base.Loc::unknown(), }
  }
}

///|
fn render_header(d : Diagnostic, pid : Int32) -> String {
  let sb = StringBuilder()
  sb.write_string("==\{pid}==ERROR: MemorySanitizer: \{d.kind.tag()}")
  match d.addr {
    Some(a) => {
      sb.write_string(" on address 0x\{hex(a, 8)}")
      let op = if d.is_write { "WRITE" } else { "READ" }
      sb.write_string("\n\{op} of size \{d.access_size} at 0x\{hex(a, 8)}")
    }
    None => ()
  }
  sb.write_string("\n")
  sb.to_string()
}

///|
fn render_location(d : Diagnostic) -> String {
  match (d.addr, d.meta) {
    (Some(a), Some(m)) => {
      let rel = if a < m.base {
        "\{m.base - a} bytes before"
      } else if a >= m.base + m.size {
        "\{a - m.base - m.size} bytes after"
      } else {
        "\{a - m.base} bytes inside"
      }
      let what = match m.kind {
        Heap => "heap region"
        Stack => "stack variable '\{m.name}'"
        Global => "global variable '\{m.name}'"
      }
      "0x\{hex(a, 8)} is located \{rel} \{m.size}-byte \{what} [0x\{hex(m.base, 8)}, 0x\{hex(m.base + m.size, 8)})\n"
    }
    (Some(a), None) =>
      "0x\{hex(a, 8)} is in the \{region_name(d.region)} region, which is not backed by any object\n"
    _ => ""
  }
}

///|
fn region_name(r : @base.Region) -> String {
  match r {
    Null => "null-guard"
    Globals => "globals"
    Heap => "heap"
    Stack => "stack"
    Unmapped => "unmapped"
  }
}

///|
fn render_alloc_sites(d : Diagnostic) -> String {
  match d.meta {
    Some(m) => {
      let sb = StringBuilder()
      let verb = match m.kind {
        Heap => "allocated"
        Stack => "declared"
        Global => "defined"
      }
      sb.write_string("\n\{verb} here:\n")
      sb.write_string(render_stack(m.alloc_stack, "    "))
      if m.state is Freed && m.free_stack.length() > 0 {
        sb.write_string("\nfreed here:\n")
        sb.write_string(render_stack(m.free_stack, "    "))
      }
      sb.to_string()
    }
    None => ""
  }
}

///|
/// MSan's origin section: where the uninitialized value came from, following
/// the propagation chain back to the allocation that created it.
fn render_origins(d : Diagnostic, space : @memory.Space) -> String {
  match d.kind {
    UseOfUninitializedValue(usage) => {
      let sb = StringBuilder()
      sb.write_string(
        "\n  Uninitialized value was used in a \{usage.describe()}\n",
      )
      if d.note != "" {
        sb.write_string("  \{d.note}\n")
      }
      let chain = space.origin_chain(d.origin)
      if chain.length() == 0 {
        if space.options().track_origins {
          sb.write_string("\n  Origin not recorded for this value\n")
        }
        return sb.to_string()
      }
      for i in 0..<chain.length() {
        let o = chain[i]
        if i == 0 && o.kind is (UninitStore | Propagation) {
          sb.write_string("\n  Uninitialized value was stored to memory at\n")
        } else {
          sb.write_string(
            "\n  Uninitialized value was created by \{o.kind.describe()}\n",
          )
        }
        sb.write_string(render_stack(o.stack, "    "))
      }
      sb.to_string()
    }
    _ => ""
  }
}

///|
/// Hex dump of the shadow bytes around the offending address. `=>` marks the
/// row containing it, matching the ASan/MSan presentation.
fn render_shadow(d : Diagnostic, space : @memory.Space) -> String {
  match d.addr {
    None => ""
    Some(a) => {
      let sb = StringBuilder()
      sb.write_string("\nShadow bytes around the buggy address:\n")
      let row = a / 16 * 16
      let start = if row - 32 < 0 { 0 } else { row - 32 }
      let mut r = start
      while r <= row + 32 && r < @base.SPACE_SIZE {
        let marker = if r == row { "=>" } else { "  " }
        sb.write_string("\{marker}0x\{hex(r, 8)}:")
        for i in 0..<16 {
          if r + i < @base.SPACE_SIZE {
            sb.write_string(" \{hex_byte(space.shadow_byte(r + i))}")
          }
        }
        sb.write_string("\n")
        r += 16
      }
      sb.write_string(
        "Shadow byte legend: 00 = fully initialized, ff = fully uninitialized,\nother values are bit-precise (one shadow bit per value bit).\n",
      )
      sb.to_string()
    }
  }
}

///|
/// Render one diagnostic in MSan's report format.
pub fn render(
  d : Diagnostic,
  space : @memory.Space,
  pid~ : Int32 = 1,
) -> String {
  let sb = StringBuilder()
  sb.write_string(render_header(d, pid))
  sb.write_string(render_stack(d.stack, "    "))
  sb.write_string(render_location(d))
  sb.write_string(render_alloc_sites(d))
  sb.write_string(render_origins(d, space))
  if space.options().report_shadow_bytes {
    sb.write_string(render_shadow(d, space))
  }
  let f = blame_frame(d)
  sb.write_string(
    "\nSUMMARY: MemorySanitizer: \{d.kind.tag()} \{f.loc.format()} in \{f.func}\n",
  )
  sb.to_string()
}

///|
/// Render every diagnostic plus the leak report, and return the process exit
/// code the sanitizer would usage.
pub fn render_all(
  sink : Sink,
  space : @memory.Space,
  pid~ : Int32 = 1,
) -> String {
  let sb = StringBuilder()
  for d in sink.diagnostics() {
    sb.write_string(render(d, space, pid~))
    sb.write_string("\n")
  }
  if space.options().detect_leaks {
    let ls = space.leaks()
    if ls.length() > 0 {
      let mut total = 0
      for m in ls {
        total += m.size
      }
      sb.write_string(
        "==\{pid}==ERROR: LeakSanitizer: detected memory leaks\n\nDirect leak of \{total} byte(s) in \{ls.length()} object(s)\n",
      )
      for m in ls {
        sb.write_string(
          "\n  \{m.size} byte(s) at 0x\{hex(m.base, 8)} allocated here:\n",
        )
        sb.write_string(render_stack(m.alloc_stack, "    "))
      }
      sb.write_string(
        "\nSUMMARY: MemorySanitizer: \{total} byte(s) leaked in \{ls.length()} allocation(s).\n",
      )
    }
  }
  sb.to_string()
}

///|
/// Exit code convention: non-zero when anything was reported.
pub fn exit_code(sink : Sink, space : @memory.Space) -> Int32 {
  if sink.has_errors() {
    1
  } else if space.options().detect_leaks && space.leaks().length() > 0 {
    1
  } else {
    0
  }
}
