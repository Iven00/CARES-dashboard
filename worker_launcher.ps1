# worker_launcher.ps1 — 由 dispatch_v2.ps1 啟動，一張票一個行程。
# 寫 started 標記 → 執行 worker CLI（提示文字當最後一個參數）→ 寫 exit 標記。
param(
  [string]$Command, [string]$ArgsFile, [string]$PromptFile, [string]$Cwd,
  [string]$OutLog, [string]$StartedFile, [string]$ExitFile
)
$ErrorActionPreference = 'Continue'
$utf8 = New-Object System.Text.UTF8Encoding $false
$argList = @()
$raw = [System.IO.File]::ReadAllText($ArgsFile, $utf8)
foreach ($x in @($raw | ConvertFrom-Json)) { $argList += [string]$x }
$prompt = [System.IO.File]::ReadAllText($PromptFile, $utf8)
Set-Location -LiteralPath $Cwd
$st = @{ pid = $PID; time = (Get-Date).ToString('o') } | ConvertTo-Json -Compress
[System.IO.File]::WriteAllText($StartedFile, $st, $utf8)
$code = 0
try {
  & $Command @argList $prompt 2>&1 | ForEach-Object {
    [System.IO.File]::AppendAllText($OutLog, ([string]$_ + "`n"), $utf8)
  }
  $code = $LASTEXITCODE
} catch {
  [System.IO.File]::AppendAllText($OutLog, ('LAUNCHER_ERROR ' + $_.Exception.Message + "`n"), $utf8)
  $code = 127
}
if ($null -eq $code) { $code = 0 }
$ex = @{ code = [int]$code; time = (Get-Date).ToString('o') } | ConvertTo-Json -Compress
[System.IO.File]::WriteAllText($ExitFile, $ex, $utf8)
exit $code
