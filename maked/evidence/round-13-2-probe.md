# Round 13 - a probe was written

- act: probe
- round: 13
- release: 0.1.12

The defect was pinned by eleven probes, and every one of them was run
against the published build before the analyser was changed. The value of
the probes that write comes from the command line, so it is untrusted; the
probes that read read the standard input.

| probe | what it calls | the published build | after the change |
| --- | --- | --- | --- |
| `stdout_write` | `@stdio.stdout.write` | 0 findings | 1, the sink is `stdio.stdout.write` |
| `stderr_write` | `@stdio.stderr.write` | 0 findings | 1, the sink is `stdio.stderr.write` |
| `stdout_text` | `@stdio.stdout.text.write_string` | 0 findings | 1, the sink is `stdio.stdout.text.write_string` |
| `stderr_text` | `@stdio.stderr.text.write_string` | 0 findings | 1, the sink is `stdio.stderr.text.write_string` |
| `read_until` | `@stdio.stdin.text.read_until` | 0 findings | 1, the origin is `stdin` |
| `println` | `println` | 1 finding, the origin is `cli` | the same |
| `eprintln` | `eprintln` | 1 finding, the origin is `cli` | the same |
| `read_line` | `@stdio.stdin.text.read_line` | 1 finding, the origin is `stdin` | the same |
| `read_all` | `@stdio.stdin.text.read_all` | 1 finding, the origin is `stdin` | the same |
| `write_file` | `@fs.write_string_to_file` | 1 finding, the origin is `cli` | the same |
| `builder` | `out.write_string` of a `StringBuilder` | 0 findings | 0 findings |

The last six are the controls: the rules that already exist must keep
working, and they do.

The `builder` probe is the one that says where the line is. The name of the
method of the text view of the standard output is `write_string`, and so is
the name of the method of the builder of a string. A rule that named the
name alone would report every builder of a string, so the rule has to name
the path -- and the path of the receiver was lost, which is why the change
of the round keeps it.

The `stdout_text` probe is the one that says the defect in a single line: a
value from the command line that a program writes to its standard output
was not reported at all, because the standard output of the standard
library is not a sink of the policy.

The `read_until` probe says the other half: the data that the standard
input is read into until a delimiter is as untrusted as the input, and the
policy did not know it.
