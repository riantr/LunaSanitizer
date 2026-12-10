# Round 8 - the analyser was changed

- act: fix
- round: 8
- release: 0.1.7

### The fix

A record that is built field by field keeps the taint of every field under the
name of that field, and a field that is read out of it carries the taint of
that field.

That holds only while the taint of the whole record is the taint of its
fields. A record that comes from a function, or from the caller, carries a
taint that its fields do not explain -- the summary of a function says that
its result is tainted, not which field of it is -- and then the field is read
as the record reads. The same holds for a record that a method writes into,
because the analyser cannot name the field the method writes.

The first version of the fix did not have that second rule, and it lost **21
true findings** of `moonbit_IDA`: the record there is tainted by the caller,
and the field that was read was clean in the function that read it. That is
the rule the fix has now: the taint of the whole record has to be the taint
of its fields before a field is read more precisely than the record.

