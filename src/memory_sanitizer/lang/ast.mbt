///|
#derive(Eq, Debug)
pub(all) enum UnOp {
  Neg
  Plus
  LNot
  BNot
  Deref
  AddrOf
  PreInc
  PreDec
  PostInc
  PostDec
}

///|
#derive(Eq, Debug)
pub(all) enum BinOp {
  Add
  Sub
  Mul
  Div
  Mod
  Shl
  Shr
  Lt
  Le
  Gt
  Ge
  Eq
  Ne
  BAnd
  BOr
  BXor
  LAnd
  LOr
}

///|
#derive(Debug)
pub(all) enum ExprNode {
  Num(UInt64, CType)
  Str(Bytes)
  Var(String)
  Un(UnOp, Expr)
  Bin(BinOp, Expr, Expr)
  Set(Expr, Expr)
  Compound(BinOp, Expr, Expr)
  Ternary(Expr, Expr, Expr)
  Call(String, Array[Expr])
  Subscript(Expr, Expr)
  Cast(CType, Expr)
  SizeOfType(CType)
  SizeOfExpr(Expr)
}

///|
#derive(Debug)
pub(all) struct Expr {
  node : ExprNode
  loc : @base.Loc
}

///|
#derive(Debug)
pub(all) enum Initializer {
  Single(Expr)
  List(Array[Expr])
}

///|
#derive(Debug)
pub(all) struct Declarator {
  name : String
  ty : CType
  init : Initializer?
  loc : @base.Loc
}

///|
#derive(Debug)
pub(all) enum StmtNode {
  Empty
  ExprStmt(Expr)
  Decl(Array[Declarator])
  Block(Array[Stmt])
  If(Expr, Stmt, Stmt?)
  While(Expr, Stmt)
  DoWhile(Stmt, Expr)
  For(Stmt?, Expr?, Expr?, Stmt)
  Return(Expr?)
  Break
  Continue
}

///|
#derive(Debug)
pub(all) struct Stmt {
  node : StmtNode
  loc : @base.Loc
}

///|
#derive(Debug)
pub(all) struct Param {
  name : String
  ty : CType
}

///|
#derive(Debug)
pub(all) struct Function {
  name : String
  ret : CType
  params : Array[Param]
  /// `None` is a prototype without a body.
  body : Array[Stmt]?
  loc : @base.Loc
}

///|
#derive(Debug)
pub(all) struct TranslationUnit {
  funcs : Array[Function]
  globals : Array[Declarator]
}

///|
pub fn BinOp::is_comparison(self : BinOp) -> Bool {
  self is (Lt | Le | Gt | Ge | Eq | Ne)
}

///|
pub fn BinOp::is_logical(self : BinOp) -> Bool {
  self is (LAnd | LOr)
}

///|
pub fn BinOp::symbol(self : BinOp) -> String {
  match self {
    Add => "+"
    Sub => "-"
    Mul => "*"
    Div => "/"
    Mod => "%"
    Shl => "<<"
    Shr => ">>"
    Lt => "<"
    Le => "<="
    Gt => ">"
    Ge => ">="
    Eq => "=="
    Ne => "!="
    BAnd => "&"
    BOr => "|"
    BXor => "^"
    LAnd => "&&"
    LOr => "||"
  }
}
