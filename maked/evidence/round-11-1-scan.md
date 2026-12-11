# Round 11 - the corpus was scanned

- act: scan
- round: 11
- release: 0.1.10

The corpus was scanned with the analyser that was published at the time. The
live corpus holds 70 projects, 1142 files, 1136 of them read in full and 16 the
parser could not read, and the scan finds **617** findings in 34 projects.

The census of the call names of the corpus was taken again as well -- 8303 free
names and 127 qualified calls of the standard library -- and no name that the
corpus uses is a sink or a source that no rule of the policy covers.

The tenth round had left a question open: one file of the corpus was scanned
in 195 s in one run and in 667 s in another, and nothing explained the
difference. The eleventh round did not look for a new rule; it asked what the
analyser spends its time on, and it asked it with a build that counts its own
work, because the time of a run on this machine moves by a factor of three
and cannot answer that.
