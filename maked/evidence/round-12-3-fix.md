# Round 12 - the analyser was changed

- act: fix
- round: 12
- release: 0.1.11

The analyser was changed: the policy of the default rules names the
operations of both generations of the `fs` package.

* The sinks `fs.create_dir`, `fs.remove_dir` and `fs.read_dir` join
  `fs.mkdir`, `fs.rmdir` and `fs.readdir`: a path that reaches the directory
  a project creates, removes or reads is a path flow, whichever generation
  wrote the call.
* The sources `read_file_to_string`, `read_file_to_bytes` and `read_file`
  join `read_text`, `read_binary` and `read_lines`: the content of a file is
  as untrusted as the file it came from, and it is the content that carries
  the taint now, not the path it was read from.

The regression tests of the round are five: two in the policy and three in
the analysis. They fail without the change -- the directory is not reported,
and the content of a file that is read with a fixed path is not reported
either -- and they pass with it. The whole suite is 820 tests, and the five
of them are the only ones that fail when the change is taken back.
