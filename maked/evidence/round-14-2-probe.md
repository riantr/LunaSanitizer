# Round 14 - a probe was written

- act: probe
- round: 14
- release: 0.1.13

The defect was pinned by three probes. Their expectations were written down
before the analyser was changed, and they were run against the build that is
published now, `riantr/LunaSanitizer@0.1.12`.

The probes are built so that the two numbers the round is about come apart on
purpose:

| probe | what it holds | findings | origins |
| --- | --- | --- | --- |
| `two_origins` | one sink reached by the command line and by a file | 1 | 2 |
| `one_origin` | one sink reached by the command line | 1 | 1 |
| `clean` | no sink at all | 0 | 0 |

## Against the published build

| probe | findings | the `ORIGINS` line | origins in the JSON |
| --- | --- | --- | --- |
| `two_origins` | 1 | absent | 2 |
| `one_origin` | 1 | absent | 1 |
| `clean` | 0 | absent | 0 |

`two_origins` is the defect in one row: the report says `FINDINGS 1` and the
JSON of the same run holds **two** origins, and there is no line in the text
report that would say so. `one_origin` and `clean` are the controls, and they
are wrong in the same way -- no line -- which is the point: the report never
states the number, whether it is two, one or none.

## After the change

| probe | findings | the `ORIGINS` line | origins in the JSON |
| --- | --- | --- | --- |
| `two_origins` | 1 | 2 | 2 |
| `one_origin` | 1 | 1 | 1 |
| `clean` | 0 | 0 | 0 |

The line is there, the number is the number the JSON holds, and the two
controls did not move: `one_origin` still holds one finding and `clean` still
holds none.

## What the probes say

A finding is not its head line alone. It carries the origins that reach its
sink, and the report that a harness greps used to state only the number of
findings. Two runs of two analysers can therefore differ in every origin they
carry and still read the same on the line that the rounds were reading.
