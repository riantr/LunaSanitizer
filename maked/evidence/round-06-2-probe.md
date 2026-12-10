# Round 6 - a probe was written

- act: probe
- round: 6
- release: 0.1.5

### The evidence

Five probes, each with a control that differs from it only in the construct
that is under test. The controls pass — each of them produces one finding —
so a probe that produces none is a blind spot of the analyser and not a
broken probe.

| Probe | Before | After |
| --- | --- | --- |
| a value written into a string builder reaches the sink | 0 | 1 |
| a value pushed into an array reaches the sink | 0 | 1 |
| the body of an HTTP response written into a file | 0 | 1 |
| the control: the same value without the container | 1 | 1 |
| the control: the same value in an array literal | 1 | 1 |

