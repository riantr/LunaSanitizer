# Round 7 - the corpus was scanned

- act: scan
- round: 7
- release: 0.1.6

The scan of the corpus with the analyser that was published at the time
found this defect in the analyser itself:

**The standard error channel was not a sink.** The rule of the standard output is `print*`, and a glob matches from the start of a name, so `eprintln` — the way the standard library writes to the standard error channel — was not matched by it. A value that came from the command line and was printed there was not reported.

The difference the round was worth on the corpus: 567 → **576** (+9)

The corpus of that round: 69 projects, 1123 `.mbt` files, 1117 read in
full and 16 the parser could not read. The scan is reproducible with the
published tool: `moonx riantr/LunaSanitizer@0.1.6 path/to/project`.
