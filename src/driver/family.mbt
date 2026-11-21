///|
/// | One member of the sanitizer family.
pub(all) struct Sanitizer {
  /// | The package name inside this module.
  name : String
  /// | What this sanitizer detects.
  detects : String
  /// | The targets the gate builds and tests it on.
  targets : String
  /// | The command that runs its demo from the registry.
  run : String
}

///|
/// | The family, in the order the README lists it.
///
/// | The catalogue is the single place that knows how each member is invoked,
/// | so `--list` and the README cannot drift apart from each other.
pub fn family() -> Array[Sanitizer] {
  [
    {
      name: "asan",
      detects: "heap buffer overflows, use-after-free, double frees",
      targets: "wasm, native",
      run: "moonx riantr/moonbit_sanitizer/src/asan/cmd/main@latest",
    },
    {
      name: "tsan",
      detects: "data races, lock-order inversions, thread leaks",
      targets: "wasm, native",
      run: "moonx riantr/moonbit_sanitizer/src/tsan/cmd/main@latest",
    },
    {
      name: "lsan",
      detects: "allocations that were never released",
      targets: "native",
      run: "moonx riantr/moonbit_sanitizer/src/leaksanitizer/cmd/main@latest",
    },
    {
      name: "msan",
      detects: "reads of uninitialized memory",
      targets: "wasm, native",
      run: "moonx riantr/moonbit_sanitizer/src/memory_sanitizer/cmd/main@latest",
    },
    {
      name: "memtag",
      detects: "memory-tag mismatches (Arm MTE style)",
      targets: "wasm, native",
      run: "moonx riantr/moonbit_sanitizer/src/memtag/cmd/main@latest",
    },
    {
      name: "hwasan",
      detects: "tag-in-pointer versus tag-in-shadow mismatches",
      targets: "wasm, native",
      run: "moonx riantr/moonbit_sanitizer/src/hwasan/cmd/main@latest",
    },
    {
      name: "khwasan",
      detects: "kernel-style hardware address tagging errors",
      targets: "native",
      run: "moonx riantr/moonbit_sanitizer/src/khwasan/cmd/main@latest",
    },
    {
      name: "rtsan",
      detects: "calls that break real-time safety",
      targets: "wasm, native",
      run: "moonx riantr/moonbit_sanitizer/src/rtsan/cmd/main@latest",
    },
    {
      name: "ubsan",
      detects: "signed overflow, null, alignment, bounds, shift errors",
      targets: "wasm, native",
      run: "moonx riantr/moonbit_sanitizer/src/ubsan/cmd/ubsan@latest",
    },
    {
      name: "dataflow",
      detects: "taint flows from untrusted sources to dangerous sinks",
      targets: "wasm, native",
      run: "moonx riantr/moonbit_sanitizer/src/dataflowsanitizer/cmd/main@latest",
    },
  ]
}

///|
/// | Print the family, one member per line.
pub fn print_family() -> Unit {
  let entries = family()
  println("riantr/moonbit_sanitizer -- the MoonBit sanitizer family")
  println("\{entries.length()} sanitizer(s):")
  for entry in entries {
    println("  \{entry.name}\t\{entry.targets}\t\{entry.detects}")
    println("      \{entry.run}")
  }
}
