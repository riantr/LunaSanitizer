# Round 5 - the corpus was scanned

- act: scan
- round: 5
- release: 0.1.4

The scan of the corpus with the analyser that was published at the time
found this defect in the analyser itself:

A directory named `target` was skipped, and **eight kinds of sub-expression were never evaluated**, so a sink inside one of them was never reported and the taint that leaves through a `break`, through the `else` block of a `guard` or through the branches of a `try` was lost.

The difference the round was worth on the corpus: 347 → **347** (+0)

The corpus of that round: 69 projects, 1123 `.mbt` files, 1117 read in
full and 16 the parser could not read. The scan is reproducible with the
published tool: `moonx riantr/LunaSanitizer@0.1.4 path/to/project`.
