# Round 13 - every difference was read

- act: record
- round: 13
- release: 0.1.12

Both corpora were scanned again, with the build of the tag `v0.1.11` and
with the build of the round, measured one after the other on every project,
so that the drift of the machine is inside every pair and cancels out.
Every difference was read, one by one.

| corpus | findings before | findings after | new | gone |
| --- | --- | --- | --- | --- |
| the second corpus (40 projects, 1465 files) | 701 | 706 | 5 | 0 |
| the first corpus (70 projects, 1142 files) | 631 | 631 | 0 | 0 |

Not one finding of either corpus is gone. The rules of the round only add
what the rules before them did not say, and the change of the analyser only
adds candidates to a call -- it removes none.

The five findings that appeared in the second corpus are all of one kind: a
value that a program prints.

| finding | the sink | the origin of the taint |
| --- | --- | --- |
| `moonbit_Merico\cli\main\main.mbt:323` | `stdio.stdout.write` | `file`: the files that the scan read |
| `moonbit_Merico\cli\main\main.mbt:332` | `stdio.stderr.write` | `file`: the configuration file |
| `moonbit_PumaScan\.tmp\parser\cmd\moonfmt\main.mbt:17` | `stdio.stderr.write` | `cli`: the file name of the command line |
| `moonbit_PumaScan\.tmp\parser\cmd\moonfmt\main.mbt:26` | `stdio.stdout.write` | `file`: the file that was formatted |
| `moonbit_YAG-Suite\cmd\main\main.mbt:286` | `stdio.stdout.text.write_string` | `stdin`: the rule that was read |

Every one of them is a true positive: the value that is printed is the
report of a scan, the message of an error, the text that was formatted, or
the program that was generated -- and the origin of the taint is the file
or the command line that the scan already reported at the place it read it.

The first corpus does not change, and the reason is worth writing down.
The `read_until` of the first corpus is in
`moonbit_IDA\cmd\main\main.mbt:131` and in
`moonbit_WireShark\src\cmd\main\main.mbt:254`, and the line that is read
there reaches the console of the project -- `emit` in `moonbit_IDA` -- and
not a sink of the policy. The rules of the policy name the calls of the
standard library, and the console of a project is the project's own. That
is the limitation that the rules match on the name of a call, and it is
the next thing the census of the names should look at.

The two builds take 1048.1 s and 1120.5 s over the second corpus, and
113.7 s and 120.2 s over the first one. They are the times of two native
release builds and not of the published wasm, and the machine drifts, so
they are a note and not a measurement.
