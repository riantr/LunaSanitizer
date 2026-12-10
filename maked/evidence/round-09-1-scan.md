# Round 9 - the corpus was scanned

- act: scan
- round: 9
- release: 0.1.8

The scan of the corpus with the analyser that was published at the time
found this defect in the analyser itself:

**The receiver of a method was not its first parameter, and a summary was the summary of another function.** The parameters of a method were numbered from the first argument, so the taint of the receiver landed on the first argument; the key of a function did not carry the name of its type, so two functions of one package with the same name shared one summary. On top of that the text of an interpolation was read as a path into a record, and the path of a summary grew without end in a function that calls itself.

The difference the round was worth on the corpus: 576 → **597** (+21)

The corpus of that round: 69 projects, 1123 `.mbt` files, 1117 read in
full and 16 the parser could not read. The scan is reproducible with the
published tool: `moonx riantr/LunaSanitizer@0.1.8 path/to/project`.
