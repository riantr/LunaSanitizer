# Round 11 - a probe was written

- act: probe
- round: 11
- release: 0.1.10

The probe of this round is a build that counts its own work -- the rounds of
every fixpoint and the bodies that were evaluated -- because the number of
that work does not depend on how fast the machine is.

The control of the measurement is the number itself: eight scans of one
project of the corpus gave the same count every time. The analyser is
deterministic, and the 195 s and the 667 s of the tenth round were the
machine and not the analyser.

The count says what the defect is: the fixpoint of the summaries never settled.
It ran its sixteen rounds -- the limit -- for every project of the corpus,
every time, and the build named the summaries that never settled: 17 of them
in `moonbit_KuiwanCodeSecurity` and 2 in `moonbit_DependencyWalker`.

| | before | after |
| --- | --- | --- |
| rounds of the fixpoint of the summaries, `moonbit_DependencyWalker` | 16 | **4** |
| bodies evaluated there | 2336 | **584** |
| rounds of the fixpoint of the summaries, `moonbit_KuiwanCodeSecurity` | 16 | **9** |
| bodies evaluated there | 12144 | **6831** |
| rounds of the fixpoint of the summaries, `moonbit_WireShark` | 7 | 7 |
| bodies evaluated there | 1988 | 1988 |

`moonbit_WireShark` has no two definitions of one name, and its fixpoint
settled before the change and settles after it: the change does not make the
fixpoint slower anywhere.
