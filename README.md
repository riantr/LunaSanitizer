# riantr/moonbit_sanitizer

The MoonBit sanitizer family in **one module**, in the shape of
[`moonbit-community/rabbita`](https://mooncakes.io/docs/moonbit-community/rabbita):
a single module manifest, a single README, and one package per sanitizer.

Ten sanitizers used to live in ten separate repositories with ten separate
module manifests. They are now ten packages of one module,
`riantr/moonbit_sanitizer`, under one coordinate:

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
moon add riantr/moonbit_sanitizer
```

## The root CLI

The module's root package is an executable, so the whole family can be driven
straight from the registry with `moonx`:

```sh
# list the family and how to run each member
moonx riantr/moonbit_sanitizer@latest --list

# QA-scan a module published on mooncakes.io
moonx riantr/moonbit_sanitizer@latest riantr/moonbit_doubleML@latest

# QA-scan a local project
moonx riantr/moonbit_sanitizer@latest ./my-project
```

A **target** is either a registry coordinate (`author/module`, optionally
`@version` or `@latest`) or a path. A coordinate is fetched with `moon fetch`
into a throwaway directory, so the scan never writes into the project you
are standing in.

The scan prints stable, greppable lines. This is a real run against
`riantr/moonbit_doubleML@0.164.64`:

```
TARGET	riantr/moonbit_doubleML@latest
SOURCE	C:\Users\31379\AppData\Local\Temp\moonbit_sanitizer.7616.f953d473/.repos/riantr/moonbit_doubleML/0.164.64
SCANNED	220 file(s)
PARSE_ERRORS	0
no taint flow reaches a sink
FINDINGS	0
SUMMARY	clean: no taint flow reaches a sink
```

The exit code is the verdict: `0` clean, `1` findings, `2` the target could
not be located.

Options:

| Option | Meaning |
| --- | --- |
| `--config <file>` | read the taint policy from a JSON file |
| `--json` | print the findings as JSON |
| `--list` | list the sanitizers in this module and exit |
| `-h`, `--help` | show the usage message |

## Running a single sanitizer

Every sanitizer has its own executable package, so it can be run on its own
from the registry:

```sh
moonx riantr/moonbit_sanitizer/src/asan/cmd/main@latest
moonx riantr/moonbit_sanitizer/src/ubsan/cmd/ubsan@latest
moonx riantr/moonbit_sanitizer/src/dataflowsanitizer/cmd/main@latest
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
