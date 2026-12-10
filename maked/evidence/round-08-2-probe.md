# Round 8 - a probe was written

- act: probe
- round: 8
- release: 0.1.7

### The evidence

Two probes that differ in one thing only -- the field that is read:

| Probe | Before | After |
| --- | --- | --- |
| the clean field of a tainted record reaches the sink | 1 | 0 |
| the tainted field of the same record reaches the sink | 1 | 1 |

The control is the same record read through the field that holds the tainted
value: it is reported before and after, so the change did not stop the
analysis, it stopped the wrong field from carrying the taint.

