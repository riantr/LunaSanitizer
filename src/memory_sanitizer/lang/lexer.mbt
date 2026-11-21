///|
#derive(Eq, Debug)
pub(all) enum TokKind {
  Ident
  Number
  CharLit
  StringLit
  Punct
  Eof
}

///|
#derive(Debug)
pub(all) struct Token {
  kind : TokKind
  text : String
  num : UInt64
  str : Bytes
  ty : CType
  loc : @base.Loc
}

///|
priv struct Lexer {
  chars : Array[Char]
  file : String
  mut pos : Int32
  mut line : Int32
  mut col : Int32
}

///|
pub fn tokenize(
  source : String,
  file~ : String = "<source>",
) -> Array[Token] raise CompileError {
  let lx : Lexer = { chars: source.to_array(), file, pos: 0, line: 1, col: 1, }
  let out : Array[Token] = []
  let mut t = lx.next()
  while !(t.kind is Eof) {
    out.push(t)
    t = lx.next()
  }
  out.push(t)
  out
}

///|
fn Lexer::peek(self : Lexer, offset~ : Int32 = 0) -> Char {
  match self.chars.get(self.pos + offset) {
    Some(c) => c
    None => '\u{0}'
  }
}

///|
fn Lexer::bump(self : Lexer) -> Char {
  let c = self.peek()
  self.pos += 1
  if c == '\n' {
    self.line += 1
    self.col = 1
  } else {
    self.col += 1
  }
  c
}

///|
fn Lexer::loc(self : Lexer) -> @base.Loc {
  @base.Loc::at(self.file, self.line, self.col)
}

///|
fn is_ident_start(c : Char) -> Bool {
  c == '_' || (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z')
}

///|
fn is_ident_char(c : Char) -> Bool {
  is_ident_start(c) || (c >= '0' && c <= '9')
}

///|
fn is_digit(c : Char) -> Bool {
  c >= '0' && c <= '9'
}

///|
fn hex_digit(c : Char) -> Int32? {
  if c >= '0' && c <= '9' {
    return Some(c.to_int() - 48)
  }
  if c >= 'a' && c <= 'f' {
    return Some(c.to_int() - 87)
  }
  if c >= 'A' && c <= 'F' {
    return Some(c.to_int() - 55)
  }
  None
}

///|
fn digit_in(c : Char, base : Int32) -> Int32? {
  match hex_digit(c) {
    Some(d) => if d < base { Some(d) } else { None }
    None => None
  }
}

///|
fn escape_char(c : Char) -> Int32? {
  match c {
    'n' => Some(10)
    't' => Some(9)
    'r' => Some(13)
    '0' => Some(0)
    'a' => Some(7)
    'b' => Some(8)
    'f' => Some(12)
    'v' => Some(11)
    '\\' => Some(92)
    '\'' => Some(39)
    '"' => Some(34)
    _ => None
  }
}

///|
/// Preprocessor lines are skipped: the sanitizer models the compiled program,
/// and the examples carry their own declarations.
fn Lexer::skip_trivia(self : Lexer) -> Unit {
  while self.pos < self.chars.length() {
    let c = self.peek()
    if c == ' ' || c == '\t' || c == '\n' || c == '\r' {
      ignore(self.bump())
    } else if c == '/' && self.peek(offset=1) == '/' {
      while self.pos < self.chars.length() && self.peek() != '\n' {
        ignore(self.bump())
      }
    } else if c == '/' && self.peek(offset=1) == '*' {
      ignore(self.bump())
      ignore(self.bump())
      while self.pos < self.chars.length() &&
            !(self.peek() == '*' && self.peek(offset=1) == '/') {
        ignore(self.bump())
      }
      if self.pos < self.chars.length() {
        ignore(self.bump())
        ignore(self.bump())
      }
    } else if c == '#' && self.at_line_start() {
      while self.pos < self.chars.length() {
        let ch = self.bump()
        if ch == '\n' {
          break
        }
        if ch == '\\' && self.peek() == '\n' {
          ignore(self.bump())
        }
      }
    } else {
      return
    }
  }
}

///|
fn Lexer::at_line_start(self : Lexer) -> Bool {
  let mut i = self.pos - 1
  while i >= 0 {
    let c = self.chars[i]
    if c == '\n' {
      return true
    }
    if c != ' ' && c != '\t' && c != '\r' {
      return false
    }
    i -= 1
  }
  true
}

///|
fn punct3() -> Array[String] {
  ["<<=", ">>="]
}

///|
fn punct2() -> Array[String] {
  [
    "==", "!=", "<=", ">=", "&&", "||", "<<", ">>", "++", "--", "+=", "-=", "*=",
    "/=", "%=", "&=", "|=", "^=", "->",
  ]
}

///|
fn Lexer::next(self : Lexer) -> Token raise CompileError {
  self.skip_trivia()
  let loc = self.loc()
  let blank : Token = { kind: Eof, text: "", num: 0, str: b"", ty: Void, loc, }
  if self.pos >= self.chars.length() {
    return blank
  }
  let c = self.peek()
  if is_ident_start(c) {
    let sb = StringBuilder()
    while is_ident_char(self.peek()) {
      sb.write_char(self.bump())
    }
    return {
      kind: Ident,
      text: sb.to_string(),
      num: 0,
      str: b"",
      ty: Void,
      loc,
    }
  }
  if is_digit(c) {
    return self.read_number(loc)
  }
  if c == '\'' {
    return self.read_char_lit(loc)
  }
  if c == '"' {
    return self.read_string_lit(loc)
  }
  for p in punct3() {
    if self.matches(p) {
      return { kind: Punct, text: p, num: 0, str: b"", ty: Void, loc, }
    }
  }
  for p in punct2() {
    if self.matches(p) {
      return { kind: Punct, text: p, num: 0, str: b"", ty: Void, loc, }
    }
  }
  if "(){}[];,.=+-*/%<>!~&|^?:".contains(c.to_string()) {
    ignore(self.bump())
    return {
      kind: Punct,
      text: c.to_string(),
      num: 0,
      str: b"",
      ty: Void,
      loc,
    }
  }
  raise compile_error("unexpected character '\{c}'", loc)
}

///|
fn Lexer::matches(self : Lexer, text : String) -> Bool {
  let cs = text.to_array()
  for i in 0..<cs.length() {
    if self.peek(offset=i) != cs[i] {
      return false
    }
  }
  for _ in 0..<cs.length() {
    ignore(self.bump())
  }
  true
}

///|
fn Lexer::read_number(
  self : Lexer,
  loc : @base.Loc,
) -> Token raise CompileError {
  let mut base = 10
  if self.peek() == '0' &&
    (self.peek(offset=1) == 'x' || self.peek(offset=1) == 'X') {
    base = 16
    ignore(self.bump())
    ignore(self.bump())
  } else if self.peek() == '0' && is_digit(self.peek(offset=1)) {
    base = 8
  }
  let mut value : UInt64 = 0
  let mut digits = 0
  while true {
    match digit_in(self.peek(), base) {
      Some(d) => {
        value = value * base.to_uint64() + d.to_uint64()
        digits += 1
        ignore(self.bump())
      }
      None => break
    }
  }
  if digits == 0 {
    fail("malformed numeric literal", loc)
  }
  let mut is_u = false
  let mut is_l = false
  while true {
    let c = self.peek()
    if c == 'u' || c == 'U' {
      is_u = true
      ignore(self.bump())
    } else if c == 'l' || c == 'L' {
      is_l = true
      ignore(self.bump())
    } else {
      break
    }
  }
  let ty = if is_l {
    Int(64, !is_u)
  } else if is_u {
    if value <= 0xFFFFFFFF {
      Int(32, false)
    } else {
      Int(64, false)
    }
  } else if value <= 0x7FFFFFFF {
    Int(32, true)
  } else {
    Int(64, true)
  }
  { kind: Number, text: "number", num: value, str: b"", ty, loc, }
}

///|
fn Lexer::read_escape(self : Lexer) -> Int32 raise CompileError {
  let c = self.bump()
  if c == 'x' {
    let mut v = 0
    let mut n = 0
    while true {
      match hex_digit(self.peek()) {
        Some(d) => {
          v = v * 16 + d
          n += 1
          ignore(self.bump())
        }
        None => break
      }
    }
    if n == 0 {
      fail("empty hexadecimal escape", self.loc())
    }
    return v
  }
  if is_digit(c) {
    let mut v = c.to_int() - 48
    let mut n = 1
    while n < 3 && self.peek() >= '0' && self.peek() <= '7' {
      v = v * 8 + (self.bump().to_int() - 48)
      n += 1
    }
    return v
  }
  match escape_char(c) {
    Some(v) => v
    None => raise compile_error("unknown escape '\\\{c}'", self.loc())
  }
}

///|
fn Lexer::read_char_lit(
  self : Lexer,
  loc : @base.Loc,
) -> Token raise CompileError {
  ignore(self.bump())
  let v = if self.peek() == '\\' {
    ignore(self.bump())
    self.read_escape()
  } else {
    self.bump().to_int()
  }
  if self.peek() != '\'' {
    fail("unterminated character literal", loc)
  }
  ignore(self.bump())
  {
    kind: CharLit,
    text: "char",
    num: v.to_uint64(),
    str: b"",
    ty: Int(32, true),
    loc,
  }
}

///|
fn Lexer::read_string_lit(
  self : Lexer,
  loc : @base.Loc,
) -> Token raise CompileError {
  ignore(self.bump())
  let bytes : Array[Byte] = []
  while self.peek() != '"' {
    if self.pos >= self.chars.length() {
      fail("unterminated string literal", loc)
    }
    let v = if self.peek() == '\\' {
      ignore(self.bump())
      self.read_escape()
    } else {
      self.bump().to_int()
    }
    bytes.push(v.to_byte())
  }
  ignore(self.bump())
  bytes.push(0)
  {
    kind: StringLit,
    text: "string",
    num: 0,
    str: Bytes::from_array(bytes),
    ty: Arr(Int(8, true), bytes.length()),
    loc,
  }
}
