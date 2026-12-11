# Round 11 - every difference was read

- act: record
- round: 11
- release: 0.1.10

Both builds were run over the corpus and the difference of the two reports was
computed: **617** findings before and **617** after, in the same places, with
the same sinks and the same arguments. Four projects of the corpus report more
than they did, and every one of the four reports the same finding with more of
the truth in it:

* `moonbit_DependencyWalker` names the content of the file that
  `read_text_file` reads as an origin of the flow, next to the command line,
  in 33 findings. The flow is real -- `load_graph` reads the file, and the
  graph it builds is what `graph_output` renders -- and the report named only
  the command line before.
* `moonbit_PE-bear`, `moonbit_Tetragon` and `moonbit_Themida` name the fields
  the taint travelled through -- the `source`, the `sink` and the `detector`
  of `moonbit_Tetragon` -- which the summary of the second definition of
  `main` had taken away.

Every one of the differences was read one by one, and there is none that is a
false positive: the change keeps what the analyser knew and gives up what it
had computed and then dropped.

The round is written into the ledger of this project
(`docs/corpus-analysis.md`) as its eleventh section, and the version of the
module moves from 0.1.9 to 0.1.10.
