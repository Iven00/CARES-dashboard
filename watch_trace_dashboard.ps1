# Poll the trace markdown files and rebuild trace_dashboard.html when one changes.
$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
$rebuild = Join-Path $root 'rebuild_trace_dashboard.ps1'
$log = Join-Path $root 'watch_trace_dashboard.log'
$names = @(
  'tickets.md',
  'north_star.md',
  'SRS.md',
  'srs_to_epic.md',
  'epic_to_story.md',
  'story_to_task.md',
  'task_to_ticket.md'
)
$createdNew = $false
$mutex = New-Object System.Threading.Mutex($true, 'Local\CARES-trace-dashboard-watch', [ref]$createdNew)
if (-not $createdNew) { exit 0 }

function Write-Log([string]$message) {
  $line = (Get-Date -Format 'yyyy-MM-dd HH:mm:ss') + ' ' + $message
  Add-Content -LiteralPath $log -Value $line -Encoding utf8
}

$last = @{}
foreach ($name in $names) {
  $path = Join-Path $root $name
  $last[$name] = (Get-Item -LiteralPath $path).LastWriteTimeUtc
}
Write-Log 'watch start'

while ($true) {
  Start-Sleep -Seconds 2
  $changed = @()
  foreach ($name in $names) {
    $path = Join-Path $root $name
    $stamp = (Get-Item -LiteralPath $path).LastWriteTimeUtc
    if ($stamp -ne $last[$name]) {
      $changed += $name
      $last[$name] = $stamp
    }
  }
  if ($changed.Count -eq 0) { continue }
  Start-Sleep -Milliseconds 500
  Write-Log ('rebuild because ' + ($changed -join ', '))
  & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $rebuild *>> $log
  if ($LASTEXITCODE -ne 0) { Write-Log ('rebuild exit ' + $LASTEXITCODE) }
}
