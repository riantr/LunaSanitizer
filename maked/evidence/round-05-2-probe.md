# Round 5 - a probe was written

- act: probe
- round: 5
- release: 0.1.4

### The evidence

Eleven probes were written, each of them a small project, and each of them
with a control that differs from it only in the construct that is under
test. The controls pass — each of them produces one finding — so a probe
that produces none is a blind spot of the analyser and not a broken probe.

| Probe | Before | After |
| --- | --- | --- |
| the value of a `break` leaves the loop | 0 | 1 |
| a sink inside the argument of a `break` | 0 | 1 |
| a sink inside the `else` block of a `guard` | 0 | 1 |
| the value of the `else` block of a `guard` is a return value | 0 | 1 |
| a handler binds the value that was raised | 0 | 1 |
| the result of a branch of a `catch` | 0 | 1 |
| a sink inside a `noraise` clause | 0 | 1 |
| the result of a `noraise` clause | 0 | 1 |
| a sink inside an index expression | 1 | 2 |
| the arms of a `lexmatch` | 0 | 1 |
| the control: the same flow without the construct | 1 | 1 |

