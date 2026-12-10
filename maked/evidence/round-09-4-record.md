# Round 9 - every difference was read

- act: record
- round: 9
- release: 0.1.8

### What the fix was worth on the corpus

The measurement was taken on the frozen snapshot of the corpus, with two builds
that differ in the fix and in nothing else.

| | before | after |
| --- | --- | --- |
| files scanned | 1123 | 1123 |
| files read in full | 1117 | 1117 |
| findings | 576 | **597** |

**41** findings are gone, **62** are new, and **10** findings are the same
finding with more origins than they had. Every one of the 41 findings that are
gone was read one by one, and every one of them was a false positive:

* **10** of them are the findings of `moonbit_WindowsSandbox`. The plan of the
  sandbox is a record that is built field by field, and its environment is
  cleaned by `sanitize_env` before it is used. The analyser read the whole
  record as tainted because of the environment and reported the workspace and
  the program of the sandbox with it.
* **26** of them are the findings of `moonbit_WireShark`. Their taint was the
  receiver of a method call, and the receiver of a method call was the first
  *argument* of that call -- the taint of the command line reached the
  receiver of `render_status` and of `render_packet_list`, and the fields of
  that receiver were read as the record reads. The command line does not reach
  the status of a capture.
* **1** of them is the finding of `moonbit_TCPDump`: the reason why a capture
  stopped is printed on the standard error channel, and every assignment of
  that field in the file is a fixed text.
* **4** of them are the findings of `moonbit_VisualExpert`. Their taint was the
  command line as well, and the command line does not reach the symbol that is
  printed. The file that the symbol comes from does reach it, and the
  analyser does not model that flow in either build: the report of that
  project carries no `file` label at all.

Every one of the 62 findings that are new is a flow that happens. The ones
that are worth naming:

* `moonbit_QiAnXin` reports the query of its event store with the host id of
  the command line in it. The rule `query` is a rule for a database and it
  matches every method of that name, an in-memory store included.
* `moonbit_CheatEngine` and `moonbit_IDA` report the rendering of the records
  that the command line and the analysed file filled.
* `moonbit_WireShark` reports the filter expression of the command line that
  reaches the evaluator of the filter and the rendering of the expression.
* `moonbit_PlatformIO` reports the path of the Python interpreter of the
  environment that reaches `@process.run`.

The ten findings that changed are the same findings with more origins: the
file that is read twice reaches the same sink through two paths now, and the
two origins are both in the report.

One scan of the frozen corpus takes **407 s** against **231 s** before the
change. The two builds were measured one after the other on the same machine,
project by project, so the difference is the change and not the load of the
machine: the round resolves the fields of a record at every call and names the
field that a method returns, and the corpus pays for the two. The one project
the round made pathological -- `moonbit_Tracee`, whose summary grew without end
-- went from more than 230 s to 1.7 s.

