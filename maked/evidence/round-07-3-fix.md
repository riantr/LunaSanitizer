# Round 7 - the analyser was changed

- act: fix
- round: 7
- release: 0.1.6

### The fix

The default policy names the standard error channel on its own:

```json
{ "pattern": "eprintln", "label": "output", "severity": "low" }
```

