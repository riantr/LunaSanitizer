# Round 12 - the round was written down

- act: record
- round: 12
- release: 0.1.11

The round was written down: both corpora were scanned again -- the second one
and the first one -- the difference was computed, and every difference was
read one by one: what is gone and what appeared.

| corpus | findings before | findings after | new | gone | with more of the truth in it |
| --- | --- | --- | --- | --- | --- |
| the second corpus (40 projects, 1465 files) | 663 | 701 | 38 | 0 | 222 |
| the first corpus (70 projects, 1142 files) | 617 | 631 | 14 | 0 | 42 |

Not one finding of either corpus is gone: the rules of the older generation
of the `fs` package are still there, and the rules of the round only add
what they did not say.

## The second corpus

What appeared: 25 findings that name a directory operation of the current generation (`fs.create_dir` 6, `fs.read_dir` 18, `fs.remove_dir` 1), and 13 findings that appeared because the content of a file is a source now (`render*` 8, `print*` 3, `write_*file*` 2).

The projects that report more:

| project | before | after | new | gone | with more of the truth in it |
| --- | --- | --- | --- | --- | --- |
| `moonbit_AFL` | 61 | 65 | 4 | 0 | 34 |
| `moonbit_AmazonCodeGuru` | 12 | 13 | 1 | 0 | 5 |
| `moonbit_Checkov` | 6 | 7 | 1 | 0 | 0 |
| `moonbit_Codacy` | 7 | 8 | 1 | 0 | 0 |
| `moonbit_CodeClimate` | 10 | 11 | 1 | 0 | 4 |
| `moonbit_CodeScene` | 17 | 18 | 1 | 0 | 1 |
| `moonbit_CppDepend` | 22 | 32 | 10 | 0 | 8 |
| `moonbit_DataFlowSanitizer` | 8 | 9 | 1 | 0 | 1 |
| `moonbit_DeepSource` | 12 | 14 | 2 | 0 | 6 |
| `moonbit_DependencyWalker` | 24 | 24 | 0 | 0 | 14 |
| `moonbit_Firejail` | 3 | 3 | 0 | 0 | 1 |
| `moonbit_KSPP` | 11 | 11 | 0 | 0 | 5 |
| `moonbit_Merico` | 10 | 11 | 1 | 0 | 7 |
| `moonbit_PlatformIO` | 36 | 41 | 5 | 0 | 5 |
| `moonbit_PumaScan` | 14 | 16 | 2 | 0 | 2 |
| `moonbit_Qodana` | 16 | 17 | 1 | 0 | 0 |
| `moonbit_RealtimeSanitizer` | 0 | 1 | 1 | 0 | 0 |
| `moonbit_Sangfor` | 116 | 120 | 4 | 0 | 94 |
| `moonbit_Snyk` | 15 | 16 | 1 | 0 | 0 |
| `moonbit_Softagram` | 27 | 28 | 1 | 0 | 0 |
| `moonbit_Sourcetrail` | 48 | 48 | 0 | 0 | 35 |

## The first corpus

What appeared: 14 findings that appeared because the content of a file is a source now (`print*` 12, `write_*file*` 2).

The projects that report more:

| project | before | after | new | gone | with more of the truth in it |
| --- | --- | --- | --- | --- | --- |
| `moonbit_CFFExplorer` | 43 | 43 | 0 | 0 | 31 |
| `moonbit_Ghidra` | 0 | 6 | 6 | 0 | 0 |
| `moonbit_KuiwanCodeSecurity` | 29 | 37 | 8 | 0 | 9 |
| `moonbit_checksec` | 5 | 5 | 0 | 0 | 2 |

The first corpus is not written against the current generation of the `fs`
package -- it calls none of `create_dir`, `remove_dir`, `read_dir` and
`read_file_to_string` -- but five of its projects read a file all the same,
and the content of what they read was not a source there either. The rules
of the round reach them as well.

The two builds are the build of the tag `v0.1.10` and the build of the round,
both native release builds of this repository, measured one after the other on
every project so that the drift of the machine is inside every pair and
cancels out. The counts do not depend on the build: over the 24 projects that
were measured with all three of them -- the published wasm, the debug build
and the release build of the tag -- the number of findings is the same.
