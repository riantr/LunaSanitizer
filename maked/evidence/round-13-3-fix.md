# Round 13 - the analyser was changed

- act: fix
- round: 13
- release: 0.1.12

Two changes, and both of them are needed: the rule of the standard output
cannot be matched without the path of the receiver, and the path of the
receiver is useless without the rule.

## The path of the receiver

The candidates of a method call are the names the call site can be matched
against. They keep the name of the receiver when the receiver is a single
name, and they lost the rest of the path when the receiver is a path of
names: `@stdio.stdout.text` is a field of a value of a package, and the
analyser read it as a receiver with no name at all, so the only candidate
left was the name of the method.

`dot_candidates` now asks the receiver for its path, and the path of a
receiver is the path of the names it is written with:

| the receiver | the path |
| --- | --- |
| `out` | `out` |
| `@fs` | `fs` |
| `@stdio.stdout` | `stdio.stdout` |
| `@stdio.stdout.text` | `stdio.stdout.text` |

The candidates of a call whose receiver is a path are the whole path with
the name of the method, then the path without its first segment, and so on,
and the name of the method alone. The candidates of every other call are
the ones they were: the change adds candidates and removes none, so a rule
that matched a call before matches it still.

## The rules of the standard input and the standard output

The policy of the default rules knows the third reader of the standard
input and the writers of the standard output and of the standard error:

* the source `read_until` joins `read_line` and `read_all`;
* the sinks `stdio.stdout.write` and `stdio.stderr.write` join `print*` and
  `eprintln`, and so do `stdio.stdout.text.write_string` and
  `stdio.stderr.text.write_string`.

The label of the new sinks is `output` and their severity is `Low`, the
same as the builtins: a value that a program prints is a flow of the same
kind as a value that it prints with `println`.

## The tests of the round

Four tests are new: one in the policy and three in the analysis. They were
run against the sources with the change taken back, one part at a time:

| what is taken back | the tests that fail |
| --- | --- |
| the rules of the policy | 3 of the 4: the policy test, the writer of the standard output and the reader until a delimiter |
| the path of the receiver | 1 of the 4: the writer of the standard output |
| nothing | none: 824 tests, 824 passed |

The test that does not fail when the rules are taken back is the control:
the builder of a string is not the standard output, and the rule of the
standard output must not reach it.
