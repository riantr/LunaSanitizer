// AddressSanitizer for MoonBit.
//
// A complete ASan runtime written in MoonBit: 1:8 shadow memory, redzoned
// allocation with quarantine, stack/global/scope lifetime tracking, memory and
// string interceptors, container annotations, LeakSanitizer, ASAN_OPTIONS
// parsing and compiler-rt-shaped reports.
//
// MoonBit has no compiler instrumentation pass, so the runtime is driven
// through the `__asan_*` API in `api.mbt` and the `SanitizedBuffer` /
// `check_access` helpers in `instrument.mbt`. On the native and llvm targets
// `MemoryMode::Native` sources the sanitized heap from C (`@nativemem`), which
// makes poisoned addresses genuine process memory; on wasm, wasm-gc and js the
// same logic runs over a simulated 64-bit address space instead.
