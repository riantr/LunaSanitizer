# Round 10 - the corpus was scanned

- act: scan
- round: 10
- release: 0.1.9

The corpus was scanned with the analyser that was published at the time. The
live corpus holds 70 projects, 1142 files, 1136 of them read in full and 16 the
parser could not read, and the scan finds **617** findings in 34 projects. The
frozen snapshot of the corpus -- 69 projects and 1123 files, the snapshot every
measurement of a round is taken on -- finds **597** in 33.

The corpus did not grow into a new defect: the project that appeared since the
snapshot -- `moonbit_Checkmarx` -- brings 20 findings of its own, and the
findings of the 69 projects that both corpora hold are the same, one by one.
The census of the call names of the corpus was taken again as well -- 8303 free
names and 127 qualified calls of the standard library -- and no name that the
corpus uses is a sink or a source that no rule of the policy covers.

The tenth round therefore did not look for a new rule; it looked at what the
analyser spends its time on, because the ninth round had left that bill unpaid:
one scan of the frozen corpus took 407 s against 231 s before that round, and
the round said why in a way that the tenth round measured to be wrong.
