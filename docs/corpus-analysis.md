# Corpus analysis

This is the record of what the releases of this module were built from: a
scan of a corpus of MoonBit projects, the defects that scan found **in the
analyser itself**, and the measurement that each fix was worth.

Every number below was produced by a run of the tool; none of them is an
estimate.

## The corpus

| | |
| --- | --- |
| Path | `D:\src\WorkBuddy` — the literal `D:/src/Workbuddy/Projects` does not exist; the case differs only |
| Projects | 68 (`moonbit_*`) |
| Files | 1094 `.mbt` |
| Files read in full | 1088 |
| Files the parser could not read | 16 — an upstream gap of `moonbitlang/parser` (`package` used as an identifier, the `loop` expression) |

The scan is reproducible with the published tool:

```sh
moonx riantr/LunaSanitizer@0.1.3 path/to/project
```

The exit code is the verdict: `0` clean, `1` findings, `2` the target could
not be located, `3` the scan found nothing but could not read every file.

## What the scan found in the analyser

Each round is one defect, the evidence that it was a defect, and the change
in the findings the corpus produces. The corpus is a **frozen snapshot** for
every measurement, because the live corpus is rewritten while a scan runs.

| Round | Release | Defect | Evidence | Corpus findings |
| --- | --- | --- | --- | --- |
| 1 | 0.1.0 | A file the parser could not read was counted as clean, so a target was "shown" to be free of flows it was never read for. Parse errors had no position. | 16 of 1094 files failed to parse, and the scan still said *clean* | 12 → 12 |
| 2 | 0.1.1 | The policy named `get_cli_args`, `get_args` and `getenv` — **functions no package has**. The real API of `moonbitlang/core/env` is `args()` and `get_env_vars()`, so command line and environment taint were missed entirely. | The corpus uses `env.args()` in 47 places; none of them produced a finding | 12 → **250** (+238) |
| 3 | 0.1.2 | The sink rules named `process.run`, `fs.remove`, `fs.mkdir`, `fs.rename`, `fs.chmod`, `fs.symlink`, `fs.create`, `read_text`, `write_text` — several of them under names no package uses — and the source rule `read_to_string` never existed at all. **Command execution and most path operations were invisible.** On top of that the analyser dropped the package of a method receiver, so a qualified rule could not match the import syntax that is used today. | `@process.run` appears in the corpus in 8 places; no finding reached it | 250 → **331** (+81) |
| 4 | 0.1.3 | The HTTP response was not a source at all, and the analyser never evaluated the body of a closure — so **every flow that crossed a closure was invisible**. | 8 closure shapes (capture, parameter, result, local function, `letrec`) all produced 0 findings, while two control cases that only wrap a value in a constructor produced 1 — so the constructor was not the blocker | 331 → **347** (+16) |

Round 4 is two changes with two different sizes: the HTTP source rules
(`http.get*`, `http.post*`, `http.put*`, `http.request*`) add **0** findings
to this corpus — every response the corpus fetches is dropped before it
reaches a sink — while the closure analysis adds **16**.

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

## The final scan

68 projects, 1094 files, 1088 read in full, 16 not.

| | |
| --- | --- |
| Findings | **347** in 29 projects; 39 projects are clean |
| Severity | 58 critical, 82 high, 58 medium, 149 low |
| Taint label | 316 `cli`, 88 `env`, 58 `file`, 11 `stdin` — one finding can carry several labels, so they do not add up to the number of findings |
| Most frequent sinks | `print*` 149, `render*` 58, `eval` 38, `write_text` 22, `read_text` 18, `process.run` 15, `fs.mkdir` 12, `read_file*` 11 |

The `cli` label dominates because these projects are command line tools: a
path that comes from `args()` is reported as a path finding, and a value
that comes from `args()` and is printed is reported as an output finding.
Every finding carries the label and the place where the taint entered the
program, so a match that does not fit can be read off the report and ruled
out.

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

## How to reproduce a round

```sh
# scan every project of the corpus
for d in "$CORPUS"/*/ ; do LunaSanitizer "$d" ; done

# compare two scans
diff <(grep -h 'tainted data reaches' old/*.txt) \
     <(grep -h 'tainted data reaches' new/*.txt)
```
