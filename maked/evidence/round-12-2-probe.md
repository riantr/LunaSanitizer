# Round 12 - a probe was written

- act: probe
- round: 12
- release: 0.1.11

The defect was pinned by nine probes, and every one of them was run against
the published build before the analyser was changed:

| probe | what it calls | the published build | after the change |
| --- | --- | --- | --- |
| `create_dir` | `@fs.create_dir` | 0 findings | 1 |
| `remove_dir` | `@fs.remove_dir` | 0 findings | 1 |
| `read_dir` | `@fs.read_dir` | 0 findings | 1 |
| `read_fixed` | `@fs.read_file_to_string` with a fixed path | 0 findings | 1, the origin is `file` |
| `read_tainted` | `@fs.read_file_to_string` with a tainted path | 2 findings, the origin is `cli` | 2, the origins are `cli` and `file` |
| `read_file_fixed` | `@fs.read_file` with a fixed path | 0 findings | 1, the origin is `file` |
| `mkdir` | `@fs.mkdir`, the older generation | 1 finding | 1 |
| `write_to_file` | `@fs.write_string_to_file` | 1 finding | 1 |
| `read_text` | `@fs.read_text`, the older generation | 2 findings, the origins are `cli` and `file` | the same |

The last three are the controls: the rules that already exist must keep
working, and they do.

The readers are a source and a sink at the same time, so a reader with a
tainted path is reported twice -- once for the path it reads and once for the
content it returns. That is why they count two findings and not one.

The `read_fixed` probe is the one that says the defect in a single line: a
file that is read with a fixed path and printed was not reported at all,
because the reader was not a source and the path carried no taint.
