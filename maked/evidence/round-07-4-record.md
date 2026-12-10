# Round 7 - every difference was read

- act: record
- round: 7
- release: 0.1.6

### What the fix was worth on the corpus

The measurement was taken on the frozen snapshot of the corpus, with two builds
that differ in the fix and in nothing else.

| | before | after |
| --- | --- | --- |
| files scanned | 1123 | 1123 |
| files read in full | 1117 | 1117 |
| findings | 567 | **576** |

**0** findings were lost: every sink call that was reported before is reported
after, with the same severity and the same argument. The 9 findings that are
new are in 3 projects, and they are the ones of the table above.

One scan of the frozen corpus takes **255.1 s** against **259.6 s** before the
change: the rule is one more name in a list, and the difference is the noise
of the machine.

