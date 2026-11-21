# MemorySanitizer in pure MoonBit

A bit-precise uninitialized-memory detector with MSan-style reports, written
entirely in MoonBit with **zero external dependencies**.

```
==1==ERROR: MemorySanitizer: use-of-uninitialized-value
    #0 in main uninit-stack.c:4:7

  Uninitialized value was used in a conditional branch

  Uninitialized value was created by a stack allocation
    #0 in main uninit-stack.c:3:7

SUMMARY: MemorySanitizer: use-of-uninitialized-value uninit-stack.c:4:7 in main
```

## Why this design

Real MemorySanitizer is an LLVM instrumentation pass: it compiles shadow
propagation into the program it checks. That is not available here — MoonBit is
a garbage-collected, memory-safe language, and `moonc` cannot be modified to
emit a shadow pass.

So instead of instrumenting *MoonBit* code, this project instruments a
**simulated C program**. The stack is a faithful re-implementation of MSan's
semantics, with the compiler pass replaced by an interpreter that propagates
shadow on every instruction:

| MSan component | Here |
| --- | --- |
| LLVM shadow instrumentation pass | `vm` — shadow-propagating IR interpreter |
| `__msan_*` runtime + shadow memory | `memory` — simulated 1 MiB address space with a 1:1 shadow map |
| `-fsanitize-memory-track-origins` | `memory` origin map + `report` origin chains |
| Compiler-rt report formatting | `report` — MSan/ASan/LSan-style text |
| The instrumented program | `lang` — a mini-C front end that lowers to the IR |

The result is genuinely dynamic: `int x;` really is uninitialized memory, and
branching on it really does produce a report. Nothing is pattern-matched or
hard-coded per example.

## Quick start

```bash
moon test                       # 109 tests
moon run cmd/main -- --list     # list the 12 bundled examples
moon run cmd/main -- --all      # run them all, with reports
moon run cmd/main -- --demo uninit-stack --show-source
moon run cmd/main -- --source 'int main() { int x; if (x) return 1; return 0; }'
```

Useful flags: `--no-track-origins`, `--no-halt-on-error`, `--no-leaks`,
`--max-reports N`, `--show-source`, `--help`.

There is no file I/O on the wasm target, so C source is passed inline or taken
from the bundled example set.

### As a library

```moonbit
let outcome = @driver.run(source, file="bug.c")
if outcome.count > 0 {
  println(outcome.report)
}
```

`@driver.Outcome` carries `ok`, `compile_error`, `status`, `value`, `output`,
`report`, `count`, `steps` and `abort_reason`.

## Package graph

Strictly acyclic; each layer only knows the ones below it.

```
base      addresses, frames, allocation metadata, error kinds, options
  └─ shadow    Val{bits, shadow, width} + exact propagation rules
      └─ memory    Space: data/shadow/origin maps, allocator, interceptors
          └─ report    Diagnostic, Sink, MSan-style rendering
              └─ ir        register IR, slots, functions, programs
                  └─ vm        the instrumented interpreter + builtins
                      └─ lang      lexer → parser → typed AST → IR
                          └─ driver    composition root, Outcome
                              └─ cmd/main    CLI
examples  12 embedded C programs (dependency-free)
```

`memory` returns plain `AccessCheck` / `FreeCheck` values rather than
diagnostics, which is what keeps it independent of `report`.

## What is detected

**Uninitialized memory (MSan proper).** A value is only reported when it
becomes observable — copying tainted data around is legal, exactly as in MSan:

- conditional branch
- pointer dereference
- array index
- argument to an external function (`printf`, `memcpy`, …)
- value returned from `main`
- divisor
- indirect call target

**Spatial and temporal errors (ASan-style).** Heap/stack/global buffer overflow
and underflow, heap use-after-free, stack use-after-return, double-free, invalid
free, null dereference, wild access, division by zero.

**Leaks (LSan-style).** Reported at exit with the allocation stack of every
unreachable block.

## Bit precision

Shadow is one bit per value bit, not one byte per byte. A result bit is marked
uninitialized only if it actually depends on an uninitialized input bit:

```c
int x;
int masked  = x & 0;             // shadow 0x00000000 — fully known
int zeroed  = x * 0;             // shadow 0x00000000 — fully known
int partial = (x & 0xFF) >> 4;   // shadow 0x0000000f — four bits still unknown
```

The `precision` example prints that shadow value directly via
`__msan_shadow(partial)`, and the run is clean.

The bitwise rules are exact rather than conservative. For AND, a result bit is
known when either operand contributes a *known zero*, or when both bits are
known:

```
s = (sa | a) & (sb | b) & (sa | sb)
```

### A deliberate soundness improvement over MSan

For `+`, `-` and unary `-`, MSan unions the operand shadows. That can miss a
carry out of a tainted region: if bit 3 is unknown, the carry it generates can
change bit 4 and everything above it, even when those operand bits are known.

This engine instead **smears taint upwards from the lowest tainted operand
bit**, which is sound for two's-complement addition and subtraction. It reports
strictly more than MSan here, never less.

### Verified by exhaustive enumeration

`shadow/soundness_test.mbt` does not check a handful of examples. For each
operation it enumerates **every concrete 8-bit value** consistent with each
operand's `(payload, shadow)` pair, runs the real operation on all pairs, and
requires that every result bit which actually varies is marked uninitialized.
A failure there is a false negative in the engine. Seven suites cover bitwise,
additive, multiplication, shifts, division/remainder, selection and fully
uninitialized operands.

## Origin tracking

Every tainted byte carries a 4-byte origin id. Origins form chains, so a report
can explain not just where a value was used but how it got there:

```
  Uninitialized value was used in a conditional branch
    #0 in main origin-chain.c:11:7

  Uninitialized value was stored to memory at
    #0 in main origin-chain.c:9:11

  Uninitialized value was created by an uninitialized value stored to memory
    #0 in main origin-chain.c:7:25

  Uninitialized value was created by a heap allocation
    #0 in main origin-chain.c:6:25
```

Chains survive calls, returns, stores and loads. `--no-track-origins` drops them
and the report shrinks to the use site.

## Supported C subset

Types: `void`, `char`, `short`, `int`, `long`, `unsigned`, `signed`, `size_t`,
pointers, arrays (including multi-dimensional). Sizes follow LP64 (`long` and
pointers are 64 bits).

Statements: `if`/`else`, `while`, `do`/`while`, `for` (with declarations in the
init clause), `break`, `continue`, `return`, blocks, declarations with scalar
or braced initializers, expression statements.

Expressions: all arithmetic/bitwise/comparison/logical operators, assignment and
compound assignment, `++`/`--` (pre and post), unary `-` `+` `!` `~` `*` `&`,
ternary, casts, `sizeof` on types and expressions, subscripting, calls.

Semantics implemented rather than approximated: integer promotions, usual
arithmetic conversions, array-to-pointer decay, pointer scaling and pointer
difference, short-circuit `&&`/`||`, signed vs unsigned division/remainder/
comparison/shift direction, partial array initializers zeroing the rest,
zero-initialized globals, and nested scope shadowing.

Builtins: `malloc`, `calloc`, `realloc`, `free`, `memcpy`, `memmove`, `memset`,
`memcmp`, `strlen`, `printf`, `puts`, `putchar`, `print_int`, `print_str`,
`exit`, `abort`, plus the introspection intrinsics `__msan_shadow` and
`__msan_uninit`.

`//`, `/* */` and preprocessor lines (including backslash continuations) are
skipped, so real-world-looking source with `#include` and `#define` compiles.

## Limitations

These are honest gaps, not bugs:

- **No structs, unions, enums, `typedef`, floats, or function pointers.**
  The `FunctionPointer` use kind exists in the error taxonomy but the front end
  cannot produce one.
- **No nested braced initializers.** `int a[2][3];` indexes, sizes and
  bounds-checks correctly, but `int a[2][3] = {{1,2,3},{4,5,6}};` is rejected;
  assign element-wise instead.
- **Preprocessor lines are skipped, not expanded.** `#define N 4` does not
  substitute `N`; the example sources avoid relying on it.
- **All of a function's slots live for the whole frame.** The IR allocates one
  slot per declaration at frame entry, so use-after-scope *across* blocks in the
  same function is not detected. Returning from a function does release its
  slots, and that is caught as `stack-use-after-return`.
- **No file I/O.** Source is inline or embedded; the wasm target has no `fs`.
- **Fixed 1 MiB address space**, with a bounded call depth (256) and step limit
  (2,000,000) so a runaway program aborts with a reason instead of hanging.
- **`printf` supports `%d %i %u %x %X %p %c %s %%`** — no width, precision,
  length modifiers or `%f`.

## Testing

109 tests, all passing, `moon check` clean with zero warnings.

| Package | Tests | Focus |
| --- | --- | --- |
| `shadow` | 20 | propagation rules + 7 exhaustive soundness suites |
| `memory` | 17 | allocator, redzones, quarantine, interceptors |
| `report` | 7 | snapshot tests of exact report text |
| `vm` | 23 | hand-written IR programs, every error kind |
| `lang` | 32 | end-to-end C source → report |
| `driver` | 10 | every bundled example's verdict, options, compile errors |

The `vm` tests build IR directly with a small assembler, so the engine is
verified independently of the front end. The `lang` tests run real C source and
assert on both the diagnostic kind and the rendered report text.

## License

Apache-2.0