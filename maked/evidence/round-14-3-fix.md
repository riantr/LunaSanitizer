# Round 14 - the analyser was changed

- act: fix
- round: 14
- release: 0.1.13

One change, in the report and in nothing else, and the analysis does not move.

## The change

The analysis already computes the origins of every finding: the JSON report
of the published build carries them, 137 of them on `moonbit_IDA`. What the
report did not do was say how many there are, so the line the rounds read
said `FINDINGS 44` and nothing about the 137 flows behind it.

`src/dataflowsanitizer/report/report.mbt` now has

```moonbit
pub fn count_origins(findings : Array[Finding]) -> Int32 {
  let mut total = 0
  for finding in findings {
    total = total + finding.taints.length()
  }
  total
}
```

and both report entry points print it next to the number of findings, in the
same tab separated shape:

* `src/driver/scan.mbt` -- the root executable, what `moonx
  riantr/LunaSanitizer` runs;
* `src/dataflowsanitizer/cli/cli.mbt` -- the executable of the package.

```
FINDINGS	44
ORIGINS	137
```

## Why that number

`count_origins` counts **pairs**, one for every finding and every origin the
finding carries. That is the number a round needs, because a round's
difference is made finding by finding: a finding that gains an origin keeps
its place and keeps the number of findings, and the pair count moves by
exactly one.

A count of distinct source sites would answer a different question -- "how
many sources does this report know" -- and it would answer it with a number
that does not change when an existing finding gains another origin of a
source it already had.

## The receipt of the change

The suite of the round is 826 tests on the native target and 727 on the wasm,
and every one of them passes. Two tests are new, both in
`src/dataflowsanitizer/report/report_test.mbt`.

The strongest receipt is not that the suite passes but that it fails when the
number says the wrong thing. The body of `count_origins` was mutated to
return `findings.length()` -- the number the report already had, which is
exactly the confusion this round is about -- and the suite was run:

| | |
| --- | --- |
| tests | 826 |
| passed | 825 |
| failed | **1** |
| the test that failed | `src/dataflowsanitizer/report/report_test.mbt:56` |
| the message | `2 != 4` |

The mutation is caught by one of the two new tests. The other one is the
boundary case -- an empty report carries no origin whether the number counts
pairs or findings -- and it is written for what it holds, not to make a
mutation visible.
