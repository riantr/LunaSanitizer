# KernelHWAddressSanitizer for MoonBit

A hardware-style address sanitizer for MoonBit, modelled on Linux's
`KHWASan` (`CONFIG_KASAN_HW_TAGS`) and on compiler-rt's
`HardwareAddressSanitizer`.

Instead of a shadow byte per eight bytes of application memory, every
allocation receives a random **tag**, and every pointer **carries that tag**.
An access is legal only when the tag of the pointer matches the tag of the
memory it names. A stale pointer into a released block therefore mismatches,
an overflow lands in a redzone with a different tag, and a wild pointer finds
no tagged memory at all.

## Why a tag-based design

A tag check needs no instrumentation of the whole address space and no
reserved shadow region, and it catches overflows of *any* size: the byte after
the object no longer needs to sit inside a redzone of a fixed size, because
the neighbouring memory carries a different tag.

The trade-off is probabilistic in hardware: with four tag bits a stale pointer
escapes detection with probability 1/16. This implementation keeps the
hardware semantics but removes most of that probability: a block that is
handed out again at the same address never inherits the tag of its previous
occupant, so the stale pointer always mismatches.

## What MoonBit allows, and what this uses

The MoonBit runtime offers no allocation callback, no compiler-level
instrumentation and no unwinder, so the sanitizer is built as two explicit
layers:

| Platform fact | How the sanitizer works around it |
| --- | --- |
| No allocation hook | The sanitizer owns its allocator; `khwasan_malloc` and friends hand out tagged pointers. |
| No compiler instrumentation | An explicit checked access layer: `checked_read`, `checked_write`, `load_*`, `store_*` and `TaggedBuffer`. |
| No unwinder | The compiler fills a `loc~ : SourceLoc` parameter with the call site, so reports name the MoonBit line that made the access or the allocation. |
| No GC callback | A buffer owns an external object whose finalizer records the release; the sanitizer picks it up on its next pass. |

## The memory model

- A **granule** is the unit a tag applies to: 8 bytes by default, the shadow
  granularity of compiler-rt's HardwareAddressSanitizer, or 16 bytes for the
  arm64 MTE granule.
- A **tag** is 4 bits by default, as in arm64 MTE, or up to 8 bits for the
  TBI layout. The top tag is reserved for the runtime and never handed out.
- A **tagged pointer** is a 64-bit word whose top byte holds the tag and whose
  lower 56 bits hold the address, exactly like the tagged pointer ABI of arm64.
- The **tag map** records, for every granule, the tag its memory carries and
  how many bytes at the start of the granule are addressable. It is a sparse
  side table, so a buffer overflow cannot corrupt its own metadata.
- Every allocation is carved as `[left redzone | user region | right redzone]`
  out of one native allocation. The redzones carry a poison tag, so an
  overflow of any size is detected.
- A released block moves into the **quarantine** with a fresh tag and is only
  handed back to the allocator once the quarantine budget is exhausted. This
  is what keeps use-after-free detectable for a while.

## Detected violations

| Report | Meaning |
| --- | --- |
| `tag-mismatch` | The pointer carries a tag the block does not have. |
| `out-of-bounds` | The access starts in a redzone or runs past the end of the block. |
| `use-after-free` | The block was released; the pointer still carries the old tag. |
| `wild-pointer` | The address belongs to no allocation. |
| `use-after-poison` | The bytes were poisoned by the program. |
| `container-overflow` | The access leaves the container annotation of its block. |
| `double-free` | The block was already released. |
| `invalid-free` | The address was never handed out by the allocator. |
| `direct-leak` | The allocation was still live when the leak check ran. |

## Using it

```mbt nocheck
///|
fn main {
  @khwasan.__khwasan_init_with("halt_on_error=0") catch {
    _ => ()
  }
  let ptr = @khwasan.khwasan_malloc(64)
  let rt = @khwasan.runtime()
  rt.store_u32(ptr, 0x11223344U)
  println("value = \{rt.load_u32(ptr)}")
  @khwasan.khwasan_free(ptr)
}
```

A violation is reported like this:

```
=================================================================
==1234==ERROR: KernelHWAddressSanitizer: out-of-bounds on address 0x...
READ of size 4 at 0x... thread T1
    #0 0x0 in khwasan check src/khwasan/cmd/main/main.mbt:33:3 (riantr/LunaSanitizer)

Address 0x... is located 0 bytes to the right of 32-byte region [0x..., 0x...)
Memory tag of the region is 0x09, pointer tag is 0x0d
the access starts in a redzone of a 32-byte allocation

allocated by thread T1 here:
    #0 0x0 in khwasan_malloc src/khwasan/cmd/main/main.mbt:31:13 (riantr/LunaSanitizer)

Tag map around the buggy address:
  =>0x...: 09  09  09  09  0d  0d  0d  0d [09] 09  09  ..  ..  ..  ..  ..  ..

SUMMARY: KernelHWAddressSanitizer: out-of-bounds src/khwasan/cmd/main/main.mbt:33:3 in khwasan check
=================================================================
```

## Options

The sanitizer reads `KHWASAN_OPTIONS` from the environment, or takes an
explicit option string. The format is `key=value:key=value`.

| Option | Default | Meaning |
| --- | --- | --- |
| `tag_bits` | 4 | Number of bits a tag occupies (2 to 8). |
| `granule_size` | 8 | Bytes covered by one granule, 8 or 16. |
| `redzone` | 16 | Minimum redzone per side, in bytes. |
| `max_redzone` | 2048 | Largest redzone the size class may grow into. |
| `quarantine` | true | Keep released chunks so use-after-free stays detectable. |
| `quarantine_size_mb` | 256 | Quarantine budget in megabytes. |
| `thread_local_quarantine_size_kb` | 1024 | Per-thread quarantine cache in kilobytes. |
| `halt_on_error` | true | Stop at the first violation. |
| `detect_leaks` | true | Report allocations that are still live. |
| `malloc_context_size` | 30 | Stack frames kept per allocation. |
| `log_path` | stderr | Where reports go: `stderr`, `stdout` or a file. |
| `print_summary` | true | Print the SUMMARY line. |
| `print_legend` | true | Print the legend above the tag dump. |
| `tag_backend` | software | `software` or `mte`. |
| `suppressions` | - | Bug kind to suppress, repeatable. |

## The arm64 Memory Tagging Extension

On arm64 CPUs that implement MTE, and on a Linux kernel that accepts tagged
user pointers, the sanitizer can keep the tags in the memory controller
instead of the side table. The backend is selected automatically when the
platform supports it, and can be forced with `tag_backend=mte`.

The C stub implements the three MTE instructions the sanitizer needs (`stg`,
`ldrg` and the `prctl` call that asks the kernel for tagged pointers). The
software backend remains the reference implementation and is what the test
suite exercises.

## Limitations

- The MoonBit garbage collector owns the memory of ordinary MoonBit values,
  and the runtime exposes no way to tag it. The sanitizer therefore guards the
  memory it hands out itself: native allocations, FFI buffers and the
  `TaggedBuffer` type.
- Without compiler instrumentation, an access that does not go through the
  checked layer is not checked. Use `TaggedBuffer` or the `load_*` / `store_*`
  helpers for memory that must be guarded.
- MoonBit has no unwinder, so a report carries the source location of the
  call that made the access, of the allocation and of the release, rather than
  a full native backtrace.
