# Round 13 - the corpus was scanned

- act: scan
- round: 13
- release: 0.1.12

The corpus is the one of the twelfth round, unchanged: `D:\src\qoder\Projects`,
40 MoonBit projects, 1465 files, 1459 of them read in full, 6 not, 34 parse
errors in those 6 files. The scan used the analyser that is published now,
`riantr/LunaSanitizer@0.1.11`:

| | |
| --- | --- |
| projects | 40 |
| files | 1465 |
| parsed | 1459 |
| findings | **701** in 30 projects; 10 projects are clean |
| severity | 45 critical, 203 high, 159 medium, 294 low |
| labels | 638 `cli`, 485 `file`, 226 `env`, 57 `stdin` |

The numbers are the numbers of the twelfth round's measurement of the same
tree with the same analyser, read out of the report of that round: 701
findings, and the same counts of every label and every sink. The published
build of the eleventh round reproduces the measurement of the twelfth round
on the corpus as it is today.

## The census of the calls whose receiver is a path of names

The census of the twelfth round counted the call names of the corpus and
found the names that no rule of the policy covers. That census is
exhausted: the rules of the policy cover what the corpus calls. This round
asks a different question of the same corpus.

The syntax of the current toolchain writes a call of the standard library as
`@pkg.name(...)`, and a call of a *value* of a package as
`@pkg.name.member(...)`. The receiver of such a call is a path of names and
not a single name. The census counts them: 11624 calls in 1488 distinct
paths, and twenty-nine of them have more than one segment in the path of
the receiver. Seven of those twenty-nine are calls of the `stdio` package:

| call | how many | where |
| --- | --- | --- |
| `stdio.stdout.write` | 3 | `moonbit_Merico\cli\main\main.mbt:323` |
| `stdio.stderr.write` | 4 | `moonbit_Merico\cli\main\main.mbt:332` |
| `stdio.stdout.text.write_string` | 1 | `moonbit_YAG-Suite\cmd\main\main.mbt:286` |
| `stdio.stderr.text.write_string` | 1 | `moonbit_YAG-Suite\cmd\main\main.mbt:18` |
| `stdio.stdin.text.read_all` | 2 | `moonbit_YAG-Suite\cmd\main\main.mbt:213` |
| `stdio.stdin.text.read_line` | 3 | `moonbit_SnappyTick\cmd\main\main.mbt:117` |
| `stdio.stdin.read_all` | 1 | `moonbit_PumaScan\.tmp\parser\cmd\mq\main.mbt:51` |

The first corpus is written against the same generation of the standard
library and says the same: `stdio.stdout.write` twice in
`moonbit_ProcMon\cmd\main\main.mbt:773`, `stdio.stdin.text.read_until`
twice in `moonbit_IDA\cmd\main\main.mbt:131` and once in
`moonbit_BurpSuiteProfessional\cmd\burp\main.mbt:141`,
`stdio.stdin.read_until` once in `moonbit_WireShark\src\cmd\main\main.mbt:254`.

## What the census says

The standard library reads the standard input and writes to the standard
output, and the policy of the default rules knows only part of it:

* `read_line` and `read_all` are sources, and `read_until` -- the third
  reader of the standard input, the one that reads until a delimiter -- is
  not;
* `print*` and `eprintln` are the sinks of the output, and they name the
  builtins. The `stdio` package writes to the standard output and to the
  standard error as well, with `write` in one generation of the package and
  with `write_string` on the text view of the channel in the current one,
  and no rule names either of them.

The two generators of the corpus write to the standard output a value that
the scan already knows is tainted, and the scan says nothing about it:

* `moonbit_Merico\cli\main\main.mbt:346` writes the report of a scan to the
  standard output, and the report is rendered at line 368, where the scan
  reports the taint of the file it read;
* `moonbit_YAG-Suite\cmd\main\main.mbt:286` writes the generated program to
  the standard output, and the program is generated from a rule file that the
  scan reads at line 279.

And the rule for the text writers cannot even be written: the candidates of
a method call keep the name of the receiver only when the receiver is a
single name, so the path of `@stdio.stdout.text` is lost and the only
candidate left is the name of the method -- `write_string`, which is also
the name of the method of the builder of a string.
