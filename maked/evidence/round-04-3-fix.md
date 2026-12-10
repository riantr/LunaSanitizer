# Round 4 - the analyser was changed

- act: fix
- round: 4
- release: 0.1.3

The change this round made, as it stands in the table of
rounds:

> The HTTP response was not a source at all, and the analyser never evaluated the body of a closure — so **every flow that crossed a closure was invisible**.

