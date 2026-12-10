# Round 4 - the corpus was scanned

- act: scan
- round: 4
- release: 0.1.3

The scan of the corpus with the analyser that was published at the time
found this defect in the analyser itself:

The HTTP response was not a source at all, and the analyser never evaluated the body of a closure — so **every flow that crossed a closure was invisible**.

The difference the round was worth on the corpus: 331 → **347** (+16)

The corpus of that round: 69 projects, 1123 `.mbt` files, 1117 read in
full and 16 the parser could not read. The scan is reproducible with the
published tool: `moonx riantr/LunaSanitizer@0.1.3 path/to/project`.
