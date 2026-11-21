///|
priv struct Parser {
  toks : Array[Token]
  mut pos : Int32
}

///|
pub fn parse(
  source : String,
  file~ : String = "<source>",
) -> TranslationUnit raise CompileError {
  let p : Parser = { toks: tokenize(source, file~), pos: 0, }
  p.translation_unit()
}

///|
fn Parser::peek(self : Parser, offset~ : Int32 = 0) -> Token {
  match self.toks.get(self.pos + offset) {
    Some(t) => t
    None => self.toks[self.toks.length() - 1]
  }
}

///|
fn Parser::advance(self : Parser) -> Token {
  let t = self.peek()
  if self.pos < self.toks.length() - 1 {
    self.pos += 1
  }
  t
}

///|
fn Parser::at(self : Parser, text : String) -> Bool {
  let t = self.peek()
  t.kind is Punct && t.text == text
}

///|
fn Parser::eat(self : Parser, text : String) -> Bool {
  if self.at(text) {
    ignore(self.advance())
    true
  } else {
    false
  }
}

///|
fn Parser::expect(self : Parser, text : String) -> Unit raise CompileError {
  if !self.eat(text) {
    fail("expected '\{text}', found '\{self.peek().text}'", self.peek().loc)
  }
}

///|
fn Parser::ident(self : Parser) -> String raise CompileError {
  let t = self.peek()
  if t.kind is Ident {
    ignore(self.advance())
    t.text
  } else {
    raise compile_error("expected an identifier, found '\{t.text}'", t.loc)
  }
}

///|
fn Parser::keyword(self : Parser, text : String) -> Bool {
  let t = self.peek()
  t.kind is Ident && t.text == text
}

///|
const TYPE_WORDS : String = "void char short int long unsigned signed const volatile static extern register auto inline size_t"

///|
fn Parser::is_type_start(self : Parser, offset~ : Int32 = 0) -> Bool {
  let t = self.peek(offset~)
  t.kind is Ident && TYPE_WORDS.split(" ").contains(t.text)
}

///|
/// The base specifier without pointers, so that `int *p, q;` gives `p` a
/// pointer type and `q` an integer type, as C requires.
fn Parser::type_spec(self : Parser) -> CType raise CompileError {
  let mut unsigned = false
  let mut longs = 0
  let mut base : CType? = None
  let mut seen = false
  while true {
    let t = self.peek()
    if !(t.kind is Ident) {
      break
    }
    match t.text {
      "const"
      | "volatile"
      | "static"
      | "extern"
      | "register"
      | "auto"
      | "inline"
      | "signed" => {
        seen = true
        ignore(self.advance())
      }
      "unsigned" => {
        unsigned = true
        seen = true
        ignore(self.advance())
      }
      "long" => {
        longs += 1
        seen = true
        ignore(self.advance())
      }
      "short" => {
        base = Some(Int(16, true))
        seen = true
        ignore(self.advance())
      }
      "char" => {
        base = Some(Int(8, true))
        seen = true
        ignore(self.advance())
      }
      "int" => {
        base = Some(Int(32, true))
        seen = true
        ignore(self.advance())
      }
      "void" => {
        base = Some(Void)
        seen = true
        ignore(self.advance())
      }
      "size_t" => {
        base = Some(Int(64, false))
        unsigned = true
        seen = true
        ignore(self.advance())
      }
      "float" | "double" =>
        raise compile_error("floating point types are not supported", t.loc)
      _ => break
    }
  }
  if !seen {
    raise compile_error("expected a type name", self.peek().loc)
  }
  let b = base.unwrap_or(Int(32, true))
  match b {
    Int(bits, _) => Int(if longs > 0 { 64 } else { bits }, !unsigned)
    Void => if unsigned { Int(32, false) } else { Void }
    _ => b
  }
}

///|
fn Parser::star_count(self : Parser) -> Int32 {
  let mut n = 0
  while self.eat("*") {
    n += 1
  }
  n
}

///|
fn wrap_ptr(base : CType, stars : Int32) -> CType {
  let mut ty = base
  for _ in 0..<stars {
    ty = Ptr(ty)
  }
  ty
}

///|
/// A type with no declarator, used for casts and `sizeof`.
fn Parser::abstract_type(self : Parser) -> CType raise CompileError {
  let base = self.type_spec()
  wrap_ptr(base, self.star_count())
}

///|
fn Parser::declarator(
  self : Parser,
  base : CType,
) -> (String, CType) raise CompileError {
  self.declarator_tail(wrap_ptr(base, self.star_count()))
}

///|
/// Name and array suffixes, for a type whose pointers are already parsed.
fn Parser::declarator_tail(
  self : Parser,
  ty : CType,
) -> (String, CType) raise CompileError {
  let name = self.ident()
  let dims : Array[Int32?] = []
  while self.eat("[") {
    if self.at("]") {
      dims.push(None)
    } else {
      let e = self.expr()
      dims.push(Some(const_eval(e).to_int()))
    }
    self.expect("]")
  }
  let mut result = ty
  let mut i = dims.length() - 1
  while i >= 0 {
    result = match dims[i] {
      Some(n) => Arr(result, n)
      None => Ptr(result)
    }
    i -= 1
  }
  (name, result)
}

///|
fn Parser::translation_unit(
  self : Parser,
) -> TranslationUnit raise CompileError {
  let funcs : Array[Function] = []
  let globals : Array[Declarator] = []
  while !(self.peek().kind is Eof) {
    if self.eat(";") {
      continue
    }
    let loc = self.peek().loc
    let base = self.type_spec()
    let (name, ty) = self.declarator(base)
    if self.at("(") {
      let params = self.param_list()
      let body = if self.at("{") {
        Some(self.block_body())
      } else {
        self.expect(";")
        None
      }
      funcs.push({ name, ret: ty, params, body, loc, })
      continue
    }
    globals.push(self.global_declarator(name, ty, loc))
    while self.eat(",") {
      let (n2, t2) = self.declarator(base)
      globals.push(self.global_declarator(n2, t2, self.peek().loc))
    }
    self.expect(";")
  }
  { funcs, globals, }
}

///|
fn Parser::global_declarator(
  self : Parser,
  name : String,
  ty : CType,
  loc : @base.Loc,
) -> Declarator raise CompileError {
  let init = if self.eat("=") { Some(self.initializer()) } else { None }
  { name, ty, init, loc, }
}

///|
fn Parser::param_list(self : Parser) -> Array[Param] raise CompileError {
  self.expect("(")
  let params : Array[Param] = []
  if self.eat(")") {
    return params
  }
  if self.keyword("void") && self.peek(offset=1).text == ")" {
    ignore(self.advance())
    ignore(self.advance())
    return params
  }
  while true {
    let base = self.type_spec()
    let ty = wrap_ptr(base, self.star_count())
    if self.at(")") || self.at(",") {
      params.push({ name: "", ty, })
    } else {
      let (name, declared) = self.declarator_tail(ty)
      // An array parameter decays to a pointer.
      let pty = match declared {
        Arr(of, _) => Ptr(of)
        _ => declared
      }
      params.push({ name, ty: pty, })
    }
    if self.eat(",") {
      continue
    }
    break
  }
  self.expect(")")
  params
}

///|
fn Parser::initializer(self : Parser) -> Initializer raise CompileError {
  if self.eat("{") {
    let items : Array[Expr] = []
    if !self.at("}") {
      while true {
        items.push(self.expr())
        if self.eat(",") {
          if self.at("}") {
            break
          }
          continue
        }
        break
      }
    }
    self.expect("}")
    List(items)
  } else {
    Single(self.expr())
  }
}

///|
fn Parser::block_body(self : Parser) -> Array[Stmt] raise CompileError {
  self.expect("{")
  let body : Array[Stmt] = []
  while !self.at("}") {
    if self.peek().kind is Eof {
      fail("unterminated block", self.peek().loc)
    }
    body.push(self.stmt())
  }
  self.expect("}")
  body
}

///|
fn Parser::stmt(self : Parser) -> Stmt raise CompileError {
  let t = self.peek()
  let loc = t.loc
  let node = if t.kind is Punct {
    match t.text {
      "{" => Block(self.block_body())
      ";" => {
        ignore(self.advance())
        Empty
      }
      _ => ExprStmt(self.expr_stmt())
    }
  } else if t.kind is Ident {
    match t.text {
      "if" => self.if_stmt()
      "while" => self.while_stmt()
      "do" => self.do_stmt()
      "for" => self.for_stmt()
      "return" => self.return_stmt()
      "break" => {
        ignore(self.advance())
        self.expect(";")
        Break
      }
      "continue" => {
        ignore(self.advance())
        self.expect(";")
        Continue
      }
      _ =>
        if self.is_type_start() {
          self.decl_stmt()
        } else {
          ExprStmt(self.expr_stmt())
        }
    }
  } else {
    ExprStmt(self.expr_stmt())
  }
  { node, loc, }
}

///|
fn Parser::expr_stmt(self : Parser) -> Expr raise CompileError {
  let e = self.expr()
  self.expect(";")
  e
}

///|
fn Parser::decl_stmt(self : Parser) -> StmtNode raise CompileError {
  let base = self.type_spec()
  let decls : Array[Declarator] = []
  while true {
    let loc = self.peek().loc
    let (name, ty) = self.declarator(base)
    let init = if self.eat("=") { Some(self.initializer()) } else { None }
    decls.push({ name, ty, init, loc, })
    if self.eat(",") {
      continue
    }
    break
  }
  self.expect(";")
  Decl(decls)
}

///|
fn Parser::paren_expr(self : Parser) -> Expr raise CompileError {
  self.expect("(")
  let e = self.expr()
  self.expect(")")
  e
}

///|
fn Parser::if_stmt(self : Parser) -> StmtNode raise CompileError {
  ignore(self.advance())
  let cond = self.paren_expr()
  let yes = self.stmt()
  let no = if self.keyword("else") {
    ignore(self.advance())
    Some(self.stmt())
  } else {
    None
  }
  If(cond, yes, no)
}

///|
fn Parser::while_stmt(self : Parser) -> StmtNode raise CompileError {
  ignore(self.advance())
  let cond = self.paren_expr()
  While(cond, self.stmt())
}

///|
fn Parser::do_stmt(self : Parser) -> StmtNode raise CompileError {
  ignore(self.advance())
  let body = self.stmt()
  if !self.keyword("while") {
    fail("expected 'while' after 'do' body", self.peek().loc)
  }
  ignore(self.advance())
  let cond = self.paren_expr()
  self.expect(";")
  DoWhile(body, cond)
}

///|
fn Parser::for_stmt(self : Parser) -> StmtNode raise CompileError {
  ignore(self.advance())
  self.expect("(")
  let init : Stmt? = if self.at(";") {
    None
  } else if self.is_type_start() {
    let d : Stmt = { node: self.decl_stmt(), loc: self.peek().loc, }
    Some(d)
  } else {
    let e = self.expr()
    self.expect(";")
    let d : Stmt = { node: ExprStmt(e), loc: e.loc, }
    Some(d)
  }
  let cond = if self.at(";") { None } else { Some(self.expr()) }
  self.expect(";")
  let step = if self.at(")") { None } else { Some(self.expr()) }
  self.expect(")")
  For(init, cond, step, self.stmt())
}

///|
fn Parser::return_stmt(self : Parser) -> StmtNode raise CompileError {
  ignore(self.advance())
  let value = if self.at(";") { None } else { Some(self.expr()) }
  self.expect(";")
  Return(value)
}

///|
fn bin_prec(text : String) -> Int32? {
  match text {
    "||" => Some(3)
    "&&" => Some(4)
    "|" => Some(5)
    "^" => Some(6)
    "&" => Some(7)
    "==" | "!=" => Some(8)
    "<" | "<=" | ">" | ">=" => Some(9)
    "<<" | ">>" => Some(10)
    "+" | "-" => Some(11)
    "*" | "/" | "%" => Some(12)
    _ => None
  }
}

///|
fn bin_op(text : String) -> BinOp {
  match text {
    "||" => LOr
    "&&" => LAnd
    "|" => BOr
    "^" => BXor
    "&" => BAnd
    "==" => Eq
    "!=" => Ne
    "<" => Lt
    "<=" => Le
    ">" => Gt
    ">=" => Ge
    "<<" => Shl
    ">>" => Shr
    "+" => Add
    "-" => Sub
    "*" => Mul
    "/" => Div
    _ => Mod
  }
}

///|
fn compound_op(text : String) -> BinOp? {
  match text {
    "+=" => Some(Add)
    "-=" => Some(Sub)
    "*=" => Some(Mul)
    "/=" => Some(Div)
    "%=" => Some(Mod)
    "<<=" => Some(Shl)
    ">>=" => Some(Shr)
    "&=" => Some(BAnd)
    "|=" => Some(BOr)
    "^=" => Some(BXor)
    _ => None
  }
}

///|
fn Parser::expr(
  self : Parser,
  min_prec~ : Int32 = 1,
) -> Expr raise CompileError {
  let mut left = self.unary()
  let mut more = true
  while more {
    let t = self.peek()
    if !(t.kind is Punct) {
      more = false
      continue
    }
    if t.text == "?" {
      if min_prec > 2 {
        more = false
        continue
      }
      ignore(self.advance())
      let yes = self.expr()
      self.expect(":")
      let no = self.expr(min_prec=2)
      left = { node: Ternary(left, yes, no), loc: t.loc, }
      continue
    }
    if t.text == "=" {
      if min_prec > 1 {
        more = false
        continue
      }
      ignore(self.advance())
      let rhs = self.expr(min_prec=1)
      left = { node: Set(left, rhs), loc: t.loc, }
      continue
    }
    match compound_op(t.text) {
      Some(op) => {
        if min_prec > 1 {
          more = false
          continue
        }
        ignore(self.advance())
        let rhs = self.expr(min_prec=1)
        left = { node: Compound(op, left, rhs), loc: t.loc, }
        continue
      }
      None => ()
    }
    match bin_prec(t.text) {
      Some(p) => {
        if p < min_prec {
          more = false
          continue
        }
        ignore(self.advance())
        let rhs = self.expr(min_prec=p + 1)
        left = { node: Bin(bin_op(t.text), left, rhs), loc: t.loc, }
      }
      None => more = false
    }
  }
  left
}

///|
fn Parser::unary(self : Parser) -> Expr raise CompileError {
  let t = self.peek()
  let loc = t.loc
  if t.kind is Ident && t.text == "sizeof" {
    ignore(self.advance())
    if self.at("(") && self.is_type_start(offset=1) {
      ignore(self.advance())
      let ty = self.abstract_type()
      self.expect(")")
      return { node: SizeOfType(ty), loc, }
    }
    let arg = self.unary()
    return { node: SizeOfExpr(arg), loc, }
  }
  if t.kind is Punct {
    let op = match t.text {
      "-" => Some(Neg)
      "+" => Some(Plus)
      "!" => Some(LNot)
      "~" => Some(BNot)
      "*" => Some(Deref)
      "&" => Some(AddrOf)
      "++" => Some(PreInc)
      "--" => Some(PreDec)
      _ => None
    }
    match op {
      Some(o) => {
        ignore(self.advance())
        return { node: Un(o, self.unary()), loc, }
      }
      None => ()
    }
    if t.text == "(" {
      if self.is_type_start(offset=1) {
        ignore(self.advance())
        let ty = self.abstract_type()
        self.expect(")")
        return { node: Cast(ty, self.unary()), loc, }
      }
      ignore(self.advance())
      let inner = self.expr()
      self.expect(")")
      return self.postfix(inner)
    }
  }
  self.postfix(self.primary())
}

///|
fn Parser::postfix(self : Parser, first : Expr) -> Expr raise CompileError {
  let mut cur = first
  let mut more = true
  while more {
    let t = self.peek()
    if !(t.kind is Punct) {
      more = false
      continue
    }
    match t.text {
      "[" => {
        ignore(self.advance())
        let idx = self.expr()
        self.expect("]")
        cur = { node: Subscript(cur, idx), loc: t.loc, }
      }
      "(" => {
        let name = match cur.node {
          Var(n) => n
          _ => raise compile_error("only named functions can be called", t.loc)
        }
        ignore(self.advance())
        let args : Array[Expr] = []
        if !self.at(")") {
          let mut parsing = true
          while parsing {
            args.push(self.expr(min_prec=2))
            if !self.eat(",") {
              parsing = false
            }
          }
        }
        self.expect(")")
        cur = { node: Call(name, args), loc: t.loc, }
      }
      "++" => {
        ignore(self.advance())
        cur = { node: Un(PostInc, cur), loc: t.loc, }
      }
      "--" => {
        ignore(self.advance())
        cur = { node: Un(PostDec, cur), loc: t.loc, }
      }
      _ => more = false
    }
  }
  cur
}

///|
fn Parser::primary(self : Parser) -> Expr raise CompileError {
  let t = self.peek()
  match t.kind {
    Number => {
      ignore(self.advance())
      { node: Num(t.num, t.ty), loc: t.loc, }
    }
    CharLit => {
      ignore(self.advance())
      { node: Num(t.num, Int(32, true)), loc: t.loc, }
    }
    StringLit => {
      ignore(self.advance())
      { node: Str(t.str), loc: t.loc, }
    }
    Ident => {
      ignore(self.advance())
      { node: Var(t.text), loc: t.loc, }
    }
    _ => raise compile_error("expected an expression, found '\{t.text}'", t.loc)
  }
}

///|
/// Evaluate an integer constant expression, used for array bounds and for
/// global initializers.
pub fn const_eval(e : Expr) -> UInt64 raise CompileError {
  match e.node {
    Num(v, _) => v
    Un(Neg, a) => 0 - const_eval(a)
    Un(Plus, a) => const_eval(a)
    Un(BNot, a) => const_eval(a).lnot()
    Un(LNot, a) => if const_eval(a) == 0 { 1 } else { 0 }
    Bin(op, a, b) => {
      let x = const_eval(a)
      let y = const_eval(b)
      match op {
        Add => x + y
        Sub => x - y
        Mul => x * y
        Div =>
          if y == 0 {
            raise compile_error("division by zero in constant", e.loc)
          } else {
            x / y
          }
        Mod =>
          if y == 0 {
            raise compile_error("division by zero in constant", e.loc)
          } else {
            x % y
          }
        Shl => x << y.to_int()
        Shr => x >> y.to_int()
        BAnd => x & y
        BOr => x | y
        BXor => x ^ y
        Lt => if x < y { 1 } else { 0 }
        Le => if x <= y { 1 } else { 0 }
        Gt => if x > y { 1 } else { 0 }
        Ge => if x >= y { 1 } else { 0 }
        Eq => if x == y { 1 } else { 0 }
        Ne => if x != y { 1 } else { 0 }
        LAnd => if x != 0 && y != 0 { 1 } else { 0 }
        LOr => if x != 0 || y != 0 { 1 } else { 0 }
      }
    }
    Cast(_, a) => const_eval(a)
    SizeOfType(ty) => ty.size().to_uint64()
    Ternary(c, a, b) =>
      if const_eval(c) != 0 {
        const_eval(a)
      } else {
        const_eval(b)
      }
    _ => raise compile_error("expected a constant expression", e.loc)
  }
}
