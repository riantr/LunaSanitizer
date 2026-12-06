# memtag

A memory tagging sanitizer for MoonBit, modelled on the Arm Memory Tagging
Extension and on the `-fsanitize=memory-tag` pass of LLVM.

Every allocation receives a random four bit tag. The tag is stored in the
shadow memory of the object, and every pointer that refers to the object
carries the same tag. A load or a store is only allowed when the tag of the
pointer and the tag of the shadow agree, so a use after free, a heap overflow
into a neighbour and a type confusion are all caught by the same rule.

## The main pieces

- `tag.mbt` — the four bit tag, the layout of a tagged pointer and the tag
  generator.
- `shadow.mbt` — the shadow memory: one tag per sixteen byte granule, two
  granules per byte.
- `check.mbt` — the check of an access and the reports.
- `allocator.mbt` — the tagged allocator, the quarantine and the tail magic.
- `globals.mbt`, `stack.mbt` — the tagging of the globals and of the stack
  frames.
- `api.mbt` — the `__mt_*` interface, the moral equivalent of the calls an
  instrumented binary makes.
- `memtag.mbt` — `TaggedBuffer`, a byte buffer whose every access is checked.

## Usage

```moonbit nocheck
///|
import {
  "riantr/LunaSanitizer/memtag",
}

///|
fn main {
  let rt = @memtag.Runtime::new(@memtag.Native)
  rt.init_with("halt_on_error=0") catch {
    _ => ()
  }
  let p = rt.allocate(32L) catch { _ => 0L }
  rt.store8(p, 0x1122334455667788L) catch {
    _ => ()
  }
  rt.free(p) catch {
    _ => ()
  }
  ignore(rt.load8(p) catch { _ => 0L })
}
```

The runtime reads its configuration from `MEMTAG_OPTIONS`, a colon separated
list of `key=value` pairs; `MEMTAG_OPTIONS=help=1` prints the whole list.

On the native and the llvm target the bridge replaces the allocator of the
process, so that every allocation of the program carries a tag. On wasm,
wasm-gc and js the same runtime works over a simulated address space.
