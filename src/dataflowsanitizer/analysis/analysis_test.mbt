///|
/// | Parses a snippet of MoonBit code into an analysable unit.
fn unit_of(source : String) -> @analysis.CodeUnit {
  let (impls, _) = @parser.parse_string(source, name="test.mbt")
  { pkg: "test", file: "test.mbt", impls, }
}

///|
/// | Parses a snippet of MoonBit code into an analysable unit of the same
/// | package, under the given file name.
fn unit_named(source : String, file : String) -> @analysis.CodeUnit {
  let (impls, _) = @parser.parse_string(source, name=file)
  { pkg: "test", file, impls, }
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
/// | The current generation of the `fs` package creates a directory with
/// | `create_dir`, and a path that comes from the command line and reaches it
/// | is a path flow.
test "a path reaching create_dir of the current fs is reported" {
  let findings = findings_of(
    "fn main { let dir = args()[0]\n @fs.create_dir(dir) }",
  )
  assert_eq(findings.length(), 1)
  assert_eq(findings[0].sink, "fs.create_dir")
  assert_eq(findings[0].sink_label, "path")
  assert_eq(findings[0].severity, @taint.High)
  assert_eq(findings[0].taints[0].label, "cli")
}

///|
/// | The content of a file that is read with a fixed path is untrusted all
/// | the same: the path is not the thing that carries the taint, the content
/// | is.
test "the content of a file read with a fixed path is reported" {
  let findings = findings_of(
    "fn main { let content = @fs.read_file_to_string(\"/etc/hosts\")\n println(content) }",
  )
  assert_eq(findings.length(), 1)
  assert_eq(findings[0].sink, "print*")
  assert_eq(findings[0].taints.length(), 1)
  assert_eq(findings[0].taints[0].label, "file")
}

///|
/// | The current generation of the `fs` package reads the whole file into
/// | bytes with `read_file`, and what the file says is as untrusted as the
/// | file it came from.
test "the content of a file read with read_file is reported" {
  let findings = findings_of(
    "fn main { let content = @fs.read_file(\"/etc/hosts\")\n println(content) }",
  )
  assert_eq(findings.length(), 1)
  assert_eq(findings[0].sink, "print*")
  assert_eq(findings[0].taints.length(), 1)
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

///|
/// | A method that is written at the top level takes its receiver as its
/// | first parameter, so the argument of the call is the second parameter of
/// | the method and not its receiver.
test "the receiver of a top level method is its first parameter" {
  let findings = findings_of(
    "struct S {\n  v : String\n}\n" +
    "fn S::get(self : S, suffix : String) -> String {\n  self.v\n}\n" +
    "fn main {\n  let arg = args()[0]\n  let s = S::{ v: \"fixed\" }\n" +
    "  let x = s.get(arg)\n  eprintln(x)\n}",
  )
  // The method returns the field `v` of its receiver, and that field holds a
  // fixed text: the taint of the argument does not reach the sink.
  assert_eq(findings.length(), 0)
}

///|
/// | The argument of a top level method is the second parameter of the
/// | method, so the taint of the argument reaches the value it returns.
test "the argument of a top level method follows its receiver" {
  let findings = findings_of(
    "struct S {\n  v : String\n}\n" +
    "fn S::get(self : S, suffix : String) -> String {\n  suffix\n}\n" +
    "fn main {\n  let arg = args()[0]\n  let s = S::{ v: \"fixed\" }\n" +
    "  let x = s.get(arg)\n  eprintln(x)\n}",
  )
  assert_eq(findings.length(), 1)
  assert_eq(findings[0].taints[0].label, "cli")
}

///|
/// | A field that is read out of a record inside an interpolation is read
/// | field by field, and not as the whole record.
test "a field read in an interpolation is read field by field" {
  let findings = findings_of(
    "struct S {\n  v : String\n  w : String\n}\n" +
    "fn main {\n  let arg = args()[0]\n  let s = S::{ v: \"fixed\", w: arg }\n" +
    "  eprintln(\"value=\\{s.v}\")\n}",
  )
  assert_eq(findings.length(), 0)
}

///|
/// | A call inside an interpolation is a call: the analyser evaluates it like
/// | any other call and not as a path into a record.
test "a call in an interpolation is evaluated like any other call" {
  let findings = findings_of(
    "fn fmt(s : String) -> String {\n  s\n}\n" +
    "fn main {\n  let arg = args()[0]\n  eprintln(\"value=\\{fmt(arg)}\")\n}",
  )
  assert_eq(findings.length(), 1)
  assert_eq(findings[0].sink, "eprintln")
  assert_eq(findings[0].taints[0].label, "cli")
}

///|
/// | A method that is called inside an interpolation returns the field it
/// | returns, and not the record it is called on.
test "a method in an interpolation returns the field it returns" {
  let findings = findings_of(
    "struct S {\n  v : String\n  w : String\n}\n" +
    "fn S::get(self : S) -> String {\n  self.v\n}\n" +
    "fn main {\n  let arg = args()[0]\n  let s = S::{ v: \"fixed\", w: arg }\n" +
    "  eprintln(\"value=\\{s.get()}\")\n}",
  )
  assert_eq(findings.length(), 0)
}

///|
/// | A method that is called inside an interpolation and that returns a
/// | tainted field reaches the sink.
test "a tainted field returned by a method in an interpolation is reported" {
  let findings = findings_of(
    "struct S {\n  tainted : String\n  clean : String\n}\n" +
    "fn S::tainted_field(self : S) -> String {\n  self.tainted\n}\n" +
    "fn main {\n  let arg = args()[0]\n  let s = S::{ tainted: arg, clean: \"safe\" }\n" +
    "  eprintln(\"value=\\{s.tainted_field()}\")\n}",
  )
  assert_eq(findings.length(), 1)
  assert_eq(findings[0].taints[0].label, "cli")
}

///|
/// | A function that calls itself has no summary that stays the same: the
/// | path of the field the summary names grows in every round of the summary
/// | computation. The analysis has to settle.

///|
/// | The receiver of a method is the first parameter of the method, so the
/// | taint of the receiver reaches the body of the method.
test "the taint of the receiver reaches the body of the method" {
  let findings = findings_of(
    "struct S {\n  v : String\n}\n" +
    "fn S::show(self : S) -> Unit {\n  eprintln(self.v)\n}\n" +
    "fn main {\n  let arg = args()[0]\n  let s = S::{ v: arg }\n  s.show()\n}",
  )
  assert_eq(findings.length(), 1)
  assert_eq(findings[0].taints[0].label, "cli")
}

///|
/// | A call whose name is shared by several functions of the package can mean
/// | any of them, so the taint of its arguments reaches every one of them.
test "the taint of an ambiguous call reaches every function of the name" {
  let findings = findings_of(
    "struct A {\n  v : String\n}\n" +
    "struct B {\n  v : String\n}\n" +
    "fn A::make(s : String) -> A {\n  { v: \"clean\" }\n}\n" +
    "fn B::make(s : String) -> B {\n  eprintln(s)\n  { v: s }\n}\n" +
    "fn main {\n  let arg = args()[0]\n  let a = make(arg)\n  eprintln(a.v)\n}",
  )
  assert_eq(findings.length(), 1)
  assert_eq(findings[0].taints[0].label, "cli")
}

///|
/// | A function that calls itself has no summary that stays the same: the
/// | path of the field the summary names grows in every round of the summary
/// | computation. The analysis has to settle.
test "a function that calls itself does not grow without end" {
  let findings = findings_of(
    "struct S {\n  v : String\n}\n" +
    "fn S::describe(self : S) -> String {\n  let item = self.v\n  item.describe(item)\n}\n" +
    "fn main {\n  let arg = args()[0]\n  let s = S::{ v: arg }\n" +
    "  eprintln(s.describe())\n}",
  )
  assert_eq(findings.length(), 1)
}

///|
/// | The path of the field that a summary names is followed a few levels deep
/// | and no further: a call that is made on a field of the receiver would
/// | otherwise make that path grow in every round.
test "the path of a summary does not grow without end" {
  let findings = findings_of(
    "struct S {\n  v : String\n}\n" +
    "fn S::first(self : S) -> String {\n  let item = self.v\n  item.second()\n}\n" +
    "fn S::second(self : S) -> String {\n  let item = self.v\n  item.first()\n}\n" +
    "fn main {\n  let arg = args()[0]\n  let s = S::{ v: arg }\n" +
    "  eprintln(s.first())\n}",
  )
  assert_eq(findings.length(), 1)
}

///|
/// | A method that is written at the top level is called in two ways, and the
/// | two ways are read the same way: `receiver.method()` and
/// | `Type::method(receiver)` both return the field of the receiver.
test "a method called with its receiver written out returns the field of it" {
  let findings = findings_of(
    "struct S {\n  v : String\n}\n" +
    "fn S::get(self : S) -> String {\n  self.v\n}\n" +
    "fn main {\n  let arg = args()[0]\n  let s = S::{ v: arg }\n" +
    "  eprintln(S::get(s))\n}",
  )
  assert_eq(findings.length(), 1)
  assert_eq(findings[0].taints[0].label, "cli")
}

///|
/// | Two functions of one package can have the same name and belong to
/// | different types. Each of them keeps its own summary: the summary of
/// | one function is not the summary of the other.
test "two functions with the same name keep their own summary" {
  let findings = findings_of(
    "struct A {\n  v : String\n}\n" +
    "struct B {\n  v : String\n}\n" +
    "fn A::make(s : String) -> A {\n  { v: s }\n}\n" +
    "fn B::make() -> B {\n  { v: \"clean\" }\n}\n" +
    "fn main {\n  let arg = args()[0]\n  let a = A::make(arg)\n  eprintln(a.v)\n}",
  )
  // The taint of the argument reaches the field of the record that
  // `A::make` builds.
  assert_eq(findings.length(), 1)
  assert_eq(findings[0].taints[0].label, "cli")
}

///|
/// | The summary of a function is not the summary of another function with
/// | the same name, so a record that holds a fixed text stays clean.
test "a function with the same name as another one keeps its own summary" {
  let findings = findings_of(
    "struct A {\n  v : String\n}\n" +
    "struct B {\n  v : String\n}\n" +
    "fn A::make() -> A {\n  { v: \"clean\" }\n}\n" +
    "fn B::make(s : String) -> B {\n  { v: s }\n}\n" +
    "fn main {\n  let a = A::make()\n  eprintln(a.v)\n}",
  )
  assert_eq(findings.length(), 0)
}

///|
/// | The receiver of a method is the parameter it is written as, and the
/// | arguments of the call follow it. The taint of an argument reaches the
/// | value the method returns.
test "the arguments of a method of a trait follow its receiver" {
  let findings = findings_of(
    "trait Pick {\n  pick(Self, suffix : String) -> String\n}\n" +
    "struct S {\n  v : String\n}\n" +
    "impl Pick for S with pick(self : S, suffix : String) -> String {\n  suffix\n}\n" +
    "fn main {\n  let arg = args()[0]\n  let s = S::{ v: \"fixed\" }\n" +
    "  let x = s.pick(arg)\n  eprintln(x)\n}",
  )
  assert_eq(findings.length(), 1)
  assert_eq(findings[0].taints[0].label, "cli")
}

///|
/// | The same text of an interpolation at two places of a file is two places.
/// | The expression of a place carries the positions of that place, so the
/// | text of an interpolation is parsed once per place and not once per
/// | text: a sink inside the second interpolation is reported at the line of
/// | the second interpolation, and not at the line of the first one, whose
/// | text is the same.
test "the same interpolation in two places keeps the place of its own sink" {
  let findings = findings_of(
    "fn main {\n  let arg = args()[0]\n  let a = \"v=\\{exec(arg)}\"\n" +
    "  let b = \"v=\\{exec(arg)}\"\n  eprintln(b)\n}",
  )
  let mut on_the_third = false
  let mut on_the_fourth = false
  for finding in findings {
    if finding.loc.start.lnum == 3 {
      on_the_third = true
    }
    if finding.loc.start.lnum == 4 {
      on_the_fourth = true
    }
  }
  assert_true(on_the_third)
  assert_true(on_the_fourth)
}

///|
/// | A project that keeps one file per build target has two definitions of
/// | the same name in one package: `moonbit_DependencyWalker` keeps
/// | `read_text_file` in `fs_native.mbt` and in `fs_other.mbt`, and `main` in
/// | `entry_async.mbt` and in `entry_sync.mbt`. The key of a function is its
/// | package and its name, so the two definitions share one summary, and the
/// | summary of the name is the summary of both of them: the taint that only
/// | one of the two has must not be lost.
test "two definitions of one name in one package keep the taint of both" {
  let units = [
    unit_named(
      "fn read_text_file(path : String) -> String { @fs.read_text(path) }", "fs_native.mbt",
    ),
    unit_named(
      "fn read_text_file(path : String) -> String { \"no file here: \\{path}\" }",
      "fs_other.mbt",
    ),
    unit_named(
      "fn main { let p = args()[0]\n println(read_text_file(p)) }", "main.mbt",
    ),
  ]
  let findings = @analysis.analyze(units, @taint.Policy::default_policy())
  // The reader is a sink as well as a source, so the tainted path reaches it
  // too; the finding of the output is the one this test is about.
  let printed = findings.filter(fn(finding) { finding.sink == "print*" })
  assert_eq(printed.length(), 1)
  let labels = printed[0].taints.map(fn(taint) { taint.label })
  assert_true(labels.contains("cli"))
  assert_true(labels.contains("file"))
  // The order of the files is the order of the file system, and it is not
  // sorted: the report must not depend on it.
  let reversed = [
    unit_named(
      "fn main { let p = args()[0]\n println(read_text_file(p)) }", "main.mbt",
    ),
    unit_named(
      "fn read_text_file(path : String) -> String { \"no file here: \\{path}\" }",
      "fs_other.mbt",
    ),
    unit_named(
      "fn read_text_file(path : String) -> String { @fs.read_text(path) }", "fs_native.mbt",
    ),
  ]
  let other = @analysis.analyze(reversed, @taint.Policy::default_policy())
  let other_printed = other.filter(fn(finding) { finding.sink == "print*" })
  assert_eq(other_printed.length(), 1)
  let other_labels = other_printed[0].taints.map(fn(taint) { taint.label })
  assert_true(other_labels.contains("cli"))
  assert_true(other_labels.contains("file"))
}

///|
/// | A method of a trait that returns the field of its receiver returns
/// | that field, and not the record it is called on.
test "a method of a trait returns the field of its receiver" {
  let findings = findings_of(
    "trait Pick {\n  pick(Self, suffix : String) -> String\n}\n" +
    "struct S {\n  v : String\n}\n" +
    "impl Pick for S with pick(self : S, suffix : String) -> String {\n  self.v\n}\n" +
    "fn main {\n  let arg = args()[0]\n  let s = S::{ v: \"fixed\" }\n" +
    "  let x = s.pick(arg)\n  eprintln(x)\n}",
  )
  assert_eq(findings.length(), 0)
}

///|
/// | The standard library writes to the standard output with its `stdio`
/// | package, and the analyser has to keep the path of the writer to know
/// | it: the method of the text view of the channel has the same name as the
/// | method of the builder of a string.
test "a value written to the standard output is reported" {
  let findings = findings_of(
    "fn main { let arg = args()[0]\n @stdio.stdout.text.write_string(arg) }",
  )
  assert_eq(findings.length(), 1)
  assert_eq(findings[0].sink, "stdio.stdout.text.write_string")
  assert_eq(findings[0].sink_label, "output")
  assert_eq(findings[0].severity, @taint.Low)
  assert_eq(findings[0].taints[0].label, "cli")
}

///|
/// | The third reader of the standard input reads until a delimiter, and
/// | what it reads is as untrusted as the input.
test "the data read until a delimiter is untrusted" {
  let findings = findings_of(
    "fn main { let line = @stdio.stdin.text.read_until(\"\\n\")\n" +
    "match line { Some(text) => println(text), None => () } }",
  )
  assert_eq(findings.length(), 1)
  assert_eq(findings[0].sink, "print*")
  assert_eq(findings[0].taints[0].label, "stdin")
}

///|
/// | The builder of a string is not the standard output, and the rule of
/// | the standard output must not reach it.
test "the builder of a string is not the standard output" {
  let findings = findings_of(
    "fn main { let arg = args()[0]\n" +
    " let out = StringBuilder(capacity=16)\n out.write_string(arg) }",
  )
  assert_eq(findings.length(), 0)
}
