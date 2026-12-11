///|
/// | The owner of a projection: whose field the returned value is.
#derive(Eq, Compare)
pub(all) enum ProjectionOwner {
  /// | The receiver of the method.
  Receiver
  /// | The parameter with this index.
  Param(Int32)
}

///|
/// | A projection of a summary: the returned value is the field with the
/// | given path of the receiver, or of a parameter.
#derive(Eq, Compare)
pub(all) struct Projection {
  owner : ProjectionOwner
  path : String
}

///|
/// | The taint of one field of a record.
#derive(Eq, Compare)
pub(all) struct FieldTaint {
  name : String
  taint : TaintInfo
}

///|
/// | A taint summary of a function: the parameters whose taint reaches the
/// | return value, plus the taint the return value carries whatever the
/// | arguments are.
///
/// | A summary that describes a record says more: the taint of every field of
/// | that record, and the fields the returned value is a projection of. The
/// | summary of a function that returns a record says that the taint of the
/// | record is the taint of its fields, and the summary of a method that
/// | returns one field of its receiver says that the returned value is that
/// | field. Without that, a field that holds a fixed text carries the taint
/// | of the whole record.
#derive(Eq, Compare)
pub(all) struct Summary {
  taint_params : Array[Int32]
  return_taint : TaintInfo
  /// | The taint of every field of the returned record.
  field_taints : Array[FieldTaint]
  /// | The fields the returned value is a projection of.
  projections : Array[Projection]
}

///|
/// | Merges two summaries of the same function into one that knows everything
/// | that either of them knows.
///
/// | A summary is what the analyser knows about a function, and what it knows
/// | only grows: a flow that was seen in one round of the fixpoint is a flow
/// | that happened, and the round that follows does not make it untrue. So the
/// | merge keeps the marks, the parameters, the fields and the projections of
/// | both, and the fixpoint over it converges.
pub fn Summary::merge(old : Summary, new : Summary) -> Summary {
  {
    taint_params: merge_indices(old.taint_params, new.taint_params),
    return_taint: @taint.TaintInfo::union(old.return_taint, new.return_taint),
    field_taints: merge_field_taints(old.field_taints, new.field_taints),
    projections: merge_projections(old.projections, new.projections),
  }
}

///|
/// | Merges two lists of indices, keeping the order of the first one.
fn merge_indices(old : Array[Int32], new : Array[Int32]) -> Array[Int32] {
  let out = old.copy()
  for index in new {
    if !out.contains(index) {
      out.push(index)
    }
  }
  out
}

///|
/// | Merges two lists of projections, keeping the order of the first one.
fn merge_projections(
  old : Array[Projection],
  new : Array[Projection],
) -> Array[Projection] {
  let out = old.copy()
  for projection in new {
    if !out.contains(projection) {
      out.push(projection)
    }
  }
  out
}

///|
/// | Merges two lists of field taints: the taint of a field that both know
/// | about is the taint of both.
fn merge_field_taints(
  old : Array[FieldTaint],
  new : Array[FieldTaint],
) -> Array[FieldTaint] {
  let out = old.copy()
  for field in new {
    let mut merged = false
    for i in 0..<out.length() {
      if out[i].name == field.name {
        out[i] = {
          name: field.name,
          taint: @taint.TaintInfo::union(out[i].taint, field.taint),
        }
        merged = true
      }
    }
    if !merged {
      out.push(field)
    }
  }
  out
}

///|
/// | An empty summary.
pub fn Summary::empty() -> Summary {
  {
    taint_params: [],
    return_taint: TaintInfo::empty(),
    field_taints: [],
    projections: [],
  }
}

///|
/// | A function or method found in the analysed code.
pub(all) struct FunctionInfo {
  /// | Unique key of the function, e.g. `pkg.run` or `pkg.Config::run`.
  key : String
  /// | Human readable name.
  name : String
  /// | Every name the function can be called by.
  aliases : Array[String]
  /// | Names of the parameters, in positional order.
  params : Array[String]
  /// | The body of the function.
  body : Expr
  /// | Where the function is declared.
  loc : Location
  /// | The type of the receiver, when the function is a method.
  self_ty : String?
  /// | The name of the function with the name of its package: the functions
  /// | of one package that have the same name are the ones a call that
  /// | names a function without its type can mean.
  short_key : String
}

///|
/// | A chunk of analysed code: the implementations of one package.
pub(all) struct CodeUnit {
  /// | Name of the package the code belongs to.
  pkg : String
  /// | Path of the file the code comes from.
  file : String
  /// | The top level items of the file.
  impls : @list.List[Impl]
}

///|
/// | A taint flow that reaches a dangerous sink.
pub(all) struct Finding {
  /// | The pattern of the sink that was reached.
  sink : String
  /// | The category of the sink, e.g. `sql` or `command`.
  sink_label : String
  /// | How dangerous the sink is.
  severity : Severity
  /// | Where the sink is called.
  loc : Location
  /// | Index of the offending argument.
  argument : Int32
  /// | The taint labels that reached the sink.
  taints : Array[TaintMark]
  /// | The locations the taint travelled through.
  steps : Array[Location]
  /// | The function the sink is called from.
  function : String
}

///|
/// | Normalises a dotted path so that `pkg.Type::method` and `pkg.Type.method`
/// share the same key.
pub fn normalize_path(path : String) -> String {
  let segments = @taint.split_path(path)
  let builder = StringBuilder()
  for i in 0..<segments.length() {
    if i > 0 {
      builder.write_string(".")
    }
    builder.write_string(segments[i])
  }
  builder.to_string()
}

///|
/// | The name of a variable reference.
pub fn var_name(v : Var) -> String {
  match v.name {
    LongIdent::Ident(name~) => name
    LongIdent::Dot(pkg~, id=name) => "\{pkg}.\{name}"
  }
}

///|
/// | The name of a type, when it can be derived from the type expression.
pub fn type_name_of(t : Type) -> String? {
  match t {
    Type::Name(constr_id=cid, tys=_, loc=_) =>
      match cid.id {
        LongIdent::Ident(name~) => Some(name)
        LongIdent::Dot(pkg=_, id=name) => Some(name)
      }
    _ => None
  }
}

///|
/// | The taint environment of a function: the taint of every variable that is
/// currently in scope, together with the body of every closure that is in
/// scope.
pub(all) struct Env {
  vars : Map[String, TaintInfo]
  closures : Map[String, Func]
}

///|
/// | A fresh environment.
pub fn Env::new() -> Env {
  { vars: Map([]), closures: Map([]), }
}

///|
/// | The taint of a variable, empty when the variable is unknown.
pub fn Env::get(env : Env, name : String) -> TaintInfo {
  match env.vars.get(name) {
    Some(t) => t
    None => TaintInfo::empty()
  }
}

///|
/// | Records the taint of a variable.
pub fn Env::set(env : Env, name : String, taint : TaintInfo) -> Unit {
  env.vars.set(name, taint)
}

///|
/// | Whether the environment knows a name. A name that is known can hold no
/// | taint at all, which is a different thing from a name that is unknown.
pub fn Env::has(env : Env, name : String) -> Bool {
  env.vars.contains(name)
}

///|
/// | An independent copy of the environment.
pub fn Env::copy(env : Env) -> Env {
  { vars: env.vars.copy(), closures: env.closures.copy(), }
}

///|
/// | Merges two environments, keeping every taint seen in either of them.
pub fn Env::merge(a : Env, b : Env) -> Env {
  let out = Env::new()
  a.vars.each(fn(k, v) { out.vars.set(k, v) })
  b.vars.each(fn(k, v) {
    match out.vars.get(k) {
      Some(existing) => out.vars.set(k, TaintInfo::union(existing, v))
      None => out.vars.set(k, v)
    }
  })
  a.closures.each(fn(k, v) { out.closures.set(k, v) })
  b.closures.each(fn(k, v) {
    match out.closures.get(k) {
      Some(_) => ()
      None => out.closures.set(k, v)
    }
  })
  out
}
