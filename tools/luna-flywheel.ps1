<#
.SYNOPSIS
  The LunaSanitizer flywheel: the machine that turns the rounds.

.DESCRIPTION
  The machine is written down, not coded. Three files say what it is:

    maked/luna-round.json          the machine (maked.model.v1)
    maked/luna-round.research.yaml what a document means (maked.research.v1)
    maked/luna-round.corpus.yaml   where the evidence is (maked.corpus.v1)

  MAKED (riantr/MAKED) reads those three files and runs the table it was
  given: the ring turns, a position moves, an act that has no edge at the
  position it is taken at is refused by name. This script is the hand on the
  wheel: it asks the machine where it stands, it does the mechanical part of
  the act the machine wants next, and it writes down what happened.

  A round is one MAKED session. The session starts at the anchors, the ring
  turns five times -- the corpus, the probes, the analyser, the ledger, the
  release -- and the next round is a new session, so the machine never has
  to be edited to grow.

.EXAMPLE
  .\tools\luna-flywheel.ps1 -Mode status
  Where the machine stands, what it may do next, and what evidence is pending.

.EXAMPLE
  .\tools\luna-flywheel.ps1 -Mode replay
  Drive the machine over the evidence of the rounds that are already done and
  write the timeline of each of them under maked/timeline/.

.EXAMPLE
  .\tools\luna-flywheel.ps1 -Mode act -Act fix
  Do the mechanical part of the act the machine wants next -- here: run the
  test suite -- write the evidence of it, and step the machine.
#>
[CmdletBinding()]
param(
  # What to do.
  [ValidateSet('status', 'replay', 'act')]
  [string] $Mode = 'status',

  # The act to do, when the mode is 'act'.
  [ValidateSet('scan', 'probe', 'fix', 'record', 'ship')]
  [string] $Act = '',

  # The folder to scan, when the act is 'scan'.
  [string] $Corpus = 'D:\src\WorkBuddy',

  # The server of MAKED to talk to. Empty means: start one and stop it again.
  [string] $MakedUrl = '',

  # The executable of MAKED's server. Empty means: the build in TEMP.
  [string] $MakedExe = '',

  # The port of the server this script starts.
  [int] $Port = 8099,

  # Where the database of the machine is kept.
  [string] $DbPath = '',

  # Keep the server running after the script is done.
  [switch] $KeepServer,

  # Open the next round: a new session, so the machine stands at the anchors
  # again and the timeline of the round is kept.
  [switch] $NewRound
)

$ErrorActionPreference = 'Stop'

$repo = Split-Path -Parent $PSScriptRoot
$machine = Join-Path $repo 'maked\luna-round.json'
$table = Join-Path $repo 'maked\luna-round.research.yaml'
$corpusFile = Join-Path $repo 'maked\luna-round.corpus.yaml'
$timeline = Join-Path $repo 'maked\timeline'

function Say([string] $text) { Write-Host $text }
function Info([string] $text) { Write-Host ("  " + $text) }

# --------------------------------------------------------------- the server

function Find-MakedExe {
  if ($MakedExe -ne '') { return $MakedExe }
  $candidates = @(
    (Join-Path $env:TEMP 'maked_zip\_build\native\debug\build\cmd\server\server.exe'),
    (Join-Path $env:TEMP 'maked_zip\_build\native\release\build\cmd\server\server.exe')
  )
  foreach ($candidate in $candidates) {
    if (Test-Path $candidate) { return $candidate }
  }
  return ''
}

function Start-Maked {
  $exe = Find-MakedExe
  if ($exe -eq '') {
    throw ("MAKED's server was not found. Build it from a checkout of riantr/MAKED" +
      " (moon build --target native cmd/server) and point -MakedExe at it.")
  }
  $db = if ($DbPath -ne '') { $DbPath } else { Join-Path $env:TEMP 'luna_flywheel\maked.db' }
  New-Item -ItemType Directory -Force -Path (Split-Path -Parent $db) | Out-Null
  $env:MAKED_MODEL = 'maked/luna-round.json'
  $env:MAKED_RESEARCH = 'maked/luna-round.research.yaml'
  $env:MAKED_CORPUS = 'maked/luna-round.corpus.yaml'
  $env:MAKED_DB = $db
  $env:MAKED_PORT = "$Port"
  $out = Join-Path $env:TEMP 'luna_flywheel\server.out'
  $err = Join-Path $env:TEMP 'luna_flywheel\server.err'
  $proc = Start-Process -FilePath $exe -WorkingDirectory $repo -PassThru `
    -RedirectStandardOutput $out -RedirectStandardError $err
  # The server answers when it is up; a process that is up but not yet
  # listening is a process that has not started.
  for ($i = 0; $i -lt 40; $i++) {
    Start-Sleep -Milliseconds 250
    try {
      $null = Invoke-RestMethod "http://127.0.0.1:$Port/api/loop/status" -TimeoutSec 2
      return @{ Url = "http://127.0.0.1:$Port"; Process = $proc }
    } catch {
      if ($proc.HasExited) {
        $detail = (Get-Content $err -Raw -ErrorAction SilentlyContinue)
        throw ("MAKED's server stopped before it answered:`n" + $detail)
      }
    }
  }
  throw "MAKED's server did not answer on port $Port."
}

function Stop-Maked($server) {
  if ($KeepServer) {
    Info ("the server is left running at " + $server.Url)
    return
  }
  if ($server.Process -ne $null) {
    Stop-Process -Id $server.Process.Id -Force -ErrorAction SilentlyContinue
  }
}

# ---------------------------------------------------------------- the machine

function Get-Status([string] $url) {
  return Invoke-RestMethod "$url/api/loop/status"
}

function Get-Evidence([string] $url) {
  $docs = Invoke-RestMethod "$url/api/research/documents"
  $byId = @{}
  foreach ($trigger in $docs.triggers) {
    $byId[$trigger.document_id] = $trigger
  }
  return @{ Count = $docs.count; Total = $docs.total; Capped = $docs.capped; Triggers = $byId }
}

function Show-Status([string] $url) {
  $status = Get-Status $url
  $evidence = Get-Evidence $url
  Say "the machine"
  Info ("model:    " + $status.current_domain + " - " + $status.current_title +
    " (" + $status.current_position + ")")
  Info ("ring:     next domain " + $status.next_domain)
  Info ("act now:  " + $status.drive_slot_name + " (" + $status.drive_slot + ")")
  Info ("history:  " + $status.history_length + " steps")
  Say "what may be done from here"
  foreach ($open in $status.open_slots) {
    Info ($open.name + " -> " + (($open.targets | ForEach-Object { $_ -join ' / ' }) -join ' | ') +
      "  [" + $open.outcome_kind + "]")
  }
  if ($status.blocked) { Info "blocked: the table has no edge out of this position" }
  if ($status.undecided) { Info "undecided: the table offers several successors and picks none" }
  Say "the corpus"
  Info ("documents: " + $evidence.Count + " read, " + $evidence.Total + " held" +
    $(if ($evidence.Capped) { " (capped)" } else { "" }))
}

function Show-Round([string] $url, [int] $round, $acts) {
  # A round is a session: the machine starts at the anchors and the ring
  # turns once. The session name carries the round, so the timeline of the
  # rounds is a list of sessions rather than one long walk.
  $session = Invoke-RestMethod "$url/api/sessions" -Method Post `
    -Body (@{ name = "round $round" } | ConvertTo-Json) -ContentType 'application/json'
  $id = $session.session.id
  $walk = @()
  foreach ($act in $acts) {
    $status = Get-Status $url
    $wanted = $status.drive_slot_name
    $have = $act.Trigger.slot_english
    if ($wanted -ne $have) {
      Say ("round ${round}: stopped at " + $act.Name)
      Info ("the machine wants '" + $wanted + "' and the evidence says '" + $have + "'")
      Info ("the two disagree, so the round is not driven further")
      return $null
    }
    $null = Invoke-RestMethod "$url/api/loop/step/$have" -Method Post -Body '{}' `
      -ContentType 'application/json'
    $walk += ($act.Name + "=" + $have)
  }
  $after = Get-Status $url
  Say ("round ${round}: " + ($walk -join ' -> '))
  Info ("the ring stands at " + $after.current_domain + " (" + $after.current_position +
    "), the group is " + $after.group_state + ", " + $after.history_length + " steps")
  New-Item -ItemType Directory -Force -Path $timeline | Out-Null
  $md = Invoke-WebRequest "$url/api/sessions/$id/export?format=markdown" -UseBasicParsing
  $out = Join-Path $timeline ("round-{0:d2}.md" -f $round)
  [System.IO.File]::WriteAllText($out, $md.Content, (New-Object System.Text.UTF8Encoding($false)))
  Info ("the timeline is written to " + $out)
  return $id
}

function Invoke-Replay([string] $url) {
  $docs = Invoke-RestMethod "$url/api/research/documents"
  $rounds = @{}
  foreach ($document in $docs.documents) {
    $name = Split-Path $document.id -Leaf
    if ($name -notmatch '^round-(\d+)-(\d+)-([a-z]+)\.md$') { continue }
    $round = [int] $Matches[1]
    if (-not $rounds.ContainsKey($round)) { $rounds[$round] = @() }
    $rounds[$round] += ,@{
      Name = $name
      Trigger = $docs.triggers | Where-Object { $_.document_id -eq $document.id } | Select-Object -First 1
    }
  }
  $numbers = @($rounds.Keys) | Sort-Object
  Say ("the corpus holds " + $numbers.Count + " rounds")
  $driven = 0
  foreach ($round in $numbers) {
    $acts = @($rounds[$round] | Sort-Object { $_.Name })
    $id = Show-Round $url $round $acts
    if ($id -ne $null) { $driven += 1 }
  }
  Say ("$driven of " + $numbers.Count + " rounds were driven by the machine")
  $blocked = Invoke-RestMethod "$url/api/loop/status"
  if ($blocked.blocked) {
    Info "the machine is blocked where it stands: the table has no edge out of this position"
  }
}

# -------------------------------------------------------------------- the act

function Get-ActiveRound([string] $url) {
  # The round a session stands for is in the name of the session: a round is
  # a session, and the session is named after the round.
  $sessions = Invoke-RestMethod "$url/api/sessions"
  foreach ($session in $sessions.sessions) {
    if ($session.active -and $session.name -match '^round (\d+)$') {
      return [int] $Matches[1]
    }
  }
  return 0
}

function Find-Evidence([string] $url, [int] $round, [string] $act) {
  # The evidence of one act of one round: the document whose name says both.
  if ($round -le 0) { return $null }
  $docs = Invoke-RestMethod "$url/api/research/documents"
  foreach ($document in $docs.documents) {
    $name = Split-Path $document.id -Leaf
    if ($name -match ('^round-' + $round.ToString('00') + '-\d+-' + $act + '\.md$')) {
      return @{ Id = $document.id; Name = $name }
    }
  }
  return $null
}

function Invoke-Act([string] $url) {
  $status = Get-Status $url
  $wanted = $status.drive_slot_name
  if ($Act -ne '' -and $Act -ne $wanted) {
    Say ("the machine wants '" + $wanted + "', not '" + $Act + "'")
    Info "the act is refused by name, the way the table refuses it"
    return
  }

  # The evidence is the permission. When the document of this act is in the
  # corpus, the act is done and the machine may move; when it is not, the act
  # is still to be done and the script does what of it can be done.
  $round = Get-ActiveRound $url
  $evidence = Find-Evidence $url $round $wanted
  if ($evidence -ne $null) {
    Say ("the evidence of the act is there: " + $evidence.Name)
    $null = Invoke-RestMethod "$url/api/loop/step/$wanted" -Method Post -Body '{}' `
      -ContentType 'application/json'
    $after = Get-Status $url
    Info ("the machine moved: " + $after.current_domain + " - " + $after.current_title +
      " (" + $after.current_position + "), " + $after.history_length + " steps")
    return
  }

  Say ("the machine wants '" + $wanted + "' and the evidence of it is not written yet")
  switch ($wanted) {
    'scan' {
      Info ("corpus: " + $Corpus)
      Info "the scan is a run of the published tool over the corpus; the"
      Info "difference against the last published scan is the round's input."
      Info "write it as maked/evidence/round-<NN>-1-scan.md and run this again."
    }
    'probe' {
      Info "a probe pins a defect: the expectations are fixed before the change,"
      Info "and it is run against the published build to show the defect is real."
      Info "this one needs a judgement, so it is written by hand."
    }
    'fix' {
      Push-Location $repo
      try {
        $out = & moon test --target native 2>&1 | Out-String
        $tail = ($out -split "`n" | Where-Object { $_.Trim() -ne '' } | Select-Object -Last 2) -join ' / '
        Info ("moon test --target native: " + $tail.Trim())
      } finally {
        Pop-Location
      }
      Info "the change itself is written by hand; the suite above is its receipt."
      Info "write it as maked/evidence/round-<NN>-3-fix.md and run this again."
    }
    'record' {
      Info "the frozen corpus is scanned again and every difference is read"
      Info "one by one: what is gone and what appeared."
      Info "this one needs a judgement, so it is written by hand."
    }
    'ship' {
      Info "the gate is run, the version is committed, tagged and pushed to both"
      Info "remotes, the build on the registry is compared with the local one,"
      Info "and the release is published."
      Info "the publishing is left to a person: it is not a thing a script does."
    }
    default {
      Say ("the machine wants an act this script does not know: " + $wanted)
    }
  }
}

function Start-Round([string] $url) {
  # The next round is a new session: the machine starts at the anchors again
  # and the timeline of every round is kept.
  $docs = Invoke-RestMethod "$url/api/research/documents"
  $highest = 0
  foreach ($document in $docs.documents) {
    $name = Split-Path $document.id -Leaf
    if ($name -match '^round-(\d+)-') {
      $number = [int] $Matches[1]
      if ($number -gt $highest) { $highest = $number }
    }
  }
  $next = $highest + 1
  $session = Invoke-RestMethod "$url/api/sessions" -Method Post `
    -Body (@{ name = "round $next" } | ConvertTo-Json) -ContentType 'application/json'
  Say ("round $next is open: the machine stands at " +
    (Get-Status $url).current_domain)
  Info ("the session is " + $session.session.id)
  return $next
}

# ------------------------------------------------------------------- the run

$server = $null
try {
  if ($MakedUrl -ne '') {
    $server = @{ Url = $MakedUrl; Process = $null }
  } else {
    $server = Start-Maked
  }
  switch ($Mode) {
    'status' { Show-Status $server.Url }
    'replay' { Invoke-Replay $server.Url }
    'act' {
      if ($NewRound) { $null = Start-Round $server.Url }
      Invoke-Act $server.Url
    }
  }
} finally {
  if ($server -ne $null) { Stop-Maked $server }
}
