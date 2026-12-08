# Dispatch tickets from tickets.md.
# A ticket is marked 執行中 only when a worker actually starts it.
# Already-running tickets keep their existing start time.
# Write-back: a worker run with -Run/-WorkerCommand, or an external worker calling
# -Complete/-Fail, sets the ticket to 已交付/錯誤 and adds 完成時間 when it ends.
param(
  [string]$From = 'T-013',
  [int]$MaxRunning = 5,
  [string]$Run = '',
  [string]$WorkerCommand = '',
  [string]$Complete = '',
  [string]$Fail = ''
)

$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
$ticketsPath = Join-Path $root 'tickets.md'
$logPath = Join-Path $root 'dispatch_tickets.log'
$utf8 = New-Object System.Text.UTF8Encoding $false

function Write-DispatchLog([string]$message) {
  $line = (Get-Date -Format 'yyyy-MM-dd HH:mm:ss') + ' ' + $message
  [System.IO.File]::AppendAllText($logPath, $line + [Environment]::NewLine, $utf8)
  Write-Output $line
}

function Read-Tickets([string]$text) {
  $items = @()
  $blocks = [regex]::Split($text, "(?m)(?=^### )")
  foreach ($block in $blocks) {
    $m = [regex]::Match($block, '(?m)^###\s+(?:\((?<up>[^)]+)\)\s+)?(?<id>T-\d+)\s+(?<title>.+)$')
    if (-not $m.Success) { continue }
    $status = ''
    $started = ''
    $sm = [regex]::Match($block, '(?m)^- 狀態：(.+)$')
    if ($sm.Success) { $status = $sm.Groups[1].Value.Trim() }
    $tm = [regex]::Match($block, '(?m)^- 開始時間：(.+)$')
    if ($tm.Success) { $started = $tm.Groups[1].Value.Trim() }
    $up = @()
    if ($m.Groups['up'].Success) {
      $up = [regex]::Matches($m.Groups['up'].Value, 'T-\d+') | ForEach-Object { $_.Value }
    }
    $items += [pscustomobject]@{
      Id = $m.Groups['id'].Value
      Number = [int]($m.Groups['id'].Value.Substring(2))
      Title = $m.Groups['title'].Value.Trim()
      Upstream = @($up)
      Status = $status
      Started = $started
    }
  }
  return $items
}

function Test-Ready($ticket, $byId) {
  foreach ($up in @($ticket.Upstream)) {
    $prev = $byId[$up]
    if (-not $prev -or $prev.Status -ne '已交付') { return $false }
  }
  return $true
}

$text = [System.IO.File]::ReadAllText($ticketsPath, $utf8)
$tickets = @(Read-Tickets $text)
$byId = @{}
foreach ($ticket in $tickets) { $byId[$ticket.Id] = $ticket }

$fromNumber = [int]($From.Substring(2))
$running = @($tickets | Where-Object { $_.Status -eq '執行中' } | Sort-Object Number)
$ready = @($tickets | Where-Object {
  $_.Status -eq '未開始' -and $_.Number -ge $fromNumber -and (Test-Ready $_ $byId)
} | Sort-Object Number)
$slots = $MaxRunning - $running.Count
if ($slots -lt 0) { $slots = 0 }
$wave = @($ready | Select-Object -First $slots)

$writeBackOnly = [bool]($Run -or $Complete -or $Fail)
if (-not $writeBackOnly) {
  Write-DispatchLog ('round from ' + $From + ' running=' + $running.Count + ' slots=' + $slots)
  Write-Output ('RUNNING ' + (($running | ForEach-Object { $_.Id + ' ' + $_.Started }) -join ', '))
  Write-Output ('READY ' + (($ready | ForEach-Object { $_.Id }) -join ', '))
  Write-Output ('WAVE ' + (($wave | ForEach-Object { $_.Id }) -join ', '))
}

function Invoke-TicketLock([scriptblock]$body) {
  # Exclusive lock file so concurrent workers never lose each other's write-back.
  $lockPath = $ticketsPath + '.lock'
  $deadline = (Get-Date).AddSeconds(30)
  while ($true) {
    try {
      $lock = [System.IO.File]::Open($lockPath, [System.IO.FileMode]::OpenOrCreate, [System.IO.FileAccess]::ReadWrite, [System.IO.FileShare]::None)
      break
    } catch [System.IO.IOException] {
      if ((Get-Date) -gt $deadline) { throw "tickets.md lock timeout" }
      Start-Sleep -Milliseconds 100
    }
  }
  try { & $body } finally { $lock.Dispose() }
}

function Set-TicketState([string]$id, [string]$status, [string]$started, [string]$finished = '') {
  $script:ticketWritten = $false
  Invoke-TicketLock {
    $current = [System.IO.File]::ReadAllText($ticketsPath, $utf8)
    $nl = "`n"
    if ($current.Contains("`r`n")) { $nl = "`r`n" }
    $header = [regex]::Match($current, "(?m)^###\s+(?:\([^)]+\)\s+)?" + [regex]::Escape($id) + "\s+[^\r\n]+")
    if (-not $header.Success) { throw "ticket not found: $id" }
    $after = $header.Index + $header.Length
    $next = [regex]::Match($current.Substring($after), "(?m)^#{1,3}\s")
    $end = $current.Length
    if ($next.Success) { $end = $after + $next.Index }
    $block = $current.Substring($header.Index, $end - $header.Index)
    $sm = [regex]::Match($block, '(?m)^- 狀態：([^\r\n]*)')
    if (-not $sm.Success) { throw "status line missing for $id" }
    # Idempotent: a finished ticket that already has this result keeps its first 完成時間.
    if ($finished -and $sm.Groups[1].Value.Trim() -eq $status -and [regex]::IsMatch($block, '(?m)^- 完成時間：')) {
      Write-DispatchLog ("unchanged " + $id + " already " + $status)
      $script:ticketWritten = $false
      return
    }
    $new = [regex]::Replace($block, '(?m)^- 狀態：[^\r\n]*', { param($hit) '- 狀態：' + $status }, 1)
    if ($started) {
      $new = [regex]::Replace($new, '(?m)^- 開始時間：[^\r\n]*(\r?\n|$)', '')
      $new = [regex]::Replace($new, '(?m)^(- 狀態：[^\r\n]*)(\r?\n|$)', { param($hit) $hit.Groups[1].Value + $nl + '- 開始時間：' + $started + $nl }, 1)
    }
    # A restarted ticket loses its old 完成時間; a finished one gets a fresh one under 開始時間 (or 狀態).
    $new = [regex]::Replace($new, '(?m)^- 完成時間：[^\r\n]*(\r?\n|$)', '')
    if ($finished) {
      $anchor = '(?m)^(- 狀態：[^\r\n]*)(\r?\n|$)'
      if ([regex]::IsMatch($new, '(?m)^- 開始時間：')) { $anchor = '(?m)^(- 開始時間：[^\r\n]*)(\r?\n|$)' }
      $new = [regex]::Replace($new, $anchor, { param($hit) $hit.Groups[1].Value + $nl + '- 完成時間：' + $finished + $nl }, 1)
    }
    $script:ticketWritten = ($new -ne $block)
    if (-not $script:ticketWritten) { return }
    $updated = $current.Substring(0, $header.Index) + $new + $current.Substring($end)
    # Write a temp file then swap it in, so a polling dashboard never reads a half-written file.
    $tmp = $ticketsPath + '.' + [System.Diagnostics.Process]::GetCurrentProcess().Id + '.tmp'
    try {
      [System.IO.File]::WriteAllText($tmp, $updated, $utf8)
      [System.IO.File]::Replace($tmp, $ticketsPath, [NullString]::Value)
    } finally {
      if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Force }
    }
  }
}

function Start-TicketWorker([string]$id) {
  $stamp = Get-Date -Format 'yyyy-MM-dd HH:mm'
  Set-TicketState $id '執行中' $stamp
  Write-DispatchLog ("started " + $id + " " + $stamp)
}

function Complete-Ticket([string]$id) {
  $stamp = Get-Date -Format 'yyyy-MM-dd HH:mm'
  Set-TicketState $id '已交付' '' $stamp
  if ($script:ticketWritten) { Write-DispatchLog ("delivered " + $id + " " + $stamp) }
}

function Fail-Ticket([string]$id) {
  $stamp = Get-Date -Format 'yyyy-MM-dd HH:mm'
  Set-TicketState $id '錯誤' '' $stamp
  if ($script:ticketWritten) { Write-DispatchLog ("error " + $id + " " + $stamp + " ; dependents stay blocked") }
}

function Invoke-TicketWorker([string]$id, [string]$command) {
  # Marks 執行中, runs the worker, and always writes back 已交付 (exit 0) or 錯誤 (non-zero exit or exception).
  Start-TicketWorker $id
  $ok = $false
  try {
    $global:LASTEXITCODE = 0
    & $command $id | Out-Host
    $ok = ($LASTEXITCODE -eq 0)
    if (-not $ok) { Write-DispatchLog ("worker exit " + $LASTEXITCODE + " for " + $id) }
  } catch {
    Write-DispatchLog ("worker threw for " + $id + ": " + $_.Exception.Message)
    $ok = $false
  } finally {
    if ($ok) { Complete-Ticket $id } else { Fail-Ticket $id }
    $script:workerOk = $ok
  }
}

if ($Complete) { Complete-Ticket $Complete; exit 0 }
if ($Fail) { Fail-Ticket $Fail; exit 0 }
if ($Run) {
  if (-not $WorkerCommand) { throw "-Run needs -WorkerCommand" }
  $script:workerOk = $false
  Invoke-TicketWorker $Run $WorkerCommand
  if ($script:workerOk) { exit 0 } else { exit 1 }
}

if ($wave.Count -gt 0) {
  Write-DispatchLog ('held, no worker started: ' + (($wave | ForEach-Object { $_.Id }) -join ', '))
  Write-Output 'HELD no worker started, status unchanged'
} else {
  Write-DispatchLog 'no new ticket to start'
  Write-Output 'HELD'
}


