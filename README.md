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

The scan prints stable, greppable lines. This is a real run against
`riantr/moonbit_doubleML@0.164.71`:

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
not be located, `3` the scan found nothing but could not read every file.
**A target that was not read in full has not been shown to be free of taint
flows**, so the scan says so instead of calling it clean.

Options:

| Option | Meaning |
| --- | --- |
| `--config <file>` | read the taint policy from a JSON file |
| `--json` | print the findings as JSON |
| `--list` | list the sanitizers in this module and exit |
| `-h`, `--help` | show the usage message |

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
