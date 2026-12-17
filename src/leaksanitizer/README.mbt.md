# riantr/LunaSanitizer/leaksanitizer

A LeakSanitizer-style memory leak detector for the MoonBit platform.

The package tracks every allocation that a program hands out, remembers the
stack that produced it and reports the allocations that were never released
when the program exits. The report uses the same layout as the report of the
LLVM LeakSanitizer, so existing tooling and habits apply.

```text
=================================================================
==11260==ERROR: LeakSanitizer: detected memory leaks

Direct leak of 64 byte(s) in 1 object(s) allocated from:
    #0 0x00007ff7e1978073 in _M0FP46riantr13LunaSanitizer3src13leaksanitizer6malloc (src/leaksanitizer/lsan.mbt:31)
    #1 0x00007ff7e1979fb3 in main (src/leaksanitizer/cmd/main/main.mbt:5)
    #2 0x00007ff7e1986daf in __scrt_common_main_seh

SUMMARY: LeakSanitizer: 64 byte(s) leaked in 1 allocation(s).
```

## How it works on MoonBit

MoonBit manages its own heap with reference counting plus a cycle collector,
so a plain MoonBit value is released as soon as it becomes unreachable. Two
kinds of leaks are therefore worth reporting:

* **Native memory** that a program allocated through the C interface and never
  released. Nothing in the runtime can reclaim it, so a still-registered block
  at check time is a definite leak.
* **Registered values** that the program asked the detector to watch and that
  were never released.

Both kinds share one registry, one stack capture and one report.

## Requirements

The package only supports the `native` backend, because it needs the C
interface of the MoonBit runtime.

For the allocation stacks to be complete and symbolised, the executable has to
be compiled with frame pointers and with debug information. The flags depend on
the C toolchain, and `moon.pkg` cannot say "this flag only on Windows": a flag
that one toolchain does not understand is a hard error for the other. So the
flags belong to the program that uses the detector, not to this package.

With GCC or clang, add the following to the `moon.pkg` of the executable
package:

```moonbit nocheck
options(
  link: {
    "native": {
      "cc-flags": "-fno-omit-frame-pointer",
      "cc-link-flags": "-g",
    },
  },
)
```

With MSVC, where the same effect is achieved with `/Oy-` and `/DEBUG`:

```moonbit nocheck
options(
  link: {
    "native": {
      "cc-flags": "/Oy-",
      "cc-link-flags": "/DEBUG",
    },
  },
)
```

The demo in this repository (`src/leaksanitizer/cmd/main`) uses the first
pair, because the module has to build on every platform the CI builds it on.

Without those flags the detector still finds the leaks, but the stack stops
after the first MoonBit frame and the symbols cannot be resolved. The MoonBit
source location of a watched value is always available.

## Usage

Add the dependency to `moon.mod`:

```
moon add riantr/LunaSanitizer
```

### Tracking native memory

Use the tracked allocators instead of the C library ones:

```moonbit nocheck
///|
fn main {
  let block = @leaksanitizer.malloc(64)
  @leaksanitizer.free(block)
}
```

Own native stubs can use the same allocators through `lsan.h`, which ships
with the package:

```c
#include "lsan.h"

void *my_alloc(size_t size) { return lsan_malloc((int64_t)size); }
```

### Watching MoonBit values

```moonbit nocheck
///|
fn main {
  let watched = @leaksanitizer.track(open_handle())
  use(watched.value())
  // The registration is reported until it is released.
  @leaksanitizer.untrack(watched)
}
```

MoonBit releases a value as soon as it is no longer used, so the runtime can
reclaim the registration before a later check. Keep the returned wrapper
reachable until the check, or release it explicitly with `untrack`.

### Checking for leaks

`check` runs a leak check right away and returns the number of leaked
allocations:

```moonbit nocheck
///|
let leaks = @leaksanitizer.check()
```

The program also performs a check when it exits. If leaks are found, the
report is printed and the process exits with the configured exit code, which
is `23` by default.

## Running on a target module

The executable `src/leaksanitizer/cmd/main` runs the built-in demo when it is
called without arguments, and the target mode when it is given a target (a
registry coordinate or a path to a MoonBit module):

```bash
moon run src/leaksanitizer/cmd/main --target native -- ./my-project
moon run src/leaksanitizer/cmd/main --target native -- ./my-project --only src/util
moon run src/leaksanitizer/cmd/main --target native -- ./my-project --out reports
```

With a target, every package of the module is run serially under the native
AddressSanitizer of MSVC (`CL=/fsanitize=address`) after a negative control
that must report `heap-buffer-overflow`, and the run is classified from the
target's own tests (exit `0` clean, `1` reports or failed tests, `2` the
target is not a runnable module, `3` incomplete -- some package had no tests
or did not finish, `4` the run could not be established, `5` the result file
could not be written).

`--only <substr>` restricts the run to packages equal to or ending in
`<substr>`, and `--out <dir>` also writes the report to
`<dir>/LunaSanitizer-<version>_<mode>_<target>.txt` (the directory is created
if missing; stdout then ends with a `RESULT_FILE` line carrying the path).
Every report starts with a `TOOL` line naming the tool coordinate and
version, in stdout and in a saved file alike.

Leak detection is not claimed from that run: the MSVC AddressSanitizer on
Windows has no LeakSanitizer, and `ASAN_OPTIONS=detect_leaks=1` is rejected
at startup (`AddressSanitizer: detect_leaks is not supported on this
platform`). The evidence line says so, lists the static allocation/release
surface of the target, and counts `ERROR: LeakSanitizer` reports printed by
this engine when the target's own tests use its tracked API (`malloc`,
`calloc`, `realloc`, `strdup`, `track`); a leaking test binary exits `23` and
is reported as `leak-reports`. Allocations the target makes with plain
`malloc`, or with another allocator, are not tracked by this engine.

## Options

The options are read from the `LSAN_OPTIONS` environment variable and can also
be set at runtime with `set_option`. Both use the same names as LeakSanitizer.

| Option | Default | Meaning |
| --- | --- | --- |
| `detect_leaks` | `1` | Enable the leak detection. |
| `exitcode` | `23` | Exit code that is used when leaks are found at exit. |
| `verbosity` | `0` | Verbosity of the report. |
| `report_objects` | `0` | Report every object on its own instead of grouping by stack. |
| `report_managed` | `1` | Report watched MoonBit values as well. |
| `max_leaks` | `0` | Maximum number of leak reports, `0` means no limit. |
| `print_suppressions` | `0` | Print the suppression rules that were applied. |
| `print_report` | `1` | Print the report at all. MoonBit extension. |
| `suppressions` | none | Path of a file with suppression rules. |
| `help` | | Print the list of options. |

The environment variable holds a colon separated list of `key=value` pairs:

```sh
LSAN_OPTIONS=exitcode=1:max_leaks=10 moon run cmd/main
```

## Suppressions

A suppression file hides allocations whose source location or stack contains a
pattern. Every line holds one pattern, optionally prefixed with `leak:`.
Comments start with `#`.

```text
# ignore the buffers of the image cache
leak:image_cache
leak:src/cache.mbt
```

Suppressions can also be added at runtime with `add_suppression`, which takes
the same plain substring patterns.

## API overview

| Function | Purpose |
| --- | --- |
| `malloc`, `calloc`, `realloc`, `free`, `strdup` | Tracked native allocation. |
| `track`, `untrack`, `Tracked::value` | Watch a MoonBit value. |
| `check` | Run a leak check, returns the number of leaks. |
| `live_count`, `live_bytes` | Statistics of the registry. |
| `enable`, `disable`, `is_enabled` | Switch the tracking on and off. |
| `reset` | Forget every tracked allocation. |
| `set_option` | Set a single option. |
| `add_suppression`, `clear_suppressions`, `suppression_count` | Manage suppression rules. |
| `suppressed_count` | Number of allocations hidden by a rule. |
| `collect_garbage` | Reclaim unreachable cyclic garbage before a check. |

## Limitations

* Only the `native` backend is supported.
* Allocations that a program makes with plain `malloc` are not tracked. Use
  the tracked allocators, or route the allocations of your own native stub
  through `lsan.h`.
* A watched value is reported while it is registered. MoonBit releases values
  that are no longer used, so the registration can end before a later check.
