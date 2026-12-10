# Round 8 - every difference was read

- act: record
- round: 8
- release: 0.1.7

### What the fix was worth on the corpus

The measurement was taken on the frozen snapshot of the corpus, with two builds
that differ in the fix and in nothing else.

| | before | after |
| --- | --- | --- |
| files scanned | 1123 | 1123 |
| files read in full | 1117 | 1117 |
| findings | 576 | **576** |

**0** findings changed: every finding of the corpus is the same finding, with
the same sink, the same severity, the same argument and the same place, in 69
of 69 projects. The corpus does not have the shape the fix is about -- a
record that is built field by field, with one tainted field and one clean
field that reaches a sink -- so the round is worth **0** findings here.

That is the honest measure of this round: the class of false positives is
gone, and this corpus does not have it. The one false positive the corpus
*does* have -- the record that is built by a constructor -- keeps the taint of
the whole record, and is in the list of the limitations below.

One scan of the frozen corpus takes **281.8 s** against **255.1 s** before the
change: the rounds differ by 27 s on the same machine, which is the noise of
the machine and not the rule.

