///|
/// | The state of one analysis of one function body.
pub(all) struct Ctx {
  analyzer : Analyzer
  mut env : Env
  mut findings : Array[Finding]
  mut return_taint : TaintInfo
  mut injections : Array[Injection]
  mut current : String
  /// | The key of the function that is analysed, to tell a call to it from a
  /// | call to another function of the same name.
  current_key : String
  closure_depth : Int32
  in_progress : Array[String]
  /// | The taints that left a loop through `break`, each with the name of
  /// | the loop it targets; the name is empty for an unlabelled `break`.
  mut breaks : Array[(String, TaintInfo)]
  /// | The taints of the values that were raised and are not handled yet.
  mut raises : Array[TaintInfo]
  /// | The taint of every field of the record that the function returns.
  mut return_fields : Array[FieldTaint]
  /// | The taint of every field of the record that the last call returned.
  mut call_fields : Array[FieldTaint]
  /// | The taint of every field of the last record that was built.
  mut last_record_fields : Array[FieldTaint]
}

///|
/// | A tainted value that is handed over to a parameter of a known function.
pub(all) struct Injection {
  callee : String
  index : Int32
  taint : TaintInfo
}

///|
/// | The prefix used by the symbolic labels the summary computation relies
/// on.
pub const SYMBOLIC_PREFIX : String = "@@param:"

///|
/// | The prefix used by the symbolic labels that name the receiver of a
/// | method.
pub const SYMBOLIC_SELF_PREFIX : String = "@@self"

///|
/// | The deepest path of fields that a summary names. A path that is deeper
/// | is not named: the value is read as the record reads.
/// |
/// | A summary names one field of its owner, and that is what keeps the
/// | summary of a function that calls itself from growing without end: every
/// | round of the summary computation would add one segment to the path, and
/// | the taint of a value that carries many paths is many marks to merge.
pub const MAX_PROJECTION_DEPTH : Int32 = 1

///|
/// | The symbolic label of a value that a summary describes: the owner it
/// | belongs to and the path of the field that is read out of it.
pub fn symbolic_label(owner : ProjectionOwner, path : String) -> String {
  let head = match owner {
    ProjectionOwner::Receiver => SYMBOLIC_SELF_PREFIX
    ProjectionOwner::Param(i) => "\{SYMBOLIC_PREFIX}\{i}"
  }
  if path == "" {
    head
  } else {
    "\{head}.\{path}"
  }
}

///|
/// | The owner a symbolic label names.
fn symbolic_owner(text : String) -> ProjectionOwner? {
  if text == "self" {
    return Some(ProjectionOwner::Receiver)
  }
  let mut value = 0
  let mut digits = 0
  for c in text.iter() {
    if c >= '0' && c <= '9' {
      value = value * 10 + (c.to_int() - '0'.to_int())
      digits = digits + 1
    } else {
      return None
    }
  }
  if digits == 0 {
    None
  } else {
    Some(ProjectionOwner::Param(value))
  }
}

///|
/// | Reads a symbolic label: the owner it names and the path of the field
/// | that is read out of it.
pub fn parse_symbolic(label : String) -> (ProjectionOwner, String)? {
  if label.has_prefix(SYMBOLIC_PREFIX) {
    let rest = label[SYMBOLIC_PREFIX.length():].to_owned()
    match rest.find(".") {
      Some(i) =>
        match symbolic_owner(rest[:i].to_owned()) {
          Some(owner) => Some((owner, rest[i + 1:].to_owned()))
          None => None
        }
      None =>
        match symbolic_owner(rest) {
          Some(owner) => Some((owner, ""))
          None => None
        }
    }
  } else if label.has_prefix(SYMBOLIC_SELF_PREFIX) {
    let rest = label[SYMBOLIC_SELF_PREFIX.length():].to_owned()
    if rest == "" {
      Some((ProjectionOwner::Receiver, ""))
    } else if rest.has_prefix(".") {
      Some((ProjectionOwner::Receiver, rest[1:].to_owned()))
    } else {
      None
    }
  } else {
    None
  }
}

///|
/// | The names a call site can be matched against, from the most specific to
/// the least specific.
pub fn callee_candidates(e : Expr) -> Array[Array[String]] {
  match e {
    Ident(id~, loc=_) =>
      match id.name {
        LongIdent::Ident(name~) => [[name]]
        LongIdent::Dot(pkg~, id=name) => [[pkg, name], [name]]
      }
    Method(type_name~, method_name~, loc=_) => {
      let method_value = method_name.name
      match type_name.name {
        LongIdent::Ident(name~) => [[name, method_value], [method_value]]
        LongIdent::Dot(pkg~, id=name) =>
          [[pkg, name, method_value], [name, method_value], [method_value]]
      }
    }
    Field(record=_, accessor~, loc=_) =>
      match accessor {
        Accessor::Label(label) => [[label.name]]
        _ => []
      }
    _ => []
  }
}

///|
/// | The names a method call site can be matched against, from the most
/// | specific to the least specific. The receiver keeps its own name, so
/// | `fs.remove(p)` offers `fs.remove` and not only `remove`: the import
/// | syntax that is used today writes a package call exactly like a method
/// | call, and without the receiver a qualified rule could never match it.
pub fn dot_candidates(
  receiver : Expr,
  method_value : String,
) -> Array[Array[String]] {
  match receiver_path(receiver) {
    Some(path) => path_candidates(path, method_value)
    None => [[method_value]]
  }
}

///|
/// | The path of a receiver that is a path of names: `@stdio.stdout.text` is
/// | the path `stdio.stdout.text`, and `out` is the path `out`. A receiver
/// | that is anything else -- a call, a field of a call -- has no path.
fn receiver_path(receiver : Expr) -> Array[String]? {
  match receiver {
    Ident(id~, loc=_) =>
      match id.name {
        LongIdent::Ident(name~) => Some([name])
        LongIdent::Dot(pkg~, id=name) => Some([pkg, name])
      }
    Field(record~, accessor~, loc=_) =>
      match accessor {
        Accessor::Label(label) =>
          match receiver_path(record) {
            Some(path) => {
              let out = path.copy()
              out.push(label.name)
              Some(out)
            }
            None => None
          }
        _ => None
      }
    _ => None
  }
}

///|
/// | The candidates of a call whose receiver is a path of names: the whole
/// | path with the name of the method, then the path without its first
/// | segment, and so on, and the name of the method alone.
fn path_candidates(
  path : Array[String],
  method_value : String,
) -> Array[Array[String]] {
  let out : Array[Array[String]] = []
  let mut start = 0
  while start < path.length() {
    let candidate = path[start:].to_owned()
    candidate.push(method_value)
    out.push(candidate)
    start = start + 1
  }
  out.push([method_value])
  out
}

///|
/// | The deepest nesting of closures that is analysed. A closure that calls
/// | itself would otherwise be analysed forever, so the nesting is bounded.
pub const MAX_CLOSURE_DEPTH : Int32 = 8

///|
/// | The key that tells one closure from another. The place where the closure
/// | is written tells them apart.
fn closure_key(func : Func) -> String {
  "\{func.loc}"
}

///|
/// | Analyses the body of a closure in a context of its own. The variables of
/// | the enclosing scope are visible, and the parameters of the closure are
/// | bound to the given taints: they are empty where the closure is written,
/// | because nothing is known about them yet.
fn Ctx::eval_closure(
  ctx : Ctx,
  func : Func,
  args : Array[TaintInfo],
) -> TaintInfo {
  let key = closure_key(func)
  // A closure that is already being analysed is a recursive one. Analysing it
  // again would never end, so it is left alone.
  if ctx.in_progress.contains(key) {
    return TaintInfo::empty()
  }
  let chain = ctx.in_progress.copy()
  chain.push(key)
  let nested = {
    analyzer: ctx.analyzer,
    env: Env::copy(ctx.env),
    findings: [],
    return_taint: TaintInfo::empty(),
    injections: [],
    current: ctx.current,
    current_key: ctx.current_key,
    closure_depth: ctx.closure_depth + 1,
    in_progress: chain,
    breaks: [],
    raises: [],
    return_fields: [],
    call_fields: [],
    last_record_fields: [],
  }
  let mut index = 0
  for param in func.parameters {
    let taint = if index < args.length() {
      args[index]
    } else {
      TaintInfo::empty()
    }
    match param {
      Parameter::DiscardPositional(ty=_, loc=_) => ()
      Parameter::Positional(binder~, ty=_) =>
        Env::set(nested.env, binder.name, taint)
      Parameter::Labelled(binder~, ty=_) =>
        Env::set(nested.env, binder.name, taint)
      Parameter::Optional(binder~, default=_, ty=_) =>
        Env::set(nested.env, binder.name, taint)
      Parameter::QuestionOptional(binder~, ty=_) =>
        Env::set(nested.env, binder.name, taint)
    }
    index = index + 1
  }
  let taint = nested.eval(func.body)
  nested.return_taint = TaintInfo::union(nested.return_taint, taint)
  for finding in nested.findings {
    ctx.findings.push(finding)
  }
  for injection in nested.injections {
    ctx.injections.push(injection)
  }
  // A value a closure raises leaves the closure, so the handler of the
  // caller can see it.
  for raised in nested.raises {
    ctx.raises.push(raised)
  }
  TaintInfo::union(taint, nested.return_taint)
}

///|
/// | The closure a call site refers to, when the callee is a closure that is
/// | in scope.
fn Ctx::closure_of(ctx : Ctx, func : Expr) -> Func? {
  match func {
    Ident(id~, loc=_) =>
      match id.name {
        LongIdent::Ident(name~) => ctx.env.closures.get(name)
        LongIdent::Dot(pkg~, id=name) => ctx.env.closures.get("\{pkg}.\{name}")
      }
    _ => None
  }
}

///|
/// | The union of every taint of a list.
fn union_all(taints : Array[TaintInfo]) -> TaintInfo {
  let mut result = TaintInfo::empty()
  for taint in taints {
    result = TaintInfo::union(result, taint)
  }
  result
}

///|
/// | The name of the loop a `break` has to name to target it.
fn label_name(label : Label?) -> String? {
  match label {
    Some(l) => Some(l.name)
    None => None
  }
}

///|
/// | Collects the taints that left the body of a loop through `break`. The
/// | ones that name another loop stay in place, so that the loop they target
/// | can collect them.
fn Ctx::take_breaks(ctx : Ctx, mark : Int32, label : String?) -> TaintInfo {
  let mut result = TaintInfo::empty()
  let kept : Array[(String, TaintInfo)] = []
  let mut index = mark
  while index < ctx.breaks.length() {
    let (key, taint) = ctx.breaks[index]
    let mine = match label {
      Some(name) => key == name
      None => key == ""
    }
    if mine {
      result = TaintInfo::union(result, taint)
    } else {
      kept.push((key, taint))
    }
    index = index + 1
  }
  let rest : Array[(String, TaintInfo)] = []
  for i in 0..<mark {
    rest.push(ctx.breaks[i])
  }
  for entry in kept {
    rest.push(entry)
  }
  ctx.breaks = rest
  result
}

///|
fn taint_of_args(args : @list.List[Argument], ctx : Ctx) -> Array[TaintInfo] {
  let out : Array[TaintInfo] = []
  for arg in args {
    out.push(ctx.eval(arg.value))
  }
  out
}

///|
/// | Records a finding when a tainted value reaches a sink.
fn report_sink(
  ctx : Ctx,
  sink : SinkSpec,
  arg_taints : Array[TaintInfo],
  loc : Location,
  receiver : TaintInfo?,
) -> Unit {
  let indices = if sink.args.is_empty() {
    let all : Array[Int32] = []
    for i in 0..<arg_taints.length() {
      all.push(i)
    }
    all
  } else {
    sink.args
  }
  for i in indices {
    if i >= 0 && i < arg_taints.length() {
      let taint = arg_taints[i]
      let marks = concrete_marks(taint.marks)
      if !marks.is_empty() {
        ctx.findings.push({
          sink: sink.pattern,
          sink_label: sink.label,
          severity: sink.severity,
          loc,
          argument: i,
          taints: marks,
          steps: taint.steps.copy(),
          function: ctx.current,
        })
      }
    }
  }
  match receiver {
    Some(taint) =>
      if !taint.is_empty() && sink.args.is_empty() {
        let marks = concrete_marks(taint.marks)
        if !marks.is_empty() {
          ctx.findings.push({
            sink: sink.pattern,
            sink_label: sink.label,
            severity: sink.severity,
            loc,
            argument: -1,
            taints: marks,
            steps: taint.steps.copy(),
            function: ctx.current,
          })
        }
      }
    None => ()
  }
}

///|
/// | Evaluates a call expression: it looks for sources, sinks and sanitizers,
/// applies the summary of the callee and returns the taint of the result.
fn Ctx::eval_apply(
  ctx : Ctx,
  func : Expr,
  args : @list.List[Argument],
  loc : Location,
) -> TaintInfo {
  let func_taint = ctx.eval(func)
  let arg_taints = taint_of_args(args, ctx)
  let candidates = callee_candidates(func)
  let callees = ctx.analyzer.find_callees(candidates)
  let callee = match callees {
    Some(list) => Some(list[0])
    None => None
  }
  // A call that returns a record keeps the taint of every field of that
  // record apart: the summary of the callee says which field carries which
  // taint.
  ctx.call_fields = []
  match callee {
    Some(f) => {
      let summary = ctx.analyzer.summary_of(f.key)
      if !summary.field_taints.is_empty() {
        let arg_exprs = argument_exprs(args)
        let fields : Array[FieldTaint] = []
        for ft in summary.field_taints {
          fields.push({
            name: ft.name,
            taint: resolve_symbolic(ctx, ft.taint, arg_taints, arg_exprs),
          })
        }
        ctx.call_fields = fields
      }
    }
    None => ()
  }
  // A tainted argument of a known function taints the matching parameter.
  // A call whose name is shared by several functions of the package can mean
  // any of them, so the taint of its arguments reaches every one of them.
  match callees {
    Some(list) =>
      for f in list {
        for i in 0..<arg_taints.length() {
          if !arg_taints[i].is_empty() {
            ctx.injections.push({
              callee: f.key,
              index: i,
              taint: arg_taints[i].with_step(loc),
            })
          }
        }
      }
    None => ()
  }
  // A sink is reported whatever the result of the call is.
  match ctx.analyzer.policy.sink_for(candidates) {
    Some(sink) => report_sink(ctx, sink, arg_taints, loc, None)
    None => ()
  }
  let mut result = ctx.result_taint(
    candidates, callee, arg_taints, arg_taints, loc,
  )
  // A method that is called with its receiver written out -- `Type::method(r)`
  // -- is a call whose first argument is the receiver, and the summary of the
  // method says that its result is the field of that receiver. The taint of
  // the field reaches the sink through the call and not through the receiver.
  match callee {
    Some(f) => {
      let summary = ctx.analyzer.summary_of(f.key)
      if f.key != ctx.current_key && !summary.projections.is_empty() {
        let arg_exprs = argument_exprs(args)
        if !arg_exprs.is_empty() {
          for projection in summary.projections {
            result = TaintInfo::union(
              result,
              ctx.resolve_projection(
                projection,
                arg_exprs[0],
                arg_taints[0],
                arg_taints,
                arg_exprs,
              ),
            )
          }
        }
      }
    }
    None => ()
  }
  // A closure that is called by name is analysed with the taint of the
  // arguments it receives, so that a value that enters the closure through
  // one of its parameters reaches a sink inside it.
  let closure_taint = match ctx.closure_of(func) {
    Some(closure) =>
      if ctx.closure_depth < MAX_CLOSURE_DEPTH {
        ctx.eval_closure(closure, arg_taints)
      } else {
        TaintInfo::empty()
      }
    None => TaintInfo::empty()
  }
  TaintInfo::union(TaintInfo::union(result, closure_taint), func_taint)
}

///|
/// | The taint of the value produced by a call.
fn Ctx::result_taint(
  ctx : Ctx,
  candidates : Array[Array[String]],
  callee : FunctionInfo?,
  arg_taints : Array[TaintInfo],
  param_taints : Array[TaintInfo],
  loc : Location,
) -> TaintInfo {
  let mut result = TaintInfo::empty()
  match ctx.analyzer.policy.source_for(candidates) {
    Some(label) =>
      result = TaintInfo::union(result, TaintInfo::single(label, loc))
    None =>
      match ctx.analyzer.policy.sanitizer_for(candidates) {
        Some(sanitizer) => {
          let first = if arg_taints.is_empty() {
            TaintInfo::empty()
          } else {
            arg_taints[0]
          }
          result = if sanitizer.clears.is_empty() {
            TaintInfo::empty()
          } else {
            first.without_labels(sanitizer.clears)
          }
        }
        None =>
          match callee {
            Some(f) => {
              let summary = ctx.analyzer.summary_of(f.key)
              for i in summary.taint_params {
                if i >= 0 && i < param_taints.length() {
                  result = TaintInfo::union(result, param_taints[i])
                }
              }
              result = TaintInfo::union(result, summary.return_taint)
            }
            None =>
              if ctx.analyzer.policy.propagate_args_to_result {
                for taint in arg_taints {
                  result = TaintInfo::union(result, taint)
                }
              }
          }
      }
  }
  result
}

///|
/// | Evaluates a method call. The receiver is checked as well when the sink
/// does not restrict the arguments it cares about.
fn Ctx::eval_dot_apply(
  ctx : Ctx,
  receiver : Expr,
  method_name : Label,
  args : @list.List[Argument],
  loc : Location,
) -> TaintInfo {
  let receiver_taint = ctx.eval(receiver)
  let arg_taints = taint_of_args(args, ctx)
  let candidates = dot_candidates(receiver, method_name.name)
  let callees = ctx.analyzer.find_callees(candidates)
  let callee = match callees {
    Some(list) => Some(list[0])
    None => None
  }
  // The receiver of a method is its first parameter, so the taint of the
  // receiver and the taint of the arguments are numbered the way the
  // parameters of the callee are numbered. A function that has no receiver
  // is numbered without one.
  let has_receiver = match callee {
    Some(f) =>
      match f.self_ty {
        Some(_) => true
        None => false
      }
    None => false
  }
  let param_taints : Array[TaintInfo] = []
  if has_receiver {
    param_taints.push(receiver_taint)
  }
  for taint in arg_taints {
    param_taints.push(taint)
  }
  // The receiver of a method is its first parameter, so the taint of the
  // receiver taints that parameter, and the arguments of the call are the
  // parameters that follow it. A call whose name is shared by several
  // functions of the package can mean any of them, so the taint reaches
  // every one of them.
  match callees {
    Some(list) =>
      for f in list {
        let member_has_receiver = match f.self_ty {
          Some(_) => true
          None => false
        }
        if member_has_receiver && !receiver_taint.is_empty() {
          ctx.injections.push({
            callee: f.key,
            index: 0,
            taint: receiver_taint.with_step(loc),
          })
        }
        for i in 0..<arg_taints.length() {
          if !arg_taints[i].is_empty() {
            ctx.injections.push({
              callee: f.key,
              index: if member_has_receiver {
                i + 1
              } else {
                i
              },
              taint: arg_taints[i].with_step(loc),
            })
          }
        }
      }
    None => ()
  }
  match ctx.analyzer.policy.sink_for(candidates) {
    Some(sink) => report_sink(ctx, sink, arg_taints, loc, Some(receiver_taint))
    None => ()
  }
  // A method that stores a value in its receiver keeps the taint of that
  // value: whatever is read out of the receiver afterwards carries it.
  if ctx.analyzer.policy.is_mutator(method_name.name) {
    for taint in arg_taints {
      if !taint.is_empty() {
        ctx.taint_receiver(receiver, taint.with_step(loc))
      }
    }
  }
  let mut result = ctx.result_taint(
    candidates, callee, arg_taints, param_taints, loc,
  )
  // A method that returns one field of its receiver returns that field and
  // not the receiver: the taint of the receiver reaches the sink through
  // the field, not through the method call.
  let mut with_receiver = true
  match callee {
    Some(f) => {
      let summary = ctx.analyzer.summary_of(f.key)
      // A function that calls itself has no summary that stays the same: the
      // path of the field it names grows in every round of the summary
      // computation, and the summary never settles. The result of such a
      // call is read as the receiver reads.
      if f.key != ctx.current_key && !summary.projections.is_empty() {
        with_receiver = false
        let arg_exprs = argument_exprs(args)
        let param_exprs : Array[Expr] = []
        if has_receiver {
          param_exprs.push(receiver)
        }
        for expr in arg_exprs {
          param_exprs.push(expr)
        }
        for projection in summary.projections {
          result = TaintInfo::union(
            result,
            ctx.resolve_projection(
              projection, receiver, receiver_taint, param_taints, param_exprs,
            ),
          )
        }
      }
    }
    None => ()
  }
  if with_receiver {
    result = TaintInfo::union(result, receiver_taint)
  }
  result
}

///|
/// | Evaluates an expression and returns the taint it carries.
pub fn Ctx::eval(ctx : Ctx, e : Expr) -> TaintInfo {
  match e {
    Apply(func~, args~, loc~) => ctx.eval_apply(func, args, loc)
    DotApply(
      self=receiver,
      method_name=method_value,
      args~,
      return_self=_,
      loc~,
    ) => ctx.eval_dot_apply(receiver, method_value, args, loc)
    Ident(id~, loc=_) => ctx.lookup_var(id)
    Constant(c=_, loc=_) => TaintInfo::empty()
    Interp(elems~, loc=_) => ctx.eval_interp(elems)
    BytesInterp(elems~, loc=_) => ctx.eval_interp(elems)
    MultilineString(elems~, loc=_) => {
      let mut result = TaintInfo::empty()
      for elem in elems {
        match elem {
          MultilineStringElem::String(_) => ()
          MultilineStringElem::Interp(interps) =>
            result = TaintInfo::union(result, ctx.eval_interp(interps))
        }
      }
      result
    }
    Infix(op=_, lhs~, rhs~, loc=_) =>
      TaintInfo::union(ctx.eval(lhs), ctx.eval(rhs))
    Unary(op=_, expr~, loc=_) => ctx.eval(expr)
    Array(exprs~, is_iter=_, loc=_) => {
      let mut result = TaintInfo::empty()
      for expr in exprs {
        result = TaintInfo::union(result, ctx.eval(expr))
      }
      result
    }
    ArraySpread(elems~, is_iter=_, loc=_) => {
      let mut result = TaintInfo::empty()
      for elem in elems {
        match elem {
          SpreadableElem::Regular(expr) =>
            result = TaintInfo::union(result, ctx.eval(expr))
          SpreadableElem::Spread(expr~, loc=_) =>
            result = TaintInfo::union(result, ctx.eval(expr))
        }
      }
      result
    }
    ArrayGet(array~, index~, loc=_) => {
      let array_taint = ctx.eval(array)
      // The index is evaluated for the sinks and the calls it holds; its
      // taint does not reach the element, because the element is one of the
      // values of the array whatever the index is.
      ignore(ctx.eval(index))
      array_taint
    }
    ArrayGetSlice(array~, start_index~, end_index~, index_loc=_, loc=_) => {
      let array_taint = ctx.eval(array)
      match start_index {
        Some(bound) => ignore(ctx.eval(bound))
        None => ()
      }
      match end_index {
        Some(bound) => ignore(ctx.eval(bound))
        None => ()
      }
      array_taint
    }
    ArraySet(array~, index~, value~, loc=_) => {
      let array_taint = ctx.eval(array)
      ignore(ctx.eval(index))
      let value_taint = ctx.eval(value)
      ctx.record_field_taint(array, value_taint)
      TaintInfo::union(array_taint, value_taint)
    }
    ArrayAugmentedSet(op=_, array~, index~, value~, loc=_) => {
      let array_taint = ctx.eval(array)
      ignore(ctx.eval(index))
      let value_taint = ctx.eval(value)
      ctx.record_field_taint(array, value_taint)
      TaintInfo::union(array_taint, value_taint)
    }
    Constraint(expr~, ty=_, loc=_) => ctx.eval(expr)
    Constr(constr=_, loc=_) => TaintInfo::empty()
    LabelledBlock(label=_, body~, loc=_) => ctx.eval(body)
    While(loop_cond~, loop_body~, while_else~, label~, loc=_) => {
      ignore(ctx.eval(loop_cond))
      let saved = ctx.env
      ctx.env = Env::copy(saved)
      let mark = ctx.breaks.length()
      ignore(ctx.eval(loop_body))
      // A `break` that carries a value is the value of the loop.
      let broke = ctx.take_breaks(mark, label_name(label))
      let after = ctx.env
      ctx.env = Env::merge(saved, after)
      match while_else {
        Some(e) => TaintInfo::union(broke, ctx.eval(e))
        None => broke
      }
    }
    Function(func~, loc=_) => ctx.eval_closure(func, [])
    If(cond~, ifso~, ifnot~, loc=_) => {
      ignore(ctx.eval(cond))
      let saved = ctx.env
      ctx.env = Env::copy(saved)
      let then_taint = ctx.eval(ifso)
      let then_env = ctx.env
      ctx.env = Env::copy(saved)
      let else_taint = match ifnot {
        Some(e) => ctx.eval(e)
        None => TaintInfo::empty()
      }
      let else_env = ctx.env
      ctx.env = Env::merge(then_env, else_env)
      TaintInfo::union(then_taint, else_taint)
    }
    Guard(cond~, otherwise~, body~, exclamation=_, guard_loc=_, loc=_) => {
      let cond_taint = ctx.eval(cond)
      match otherwise {
        Some(else_expr) => {
          // The `else` block leaves the function: it returns, raises or
          // breaks. Its value is therefore a return value and never the
          // value of the guard, so it is recorded as one.
          let saved = ctx.env
          ctx.env = Env::copy(saved)
          let else_taint = ctx.eval(else_expr)
          ctx.env = saved
          ctx.return_taint = TaintInfo::union(ctx.return_taint, else_taint)
        }
        None => ()
      }
      TaintInfo::union(cond_taint, ctx.eval(body))
    }
    Is(expr~, pat=_, loc=_) => ctx.eval(expr)
    RegexMatch(expr~, pat=_, bindings~, loc=_) => {
      let taint = ctx.eval(expr)
      // Every group the pattern captures is a piece of the matched value.
      for binding in bindings {
        let (_, binder) = binding
        match binder {
          Some(b) => Env::set(ctx.env, b.name, taint)
          None => ()
        }
      }
      taint
    }
    Defer(expr~, body~, loc=_) =>
      TaintInfo::union(ctx.eval(expr), ctx.eval(body))
    ErrDefer(expr~, body~, loc=_) =>
      TaintInfo::union(ctx.eval(expr), ctx.eval(body))
    LetFn(name~, func~, body~, loc=_) => {
      ctx.analyzer.note_local_function(name.name, func)
      ctx.env = Env::copy(ctx.env)
      Env::set(ctx.env, name.name, TaintInfo::empty())
      ctx.env.closures.set(name.name, func)
      ignore(ctx.eval_closure(func, []))
      ctx.eval(body)
    }
    LetAnd(bindings~, body~, loc=_) => {
      ctx.env = Env::copy(ctx.env)
      // Every function of a `letrec` is registered before any of them is
      // analysed, because they can call each other.
      for binding in bindings {
        let (binder, _, func) = binding
        ctx.analyzer.note_local_function(binder.name, func)
        Env::set(ctx.env, binder.name, TaintInfo::empty())
        ctx.env.closures.set(binder.name, func)
      }
      for binding in bindings {
        let (_, _, func) = binding
        ignore(ctx.eval_closure(func, []))
      }
      ctx.eval(body)
    }
    Let(pattern~, expr~, body~, loc~) => {
      let mut bound = match (pattern, expr) {
        // A record is built field by field, so the taint of every field is
        // kept under the name of that field: a field that holds a fixed text
        // does not carry the taint of a sibling field.
        (Pattern::Var(binder), Record(type_name=_, fields~, trailing=_, loc=_)) => {
          let (result, per_field) = ctx.eval_record_fields(fields)
          for ft in per_field {
            ctx.set_field_taint_of(
              binder.name,
              ft.name,
              ft.taint.with_step(loc),
            )
          }
          ctx.set_explained_taint_of(binder.name, result)
          result.with_step(loc)
        }
        // A call that returns a record keeps the taint of every field of it
        // apart as well: the summary of the callee says which field of the
        // record carries which taint.
        (Pattern::Var(binder), Apply(func=_, args=_, loc=_)) => {
          let taint = ctx.eval(expr).with_step(loc)
          let fields = ctx.call_fields
          ctx.call_fields = []
          if fields.is_empty() {
            taint
          } else {
            let mut explained = TaintInfo::empty()
            for ft in fields {
              ctx.set_field_taint_of(
                binder.name,
                ft.name,
                ft.taint.with_step(loc),
              )
              explained = TaintInfo::union(explained, ft.taint)
            }
            ctx.set_explained_taint_of(binder.name, explained)
            TaintInfo::union(taint, explained).with_step(loc)
          }
        }
        _ => ctx.eval(expr).with_step(loc)
      }
      match (pattern, expr) {
        // A closure is remembered under the name it is bound to, so that a
        // call to it can be analysed with the taint of the arguments it
        // receives. The value of the closure itself stays clean: it is the
        // result of the call that carries the taint.
        (Pattern::Var(binder), Function(func~, loc=_)) => {
          ctx.env.closures.set(binder.name, func)
          bound = TaintInfo::empty()
        }
        // An alias of a closure keeps the body of the closure.
        (Pattern::Var(binder), Ident(id~, loc=_)) => {
          let source = var_name(id)
          match ctx.env.closures.get(source) {
            Some(closure) => ctx.env.closures.set(binder.name, closure)
            None => ()
          }
        }
        _ => ()
      }
      ctx.bind_pattern(pattern, bound)
      ctx.eval(body)
    }
    Sequence(exprs~, last_expr~, loc=_) => {
      for expr in exprs {
        ignore(ctx.eval(expr))
      }
      ctx.eval(last_expr)
    }
    Tuple(exprs~, loc=_) => {
      let mut result = TaintInfo::empty()
      for expr in exprs {
        result = TaintInfo::union(result, ctx.eval(expr))
      }
      result
    }
    Record(type_name=_, fields~, trailing=_, loc=_) => {
      let (result, per_field) = ctx.eval_record_fields(fields)
      ctx.last_record_fields = per_field
      result
    }
    RecordUpdate(type_name=_, record~, fields~, loc=_) => {
      let mut result = ctx.eval(record)
      for field in fields {
        result = TaintInfo::union(result, ctx.eval(field.expr))
      }
      result
    }
    Field(record~, accessor~, loc=_) => {
      let record_taint = ctx.eval(record)
      match accessor {
        Accessor::Label(label) =>
          ctx.field_read_taint(record, label.name, record_taint)
        _ => record_taint
      }
    }
    Method(type_name=_, method_name=_, loc=_) => TaintInfo::empty()
    As(expr~, trait_=_, loc=_) => ctx.eval(expr)
    Mutate(record~, accessor~, field~, augmented_by=_, loc~) => {
      let record_taint = ctx.eval(record)
      let field_taint = ctx.eval(field)
      ctx.record_field_taint(record, field_taint)
      // The field that is written holds the value from now on.
      match accessor {
        Accessor::Label(label) => {
          ctx.set_field_taint(record, label.name, field_taint.with_step(loc))
          ctx.add_explained_taint(record, field_taint)
        }
        _ => ()
      }
      TaintInfo::union(record_taint, field_taint)
    }
    Match(expr~, cases~, match_loc=_, loc=_) => ctx.eval_match(expr, cases)
    LexScan(streaming=_, strategy=_, expr~, match_loc=_, cases~, loc=_) => {
      let scrutinee_taint = ctx.eval(expr)
      let saved = ctx.env
      let mut merged = Env::copy(saved)
      let mut result = TaintInfo::empty()
      for branch in cases {
        ctx.env = Env::copy(saved)
        match branch.pat {
          LexScanCasePattern::Binder(binder) =>
            Env::set(ctx.env, binder.name, scrutinee_taint)
          _ => ()
        }
        for binding in branch.bindings {
          let (_, binder) = binding
          match binder {
            Some(b) => Env::set(ctx.env, b.name, scrutinee_taint)
            None => ()
          }
        }
        result = TaintInfo::union(result, ctx.eval(branch.body))
        merged = Env::merge(merged, ctx.env)
      }
      ctx.env = merged
      result
    }
    LetMut(binder~, ty=_, expr~, body~, loc~) => {
      let taint = match expr {
        // A record is built field by field, so the taint of every field is
        // kept under the name of that field.
        Record(type_name=_, fields~, trailing=_, loc=_) => {
          let (result, per_field) = ctx.eval_record_fields(fields)
          for ft in per_field {
            ctx.set_field_taint_of(
              binder.name,
              ft.name,
              ft.taint.with_step(loc),
            )
          }
          ctx.set_explained_taint_of(binder.name, result)
          result
        }
        // A call that returns a record keeps the taint of every field of it
        // apart as well.
        Apply(func=_, args=_, loc=_) => {
          let taint = ctx.eval(expr)
          let fields = ctx.call_fields
          ctx.call_fields = []
          if fields.is_empty() {
            taint
          } else {
            let mut explained = TaintInfo::empty()
            for ft in fields {
              ctx.set_field_taint_of(
                binder.name,
                ft.name,
                ft.taint.with_step(loc),
              )
              explained = TaintInfo::union(explained, ft.taint)
            }
            ctx.set_explained_taint_of(binder.name, explained)
            TaintInfo::union(taint, explained)
          }
        }
        _ => ctx.eval(expr)
      }
      Env::set(ctx.env, binder.name, taint)
      ctx.eval(body)
    }
    Pipe(lhs~, rhs~, loc=_) => TaintInfo::union(ctx.eval(lhs), ctx.eval(rhs))
    RevPipe(lhs~, rhs~, loc=_) => TaintInfo::union(ctx.eval(lhs), ctx.eval(rhs))
    Assign(var_~, expr~, augmented_by~, loc~) => {
      let taint = ctx.eval(expr)
      let name = var_name(var_)
      let new_taint = match augmented_by {
        Some(_) => TaintInfo::union(Env::get(ctx.env, name), taint)
        None => taint
      }
      Env::set(ctx.env, name, new_taint.with_step(loc))
      // The variable holds something else now, so the taint that was recorded
      // for its fields is not the taint of its fields.
      ctx.mark_record_wide_of(name)
      new_taint
    }
    Hole(loc=_, kind=_) => TaintInfo::empty()
    Return(return_value~, loc=_) => {
      let taint = match return_value {
        Some(value) =>
          match value {
            // A record that is returned keeps the taint of every field of
            // it apart: the summary of the function says which field
            // carries which taint.
            Record(type_name=_, fields~, trailing=_, loc=_) => {
              let (result, per_field) = ctx.eval_record_fields(fields)
              ctx.merge_return_fields(per_field)
              result
            }
            _ => ctx.eval(value)
          }
        None => TaintInfo::empty()
      }
      ctx.return_taint = TaintInfo::union(ctx.return_taint, taint)
      taint
    }
    Raise(err_value~, loc~) => {
      let taint = ctx.eval(err_value)
      // The value that is raised is what a handler binds, so it is kept
      // until a `try` hands it to one of its branches.
      ctx.raises.push(taint.with_step(loc))
      taint
    }
    Quantifier(kind=_, binder=_, binder_ty=_, body~, loc=_) => ctx.eval(body)
    Implies(lhs~, rhs~, loc=_) => TaintInfo::union(ctx.eval(lhs), ctx.eval(rhs))
    ProofAssert(expr~, loc=_) => ctx.eval(expr)
    ProofLet(binder~, expr~, loc=_) => {
      let taint = ctx.eval(expr)
      Env::set(ctx.env, binder.name, taint)
      taint
    }
    Unit(loc=_, faked=_) => TaintInfo::empty()
    Break(arg~, label~, loc~) => {
      let taint = match arg {
        Some(value) => ctx.eval(value)
        None => TaintInfo::empty()
      }
      let key = match label {
        Some(l) => l.name
        None => ""
      }
      ctx.breaks.push((key, taint.with_step(loc)))
      taint
    }
    Continue(args~, label=_, loc=_) => {
      let mut result = TaintInfo::empty()
      for arg in args {
        result = TaintInfo::union(result, ctx.eval(arg))
      }
      result
    }
    For(
      binders~,
      condition~,
      continue_block~,
      body~,
      for_else~,
      where_clause=_,
      label~,
      loc=_,
    ) => {
      for binder in binders {
        let (binder_name, init) = binder
        let taint = ctx.eval(init)
        Env::set(ctx.env, binder_name.name, taint)
      }
      match condition {
        Some(cond) => ignore(ctx.eval(cond))
        None => ()
      }
      for binder in continue_block {
        let (binder_name, init) = binder
        let taint = ctx.eval(init)
        Env::set(ctx.env, binder_name.name, taint)
      }
      let saved = ctx.env
      ctx.env = Env::copy(saved)
      let mark = ctx.breaks.length()
      ignore(ctx.eval(body))
      let broke = ctx.take_breaks(mark, label_name(label))
      let after = ctx.env
      ctx.env = Env::merge(saved, after)
      match for_else {
        Some(e) => TaintInfo::union(broke, ctx.eval(e))
        None => broke
      }
    }
    ForEach(
      patterns~,
      expr~,
      init~,
      continue_block~,
      body~,
      else_block~,
      where_clause=_,
      label~,
      loc=_,
    ) => {
      let taint = ctx.eval(expr)
      for pattern in patterns {
        ctx.bind_pattern(pattern, taint)
      }
      for binder in init {
        let (binder_name, init_expr) = binder
        let init_taint = ctx.eval(init_expr)
        Env::set(ctx.env, binder_name.name, init_taint)
      }
      for binder in continue_block {
        let (binder_name, init_expr) = binder
        let init_taint = ctx.eval(init_expr)
        Env::set(ctx.env, binder_name.name, init_taint)
      }
      let saved = ctx.env
      ctx.env = Env::copy(saved)
      let mark = ctx.breaks.length()
      ignore(ctx.eval(body))
      let broke = ctx.take_breaks(mark, label_name(label))
      let after = ctx.env
      ctx.env = Env::merge(saved, after)
      match else_block {
        Some(e) => TaintInfo::union(broke, ctx.eval(e))
        None => broke
      }
    }
    Try(
      body~,
      catch_=catch_cases,
      try_else~,
      has_try=_,
      try_loc=_,
      catch_loc=_,
      else_loc=_,
      loc=_,
    ) => {
      let saved_raises = ctx.raises
      ctx.raises = []
      let body_taint = ctx.eval(body)
      let raised = union_all(ctx.raises)
      // A value that no branch of this `try` handles reaches a handler
      // further out, so it stays visible there as well.
      let outer = saved_raises
      if !raised.is_empty() {
        outer.push(raised)
      }
      ctx.raises = outer
      let saved = ctx.env
      let mut merged = Env::copy(saved)
      let mut result = body_taint
      let mut handled = false
      for branch in catch_cases {
        handled = true
        ctx.env = Env::copy(saved)
        // The branch binds the value that was raised.
        ctx.bind_pattern(branch.pattern, raised)
        match branch.guard_ {
          Some(guard_cond) => ignore(ctx.eval(guard_cond))
          None => ()
        }
        result = TaintInfo::union(result, ctx.eval(branch.body))
        merged = Env::merge(merged, ctx.env)
      }
      // The `noraise` clauses handle the case in which the body did not
      // raise, so they see the value the body produced.
      match try_else {
        Some(else_cases) =>
          for branch in else_cases {
            ctx.env = Env::copy(saved)
            ctx.bind_pattern(branch.pattern, body_taint)
            match branch.guard_ {
              Some(guard_cond) => ignore(ctx.eval(guard_cond))
              None => ()
            }
            result = TaintInfo::union(result, ctx.eval(branch.body))
            merged = Env::merge(merged, ctx.env)
          }
        None => ()
      }
      ctx.env = merged
      // Without a handler the raised value becomes the result: `try?` turns
      // it into an `Err`.
      if handled {
        result
      } else {
        TaintInfo::union(result, raised)
      }
    }
    ListComprehension(kind~, guard_~, body~, is_iter=_, loc=_) => {
      let mut result = ctx.eval(body)
      match guard_ {
        Some(g) => result = TaintInfo::union(result, ctx.eval(g))
        None => ()
      }
      match kind {
        ListComprehensionKind::Foreach(patterns~, expr~, init~, continue_block~) => {
          let taint = ctx.eval(expr)
          for pattern in patterns {
            ctx.bind_pattern(pattern, taint)
          }
          for binder in init {
            let (binder_name, init_expr) = binder
            Env::set(ctx.env, binder_name.name, ctx.eval(init_expr))
          }
          for binder in continue_block {
            let (binder_name, init_expr) = binder
            Env::set(ctx.env, binder_name.name, ctx.eval(init_expr))
          }
        }
        ListComprehensionKind::For(
          binders~,
          condition~,
          continue_block~,
          for_loc=_,
        ) => {
          for binder in binders {
            let (binder_name, init) = binder
            Env::set(ctx.env, binder_name.name, ctx.eval(init))
          }
          match condition {
            Some(cond) => ignore(ctx.eval(cond))
            None => ()
          }
          for binder in continue_block {
            let (binder_name, init) = binder
            Env::set(ctx.env, binder_name.name, ctx.eval(init))
          }
        }
      }
      result
    }
    TryOperator(body~, kind=_, try_loc=_, loc=_) => {
      let saved_raises = ctx.raises
      ctx.raises = []
      let body_taint = ctx.eval(body)
      let raised = union_all(ctx.raises)
      let outer = saved_raises
      if !raised.is_empty() {
        outer.push(raised)
      }
      ctx.raises = outer
      TaintInfo::union(body_taint, raised)
    }
    Map(elems~, loc=_) => {
      let mut result = TaintInfo::empty()
      for elem in elems {
        result = TaintInfo::union(result, ctx.eval(elem.expr))
      }
      result
    }
    Group(expr~, group=_, loc=_) => ctx.eval(expr)
    TemplateWriting(expr~, template~, is_conditional=_, loc=_) =>
      TaintInfo::union(ctx.eval(expr), ctx.eval(template))
    StaticAssert(asserts=_, body=body_) => ctx.eval(body_)
  }
}

///|
/// | Evaluates the interpolated parts of a string.
fn Ctx::eval_interp(ctx : Ctx, elems : @list.List[InterpElem]) -> TaintInfo {
  let mut result = TaintInfo::empty()
  for elem in elems {
    match elem {
      InterpElem::Literal(repr=_, loc=_) => ()
      InterpElem::Expr(expr~, loc=_) =>
        result = TaintInfo::union(result, ctx.eval(expr))
      InterpElem::Source(source) =>
        result = TaintInfo::union(
          result,
          ctx.lookup_source(source.source, source.loc),
        )
    }
  }
  result
}

///|
/// | The taint of a value that is referenced by an interpolated source.
/// | The source is an expression: the tool chain keeps its text and not the
/// | expression it stands for, so the text is parsed again here and the
/// | expression is evaluated like any other expression.
fn Ctx::lookup_source(ctx : Ctx, source : String, loc : Location) -> TaintInfo {
  match parse_interp_expr(ctx.analyzer.interp_cache, source, loc) {
    Some(expr) => {
      // A call inside the interpolation may return a record, and the fields
      // of that record belong to the call and not to the string around it, so
      // they are not kept for the binding that follows.
      let saved = ctx.call_fields
      ctx.call_fields = []
      let taint = ctx.eval(expr)
      ctx.call_fields = saved
      taint
    }
    None => ctx.lookup_path(source)
  }
}

///|
/// | The taint of a value that is named by a path into a record: every step
/// | of the path reads one field of the value before it. It is the reading of
/// | a text that cannot be parsed as an expression.
fn Ctx::lookup_path(ctx : Ctx, source : String) -> TaintInfo {
  match source.find(".") {
    Some(index) => {
      let mut name = source[:index].to_owned()
      let mut taint = Env::get(ctx.env, name)
      for segment in source[index + 1:].split(".") {
        let field = segment.to_owned()
        taint = ctx.field_taint_by_key(name, field, taint)
        name = "\{name}.\{field}"
      }
      taint
    }
    None => Env::get(ctx.env, source)
  }
}

///|
/// | Evaluates a `match` expression. The taint of every branch is merged back
/// into the environment.
fn Ctx::eval_match(
  ctx : Ctx,
  scrutinee : Expr,
  cases : @list.List[Case],
) -> TaintInfo {
  let scrutinee_taint = ctx.eval(scrutinee)
  let saved = ctx.env
  let mut merged = Env::copy(saved)
  let mut result = TaintInfo::empty()
  for branch in cases {
    ctx.env = Env::copy(saved)
    ctx.bind_pattern(branch.pattern, scrutinee_taint)
    match branch.guard_ {
      Some(guard_cond) => ignore(ctx.eval(guard_cond))
      None => ()
    }
    let taint = ctx.eval(branch.body)
    result = TaintInfo::union(result, taint)
    merged = Env::merge(merged, ctx.env)
  }
  ctx.env = merged
  result
}

///|
/// | The taint of a variable reference.
pub fn Ctx::lookup_var(ctx : Ctx, v : Var) -> TaintInfo {
  match v.name {
    LongIdent::Ident(name~) => Env::get(ctx.env, name)
    LongIdent::Dot(pkg~, id=name) => {
      let qualified = "\{pkg}.\{name}"
      match ctx.env.vars.get(qualified) {
        Some(t) => t
        None => Env::get(ctx.env, name)
      }
    }
  }
}

///|
/// | The key under which the taint of a field of a record is kept.
fn field_key(record : Expr, field : String) -> String? {
  match record {
    Ident(id~, loc=_) => Some("\{var_name(id)}.\{field}")
    _ => None
  }
}

///|
/// | The taint of a field of a record.
pub fn Ctx::field_taint(ctx : Ctx, record : Expr, field : String) -> TaintInfo {
  match field_key(record, field) {
    Some(key) => Env::get(ctx.env, key)
    None => TaintInfo::empty()
  }
}

///|
/// | Whether the taint of a record is explained by the taint of its fields.
fn taint_explained_by(record_taint : TaintInfo, explained : TaintInfo) -> Bool {
  for label in record_taint.labels() {
    if !explained.has_label(label) {
      return false
    }
  }
  true
}

///|
/// | Records the taint of one field of a record, under the name of that field.
pub fn Ctx::set_field_taint(
  ctx : Ctx,
  record : Expr,
  field : String,
  taint : TaintInfo,
) -> Unit {
  match field_key(record, field) {
    Some(key) => Env::set(ctx.env, key, taint)
    None => ()
  }
}

///|
/// | Records the taint of one field of a record, under the name of the
/// | variable that holds the record.
pub fn Ctx::set_field_taint_of(
  ctx : Ctx,
  name : String,
  field : String,
  taint : TaintInfo,
) -> Unit {
  Env::set(ctx.env, "\{name}.\{field}", taint)
}

///|
/// | The key under which the taint of the fields of a record is kept as a
/// | whole: the taint that the fields of the record explain.
fn explained_key(record : Expr) -> String? {
  match record {
    Ident(id~, loc=_) => Some("\{var_name(id)}.#")
    _ => None
  }
}

///|
/// | Records the taint that the fields of the record that a variable holds
/// | explain.
pub fn Ctx::set_explained_taint_of(
  ctx : Ctx,
  name : String,
  taint : TaintInfo,
) -> Unit {
  Env::set(ctx.env, "\{name}.#", taint)
}

///|
/// | Adds the taint of a field to the taint that the fields of a record
/// | explain.
pub fn Ctx::add_explained_taint(
  ctx : Ctx,
  record : Expr,
  taint : TaintInfo,
) -> Unit {
  match explained_key(record) {
    Some(key) => {
      let existing = Env::get(ctx.env, key)
      Env::set(ctx.env, key, TaintInfo::union(existing, taint))
    }
    None => ()
  }
}

///|
/// | Marks a record as carrying a taint that its fields do not explain, so
/// | that every field of it is read as the record reads. A method that writes
/// | into a record does that: the analyser cannot name the field it writes.
pub fn Ctx::mark_record_wide_of(ctx : Ctx, name : String) -> Unit {
  Env::set(ctx.env, "\{name}.*", TaintInfo::empty())
}

///|
/// | The taint of a field that is read out of a record.
pub fn Ctx::field_read_taint(
  ctx : Ctx,
  record : Expr,
  field : String,
  record_taint : TaintInfo,
) -> TaintInfo {
  match record {
    Ident(id~, loc=_) =>
      ctx.field_taint_by_key(var_name(id), field, record_taint)
    _ => TaintInfo::union(record_taint, ctx.field_taint(record, field))
  }
}

///|
/// | The taint of a field that is read out of a record, given the name of
/// | the record and the name of the field.
pub fn Ctx::field_taint_by_key(
  ctx : Ctx,
  record : String,
  field : String,
  record_taint : TaintInfo,
) -> TaintInfo {
  let key = "\{record}.\{field}"
  let conservative = TaintInfo::union(record_taint, Env::get(ctx.env, key))
  // A record that was changed in a way the analyser cannot follow keeps
  // the taint of the whole record, and so does a field of it.
  if Env::has(ctx.env, "\{record}.*") {
    return conservative
  }
  // The field of a record that was built field by field carries the taint
  // of that field, and not the taint of its siblings. That holds only
  // while the taint of the whole record is the taint of its fields: a
  // record that came from a function, or from the caller, carries a taint
  // that its fields do not explain, and then the field is read as the
  // record reads.
  let explained = "\{record}.#"
  if Env::has(ctx.env, explained) && Env::has(ctx.env, key) {
    if taint_explained_by(record_taint, Env::get(ctx.env, explained)) {
      return Env::get(ctx.env, key)
    }
  }
  // The field of a record whose taint is symbolic is the field of the
  // parameter the record stands for, so the symbolic label names the path
  // of the field as well. That is how the summary of a method that
  // returns one field of its receiver says which field it returns.
  if !Env::has(ctx.env, key) {
    match project_symbolic(record_taint, field) {
      Some(projected) => return projected
      None => ()
    }
  }
  conservative
}

///|
/// | Records the taint of a value that a method stored in its receiver. The
/// | receiver holds the value, so everything that is read out of it later
/// | carries the taint of that value.
pub fn Ctx::taint_receiver(
  ctx : Ctx,
  receiver : Expr,
  taint : TaintInfo,
) -> Unit {
  match receiver {
    Ident(id~, loc=_) => {
      let name = var_name(id)
      let existing = Env::get(ctx.env, name)
      Env::set(ctx.env, name, TaintInfo::union(existing, taint))
      // The method writes into the record, and the analyser cannot name the
      // field it writes, so the fields of the record are read as the record
      // reads.
      ctx.mark_record_wide_of(name)
    }
    Field(record~, accessor~, loc=_) =>
      match accessor {
        Accessor::Label(label) =>
          match field_key(record, label.name) {
            Some(key) => {
              let existing = Env::get(ctx.env, key)
              Env::set(ctx.env, key, TaintInfo::union(existing, taint))
            }
            None => ctx.taint_receiver(record, taint)
          }
        _ => ctx.taint_receiver(record, taint)
      }
    _ => ()
  }
}

///|
/// | Records the taint of a field or of an element of a mutable container.
pub fn Ctx::record_field_taint(
  ctx : Ctx,
  target : Expr,
  taint : TaintInfo,
) -> Unit {
  match target {
    Ident(id~, loc=_) => {
      let name = var_name(id)
      let existing = Env::get(ctx.env, name)
      Env::set(ctx.env, name, TaintInfo::union(existing, taint))
    }
    _ => ()
  }
}

///|
/// | Binds every variable of a pattern to the taint of the matched value.
pub fn Ctx::bind_pattern(
  ctx : Ctx,
  pattern : Pattern,
  taint : TaintInfo,
) -> Unit {
  match pattern {
    Pattern::Var(binder) => Env::set(ctx.env, binder.name, taint)
    Pattern::Alias(pat~, alias_=alias_name, loc=_) => {
      Env::set(ctx.env, alias_name.name, taint)
      ctx.bind_pattern(pat, taint)
    }
    Pattern::Tuple(pats~, loc=_) =>
      for pat in pats {
        ctx.bind_pattern(pat, taint)
      }
    Pattern::Array(pats=ArrayPatterns::Closed(items), loc=_) =>
      for item in items {
        match item {
          ArrayPattern::Pattern(pat) => ctx.bind_pattern(pat, taint)
          _ => ()
        }
      }
    Pattern::Array(pats=ArrayPatterns::Open(items, _, _), loc=_) =>
      for item in items {
        match item {
          ArrayPattern::Pattern(pat) => ctx.bind_pattern(pat, taint)
          _ => ()
        }
      }
    Pattern::Record(fields~, is_closed=_, loc=_) =>
      for field in fields {
        ctx.bind_pattern(field.pattern, taint)
      }
    Pattern::Constr(constr=_, args~, is_open=_, ..) =>
      match args {
        Some(items) =>
          for item in items {
            ctx.bind_pattern(item.pat, taint)
          }
        None => ()
      }
    Pattern::Or(pat1~, pat2~, loc=_) => {
      ctx.bind_pattern(pat1, taint)
      ctx.bind_pattern(pat2, taint)
    }
    Pattern::With(pat~, bindings=_, loc=_) => ctx.bind_pattern(pat, taint)
    Pattern::Constraint(pat~, ty=_, loc=_) => ctx.bind_pattern(pat, taint)
    Pattern::SpecialConstr(binder~, args=_, loc=_) =>
      Env::set(ctx.env, binder.name, taint)
    _ => ()
  }
}

///|
/// | The taint of every field of a record that is built, and the taint of
/// | the record as a whole.
fn Ctx::eval_record_fields(
  ctx : Ctx,
  fields : @list.List[FieldDef],
) -> (TaintInfo, Array[FieldTaint]) {
  let mut result = TaintInfo::empty()
  let per_field : Array[FieldTaint] = []
  for field in fields {
    let field_taint = ctx.eval(field.expr)
    result = TaintInfo::union(result, field_taint)
    per_field.push({ name: field.label.name, taint: field_taint, })
  }
  (result, per_field)
}

///|
/// | The expressions of the arguments of a call, in positional order.
fn argument_exprs(args : @list.List[Argument]) -> Array[Expr] {
  let out : Array[Expr] = []
  for arg in args {
    out.push(arg.value)
  }
  out
}

///|
/// | Resolves a symbolic taint of a summary against the arguments of a
/// | call.
fn resolve_symbolic(
  ctx : Ctx,
  taint : TaintInfo,
  arg_taints : Array[TaintInfo],
  arg_exprs : Array[Expr],
) -> TaintInfo {
  let mut result : TaintInfo = { marks: [], steps: taint.steps.copy(), }
  for mark in taint.marks {
    match parse_symbolic(mark.label) {
      Some((ProjectionOwner::Param(i), path)) =>
        if i < 0 || i >= arg_taints.length() {
          // The parameter is not there: the summary of the callee does not
          // describe this call, and the taint of the field is the taint of
          // the whole call. The label of the mark names a step of the
          // summary computation and must never reach a report.
          result = TaintInfo::union(result, union_all(arg_taints))
        } else if path == "" {
          result = TaintInfo::union(result, arg_taints[i])
        } else {
          result = TaintInfo::union(
            result,
            ctx.field_read_taint(arg_exprs[i], path, arg_taints[i]),
          )
        }
      Some((ProjectionOwner::Receiver, path)) =>
        // The receiver of a method is its first argument.
        if arg_taints.is_empty() {
          result = TaintInfo::union(result, TaintInfo::empty())
        } else if path == "" {
          result = TaintInfo::union(result, arg_taints[0])
        } else {
          result = TaintInfo::union(
            result,
            ctx.field_read_taint(arg_exprs[0], path, arg_taints[0]),
          )
        }
      None => result = TaintInfo::union(result, { marks: [mark], steps: [], })
    }
  }
  result
}

///|
/// | Whether a label is one of the labels that the summary computation
/// | uses. Such a label names a step of the computation and not a source
/// | of taint, so it must never reach a report.
fn is_symbolic_label(label : String) -> Bool {
  label.has_prefix(SYMBOLIC_PREFIX) || label.has_prefix(SYMBOLIC_SELF_PREFIX)
}

///|
/// | The marks of a taint that name a source of taint: the labels that the
/// | summary computation uses are names of its steps and are left out.
fn concrete_marks(marks : Array[TaintMark]) -> Array[TaintMark] {
  let out : Array[TaintMark] = []
  for mark in marks {
    if !is_symbolic_label(mark.label) {
      out.push(mark)
    }
  }
  out
}

///|
/// | The taint of the value a projection of a summary points at.
fn Ctx::resolve_projection(
  ctx : Ctx,
  projection : Projection,
  receiver : Expr,
  receiver_taint : TaintInfo,
  param_taints : Array[TaintInfo],
  param_exprs : Array[Expr],
) -> TaintInfo {
  match projection.owner {
    ProjectionOwner::Receiver =>
      if projection.path == "" {
        receiver_taint
      } else {
        ctx.field_read_taint(receiver, projection.path, receiver_taint)
      }
    ProjectionOwner::Param(i) =>
      if i < 0 || i >= param_taints.length() {
        receiver_taint
      } else if projection.path == "" {
        param_taints[i]
      } else {
        ctx.field_read_taint(param_exprs[i], projection.path, param_taints[i])
      }
  }
}

///|
/// | The taint of a field that is read out of a record whose taint is
/// | symbolic: the field is the field of the parameter the record stands
/// | for, so the symbolic label names the path of the field as well.
fn project_symbolic(record_taint : TaintInfo, field : String) -> TaintInfo? {
  let marks : Array[TaintMark] = []
  for m in record_taint.marks {
    match parse_symbolic(m.label) {
      Some((owner, path)) => {
        let new_path = if path == "" { field } else { "\{path}.\{field}" }
        if path_depth(new_path) > MAX_PROJECTION_DEPTH {
          return None
        }
        marks.push({ label: symbolic_label(owner, new_path), origin: m.origin, })
      }
      None => return None
    }
  }
  Some({ marks, steps: record_taint.steps.copy(), })
}

///|
/// | The number of fields in a path.
fn path_depth(path : String) -> Int32 {
  let mut depth = 0
  for _ in path.split(".") {
    depth = depth + 1
  }
  depth
}

///|
/// | Adds the taint of the fields of a record to the fields that the
/// | function returns.
fn Ctx::merge_return_fields(ctx : Ctx, fields : Array[FieldTaint]) -> Unit {
  for ft in fields {
    let mut merged = false
    for i in 0..<ctx.return_fields.length() {
      if ctx.return_fields[i].name == ft.name {
        ctx.return_fields[i] = {
          name: ft.name,
          taint: TaintInfo::union(ctx.return_fields[i].taint, ft.taint),
        }
        merged = true
      }
    }
    if !merged {
      ctx.return_fields.push(ft)
    }
  }
}

///|
/// | Whether the value of a body is a record that is built there.
fn body_is_record(body : Expr) -> Bool {
  match body {
    Record(type_name=_, fields=_, trailing=_, loc=_) => true
    Sequence(exprs=_, last_expr~, loc=_) => body_is_record(last_expr)
    _ => false
  }
}
