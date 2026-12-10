# Round 1 - the corpus was scanned

- act: scan
- round: 1
- release: 0.1.0

The scan of the corpus with the analyser that was published at the time
found this defect in the analyser itself:

A file the parser could not read was counted as clean, so a target was "shown" to be free of flows it was never read for. Parse errors had no position.

The difference the round was worth on the corpus: 12 → 12

The corpus of that round: 69 projects, 1123 `.mbt` files, 1117 read in
full and 16 the parser could not read. The scan is reproducible with the
published tool: `moonx riantr/LunaSanitizer@0.1.0 path/to/project`.
