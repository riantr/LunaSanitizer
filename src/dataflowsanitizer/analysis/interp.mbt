///|
/// | Parses the text of an interpolated source into the expression it stands
/// | for.
/// |
/// | The parser of the tool chain keeps the text of an interpolation and not
/// | the expression, because the expression is only needed to build the tree
/// | of the file. The text is parsed again here, and it is put at the place
/// | the interpolation has in its file, so that the positions of the
/// | expression are the positions of the code.
fn parse_interp_expr(source : String, loc : Location) -> Expr? {
  let column = loc.start.column()
  let text = if loc.start.lnum <= 1 {
    // The interpolation is on the first line of the file, so the wrapper of
    // the expression shares that line with it.
    if column < 9 {
      return None
    }
    "fn f() {" + " ".repeat(column - 9) + source + "\n}"
  } else {
    "fn f() {" +
    "\n".repeat(loc.start.lnum - 1) +
    " ".repeat(column - 1) +
    source +
    "\n}"
  }
  let (impls, _reports) = @parser.parse_string(text, name=loc.start.fname)
  for impl_ in impls {
    match impl_ {
      Impl::TopFuncDef(fun_decl~, decl_body~, where_clause=_, loc=_) =>
        if fun_decl.name.name == "f" {
          match decl_body {
            DeclBody::DeclBody(expr=body) => return Some(body)
            _ => ()
          }
        }
      _ => ()
    }
  }
  None
}
