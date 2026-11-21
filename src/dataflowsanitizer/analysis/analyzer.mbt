///|
/// | The analyser: it knows every function of the analysed code, the taint
/// summary of each of them and the rules that drive the analysis.
pub(all) struct Analyzer {
  policy : Policy
  functions : Array[FunctionInfo]
  index : Map[String, Int32]
  globals : Map[String, TaintInfo]
  summaries : Map[String, Summary]
  local_functions : Map[String, Func]
  global_exprs : Array[(String, Expr)]
}

///|
/// | Creates an analyser for the given units.
pub fn Analyzer::new(units : Array[CodeUnit], policy : Policy) -> Analyzer {
  let analyzer = {
    policy,
    functions: [],
    index: Map([]),
    globals: Map([]),
    summaries: Map([]),
    local_functions: Map([]),
    global_exprs: [],
  }
  for unit in units {
    analyzer.collect(unit)
  }
  analyzer
}

///|
/// | Registers every function and global variable of a unit.
fn Analyzer::collect(analyzer : Analyzer, unit : CodeUnit) -> Unit {
  for impl_ in unit.impls {
    match impl_ {
      Impl::TopFuncDef(fun_decl~, decl_body~, where_clause=_, loc=_) =>
        match decl_body {
          DeclBody::DeclBody(expr=body) => {
            let type_name = match fun_decl.type_name {
              Some(t) => Some(type_name_of_ref(t))
              None => None
            }
            analyzer.add_function({
              key: analyzer.key_of(unit.pkg, fun_decl.name.name),
              name: fun_decl.name.name,
              aliases: analyzer.aliases_of(
                unit.pkg,
                fun_decl.name.name,
                type_name,
              ),
              params: parameter_names(fun_decl.decl_params),
              body,
              loc: fun_decl.loc,
            })
          }
          _ => ()
        }
      Impl::TopImpl(
        self_ty~,
        trait_=_,
        method_name~,
        quantifiers=_,
        method_quantifiers=_,
        params~,
        ret_ty=_,
        err_ty=_,
        nocancel_=_,
        body~,
        vis=_,
        loc~,
        attrs=_,
        doc=_,
      ) =>
        match body {
          DeclBody::DeclBody(expr~) => {
            let type_name = match self_ty {
              Some(t) => type_name_of(t)
              None => None
            }
            analyzer.add_function({
              key: analyzer.key_of(unit.pkg, method_name.name),
              name: method_name.name,
              aliases: analyzer.aliases_of(
                unit.pkg,
                method_name.name,
                type_name,
              ),
              params: parameter_names_of(params),
              body: expr,
              loc,
            })
          }
          _ => ()
        }
      Impl::TopView(
        quantifiers=_,
        source_ty=_,
        view_type_name=_,
        view_type_loc=_,
        view_constrs=_,
        view_func_name~,
        parameters~,
        params_loc=_,
        body~,
        vis=_,
        loc~,
        ..
      ) =>
        analyzer.add_function({
          key: analyzer.key_of(unit.pkg, view_func_name.name),
          name: view_func_name.name,
          aliases: analyzer.aliases_of(unit.pkg, view_func_name.name, None),
          params: parameter_names_of(parameters),
          body,
          loc,
        })
      Impl::TopLetDef(
        binder~,
        ty=_,
        expr~,
        vis=_,
        is_constant=_,
        loc=_,
        attrs=_,
        doc=_,
        is_declare~,
      ) => if !is_declare { analyzer.global_exprs.push((binder.name, expr)) }
      Impl::TopExpr(expr~, is_main~, is_async=_, loc~) => {
        let name = if is_main { "main" } else { "top-level" }
        analyzer.add_function({
          key: analyzer.key_of(unit.pkg, name),
          name,
          aliases: [name, "\{unit.pkg}.\{name}"],
          params: [],
          body: expr,
          loc,
        })
      }
      _ => ()
    }
  }
  ()
}

///|
/// | The name of a type used in a type reference.
fn type_name_of_ref(t : TypeName) -> String {
  match t.name {
    LongIdent::Ident(name~) => name
    LongIdent::Dot(pkg=_, id=name) => name
  }
}

///|
/// | The aliases a function can be called by.
fn Analyzer::aliases_of(
  _ : Analyzer,
  pkg_name : String,
  name : String,
  type_name : String?,
) -> Array[String] {
  let aliases = [name, "\{pkg_name}.\{name}"]
  match type_name {
    Some(tn) => {
      aliases.push("\{tn}.\{name}")
      aliases.push("\{pkg_name}.\{tn}.\{name}")
    }
    None => ()
  }
  aliases
}

///|
/// | The unique key of a function.
fn Analyzer::key_of(_ : Analyzer, pkg_name : String, name : String) -> String {
  "\{pkg_name}.\{name}"
}

///|
/// | Registers a function.
fn Analyzer::add_function(analyzer : Analyzer, f : FunctionInfo) -> Unit {
  let index = analyzer.functions.length()
  analyzer.functions.push(f)
  for alias_name in f.aliases {
    let key = normalize_path(alias_name)
    if !analyzer.index.contains(key) {
      analyzer.index.set(key, index)
    }
  }
  ()
}

///|
/// | Notes a function defined inside another function.
pub fn Analyzer::note_local_function(
  analyzer : Analyzer,
  name : String,
  func : Func,
) -> Unit {
  if !analyzer.local_functions.contains(name) {
    analyzer.local_functions.set(name, func)
  }
  ()
}

///|
/// | Finds the function a call site refers to.
pub fn Analyzer::find_function(
  analyzer : Analyzer,
  candidates : Array[Array[String]],
) -> FunctionInfo? {
  for candidate in candidates {
    let key = normalize_path(candidate.join("."))
    match analyzer.index.get(key) {
      Some(index) => return Some(analyzer.functions[index])
      None => ()
    }
  }
  None
}

///|
/// | The summary of a function.
pub fn Analyzer::summary_of(analyzer : Analyzer, key : String) -> Summary {
  match analyzer.summaries.get(key) {
    Some(s) => s
    None => Summary::empty()
  }
}

///|
/// | The names of the parameters of a function.
pub fn parameter_names(params : @list.List[Parameter]?) -> Array[String] {
  match params {
    Some(list) => parameter_names_of(list)
    None => []
  }
}

///|
/// | The names of the parameters of a function.
pub fn parameter_names_of(params : @list.List[Parameter]) -> Array[String] {
  let names : Array[String] = []
  for param in params {
    match param {
      Parameter::DiscardPositional(ty=_, loc=_) => names.push("_")
      Parameter::Positional(binder~, ty=_) => names.push(binder.name)
      Parameter::Labelled(binder~, ty=_) => names.push(binder.name)
      Parameter::Optional(binder~, default=_, ty=_) => names.push(binder.name)
      Parameter::QuestionOptional(binder~, ty=_) => names.push(binder.name)
    }
  }
  names
}
