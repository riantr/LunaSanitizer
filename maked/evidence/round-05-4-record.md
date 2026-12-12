# Round 5 - every difference was read

- act: record
- round: 5
- release: 0.1.4

### What the fix was worth on the corpus

| | before | after |
| --- | --- | --- |
| files scanned (live corpus) | 1094 | **1098** |
| files read in full | 1088 | **1092** |
| files the parser could not read | 6 | 6 |
| parse errors the parser reported | 16 | 16 |
| findings | 347 | **347** |

The four files that are new to the scan are the ones of
`moonbit_pydbg/src/target`, and they carry no flow to a sink.

One scan of the frozen corpus takes **186.5 s** on the machine these numbers
were taken on, against **182.3 s** before the change: the analyser now
evaluates a handful of sub-expressions it used to skip, and that costs
**2.3%**.

The 347 findings are the same findings: every one of them has the same
sink, the same severity, the same taint labels and the same set of
propagation steps as before, in 68 of 68 projects. The only difference is
the order of the steps of three findings of `moonbit_QiAnXin`.

**The corpus contains no flow that reaches a sink through one of the eight
constructs.** The fix is therefore measured by the probes and by the
regression tests, and not by the number of findings — the same way the HTTP
source rules of round 4 added nothing to this corpus.

