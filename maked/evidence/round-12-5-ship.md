# Round 12 - the release was published

- act: ship
- round: 12
- release: 0.1.11
- tag: v0.1.11

The release was published. The gate was green, the version was committed, the
tag was made and pushed to both remotes, the build on the registry says the
same thing as the local one, and the release is out.

| run | ref | conclusion | |
| --- | --- | --- | --- |
| `publish` | `v0.1.11` | success | https://github.com/riantr/LunaSanitizer/actions/runs/48958154762 |
| `gate` | `v0.1.11` | success | https://github.com/riantr/LunaSanitizer/actions/runs/48958154770 |
| `gate` | `master` | success | https://github.com/riantr/LunaSanitizer/actions/runs/48958125399 |

The tag `v0.1.11` is the annotated tag
`b3cec004da81e402cd8602a0d6613e0f78e29878`, and it peels to the commit
`e5fc9b7fce3a18a3fa5b3cf60bdd7882ff919176`. The version of `moon.mod` says
0.1.11, the gate of the repository is the eight steps the CI runs, and the
registry holds the module under the same version.

The release is `LunaSanitizer 0.1.11` and it is the latest one.

Round 12 is published as 0.1.11.
