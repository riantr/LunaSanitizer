# Round 2 - the analyser was changed

- act: fix
- round: 2
- release: 0.1.1

The change this round made, as it stands in the table of
rounds:

> The policy named `get_cli_args`, `get_args` and `getenv` — **functions no package has**. The real API of `moonbitlang/core/env` is `args()` and `get_env_vars()`, so command line and environment taint was missed entirely.

