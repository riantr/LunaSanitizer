# The flywheel

The thirteen rounds of this project were the same round thirteen times: scan a corpus,
find a defect in the analyser, pin it with a probe, change the analyser, read
every difference the change made on the corpus, write the round down, release
it. The order of those steps was never written down anywhere -- it lived in
the head of whoever was doing the round, and the thing that decided what to do
next was a judgement, not a rule.

This is that round as a machine. The machine is three files and a program that
reads them:

| File | What it says | Format |
| --- | --- | --- |
| `maked/luna-round.json` | the machine: the domains, the positions, the acts, and the table that says what each act does at each position | `maked.model.v1` |
| `maked/luna-round.research.yaml` | what a document means: the words that make a rule fire, and the act the rule drives | `maked.research.v1` |
| `maked/luna-round.corpus.yaml` | where the evidence is | `maked.corpus.v1` |

The program is [MAKED](https://github.com/riantr/MAKED) (`riantr/MAKED`), which
reads those three files and runs the table it was given. The machine became a
file; that is MAKED's own idea, and this project borrows it rather than
writing a state machine of its own.

## The ring

The machine has five domains, and the ring visits them in the order of the
round:

| Letter | Domain | What it stands for | The act |
| --- | --- | --- | --- |
| C | Corpus | the projects that are scanned, and what the scan says about the analyser | `scan` |
| P | Probes | the probes that pin a defect | `probe` |
| A | Analyzer | the analyser itself | `fix` |
| L | Ledger | the record of the rounds | `record` |
| R | Release | what has been published | `ship` |

Each domain has two positions: the state before its act and the state after
it. The table says what each act does at each position, and it says it for
all fifty pairs:

* the act of the domain **moves** the domain from its first position to its
  second one;
* the same act at the second position is **held** -- the act is done, and the
  machine stays where it is;
* every other act is **blocked**, and the reason names both the act and the
  state it would have had to act on: *"the probe is not this turn's act: the
  ring is on the corpus's turn, and the corpus has not been scanned yet"*.

That is the whole discipline of the thirteen rounds, written down: an act is only
legal where the table says it is, and everywhere else it is refused by name.

A **round is one MAKED session**. The session starts at the anchors, the ring
turns five times, and the next round is a new session -- so the machine never
has to be edited to grow, and the timeline of every round is kept.

## The evidence

The corpus is `maked/evidence/`: one document per act, five documents per
round, named so that they are read in the order the ring turns
(`round-09-3-fix.md` is the third act of the ninth round).

A document is evidence, not a narration: it says what was measured, and the
numbers in it are the numbers of a run of the tool. The sixty-five documents
that are in the corpus now were written from the ledger of this project
(`docs/corpus-analysis.md`), so every fact in them is a fact that ledger
already stands behind. The documents are a snapshot: the ledger is the source,
and a round that changes the ledger changes the evidence with it.

The mapping table says what a document *means*, and it is deliberately narrow.
A loose word such as "corpus" would fire on every document of the corpus --
the ledger of every round talks about the corpus -- and a table whose first
rule fires on everything reads every document as a scan. So each rule is
marked by an exact line (`act: scan`) and by a phrase only the documents of
that act carry.

A document that matches no rule drives nothing: the fallback slot is empty,
and MAKED says so rather than reading it as something.

## Running it

MAKED is native-only, so it is built from a checkout of it:

```sh
git clone https://github.com/riantr/MAKED
cd MAKED
moon build --target native cmd/server
```

Then the flywheel, from the root of this repository:

```powershell
.\tools\luna-flywheel.ps1 -Mode status
.\tools\luna-flywheel.ps1 -Mode replay
.\tools\luna-flywheel.ps1 -Mode act -NewRound
.\tools\luna-flywheel.ps1 -Mode act
```

* **status** says where the machine stands, which act it wants next, and how
  many documents the corpus holds.
* **replay** drives the machine over the evidence of the rounds that are
  already done -- one session per round -- and writes the timeline of each
  round under `maked/timeline/`. It changes nothing but the timeline.
* **act -NewRound** opens the next round: a new session, so the machine
  stands at the anchors again.
* **act** does the act the machine wants next. The evidence is the
  permission: when the document of that act is in the corpus, the act is
  done and the machine moves; when it is not, the script does the mechanical
  part of the act and says what the evidence has to say. A judgement --
  which defect a scan exposed, what the change should be, whether a
  difference that appeared is a true flow -- is written by a person.

The three files can also be handed to MAKED directly:

```sh
MAKED_MODEL=maked/luna-round.json \
MAKED_RESEARCH=maked/luna-round.research.yaml \
MAKED_CORPUS=maked/luna-round.corpus.yaml \
  ./server.exe
```

The web panel then shows the machine, and the MCP server (`cmd/mcp`) answers
the same machine as tools: `maked_status`, `maked_options`, `maked_step`.

## What has been measured

* The corpus holds **65** documents, one per act of the thirteen rounds, and all
  of them are read: 65 read, 65 held, nothing capped.
* Every one of the 65 documents maps to the act it was written for: **0**
  mismatches between the slot the table gives a document and the act in its
  name.
* All **13** rounds are driven by the machine: five steps each, the ring
  turning C to P to A to L to R, the group state going from Scattered to
  Settled as the round goes on, and one session per round in the timeline.

## What this does not do

* **MAKED runs no commands.** It is a state machine with a database and a
  panel; the scans, the tests and the gate are run by the script or by a
  person. The table decides *what* is to be done; it does not do it.
* **The judgement acts are written by hand.** Which defect a scan exposed,
  what the change should be, and whether a difference that appeared is a true
  flow or a false positive are judgements. The flywheel makes them a step
  with a name and a place in the round, not a step a table can make.
* **The release is not automated.** Committing, tagging, pushing to two
  remotes and publishing a release is not a thing a script should do on its
  own; the `ship` act says what has to happen and stops there.
* **MAKED 0.1.9 does not build with the toolchain of 2026-11-26.** It pins
  `moonbit-community/sqlite3@0.2.4`, and that version of the package builds
  a `lexbuf.StringScanner` as a value, which the current compiler refuses:
  *"Cannot create values of the read-only type"*. Building MAKED with
  `moonbit-community/sqlite3@0.2.5` -- a patch release of the same package --
  builds and runs; that is what the run above was made with. The fix belongs
  to MAKED, not to this repository: nothing here depends on the version of the
  package MAKED happens to pin.
