# riantr/LunaSanitizer/asan

A complete AddressSanitizer runtime written in MoonBit.

MoonBit has no compiler instrumentation pass, so this package implements ASan
the way the sanitizer itself works — shadow memory, redzones, quarantine,
lifetime tracking — behind an explicit `__asan_*` API that instrumented code
(or generated code) calls. Every check is real: reports carry the shadow dump,
allocation/free stacks, address descriptions and the compiler-rt report layout.

## Features

- **Shadow memory** — 1:8 mapping, sparse pages, poison magics, partial-granule
  rules (`poison_partial`) and the full compiler-rt value set.
- **Allocator** — size-class primary plus page-granular secondary, redzones,
  array cookies, quarantine (global and per-thread), realloc/calloc semantics,
  alloc/dealloc mismatch and double-free detection.
- **Loads and stores** — `__asan_load1/2/4/8/16/N` and
  `__asan_store1/2/4/8/16/N`, range checks, wild-pointer (`SEGV`) reports.
- **Lifetimes** — stack frames and scopes, fake stack for
  `detect_stack_use_after_return`, globals and ODR indicators, dynamic
  initialisation windows (`__asan_before_dynamic_init` /
  `__asan_after_dynamic_init`) and dynamic alloca redzones
  (`__asan_alloca_poison` / `__asan_allocas_unpoison`).
- **Allocator queries** — `__sanitizer_get_ownership` and
  `__sanitizer_get_allocated_size`, alongside the sanitized `malloc` family.
- **Interceptors** — `memcpy`/`memmove`/`memset`/`memcmp`, `strlen`/`str*`
  families, `read`/`write`-style range checks, all with `strict_string_checks`.
- **Container annotations** — single-ended and double-ended contiguous
  containers, `__sanitizer_annotate_contiguous_container`,
  `__sanitizer_contiguous_container_find_bad_address`, and intra-object
  redzones (`__sanitizer_poison_intra_object_region`).
- **LeakSanitizer** — root-set flood fill over stacks, fake stacks, the real
  native stack, globals, TLS and user roots; direct/indirect classification,
  suppressions and `max_leaks`.
- **Options** — `ASAN_OPTIONS`-compatible parser with validation, suppressions,
  `log_path`, statistics, module map and exit-time leak check.

## Portability

`MemoryMode::Portable` simulates the 64-bit ASan address space inside
MoonBit-managed pages, so the entire sanitizer runs and is tested on `wasm`,
`wasm-gc` and `js`.

`MemoryMode::Native` (on `native` / `llvm`) sources the sanitized heap from the
C allocator through the `internal/nativemem` bridge. Poisoned addresses are
genuine process pointers, so memory obtained through C interop can be checked,
read and written with real addresses.

```moonbit nocheck
let mode = if @asan.native_memory_available() {
  @asan.Native
} else {
  @asan.Portable
}
let rt = @asan.Runtime::new(mode)
try rt.init_with("halt_on_error=0:detect_leaks=1") catch {
  _ => ()
}

let p = try rt.allocate(32L, @asan.Malloc) catch {
  _ => 0L
}
try rt.store4(p, 0x11223344) catch {
  _ => ()
}
// Emits a heap-buffer-overflow report on the shadow, then returns because
// halt_on_error=0.
try rt.store4(p + 32L, 1) catch {
  _ => ()
}
try rt.free(p) catch {
  _ => ()
}
```

The process-wide runtime and the compiler-rt-shaped entry points are the other
supported entry:

```moonbit nocheck
@asan.__asan_init()
let p = @asan.asan_malloc(64L)
@asan.__asan_store4(p, 0x11223344)
@asan.asan_free(p)
```

## Running

```bash
moon test                      # portable suite (wasm-gc by default)
moon test --target native      # includes the native FFI bridge suite
moon run cmd/main --target native
```

`cmd/main` is a self-contained tour: allocation, an in-bounds access, a
heap-buffer-overflow, a use-after-free and a leak check.

With a target argument (a registry coordinate or a path) it runs the target's
own tests instead of the demo: every package is run serially under the native
AddressSanitizer of MSVC (`CL=/fsanitize=address`, build output in a
temporary `--target-dir`), after a negative control that must report
`heap-buffer-overflow`. `--only <substr>` restricts the run to packages equal
to or ending in `<substr>`, and `--out <dir>` also writes the report to
`<dir>/LunaSanitizer-<version>_<mode>_<target>.txt` (the directory is created
if missing; stdout then ends with a `RESULT_FILE` line carrying the path).

```bash
moon run cmd/main --target native -- ./my-project
moon run cmd/main --target native -- ./my-project --only src/util
moon run cmd/main --target native -- ./my-project --out reports
```

The report lines are `TOOL` (the tool coordinate and version, also the first
line of a saved result file), `TARGET`, `SOURCE`, `MODE`, `TOOLCHAIN`,
`CONTROL`, one `PACKAGE` line per package (`tests`, `passed`, `failed`,
`asan_reports`, `leak_reports`, `status`), `PACKAGES`, the `EVIDENCE` lines
that state what
the run covers (the generated C is instrumented; the MoonBit runtime is
prebuilt and GC-managed arrays are checked by the runtime;
`detect_stack_use_after_return=0`), the static `SURFACE` counts of raw memory
calls, `ASAN_REPORTS`, `LEAK_REPORTS` and `SUMMARY`. The exit code is `0`
clean, `1` reports or failed tests, `2` the target is not a MoonBit module,
`3` incomplete (a package had no tests or did not finish -- never reported
as clean), `4` the run could not be established (no MSVC AddressSanitizer
toolchain on this machine, or the negative control did not trigger), `5` the
result file could not be written. Without a target the demo runs, unchanged.

## Options

`ASAN_OPTIONS` is read at initialisation; `Runtime::init_with` takes the same
string explicitly. Common knobs include `halt_on_error`, `abort_on_error`,
`quarantine_size_mb`, `redzone`, `max_redzone`, `poison_heap`,
`detect_leaks`, `detect_stack_use_after_return`, `detect_container_overflow`,
`log_path`, `suppress=`/`suppressions=`, `print_stats` and `verbosity`.
Unknown or malformed values raise `OptionsError` from `init`/`init_with`.

## Layout

| File | Responsibility |
| --- | --- |
| `shadow.mbt` | shadow mapping, poison/unpoison, layout predicates |
| `vmem.mbt` | portable pages and the native memory bridge |
| `allocator.mbt` | size classes, redzones, quarantine, recycling |
| `instrument.mbt` | `__asan_*` loads/stores, `SanitizedBuffer`, scoped helpers |
| `stack.mbt` / `globals.mbt` | stack frames, fake stack, global metadata |
| `intercept.mbt` / `container.mbt` | interceptors and container annotations |
| `lsan.mbt` | root scanning, leak classification, LSan reports |
| `report.mbt` / `types.mbt` | report construction, rendering, descriptors |
| `options.mbt` | `ASAN_OPTIONS` parsing and flag semantics |
| `internal/nativemem` | C stubs and MoonBit wrappers for real memory |
