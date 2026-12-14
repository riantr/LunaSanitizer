# Round 14 - the corpus was scanned

- act: scan
- round: 14
- release: 0.1.13

Both corpora were scanned with the analyser that is published now,
`riantr/LunaSanitizer@0.1.12`: the corpus of the round
(`D:\src\qoder\Projects`, forty projects) and the corpus of the earlier
rounds (`D:\src\WorkBuddy`, seventy projects).

## The second corpus

| | |
| --- | --- |
| projects | 40 |
| files | 1465 |
| parsed | 1459 |
| parse errors | 34 |
| findings | **706** in 30 projects; 10 projects are clean |
| severity | 45 critical, 203 high, 159 medium, 299 low |
| labels | 643 `cli`, 493 `file`, 226 `env`, 58 `stdin` |
| sinks | print* 254, render* 159, write_*file* 76, read_file* 75, eprintln 40, fs.read_dir 18, eval 16, exec 12, process.run 12, write_text 10 |

## The first corpus

| | |
| --- | --- |
| projects | 70 |
| files | 1142 |
| parsed | 1136 |
| parse errors | 16 |
| findings | **631** in 35 projects; 35 projects are clean |
| severity | 86 critical, 132 high, 165 medium, 248 low |
| labels | 566 `cli`, 312 `file`, 181 `env`, 107 `stdin`, 18 `http` |
| sinks | print* 240, render* 165, eval 58, write_text 43, read_text 29, fs.mkdir 14, read_file* 14, process.run 11, eprintln 8, write_*file* 8 |

## The two numbers of the thirteenth round are reproduced

The thirteenth round measured the second corpus at **706** findings and the
first one at **631**, with the build of that round. The published `v0.1.12`
-- which is that build -- says the same thing on both trees: **706**
findings in 1465 files and **631** findings in
1142 files, with the labels in the same counts.

The sinks of the round before are in the report of the second corpus as
well: `stdio.stdout.write` 2 times, `stdio.stderr.write`
2 times and `stdio.stdout.text.write_string` 1
time.

## The question this round asks of the report

A round measures its difference as the number of findings per project. But a
finding is not its head line alone: it carries the origins that reach its
sink. A version that adds a source can leave the number of findings exactly
where it was -- every finding that the new source reaches may already exist,
reached by another origin -- while the flows behind those findings have
moved.

The two published analysers, measured on the same trees:

| corpus | findings v0.1.11 | findings v0.1.12 | origins v0.1.11 | origins v0.1.12 |
| --- | --- | --- | --- | --- |
| the first corpus | 631 | 631 | 1096 | 1184 |
| the second corpus | 701 | 706 | 1406 | 1420 |

The first corpus moves by **0** findings and by **88**
origins. The second one moves by **5** findings and by
**14** origins.

The first corpus is the sharp case: nothing but the number of origins moved.
Every other label of it is the same on both sides -- `cli` 566, `file`
312, `env` 181, `http` 18 -- and the only label that moved is
`stdin`, from 19 to 107. Every severity is the same as
well: 86 critical, 132 high, 165 medium, 248 low.

The projects behind the 88 origins of the first corpus:

| project | findings v0.1.11 | findings v0.1.12 | origins v0.1.11 | origins v0.1.12 | stdin origins v0.1.11 | stdin origins v0.1.12 |
| --- | --- | --- | --- | --- | --- | --- |
| `moonbit_IDA` | 44 | 44 | 96 | 137 | 0 | 41 |
| `moonbit_WireShark` | 37 | 37 | 39 | 73 | 0 | 34 |
| `moonbit_ProcMon` | 14 | 14 | 25 | 38 | 4 | 17 |
| `moonbit_BurpSuiteProfessional` | 29 | 29 | 47 | 47 | 2 | 2 |
| `moonbit_Merico` | 11 | 13 | 29 | 37 | 0 | 0 |
| `moonbit_PumaScan` | 16 | 18 | 18 | 21 | 0 | 0 |
| `moonbit_YAG-Suite` | 47 | 48 | 109 | 112 | 53 | 54 |

## What the record of the thirteenth round said

The record of that round says the first corpus does not change, and gives a
reason: *"the line that is read there reaches the console of the project --
`emit` in `moonbit_IDA` -- and not a sink of the policy"*.

The corpus says something else. `emit` in `moonbit_IDA` is

```moonbit
fn emit(lines : Array[String]) -> Unit {
  for l in lines {
    println(l)
  }
}
```

and `println` is a sink of the policy: the finding
`cmd/main/main.mbt:20:5` -- the `println` inside `emit` -- is in **both**
reports, and the origin of the standard input joins it. It is not one site
that receives what `read_until` reads: it is 41 findings in
`moonbit_IDA` that carry the origin now, 34 in `moonbit_WireShark` and
13 in `moonbit_ProcMon`, among them the `eval` sink of
`moonbit_WireShark` (critical) and its `write_binary` sink (path).

What is true is narrower than what was written: the value reaches sinks that
were **already reached by another origin**, so the number of findings does
not move. "The flow stops at a project-own function" is not what happened.

## The census saw four sites and the document named three

The first corpus reads the standard input in four places:

| place | the call | what it reads |
| --- | --- | --- |
| `moonbit_BurpSuiteProfessional\cmd\burp\main.mbt:141` | `read_line` | the standard input |
| `moonbit_IDA\cmd\main\main.mbt:131` | `read_until` | the standard input |
| `moonbit_ProcMon\cmd\main\main.mbt:774` | `read_until` | the standard input |
| `moonbit_WireShark\src\cmd\main\main.mbt:254` | `read_until` | the standard input |

The census of the thirteenth round keeps every call name with the number of
times it is called and with **the first place** it was found, so
`stdio.stdin.text.read_until` holds the count 2 and the place
`moonbit_IDA` -- the second of the two, `moonbit_ProcMon`'s
`cmd/main/main.mbt:774`, is not recorded. The document of that round then
read the count as a list of places: *"`stdio.stdin.text.read_until` twice in
`moonbit_IDA\cmd\main\main.mbt:131` and once in
`moonbit_BurpSuiteProfessional\cmd\burp\main.mbt:141`"* -- three sites for
a count of two, and the borrowed one is the site of `read_line`, which is
the name the census gives BurpSuite.

The miss is not in the census, which saw the call. It is in reading a count
as if it were a list of places, and filling the gap with a name that was
near. `moonbit_ProcMon`'s site is behind 13 of the 88 origins of
the corpus.

## The defect of the round

The report states how many findings it has and not how many origins it
carries, so "the number of findings did not move" is read as "the flows did
not move". That is the measurement the thirteenth round made. The round
changes the report: it states the number of origins next to the number of
findings.
