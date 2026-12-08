# check_ps51_compat.ps1 — 靜態檢查：腳本不得使用 PowerShell 7 才有的語法；含中文的腳本必須有 UTF-8 BOM（5.1 才不會用 ANSI 解讀）。
# 沒有 Windows PowerShell 5.1 可實跑時的替代：這只是語法層檢查，不等於在 5.1 上實測。
param([string[]]$Files)
$Files = @($Files | ForEach-Object { $_ -split ',' })
$bad = 0
foreach ($f in $Files) {
  $bytes = [System.IO.File]::ReadAllBytes($f)
  $nonAscii = @($bytes | Where-Object { $_ -gt 127 }).Count -gt 0
  $bom = ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF)
  if ($nonAscii -and -not $bom) { Write-Host "FAIL $f 含非 ASCII 字元但沒有 UTF-8 BOM"; $bad++ }
  $errs = $null; $ast = [System.Management.Automation.Language.Parser]::ParseFile($f, [ref]$null, [ref]$errs)
  if ($errs.Count) { Write-Host "FAIL $f 語法錯誤 $($errs[0].Message)"; $bad++; continue }
  $types = @('TernaryExpressionAst', 'PipelineChainAst')
  foreach ($n in $ast.FindAll({ param($x) $types -contains $x.GetType().Name }, $true)) { Write-Host "FAIL $f 第 $($n.Extent.StartLineNumber) 行用了 PS7 語法 $($n.GetType().Name)"; $bad++ }
  foreach ($n in $ast.FindAll({ param($x) $x -is [System.Management.Automation.Language.MemberExpressionAst] -and $x.NullConditional }, $true)) { Write-Host "FAIL $f 第 $($n.Extent.StartLineNumber) 行用了 ?. / ?[]"; $bad++ }
  $src = [System.IO.File]::ReadAllText($f)
  foreach ($pat in @('\?\?=?', 'ForEach-Object\s+-Parallel', 'ConvertFrom-Json\s+-AsHashtable', 'Join-String', 'Get-Error', '\bclean\s*\{', '-SkipHttpErrorCheck', 'Test-Json')) {
    foreach ($mm in [regex]::Matches($src, $pat)) {
      $line = ($src.Substring(0, $mm.Index) -split "`n").Count
      $text = ($src -split "`n")[$line - 1]
      if ($text.TrimStart().StartsWith('#')) { continue }
      if ($pat -eq '\?\?=?' -and $text -match "'[^']*\?\?[^']*'") { continue }
      Write-Host "FAIL $f 第 $line 行可能用了 PS7 才有的 $($mm.Value)"; $bad++
    }
  }
  Write-Host "OK   $f（BOM=$bom）"
}
if ($bad) { exit 1 }
