///|
/// | The analyser: it knows every function of the analysed code, the taint
/// summary of each of them and the rules that drive the analysis.
pub(all) struct Analyzer {
  policy : Policy
  functions : Array[FunctionInfo]
  index : Map[String, Int32]
  /// | The functions of every package that have the same short name.
  groups : Map[String, Array[Int32]]
  globals : Map[String, TaintInfo]
  summaries : Map[String, Summary]
  local_functions : Map[String, Func]
  global_exprs : Array[(String, Expr)]
  /// | The expression of every interpolated source that has been parsed, by the
  /// | place the interpolation has in its file.
  interp_cache : Map[String, Expr]
}

///|
/// | Creates an analyser for the given units.
pub fn Analyzer::new(units : Array[CodeUnit], policy : Policy) -> Analyzer {
  let analyzer = {
    policy,
    functions: [],
    index: Map([]),
    groups: Map([]),
    globals: Map([]),
    interp_cache: Map([]),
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
              key: analyzer.key_of(
                unit.pkg,
                qualified_name(type_name, fun_decl.name.name),
              ),
              short_key: analyzer.key_of(unit.pkg, fun_decl.name.name),
              name: fun_decl.name.name,
              aliases: analyzer.aliases_of(
                unit.pkg,
                fun_decl.name.name,
                type_name,
              ),
              params: parameter_names(fun_decl.decl_params),
              body,
              self_ty: receiver_type_of(fun_decl.decl_params, type_name),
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
              key: analyzer.key_of(
                unit.pkg,
                qualified_name(type_name, method_name.name),
              ),
              short_key: analyzer.key_of(unit.pkg, method_name.name),
              name: method_name.name,
              aliases: analyzer.aliases_of(
                unit.pkg,
                method_name.name,
                type_name,
              ),
              params: parameter_names_of(params),
              body: expr,
              self_ty: receiver_type_of(Some(params), type_name),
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
          short_key: analyzer.key_of(unit.pkg, view_func_name.name),
          name: view_func_name.name,
          aliases: analyzer.aliases_of(unit.pkg, view_func_name.name, None),
          params: parameter_names_of(parameters),
          body,
          self_ty: None,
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
          short_key: analyzer.key_of(unit.pkg, name),
          name,
          aliases: [name, "\{unit.pkg}.\{name}"],
          params: [],
          body: expr,
          self_ty: None,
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
  match analyzer.groups.get(f.short_key) {
    Some(list) => {
      let updated = list.copy()
      updated.push(index)
      analyzer.groups.set(f.short_key, updated)
    }
    None => analyzer.groups.set(f.short_key, [index])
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
  match analyzer.find_callees(candidates) {
    Some(callees) => Some(callees[0])
    None => None
  }
}

///|
/// | The functions a call site can mean. The first one is the callee the
/// | analysis uses; the others are the functions of the same package with
/// | the same short name, which a call that names the function without its
/// | type can mean. The taint of the arguments of such a call reaches all
/// | of them, because the analyser cannot tell which one is called.
pub fn Analyzer::find_callees(
  analyzer : Analyzer,
  candidates : Array[Array[String]],
) -> Array[FunctionInfo]? {
  for i in 0..<candidates.length() {
    let candidate = candidates[i]
    let key = normalize_path(candidate.join("."))
    match analyzer.index.get(key) {
      Some(index) => {
        let callee = analyzer.functions[index]
        // The last candidate is the name without the package and without
        // the type: a call that means it can mean every function of that
        // name in the package of the callee.
        if i + 1 == candidates.length() {
          match analyzer.groups.get(callee.short_key) {
            Some(list) => {
              let out : Array[FunctionInfo] = []
              for group_index in list {
                out.push(analyzer.functions[group_index])
              }
              return Some(out)
            }
            None => return Some([callee])
          }
        }
        return Some([callee])
      }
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
/// | The type of the receiver of a function that is declared as a
/// | method: a top level function whose first parameter is the receiver.
fn receiver_type_of(
  params : @list.List[Parameter]?,
  type_name : String?,
) -> String? {
  let names = parameter_names(params)
  if !names.is_empty() && names[0] == "self" {
    type_name
  } else {
    None
  }
}

///|
/// | The name of a function with the name of the type it belongs to: two
/// | functions of one package can have the same name and belong to
/// | different types, and the key of a function has to tell them apart.
/// | The key of a function is what its summary is filed under, and a
/// | summary that belongs to another function is a summary of the wrong
/// | function.
fn qualified_name(type_name : String?, name : String) -> String {
  match type_name {
    Some(tn) => "\{tn}.\{name}"
    None => name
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
