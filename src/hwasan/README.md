# riantr/LunaSanitizer/hwasan

A complete HardwareAddressSanitizer runtime written in MoonBit.

MoonBit has neither hardware address tagging nor a compiler instrumentation
pass, so this package implements HWAddressSanitizer the way the sanitizer itself
works — per-allocation random tags, tag-in-pointer versus tag-in-shadow
comparisons, short-granule handling, re-tagging on free to catch
use-after-free, and tail magic to catch writes that stay inside the last
granule — behind an explicit `__hwasan_*` API that instrumented code (or
generated code) calls. Every check is real: reports carry the memory-tag dump,
allocation/free stacks, address descriptions and the compiler-rt report
layout.

## Features

- **Tagged pointers** — a pointer carries an 8-bit tag in its high bits, the
  way AArch64's top-byte-ignore does; `tag_ptr`, `untag` and `tag_of` move
  the tag around.
- **Shadow memory** — one shadow byte per 16-byte tagging granule, sparse pages,
  and the upstream ambiguity rule that lets a shadow byte be read either as a
  tag or as the size of a short granule.
- **Short granules** — an allocation whose size is not a multiple of the
  granule size stores its valid-prefix size in the shadow and its tag in the
  last byte of the granule, so a small object is still fully protected.
- **Allocator** — 16-byte aligned allocations, a random tag per object, tail
  magic behind every object, re-tagging on free so stale pointers mismatch, and
  invalid-free / double-free detection.
- **Loads and stores** — `__hwasan_load1/2/4/8/16/N` and
  `__hwasan_store1/2/4/8/16/N`, plus `__hwasan_check_mem_access` for the
  compiler's slow path.
- **Allocation bisection** — `malloc_bisect_left` / `malloc_bisect_right` keep
  only the allocations whose stack hash falls into a range tagged, so one
  allocation site can be isolated out of a large program.
- **Stack and globals** — instrumented frames derive an alloca's tag from the
  frame's base tag with `ReTag`, and globals are registered with the same
  scheme.
- **Options** — an `HWASAN_OPTIONS`-compatible parser covering upstream's
  flag set, with validation and suppressions.

## Portability

`MemoryMode::Portable` simulates the 64-bit HWAddressSanitizer address space
inside MoonBit-managed pages, so the entire sanitizer runs and is tested on
`wasm`, `wasm-gc` and `js`.

`MemoryMode::Native` (on `native` / `llvm`) sources the sanitized heap from
the C allocator through the `internal/nativemem` bridge. Tagged addresses are
genuine process pointers, so memory obtained through C interop can be checked,
read and written with real addresses.

```moonbit nocheck
let mode = if @hwasan.native_memory_available() {
  @hwasan.Native
} else {
  @hwasan.Portable
}
let rt = @hwasan.Runtime::new(mode)
try rt.init_with("halt_on_error=0") catch {
  _ => ()
}
let p = try rt.allocate(32) catch {
  _ => 0
}
try rt.store8(p, 0x1122334455667788) catch {
  _ => ()
}
```

## Interface

The entry points mirror compiler-rt's `hwasan_interface.h` and
`hwasan_interface_internal.h`, so the correspondence is one-to-one:

| Function | Purpose |
| --- | --- |
| `__hwasan_init` | Initialise the runtime, honouring `HWASAN_OPTIONS`. |
| `__hwasan_default_options` | The default option string. |
| `__hwasan_enable_allocator_tagging` / `__hwasan_disable_allocator_tagging` | Turn the allocator's tagging on and off at runtime. |
| `__hwasan_tag_memory` / `__hwasan_untag_memory` | Set or clear the shadow of a region. |
| `__hwasan_tag_pointer` / `__hwasan_get_tag_from_pointer` | Move the tag in a pointer. |
| `__hwasan_generate_tag` | Draw a fresh tag from the calling thread's generator. |
| `__hwasan_check_mem_access` | The check every instrumented access performs. |
| `__hwasan_load1/2/4/8/16/N`, `__hwasan_store1/2/4/8/16/N` | Checked accesses. |
| `__hwasan_memcpy` / `__hwasan_memset` / `__hwasan_memmove` | Checked memory functions. |
| `__hwasan_print_shadow` | A human-readable dump of the memory tags. |
| `__hwasan_test_shadow` | The offset of the first byte the pointer cannot reach. |
| `__hwasan_thread_enter` / `__hwasan_thread_exit` | Thread lifecycle hooks. |
| `__hwasan_handle_longjmp` | Clear the tags a non-local jump leaves behind. |
| `__hwasan_set_error_report_callback` | Install a callback for every report. |
| `__hwasan_print_memory_usage` | A one-line summary of the allocator state. |

## Reports

A tag mismatch is reported in compiler-rt's layout: the headline, the access
kind and size, the pointer and memory tags, the stack, the address description
with the `Cause:` line, the allocation and free stacks, and the memory-tag and
short-granule dumps around the faulty address.

```
==1==ERROR: HWAddressSanitizer: tag-mismatch on address 0x300000000000 at pc 0x0
WRITE of size 8 at 0x300000000000 tags: ae/00 (ptr/mem) in thread T1

use-after-free
[0x300000000000,0x300000000040) is a small allocated heap chunk; size: 64 offset: 0
0x300000000000 is located 0 bytes inside a 64-byte region [0x300000000000,0x300000000040)

Memory tags around the buggy address (one tag corresponds to 16 bytes):
  ...
Tags for short granules around the buggy address (one tag corresponds to 16 bytes):
  ...
```

## Demo

`moon run cmd/main` walks through the whole model: a tagged allocation, a valid
access, a stale pointer into freed memory and a pointer with a foreign tag.
