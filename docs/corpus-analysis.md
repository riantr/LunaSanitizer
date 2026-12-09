# Corpus analysis

This is the record of what the releases of this module were built from: a
scan of a corpus of MoonBit projects, the defects that scan found **in the
analyser itself**, and the measurement that each fix was worth.

Every number below was produced by a run of the tool; none of them is an
estimate.

## The corpus

| | |
| --- | --- |
| Path | `D:\src\WorkBuddy` — the literal `D:/src/Workbuddy/Projects` does not exist: there is no `Projects` directory, the projects are in the root of `D:\src\WorkBuddy` |
| Projects | 69 (`moonbit_*`) |
| Files | 1123 `.mbt` — the 1098 of round 5, plus 25 files of a project that appeared since (`moonbit_BurpSuiteProfessional`) |
| Files read in full | 1117 |
| Files the parser could not read | 16 — an upstream gap of `moonbitlang/parser` (`package` used as an identifier, the `loop` expression) |

The scan is reproducible with the published tool:

```sh
moonx riantr/LunaSanitizer@0.1.7 path/to/project
```

Round 8 is published as 0.1.7; the tool of 0.1.6 reports a field of a record
that is built field by field as tainted when a sibling field of it is tainted.

The exit code is the verdict: `0` clean, `1` findings, `2` the target could
not be located, `3` the scan found nothing but could not read every file.

## What the scan found in the analyser

Each round is one defect, the evidence that it was a defect, and the change
in the findings the corpus produces. The corpus is a **frozen snapshot** for
every measurement, because the live corpus is rewritten while a scan runs.

| Round | Release | Defect | Evidence | Corpus findings |
| --- | --- | --- | --- | --- |
| 1 | 0.1.0 | A file the parser could not read was counted as clean, so a target was "shown" to be free of flows it was never read for. Parse errors had no position. | 16 of 1094 files failed to parse, and the scan still said *clean* | 12 → 12 |
| 2 | 0.1.1 | The policy named `get_cli_args`, `get_args` and `getenv` — **functions no package has**. The real API of `moonbitlang/core/env` is `args()` and `get_env_vars()`, so command line and environment taint was missed entirely. | The corpus uses `env.args()` in 47 places; none of them produced a finding | 12 → **250** (+238) |
| 3 | 0.1.2 | The sink rules named `process.run`, `fs.remove`, `fs.mkdir`, `fs.rename`, `fs.chmod`, `fs.symlink`, `fs.create`, `read_text`, `write_text` — several of them under names no package uses — and the source rule `read_to_string` never existed at all. **Command execution and most path operations were invisible.** On top of that the analyser dropped the package of a method receiver, so a qualified rule could not match the import syntax that is used today. | `@process.run` appears in the corpus in 8 places; no finding reached it | 250 → **331** (+81) |
| 4 | 0.1.3 | The HTTP response was not a source at all, and the analyser never evaluated the body of a closure — so **every flow that crossed a closure was invisible**. | 8 closure shapes (capture, parameter, result, local function, `letrec`) all produced 0 findings, while two control cases that only wrap a value in a constructor produced 1 — so the constructor was not the blocker | 331 → **347** (+16) |
| 5 | 0.1.4 | A directory named `target` was skipped, and **eight kinds of sub-expression were never evaluated**, so a sink inside one of them was never reported and the taint that leaves through a `break`, through the `else` block of a `guard` or through the branches of a `try` was lost. | 11 probes, each with a control: the probes produced 0 findings, the controls 1 | 347 → **347** (+0) |
| 6 | 0.1.5 | **A value that is put into a container was lost.** A method that stores a value in its receiver took the value as an argument, the analyser saw that it was tainted and dropped it — so the receiver, and everything that was read out of it later, stayed clean. One `push` in the middle of the argument handling hid the whole command line of a tool. | 5 probes, each with a control: the probes produced 0 findings, the controls 1 | 379 → **567** (+188) |
| 7 | 0.1.6 | **The standard error channel was not a sink.** The rule of the standard output is `print*`, and a glob matches from the start of a name, so `eprintln` — the way the standard library writes to the standard error channel — was not matched by it. A value that came from the command line and was printed there was not reported. | A census of every call name of the corpus: 8183 names, of which `eprintln` was used in 16 places and covered by no rule. With the rule added, the seven projects that hold those calls and their neighbours went from 57 findings to 66, and nothing was lost | 567 → **576** (+9) |
| 8 | 0.1.7 | **A field of a record carried the taint of its siblings.** A record is one value for the analyser, so one tainted field made every field of it tainted, and a field that only holds a fixed text was reported as tainted. | Two probes that differ in the field that is read: the clean field of a tainted record produced 1 finding before and 0 after, the tainted field 1 before and 1 after | 576 → **576** (+0) |

One of the 9 findings of round 7 is a false positive of the analyser, and the
review of the release found it: a field of a record carries the taint of the
whole record, so a field that only ever holds a fixed text is reported as
tainted. Round 8 makes the analyser field-sensitive for the records that are
built field by field; the record of the corpus is built by a constructor, so
it keeps the taint of the whole record -- that is a known limitation, and it is
in the list below.

Round 4 is two changes with two different sizes: the HTTP source rules
(`http.get*`, `http.post*`, `http.put*`, `http.request*`) add **0** findings
to this corpus — every response the corpus fetches is dropped before it
reaches a sink — while the closure analysis adds **16**.

Round 6 is the largest step since round 2, and it is the same kind of step:
a rule that never fired before. The command line of a tool is collected in
an array, the array is parsed into a configuration, and the configuration
decides which files are opened, which commands are run and what is printed.
None of that was visible while the array stayed clean.

Round 7 is the smallest step, and it was found by a different method: instead
of reading the findings, the **call names of the whole corpus** were listed and
checked against the rules. The gap that turned up was a channel, not a flow.

### How the numbers were checked

* The baseline of round 4 was rebuilt independently of the previous round
  (`eval_closure` and `closure_of` stubbed out) and reproduces **331**
  exactly, so the delta is attributable to the change and not to a different
  build.
* `SCANNED`, `PARSED` and `PARSE_ERRORS` are identical before and after in
  every project that changed.
* The findings that disappeared are counted: **0** in every round.
* The per-project sum of the added findings equals the delta of the totals.
* **Every new finding was read against its source.** 238/238 in round 2,
  81/81 in round 3, 16/16 in round 4.
* In round 5 the findings were compared one by one, not only counted: the
  sink, the severity, the taint labels and the set of propagation steps of
  every finding are the same before and after, in 68 of 68 projects.
* In round 6 the measurement was made on a frozen snapshot with two builds
  that differ in the fix and in nothing else, and the build of the fix with
  the new rule turned off reproduces the numbers of the build before the fix
  finding for finding over the whole corpus — so the whole difference is the
  rule.
* In round 7 the census of the call names was read against the rules with
  the comments of the policy source taken out: with the comment of the
  glob syntax in it, the string `**` was read as a rule and matched every
  name of the corpus, so the census reported **0 uncovered names** and the
  gap was invisible. The same mistake as in a scan: a filter that hides the
  thing it is looking for.
* The 9 findings of round 7 were read one by one against their source: seven
  of them carry a value of the command line or of the environment that is
  printed, and the ninth one -- `moonbit_TCPDump` at
  `src/engine/engine.mbt:743` -- is a false positive, because a field of a
  record carries the taint of the whole record. That is the defect of round 8,
  and the text of round 7 was corrected after an independent review of the
  release found it.
* In round 8 the findings of the corpus are the same findings one by one:
  576 before, 576 after, the same sink, the same severity, the same argument
  and the same place, in 69 of 69 projects. The first version of the fix lost
  21 true findings of `moonbit_IDA`; they were read against their source, the
  taint of the record was the taint of the caller and not of its fields, and
  the rule that keeps the conservative reading in that case was added.

### The 16 findings of round 4

| Project | Sink | Severity | The flow |
| --- | --- | --- | --- |
| `moonbit_KuiwanCodeSecurity` (7) | `read_file*`, `fs.mkdir`, `write_*file*` | high | `@env.args()` → the scan configuration → the cache directory → the cache files |
| `moonbit_PlatformIO` (2) | `process.run` | critical | the command line and the environment → the serial monitor closure → the program and the working directory of the process |
| `moonbit_QiAnXin` (3) | `fs.readdir`, `read_text` | high | the command line → the procfs source closure → the paths it reads |
| `moonbit_QiAnXin` (3) | `print*` | low | the command line → the procfs source closure → the telemetry it prints |
| `moonbit_WindowsSandbox` (1) | `process.run` | critical | the environment → the execution plan → the exit code predicate closure |

Two of them deserve the qualifier: the `stdin` label of the Kuiwan findings
comes from a `read_line(conn)` on a socket, matched by name (see the
limitations below), and the WindowsSandbox finding is the exit code
predicate `code => plan.accepts(code)`, whose result really does depend on
the environment, while the severity is the default of the sink.

## Round 5

Round 5 is one kind of defect twice: **something the analyser never looked
at**.

### The directory that was skipped

`target` is the build directory of Cargo, not of MoonBit: the output of
`moon build` is `_build` and the dependencies live in `.mooncakes`. A MoonBit
package may be *named* `target` — a debugger names its debug target that
way — and `moonbit_pydbg/src/target` is such a package:

* it holds a `moon.pkg` that imports `riantr/moonbit_pydbg/src/model`,
  `riantr/moonbit_pydbg/src/event` and `riantr/moonbit_pydbg/src/breakpoint`,
* it holds a generated `pkg.generated.mbti`, so `moon` builds it,
* it holds `target_wbtest.mbt`, a whitebox test file, which only hand
  written code has.

Four files of the corpus were therefore never read at all. The corpus has
one directory named `target` and it is this one; it is the output of
nothing.

### The expressions that were never evaluated

| Expression | What was lost |
| --- | --- |
| `Break.arg` | a sink inside the value of a `break` was never reported, and the taint of that value never left the loop |
| `Guard.otherwise` | a sink inside the `else` block of a `guard` was never reported, and the value of that block — which is a **return** value — never reached the summary of the function |
| `Try.try_else` | the `noraise` clauses were never evaluated at all |
| the arms of `LexScan` | a `lexmatch` was analysed without its arms |
| the index of `ArrayGet`, `ArrayGetSlice`, `ArraySet`, `ArrayAugmentedSet` | a sink inside an index expression was never reported |
| the bindings of `RegexMatch` | the groups a pattern captures were bound clean |
| the binder of `ProofLet` | the name was bound to nothing |
| the template of `TemplateWriting` | the template was never evaluated |

On top of that the value a handler binds was bound **clean**: `raise` and
`catch` were two halves of a flow that the analyser cut in the middle. A
value that is raised now reaches the branch that handles it, the branch of a
`try` now produces the result of the `try`, and a closure that raises lets
the value out to the caller.

### The evidence

Eleven probes were written, each of them a small project, and each of them
with a control that differs from it only in the construct that is under
test. The controls pass — each of them produces one finding — so a probe
that produces none is a blind spot of the analyser and not a broken probe.

| Probe | Before | After |
| --- | --- | --- |
| the value of a `break` leaves the loop | 0 | 1 |
| a sink inside the argument of a `break` | 0 | 1 |
| a sink inside the `else` block of a `guard` | 0 | 1 |
| the value of the `else` block of a `guard` is a return value | 0 | 1 |
| a handler binds the value that was raised | 0 | 1 |
| the result of a branch of a `catch` | 0 | 1 |
| a sink inside a `noraise` clause | 0 | 1 |
| the result of a `noraise` clause | 0 | 1 |
| a sink inside an index expression | 1 | 2 |
| the arms of a `lexmatch` | 0 | 1 |
| the control: the same flow without the construct | 1 | 1 |

### What the fix was worth on the corpus

| | before | after |
| --- | --- | --- |
| files scanned (live corpus) | 1094 | **1098** |
| files read in full | 1088 | **1092** |
| files the parser could not read | 16 | 16 |
| findings | 347 | **347** |

The four files that are new to the scan are the ones of
`moonbit_pydbg/src/target`, and they carry no flow to a sink.

One scan of the frozen corpus takes **186.5 s** on the machine these numbers
were taken on, against **182.3 s** before the change: the analyser now
evaluates a handful of sub-expressions it used to skip, and that costs
**2.3%**.

The 347 findings are the same findings: every one of them has the same
sink, the same severity, the same taint labels and the same set of
propagation steps as before, in 68 of 68 projects. The only difference is
the order of the steps of three findings of `moonbit_QiAnXin`.

**The corpus contains no flow that reaches a sink through one of the eight
constructs.** The fix is therefore measured by the probes and by the
regression tests, and not by the number of findings — the same way the HTTP
source rules of round 4 added nothing to this corpus.

## Round 6

Round 6 is the same kind of defect once more: **something the analyser never
looked at** — this time the way a value is put into a container.

### The value that was put into a container

A method that stores a value in its receiver — `Array::push`, `Map::set`,
`StringBuilder::write_string` and the rest of that family — takes the value
as an argument. The analyser evaluated the argument, saw that it was tainted,
and then dropped it: the receiver stayed clean, so everything that was read
out of the container afterwards was clean as well.

That is how the corpus lost most of its command line taint. The shape is the
one every command line tool has:

```moonbit
let args = @env.args()
let argv : Array[String] = []
for i in 1..<args.length() {
  argv.push(args[i])            // the taint of `args` ends here
}
match @cli.parse(argv) { ... }  // so the configuration is clean
```

`argv` is clean, so the configuration that is parsed out of it is clean, so
everything that the configuration reaches — the paths that are opened, the
commands that are run, the text that is printed — is clean. One `push` in the
middle of the argument handling hid the whole command line.

The same held for a `StringBuilder`: the body of an HTTP response was written
into it, and the text that was written out of it again was clean, so the
response was not reported as the content of the file it ended up in.

### The evidence

Five probes, each with a control that differs from it only in the construct
that is under test. The controls pass — each of them produces one finding —
so a probe that produces none is a blind spot of the analyser and not a
broken probe.

| Probe | Before | After |
| --- | --- | --- |
| a value written into a string builder reaches the sink | 0 | 1 |
| a value pushed into an array reaches the sink | 0 | 1 |
| the body of an HTTP response written into a file | 0 | 1 |
| the control: the same value without the container | 1 | 1 |
| the control: the same value in an array literal | 1 | 1 |

### The fix

The policy gained the list of the methods that store a value in their
receiver (`mutators`), and a call to one of them hands the taint of its
arguments to the receiver. The list is the one the standard library uses:

`push`, `push_back`, `push_iter`, `append`, `insert`, `set`, `write`,
`write_string`, `write_char`, `write_stringview`, `write_view`,
`write_object`, `write_iter`, `write_bytes`.

A configuration file replaces the list instead of extending it, so the rule
can be turned off:

```json
{ "extend_default": true, "mutators": [] }
```

### What the fix was worth on the corpus

The measurement was taken on a frozen snapshot of the corpus, with two builds
that differ in the fix and in nothing else.

| | before | after |
| --- | --- | --- |
| files scanned | 1123 | 1123 |
| files read in full | 1117 | 1117 |
| findings | 379 | **567** |

**0** findings were lost: every sink call that was reported before is
reported after, with the same severity and the same argument. The 188
findings that are new are in 15 projects, and they are read against their
source:

* 151 of them reach an output or a template (`print*` 56, `render*` 95): a
  value that comes from the command line or from a file reaches a place where
  it is printed or rendered,
* 19 of them reach a command or an interpreter (`eval` 12, `exec` 2,
  `run_command` 4, `process.run` 1),
* 18 of them reach a path (`write_text` 7, `read_text` 3, `read_file*` 3,
  `write_*file*` 2, `fs.rename` 2, `read_binary` 1): a path that comes from
  the command line reaches `@fs.read_text`, `@fs.read_binary`,
  `@fs.read_file*` and `@fs.write_text` (`moonbit_IDA` reads and writes the
  file that a script names), the arguments of a program that is run come from
  the command line (`moonbit_PlatformIO` runs a device command with them),
  and the target of a `taskkill` comes from the file that an alert was read
  from (`moonbit_EDR`).

Two of the new findings are the ones the rules match by name and not by
what they do: `@filter.eval` in `moonbit_TCPDump` interprets a fixed
expression language and not code, and the `exec` in `moonbit_EDR` is a
callback. Both are the known limitation of the name based rules, and both
carry the label and the origin of the taint, so a reader can rule them out.

### The control on the corpus itself

The build of the fix with the mutator rules turned off reproduces the build
before the fix **finding for finding**: over the whole corpus, all 69
projects, the 379 findings are the same 379 — the same sink, the same
severity, the same argument, at the same place — so the whole difference is
the rule and nothing else.

One scan of the frozen corpus takes **259.6 s** against **259.2 s** before the
change: the rule costs **0.2%**.

## Round 7

Round 7 is a defect of the **rules**, and it was found by a census instead of
by a scan.

### The census of the call names

The first six rounds were found by reading the findings of a scan. Round 7 was
found by listing the calls of the whole corpus and checking the list against
the rules: 1123 files, 70 623 call sites, **8183 different names** (and 3296
method names, 4303 package qualified names). The question asked of each name is
simple -- does a rule of the policy cover it, and if not, does it look like
something that should be covered?

Most of the names that no rule covers belong to the projects themselves
(`parse_scope_rules`, `add_edge`, `hex_addr`). Two names that the standard
library owns stood out:

* `eprintln` -- 16 call sites in 4 projects, and **no rule covered it**,
* `recv` -- **0** call sites in the corpus; the two hits were the text of a
  C snippet and a `contains("recv(")`.

The gap was the first one. The second one was measured as well -- a rule for a
socket receive was put into a configuration file and put on the seven projects
that hold the calls and their neighbours -- and it produced **0** findings, so
it was not added: a rule without a flow behind it is a guess, and a guess in a
rule set is a false positive waiting for the project that writes the name.

### Why the glob did not match it

The rule of the standard output is `print*`, and the standard library writes to
the standard error channel with `eprintln`. A glob matches from the start of a
name, so `print*` matches `println` and does not match `eprintln`. The two
channels carry the same kind of untrusted data -- the text a tool prints when
it fails -- and one of them was reported while the other was not.

### The measurement before the change

The rule was measured with a configuration file before it went into the default
policy, on the seven projects that hold the calls and their neighbours:

| | before | after |
| --- | --- | --- |
| findings | 57 | 66 |
| findings lost | 0 | 0 |

The 9 findings that were added were read one by one against their source:

| Project | The flow |
| --- | --- |
| `moonbit_checksec` (2) | the command line -> the option that was not known -> the error message on the standard error channel; the path that came from the command line -> the message that the file could not be read |
| `moonbit_Tetragon` (2) | the environment -> the message of the parser of the configuration -> the error message on the standard error channel; the command line and the environment -> the message of the parser of the arguments -> the error message on the standard error channel |
| `moonbit_TCPDump` (4) | the command line -> the filter expression, the name of the source and the statistics -> the message on the standard error channel |
| `moonbit_TCPDump` (1) | **not a flow of its own**: see below |

Seven of the nine are the same flow as the findings that the standard output
already produced: a value of the command line -- or, in the first one of
`moonbit_Tetragon`, a value of the environment -- is printed on the standard
error channel.

The ninth one, `moonbit_TCPDump` at `src/engine/engine.mbt:743`, prints the
reason why the capture stopped, and every assignment of that field in the
file is a fixed text ("end of capture", "capture error", "interrupted by
signal", ...). The taint reaches it because the record it belongs to is
tainted as a whole: the record is built with the command line in it, and a
field of a record carries the taint of the whole record. That is a false
positive of the analyser. Round 8 makes the analyser field-sensitive for the
records that are built field by field; this one is built by a constructor, so
it keeps the taint of the whole record -- that is a known limitation, and it is
in the list below.

### The fix

The default policy names the standard error channel on its own:

```json
{ "pattern": "eprintln", "label": "output", "severity": "low" }
```

### What the fix was worth on the corpus

The measurement was taken on the frozen snapshot of the corpus, with two builds
that differ in the fix and in nothing else.

| | before | after |
| --- | --- | --- |
| files scanned | 1123 | 1123 |
| files read in full | 1117 | 1117 |
| findings | 567 | **576** |

**0** findings were lost: every sink call that was reported before is reported
after, with the same severity and the same argument. The 9 findings that are
new are in 3 projects, and they are the ones of the table above.

One scan of the frozen corpus takes **255.1 s** against **259.6 s** before the
change: the rule is one more name in a list, and the difference is the noise
of the machine.

## Round 8

Round 8 is the first round that is about **precision**: the analyser was
reporting flows that do not exist.

### The field that carried the taint of its siblings

A record is one value for the analyser: the taint of a record is the taint of
its fields, and every field that is read out of it carries the taint of the
whole record. So one tainted field made every field of the record tainted, and
a field that only holds a fixed text was reported as tainted.

The corpus shows it in `moonbit_TCPDump`, in the one finding of round 7 that
turned out to be a false positive: the reason why a capture stopped is printed
on the standard error channel, and every assignment of that field in the file
is a fixed text.

### The evidence

Two probes that differ in one thing only -- the field that is read:

| Probe | Before | After |
| --- | --- | --- |
| the clean field of a tainted record reaches the sink | 1 | 0 |
| the tainted field of the same record reaches the sink | 1 | 1 |

The control is the same record read through the field that holds the tainted
value: it is reported before and after, so the change did not stop the
analysis, it stopped the wrong field from carrying the taint.

### The fix

A record that is built field by field keeps the taint of every field under the
name of that field, and a field that is read out of it carries the taint of
that field.

That holds only while the taint of the whole record is the taint of its
fields. A record that comes from a function, or from the caller, carries a
taint that its fields do not explain -- the summary of a function says that
its result is tainted, not which field of it is -- and then the field is read
as the record reads. The same holds for a record that a method writes into,
because the analyser cannot name the field the method writes.

The first version of the fix did not have that second rule, and it lost **21
true findings** of `moonbit_IDA`: the record there is tainted by the caller,
and the field that was read was clean in the function that read it. That is
the rule the fix has now: the taint of the whole record has to be the taint
of its fields before a field is read more precisely than the record.

### What the fix was worth on the corpus

The measurement was taken on the frozen snapshot of the corpus, with two builds
that differ in the fix and in nothing else.

| | before | after |
| --- | --- | --- |
| files scanned | 1123 | 1123 |
| files read in full | 1117 | 1117 |
| findings | 576 | **576** |

**0** findings changed: every finding of the corpus is the same finding, with
the same sink, the same severity, the same argument and the same place, in 69
of 69 projects. The corpus does not have the shape the fix is about -- a
record that is built field by field, with one tainted field and one clean
field that reaches a sink -- so the round is worth **0** findings here.

That is the honest measure of this round: the class of false positives is
gone, and this corpus does not have it. The one false positive the corpus
*does* have -- the record that is built by a constructor -- keeps the taint of
the whole record, and is in the list of the limitations below.

One scan of the frozen corpus takes **281.8 s** against **255.1 s** before the
change: the rounds differ by 27 s on the same machine, which is the noise of
the machine and not the rule.

## The final scan

69 projects, 1123 files, 1117 read in full, 16 not.

| | |
| --- | --- |
| Findings | **576** in 34 projects; 35 projects are clean |
| Severity | 77 critical, 117 high, 153 medium, 229 low |
| Taint label | 525 `cli`, 181 `env`, 134 `file`, 18 `http`, 18 `stdin` — one finding can carry several labels, so they do not add up to the number of findings |
| Most frequent sinks | `print*` 220, `render*` 153, `eval` 50, `write_text` 37, `read_text` 26, `process.run` 16, `fs.mkdir` 15, `read_file*` 14, `eprintln` 9 |

The `cli` label dominates because these projects are command line tools: a
path that comes from `args()` is reported as a path finding, and a value
that comes from `args()` and is printed is reported as an output finding.
Every finding carries the label and the place where the taint entered the
program, so a match that does not fit can be read off the report and ruled
out.

The corpus grew twice while the rounds ran, and both times the new code was
read against the source. After round 5, `moonbit_Acunetix` held three files
more -- a new `scan` package among them -- and the five findings that came
with it were the directory a task snapshot is written to, which comes from
the command line and reaches `@fs.mkdir` and `@fs.write_text` in `save_task`,
and three more values from the command line that are printed. Nothing that
was reported before stopped being reported.

Between round 5 and round 6 the corpus grew by a whole project,
`moonbit_BurpSuiteProfessional`, a MoonBit implementation of the Burp Suite
toolkit, and `moonbit_Acunetix` gained four files. The new project is the
one that showed the blind spot of round 6: it serialises the body of an HTTP
response into a file, and the file was not reported as holding the response,
because the response was written into a `StringBuilder` on the way. The 21
findings the project brings were read one by one: the configuration that is
read from a file, the paths that come from the command line, the arguments
of a replayed request, and the body of an HTTP response that is printed or
written to a file.

A scan of the live corpus with the build of round 7 counts the same 1123
files, the same 1117 that are read in full, the same 16 that cannot be read
and the same 576 findings as the frozen snapshot the measurement was made on,
in 69 of 69 projects.

The same holds for round 8: a scan of the live corpus with the build of
round 8 counts the same 1123 files, the same 1117 that are read in full, the
same 16 that cannot be read and the same 576 findings, and the report of every
one of the 69 projects is the same file byte for byte as the report of the
build of round 7.

## What the scan still does not see

* **The rules match on the name of a call.** A function of your own named
  `eval` is matched by the `eval` sink, and a method of your own named
  `args` is matched by the `args` source. The label and the origin are in
  every report, so such a match can be ruled out by reading it.
* **A qualified rule reads the package name off the call site**, which is
  the name the *source* uses. A project that imports the package under
  another name is not recognised; the rule has to be added to a policy file.
* **16 files cannot be parsed at all.** That is an upstream gap of
  `moonbitlang/parser`, and the scan says *incomplete* instead of *clean*
  for every target that holds one.
* **A closure is resolved by the name it is bound to in the scope.** A
  closure that travels in a record or in a container is not resolved, and
  neither is one that is only reachable through a field.
* **A `match` arm binds the taint of the whole scrutinee.** A value that is
  tainted in one arm therefore looks tainted in the other arms as well.
* **A raised value is treated as reaching every handler**, the one that
  handles it and the ones further out. The analyser cannot know whether a
  branch of a `try` matches the value that was raised, so it keeps the taint
  visible outside the `try` as well. This reports a flow that a handler
  further out may never see.
* **The methods that store a value in their receiver are matched by name.**
  `push`, `set` and `write_string` taint their receiver; a method of your own
  that stores a value under another name does not, and the list can be
  changed with a configuration file.
* **A glob matches from the start of a name.** `print*` matches `println` and
  does not match `eprintln`, so a name that belongs to a family without being
  a prefix of it has to be named on its own. The census of round 7 is the way
  to find those names: list the calls of a corpus and read the list against
  the rules.
* **A record that comes from a function carries the taint of the whole
  record.** The summary of a function says that its result is tainted, not
  which field of it is, so every field of such a record is read as the record
  reads -- a field that only holds a fixed text is reported as tainted. That is
  the one false positive of round 7, and it is the one this corpus shows.
* **A record that a method writes into carries the taint of the whole record**
  as well: the analyser cannot name the field the method writes.

## How to reproduce a round

The frozen snapshot holds the files the scanner reads, so it has to be
refreshed when the corpus grows: the snapshot of the first four rounds
holds the 1094 files the scanner read then, round 5 reads four files more
-- the package named `target` -- and rounds 6, 7 and 8 were measured on a
snapshot of 1123 files, the whole corpus of the day.

The census of round 7 reads the files of the same snapshot, so it sees the
same corpus that the measurement of the round sees:

```sh
# the calls of the corpus, and the rules that cover them
grep -rhoE '(?<![[:alnum:]_.])[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\(' \
  "$CORPUS" --include='*.mbt' | sort | uniq -c | sort -rn
```

```sh
# scan every project of the corpus
for d in "$CORPUS"/*/ ; do LunaSanitizer "$d" ; done

# compare two scans
diff <(grep -h 'tainted data reaches' old/*.txt) \
     <(grep -h 'tainted data reaches' new/*.txt)
```
