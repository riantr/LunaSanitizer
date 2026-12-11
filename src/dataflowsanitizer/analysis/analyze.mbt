///|
/// | Analyses the given units and returns every taint flow that reaches a
/// sink.
pub fn analyze(units : Array[CodeUnit], policy : Policy) -> Array[Finding] {
  let analyzer = Analyzer::new(units, policy)
  analyzer.compute_globals()
  analyzer.compute_summaries()
  let seeds = analyzer.compute_param_seeds()
  analyzer.collect_findings(seeds)
}

///|
/// | Evaluates the body of a function.
fn Analyzer::eval_body(_ : Analyzer, ctx : Ctx, f : FunctionInfo) -> TaintInfo {
  let taint = ctx.eval(f.body)
  // The value of the body is the value the function returns. A body that
  // ends in a record literal returns that record, and the taint of every
  // field of it is kept apart.
  if body_is_record(f.body) {
    ctx.merge_return_fields(ctx.last_record_fields)
  }
  ctx.return_taint = TaintInfo::union(ctx.return_taint, taint)
  taint
}

///|
/// | Creates the analysis context of a function.
fn Analyzer::new_ctx(
  analyzer : Analyzer,
  f : FunctionInfo,
  seeds : Map[String, Array[(Int32, TaintInfo)]],
  symbolic : Bool,
) -> Ctx {
  let env = Env::new()
  analyzer.globals.each(fn(name, taint) { env.vars.set(name, taint) })
  for i in 0..<f.params.length() {
    let name = f.params[i]
    let taint = if symbolic {
      TaintInfo::single("\{SYMBOLIC_PREFIX}\{i}", f.loc)
    } else {
      match seeds.get(f.key) {
        Some(list) => {
          let mut result = TaintInfo::empty()
          for entry in list {
            let (index, seeded) = entry
            if index == i {
              result = TaintInfo::union(result, seeded)
            }
          }
          result
        }
        None => TaintInfo::empty()
      }
    }
    env.vars.set(name, taint)
  }
  // The receiver of a method is bound as well: the summary of a method
  // that returns one field of its receiver says which field it returns.
  if symbolic {
    match f.self_ty {
      Some(_) =>
        env.vars.set("self", TaintInfo::single(SYMBOLIC_SELF_PREFIX, f.loc))
      None => ()
    }
  }
  {
    analyzer,
    env,
    findings: [],
    return_taint: TaintInfo::empty(),
    injections: [],
    current: f.name,
    current_key: f.key,
    closure_depth: 0,
    in_progress: [],
    breaks: [],
    raises: [],
    return_fields: [],
    call_fields: [],
    last_record_fields: [],
  }
}

///|
/// | Computes the taint of every global variable.
pub fn Analyzer::compute_globals(analyzer : Analyzer) -> Unit {
  let mut rounds = 0
  let mut changed = true
  while changed && rounds < 8 {
    changed = false
    for entry in analyzer.global_exprs {
      let (name, expr) = entry
      let env = Env::new()
      analyzer.globals.each(fn(key, taint) { env.vars.set(key, taint) })
      let ctx = {
        analyzer,
        env,
        findings: [],
        return_taint: TaintInfo::empty(),
        injections: [],
        current: name,
        current_key: "",
        closure_depth: 0,
        in_progress: [],
        breaks: [],
        raises: [],
        return_fields: [],
        call_fields: [],
        last_record_fields: [],
      }
      let taint = ctx.eval(expr)
      match analyzer.globals.get(name) {
        Some(existing) =>
          if existing != taint {
            analyzer.globals.set(name, taint)
            changed = true
          }
        None => {
          analyzer.globals.set(name, taint)
          changed = true
        }
      }
      ()
    }
    rounds = rounds + 1
  }
  ()
}

///|
/// | Computes the taint summary of every function. The summary tells which
/// parameters reach the return value and what the return value is tainted
/// with regardless of the arguments.
pub fn Analyzer::compute_summaries(analyzer : Analyzer) -> Unit {
  let mut changed = true
  let mut rounds = 0
  while changed && rounds < 16 {
    changed = false
    for f in analyzer.functions {
      let ctx = analyzer.new_ctx(f, Map([]), true)
      let body_taint = analyzer.eval_body(ctx, f)
      let total = TaintInfo::union(ctx.return_taint, body_taint)
      let taint_params : Array[Int32] = []
      let projections : Array[Projection] = []
      let concrete : Array[TaintMark] = []
      for mark in total.marks {
        match parse_symbolic(mark.label) {
          Some((owner, path)) =>
            match owner {
              ProjectionOwner::Param(i) =>
                if path == "" {
                  if !taint_params.contains(i) {
                    taint_params.push(i)
                  }
                } else {
                  let projection = { owner, path, }
                  if !projections.contains(projection) {
                    projections.push(projection)
                  }
                }
              ProjectionOwner::Receiver => {
                let projection = { owner, path, }
                if !projections.contains(projection) {
                  projections.push(projection)
                }
              }
            }
          None => concrete.push(mark)
        }
      }
      let summary = {
        taint_params: taint_params.copy(),
        return_taint: { marks: concrete, steps: [], },
        field_taints: ctx.return_fields.copy(),
        projections: projections.copy(),
      }
      // The summary of a function is merged into the summary the analyser
      // already has, and not replaced by it: what the analyser knows about a
      // function only grows, and a fixpoint over a growing summary converges.
      let old = analyzer.summary_of(f.key)
      let merged = Summary::merge(old, summary)
      if merged != old {
        analyzer.summaries.set(f.key, merged)
        changed = true
      }
      ()
    }
    rounds = rounds + 1
  }
  ()
}

///|
/// | Computes, for every function, which tainted values reach its parameters.
pub fn Analyzer::compute_param_seeds(
  analyzer : Analyzer,
) -> Map[String, Array[(Int32, TaintInfo)]] {
  let seeds : Map[String, Array[(Int32, TaintInfo)]] = Map([])
  let mut changed = true
  let mut rounds = 0
  while changed && rounds < 16 {
    changed = false
    for f in analyzer.functions {
      let ctx = analyzer.new_ctx(f, seeds, false)
      ignore(analyzer.eval_body(ctx, f))
      for injection in ctx.injections {
        let existing = match seeds.get(injection.callee) {
          Some(list) => list
          None => []
        }
        let updated = existing.copy()
        let mut found = false
        for i in 0..<updated.length() {
          let (index, taint) = updated[i]
          if index == injection.index {
            updated[i] = (index, TaintInfo::union(taint, injection.taint))
            found = true
          }
        }
        if !found {
          updated.push((injection.index, injection.taint))
        }
        if updated != existing {
          seeds.set(injection.callee, updated)
          changed = true
        }
        ()
      }
      ()
    }
    rounds = rounds + 1
  }
  seeds
}

///|
/// | Runs the analysis one last time to collect the findings.
pub fn Analyzer::collect_findings(
  analyzer : Analyzer,
  seeds : Map[String, Array[(Int32, TaintInfo)]],
) -> Array[Finding] {
  let findings : Array[Finding] = []
  for f in analyzer.functions {
    let ctx = analyzer.new_ctx(f, seeds, false)
    ignore(analyzer.eval_body(ctx, f))
    for finding in ctx.findings {
      findings.push(finding)
    }
  }
  dedup_findings(findings)
}

///|
/// | The key that tells two findings of the same sink call apart.
fn finding_key(finding : Finding) -> String {
  let loc = finding.loc
  "\{finding.sink}|\{finding.function}|\{finding.argument}|\{loc}"
}

///|
/// | Removes the findings that describe the same sink call and merges their
/// | taints. A closure that is written in one place and called in another is
/// | analysed twice, and both analyses reach the same sink.
fn dedup_findings(findings : Array[Finding]) -> Array[Finding] {
  let out : Array[Finding] = []
  for finding in findings {
    let key = finding_key(finding)
    let mut merged = false
    let mut index = 0
    while index < out.length() {
      let existing = out[index]
      if finding_key(existing) == key {
        let taints = existing.taints.copy()
        for mark in finding.taints {
          if !taints.contains(mark) {
            taints.push(mark)
          }
        }
        let steps = existing.steps.copy()
        for step in finding.steps {
          if !steps.contains(step) {
            steps.push(step)
          }
        }
        out[index] = {
          sink: existing.sink,
          sink_label: existing.sink_label,
          severity: existing.severity,
          loc: existing.loc,
          argument: existing.argument,
          taints,
          steps,
          function: existing.function,
        }
        merged = true
        break
      }
      index = index + 1
    }
    if !merged {
      out.push(finding)
    }
  }
  out
}
