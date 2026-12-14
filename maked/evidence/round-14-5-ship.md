# Round 14 - the release was published

- act: ship
- round: 14
- release: 0.1.13
- tag: v0.1.13

The release was published. The gate was green, the version was committed, the
tag was made and pushed to both remotes, the build on the registry says the
same thing as the local one, and the release is out.

| run | ref | conclusion | |
| --- | --- | --- | --- |
| `publish` | `v0.1.13` | success | https://github.com/riantr/LunaSanitizer/actions/runs/49192371201 |
| `gate` | `v0.1.13` | success | https://github.com/riantr/LunaSanitizer/actions/runs/49192371367 |
| `gate` | `master` | success | https://github.com/riantr/LunaSanitizer/actions/runs/49192300210 |

The tag `v0.1.13` is the annotated tag
`b6528f4f581dd86b275f2782651ac8fa07c41936`, and it peels to the commit
`11e9cd98a0b8b370b2af961f12cffed12f549083`. The version of `moon.mod` says
0.1.13, the gate of the repository is the eight steps the CI runs, and the
registry holds the module under the same version.

## The gate

| step | exit | seconds | warnings |
| --- | --- | --- | --- |
| `moon info` | 0 | 0.6 | - |
| `moon fmt --check` | 0 | 0.2 | - |
| `moon check --target all` | 0 | 1.6 | 144 |
| `moon check --target native` | 0 | 0.6 | 141 |
| `moon test --target wasm` | 0 | 3.3 | - |
| `moon test --target native` | 0 | 10.5 | - |
| `moon build --target wasm` | 0 | 2.1 | - |
| `moon build --target native` | 0 | 6.9 | - |

The suite is 727 tests on the wasm and 826 on the native, and every one of
them passes. The warnings of the two checks are the
ones the baseline of the repository already has.

## The artefact on the registry

`moonx riantr/LunaSanitizer@0.1.13` runs the wasm the registry holds, and
the local build of this repository is a wasm of the same target, run by
`moonrun`. The two are compared over the projects the round touched and over
the ones it did not, so that the build that says more is not the only one that
is checked.

| project | the published artefact | the local build | the same | `ORIGINS` published / local | the two runs |
| --- | --- | --- | --- | --- | --- |
| `moonbit_Merico` | 13 | 13 | True | 37 / 37 | 7.6 s / 1.1 s |
| `moonbit_YAG-Suite` | 48 | 48 | True | 112 / 112 | 1.8 s / 1.8 s |
| `moonbit_PumaScan` | 18 | 18 | True | 21 / 21 | 450.5 s / 430.6 s |
| `moonbit_AFL` | 65 | 65 | True | 208 / 208 | 3.0 s / 2.9 s |
| `moonbit_Sangfor` | 120 | 120 | True | 273 / 273 | 3.4 s / 3.4 s |
| `moonbit_Ghidra` | 6 | 6 | True | 6 / 6 | 1.2 s / 1.2 s |
| `moonbit_ACG` | 0 | 0 | True | 0 / 0 | 0.3 s / 0.3 s |

The published artefact and the local build say the same thing: yes.

The projects hold 270 findings in the published artefact and 270 in the local
build, and every finding of one is a finding of the other: the same place, the same severity, the same sink, the same argument and
the same origins. The `ORIGINS` line is on both sides and says the same
number -- it is the line this round added, and the artefact on the registry
carries it as well.

The release is `LunaSanitizer 0.1.13` and it is the latest one.

Round 14 is published as 0.1.13.
