# Round 14 - every difference was read

- act: record
- round: 14
- release: 0.1.13

Two native release builds -- the build of the tag `v0.1.12` and the build of
this round -- were measured one after the other on every project of both
corpora, so that the drift of the machine is inside every pair and cancels
out. Every difference was read one by one.

The comparison is the one the round is about: a finding is its place, its
sink, its severity, its argument, its function **and the origins it carries**.
Both sides were read from the JSON report of the same run, so no text was
parsed to find the difference.

| corpus | projects | findings before | findings after | origins before | origins after | findings of v0.1.12 | origins of v0.1.12 |
| --- | --- | --- | --- | --- | --- | --- | --- |
| the second corpus | 40 | 706 | 706 | 1420 | 1420 | 706 | 1420 |
| the first corpus | 70 | 631 | 631 | 1184 | 1184 | 631 | 1184 |

The number of projects whose findings moved: **0** of 110.
The number of projects whose report could not be read: 0.

## What the difference is

Not one finding of either corpus moved, and that is what the round expected:
the change is in the report and it does not touch the analysis. The same
holds for the origins: the build of the round holds the origins the published
build holds, project by project and origin by origin, on both corpora -- the
last two columns of the table are the published analyser and they are the two
columns before them.

What moved is the report: the build of the round prints `ORIGINS` on every
project of both corpora, and the published build prints it on none.

## Why this instrument and not the count

The thirteenth round measured its difference as the number of findings per
project, and on the first corpus it read `631 -> 631` and wrote that the
corpus does not change. The same pair of builds, read as findings with their
origins, holds **88** origins of difference on that corpus with **0** findings
of difference: three projects in which the origin of the standard input joined
findings that already existed.

A count cannot see that, and every round before this one measured by the
count. This round's own change is the one that cannot be seen by the count
either -- it moves no finding and no origin -- which is why the receipt of
the change is the new line and the probes, not a difference of findings.

## The time

The two runs take 94.2 s over the first corpus and 934.4 s
over the second one, for both builds of a corpus. They are the wall clock of a
machine that runs other work as well, so they are a note and not a
measurement: what the record says is the findings and the origins.
