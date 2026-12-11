# Round 10 - the release was published

- act: ship
- round: 10
- release: 0.1.9
- tag: v0.1.9

The gate was green before the release was made: the formatter, the interface,
the check of both targets, the test suite on both targets and the build of both
targets.

The version was committed, tagged `v0.1.9` and pushed to both remotes; the tag
on the registry is what triggers the publish, and the published artefact was
checked against the local build before the release was declared done.

The push of the tag to github went through the API of GitHub and not through
git: the machine could not reach github.com on port 22 nor on port 443, while
api.github.com answered, so the commit and the tag were written as the objects
they are -- the commit the API made carries the same SHA as the commit that was
made here, and the tag object carries the same SHA as the tag of here -- and
the ref was moved only after that was checked. The gitee remote was pushed with
git, and the two remotes hold the same commit and the same tag.

The published artefact was run against the local build on four projects of the
corpus -- one with 20 findings, one with 25, one with 5 and one clean -- and
every finding of every one of them is the same finding, at the same place, with
the same origins.
