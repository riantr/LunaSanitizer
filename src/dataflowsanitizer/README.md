# DataFlowSanitizer

A taint analysis engine (data flow sanitizer) for [MoonBit](https://moonbitlang.com).

It tracks data from *sources* of untrusted input (standard input, command line
arguments, environment variables, network payloads, …) to *sinks* where that
data becomes dangerous (shell commands, SQL queries, file paths, templates),
and reports every flow it finds together with the path the data travelled.

The engine is written in MoonBit and is built on top of the official
[`moonbitlang/parser`](https://github.com/moonbitlang/parser) package, so it
understands the full MoonBit grammar.

## Quick start

```bash
# build everything
moon build

# analyse a project
moon run cmd/main path/to/project

# machine readable output
moon run cmd/main path/to/project --json

# use a custom policy
moon run cmd/main path/to/project --config policy.json

# the usage message (the `--` keeps moon from eating the flag)
moon run cmd/main -- --help
```

The command exits with `0` when no flow reaches a sink, `1` when at least one
flow was found, `2` when the tool could not run (bad arguments, unreadable
policy) and `3` when no flow was found but the target could not be read in
full. That makes it usable as a CI gate.

`3` is the exit code that keeps the gate honest. A file the parser could
not read is not analysed, so a target with such a file has **not** been
shown to be free of taint flows; the scan says so instead of reporting it
as clean.

Sample output:

```
app.mbt:11:3: critical: tainted data reaches the sink 'exec' (command) [argument 0]
    in function run_command
    taint 'stdin' originates at app.mbt:6:3
    flows through app.mbt:16:3
    flows through app.mbt:17:3
```

## Packages

| Package    | Purpose                                                          |
| ---------- | ---------------------------------------------------------------- |
| `taint`    | the taint lattice, the policy (sources, sinks, sanitizers) and the JSON policy loader |
| `analysis` | the static engine: AST walking, intra-procedural propagation, inter-procedural summaries |
| `project`  | discovery of MoonBit files and parsing them into analysable units  |
| `report`   | rendering of the findings as text or JSON                          |
| `runtime`  | a small dynamic taint tracker for use inside MoonBit programs       |
| `cli`      | the command line interface: options, usage, policy loading         |
| `cmd/main` | the executable, a thin wrapper around `cli`                        |

## How the analysis works

### 1. Parsing

`project::load` walks a directory tree, skips `_build`, `.mooncakes`, `.git`,
`target` and `node_modules`, and parses every `.mbt` file with
`@parser.parse_string`. Each file becomes a `CodeUnit` that knows its package
name (the directory it lives in) and its top level items.

The loader keeps track of what it could **not** read:

* a file the parser rejected is reported with the position of the problem
  (`file:line:column: message`), so the first position names the construct
  the parser does not know -- the parser rejects every token it cannot make
  sense of, and the rest of the cascade sits after it;
* such a file still becomes a `CodeUnit`, because the parser recovers and
  returns the part it understood, but it is counted as *not covered*;
* `Project::total`, `Project::parsed` and `Project::incomplete` report the
  three numbers, and the scan uses them to decide between "clean" and
  "incomplete".

The root path is canonicalised to forward slashes, so the paths in the
report never mix the two separators, whatever the caller spelled the path.

### 2. The taint model

A value carries a `TaintInfo`: a set of `TaintMark`s (a label plus the
location where the taint entered the program) and the list of locations the
value flowed through. The lattice is simple: taint is a set of labels, a
sanitizer removes labels, a union adds them.

The policy says which calls are sources, sinks and sanitizers:

* a **source** call produces values tainted with a label (`read_line` →
  `stdin`),
* a **sink** call is reported when one of its arguments carries taint,
* a **sanitizer** call removes taint from its result. `escape_html` removes
  every label, `parse_int` removes every label too, while a sanitizer with an
  explicit `clears` list only removes the labels it names.

Patterns are dotted paths with globs: `exec` matches any call named `exec`,
`fs.read_file` matches the `read_file` function of the `fs` package,
`read_file*` matches every function whose name starts with `read_file`, and
`**` matches any number of path segments.

The built-in rules use the names the standard library really has. A rule
named after a function that no package has matches no call site at all, so a
rule like `get_cli_args` reports nothing; the built-in rules are these:

| Role | Names |
| --- | --- |
| source: standard input | `read_line`, `read_all` |
| source: file content | `read_text`, `read_binary`, `read_lines` |
| source: command line | `args` |
| source: environment | `get_env_var`, `get_env_vars` |
| source: HTTP response | `http.get*`, `http.post*`, `http.put*`, `http.request*` |
| sink: command execution | `process.run`, `process.spawn_orphan`, `exec`, `system`, `spawn`, `run_command`, `shell_exec` |
| sink: SQL | `query`, `exec_sql`, `prepare` |
| sink: code evaluation | `eval` |
| sink: file paths | `open`, `read_file*`, `read_text`, `read_binary`, `read_lines`, `write_*file*`, `write_text`, `write_binary`, `remove_file*`, `fs.remove`, `fs.rename`, `fs.mkdir`, `fs.rmdir`, `fs.chmod`, `fs.symlink`, `fs.create`, `fs.opendir`, `fs.readdir`, `fs.walk`, `fs.tmpdir`, `process.redirect_to_file`, `process.redirect_from_file` |
| sink: templates | `render*` |
| sink: output | `print*` |

Two generations of the file system package are in use, and both are covered:
`moonbitlang/async/fs` says `read_file` and `write_file`, while
`moonbitlang/core/async/fs` says `read_text` and `write_text`.

The names that are also ordinary words -- `remove`, `create`, `rename` --
carry their package, because a bare name would match `list.remove` and every
other method of that name. The price is that a project that imports the
package under another name is not recognised; add that name to a policy file
when it happens.

### 3. Intra-procedural propagation

Every function body is walked expression by expression, in source order, with
an environment that maps variables to their taint:

* assignments and `let` bindings propagate the taint of the right hand side,
  and record the location as a propagation step,
* string concatenation, interpolation, tuples, arrays, records, field access,
  pattern matching and `for`/`while` loops all propagate the taint of their
  operands,
* the content of an interpolation is parsed and evaluated like any other
  expression, so a call inside it is a call and not a name: the tool chain
  keeps the text of an interpolation and not the expression it stands for, and
  the text is parsed again,
* branches are analysed separately and their environments are merged, so a
  value tainted in only one branch is still reported (the analysis is
  path-insensitive inside a function, and flow-sensitive in the order of the
  statements).

### 4. Inter-procedural analysis

Two fixpoint computations run over the call graph:

1. **Summaries.** Each function is analysed with *symbolic* parameters: the
   first parameter carries the label `@@param:0`, the second `@@param:1`, and
   so on. The labels that reach the return value tell which parameters flow
   into the result. This is repeated until the summaries stop changing, which
   also handles recursion.
2. **Parameter seeds.** Each function is analysed again, this time with the
   taint that really reaches its parameters, collected from the call sites.
   When a call site passes a tainted argument to a known function, that
   argument is recorded as tainted for the matching parameter, and the fix
   point is repeated until nothing changes.

A call to a function whose summary says that parameter `i` reaches the return
value therefore propagates the taint of the argument to the result, and a
value that is tainted inside a callee is reported at the sink of the callee
with the origin of the taint in the caller.

Both computations evaluate a body once per round, so the text of an
interpolation inside a body would be parsed again and again: the official
parser keeps the text of an interpolation and not the expression, so the text
is parsed again at the place the interpolation has in its file. The expression
of that place is therefore parsed once and kept. The key of the cache is the
place -- the file, the line, the column and the text -- because the expression
carries the positions of that place, and a sink inside an interpolation is
reported at the line of that interpolation.

### 5. Closures

A closure is a function of its own, and its body is analysed:

* where the closure is **written**, the body is analysed in an environment of
  its own. The variables of the enclosing scope are visible, so a closure that
  captures a tainted value is reported at the sink inside it, and a closure
  that is only handed to another function is analysed as well.
* where the closure is **called**, the body is analysed again, this time with
  the parameters of the closure bound to the taint of the arguments of the
  call. A value that enters the closure through one of its parameters
  therefore reaches a sink inside it.

The value of a closure stays clean: a function is not data, so printing a
closure is not a flow of untrusted input. It is the *result* of the call that
carries the taint.

A closure that is already being analysed is not analysed again, and the
nesting of closures is limited to eight, so a recursive closure -- a `letrec`
whose functions call each other -- cannot make the analysis loop. Both
analyses of the same body reach the same sink, so the findings are merged and
the sink is reported once.

### 6. Reporting

Every tainted value that reaches a sink produces a `Finding` with the sink,
its severity, the location of the call, the index of the offending argument,
the taint labels with their origin and the propagation path. Findings can be
rendered as text or as JSON.

The text report ends with the two counts of the run: `FINDINGS`, the number of
findings, and `ORIGINS`, the number of (finding, origin) pairs behind them.

## Policy files

```json
{
  "extend_default": true,
  "sources": [
    { "pattern": "http.body", "label": "http" }
  ],
  "sinks": [
    { "pattern": "db.query", "label": "sql", "severity": "critical", "args": [0] }
  ],
  "sanitizers": [
    { "pattern": "escape_html", "clears": ["http"] }
  ],
  "propagate_args_to_result": true
}
```

* `extend_default` (default `true`) keeps the built-in rules and adds yours;
  set it to `false` to start from an empty policy,
* `args` restricts a sink to the given argument indexes; without it every
  argument of the call is checked,
* `severity` is one of `info`, `low`, `medium`, `high`, `critical`,
* `propagate_args_to_result` decides whether the taint of the arguments of an
  unknown function is assumed to reach its result.

## Runtime tracking

`runtime` offers a small dynamic tracker for programs that want to check
their inputs at runtime:

```moonbit
import "riantr/LunaSanitizer/dataflowsanitizer/runtime"

fn main {
  let name = runtime.mark(read_line(), runtime.SOURCE_STDIN)
  if runtime.check_sink("command", name) {
    println("refusing to run a command built from user input")
  }
}
```

The runtime tracker keys the taint on the *content* of the value, because
MoonBit has no hook on the copies of a value. It is therefore a best effort
tracker: it is precise for values that are not duplicated, and it is meant to
complement the static analysis, not to replace it. The `Tainted[T]` wrapper
carries the taint explicitly and is exact.

## Design decisions and limitations

* **The official parser is used instead of a hand written one.** It keeps the
  tool in sync with the language and avoids a second, incomplete grammar.
* **Path-insensitive inside a function, path-sensitive between statements.**
  The analysis reports a flow as soon as some path reaches the sink, which
  favours finding real problems over being minimal.
* **Unknown functions propagate their arguments to their result.** This is
  the usual assumption of taint analysers for dynamically typed languages; it
  can be switched off with `propagate_args_to_result`.
* **The receiver of a method call is only checked when the sink does not
  restrict the arguments it cares about.**
* **The fields of a record are tracked apart while the record is built field
  by field, and a record that a known function returns keeps them apart as
  well.** A record that comes from the caller carries the taint of the whole
  record, and every field of it is read as the record reads.
* **The taint of the receiver of a method crosses into the method.** The
  receiver is the first parameter of the method and it carries the taint of
  the whole record; a field of it is read as the record reads.
* **A summary names one field of its owner.** The path of a field that a
  summary names is not followed deeper than one level: a deeper path is read
  as the record reads.
* **A function that calls itself has no summary of the field it returns.** The
  path of that field would grow in every round of the summary computation, so
  the result of such a call is read as the receiver reads.
* **The receiver of a method is the parameter that is written as `self`.** A
  method that receives itself under another name is read as a function without
  a receiver.
* **Two functions of one package with the same name are told apart by their
  type.** The summary of a function is the summary of that function and of no
  other one, and a call that names a function without its type can mean every
  function of that name in the package: the taint of its arguments reaches
  every one of them.
* **The summary of a function only grows.** A summary is what the analyser
  knows about a function, and a flow that was seen in one round of the
  fixpoint is a flow that happened: the summary of a round is merged into the
  summary the analyser already has, so the fixpoint settles. A project that
  keeps one file per build target has two definitions of the same name in one
  package, and the summary of the name is the summary of both of them -- a
  call that names the function may mean either definition, because only one
  of them is compiled for the target that is built.
* **The rules name both generations of the standard library.** The `fs`
  package moved: `moonbitlang/async/fs` and `moonbitlang/core/async/fs` say
  `mkdir`, `rmdir` and `readdir`, while `moonbitlang/x/fs` says `create_dir`,
  `remove_dir` and `read_dir`. The readers are named as well -- `read_text`
  and `read_file` of the older ones, `read_file_to_string` and `read_file`
  of the current one. A rule that names only one generation misses every
  project written against the other, so the policy names the operations of
  both.
* **The path of the receiver of a method call is kept.** The candidates of a
  call are the whole path of the receiver with the name of the method, then
  the path without its first segment, and so on, and the name of the method
  alone. A receiver that is a path of names -- `@stdio.stdout.text` -- keeps
  its path, so a rule can name the operation of the standard library that is
  reached through a value of a package. A rule that named the name of the
  method alone would match every method of that name, the method of the
  builder of a string among them.
* **The standard input and the standard output of the standard library are
  named.** The readers of the standard input are `read_line`, `read_all` and
  `read_until`; the writers of the standard output and of the standard
  error are `print*` and `eprintln` for the builtins, `stdio.stdout.write`
  and `stdio.stderr.write` for the channel of the `stdio` package of one
  generation, and `stdio.stdout.text.write_string` and
  `stdio.stderr.text.write_string` for the text view of the channel of the
  current one. A rule that names only one of them misses every project
  written against the other.
* **A finding is counted with the origins it carries.** The report says how
  many findings it holds (`FINDINGS`) and how many origins they hold
  (`ORIGINS`), one origin for every finding that a source reaches. A finding
  that gains an origin keeps its place and keeps the number of findings where
  it was, so a count of findings cannot see a change of flows: the two numbers
  are read together. `count_origins` counts the pairs and not the distinct
  source sites, because a round's difference is made finding by finding.
* **No type inference.** The analysis is purely syntactic: it does not know
  that a value is a `String`, only that it is tainted.
* **Dynamic taint tracking is content based** and therefore best effort, as
  described above.

## Tests

```bash
moon test
```

The suite covers the taint model and the pattern matching, the analysis
(source to sink, sanitizers, branches, tuples, records, arrays, matches,
interpolation, function boundaries, flow direction), the project loader, the
reporters and the command line interface.

`test/fixtures/vulnerable` holds a deliberately vulnerable MoonBit program and
`test/fixtures/safe` a benign one; the end to end tests check that the
vulnerable program raises four findings (and that the flow protected by
`escape_html` raises none) while the benign one raises none.
