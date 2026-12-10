# Round 8 - the corpus was scanned

- act: scan
- round: 8
- release: 0.1.7

The scan of the corpus with the analyser that was published at the time
found this defect in the analyser itself:

**A field of a record carried the taint of its siblings.** A record is one value for the analyser, so one tainted field made every field of it tainted, and a field that only holds a fixed text was reported as tainted.

The difference the round was worth on the corpus: 576 → **576** (+0)

The corpus of that round: 69 projects, 1123 `.mbt` files, 1117 read in
full and 16 the parser could not read. The scan is reproducible with the
published tool: `moonx riantr/LunaSanitizer@0.1.7 path/to/project`.
