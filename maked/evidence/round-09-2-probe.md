# Round 9 - a probe was written

- act: probe
- round: 9
- release: 0.1.8

### The evidence

Every defect of the round has a probe that says what the number was before the
change and what it is after it, and every probe has a control that says that
the analysis did not stop working. The numbers of the *before* column were
measured with the build of the tag `v0.1.7`, so that the column is a
measurement and not a recollection.

| Probe | Before | After |
| --- | --- | --- |
| the field of a record that a constructor built, read in an interpolation | 1 | 0 |
| the label of an enum value that a record holds | 1 | 0 |
| the tainted field of a record reaches the sink (control) | 1 | 1 |
| the whole record reaches the sink (control) | 1 | 1 |
| the argument of a method, in an interpolation | 0 | 1 |
| the argument of a plain function, in an interpolation | 0 | 1 |
| the argument of a method of a trait, in an interpolation | 0 | 1 |
| the argument of a top level method, in an interpolation | 0 | 1 |
| the argument of a plain function, bound and printed (control) | 1 | 1 |
| the argument of a plain function, printed directly (control) | 1 | 1 |
| the first argument of a plain function (control) | 1 | 1 |
| the argument of a top level method, bound and printed (control) | 1 | 1 |
| the argument of a method of a trait, bound and printed (control) | 1 | 1 |
| the field of the receiver of a top level method | 1 | 0 |
| the field of the receiver of a method of a trait | 1 | 0 |
| the receiver of a method that carries the taint (control) | 1 | 1 |
| the argument of a method of a trait that returns its argument | 0 | 1 |
| the argument of a top level method that returns its argument | 0 | 1 |
| the field of a record that a constructor built | 1 | 0 |
| the method of a record that a constructor built | 1 | 0 |
| the field of a record that a constructor built, under another name | 1 | 0 |
| the call in an interpolation | 0 | 1 |
| the source in an interpolation | 0 | 1 |
| two interpolations (control) | 1 | 1 |
| the qualified call of a method (control) | 1 | 1 |
| the call of a method (control) | 1 | 1 |
| two functions of one package with the same name keep their own summary | 0 | 1 |
| a function with the same name as another one keeps its own summary | 0 | 0 |
| the argument of a method of a trait reaches the value it returns | 0 | 1 |
| the taint of the receiver reaches the body of the method | 0 | 1 |
| the taint of an ambiguous call reaches every function of the name | 2 | 1 |

The last probe is the one that shows the last defect of the round: before the
change the probe reported **two** findings -- the sink of the second function
of the group, and the value of the first one read as the record reads -- and
after it reports the one finding that is left.

The probes of the first rounds of this project were **wrong** in a way that
had to be found out first: five of them wrote a method of a trait as
`impl S { fn get(self : S) }` or `impl S with { fn get(self : S) }`, and
neither of those is valid MoonBit -- a trait method is written
`impl Trait for S with get(self : S)`. The probes measured a parse error and
not the analysis, and their numbers were the numbers of a file that could not
be read. They were rewritten with the syntax of the language, and the numbers
of the rewritten probes are the ones in the table. Every probe of this round
reports **0** parse errors, so the number of a probe is a number of the
analysis and not a number of a file that could not be read.

