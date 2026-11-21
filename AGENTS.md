# Project Agents.md Guide

This is a [MoonBit](https://docs.moonbitlang.com) project.

You can browse and install extra skills here:
<https://github.com/moonbitlang/skills>

## Project Structure

- MoonBit packages are organized per directory; each directory contains a
  `moon.pkg` file listing its dependencies. Each package has its files and
  blackbox test files (ending in `_test.mbt`) and whitebox test files (ending in
  `_wbtest.mbt`).

- In the toplevel directory, there is a `moon.mod` file listing module
  metadata.

## This repository

`riantr/moonbit_sanitizer` is ONE module with ONE package per sanitizer. It
used to be ten repositories with ten module manifests; they are now ten
packages under `src/`.

- The repository root is the module. `moon.mod` names it
  `riantr/moonbit_sanitizer`.

- The root is also a MoonBit **workspace**: `moon.work` lists the single
  member `"."`. A `moon.work` in the same directory as a module takes
  precedence over the module manifest, so `"."` MUST be listed or the module
  is silently skipped ("`moon.work` takes precedence over the module manifest
  in the same directory, but that module is not listed as a workspace member").

- `src/<sanitizer>/` is one package per sanitizer. The package names are the
  ORIGINAL names of the ten modules (`asan`, `hwasan`, `khwasan`,
  `leaksanitizer`, `memory_sanitizer`, `memtag`, `rtsan`, `tsan`, `ubsan`,
  `dataflowsanitizer`) so that the code needed no rewrite: a package's short
  name is what `@name` refers to, and several packages refer to themselves
  (`@leaksanitizer` inside the leaksanitizer package). Renaming a package is
  therefore a CODE change, not just a directory move.

- `src/<sanitizer>/cmd/<name>/` is that sanitizer's executable package. The
  short name of an executable must differ from the library it imports, or
  moon reports "Duplicate alias".

- `src/driver/` is the unified driver behind the root executable.

- The root package is an executable (`pkgtype(kind: "executable")`) because
  `moonx riantr/moonbit_sanitizer@latest` resolves the ROOT package. With no
  root executable it fails with "Prebuilt wasm asset does not exist" --
  mooncakes holds no prebuilt wasm for this module.

- `test/fixtures/` holds the taint-analysis fixtures. The analyser tests load
  them by a path relative to the MODULE ROOT, not to the package directory,
  because `moon test` runs with the module root as the working directory.

## Coding convention

- MoonBit code is organized in block style, each block is separated by `///|`,
  the order of each block is irrelevant. In some refactorings, you can process
  block by block independently.

- Try to keep deprecated blocks in file called `deprecated.mbt` in each
  directory.

## Tooling

- `moon fmt` is used to format your code properly.

- `moon ide` provides project navigation helpers like `peek-def`, `outline`, and
  `find-references`. See $moonbit-agent-guide for details.

- `moon info` is used to update the generated interface of the package, each
  package has a generated interface file `.mbti`, it is a brief formal
  description of the package. If nothing in `.mbti` changes, this means your
  change does not bring the visible changes to the external package users, it is
  typically a safe refactoring.

- In the last step, run `moon info && moon fmt` to update the interface and
  format the code. Check the diffs of `.mbti` file to see if the changes are
  expected.

- Run `moon test` to check tests pass. MoonBit supports snapshot testing; when
  changes affect outputs, run `moon test --update` to refresh snapshots.

- Prefer `assert_eq` or `assert_true(pattern is Pattern(...))` for results that
  are stable or very unlikely to change. For snapshot tests that record
  structured debugging output, derive `Debug` and use `debug_inspect`, rather
  than deriving `Show` for debugging. For solid, well-defined results (e.g.
  scientific computations), prefer assertion tests. You can use
  `moon coverage analyze > uncovered.log` to see which parts of your code are
  not covered by tests.
