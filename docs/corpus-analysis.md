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
| Files the parser could not read | 6 — an upstream gap of `moonbitlang/parser` (`package` used as an identifier, the `loop` expression) |

The scan counts the two apart: 6 files could not be read in full, and the
parser reported 16 errors in them.

The live corpus has grown since that snapshot was taken: it holds **70 projects**
and **1142 files**, 1136 of them read in full, and the project that appeared
since — `moonbit_Checkmarx` — brings 20 findings with it. The tenth round
measured the frozen snapshot and the live corpus, and both say the same thing.

The census of the call names was taken again today with the script of the
rounds, on the corpus as it is now: **8303** free names, the number the
eleventh round counted, `eprintln` in **16** places and `@process.run` in **8**
places, the numbers of rounds 7 and 3, and `env.args()` in **50** places where
round 2 counted 47 — the corpus grew two call sites since, and the project
that came later holds one more. The qualified calls of the standard library
that rounds 10 and 11 counted (127) are counted through the
`import "moonbitlang/..."` lines of the corpus, and the corpus writes its
packages as `using @pkg` now, so that number belongs to the corpus of that
time.

The scan is reproducible with the published tool:

```sh
moonx riantr/LunaSanitizer@0.1.10 path/to/project
```

Round 9 is published as 0.1.8; the tool of 0.1.7 reports the receiver of a
method call as tainted when the first argument of that call is tainted, and
reports the text of an interpolation as a path into a record instead of the
expression it stands for.

Round 10 is published as 0.1.9; the tool of 0.1.8 parses the text of an
interpolation again at every evaluation of that interpolation, and a scan of
the corpus takes more than twice the time it has to take.

Round 11 is published as 0.1.10; the tool of 0.1.9 gives one summary to two
definitions of the same name in one package, and the summary that survives is
the one of the definition that comes last in the order of the files -- an
order that is the order of the file system.

The exit code is the verdict: `0` clean, `1` findings, `2` the target could
not be located, `3` the scan found nothing but could not read every file.

## What the scan found in the analyser

Each round is one defect, the evidence that it was a defect, and the change
in the findings the corpus produces. The corpus is a **frozen snapshot** for
every measurement, because the live corpus is rewritten while a scan runs.

| Round | Release | Defect | Evidence | Corpus findings |
| --- | --- | --- | --- | --- |
| 1 | 0.1.0 | A file the parser could not read was counted as clean, so a target was "shown" to be free of flows it was never read for. Parse errors had no position. | 6 of the 1094 files of the corpus failed to parse, in 16 errors, and the scan still said *clean* | 12 → 12 |
| 2 | 0.1.1 | The policy named `get_cli_args`, `get_args` and `getenv` — **functions no package has**. The real API of `moonbitlang/core/env` is `args()` and `get_env_vars()`, so command line and environment taint was missed entirely. | The corpus uses `env.args()` in 47 places; none of them produced a finding | 12 → **250** (+238) |
| 3 | 0.1.2 | The sink rules named `process.run`, `fs.remove`, `fs.mkdir`, `fs.rename`, `fs.chmod`, `fs.symlink`, `fs.create`, `read_text`, `write_text` — several of them under names no package uses — and the source rule `read_to_string` never existed at all. **Command execution and most path operations were invisible.** On top of that the analyser dropped the package of a method receiver, so a qualified rule could not match the import syntax that is used today. | `@process.run` appears in the corpus in 8 places; no finding reached it | 250 → **331** (+81) |
| 4 | 0.1.3 | The HTTP response was not a source at all, and the analyser never evaluated the body of a closure — so **every flow that crossed a closure was invisible**. | 8 closure shapes (capture, parameter, result, local function, `letrec`) all produced 0 findings, while two control cases that only wrap a value in a constructor produced 1 — so the constructor was not the blocker | 331 → **347** (+16) |
| 5 | 0.1.4 | A directory named `target` was skipped, and **eight kinds of sub-expression were never evaluated**, so a sink inside one of them was never reported and the taint that leaves through a `break`, through the `else` block of a `guard` or through the branches of a `try` was lost. | 11 probes, each with a control: the probes produced 0 findings, the controls 1 | 347 → **347** (+0) |
| 6 | 0.1.5 | **A value that is put into a container was lost.** A method that stores a value in its receiver took the value as an argument, the analyser saw that it was tainted and dropped it — so the receiver, and everything that was read out of it later, stayed clean. One `push` in the middle of the argument handling hid the whole command line of a tool. | 5 probes, each with a control: the probes produced 0 findings, the controls 1 | 379 → **567** (+188) |
| 7 | 0.1.6 | **The standard error channel was not a sink.** The rule of the standard output is `print*`, and a glob matches from the start of a name, so `eprintln` — the way the standard library writes to the standard error channel — was not matched by it. A value that came from the command line and was printed there was not reported. | A census of every call name of the corpus: 8183 names, of which `eprintln` was used in 16 places and covered by no rule. With the rule added, the seven projects that hold those calls and their neighbours went from 57 findings to 66, and nothing was lost | 567 → **576** (+9) |
| 8 | 0.1.7 | **A field of a record carried the taint of its siblings.** A record is one value for the analyser, so one tainted field made every field of it tainted, and a field that only holds a fixed text was reported as tainted. | Two probes that differ in the field that is read: the clean field of a tainted record produced 1 finding before and 0 after, the tainted field 1 before and 1 after | 576 → **576** (+0) |
| 9 | 0.1.8 | **The receiver of a method was not its first parameter, and a summary was the summary of another function.** The parameters of a method were numbered from the first argument, so the taint of the receiver landed on the first argument; the key of a function did not carry the name of its type, so two functions of one package with the same name shared one summary. On top of that the text of an interpolation was read as a path into a record, and the path of a summary grew without end in a function that calls itself. | 29 probes, each with a control, measured with the build of the tag `v0.1.7`; the 41 findings that are gone were read one by one and every one of them was a false positive | 576 → **597** (+21) |
| 10 | 0.1.9 | **The analyser parsed the same text again and again.** The text of an interpolation was parsed with the official parser at every evaluation of that interpolation, and the body of a function is evaluated once per round while its summary is computed -- up to sixteen rounds -- and once per round again while the seeds of its parameters are computed, so the text of one place was parsed up to 33 times. | The two builds measured one after the other on every project, so that the drift of the machine is inside every pair and cancels out: 1160.4 s → 350.3 s on the frozen corpus and 652.2 s → 296.5 s on the live corpus, and the 69 and the 70 scan outputs are the same files, byte for byte | 597 → **597** (+0) |
| 11 | 0.1.10 | **Two definitions of the same name in one package fought over one summary.** A project that keeps one file per build target has two definitions of one name in one package, and the key of a function is its package and its name, so the two shared one summary and replaced each other in every round of the fixpoint. The taint that only one definition had was lost, and the summary that survived was the one of the definition that came last in the order of the files -- an order that is the order of the file system. | The fixpoint of the summaries never settled: it ran its sixteen rounds for every project of the corpus, every time, and 17 functions of `moonbit_KuiwanCodeSecurity` and 2 of `moonbit_DependencyWalker` changed in every round. The regression test is two definitions of one name in one package, in either order, and the taint of both must be in the report | 617 → **617** (+0), and 33 findings of `moonbit_DependencyWalker` name the content of the file as an origin of the flow |
| 12 | 0.1.11 | **The rules of the policy named the older generation of the `fs` package.** A directory that a project creates, removes or reads was invisible to the analyser, and the content of a file was not a source: a file that is read with a fixed path carried no taint at all, and a file that is read with a tainted path carried the taint of the path instead of the taint of the content. | Nine probes, each with a control: the probes produced 0 findings, the controls 1 | 617 → **631** (+14), and 33 findings of `moonbit_KuiwanCodeSecurity` name the content of the file as an origin of the flow |
| 13 | 0.1.12 | **The policy of the default rules did not know the standard input and the standard output of the standard library.** The third reader of the standard input was not a source, and the writers of the standard output and of the standard error were not sinks, so a tainted value that a program prints was not reported at all. The rule of the text writers could not even be written: the candidates of a method call lost the path of the receiver. | Eleven probes, each with a control: the probes produced 0 findings, the controls 1 | 631 → **631** (+0), and the second corpus goes from 701 to **706** (+5) |
| 14 | 0.1.13 | **The report stated the number of findings and not the number of origins.** A finding is its head line and the origins that reach its sink, and a version that adds a source can leave the number of findings exactly where it was -- every finding the new source reaches may already exist -- while the flows behind those findings have moved. The thirteenth round measured by the count and published a reason that the corpus does not say. | Three probes, each with a control: the probes read `FINDINGS 1` with no line for the origins, the JSON of the same run holding two of them | 631 -> **631** (0) findings and 1096 -> **1184** (88) origins on the first corpus, 701 -> **706** (+5) findings and 1406 -> **1420** (+14) origins on the second one |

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
| files the parser could not read | 6 | 6 |
| parse errors the parser reported | 16 | 16 |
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

## Round 9

Round 9 is about **what a summary says** and **what a call means**. The round
fixed nine defects: five that the corpus showed, two that the search for their
root cause showed, and two that the measurement of the round showed.

### The receiver of a method was not its first parameter

A method written at the top level -- `fn Config::new(id : String) -> Config` --
has its parameters numbered from the receiver, and the call site
`config.new(id)` offers the receiver as the first argument. The analyser
numbered the parameters of such a function from the first argument, so the
taint of the receiver landed on the first argument and the taint of the first
argument landed on the second one.

The same was true for a method of a trait, whose parameters were numbered with
a `self` in front of them although the method already has one. The receiver of
a method is the parameter that is written as `self`, and a function that has no
such parameter has no receiver at all.

### A path in an interpolation was resolved to its first segment

`"value=\{user.name}"` is a read of the field `name` of `user`. The analyser
resolved the path of an interpolation to its first segment only, so it read the
whole record `user` instead of the field `name` of it.

### A call in an interpolation was read as a path

`"value=\{format(user)}"` is a call. The tool chain keeps the *text* of an
interpolation and not the expression it stands for, so the analyser read the
text as a path into a record. The text is now parsed again with the official
parser, at the place the interpolation has in its file, and the expression it
stands for is evaluated like any other expression.

### The path of a summary grew without end

A summary says which field of its owner the returned value is. The path of
that field grew in every round of the summary computation of a function that
calls itself, and the number of marks of such a value grew with it. The
summary of such a function now names **one** field of its owner, and a
function that calls itself has no summary of the field it returns.

`moonbit_Tracee` is the project that showed it: the scan of that project took
more than **230 s** before the bound and takes **1.7 s** with the build of this
round.

### The key of a function was the name of the function alone

The summary of a function and the seeds of its parameters were filed under the
name of the function and the name of its package. Two functions of one package
that have the same name and belong to different types -- `Config::new` and
`Sandbox::new` -- shared one summary and one set of seeds, so the summary of
one function was the summary of the other one.

The corpus has a project with **eight** functions named `new` in one package:
`moonbit_WindowsSandbox`. The taint of the fourth argument of
`ExecutionPlan::new` -- the environment -- landed on the fourth parameter of
`Sandbox::new`, and the whole sandbox was tainted because of it.

The key of a function now carries the name of its type, and the summary of a
function is the summary of that function and of no other one.

### The label of a summary never reaches a report

A label like `@@param:0.order` is the name of a step of the summary
computation and not a source of taint. The corpus showed such a label in a
report of `moonbit_AppContainer`, and the reason was the collision of the
keys: the summary of `AppDescriptor::new` was the summary of
`AppContainer::new`, and the field of the record that `AppContainer::new`
builds was read as the field of the record that `AppDescriptor::new` builds.

A label of the summary computation is now left out of a report, and a finding
that has no other label is not reported at all.

### The taint of the receiver did not cross into the method

The receiver of a method is the first parameter of the method, so the taint of
the receiver has to reach the body of the method. The analyser read the
receiver of a method as the first *argument* of the call, and the fix of the
first defect of this round left the receiver of the method with no taint at
all.

`moonbit_PlatformIO` is the project that showed it: the path of the Python
interpreter comes from the environment and reaches `@process.run`, the finding
was gone after the fix of the first defect, and it came back when the taint of
the receiver was given to the parameter it belongs to.

### A call that names a function without its type reached one function only

A call like `render(text)` does not say which `render` is called. The taint of
its arguments has to reach every function of that name in the package, or the
analysis reports a flow that does not happen and misses one that does.

The analyser knows the **group** of a call site: the functions of the same
package with the same short name. The taint of the arguments of such a call
reaches every function of the group, and every function of the group is given
the taint of the receiver of the call when the call is a method call.

`moonbit_PlatformIO` showed this one too: `@device.DeviceBackend::list_ports(backend)`
names the method of a trait and not the type that implements it, so the call can
mean any of the three implementations of the package.

### The evidence

Every defect of the round has a probe that says what the number was before the
change and what it is after it, and every probe has a control that says that
the analysis did not stop working. The numbers of the *before* column were
measured with the build of the tag `v0.1.7`, so that the column is a
measurement and not a recollection.

| Probe | Before | After |
| --- | --- | --- |
| the field of a record that a constructor built, read in an interpolation | 1 | 0 |
| the label of an enum value that a record holds | 1 | 0 |
| the tainted field of a record reaches the sink (control) | 1 | 1 |
| the whole record reaches the sink (control) | 1 | 1 |
| the argument of a method, in an interpolation | 0 | 1 |
| the argument of a plain function, in an interpolation | 0 | 1 |
| the argument of a method of a trait, in an interpolation | 0 | 1 |
| the argument of a top level method, in an interpolation | 0 | 1 |
| the argument of a plain function, bound and printed (control) | 1 | 1 |
| the argument of a plain function, printed directly (control) | 1 | 1 |
| the first argument of a plain function (control) | 1 | 1 |
| the argument of a top level method, bound and printed (control) | 1 | 1 |
| the argument of a method of a trait, bound and printed (control) | 1 | 1 |
| the field of the receiver of a top level method | 1 | 0 |
| the field of the receiver of a method of a trait | 1 | 0 |
| the receiver of a method that carries the taint (control) | 1 | 1 |
| the argument of a method of a trait that returns its argument | 0 | 1 |
| the argument of a top level method that returns its argument | 0 | 1 |
| the field of a record that a constructor built | 1 | 0 |
| the method of a record that a constructor built | 1 | 0 |
| the field of a record that a constructor built, under another name | 1 | 0 |
| the call in an interpolation | 0 | 1 |
| the source in an interpolation | 0 | 1 |
| two interpolations (control) | 1 | 1 |
| the qualified call of a method (control) | 1 | 1 |
| the call of a method (control) | 1 | 1 |
| two functions of one package with the same name keep their own summary | 0 | 1 |
| a function with the same name as another one keeps its own summary | 0 | 0 |
| the argument of a method of a trait reaches the value it returns | 0 | 1 |
| the taint of the receiver reaches the body of the method | 0 | 1 |
| the taint of an ambiguous call reaches every function of the name | 2 | 1 |

The last probe is the one that shows the last defect of the round: before the
change the probe reported **two** findings -- the sink of the second function
of the group, and the value of the first one read as the record reads -- and
after it reports the one finding that is left.

The probes of the first rounds of this project were **wrong** in a way that
had to be found out first: five of them wrote a method of a trait as
`impl S { fn get(self : S) }` or `impl S with { fn get(self : S) }`, and
neither of those is valid MoonBit -- a trait method is written
`impl Trait for S with get(self : S)`. The probes measured a parse error and
not the analysis, and their numbers were the numbers of a file that could not
be read. They were rewritten with the syntax of the language, and the numbers
of the rewritten probes are the ones in the table. Every probe of this round
reports **0** parse errors, so the number of a probe is a number of the
analysis and not a number of a file that could not be read.

### What the fix was worth on the corpus

The measurement was taken on the frozen snapshot of the corpus, with two builds
that differ in the fix and in nothing else.

| | before | after |
| --- | --- | --- |
| files scanned | 1123 | 1123 |
| files read in full | 1117 | 1117 |
| findings | 576 | **597** |

**41** findings are gone, **62** are new, and **10** findings are the same
finding with more origins than they had. Every one of the 41 findings that are
gone was read one by one, and every one of them was a false positive:

* **10** of them are the findings of `moonbit_WindowsSandbox`. The plan of the
  sandbox is a record that is built field by field, and its environment is
  cleaned by `sanitize_env` before it is used. The analyser read the whole
  record as tainted because of the environment and reported the workspace and
  the program of the sandbox with it.
* **26** of them are the findings of `moonbit_WireShark`. Their taint was the
  receiver of a method call, and the receiver of a method call was the first
  *argument* of that call -- the taint of the command line reached the
  receiver of `render_status` and of `render_packet_list`, and the fields of
  that receiver were read as the record reads. The command line does not reach
  the status of a capture.
* **1** of them is the finding of `moonbit_TCPDump`: the reason why a capture
  stopped is printed on the standard error channel, and every assignment of
  that field in the file is a fixed text.
* **4** of them are the findings of `moonbit_VisualExpert`. Their taint was the
  command line as well, and the command line does not reach the symbol that is
  printed. The file that the symbol comes from does reach it, and the
  analyser does not model that flow in either build: the report of that
  project carries no `file` label at all.

Every one of the 62 findings that are new is a flow that happens. The ones
that are worth naming:

* `moonbit_QiAnXin` reports the query of its event store with the host id of
  the command line in it. The rule `query` is a rule for a database and it
  matches every method of that name, an in-memory store included.
* `moonbit_CheatEngine` and `moonbit_IDA` report the rendering of the records
  that the command line and the analysed file filled.
* `moonbit_WireShark` reports the filter expression of the command line that
  reaches the evaluator of the filter and the rendering of the expression.
* `moonbit_PlatformIO` reports the path of the Python interpreter of the
  environment that reaches `@process.run`.

The ten findings that changed are the same findings with more origins: the
file that is read twice reaches the same sink through two paths now, and the
two origins are both in the report.

One scan of the frozen corpus takes **407 s** against **231 s** before the
change. The two builds were measured one after the other on the same machine,
project by project, so the difference is the change and not the load of the
machine. The one project the round made pathological -- `moonbit_Tracee`,
whose summary grew without end -- went from more than 230 s to 1.7 s.

**Round 10 measured what this cost was, and it was not what this round
thought.** The reading here was that the round resolves the fields of a record
at every call and names the field that a method returns, and that the corpus
pays for the two. The corpus pays for something else: the re-parsing of the
interpolations, which this round added. The numbers above are measurements
and they stand; the reading of them was a guess, and it was the wrong one.

## Round 10

**The analyser spent most of its time parsing the same text again.** The ninth
round made the text of an interpolation an expression that is parsed with the
official parser, and the parser was called once for every evaluation of that
interpolation. The body of a function is evaluated again and again -- the
summary of a function is computed in rounds, and every round evaluates every
body -- so the text of one interpolation was parsed dozens of times.

### The measurement that opened the round

One scan of the frozen corpus took **407 s** after round 9 and **231 s** before
it, and round 9 did not say why. Its own reading was that the round resolves the
fields of a record at every call and names the field that a method returns, and
that the corpus pays for the two. **That reading is wrong**, and the tenth round
measured the cost instead of guessing at it.

The first thing the measurement had to say was about the measurement itself:
**the time of a scan of the corpus is not a number that means one thing.** The
same build, on the same frozen corpus, took 407 s in the measurement of round 9
and 1160.4 s in the measurement of the tenth round -- almost three
times as long. The same build on the live corpus took 417 s in a single scan of
the tenth round and 652.2 s in the measurement below, a drift of one and
a half. The corpus did not move: one project measured in the live corpus
and in the frozen snapshot of it gave nearly the same time in both places
(DependencyWalker 80.2 s against 86.7 s, WireShark 52.3 s against 47.4 s, and
the same findings in both). The machine moves, and on the frozen corpus it
moved by a factor of almost three.

So the two builds are measured **one after the other on every project** of the
corpus: the drift of the machine is inside every pair, and it cancels out. What
a pair says is the difference of the two builds and not the speed of the
machine.

### The cost of the re-parsing

The parser of the tool chain keeps the text of an interpolation and not the
expression, because the expression is only needed to build the tree of the
file. Round 9 parses that text again, with the official parser, at the place
the interpolation has in its file.

A function body is evaluated once per round while the summary of the function
is computed -- up to sixteen rounds -- and once per round again while the seeds
of its parameters are computed, and once more when the findings are collected:
the text of an interpolation is parsed up to **33 times** for the same place,
and the parse of a place is a whole parse of a whole file -- the text is put at
the line and the column it has in its file, so that the positions of the
expression are the positions of the code.

### The fix

The expression of a place is parsed once and kept. The key of the cache is the
place -- the file, the line, the column and the text -- because the expression
of a place carries the positions of that place: a sink inside an interpolation
is reported at the line of that interpolation, and a cache that kept the
expression of the text alone would report the line of another interpolation
that holds the same text. The regression test of the round is exactly that: the
same text of an interpolation at two places of a file, and the sink of each of
them is reported at its own line.

### What the fix is worth

| | before | after |
| --- | --- | --- |
| one scan of the corpus (70 projects, 1142 files) | 652.2 | 296.5 |
| one scan of the frozen corpus (69 projects) | 1160.4 | 350.3 |

One scan of the corpus takes **45.5%** of the time it took before. The
project that was the worst before, `moonbit_KuiwanCodeSecurity`, went from 156.5 to
64.6.

Every finding is the same: **617** findings on the corpus and
**597** findings on the frozen corpus, before and after, in the
same places, and the 70 scan outputs of the corpus are the same
files, byte for byte. The fix takes the time back and it does not change one
thing the analyser says.

## Round 11

**Two definitions of the same name in one package fought over one summary.** The
summary of a function was *replaced* by the summary that the next round of the
fixpoint computed, and a project that keeps one file per build target has two
definitions of the same name in one package. The two replaced each other, round
after round, and the fixpoint of the summaries never settled: it ran its
sixteen rounds -- the limit -- for every project of the corpus, every time.

### The question the tenth round left open

The tenth round left a question open: one file of the corpus was scanned in
195 s in one run and in 667 s in another, and nothing explained the
difference. The eleventh round asked whether the *work* of the analyser is the
same from run to run, because the time of a run on this machine moves by a
factor of three and cannot answer that.

A build that counts its own work answers it: the number of rounds of every
fixpoint and the number of function bodies that were evaluated. That number
does not depend on the machine. Five scans of one project of the corpus gave
the same count every time -- the analyser is deterministic, and the 195 s and
the 667 s were the machine and not the analyser.

But the count said something else: **the fixpoint of the summaries never
settled.** It ran its sixteen rounds -- the limit -- every time.

### The two definitions

The build was asked which summary never settles, and it named them:
`moonbit_KuiwanCodeSecurity` has **17** of them, `moonbit_DependencyWalker`
has **2**, and their summaries have two shapes that alternate.

The reason is that a project that keeps one file per build target has two
definitions of the same name in one package. `moonbit_DependencyWalker` keeps
`read_text_file` in `fs_native.mbt` -- which reads the file -- and in
`fs_other.mbt` -- which says that the target cannot read files -- and `main` in
`entry_async.mbt` and in `entry_sync.mbt`. The key of a function is its
package and its name, so the two definitions share one summary, and the
summary of one replaced the summary of the other.

Three things follow from it, and all three are defects:

* The fixpoint never converges, so every scan paid for sixteen rounds of the
  summaries whatever the project needed.
* The summary that survived was the one of the definition that came last in
  the order of the files -- and the order of the files is the order of the
  file system, which is not sorted. **The report of a project depended on the
  order of its directory.**
* The taint that only one of the two definitions has was lost whenever the
  other one won. The content of the file that `read_text_file` reads was not
  in the summary in half of the rounds, and the reports of
  `moonbit_DependencyWalker` named only the command line as the origin of 33
  flows that the content of the file reaches as well.

### The fix

What the analyser knows about a function only grows: a flow that was seen in
one round is a flow that happened, and the round that follows does not make it
untrue. So the summary that a round computes is **merged** into the summary
the analyser already has -- the marks, the parameters, the fields and the
projections of both are kept -- the way the seeds of the parameters are merged
already.

The summary of a name is then the summary of every definition of that name,
and that is the right answer: a call that names the function may mean either
definition, because only one of them is compiled for the target that is
built.

| | before | after |
| --- | --- | --- |
| rounds of the fixpoint of the summaries, `moonbit_DependencyWalker` | 16 | **4** |
| function bodies evaluated there | 2336 | **584** |
| rounds of the fixpoint of the summaries, `moonbit_KuiwanCodeSecurity` | 16 | **9** |
| function bodies evaluated there | 12144 | **6831** |

`moonbit_WireShark` has no two definitions of one name, and its fixpoint
settled in seven rounds before the fix and settles in seven rounds after it:
the fix does not make the fixpoint slower anywhere.

### What the fix is worth

| | before | after |
| --- | --- | --- |
| one scan of the corpus (70 projects, 1142 files) | 271.7 | **252.3** |

One scan of the corpus takes **92.9%** of the time it took before. The two
projects that have two definitions of one name are the ones that gain the
most: `moonbit_KuiwanCodeSecurity` went from 55.5 s to 42.3 s and
`moonbit_DependencyWalker` from 15.4 s to 10.7 s.

The findings are the same: **617** findings before and **617** after, in the
same places, with the same sinks and the same arguments. Four projects of the
corpus report more than they did, and every one of the four reports the same
finding with more of the truth in it:

* **`moonbit_DependencyWalker`** names the content of the file that
  `read_text_file` reads as an origin of the flow, next to the command line,
  in **33** findings. The flow is real -- `load_graph` reads the file, and the
  graph it builds is what `graph_output` renders -- and the report named only
  the command line before.
* **`moonbit_PE-bear`, `moonbit_Tetragon` and `moonbit_Themida`** name the
  fields the taint travelled through -- the `source`, the `sink` and the
  `detector` of `moonbit_Tetragon` -- which the summary of the second
  definition of `main` had taken away.

## The final scan

69 projects, 1123 files, 1117 read in full, 6 not.

| | |
| --- | --- |
| Findings | **597** in 33 projects; 36 projects are clean |
| Severity | 86 critical, 120 high, 163 medium, 228 low |
| Taint label | 554 `cli`, 181 `env`, 168 `file`, 18 `http`, 19 `stdin` — one finding can carry several labels, so they do not add up to the number of findings |
| Most frequent sinks | `print*` 220, `render*` 163, `eval` 58, `write_text` 37, `read_text` 26, `fs.mkdir` 14, `read_file*` 14, `process.run` 11, `eprintln` 8, `query` 7 |

The table was measured with the build of the tag `v0.1.9`, and the published
artefact says the same over the same 69 projects -- 597 findings in 33 of
them, 36 clean, the same severity -- with one label more: **201** `file` where
the table says 168. The difference of 33 is the eleventh round: with the build
of the table `moonbit_DependencyWalker` named the content of the file in no
finding at all, and the published artefact names it in 33.

The live corpus gives the same picture with one project more: **617 findings**
in 34 projects, 36 clean, 86 critical, 130 high, 165 medium, 236 low. The
findings of the 69 projects that both corpora hold are the same, one by one.

The published artefact says the same about the live corpus. `moonx
riantr/LunaSanitizer@0.1.10` -- the wasm the registry holds -- reads the 70
projects of the corpus and finds **617** findings in 34 of them, 36 projects
clean, 86 critical, 130 high, 165 medium and 236 low, over 1142 files: the
numbers of the live corpus, read off the artefact the release made and not off
a build that is gone.

The whole corpus took 61.4 s with it. The rounds were measured with the
native debug build of the repository, which is another artefact and another
target, so the seconds are not comparable; the findings are, and they are the
same.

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
files, the same 1117 that are read in full, the same 6 files that cannot be
read and the same 576 findings as the frozen snapshot the measurement was
made on, in 69 of 69 projects.

The same holds for round 8: a scan of the live corpus with the build of
round 8 counts the same 1123 files, the same 1117 that are read in full, the
same 6 files that cannot be read and the same 576 findings, and the report
of every one of the 69 projects is the same file byte for byte as the report
of the build of round 7.

The same holds for round 9: a scan of the live corpus with the build of round
9 counts 70 projects, 1140 files, 1134 that are read in full, the same 6 files
that cannot be read and 617 findings. The corpus grew by one project since the
snapshot was taken -- `moonbit_Checkmarx`, with 17 files and 20 findings -- and
the report of every one of the 69 projects of the snapshot is the same file,
line for line, as the report of the frozen scan.

## The second corpus

The projects that Qoder works on live under `D:\src\qoder\Projects`, and
they are a corpus of their own: the analyser had never seen them, and they
are written against a different generation of the standard library.

| | |
| --- | --- |
| Path | `D:\src\qoder\Projects` |
| Projects | 40 -- every directory of it that holds MoonBit sources, except the scratch directory `.rtsan_probe` and `LesionAnalysis`, which is a .NET solution |
| Files | 1465 read by the analyser, 1459 of them read in full, 6 not |
| Parse errors | 34, in those 6 files |
| Findings | **663** in 29 projects; 11 projects are clean |

The 1465 files are not only the sources of the projects: 602 of them are the
copies of the standard library that two of the projects hold -- 168 in
`moonbit_DependencyWalker\.repos\moonbitlang\x\0.5.7` and 434 in
`moonbit_PumaScan\.tmp`, where the copies of the `lexer`, of the `parser` and
of the `x` collection are. The analyser skips `_build`, `.mooncakes`, `.git`
and `node_modules`, and it does not skip `target`, so those copies are read
with the sources of the projects that hold them. The findings of the corpus
are about both, and the copy of the `x` collection is the one that shows
which generation of the `fs` package the projects are written against.

The scan with the published analyser took 524.3 s. The severity of the 663
findings is 45 critical, 176 high, 151 medium and 291 low, and their taint
labels are 714 `cli`, 210 `env`, 57 `stdin` and 45 `file`.

## Round 12

### The two generations of the `fs` package

The scan of the second corpus found this defect in the analyser itself:

**The rules of the policy named the older generation of the `fs` package.**
The package moved: `moonbitlang/async/fs` and `moonbitlang/core/async/fs` say
`mkdir`, `rmdir` and `readdir`, while `moonbitlang/x/fs` says `create_dir`,
`remove_dir` and `read_dir`; the readers of the older ones are `read_text`
and `read_file`, the readers of the current one are `read_file_to_string`
and `read_file`. The rules named the older generation, and this corpus is
written against the newer one.

The names were not guessed: the corpus holds a copy of both generations --
`moonbit_DependencyWalker\.repos\moonbitlang\x\0.5.7\fs` is the current
`moonbitlang/x/fs` and `moonbit_Codacy\.mooncakes\moonbitlang\async\src\fs`
the older `moonbitlang/async/fs` -- and the rules name the functions of the
older one.

Two things follow from it, and both are defects:

* **A directory that a project creates, removes or reads was invisible.**
  The rules `fs.mkdir`, `fs.rmdir` and `fs.readdir` name functions of a
  package that this corpus does not use, and the calls that it makes --
  `fs.create_dir` 37 times, `fs.remove_dir` 34 times and `fs.read_dir` 28
  times -- are matched by no rule at all. A path that came from the command
  line and reached one of them was not reported.
* **The content of a file was not a source.** The sources named `read_text`,
  `read_binary` and `read_lines`, the readers of the older generations; the
  readers of the current one, `read_file_to_string` (73 places),
  `read_file_to_bytes` (32 places) and `read_file` (26 places), were not
  sources. A file that is read with a fixed path carried no taint at all, so
  what the file said was invisible wherever it went, and a file that is read
  with a tainted path carried the taint of the path instead of the taint of
  the content.

The first corpus calls none of `create_dir`, `remove_dir`, `read_dir` and
`read_file_to_string`, but five of its projects read a file all the same, and
the content of what they read was not a source there either:
`moonbit_EMET` and `moonbit_KuiwanCodeSecurity` call `fs.read_file` of the
older generation 21 times, `moonbit_CFFExplorer` and `moonbit_checksec` call
`fs.read_file_to_bytes` of the current one 3 times, and `moonbit_Ghidra` has
a `read_file` of its own. The rules of the round therefore change the first
corpus as well, and the measurement below says by how much. The numbers of
the earlier rounds stay the numbers of their own releases; they are not
rewritten, but the release of this round finds more in the first corpus than
the release before it did.

### The census of the call names

The census of the call names of the second corpus says where the gap is:
21,631 names, of which the rules of the policy cover 278. Every qualified
call of the corpus was looked at as well, package by package: the only calls
of the standard library that no rule covers are the three directory
operations and the two readers above. One more reader is covered, but only
as a sink: the rule `read_file*` names `fs.read_file` as a path, and what
that call returns is the content of the file. The rest are the projects'
own modules -- `nativemem`, `construction`, `policy`, `scanner` and the rest
-- and the functions of the standard library that touch nothing dangerous,
such as `fs.path_exists`, `fs.is_file` and `fs.file_size`.

### The evidence

The defect was pinned by nine probes, and every one of them was run against
the published build before the analyser was changed:

| probe | what it calls | the published build | after the change |
| --- | --- | --- | --- |
| `create_dir` | `@fs.create_dir` | 0 findings | 1 |
| `remove_dir` | `@fs.remove_dir` | 0 findings | 1 |
| `read_dir` | `@fs.read_dir` | 0 findings | 1 |
| `read_fixed` | `@fs.read_file_to_string` with a fixed path | 0 findings | 1, the origin is `file` |
| `read_tainted` | `@fs.read_file_to_string` with a tainted path | 2 findings, the origin is `cli` | 2, the origins are `cli` and `file` |
| `read_file_fixed` | `@fs.read_file` with a fixed path | 0 findings | 1, the origin is `file` |
| `mkdir` | `@fs.mkdir`, the older generation | 1 finding | 1 |
| `write_to_file` | `@fs.write_string_to_file` | 1 finding | 1 |
| `read_text` | `@fs.read_text`, the older generation | 2 findings, the origins are `cli` and `file` | the same |

The last three are the controls: the rules that already exist must keep
working, and they do. The readers are a source and a sink at the same time,
so a reader with a tainted path is reported twice -- once for the path it
reads and once for the content it returns.

### The fix

The policy of the default rules names the operations of both generations of
the `fs` package:

* the sinks `fs.create_dir`, `fs.remove_dir` and `fs.read_dir` join
  `fs.mkdir`, `fs.rmdir` and `fs.readdir`;
* the sources `read_file_to_string`, `read_file_to_bytes` and `read_file`
  join `read_text`, `read_binary` and `read_lines`.

The rules of the older generation are not wrong -- `moonbitlang/async/fs`
really has `mkdir`, `rmdir`, `readdir`, `opendir`, `create` and `remove` --
so they stay, and the names of the newer one join them.

The regression tests of the round are five: two in the policy and three in
the analysis. They fail without the change -- the directory is not reported,
and the content of a file that is read with a fixed path is not reported
either -- and they pass with it. The suite is 820 tests, and the five of
them are the only ones that fail when the change is taken back.

### What the fix is worth on the corpus

Both corpora were scanned again, with the build of the tag `v0.1.10` and
with the build of the round, measured one after the other on every project,
so that the drift of the machine is inside every pair and cancels out. The
counts do not depend on the build: over the 24 projects that were measured
with all three of them -- the published wasm, the debug build and the release
build of the tag -- the number of findings is the same.

| corpus | findings before | findings after | new | gone | with more of the truth in it |
| --- | --- | --- | --- | --- | --- |
| the second corpus (40 projects, 1465 files) | 663 | 701 | 38 | 0 | 222 |
| the first corpus (70 projects, 1142 files) | 617 | 631 | 14 | 0 | 42 |

Not one finding of either corpus is gone. The rules of the older generation
are still there, and the rules of the round only add what they did not say.

The findings that appeared are of two kinds:

* **The directory operations of the current generation are named now.** The
  second corpus reports `fs.create_dir` 6, `fs.read_dir` 18 and
  `fs.remove_dir` 1 more than it did, and every one of them is a path that
  comes from the command line or from the environment and that reaches a
  directory the project creates, removes or reads.
* **The content of a file is a source now.** 13 findings of the second
  corpus appeared because of it -- `render*` 8, `print*` 3 and
  `write_*file*` 2 among them -- and 222 findings that were reported before
  name the content of the file as an origin of the flow next to the command
  line or the environment. The first corpus gains 14 findings the same way,
  and 42 of its findings say more now.

The two builds take 1028.3 s and 1026.6 s over the second corpus, and
79.8 s and 82.9 s over the first one. They are the times of two native
release builds and not of the published wasm, and the machine drifts, so they
are a note and not a measurement.

## Round 13

### The standard input and the standard output of the standard library

The scan of the second corpus found this defect in the analyser itself:

**The policy of the default rules did not know the standard input and the
standard output of the standard library.** The readers of the standard
input are `read_line`, `read_all` and `read_until`, and the policy named the
first two. The writers of the standard output and of the standard error are
`print*` and `eprintln` for the builtins -- and the `stdio` package writes
to both channels as well, with `write` in one generation of the package and
with `write_string` on the text view of the channel in the current one. No
rule named either of them, so a tainted value that a program prints was not
reported at all.

Two projects of the corpus print a value that the scan already knows is
tainted:

* `moonbit_Merico\cli\main\main.mbt:346` writes the report of a scan to the
  standard output, and the report is rendered at line 368, where the scan
  reports the taint of the file it read;
* `moonbit_YAG-Suite\cmd\main\main.mbt:286` writes the generated program to
  the standard output, and the program is generated from a rule file that the
  scan reads at line 279.

The rule of the text writers could not even be written. The candidates of a
method call keep the name of the receiver only when the receiver is a single
name, and the receiver of `@stdio.stdout.text.write_string` is a path of
names, so the path was lost and the only candidate left was the name of the
method -- `write_string`, which is also the name of the method of the builder
of a string. A rule that named the name alone would report every builder of
a string.

### The census of the calls whose receiver is a path of names

The census of the twelfth round counted the call names of the corpus and
found the names that no rule of the policy covers; that census is
exhausted, because the rules of the policy cover what the corpus calls.
This round asks a different question of the same corpus: the corpus is
written in the syntax of the current toolchain, where a call of a value of a
package is written `@pkg.name.member(...)`, and the receiver of such a call
is a path of names.

The census counts them: 11624 calls in 1488 distinct paths, and twenty-nine
of them have more than one segment in the path of the receiver. Seven are
calls of the `stdio` package:

| call | how many | where |
| --- | --- | --- |
| `stdio.stdout.write` | 3 | `moonbit_Merico\cli\main\main.mbt:323` |
| `stdio.stderr.write` | 4 | `moonbit_Merico\cli\main\main.mbt:332` |
| `stdio.stdout.text.write_string` | 1 | `moonbit_YAG-Suite\cmd\main\main.mbt:286` |
| `stdio.stderr.text.write_string` | 1 | `moonbit_YAG-Suite\cmd\main\main.mbt:18` |
| `stdio.stdin.text.read_all` | 2 | `moonbit_YAG-Suite\cmd\main\main.mbt:213` |
| `stdio.stdin.text.read_line` | 3 | `moonbit_SnappyTick\cmd\main\main.mbt:117` |
| `stdio.stdin.read_all` | 1 | `moonbit_PumaScan\.tmp\parser\cmd\mq\main.mbt:51` |

The first corpus says the same: `stdio.stdout.write` twice in
`moonbit_ProcMon\cmd\main\main.mbt:773`, `stdio.stdin.text.read_until`
twice in `moonbit_IDA\cmd\main\main.mbt:131` and once in
`moonbit_BurpSuiteProfessional\cmd\burp\main.mbt:141`, and
`stdio.stdin.read_until` once in `moonbit_WireShark\src\cmd\main\main.mbt:254`.

### The evidence

The defect was pinned by eleven probes, and every one of them was run
against the published build before the analyser was changed:

| probe | what it calls | the published build | after the change |
| --- | --- | --- | --- |
| `stdout_write` | `@stdio.stdout.write` | 0 findings | 1 |
| `stderr_write` | `@stdio.stderr.write` | 0 findings | 1 |
| `stdout_text` | `@stdio.stdout.text.write_string` | 0 findings | 1 |
| `stderr_text` | `@stdio.stderr.text.write_string` | 0 findings | 1 |
| `read_until` | `@stdio.stdin.text.read_until` | 0 findings | 1, the origin is `stdin` |
| `println` | `println` | 1 finding, the origin is `cli` | the same |
| `eprintln` | `eprintln` | 1 finding, the origin is `cli` | the same |
| `read_line` | `@stdio.stdin.text.read_line` | 1 finding, the origin is `stdin` | the same |
| `read_all` | `@stdio.stdin.text.read_all` | 1 finding, the origin is `stdin` | the same |
| `write_file` | `@fs.write_string_to_file` | 1 finding, the origin is `cli` | the same |
| `builder` | `out.write_string` of a `StringBuilder` | 0 findings | 0 findings |

The last six are the controls: the rules that already exist must keep
working, and they do. The `builder` probe is the one that says where the
line is: the name of the method of the text view of the standard output is
`write_string`, and so is the name of the method of the builder of a
string.

### The fix

Two changes, and both of them are needed:

* the analyser keeps the path of the receiver of a method call, so that a
  rule can name the operation of the standard library that is reached
  through a value of a package. The candidates of a call are the whole path
  of the receiver with the name of the method, then the path without its
  first segment, and so on, and the name of the method alone. The change
  adds candidates and removes none, so every rule that matched a call
  before matches it still;
* the policy of the default rules names the third reader of the standard
  input and the writers of the standard output and of the standard error.
  The source `read_until` joins `read_line` and `read_all`, and the sinks
  `stdio.stdout.write`, `stdio.stderr.write`,
  `stdio.stdout.text.write_string` and `stdio.stderr.text.write_string`
  join `print*` and `eprintln`. The label of the new sinks is `output` and
  their severity is `Low`, the same as the builtins.

The regression tests of the round are four: one in the policy and three in
the analysis. They fail without the change -- the standard output is not a
sink and `read_until` is not a source -- and they pass with it. The suite
is 824 tests, and the four of them are the only ones that fail when the
change is taken back.

### What the fix is worth on the corpus

Both corpora were scanned again, with the build of the tag `v0.1.11` and
with the build of the round, measured one after the other on every project,
so that the drift of the machine is inside every pair and cancels out.

| corpus | findings before | findings after | new | gone |
| --- | --- | --- | --- | --- |
| the second corpus (40 projects, 1465 files) | 701 | 706 | 5 | 0 |
| the first corpus (70 projects, 1142 files) | 631 | 631 | 0 | 0 |

Not one finding of either corpus is gone: the rules of the round only add
what the rules before them did not say.

Five findings appeared in the second corpus, and every one of them is a
value that a program prints:

| finding | the sink |
| --- | --- |
| `moonbit_Merico\cli\main\main.mbt:323` | `stdio.stdout.write` |
| `moonbit_Merico\cli\main\main.mbt:332` | `stdio.stderr.write` |
| `moonbit_PumaScan\.tmp\parser\cmd\moonfmt\main.mbt:17` | `stdio.stderr.write` |
| `moonbit_PumaScan\.tmp\parser\cmd\moonfmt\main.mbt:26` | `stdio.stdout.write` |
| `moonbit_YAG-Suite\cmd\main\main.mbt:286` | `stdio.stdout.text.write_string` |

The first corpus does not change. The `read_until` of the first corpus is
in `moonbit_IDA\cmd\main\main.mbt:131` and in
`moonbit_WireShark\src\cmd\main\main.mbt:254`, and the line that is read
there reaches the console of the project -- `emit` in `moonbit_IDA` -- and
not a sink of the policy: the rules of the policy name the calls of the
standard library, and the console of a project is the project's own. That
is the limitation that the rules match on the name of a call, and it is in
the list below.

The two builds take 1048.1 s and 1120.5 s over the second corpus, and
113.7 s and 120.2 s over the first one. They are the times of two native
release builds and not of the published wasm, and the machine drifts, so
they are a note and not a measurement.

### The time of the scan

The scan of this round took 1137.1 s with the published analyser, where the
scan of the twelfth round took 524.3 s with the published one before it.
The difference is not the release: the two published versions, measured one
after the other on the same machine, take the same time.

| project | the published v0.1.10 | the published v0.1.11 |
| --- | --- | --- |
| `moonbit_PumaScan` | 964.3 s | 964.8 s |
| `moonbit_AFL` | 6.7 s | 7.3 s |
| `moonbit_Sangfor` | 5.3 s | 6.1 s |
| `moonbit_YAG-Suite` | 3.3 s | 3.7 s |
| `moonbit_Sourcetrail` | 1.0 s | 1.2 s |

The native release build of the same sources takes the same time as it did
on the twelfth round -- 1048.1 s over the second corpus against the
1028.3 s of that round -- so the machine of the two days is the same
speed, and the difference of the two scans is in the way the published
build runs and not in the analyser.

The 524.3 s of the twelfth round cannot be reproduced today: the published
v0.1.10 needs 964.3 s for `moonbit_PumaScan` alone, where the whole corpus
of that scan took 524.3 s. The number stays where it is, as the number of
that round, and it is not a number to compare with.

## Round 14

### The number of findings is not the number of flows

A finding is not its head line alone. It carries the origins that reach its
sink, and the report says how many findings it holds. Two versions of the
analyser can therefore move the flows behind the findings and still say the
same number: a source that a round adds can light up findings that already
exist, reached by another origin, and no finding is new.

The thirteenth round is that case, and this round measured it on the same two
trees with the two published analysers:

| corpus | findings v0.1.11 | findings v0.1.12 | origins v0.1.11 | origins v0.1.12 |
| --- | --- | --- | --- | --- |
| the first corpus | 631 | 631 | 1096 | 1184 |
| the second corpus | 701 | 706 | 1406 | 1420 |

The first corpus moves by **88** origins and by **0**
findings, and nothing else moves: `cli`, `file`, `env` and `http` are the same
on both sides, and every severity is the same. The second one moves by
5 findings and by 14 origins.

Three projects hold the 88 origins of the first corpus:

| project | findings | origins | origins of the standard input |
| --- | --- | --- | --- |
| `moonbit_IDA` | 44 | 96 -> 137 | 0 -> 41 |
| `moonbit_WireShark` | 37 | 39 -> 73 | 0 -> 34 |
| `moonbit_ProcMon` | 14 | 25 -> 38 | 4 -> 17 |

### What the record of the thirteenth round said

The record of that round says the first corpus does not change, and gives a
reason: *"the line that is read there reaches the console of the project --
`emit` in `moonbit_IDA` -- and not a sink of the policy"*.

The corpus says something else. `emit` in `moonbit_IDA` is
`for l in lines { println(l) }`, and `println` is a sink of the policy: the
finding `cmd/main/main.mbt:20:5` is in both reports and the origin of the
standard input joins it. The value reaches 41 findings in
`moonbit_IDA`, 34 in `moonbit_WireShark` and 17 in
`moonbit_ProcMon`, among them the `eval` sink of `moonbit_WireShark`
(critical) and its `write_binary` sink (path). What is true is narrower than
what was written: the value reaches sinks that were already reached by
another origin, so the number of findings does not move.

That sentence is not rewritten here. The record of the thirteenth round is a
document of that round; this section is where the correction lives, with the
number that shows the difference and the instrument that was missing.

### The census was read as a list of places

The census of the thirteenth round keeps every call name with the number of
times it is called and with **the first place** it was found, so
`stdio.stdin.text.read_until` holds the count 2 and the place `moonbit_IDA`.
The document of that round then named three sites for a count of two, and the
third one was the site of `read_line` in `moonbit_BurpSuiteProfessional`. The
first corpus reads the standard input in four places, and
`moonbit_ProcMon`'s `cmd/main/main.mbt:774` is behind 13 of the
88 origins.

### The report says how many origins it carries

`src/dataflowsanitizer/report/report.mbt` has a new function

```moonbit
pub fn count_origins(findings : Array[Finding]) -> Int32 {
  let mut total = 0
  for finding in findings {
    total = total + finding.taints.length()
  }
  total
}
```

and both report entry points -- `src/driver/scan.mbt`, which is what
`moonx riantr/LunaSanitizer` runs, and `src/dataflowsanitizer/cli/cli.mbt` --
print it as a stable line next to the number of findings:

```
FINDINGS	44
ORIGINS	137
```

The number counts **pairs**, one for every finding and every origin the
finding carries, because that is what a round's difference is made of: a
finding that gains an origin keeps its place and the pair count moves by
exactly one. A count of distinct source sites would answer another question
and would not move when an existing finding gains another origin of a source
it already had.

### The evidence

Every number of this section is a number of a run:

* `maked/evidence/round-14-1-scan.md` -- the two corpora with the published
  analyser, and the four scans behind the table above;
* `maked/evidence/round-14-2-probe.md` -- three probes, expectations fixed
  before the change, run against `riantr/LunaSanitizer@0.1.12`: one sink with
  two origins reads `FINDINGS 1` and no origin, and the JSON of the same run
  holds two;
* `maked/evidence/round-14-3-fix.md` -- the change, the two tests, and the
  mutation that makes one of them fail: the body of `count_origins` changed
  to return the number of findings fails
  `src/dataflowsanitizer/report/report_test.mbt:56` with `2 != 4`, and nothing
  else.
* `maked/evidence/round-14-4-record.md` -- the two builds measured one after
  the other on every project of both corpora, read as findings with their
  origins.

### What the change is worth on the corpora

Nothing moved, and that is the measurement: the change is in the report and
not in the analysis.

| corpus | projects | findings before | findings after | origins before | origins after | `ORIGINS` printed |
| --- | --- | --- | --- | --- | --- | --- |
| the first corpus | 70 | 631 | 631 | 1184 | 1184 | 70 |
| the second corpus | 40 | 706 | 706 | 1420 | 1420 | 40 |

Every finding is the same finding, in the same place, with the same
origins, on both corpora: 0 of 110 projects moved. What the round
adds is that the report now states the number a count of findings
cannot see, and the case it was written for is the thirteenth round:
88 origins with 0 findings.

### The time of the two builds

The two builds take 94.2 s over the first corpus and 934.4 s
over the second one, wall clock of a machine that runs other work as well, so
they are a note and not a measurement.

## What the scan still does not see

* **The rules match on the name of a call.** A function of your own named
  `eval` is matched by the `eval` sink, and a method of your own named
  `args` is matched by the `args` source. The label and the origin are in
  every report, so such a match can be ruled out by reading it.
* **A qualified rule reads the package name off the call site**, which is
  the name the *source* uses. A project that imports the package under
  another name is not recognised; the rule has to be added to a policy file.
* **6 files cannot be parsed at all**, and the parser reported 16 errors in
  them. That is an upstream gap of `moonbitlang/parser`, and the scan says
  *incomplete* instead of *clean* for every target that holds one.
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
* **A record that comes from the caller carries the taint of the whole
  record.** The summary of a function says which field of its result carries
  which taint, so a record that a known function returns keeps its fields
  apart. A record that is a parameter of the function that reads it carries
  the taint of the whole record, and every field of it is read as the record
  reads.
* **The taint of the receiver of a method crosses into the method as the taint
  of the whole record.** The receiver is the first parameter of the method, and
  the analyser does not know which field of it holds the taint, so a field of
  the receiver is read as the record reads.
* **A call whose name is shared by several functions of the package reaches all
  of them.** The taint of the arguments of such a call is given to every
  function of that name, and the summary of the callee is the summary of the
  function that the call names most precisely.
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
