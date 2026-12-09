///|
/// | Parses a snippet of MoonBit code into an analysable unit.
fn unit_of(source : String) -> @analysis.CodeUnit {
  let (impls, _) = @parser.parse_string(source, name="test.mbt")
  { pkg: "test", file: "test.mbt", impls, }
}

///|
/// | Analyses a snippet of MoonBit code with the default policy.
fn findings_of(source : String) -> Array[@analysis.Finding] {
  @analysis.analyze([unit_of(source)], @taint.Policy::default_policy())
}

///|
test "a source reaching a sink is reported" {
  let findings = findings_of(
    "fn main { let input = read_line()\n let command = \"echo \" + input\n exec(command) }",
  )
  assert_eq(findings.length(), 1)
  let finding = findings[0]
  assert_eq(finding.sink, "exec")
  assert_eq(finding.sink_label, "command")
  assert_eq(finding.severity, @taint.Critical)
  assert_eq(finding.taints.length(), 1)
  assert_eq(finding.taints[0].label, "stdin")
}

///|
/// | The import syntax that is used today writes a package call exactly
/// | like a method call, so the receiver has to keep its name for a rule
/// | that qualifies it to match.
test "a package call written without the at sign keeps its package" {
  let findings = findings_of("fn main { let p = args()[0]\n fs.remove(p) }")
  assert_eq(findings.length(), 1)
  assert_eq(findings[0].sink, "fs.remove")
  assert_eq(findings[0].sink_label, "path")
  assert_eq(findings[0].severity, @taint.High)
  assert_eq(findings[0].taints[0].label, "cli")
}

///|
/// | `remove` is a method of every collection, so the rule of the file
/// | system has to name the package; a bare `remove` is not a sink.
test "a bare remove is not a file system sink" {
  let findings = findings_of("fn main { let p = args()[0]\n remove(p) }")
  assert_eq(findings.length(), 0)
}

///|
/// | `moonbitlang/async/process` runs a program with `run`, which is the
/// | command execution the standard library offers.
test "a command execution through the process package is critical" {
  let findings = findings_of(
    "fn main { let c = args()[0]\n process.run(c, []) }",
  )
  assert_eq(findings.length(), 1)
  assert_eq(findings[0].sink, "process.run")
  assert_eq(findings[0].sink_label, "command")
  assert_eq(findings[0].severity, @taint.Critical)
}

///|
/// | The content of a file is untrusted, so a file that is read and then
/// | used as a command is reported.
test "the content of a file is an untrusted source" {
  let findings = findings_of(
    "fn main { let text = read_text(\"notes.txt\")\n exec(text) }",
  )
  assert_eq(findings.length(), 1)
  assert_eq(findings[0].sink, "exec")
  assert_eq(findings[0].taints[0].label, "file")
}

///|
/// | The other side of an HTTP connection chooses the response, so the
/// | response body is untrusted input.
test "the response of an http request is an untrusted source" {
  let findings = findings_of(
    "async fn main { let (header, body) = http.get(\"https://example.invalid/x\")\n let text = body.text()\n exec(text) }",
  )
  assert_eq(findings.length(), 1)
  assert_eq(findings[0].sink, "exec")
  assert_eq(findings[0].taints[0].label, "http")
}

///|
/// | `get` is a method of every collection, so the rule of the http
/// | package has to name the package.
test "a bare get is not an http source" {
  let findings = findings_of("fn main { let p = args()[0]\n get(p) }")
  assert_eq(findings.length(), 0)
}

///|
test "a clean value reaching a sink is not reported" {
  let findings = findings_of(
    "fn main { let command = \"echo hello\"\n exec(command) }",
  )
  assert_eq(findings.length(), 0)
}

///|
test "a sanitizer stops the flow" {
  let findings = findings_of(
    "fn main { let input = read_line()\n let safe = escape_html(input)\n exec(safe) }",
  )
  assert_eq(findings.length(), 0)
}

///|
test "a sanitizer that clears one label only stops that label" {
  let policy = @taint.Policy::empty()
  policy.sources.push({ pattern: "read_line", label: "stdin", })
  policy.sinks.push({
    pattern: "exec",
    label: "command",
    severity: @taint.Critical,
    args: [],
  })
  policy.sanitizers.push({ pattern: "escape_html", clears: ["other"], })
  let findings = @analysis.analyze(
    [
      {
        pkg: "test",
        file: "test.mbt",
        impls: {
          let (impls, _) = @parser.parse_string(
            "fn main { let input = read_line()\n let safe = escape_html(input)\n exec(safe) }",
            name="test.mbt",
          )
          impls
        },
      },
    ],
    policy,
  )
  assert_eq(findings.length(), 1)
}

///|
test "the flow crosses function boundaries" {
  let findings = findings_of(
    "fn run(command : String) -> Unit { exec(command) }\nfn main { let input = read_line()\n run(input) }",
  )
  // The sink is reached inside `run`, through the parameter of `run`.
  assert_eq(findings.length(), 1)
  assert_eq(findings[0].function, "run")
  assert_eq(findings[0].taints[0].label, "stdin")
}

///|
test "the flow through a local variable is reported" {
  let findings = findings_of(
    "fn main { let input = read_line()\n let a = input\n let b = a\n exec(b) }",
  )
  assert_eq(findings.length(), 1)
}

///|
test "taint does not flow backwards" {
  let findings = findings_of(
    "fn main { let input = read_line()\n let safe = \"hello\"\n let command = safe\n input = \"other\"\n exec(command) }",
  )
  assert_eq(findings.length(), 0)
}

///|
test "a tainted value in a branch is reported" {
  let findings = findings_of(
    "fn main { let input = read_line()\n if true { let command = input\n exec(command) } }",
  )
  assert_eq(findings.length(), 1)
}

///|
test "a tainted value inside a tuple reaches the sink" {
  let findings = findings_of(
    "fn main { let input = read_line()\n let pair = (input, 1)\n exec(pair.0) }",
  )
  assert_eq(findings.length(), 1)
}

///|
test "a tainted value inside a record field reaches the sink" {
  let findings = findings_of(
    "struct Box { cmd : String }\nfn main { let input = read_line()\n let box = { cmd: input }\n exec(box.cmd) }",
  )
  assert_eq(findings.length(), 1)
}

///|
test "a tainted value inside an array reaches the sink" {
  let findings = findings_of(
    "fn main { let input = read_line()\n let items = [input]\n exec(items[0]) }",
  )
  assert_eq(findings.length(), 1)
}

///|
test "a tainted value reaching a sink through a match reaches the sink" {
  let findings = findings_of(
    "fn main {\n let input = read_line()\n match input {\n \"a\" => exec(\"safe\")\n _ => exec(input)\n }\n}",
  )
  assert_eq(findings.length(), 1)
}

///|
test "a tainted value interpolated into a string reaches the sink" {
  let findings = findings_of(
    "fn main { let input = read_line()\n let command = \"echo \\{input}\"\n exec(command) }",
  )
  assert_eq(findings.length(), 1)
}

///|
test "an unknown function does not create a finding on its own" {
  let findings = findings_of(
    "fn helper(value : String) -> String { value }\nfn main { let input = read_line()\n let copy = helper(input)\n let clean = \"safe\"\n exec(clean) }",
  )
  assert_eq(findings.length(), 0)
}

///|
test "the source location of the taint is kept" {
  let findings = findings_of(
    "fn main {\n let input = read_line()\n exec(input)\n }",
  )
  assert_eq(findings.length(), 1)
  assert_eq(findings[0].taints[0].origin.start.lnum, 2)
  assert_eq(findings[0].loc.start.lnum, 3)
}

///|
/// | A closure is a function of its own, so the body of it is analysed where
/// | it is written.
test "a closure that captures a tainted value reaches the sink" {
  let findings = findings_of(
    "fn main { let input = read_line()\n let f = fn() { exec(input) }\n let _ = f }",
  )
  assert_eq(findings.length(), 1)
  assert_eq(findings[0].sink, "exec")
  assert_eq(findings[0].taints[0].label, "stdin")
}

///|
test "a closure that is only written is analysed" {
  let findings = findings_of(
    "fn main { let f = fn() { exec(read_line()) }\n let _ = f }",
  )
  assert_eq(findings.length(), 1)
  assert_eq(findings[0].sink, "exec")
  assert_eq(findings[0].taints[0].label, "stdin")
}

///|
/// | A value that enters a closure through one of its parameters is known
/// | where the closure is called.
test "a closure that receives a tainted argument reaches the sink" {
  let findings = findings_of(
    "fn main { let f = fn(c) { exec(c) }\n f(read_line()) }",
  )
  assert_eq(findings.length(), 1)
  assert_eq(findings[0].sink, "exec")
  assert_eq(findings[0].taints[0].label, "stdin")
}

///|
/// | The result of a closure carries what the body of the closure produces.
test "the result of a closure is tainted" {
  let findings = findings_of(
    "fn main { let f = fn() { read_line() }\n exec(f()) }",
  )
  assert_eq(findings.length(), 1)
  assert_eq(findings[0].sink, "exec")
  assert_eq(findings[0].taints[0].label, "stdin")
}

///|
/// | A function written inside another function is a closure as well.
test "a local function that receives a tainted argument reaches the sink" {
  let findings = findings_of("fn main { fn g(c) { exec(c) }\n g(read_line()) }")
  assert_eq(findings.length(), 1)
  assert_eq(findings[0].sink, "exec")
  assert_eq(findings[0].taints[0].label, "stdin")
}

///|
/// | A closure that is handed to another function is analysed as well.
test "a closure that is handed to another function is analysed" {
  let findings = findings_of(
    "fn main { let input = read_line()\n consume(fn() { exec(input) }) }",
  )
  assert_eq(findings.length(), 1)
  assert_eq(findings[0].sink, "exec")
  assert_eq(findings[0].taints[0].label, "stdin")
}

///|
/// | The value of a closure is a function, not the data the closure produces,
/// | so it stays clean.
test "the value of a closure is not tainted" {
  let findings = findings_of(
    "fn main { let f = fn() { read_line() }\n print(f) }",
  )
  assert_eq(findings.length(), 0)
}

///|
/// | The body of a closure is analysed where it is written and where it is
/// | called, and both analyses reach the same sink: it is reported once.
test "a closure that is called is reported once" {
  let findings = findings_of(
    "fn main { let input = read_line()\n let f = fn() { exec(input) }\n f() }",
  )
  assert_eq(findings.length(), 1)
}

///|
/// | A closure that calls itself must not be analysed forever.
test "a recursive closure does not loop" {
  let findings = findings_of(
    "fn main { let f = fn(n) { if n > 0 { f(n - 1) } else { 0 } }\n let _ = f(3) }",
  )
  assert_eq(findings.length(), 0)
}

///|
/// | A `letrec` binds functions that call each other, and the analysis has
/// | to stop somewhere.
test "a recursive letrec does not loop" {
  let findings = findings_of(
    "fn main { letrec a = fn(x) { b(x) }\n and b = fn(x) { a(x) }\n let _ = a(1) }",
  )
  assert_eq(findings.length(), 0)
}

///|
/// | A `letrec` is analysed like any other closure.
test "a letrec that receives a tainted argument reaches the sink" {
  let findings = findings_of(
    "fn main { letrec a = fn(x) { exec(x) }\n and b = fn(x) { a(x) }\n b(read_line()) }",
  )
  assert_eq(findings.length(), 1)
  assert_eq(findings[0].sink, "exec")
  assert_eq(findings[0].taints[0].label, "stdin")
}

///|
/// | A `break` that carries a value is the value of the loop, so the taint
/// | has to leave the loop with it.
test "a break that carries a value carries the taint out of the loop" {
  let findings = findings_of(
    "fn pick(x) { for state = x { break state } }\n fn main { exec(pick(read_line())) }",
  )
  assert_eq(findings.length(), 1)
  assert_eq(findings[0].sink, "exec")
  assert_eq(findings[0].taints[0].label, "stdin")
}

///|
/// | The argument of a `break` is an expression like any other, so a sink
/// | inside it is reported.
test "a sink inside the argument of a break is reported" {
  let findings = findings_of(
    "fn main { let c = read_line()\n for state = 0 { break exec(c) } }",
  )
  assert_eq(findings.length(), 1)
  assert_eq(findings[0].sink, "exec")
}

///|
/// | A `break` of an inner loop belongs to the inner loop, so it does not
/// | make the outer loop look tainted.
test "a break of an inner loop does not taint the outer loop" {
  let findings = findings_of(
    "fn pick(x) { for outer = 0 { for inner = x { break inner } }\n \"clean\" }\n fn main { exec(pick(read_line())) }",
  )
  assert_eq(findings.length(), 0)
}

///|
/// | The `else` block of a `guard` leaves the function, so a sink inside it
/// | is reported.
test "a sink inside the else block of a guard is reported" {
  let findings = findings_of(
    "fn main { let c = read_line()\n guard c != \"\" else { exec(c) }\n ignore(c) }",
  )
  assert_eq(findings.length(), 1)
  assert_eq(findings[0].sink, "exec")
}

///|
/// | The value of the `else` block of a `guard` is a return value, so it
/// | taints what the function returns.
test "the else block of a guard is a return path" {
  let findings = findings_of(
    "fn pick(x, flag) { guard flag else { x }\n \"clean\" }\n fn main { exec(pick(read_line(), true)) }",
  )
  assert_eq(findings.length(), 1)
  assert_eq(findings[0].taints[0].label, "stdin")
}

///|
/// | A handler binds the value that was raised, so the taint of that value
/// | reaches the sink of the handler.
test "a handler binds the value that was raised" {
  let findings = findings_of(
    "fn main { let c = read_line()\n try { raise c } catch { e => exec(e) } }",
  )
  assert_eq(findings.length(), 1)
  assert_eq(findings[0].sink, "exec")
  assert_eq(findings[0].taints[0].label, "stdin")
}

///|
/// | A value that no branch of a `try` handles reaches a handler further
/// | out.
test "a raised value reaches the handler that is further out" {
  let findings = findings_of(
    "fn main { let c = read_line()\n try { try { raise c } catch { _ => ignore(c) } } catch { e => exec(e) } }",
  )
  assert_eq(findings.length(), 1)
  assert_eq(findings[0].sink, "exec")
}

///|
/// | A closure that raises lets the value out to the caller.
test "a value a closure raises reaches the handler of the caller" {
  let findings = findings_of(
    "fn main { let c = read_line()\n try { let f = fn() { raise c }\n f() } catch { e => exec(e) } }",
  )
  assert_eq(findings.length(), 1)
  assert_eq(findings[0].sink, "exec")
}

///|
/// | A branch of a `catch` produces the result of the `try` as well.
test "the result of a catch branch is the result of the try" {
  let findings = findings_of(
    "fn pick(x) { try { \"ok\" } catch { _ => x } }\n fn main { exec(pick(read_line())) }",
  )
  assert_eq(findings.length(), 1)
  assert_eq(findings[0].taints[0].label, "stdin")
}

///|
/// | The `noraise` clauses are expressions like any other, so a sink inside
/// | one of them is reported.
test "a sink inside a noraise clause is reported" {
  let findings = findings_of(
    "fn main { let c = read_line()\n try { ignore(c) } catch { _ => ignore(c) } noraise { _ => exec(c) } }",
  )
  assert_eq(findings.length(), 1)
  assert_eq(findings[0].sink, "exec")
}

///|
/// | A `noraise` clause produces the result of the `try` as well.
test "the result of a noraise clause is the result of the try" {
  let findings = findings_of(
    "fn pick(x) { try { \"ok\" } catch { _ => \"e\" } noraise { _ => x } }\n fn main { exec(pick(read_line())) }",
  )
  assert_eq(findings.length(), 1)
  assert_eq(findings[0].taints[0].label, "stdin")
}

///|
/// | An index is an expression like any other, so a sink inside it is
/// | reported.
test "a sink inside an index expression is reported" {
  let findings = findings_of(
    "fn main { let items = args()\n exec(items[fs.readdir(items[0])]) }",
  )
  assert_eq(findings.length(), 2)
}

///|
/// | The arms of a `lexmatch` are analysed like the arms of a `match`.
test "the arms of a lexmatch are analysed" {
  let findings = findings_of(
    "fn main { let c = read_line()\n lexmatch c with longest { (re\"^a\", after=_) => exec(c)\n (re\"^b\", after=_) => ignore(c) } }",
  )
  assert_eq(findings.length(), 1)
  assert_eq(findings[0].sink, "exec")
}

///|
/// | A value that is written into a string builder is still inside it when
/// | the builder is read again, so the flow to the sink is a real one.
test "a value that is written into a string builder reaches the sink" {
  let findings = findings_of(
    "fn main { let c = read_line()\n let buf = StringBuilder()\n buf.write_string(c)\n exec(buf.to_string()) }",
  )
  assert_eq(findings.length(), 1)
  assert_eq(findings[0].sink, "exec")
  assert_eq(findings[0].taints[0].label, "stdin")
}

///|
/// | The same holds for a value that is pushed into an array.
test "a value that is pushed into an array reaches the sink" {
  let findings = findings_of(
    "fn main { let c = read_line()\n let items : Array[String] = []\n items.push(c)\n exec(items[0]) }",
  )
  assert_eq(findings.length(), 1)
  assert_eq(findings[0].sink, "exec")
  assert_eq(findings[0].taints[0].label, "stdin")
}

///|
/// | A value that is pushed into a field of a record is read out of the same
/// | field, so it reaches the sink as well.
test "a value that is pushed into a field of a record reaches the sink" {
  let findings = findings_of(
    "fn main { let c = read_line()\n let box = { items : Array[String], }\n box.items.push(c)\n exec(box.items[0]) }",
  )
  assert_eq(findings.length(), 1)
  assert_eq(findings[0].sink, "exec")
  assert_eq(findings[0].taints[0].label, "stdin")
}

///|
/// | A clean value that is written into a container is still clean.
test "a clean value that is written into a container is not reported" {
  let findings = findings_of(
    "fn main { let buf = StringBuilder()\n buf.write_string(\"hello\")\n exec(buf.to_string()) }",
  )
  assert_eq(findings.length(), 0)
}

///|
/// | The methods that store a value in their receiver are named by the policy,
/// | so a method that is not named keeps no taint.
test "a method that the policy does not name as a mutator keeps no taint" {
  let policy = @taint.Policy::empty()
  policy.sources.push({ pattern: "read_line", label: "stdin", })
  policy.sinks.push({
    pattern: "exec",
    label: "command",
    severity: @taint.Critical,
    args: [],
  })
  let findings = @analysis.analyze(
    [
      unit_of(
        "fn main { let c = read_line()\n let box = { items : Array[String], }\n box.items.keep(c)\n exec(box.items[0]) }",
      ),
    ],
    policy,
  )
  assert_eq(findings.length(), 0)
}

///|
/// | A value that is printed to the standard error channel is reported like a
/// | value that is printed to the standard output.
test "a tainted value printed to the standard error channel is reported" {
  let findings = findings_of(
    "fn main { let arg = args()[0]\n eprintln(\"error: \" + arg) }",
  )
  assert_eq(findings.length(), 1)
  assert_eq(findings[0].sink, "eprintln")
  assert_eq(findings[0].sink_label, "output")
  assert_eq(findings[0].severity, @taint.Low)
  assert_eq(findings[0].taints[0].label, "cli")
}

///|
/// | A record is built field by field, so a field that holds a fixed text does
/// | not carry the taint of a sibling field.
test "a clean field of a tainted record does not reach the sink" {
  let findings = findings_of(
    "fn main { let arg = args()[0]\n let rec = { tainted : arg, clean : \"safe\" }\n println(rec.clean) }",
  )
  assert_eq(findings.length(), 0)
}

///|
/// | The field that holds the tainted value still carries it.
test "a tainted field of a record reaches the sink" {
  let findings = findings_of(
    "fn main { let arg = args()[0]\n let rec = { tainted : arg, clean : \"safe\" }\n println(rec.tainted) }",
  )
  assert_eq(findings.length(), 1)
  assert_eq(findings[0].taints[0].label, "cli")
}

///|
/// | A field that is written holds the value from now on.
test "a field that is written carries the value that is written into it" {
  let findings = findings_of(
    "fn main { let arg = args()[0]\n let rec = { tainted : \"safe\", clean : \"safe\" }\n rec.tainted = arg\n println(rec.tainted) }",
  )
  assert_eq(findings.length(), 1)
  assert_eq(findings[0].taints[0].label, "cli")
}

///|
/// | A method that writes into a record writes a field the analyser cannot
/// | name, so the record keeps the taint of the whole record.
test "a record that a method writes into is read as the whole record" {
  let findings = findings_of(
    "fn main { let arg = args()[0]\n let rec = { tainted : arg, clean : \"safe\" }\n rec.push(arg)\n println(rec.clean) }",
  )
  assert_eq(findings.length(), 1)
  assert_eq(findings[0].taints[0].label, "cli")
}

///|
/// | A method that the policy names as a mutator taints its receiver.
test "a mutator that the policy names taints the receiver" {
  let policy = @taint.Policy::empty()
  policy.sources.push({ pattern: "read_line", label: "stdin", })
  policy.sinks.push({
    pattern: "exec",
    label: "command",
    severity: @taint.Critical,
    args: [],
  })
  policy.mutators.push("keep")
  let findings = @analysis.analyze(
    [
      unit_of(
        "fn main { let c = read_line()\n let box = { items : Array[String], }\n box.items.keep(c)\n exec(box.items[0]) }",
      ),
    ],
    policy,
  )
  assert_eq(findings.length(), 1)
  assert_eq(findings[0].taints[0].label, "stdin")
}
