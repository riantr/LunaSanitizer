# Round 12 - the corpus was scanned

- act: scan
- round: 12
- release: 0.1.11

The corpus was scanned with the analyser that was published at the time, over
the projects under `D:\src\qoder\Projects` -- a corpus the analyser had never
seen before. The scan found this defect in the analyser itself:

**The rules of the policy named the older generation of the `fs` package.**
The package moved: `moonbitlang/async/fs` and `moonbitlang/core/async/fs` say
`mkdir`, `rmdir` and `readdir`, while `moonbitlang/x/fs` says `create_dir`,
`remove_dir` and `read_dir`; the readers of the older ones are `read_text`
and `read_file`, the readers of the current one are `read_file_to_string`
and `read_file`. The rules named the older generation, so the directory that
a project of this corpus creates, removes or reads was invisible to the
analyser, and the content of a file it read was not a source at all.

The census of the call names of the corpus says where the gap is: 21,631
names, of which the rules of the policy cover 278. `fs.create_dir` (37
places), `fs.remove_dir` (34) and `fs.read_dir` (28) are called 99 times and
no rule of the policy covers them, and `fs.read_file_to_string` (73 places),
`fs.read_file_to_bytes` (32) and `fs.read_file` (26) are not a source.

The corpus of that round: 40 projects, 1465 files, 1459 of them read in full
and 6 the parser could not read, and the scan finds **663** findings in 29
projects; 11 projects are clean. The scan took 524.3 s.
