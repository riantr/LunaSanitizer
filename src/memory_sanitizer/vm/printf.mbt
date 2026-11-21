///|
fn digit_value(c : Char) -> Int32 {
  c.to_int() - 48
}

///|
fn is_digit(c : Char) -> Bool {
  c >= '0' && c <= '9'
}

///|
/// `printf` is where an uninitialized value most often becomes visible, so
/// every consumed argument is checked at this boundary.
fn Machine::do_printf(
  self : Machine,
  vals : Array[@shadow.Val],
  origins : Array[Int32],
) -> @shadow.Val {
  let fmt_addr = match self.pointer_arg(vals, origins, 0) {
    Some(a) => a
    None => return @shadow.Val::zero(32)
  }
  let chars = self.read_c_string(fmt_addr).to_array()
  let sb = StringBuilder()
  let mut i = 0
  let mut next = 1
  let mut count = 0
  while i < chars.length() {
    if chars[i] != '%' {
      sb.write_char(chars[i])
      count += 1
      i += 1
      continue
    }
    i += 1
    let mut width = 0
    let mut zero_pad = false
    if i < chars.length() && chars[i] == '0' {
      zero_pad = true
      i += 1
    }
    while i < chars.length() && is_digit(chars[i]) {
      width = width * 10 + digit_value(chars[i])
      i += 1
    }
    while i < chars.length() &&
          (chars[i] == 'l' || chars[i] == 'h' || chars[i] == 'z') {
      i += 1
    }
    if i >= chars.length() {
      break
    }
    let conv = chars[i]
    i += 1
    if conv == '%' {
      sb.write_char('%')
      count += 1
      continue
    }
    let text = self.format_arg(conv, next, vals, origins)
    next += 1
    let pad = width - text.length()
    if pad > 0 {
      for _ in 0..<pad {
        sb.write_char(if zero_pad { '0' } else { ' ' })
      }
    }
    sb.write_string(text)
    count += width.max(text.length())
  }
  self.emit(sb.to_string())
  @shadow.Val::defined(count.to_uint64(), 32)
}

///|
fn Machine::format_arg(
  self : Machine,
  conv : Char,
  index : Int32,
  vals : Array[@shadow.Val],
  origins : Array[Int32],
) -> String {
  if index >= vals.length() {
    return "<missing>"
  }
  let v = vals[index]
  match conv {
    'd' | 'i' => {
      self.require_defined(vals, origins, index, "printf")
      v.signed_bits().to_string()
    }
    'u' => {
      self.require_defined(vals, origins, index, "printf")
      (v.bits & @shadow.mask(v.width)).to_string()
    }
    'x' | 'X' => {
      self.require_defined(vals, origins, index, "printf")
      (v.bits & @shadow.mask(v.width)).to_string(radix=16)
    }
    'p' => {
      self.require_defined(vals, origins, index, "printf")
      "0x" + v.bits.to_string(radix=16)
    }
    'c' => {
      self.require_defined(vals, origins, index, "printf")
      (v.bits & 0xFF).to_byte().to_char().to_string()
    }
    's' =>
      match self.pointer_arg(vals, origins, index) {
        Some(a) => self.checked_string(a, index)
        None => "<null>"
      }
    _ => "<unsupported conversion>"
  }
}

///|
/// A string handed to an external function is read by that function, so taint
/// anywhere in it is an observable use.
fn Machine::checked_string(
  self : Machine,
  addr : @base.Addr,
  index : Int32,
) -> String {
  let text = self.read_c_string(addr)
  let mut n = 0
  while n < text.length() {
    if self.space.shadow_byte(addr + n) != 0 {
      self.flag(
        @report.Diagnostic::uninit(
          SyscallArg,
          self.capture_stack(),
          origin=self.space.origin_at(addr + n),
          note="string argument \{index + 1} of 'printf'",
        ),
      )
      break
    }
    n += 1
  }
  text
}
