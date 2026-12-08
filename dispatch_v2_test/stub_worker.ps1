# stub_worker.ps1 — 模擬 cursor-agent：最後一個參數是提示文字。不呼叫任何模型、不連網。
# 環境變數：STUB_FAIL=T-S03,... 指定失敗的票；STUB_SLEEP=秒數（預設 3）。
$prompt = [string]$args[$args.Count - 1]
$id = ([regex]::Match($prompt, 'TICKET_ID:\s*(\S+)')).Groups[1].Value
$att = ([regex]::Match($prompt, 'ATTEMPT_ID:\s*(\S+)')).Groups[1].Value
$ev = ([regex]::Match($prompt, 'EVIDENCE_FILE:\s*(.+)')).Groups[1].Value.Trim()
$ver = ([regex]::Match($prompt, '票據版本：(\S+)')).Groups[1].Value
$scope = ([regex]::Match($prompt, '允許路徑：([^\r\n]*)')).Groups[1].Value
if (-not $scope.Trim()) { $scope = ([regex]::Match($prompt, '允許範圍：([^\r\n]+)')).Groups[1].Value }
$first = ($scope -split '、')[0].Trim()
$sleep = 3; if ($env:STUB_SLEEP) { $sleep = [int]$env:STUB_SLEEP }
Write-Output ('{"type":"system","subtype":"init","stub":true,"ticket":"' + $id + '","attempt":"' + $att + '"}')
Start-Sleep -Seconds $sleep
$fail = @(); if ($env:STUB_FAIL) { $fail = $env:STUB_FAIL -split ',' }
if ($fail -contains $id) {
  Write-Output ('{"type":"result","subtype":"error","message":"stub: simulated worker failure for ' + $id + '"}')
  exit 1
}
if ($first) {
  $f = Join-Path (Get-Location) $first
  New-Item -ItemType Directory -Force -Path (Split-Path $f) | Out-Null
  Set-Content -LiteralPath $f -Value ("stub output of $id by $att")
}
$e = [ordered]@{ ticket_id = $id; ticket_version = $ver; attempt_id = $att
  ac_results = @(@{ id = 'AC-1'; pass = $true; evidence = 'stub' }); changed_files = @($first); summary = 'stub worker simulated completion' }
New-Item -ItemType Directory -Force -Path (Split-Path $ev) | Out-Null
[System.IO.File]::WriteAllText($ev, ($e | ConvertTo-Json -Depth 5), (New-Object System.Text.UTF8Encoding $false))
Write-Output ('{"type":"result","subtype":"success","ticket":"' + $id + '"}')
exit 0
