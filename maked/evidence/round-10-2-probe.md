# Round 10 - a probe was written

- act: probe
- round: 10
- release: 0.1.9

The probe of this round is a measurement, and its control is the findings: two
builds that differ in one thing, measured one after the other on every project
of the corpus, and every finding of every project compared.

The measurement of the round:

| | before | after |
| --- | --- | --- |
| one scan of the live corpus (70 projects) | 652.2 | 296.5 |
| one scan of the frozen corpus (69 projects) | 1160.4 | 350.3 |

The drift of the machine is inside every pair, because the two builds are
measured one after the other on every project. The same build gave 407 s and
1160.4 s on the frozen corpus, and 417.4 s and 652.2 s on the live
corpus; one project measured in the live corpus and in the frozen snapshot of it
gave nearly the same time in both places (DependencyWalker 80.2 s against
86.7 s, WireShark 52.3 s against 47.4 s, and the same findings in both), so the
corpus is not what moved.

The control: The findings are the same: **617** findings on the live corpus and **597** on the frozen snapshot, before and after, in the same places, and the 70 and the 69 scan outputs are the same files, byte for byte.
