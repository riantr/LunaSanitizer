# Round 2 - the corpus was scanned

- act: scan
- round: 2
- release: 0.1.1

The scan of the corpus with the analyser that was published at the time
found this defect in the analyser itself:

The policy named `get_cli_args`, `get_args` and `getenv` — **functions no package has**. The real API of `moonbitlang/core/env` is `args()` and `get_env_vars()`, so command line and environment taint was missed entirely.

The difference the round was worth on the corpus: 12 → **250** (+238)

The corpus of that round: 69 projects, 1123 `.mbt` files, 1117 read in
full and 16 the parser could not read. The scan is reproducible with the
published tool: `moonx riantr/LunaSanitizer@0.1.1 path/to/project`.
