///|
/// | Parses the text of an interpolated source into the expression it stands
/// | for.
/// |
/// | The parser of the tool chain keeps the text of an interpolation and not
/// | the expression, because the expression is only needed to build the tree
/// | of the file. The text is parsed again here, and it is put at the place
/// | the interpolation has in its file, so that the positions of the
/// | expression are the positions of the code.
/// |
/// | **The expression of a place is parsed once and kept.** The body of a
/// | function is evaluated again and again -- the summary of a function is
/// | computed in rounds, and every round evaluates every body -- so the
/// | interpolation of one place is evaluated dozens of times, and parsing it
/// | again every time is what made the scan of the corpus slow. The key of
/// | the cache is the place itself: the file, the line, the column and the
/// | text, because the expression of a place carries the positions of that
/// | place, and the expression of another place would report the wrong
/// | lines.
fn parse_interp_expr(
  cache : Map[String, Expr],
  source : String,
  loc : Location,
) -> Expr? {
  let key = loc.start.fname +
    "@" +
    loc.start.lnum.to_string() +
    ":" +
    loc.start.column().to_string() +
    ":" +
    source
  match cache.get(key) {
    Some(expr) => Some(expr)
    None =>
      match parse_interp_expr_at(source, loc) {
        Some(expr) => {
          cache.set(key, expr)
          Some(expr)
        }
        None => None
      }
  }
}

///|
/// | Parses the text of an interpolated source into the expression it stands
/// | for, at the place the interpolation has in its file.
fn parse_interp_expr_at(source : String, loc : Location) -> Expr? {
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
