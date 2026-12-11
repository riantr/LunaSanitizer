# Round 10 - every difference was read

- act: record
- round: 10
- release: 0.1.9

Both builds were run over the corpus and the difference of the two scans was
computed: The findings are the same: **617** findings on the live corpus and **597** on the frozen snapshot, before and after, in the same places, and the 70 and the 69 scan outputs are the same files, byte for byte.

Every difference was read one by one, and there is none: the change is a cache,
and a cache returns the expression it kept, so the analysis of a place is the
same analysis it was before.

The round also corrects the ninth round. That round measured that its change
made a scan slower -- 407 s against 231 s -- and explained it with the fields
of a record, and the explanation was a guess: the corpus pays for the
re-parsing of the interpolations that the round added, and the tenth round
measured that and put the cache in.

The round is written into the ledger of this project
(`docs/corpus-analysis.md`) as its tenth section, and the version of the
module moves from 0.1.8 to 0.1.9.
