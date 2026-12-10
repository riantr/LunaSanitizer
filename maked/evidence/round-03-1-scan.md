# Round 3 - the corpus was scanned

- act: scan
- round: 3
- release: 0.1.2

The scan of the corpus with the analyser that was published at the time
found this defect in the analyser itself:

The sink rules named `process.run`, `fs.remove`, `fs.mkdir`, `fs.rename`, `fs.chmod`, `fs.symlink`, `fs.create`, `read_text`, `write_text` — several of them under names no package uses — and the source rule `read_to_string` never existed at all. **Command execution and most path operations were invisible.** On top of that the analyser dropped the package of a method receiver, so a qualified rule could not match the import syntax that is used today.

The difference the round was worth on the corpus: 250 → **331** (+81)

The corpus of that round: 69 projects, 1123 `.mbt` files, 1117 read in
full and 16 the parser could not read. The scan is reproducible with the
published tool: `moonx riantr/LunaSanitizer@0.1.2 path/to/project`.
