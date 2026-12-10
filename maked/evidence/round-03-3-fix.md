# Round 3 - the analyser was changed

- act: fix
- round: 3
- release: 0.1.2

The change this round made, as it stands in the table of
rounds:

> The sink rules named `process.run`, `fs.remove`, `fs.mkdir`, `fs.rename`, `fs.chmod`, `fs.symlink`, `fs.create`, `read_text`, `write_text` — several of them under names no package uses — and the source rule `read_to_string` never existed at all. **Command execution and most path operations were invisible.** On top of that the analyser dropped the package of a method receiver, so a qualified rule could not match the import syntax that is used today.

