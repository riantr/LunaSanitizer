# Round 11 - the analyser was changed

- act: fix
- round: 11
- release: 0.1.10

The summary of a function was *replaced* by the summary that the next round of
the fixpoint computed. A project that keeps one file per build target has two
definitions of the same name in one package -- `moonbit_DependencyWalker` keeps
`read_text_file` in `fs_native.mbt` and in `fs_other.mbt` -- and the key of a
function is its package and its name, so the two definitions shared one
summary and replaced each other, round after round.

What the analyser knows about a function only grows: a flow that was seen in
one round is a flow that happened, and the round that follows does not make it
untrue. So the summary that a round computes is now **merged** into the
summary the analyser already has -- the marks, the parameters, the fields and
the projections of both are kept -- the way the seeds of the parameters are
merged already.

The summary of a name is then the summary of every definition of that name,
and that is the right answer: a call that names the function may mean either
definition, because only one of them is compiled for the target that is
built.

The regression test of the round is two definitions of one name in one package,
written in either order, and the taint of both of them must be in the report.
It fails without the change -- the taint of the definition that reads the file
is gone -- and it passes with it.
