# riantr/LunaSanitizer

The MoonBit sanitizer family in **one module**, in the shape of
[`moonbit-community/rabbita`](https://mooncakes.io/docs/moonbit-community/rabbita):
a single module manifest, a single README, and one package per sanitizer.

Ten sanitizers used to live in ten separate repositories with ten separate
module manifests. They are now ten packages of one module,
`riantr/LunaSanitizer`, under one coordinate:

| Package | What it detects | Targets |
| --- | --- | --- |
| `src/asan` | heap buffer overflows, use-after-free, double frees | wasm, native |
| `src/tsan` | data races, lock-order inversions, thread leaks | wasm, native |
| `src/leaksanitizer` | allocations that were never released | native |
| `src/memory_sanitizer` | reads of uninitialized memory | wasm, native |
| `src/memtag` | memory-tag mismatches (Arm MTE style) | wasm, native |
| `src/hwasan` | tag-in-pointer versus tag-in-shadow mismatches | wasm, native |
| `src/khwasan` | kernel-style hardware address tagging errors | native |
| `src/rtsan` | calls that break real-time safety | wasm, native |
| `src/ubsan` | signed overflow, null, alignment, bounds, shift errors | wasm, native |
| `src/dataflowsanitizer` | taint flows from untrusted sources to dangerous sinks | wasm, native |

"Targets" is what the gate builds and tests each package on.
`src/leaksanitizer` and `src/khwasan` are native-only: the leak detector needs
real process memory, and the kernel hardware-address model needs real
pointers -- on wasm every tagged access is a simulated address and reports as
a wild pointer.

`src/memcheck` is not a sanitizer of its own: it is the shared project-evidence
engine (target resolution, package enumeration, MSVC toolchain discovery, the
native AddressSanitizer per-package runner and the static audit) that the root
CLI and the `asan`, `ubsan` and `leaksanitizer` executables use when they are
given a target.

Each sanitizer ships its own package README next to its code, and each has a
runnable demo package under `src/<sanitizer>/cmd/`.

## Install

```sh
moon add riantr/LunaSanitizer
```

## The root CLI

The module's root package is an executable, so the whole family can be driven
straight from the registry with `moonx`:

```sh
# list the family and how to run each member
moonx riantr/LunaSanitizer@latest --list

# QA-scan a module published on mooncakes.io
moonx riantr/LunaSanitizer@latest riantr/moonbit_doubleML@latest

# QA-scan a local project
moonx riantr/LunaSanitizer@latest ./my-project
```

A **target** is either a registry coordinate (`author/module`, optionally
`@version` or `@latest`) or a path. A coordinate is fetched with `moon fetch`
into a throwaway directory, so the scan never writes into the project you
are standing in.

Every report starts with a `TOOL` line naming the QA tool and its version
(`riantr/LunaSanitizer@<version>`), in stdout and in a saved result file
alike. The scan then prints stable, greppable lines; below are the scan
lines of a real run against `riantr/moonbit_doubleML@0.164.71`:

```
TARGET	riantr/moonbit_doubleML@0.164.71
SOURCE	C:/Users/31379/AppData/Local/Temp/luna_sanitizer.38052.2404da24/.repos/riantr/moonbit_doubleML/0.164.71
SCANNED	220 file(s)
PARSED	220 file(s)
PARSE_ERRORS	0
no taint flow reaches a sink
FINDINGS	0
ORIGINS	0
SUMMARY	clean: no taint flow reaches a sink
```

`SCANNED` is the number of files found in the target, `PARSED` the number of
them that were read in full. A file the analyser could not read is reported
with the position of the problem and counted as not covered.

This is an excerpt from a real scan:

```
PARSE_ERROR	.../moonbit_ZeroPath/payloads.mbt:593:13: Unexpected token package, you may expect `true`, `false`, char, int, b'...', float, double, `-`, b"...", string, `_`, id (lowercase start), `extend`, `@pkg.id`, id (uppercase start), `&`, `(`, `[`, `{`.
SCANNED	16 file(s)
PARSED	15 file(s)
PARSE_ERRORS	5
FINDINGS	0
ORIGINS	0
SUMMARY	incomplete: 1 file(s) could not be read in full; no taint flow reaches a sink in the rest
```

`FINDINGS` is the number of findings and `ORIGINS` the number of origins
they carry -- one for every (finding, origin) pair. A finding that gains an
origin keeps its place and keeps the number of findings where it was, so the
two numbers are read together: a change that adds no finding and moves the
flows behind the findings moves `ORIGINS` and not `FINDINGS`.

The exit code is the verdict: `0` clean, `1` findings, `2` the target could
not be located, `3` the scan found nothing but could not read every file,
`5` `--out` was given but the result file could not be written.
**A target that was not read in full has not been shown to be free of taint
flows**, so the scan says so instead of calling it clean.

Options:

| Option | Meaning |
| --- | --- |
| `--config <file>` | read the taint policy from a JSON file |
| `--json` | print the findings as JSON |
| `--memcheck` | run the target's own tests under the native AddressSanitizer instead of the taint scan (dynamic memory-safety evidence; see below) |
| `--leaks` | with `--memcheck`: add the leak-surface evidence and count `ERROR: LeakSanitizer` reports (no dynamic leak check on Windows) |
| `--only <substr>` | with `--memcheck`: run only packages equal to or ending in `<substr>` |
| `--out <dir>` | also write the report to `<dir>` as `LunaSanitizer-<version>_<mode>_<target>.txt`; the directory is created if missing |
| `--list` | list the sanitizers in this module and exit |
| `-h`, `--help` | show the usage message |

With `--out <dir>` the report is written to
`<dir>/LunaSanitizer-<version>_<mode>_<target>.txt` (the directory is created
if missing). `<mode>` is `taint-scan` for the scan, `native-asan` or
`native-asan-leak-audit` for `--memcheck` (the ubsan CLI's target audit uses
`static-audit`); with `--only <substr>` the mode gains `-only-<substr>`. `<target>` and `<substr>` are reduced to file-name
characters (`[A-Za-z0-9._-]`, everything else collapsed to `_`). The saved
file starts with the same `TOOL` line as stdout, so it still names the tool
and version if the file is renamed. On success stdout ends with a
`RESULT_FILE` line carrying the path; when the file cannot be written the
report is still printed and the exit code is `5`.

## Dynamic memory-safety evidence (`--memcheck`)

The taint scan is static; `--memcheck` is the dynamic mode that answers the
same question a native sanitizer answers for a real project: are the target's
own tests clean under AddressSanitizer?

```sh
# run every package's tests under the MSVC AddressSanitizer
moon run . --target native -- ./my-project --memcheck

# one package only, with the leak-surface evidence
moon run . --target native -- ./my-project --memcheck --leaks --only src/util

# also save the report as LunaSanitizer-<version>_native-asan_<target>.txt
moon run . --target native -- ./my-project --memcheck --out reports
```

The mode resolves the target, enumerates the packages of the target module
(`moon.pkg` directories; nested modules and workspaces, `_build` and caches
are not part of it), finds the MSVC toolchain that carries the
AddressSanitizer runtime on this machine, and runs each package's tests
serially with `moon test --target native --target-dir <temp>` -- the root
package is addressed by directory (`.`), the others by `--package <pkg>`. The
build output goes to a throwaway directory, so the target's `_build` is neither
read nor written. `CL=/fsanitize=address` instruments the C the native backend
generates, and `ASAN_OPTIONS` sets `detect_stack_use_after_return=0` (the fake
stack exhausts commit charge; QA hit error 1455). It never sets
`detect_leaks=1`: the MSVC AddressSanitizer on Windows has no LeakSanitizer
and rejects it at startup (`AddressSanitizer: detect_leaks is not supported
on this platform`), which would abort every test binary before it ran.

Before any package is run, a negative control -- a throwaway MoonBit module
whose test overflows a heap block -- is built with the same `CL` setting and
the same `moon test --target native` pipeline. If the control does not report
`heap-buffer-overflow`, no package is run and the mode exits `4`: a clean run
means something only when the instrumentation is really in the binaries.

A real run against `moonbit_causalnex`; every report starts with a `TOOL`
line naming `riantr/LunaSanitizer@<version>`, followed by the lines below:

```
TARGET	D:\src\MiniMax\Projects\MoonBit\moonbit_causalnex
SOURCE	D:/src/MiniMax/Projects/MoonBit/moonbit_causalnex
MODE	native-asan
TOOLCHAIN	C:\Program Files (x86)\Microsoft Visual Studio\18\BuildTools\VC\Tools\MSVC\14.52.37025/bin/Hostx64/x64
CONTROL	heap-buffer-overflow reported as expected
PACKAGE	src/util	tests=8	passed=8	failed=0	asan_reports=0	leak_reports=0	status=ok
PACKAGES	1 (ok=1, no-tests=0, incomplete=0, findings=0)
EVIDENCE	native ASan (CL=/fsanitize=address) instruments the C that the native backend generates for every package, so a heap overflow, a use-after-free or a double-free in generated code is caught; the MoonBit runtime is prebuilt and not instrumented, GC-managed arrays are checked by the runtime, and stack-use-after-return detection is off (detect_stack_use_after_return=0)
SURFACE_FILES	113 (parsed=113, incomplete=0)
SURFACE	allocation	0
SURFACE	release	0
SURFACE	raw-memory	0
ASAN_REPORTS	0
LEAK_REPORTS	0
SUMMARY	clean: 1 package(s), 8 test(s) passed under AddressSanitizer with 0 reports
```

`PACKAGE` gives the counts of one package (`status` is one of `ok`,
`no-tests`, `test-failures`, `asan-reports`, `leak-reports`, `incomplete`),
`SURFACE` is the static raw-memory call-site count of the whole target
(`allocation` = `malloc`/`calloc`/`realloc`/`strdup`, `release` = `free`,
`raw-memory` = `memcpy`/`memmove`/`memset`/`memcmp`), and `EVIDENCE` states
what the run covers: the generated C is instrumented, the MoonBit runtime is
prebuilt and not instrumented, GC-managed arrays are checked by the runtime,
and `detect_stack_use_after_return` is off.

The exit code is the verdict: `0` clean, `1` an AddressSanitizer report, a
`LeakSanitizer` report or a failed test, `2` the target is not a MoonBit
module (or `--only` matched no package), `3` incomplete -- some package had
no tests or did not finish -- `4` the run could not be established (no
MSVC AddressSanitizer toolchain on this machine, or the negative control did
not trigger), and `5` `--out` was given but the result file could not be
written. **A package without tests or without a summary is never counted
as clean.** The mode needs Windows and the MSVC AddressSanitizer runtime; on
any other machine it reports `unsupported` and exits `4`.

`--leaks` does not claim a dynamic leak check on Windows. The MSVC
AddressSanitizer has no LeakSanitizer (`detect_leaks=1` is rejected at
startup, see above), so the mode prints an `EVIDENCE` line saying so, adds the
allocation/release surface, and counts `ERROR: LeakSanitizer` reports that the
`leaksanitizer` engine prints when the target's tests use its tracked API
(`malloc`/`calloc`/`realloc`/`strdup`/`track`); a leaking test binary of the
engine exits `23` and is classified as `leak-reports`.

## Known limitations

The analyser reads the target with the `moonbitlang/parser` package, and
that package is not always as up to date as the `moon` compiler that accepts
the same code. Two constructs the compiler accepts are still rejected by the
parser on the registry today:

- `package` used as an identifier (`let package = ...`),
- the `loop` expression.

A target that uses them is reported with the position of the first
occurrence, and the scan states that it could not read the file in full.
The scan never calls such a target clean.

The rules of the taint analysis match on the *name* of a call. The analyser
does not know which package a name comes from, so a function of your own
named `eval` is matched by the `eval` sink, and a method of your own named
`args` is matched by the `args` source. Every finding carries the taint
label (`cli`, `env`, `stdin`, `file`, `http`, …) and the place where the taint
entered the program, so a match that does not fit can be read off the report
and ruled out.

A few rules name their package, because the bare name would be too common:
the file system rule is `fs.remove`, not `remove`, because every collection
has a `remove` method. The analyser reads the package name off the call
site, which means it is the name the *source* uses. A project that imports
the package under a different name is not recognised, and the rule has to be
added to a policy file.

A value that is raised is treated as reaching every handler of the `try`
that raised it *and* the handlers further out, because the analyser cannot
know whether a branch matches the value that was raised. A flow that a
handler further out never sees is therefore reported as well.

A method that stores a value in its receiver -- `push`, `set`,
`write_string` and the rest of that family -- hands the taint of its
arguments to the receiver, so that everything which is read out of the
container afterwards carries it. The methods are matched by name, so a
method of your own named `push` taints its receiver, and a method that
stores a value under another name does not; the list is part of the policy
and can be changed with a configuration file.

A glob in a rule matches from the start of a name, so `print*` matches
`println` and not `eprintln`. Every name of the standard library that a rule
covers has to be named on its own; the rules of this module name `eprintln`
as well, next to `print*`.

A record that is built field by field keeps the taint of every field under the
name of that field, so a field that holds a fixed text does not carry the taint
of a sibling field. A record that comes from a function carries the taint of the
whole record -- the summary of a function says that its result is tainted, not
which field of it is -- and so does a record that a method writes into, because
the analyser cannot name the field the method writes.

## Corpus analysis

The rules of the taint analysis were built by scanning a corpus of 70
MoonBit projects and reading every finding against its source. The record of
that work — the defects it found in the analyser, the measurement each fix
was worth, and what the scan still does not see — is in
[`docs/corpus-analysis.md`](docs/corpus-analysis.md).

## The flywheel

Those thirteen rounds were the same round thirteen times, and the order of their steps
was never written down — it lived in the head of whoever was doing the round.
It is a machine now: three files that
[MAKED](https://github.com/riantr/MAKED) reads, and a script that turns it.

```powershell
.\tools\luna-flywheel.ps1 -Mode status
```

The round is five acts — the corpus, the probes, the analyser, the ledger, the
release — and the table says which of them is legal where; every other act is
refused by name, with the reason. The machine is
`maked/luna-round.json`, the table that says what a document means is
`maked/luna-round.research.yaml`, and the evidence is `maked/evidence/`. The
description is in [`docs/flywheel.md`](docs/flywheel.md).

## Running a single sanitizer

Every sanitizer has its own executable package, so it can be run on its own
from the registry:

```sh
moonx riantr/LunaSanitizer/src/asan/cmd/main@latest
moonx riantr/LunaSanitizer/src/ubsan/cmd/ubsan@latest
moonx riantr/LunaSanitizer/src/dataflowsanitizer/cmd/main@latest
```

The native-only members (`leaksanitizer`, `khwasan`) need the native
backend, so they are run from a checkout instead:

```sh
moon run src/leaksanitizer/cmd/main --target native
moon run src/khwasan/cmd/main --target native
```

The three runtime sanitizers that produce project evidence also accept a
target (a coordinate or a path), an optional `--only <substr>` and
`--out <dir>` (the same result-file naming and `RESULT_FILE`/exit `5`
contract as the root CLI; the ubsan audit uses the mode `static-audit`);
without a target they run their built-in demo, as before:

```sh
moon run src/asan/cmd/main --target native -- ./my-project
moon run src/asan/cmd/main --target native -- ./my-project --only src/util
moon run src/asan/cmd/main --target native -- ./my-project --out reports
moon run src/ubsan/cmd/ubsan --target native -- ./my-project --out reports
moon run src/leaksanitizer/cmd/main --target native -- ./my-project
moon run src/leaksanitizer/cmd/main --target native -- ./my-project --only src/util
moon run src/leaksanitizer/cmd/main --target native -- ./my-project --out reports
```

- **asan** runs the target's own tests, package by package, under the native
  AddressSanitizer -- the same pipeline and report as `--memcheck` -- and
  prints the coverage evidence and the static raw-memory surface of the
  target.
- **ubsan** performs the static audit: it parses every package of the target
  and prints one `CANDIDATE` line per division, modulo and shift construct a
  C-style undefined-behaviour check would inspect, under `MODE static-audit`.
  This is static evidence only: MoonBit has no UBSan instrumentation pass and
  MSVC has no UBSan runtime. Exit code `1` when it found a candidate, `3` when
  a file parsed with errors and none was found, `0` otherwise, and `5` when
  `--out` could not write the result file.
- **leaksanitizer** runs the target under the native AddressSanitizer as well
  and adds the leak audit (`MODE native-asan-leak-audit`). On Windows the MSVC
  AddressSanitizer rejects `detect_leaks=1` at startup, so the mode does not
  claim a dynamic leak check: it prints the static allocation/release surface
  and counts `ERROR: LeakSanitizer` reports printed by the leaksanitizer
  engine when the target's tests use its tracked API; a leaking test binary
  exits `23` and is classified as `leak-reports`.

## The workspace

The repository root is a MoonBit workspace. `moon.work` lists the single
member -- the root module -- so the workspace commands cover the whole family
at once:

```sh
moon check --target all
moon test  --target wasm
moon info
moon clean
```

## Development

```sh
moon check --target all   # type-check every backend
moon fmt                  # format
moon info                 # refresh the generated .mbti interfaces
moon test --target wasm   # the target moonx runs
```

## License

Apache-2.0. See [LICENSE](LICENSE).
