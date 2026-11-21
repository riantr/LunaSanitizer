// Module: riantr/moonbit_sanitizer
//
// The MoonBit sanitizer family in ONE module, in the shape of
// `moonbit-community/rabbita`: a single module manifest, a single README, and
// one package per sanitizer under `src/`.
//
// The repository root is also a MoonBit WORKSPACE (`moon.work`); the module
// below is its single member, so `moon check --target all`,
// `moon test --target all`, `moon info` and `moon clean` can be run from the
// root and cover every sanitizer at once.
//
// The ROOT package is a thin executable forwarder to `src/driver`. It exists
// so that `moonx riantr/moonbit_sanitizer@latest <target>` works without
// naming a package: an unpinned `moonx <module>` resolves the ROOT package,
// and with no root executable it fails with "Prebuilt wasm asset does not
// exist" -- the registry holds no prebuilt wasm for this module.
name = "riantr/moonbit_sanitizer"

version = "0.1.0"

readme = "README.md"

repository = "https://github.com/riantr/moonbit_sanitizer"

license = "Apache-2.0"

keywords = [
  "sanitizer",
  "asan",
  "tsan",
  "lsan",
  "msan",
  "ubsan",
  "memtag",
  "taint-analysis",
  "memory-safety",
]

description = "The MoonBit sanitizer family in one module: AddressSanitizer, ThreadSanitizer, LeakSanitizer, MemorySanitizer, MemTagSanitizer, HWAddressSanitizer, KernelHWAddressSanitizer, RealtimeSanitizer, UndefinedBehaviorSanitizer and a taint/dataflow analyzer, plus a root CLI that QA-scans a module or a path straight from mooncakes.io."

// wasm, not js: the root CLI needs the async runtime (file IO + `moon
// fetch`), and `moonx` runs the wasm backend. The js backend has no async
// runtime, so those packages degrade and their functions vanish. The driver
// names its supported set explicitly, so js and wasm-gc SKIP it instead of
// failing.

preferred_target = "wasm"

import {
  "moonbitlang/async@0.22.10",
  "moonbitlang/lexer@0.4.5",
  "moonbitlang/parser@0.4.9",
  "moonbitlang/x@0.5.8",
}
