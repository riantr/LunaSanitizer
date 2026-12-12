# Round 11 - the release was published

- act: ship
- round: 11
- release: 0.1.10
- tag: v0.1.10

The gate was green before the release was made: the formatter, the interface,
the check of both targets, the test suite on both targets and the build of both
targets.

The version was committed, tagged `v0.1.10` and pushed to both remotes; the tag
on the registry is what triggers the publish, and the published artefact was
checked against the local build before the release was declared done.

The published artefact was then run over the whole corpus and not over a few
projects of it: it reads the 70 projects and finds 617 findings in 34 of them,
36 projects clean, 86 critical, 130 high, 165 medium and 236 low, over 1142
files -- the numbers of the live corpus, read off the artefact the release
made.
