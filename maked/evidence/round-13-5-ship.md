# Round 13 - the release was published

- act: ship
- round: 13
- release: 0.1.12
- tag: v0.1.12

The release was published. The gate was green, the version was committed, the
tag was made and pushed to both remotes, the build on the registry says the
same thing as the local one, and the release is out.

| run | ref | conclusion | |
| --- | --- | --- | --- |
| `publish` | `v0.1.12` | success | https://github.com/riantr/LunaSanitizer/actions/runs/49067103580 |
| `gate` | `v0.1.12` | success | https://github.com/riantr/LunaSanitizer/actions/runs/49067103641 |
| `gate` | `master` | success | https://github.com/riantr/LunaSanitizer/actions/runs/49067088001 |
| `gate` | `master` | success | https://github.com/riantr/LunaSanitizer/actions/runs/49069306912 |

The tag `v0.1.12` is the annotated tag
`a39eb9dcfa88a480bdf337583a805956b18268f3`, and it peels to the commit
`c83f49ef0859e015f98aa24dccf54b2679331ea6`. The version of `moon.mod` says
0.1.12, the gate of the repository is the eight steps the CI runs, and the
registry holds the module under the same version.

The fourth run is the gate of the commit that carries the evidence of this
round (`5d4c7c583a129caa95e9dc18d6eb780eca73aaa6`), so the release is not the
only thing that is green.

## The gate

| step | exit | warnings |
| --- | --- | --- |
| `moon info` | 0 | 0 |
| `moon fmt --check` | 0 | 0 |
| `moon check --target all` | 0 | 144 |
| `moon check --target native` | 0 | 141 |
| `moon test --target wasm` | 0 | 0 |
| `moon test --target native` | 0 | 0 |
| `moon build --target wasm` | 0 | 0 |
| `moon build --target native` | 0 | 0 |

The suite is 725 tests on the wasm and 824 on the native, and every one of them
passes. The warnings are the ones the baseline of the repository already has.

## The artefact on the registry

`moonx riantr/LunaSanitizer@0.1.12` runs the wasm the registry holds, and the
local build of this repository is a wasm of the same target, run by `moonrun`.
The two are compared over the projects the round touched -- a program that
writes to the standard output and one that writes to the standard error -- and
over two that it did not touch, so that the build that says more is not the only
one that is checked.

| project | the published artefact | the local build | the same | findings at a stdio sink | the two runs (walls) |
| --- | --- | --- | --- | --- | --- |
| `moonbit_Merico` | 13 | 13 | yes | 2 | 1.2 s / 1.2 s |
| `moonbit_YAG-Suite` | 48 | 48 | yes | 1 | 2.1 s / 1.9 s |
| `moonbit_PumaScan` | 18 | 18 | yes | 2 | 462.2 s / 525.8 s |
| `moonbit_AFL` | 65 | 65 | yes | 0 | 3.3 s / 3.1 s |
| `moonbit_Sangfor` | 120 | 120 | yes | 0 | 3.8 s / 3.4 s |
| `moonbit_Ghidra` | 6 | 6 | yes | 0 | 1.4 s / 1.2 s |
| `moonbit_ACG` | 0 | 0 | yes | 0 | 0.3 s / 0.3 s |

The published artefact and the local build say the same thing: yes.

The seven projects hold 270 findings in the published artefact and 270 in the
local build, and every finding of one is a finding of the other: the same place,
the same severity, the same sink, the same argument, and the same origins.

The two projects the round changed most were compared twice: against the native
debug build of this repository as well, and that build says the same thing --
`moonbit_Merico` 13 findings and `moonbit_YAG-Suite` 48, the same ones in the
same places.

The last column is the wall clock of the two runs of a project. The machine runs
other work as well, and its speed drifts, so the column is a note and not a
measurement: what the table says is the findings, and the findings are the same.

The release is `LunaSanitizer 0.1.12` and it is the latest one.

Round 13 is published as 0.1.12.
