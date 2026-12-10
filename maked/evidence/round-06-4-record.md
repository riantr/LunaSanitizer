# Round 6 - every difference was read

- act: record
- round: 6
- release: 0.1.5

### What the fix was worth on the corpus

The measurement was taken on a frozen snapshot of the corpus, with two builds
that differ in the fix and in nothing else.

| | before | after |
| --- | --- | --- |
| files scanned | 1123 | 1123 |
| files read in full | 1117 | 1117 |
| findings | 379 | **567** |

**0** findings were lost: every sink call that was reported before is
reported after, with the same severity and the same argument. The 188
findings that are new are in 15 projects, and they are read against their
source:

* 151 of them reach an output or a template (`print*` 56, `render*` 95): a
  value that comes from the command line or from a file reaches a place where
  it is printed or rendered,
* 19 of them reach a command or an interpreter (`eval` 12, `exec` 2,
  `run_command` 4, `process.run` 1),
* 18 of them reach a path (`write_text` 7, `read_text` 3, `read_file*` 3,
  `write_*file*` 2, `fs.rename` 2, `read_binary` 1): a path that comes from
  the command line reaches `@fs.read_text`, `@fs.read_binary`,
  `@fs.read_file*` and `@fs.write_text` (`moonbit_IDA` reads and writes the
  file that a script names), the arguments of a program that is run come from
  the command line (`moonbit_PlatformIO` runs a device command with them),
  and the target of a `taskkill` comes from the file that an alert was read
  from (`moonbit_EDR`).

Two of the new findings are the ones the rules match by name and not by
what they do: `@filter.eval` in `moonbit_TCPDump` interprets a fixed
expression language and not code, and the `exec` in `moonbit_EDR` is a
callback. Both are the known limitation of the name based rules, and both
carry the label and the origin of the taint, so a reader can rule them out.

