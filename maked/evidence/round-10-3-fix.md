# Round 10 - the analyser was changed

- act: fix
- round: 10
- release: 0.1.9

The ninth round made the text of an interpolation an expression that is parsed
with the official parser, and the parser was called once for every evaluation of
that interpolation. A function body is evaluated once per round while the
summary of the function is computed -- up to sixteen rounds -- and once per
round again while the seeds of its parameters are computed, and once more when
the findings are collected: the text of one place was parsed up to 33 times for
the same place, and the parse of a place is a whole parse of a whole file.

The expression of a place is now parsed once and kept. The key of the cache is
the place -- the file, the line, the column and the text -- because the
expression of a place carries the positions of that place: a sink inside an
interpolation is reported at the line of that interpolation, and a cache that
kept the expression of the text alone would report the line of another
interpolation that holds the same text.

The regression test of the round is that: the same text of an interpolation at
two places of a file, and the sink of each of them is reported at its own
line.

The change is worth 45.5% of the time of a scan of the corpus, and it does not
change one finding.
