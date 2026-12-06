# MemTagSanitizer

A memory tagging sanitizer for [MoonBit](https://docs.moonbitlang.com), written
in MoonBit and modelled on the Arm Memory Tagging Extension (MTE) and on the
`-fsanitize=memory-tag` pass of LLVM.

## The idea

Every allocation receives a random **four bit tag**. The tag is stored in the
shadow memory of the object, and every pointer that refers to the object
carries the same tag. A load or a store is only allowed when the tag of the
pointer and the tag of the shadow agree.

```
   pointer                     shadow
+-----------+          +----------------+
| tag | addr |          | tag per 16 B  |
+-----+------+          +----------------+
```

Three kinds of bug fall out of that rule:

| Bug | What the sanitizer sees |
| --- | --- |
| Use after free | The freed memory is re-tagged, so the stale pointer no longer matches |
| Heap overflow into a neighbour | The neighbour carries another tag, so the write does not match |
| Type confusion | The pointer carries the tag of another object |

## The layout of a tagged pointer

A tagged pointer is an `Int64`:

```
 63                    56 55        52 51                            0
+------------------------+------------+-------------------------------+
|          0             |  4 bit tag |            address           |
+------------------------+------------+-------------------------------+
```

The tag lives in bits 55..52 and the address in bits 51..0. AArch64 keeps the
tag in the top nibble of the top byte; the tag was moved down to bit 52 here
because MoonBit's `Int64` is signed, and a tag below bit 56 keeps every tagged
pointer positive. Application addresses live below `2^48`, so the address part
of a tagged pointer is never disturbed.

The tag `0` is reserved: it marks memory that carries no tag, so an untagged
pointer can never reach tagged memory and a tagged pointer can never reach
untagged memory.

## The shadow

The shadow holds one tag per **16 byte granule**, and it packs two granules
into one byte, exactly like the hardware. One shadow byte therefore describes
32 bytes of application memory.

The shadow is sparse: pages are materialised on first touch, so the whole
simulated address space can be addressed without reserving terabytes.

## What the sanitizer can and cannot do

MoonBit has no compiler instrumentation pass and no hardware memory tagging.
The check therefore happens where the program asks for it:

* the runtime provides an explicit `__mt_*` interface, the moral equivalent of
  the calls an instrumented binary would make;
* `TaggedBuffer` is a byte buffer whose every access is checked, the portable
  stand-in for a raw C buffer;
* on the native and llvm targets the bridge replaces the allocator of the
  process, so that **every** allocation of the program carries a tag, including
  the ones the MoonBit runtime makes and the ones C interop obtains.

What the sanitizer cannot do is check a load or a store that the program
performs on raw memory without going through the interface. The MoonBit
garbage collector moves and frees objects behind the back of the program, so
the tags of the objects it manages are not tracked.

## Usage

```moonbit
import {
  "riantr/LunaSanitizer/memtag",
}

fn main {
  let rt = @memtag.Runtime::new(@memtag.Native)
  rt.init_with("halt_on_error=0") catch { _ => () }
  let p = rt.allocate(32L) catch { _ => 0L }
  rt.store8(p, 0x1122334455667788L) catch { _ => () }
  rt.free(p) catch { _ => () }
  // The pointer is stale now, and the sanitizer says so.
  ignore(rt.load8(p) catch { _ => 0L })
}
```

The `__mt_*` interface mirrors the runtime of a compiled program:

| Function | Purpose |
| --- | --- |
| `__mt_init` | Initialise the runtime, reading `MEMTAG_OPTIONS` |
| `__mt_tag_memory`, `__mt_untag_memory` | Tag or untag a region |
| `__mt_tag_pointer`, `__mt_get_tag_from_pointer` | Read and write the tag of a pointer |
| `__mt_generate_tag`, `__mt_create_tag` | A fresh random tag |
| `__mt_check_mem_access`, `__mt_check_load`, `__mt_check_store` | The check of an access |
| `__mt_load1` .. `__mt_load16`, `__mt_store1` .. `__mt_store16` | Checked loads and stores |
| `__mt_memcpy`, `__mt_memmove`, `__mt_memset` | Copy and fill with a check |
| `__mt_test_shadow` | The offset of the first byte the pointer cannot reach |
| `__mt_print_shadow`, `__mt_print_memory_usage`, `__mt_print_stats` | Diagnostics |
| `__mt_thread_enter`, `__mt_thread_exit` | Register a thread |
| `__mt_handle_longjmp` | Clear the tags a non-local jump leaves behind |
| `__mt_register_global` | Register a global and give it a tag |
| `__mt_get_alloc_stack`, `__mt_get_free_stack` | The allocation and deallocation traces |

Stack frames and globals are tagged like the heap:

```moonbit
let frame = rt.stack_allocate([("buffer", 64L)], "demo", "demo.mbt", 12)
let pointer = rt.local_pointer(frame, "buffer")
```

Every local of a frame derives its own tag from the base tag of the frame with
the exclusive-or upstream calls `ReTag`, and the globals of a module derive
their tags from the hash of the module name.

## Options

The runtime reads `MEMTAG_OPTIONS` from the environment, a colon separated
list of `key=value` pairs:

| Flag | Default | Meaning |
| --- | --- | --- |
| `halt_on_error` | `true` | Stop after the first violation |
| `tag_in_malloc` | `true` | Tag the memory the allocator hands out |
| `tag_in_free` | `true` | Re-tag freed memory, so stale pointers are caught |
| `random_tags` | `true` | Use random tags instead of a counter |
| `tag_bits` | `0` | Restrict the tag to fewer than four bits |
| `check_tail_magic` | `true` | Verify the tail magic at free time |
| `quarantine_size` | `0` | Bytes of freed memory kept for the report |
| `poison_on_partial_store` | `false` | Mark a granule mixed after a partial store |
| `intercept_native` | `true` | Tag the memory of the native allocator |
| `log_path` | `stderr` | `stderr`, `stdout`, `none` or a file name |
| `print_summary` | `true` | Print the one-line summary of a report |
| `suppress` | none | Suppress a report kind, repeatable |
| `malloc_bisect_left`, `malloc_bisect_right` | `0` | Tag only the allocations in a hash range |

`MEMTAG_OPTIONS=help=1` prints the whole list.

## The report

A report follows the layout of compiler-rt:

```
==48664==ERROR: MemTagSanitizer: tag-mismatch on address 0x2886bfeecf0 at pc 0x0
READ of size 8 at 0x2886bfeecf0 tags: e/a (ptr/mem) in thread T1

use-after-free
[0x2886bfeecf0,0x2886bfeed10) is a small unallocated heap chunk; size: 32 offset: 0
0x2886bfeecf0 is located 0 bytes inside a 32-byte region [0x2886bfeecf0,0x2886bfeed10)

Memory tags around the buggy address (one tag corresponds to 16 bytes):
  0x2886bfeebc0: 0  0  0  0 [a] a  0  0  0  0  0  0  0  0  0  0
SUMMARY: MemTagSanitizer: tag-mismatch (0x2886bfeecf0 in T39712)
```

## The files of the package

| File | Content |
| --- | --- |
| `tag.mbt` | The tag model, the pointer layout and the tag generator |
| `shadow.mbt` | The packed shadow memory |
| `check.mbt` | The access check and the reports |
| `allocator.mbt` | The tagged allocator, the quarantine and the tail magic |
| `globals.mbt` | The registration and the tagging of the globals |
| `stack.mbt` | The instrumented stack frames |
| `thread.mbt` | The thread registry and the logical stack traces |
| `runtime.mbt` | The state of the sanitizer |
| `options.mbt` | The `MEMTAG_OPTIONS` surface |
| `api.mbt` | The `__mt_*` interface |
| `memtag.mbt` | The convenience API and `TaggedBuffer` |
| `vmem.mbt` | The address space, portable and native |
| `internal/nativemem` | The bridge to the process: real memory, real threads, the replaced allocator |
| `cmd/main` | A tour of the sanitizer |

## Building and testing

```sh
moon build
moon test
moon test --target native
moon run cmd/main --target native
```

The tests run on the portable address space by default; the file
`native_memtag_test.mbt` only builds for the native and the llvm target,
because it reaches the real memory of the process.

## Known limitations

* MoonBit has no compiler pass, so the check only happens where the program
  asks for it. A program that reads raw memory without the interface is not
  checked.
* The garbage collector of MoonBit manages the objects of the program, and it
  neither asks for nor respects a tag. The tags of the heap of the sanitizer
  and the tags of the native allocator are two separate worlds.
* The hardware does not detect a write that stays inside the last granule of
  an object, because the whole granule carries one tag. The sanitizer detects
  it with the tail magic, at the moment the object is freed.
* A partial store leaves a granule mixed, but the hardware cannot express
  that. The sanitizer can, with `poison_on_partial_store=1`, but then every
  store that covers less than a whole granule poisons it, which includes
  ordinary writes of a few bytes.
