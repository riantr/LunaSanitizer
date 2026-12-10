# Round 6 - the corpus was scanned

- act: scan
- round: 6
- release: 0.1.5

The scan of the corpus with the analyser that was published at the time
found this defect in the analyser itself:

**A value that is put into a container was lost.** A method that stores a value in its receiver took the value as an argument, the analyser saw that it was tainted and dropped it — so the receiver, and everything that was read out of it later, stayed clean. One `push` in the middle of the argument handling hid the whole command line of a tool.

The difference the round was worth on the corpus: 379 → **567** (+188)

The corpus of that round: 69 projects, 1123 `.mbt` files, 1117 read in
full and 16 the parser could not read. The scan is reproducible with the
published tool: `moonx riantr/LunaSanitizer@0.1.5 path/to/project`.
