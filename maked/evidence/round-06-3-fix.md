# Round 6 - the analyser was changed

- act: fix
- round: 6
- release: 0.1.5

### The fix

The policy gained the list of the methods that store a value in their
receiver (`mutators`), and a call to one of them hands the taint of its
arguments to the receiver. The list is the one the standard library uses:

`push`, `push_back`, `push_iter`, `append`, `insert`, `set`, `write`,
`write_string`, `write_char`, `write_stringview`, `write_view`,
`write_object`, `write_iter`, `write_bytes`.

A configuration file replaces the list instead of extending it, so the rule
can be turned off:

```json
{ "extend_default": true, "mutators": [] }
```

